@IsTest
private class GatherlyWaitlistTest {
    static {
        GatherlyPayments.gatewayOverride = 'GatherlyFakeGateway';
    }

    // Venue 2 x 5 = 10 seats. Dinner: no VIP, 500 each. AI Night: 4 extra VIP seats, 900 each.
    @TestSetup
    static void setup() {
        Venue__c v = new Venue__c(Name = 'Wait Hall', City__c = 'Surat', Rows__c = 2, Seats_Per_Row__c = 5);
        insert v;
        insert new List<Product2>{
            new Product2(
                Is_Event__c = true, Name = 'Wait Dinner', Type_Name__c = 'Dinner', Status__c = 'Published', Venue__c = v.Id, Ticket_Price__c = 500,
                Start__c = System.now().addDays(20), End__c = System.now().addDays(20).addHours(3)
            ),
            new Product2(
                Is_Event__c = true, Name = 'Wait AI Night', Type_Name__c = 'AI', Status__c = 'Published', Venue__c = v.Id, Ticket_Price__c = 500, VIP_Price__c = 900,
                Special_Requests__c = true, Reserved_VIP_Seats__c = 4, Start__c = System.now().addDays(10), End__c = System.now().addDays(10).addHours(3)
            )
        };
    }

    static Id ev(String name) {
        return [SELECT Id FROM Product2 WHERE Name = :name].Id;
    }

    static GatherlyService.Guest guest(String first) {
        GatherlyService.Guest g = new GatherlyService.Guest();
        g.firstName = first;
        g.lastName = 'Wait';
        g.email = first.toLowerCase() + '@example.com';
        g.phone = '+91 98765 43210';
        g.company = 'WaitCo';
        return g;
    }

    /** Sells every ordinary ticket except `free` of them, and (when free > 0) returns the payment of a guest holding those. */
    static String fillLeaving(Id event, Integer held) {
        GatherlyService.bookTickets(event, guest('Filler'), 10 - held);
        if (held == 0) {
            return null;
        }
        List<String> labels = GatherlyService.freePublicSeats(GatherlyService.getEvent(event), held);
        return GatherlyCheckout.startPayment(event, guest('Holder'), labels).session.ref;
    }

    /** Waitlisters are created in order (the Created Date is the place in line); each has the seats given. */
    static List<Id> joinWaitlist(Id event, List<Integer> seatCounts) {
        Product2 e = GatherlyService.getEvent(event);
        List<Id> ids = new List<Id>();
        for (Integer i = 0; i < seatCounts.size(); i++) { // saved one after another: the order is the place in line
            Opportunity o = GatherlyService.newBooking(e, GatherlyService.clean(guest('Wl' + i)), 'Interested', seatCounts[i]);
            GatherlyService.saveBooking(o, e, false); // with its product line, like a booking made on the site
            ids.add(o.Id);
        }
        return ids;
    }

    static Map<Id, Opportunity> reload(List<Id> ids) {
        return new Map<Id, Opportunity>(
            [SELECT Id, StageName, Waitlist_Offer__c, Wants_VIP__c, Is_VIP__c, Pay_Token__c, Approval_Expires__c, Amount, Seat_Labels__c FROM Opportunity WHERE Id IN :ids]
        );
    }

    static Integer countStage(Map<Id, Opportunity> m, String stage) {
        Integer n = 0;
        for (Opportunity o : m.values()) {
            n += o.StageName == stage ? 1 : 0;
        }
        return n;
    }

    @IsTest
    static void nothingIsOfferedWhileTheEventIsFull() {
        Id dinner = ev('Wait Dinner');
        fillLeaving(dinner, 0);
        List<Id> ids = joinWaitlist(dinner, new List<Integer>{ 1, 1, 1 });
        Test.startTest();
        GatherlyWaitlist.offer(null);
        Test.stopTest();
        Assert.areEqual(3, countStage(reload(ids), 'Interested'));
    }

    @IsTest
    static void aFailedPaymentOffersTheSeatsInWavesInTheOrderPeopleJoined() {
        Id dinner = ev('Wait Dinner');
        String ref = fillLeaving(dinner, 2);
        List<Id> ids = joinWaitlist(dinner, new List<Integer>{ 1, 1, 1, 1, 1 });
        Assert.areEqual(5, countStage(reload(ids), 'Interested'), 'two seats are held, so nothing yet');

        Test.startTest();
        GatherlyCheckout.fail(ref); // the held seats are given back and the waitlist is offered them

        Map<Id, Opportunity> m = reload(ids);
        Assert.areEqual(4, countStage(m, 'Approved'), '2 free seats x a wave of 2');
        for (Integer i = 0; i < 4; i++) {
            Opportunity o = m.get(ids[i]);
            Assert.isTrue(o.Waitlist_Offer__c, 'the first four in line');
            Assert.isFalse(o.Is_VIP__c);
            Assert.isNotNull(o.Pay_Token__c);
            Assert.isTrue(o.Approval_Expires__c > System.now().addHours(1), 'at least an hour to pay');
        }
        Assert.areEqual('Interested', m.get(ids[4]).StageName, 'the fifth waits for the next wave');

        GatherlyWaitlist.offer(null);
        Assert.areEqual(4, countStage(reload(ids), 'Approved'), 'people with a live offer count against the wave, so it does not grow');
        Test.stopTest();
    }

    @IsTest
    static void firstToPayWinsAndTheOthersGoBackToTheirPlace() {
        Id dinner = ev('Wait Dinner');
        String ref = fillLeaving(dinner, 2);
        List<Id> ids = joinWaitlist(dinner, new List<Integer>{ 1, 1, 1, 1 });
        Test.startTest();
        GatherlyCheckout.fail(ref);
        Map<Id, Opportunity> m = reload(ids);

        Assert.areEqual('PAY', GatherlyCheckout.startVipPayment(m.get(ids[0]).Pay_Token__c).state);
        Assert.areEqual('PAY', GatherlyCheckout.startVipPayment(m.get(ids[1]).Pay_Token__c).state);
        GatherlyCheckout.Checkout late = GatherlyCheckout.startVipPayment(m.get(ids[2]).Pay_Token__c);
        Assert.areEqual('GONE', late.state, 'both seats are taken');
        Assert.isTrue(late.message.contains('waitlist'), late.message);

        m = reload(ids);
        Assert.areEqual('Interested', m.get(ids[2]).StageName, 'back on the waitlist');
        Assert.isFalse(m.get(ids[2]).Waitlist_Offer__c);
        Assert.isNull(m.get(ids[2]).Pay_Token__c);
        Assert.areEqual(2, countStage(m, 'Pending Payment'));
        Test.stopTest();
    }

    @IsTest
    static void aBookingBiggerThanTheFreeSeatsKeepsItsPlaceAndTheNextOneIsOffered() {
        Id dinner = ev('Wait Dinner');
        String ref = fillLeaving(dinner, 2);
        List<Id> ids = joinWaitlist(dinner, new List<Integer>{ 3, 1, 2 });
        Test.startTest();
        GatherlyCheckout.fail(ref);
        Test.stopTest();
        Map<Id, Opportunity> m = reload(ids);
        Assert.areEqual('Interested', m.get(ids[0]).StageName, 'three tickets do not fit in two seats');
        Assert.areEqual('Approved', m.get(ids[1]).StageName);
        Assert.areEqual('Approved', m.get(ids[2]).StageName);
    }

    @IsTest
    static void vipSeatsGoOnlyToWaitlistersWhoWantedVip() {
        Id night = ev('Wait AI Night');
        GatherlyService.bookTickets(night, guest('Filler'), 10); // the 10 ordinary tickets are gone, 4 VIP remain
        List<Id> ids = joinWaitlist(night, new List<Integer>{ 1, 1, 1 }); // inserted directly: the site would offer these guests a VIP request instead
        update new Opportunity(Id = ids[1], Wants_VIP__c = true);

        Test.startTest();
        GatherlyWaitlist.offer(null);
        Test.stopTest();

        Map<Id, Opportunity> m = reload(ids);
        Assert.areEqual('Interested', m.get(ids[0]).StageName, 'did not ask for VIP');
        Assert.areEqual('Approved', m.get(ids[1]).StageName);
        Assert.isTrue(m.get(ids[1]).Is_VIP__c);
        Assert.isTrue(m.get(ids[1]).Waitlist_Offer__c);
        Assert.areEqual(900, [SELECT UnitPrice FROM OpportunityLineItem WHERE OpportunityId = :ids[1]].UnitPrice, 'priced as a VIP ticket');
        Assert.areEqual('Interested', m.get(ids[2]).StageName);
    }

    @IsTest
    static void aLostVipRaceRemembersTheWishForVip() {
        Id night = ev('Wait AI Night');
        GatherlyService.bookTickets(night, guest('Filler'), 10);
        Test.startTest();
        GatherlyService.Result r = GatherlyService.requestVip(night, guest('Vera'), 4, null);
        GatherlyService.Result r2 = GatherlyService.requestVip(night, guest('Vic'), 1, null);
        GatherlyService.approve(r.registrationId);
        GatherlyService.approve(r2.registrationId);
        String t1 = [SELECT Pay_Token__c FROM Opportunity WHERE Id = :r.registrationId].Pay_Token__c;
        String t2 = [SELECT Pay_Token__c FROM Opportunity WHERE Id = :r2.registrationId].Pay_Token__c;
        Assert.areEqual('PAY', GatherlyCheckout.startVipPayment(t1).state, 'Vera takes all 4 VIP seats');
        Assert.areEqual('GONE', GatherlyCheckout.startVipPayment(t2).state);
        Opportunity vic = reload(new List<Id>{ r2.registrationId }).get(r2.registrationId);
        Assert.areEqual('Interested', vic.StageName);
        Assert.isTrue(vic.Wants_VIP__c, 'still first in line for a VIP seat');
        Assert.isFalse(vic.Is_VIP__c);
        Test.stopTest();
    }

    @IsTest
    static void anOfferThatRunsOutCanGoBackOnTheWaitlist() {
        Id dinner = ev('Wait Dinner');
        String ref = fillLeaving(dinner, 1);
        List<Id> ids = joinWaitlist(dinner, new List<Integer>{ 1 });
        Test.startTest();
        GatherlyCheckout.fail(ref);
        Opportunity o = reload(ids).get(ids[0]);
        Assert.areEqual('Approved', o.StageName);
        update new Opportunity(Id = o.Id, Approval_Expires__c = System.now().addMinutes(-1));
        GatherlyCheckout.releaseExpired(null);
        Assert.areEqual('Expired', reload(ids).get(ids[0]).StageName, 'an unpaid offer lapses');
        Assert.areEqual('EXPIRED', GatherlyCheckout.payInfo(o.Pay_Token__c).state);

        GatherlyCheckout.requestAgain(o.Pay_Token__c);
        Opportunity back = reload(ids).get(ids[0]);
        Assert.areEqual('Interested', back.StageName);
        Assert.isFalse(back.Waitlist_Offer__c);
        Test.stopTest();
    }

    @IsTest
    static void nothingIsOfferedForAnEventThatIsNotOpen() {
        Id dinner = ev('Wait Dinner');
        String ref = fillLeaving(dinner, 1);
        List<Id> ids = joinWaitlist(dinner, new List<Integer>{ 1 });
        update new Product2(Id = dinner, Status__c = 'Draft');
        GatherlyWaitlist.offer(new Set<Id>{ dinner });
        Assert.areEqual('Interested', reload(ids).get(ids[0]).StageName);
    }

    @IsTest
    static void theOfferWindowShrinksAsTheEventGetsCloser() {
        Datetime now = System.now();
        Assert.isTrue(GatherlyPayments.offerExpiry(now.addDays(10)) > now.addHours(23), 'far away: a day');
        Datetime mid = GatherlyPayments.offerExpiry(now.addDays(2));
        Assert.isTrue(mid > now.addHours(5) && mid < now.addHours(7), 'inside 3 days: 6 hours');
        Datetime near = GatherlyPayments.offerExpiry(now.addHours(10));
        Assert.isTrue(near > now.addMinutes(55) && near < now.addMinutes(65), 'on the last day: 1 hour');
        Assert.isTrue(GatherlyPayments.offerExpiry(now.addMinutes(40)) < now.addMinutes(40), 'never past the start');
    }

    @IsTest
    static void aVipApprovalLinkNeverOutlivesTheEvent() {
        Datetime now = System.now();
        Assert.isTrue(GatherlyPayments.approvalExpiry(now.addHours(24)) < now.addHours(24), 'a 24 hour event cannot have a 48 hour link');
        Assert.isTrue(GatherlyPayments.approvalExpiry(now.addDays(30)) > now.addHours(24), 'far away keeps the normal window');
    }
    @IsTest
    static void thePulseShowsPaymentsInProgressAndWhenTheyEnd() {
        Id dinner = ev('Wait Dinner');
        fillLeaving(dinner, 2);
        joinWaitlist(dinner, new List<Integer>{ 1, 2 });
        Test.startTest();
        GatherlySiteController.Pulse p = GatherlySiteController.pulse(dinner);
        Test.stopTest();
        Assert.areEqual(8, p.seatsBooked);
        Assert.areEqual(2, p.seatsHeld, 'two tickets are being paid for');
        Assert.isTrue(p.isFull, 'held seats are not free');
        Assert.areEqual(3, p.waitlistSeats);
        Assert.isTrue(p.nextRelease > System.now() && p.nextRelease < System.now().addHours(1), 'when the hold ends, so a seat may come back');
    }

    @IsTest
    static void aLapsedHoldGoesToTheWaitlistAtOnceWithoutWaitingForTheSweeper() {
        Id dinner = ev('Wait Dinner');
        fillLeaving(dinner, 1);
        List<Id> ids = joinWaitlist(dinner, new List<Integer>{ 1 });
        update new Opportunity(Id = [SELECT Id FROM Opportunity WHERE Guest_First_Name__c = 'Holder'].Id, Hold_Expires__c = System.now().addMinutes(-1));
        Test.startTest();
        GatherlySiteController.pulse(dinner); // someone looking at the page is enough
        Test.stopTest();
        Assert.areEqual('Approved', reload(ids).get(ids[0]).StageName);
        Assert.isTrue(reload(ids).get(ids[0]).Waitlist_Offer__c);
    }
}
