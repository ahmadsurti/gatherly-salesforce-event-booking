/**
 * Tests for GatherlyCheckout, the paid booking flow (run on the test gateway, so no payment service is called). Scenarios:
 *  - a paid booking holds its seats, then confirms on payment;
 *  - a lapsed hold gives its seats back, and a failed payment frees them at once;
 *  - a late payment still confirms if the seats are free, and is flagged Needs Refund if they are gone;
 *  - free events confirm without payment;
 *  - VIP approvals: every approved guest gets an extra seat when they pay, a guest can walk away and pay later with the same link,
 *    and a lapsed approval can be requested again;
 *  - every guest is a Lead once per event as soon as their details are known, and paying converts that Lead;
 *  - the gateway is chosen by class name, guests choose a ticket count, and asking for more tickets than are left is refused.
 */
@IsTest
private class GatherlyCheckoutTest {
    static {
        GatherlyPayments.gatewayOverride = 'GatherlyFakeGateway'; // these tests use the test gateway whatever the org's setting is
    }

    // Venue 2 x 5 = 10 seats. Dinner: no VIP, 500 per seat. AI Night: VIP approvals with no limit, extra seats handed out at the back, C1, C2 ... (900 each), on top of the 10 public seats (500).
    @TestSetup
    static void setup() {
        Venue__c v = new Venue__c(Name = 'Pay Hall', City__c = 'Ahmedabad', Rows__c = 2, Seats_Per_Row__c = 5);
        insert v;
        insert new List<Product2>{
            new Product2(
                Is_Event__c = true, Name = 'Paid Dinner', Type_Name__c = 'Dinner', Status__c = 'Published', Venue__c = v.Id, Ticket_Price__c = 500,
                Start__c = System.now().addDays(20), End__c = System.now().addDays(20).addHours(3)
            ),
            new Product2(
                Is_Event__c = true, Name = 'AI Night', Type_Name__c = 'AI', Status__c = 'Published', Venue__c = v.Id, Ticket_Price__c = 500, VIP_Price__c = 900,
                Special_Requests__c = true, Start__c = System.now().addDays(10), End__c = System.now().addDays(10).addHours(3)
            ),
            new Product2(
                Is_Event__c = true, Name = 'Free Meetup', Type_Name__c = 'Meetup', Status__c = 'Published', Venue__c = v.Id,
                Start__c = System.now().addDays(30), End__c = System.now().addDays(30).addHours(3)
            )
        };
    }

    static Id ev(String name) {
        return [SELECT Id FROM Product2 WHERE Name = :name].Id;
    }

    static GatherlyService.Guest guest(String first, String email) {
        GatherlyService.Guest g = new GatherlyService.Guest();
        g.firstName = first;
        g.lastName = 'Payer';
        g.email = email;
        g.phone = '+91 98765 43210';
        g.company = 'PayCo';
        return g;
    }

    static List<String> seats(String csv) {
        return csv.split(',');
    }

    static Opportunity booking(String ref) {
        return [
            SELECT Id, StageName, Contact__c, Lead__c, Seat_Labels__c, Hold_Expires__c, Needs_Refund__c, Pay_Token__c, Approval_Expires__c, Is_VIP__c, Event__c
            FROM Opportunity WHERE Payment_Ref__c = :ref
        ];
    }

    static void expireHold(Id oppId) {
        update new Opportunity(Id = oppId, Hold_Expires__c = System.now().addMinutes(-1));
    }

    @IsTest
    static void paidBookingHoldsTheSeatsThenConfirmsOnPayment() {
        Id dinner = ev('Paid Dinner');
        GatherlyCheckout.Checkout co = GatherlyCheckout.startPayment(dinner, guest('Pia', 'pia@example.com'), seats('B1,B2'));
        Assert.areEqual('PAY', co.state);
        Assert.areEqual('FAKE', co.session.mode);
        Assert.areEqual(1000, co.session.amount, '2 seats x 500');
        Opportunity held = booking(co.session.ref);
        Assert.areEqual('Pending Payment', held.StageName);
        Assert.isNull(held.Contact__c, 'not a contact until paid');
        Assert.areEqual(1, [SELECT COUNT() FROM Lead WHERE Email = 'pia@example.com' AND IsConverted = FALSE], 'a lead from the start');
        Assert.areEqual(0, [SELECT COUNT() FROM Contact WHERE Email = 'pia@example.com']);

        // the held seats are really taken, and the numbers show it
        Exception err;
        try {
            GatherlyCheckout.startPayment(dinner, guest('Other', 'other@example.com'), seats('B2,B3'));
        } catch (GatherlyService.GatherlyException ex) {
            err = ex;
        }
        Assert.isTrue(err.getMessage().contains('B2 was just taken'), err.getMessage());
        Product2 e = [SELECT Seats_Held__c, Seats_Booked__c, Public_Seats_Left__c FROM Product2 WHERE Id = :dinner];
        Assert.areEqual(2, e.Seats_Held__c);
        Assert.areEqual(0, e.Seats_Booked__c);
        Assert.areEqual(8, e.Public_Seats_Left__c);

        GatherlyService.Result r = GatherlyCheckout.confirm(co.session.ref);
        Assert.areEqual('Confirmed', r.status);
        Assert.areEqual(new List<String>{ 'B1', 'B2' }, r.seats);
        Opportunity paid = booking(co.session.ref);
        Assert.areEqual('Confirmed', paid.StageName);
        Assert.isNotNull(paid.Contact__c, 'converted on payment');
        Assert.areEqual(1, [SELECT COUNT() FROM Lead WHERE Email = 'pia@example.com' AND IsConverted = TRUE]);
        e = [SELECT Seats_Held__c, Seats_Booked__c FROM Product2 WHERE Id = :dinner];
        Assert.areEqual(0, e.Seats_Held__c);
        Assert.areEqual(2, e.Seats_Booked__c);
        Assert.areEqual(1000, [SELECT Amount FROM Opportunity WHERE Id = :paid.Id].Amount);

        // the same "paid" message twice changes nothing
        Assert.areEqual('Confirmed', GatherlyCheckout.confirm(co.session.ref).status);
        Assert.areEqual(2, [SELECT COUNT() FROM Booked_Seat__c WHERE Event__c = :dinner]);
        Assert.areEqual(1, [SELECT COUNT() FROM Contact WHERE Email = 'pia@example.com']);
    }

    @IsTest
    static void aLapsedHoldGivesTheSeatsBack() {
        Id dinner = ev('Paid Dinner');
        GatherlyCheckout.Checkout co = GatherlyCheckout.startPayment(dinner, guest('Lia', 'lia@example.com'), seats('A1,A2'));
        expireHold(booking(co.session.ref).Id);
        GatherlyCheckout.releaseExpired(new Set<Id>{ dinner });
        Assert.areEqual('Expired', booking(co.session.ref).StageName);
        Assert.areEqual(0, [SELECT COUNT() FROM Booked_Seat__c WHERE Event__c = :dinner]);
        Assert.areEqual(0, [SELECT Seats_Held__c FROM Product2 WHERE Id = :dinner].Seats_Held__c);
        // someone else can now have them
        Assert.areEqual('PAY', GatherlyCheckout.startPayment(dinner, guest('Next', 'next@example.com'), seats('A1,A2')).state);
    }

    @IsTest
    static void aLatePaymentStillConfirmsIfTheSeatsAreFree() {
        Id dinner = ev('Paid Dinner');
        GatherlyCheckout.Checkout co = GatherlyCheckout.startPayment(dinner, guest('Late', 'late@example.com'), seats('A1,A2'));
        expireHold(booking(co.session.ref).Id);
        GatherlyCheckout.releaseExpired(new Set<Id>{ dinner });
        GatherlyService.Result r = GatherlyCheckout.confirm(co.session.ref);
        Assert.areEqual('Confirmed', r.status, 'nobody took the seats, so the late payment is honoured');
        Assert.areEqual(new List<String>{ 'A1', 'A2' }, r.seats);
        Assert.isFalse(booking(co.session.ref).Needs_Refund__c);
    }

    @IsTest
    static void aLatePaymentForSeatsThatAreGoneIsFlaggedForRefund() {
        Id dinner = ev('Paid Dinner');
        GatherlyCheckout.Checkout co = GatherlyCheckout.startPayment(dinner, guest('Slow', 'slow@example.com'), seats('A1,A2'));
        expireHold(booking(co.session.ref).Id);
        GatherlyCheckout.releaseExpired(new Set<Id>{ dinner });
        GatherlyCheckout.confirm(GatherlyCheckout.startPayment(dinner, guest('Fast', 'fast@example.com'), seats('A2,A3')).session.ref); // took A2

        GatherlyService.Result r = GatherlyCheckout.confirm(co.session.ref);
        Assert.areEqual('NeedsRefund', r.status);
        Opportunity o = booking(co.session.ref);
        Assert.isTrue(o.Needs_Refund__c);
        Assert.areEqual('Expired', o.StageName);
        Assert.isNull(o.Contact__c, 'no contact for a payment we could not honour');
    }

    @IsTest
    static void aFailedPaymentFreesTheSeatsAtOnce() {
        Id dinner = ev('Paid Dinner');
        GatherlyCheckout.Checkout co = GatherlyCheckout.startPayment(dinner, guest('Fail', 'fail@example.com'), seats('A1'));
        GatherlySiteController.payTest(co.session.ref, false);
        Assert.areEqual('Expired', booking(co.session.ref).StageName);
        Assert.areEqual(0, [SELECT COUNT() FROM Booked_Seat__c WHERE Event__c = :dinner]);
        Assert.areEqual(1, [SELECT COUNT() FROM Lead WHERE Email = 'fail@example.com' AND IsConverted = FALSE], 'they stay a lead');
    }

    @IsTest
    static void freeEventsConfirmWithoutPayment() {
        Id free = ev('Free Meetup');
        GatherlyCheckout.Checkout co = GatherlyCheckout.startPayment(free, guest('Free', 'free@example.com'), seats('A1'));
        Assert.areEqual('CONFIRMED', co.state);
        Assert.areEqual('Confirmed', co.result.status);
        Assert.areEqual(1, [SELECT COUNT() FROM Contact WHERE Email = 'free@example.com']);
    }

    /** An already approved VIP request (the service calls are covered elsewhere): saves queries so one test can do a lot. */
    static String approvedRequest(Id eventId, String first, String email, Integer seats) {
        Product2 e = GatherlyService.getEvent(eventId);
        GatherlyService.Guest g = guest(first, email);
        Opportunity o = GatherlyService.newBooking(e, g, 'Approved', seats);
        o.Is_VIP__c = true;
        o.Lead__c = GatherlyService.leadFor(g, e);
        o.Pay_Token__c = GatherlyPayments.token();
        o.Approval_Expires__c = System.now().addHours(48);
        insert o;
        return o.Pay_Token__c;
    }

    static void fillPublicSeats(Id eventId) {
        GatherlyService.bookSeats(eventId, guest('Fill', 'fill@example.com'), seats('A1,A2,A3,A4,A5,B1,B2,B3,B4,B5'));
    }

    @IsTest
    static void everyoneApprovedGetsAnExtraSeatWhenTheyPay() {
        Id ai = ev('AI Night');
        fillPublicSeats(ai);
        String ta = approvedRequest(ai, 'A', 'va@example.com', 2);
        String tb = approvedRequest(ai, 'B', 'vb@example.com', 2);
        String tc = approvedRequest(ai, 'C', 'vc@example.com', 2); // 6 seats approved: there is no limit
        Test.startTest();
        Assert.areEqual('READY', GatherlyCheckout.payInfo(ta).state);
        GatherlyCheckout.Checkout ca = GatherlyCheckout.startVipPayment(ta);
        GatherlyCheckout.Checkout cb = GatherlyCheckout.startVipPayment(tb);
        Assert.areEqual('PAY', ca.state);
        Assert.areEqual(1800, ca.session.amount, '2 x 900');
        Assert.areEqual(new List<String>{ 'C1', 'C2' }, ca.result.seats);
        Assert.areEqual(new List<String>{ 'C3', 'C4' }, cb.result.seats);

        GatherlyCheckout.Checkout cc = GatherlyCheckout.startVipPayment(tc);
        Assert.areEqual('PAY', cc.state, 'the third guest is not too late: the seats never run out');
        Assert.areEqual(new List<String>{ 'C5', 'D1' }, cc.result.seats, 'the rows carry on behind the venue');
        Test.stopTest();
    }

    @IsTest
    static void payingConvertsTheLeadAndAWalkAwayCanPayLaterWithTheSameLink() {
        Id ai = ev('AI Night');
        fillPublicSeats(ai);
        String ta = approvedRequest(ai, 'A', 'va@example.com', 2);
        String tb = approvedRequest(ai, 'B', 'vb@example.com', 2);
        Test.startTest();
        GatherlyCheckout.Checkout ca = GatherlyCheckout.startVipPayment(ta);
        GatherlyCheckout.Checkout cb = GatherlyCheckout.startVipPayment(tb);
        Assert.areEqual('Confirmed', GatherlyCheckout.confirm(ca.session.ref).status);
        Assert.isNotNull([SELECT Contact__c FROM Opportunity WHERE Pay_Token__c = :ta].Contact__c, 'the contact is created when they pay');
        Product2 e = [SELECT VIP_Seats_Given__c, VIP_Seats_Held__c FROM Product2 WHERE Id = :ai];
        Assert.areEqual(2, e.VIP_Seats_Given__c);
        Assert.areEqual(2, e.VIP_Seats_Held__c);

        // guest B walks away: the hold runs out, the approval is still valid, so the same link works again
        expireHold(booking(cb.session.ref).Id);
        Assert.areEqual('READY', GatherlyCheckout.payInfo(tb).state);
        GatherlyCheckout.releaseExpired(new Set<Id>{ ai });
        Assert.areEqual('Approved', [SELECT StageName FROM Opportunity WHERE Pay_Token__c = :tb].StageName);
        GatherlyCheckout.Checkout again = GatherlyCheckout.startVipPayment(tb);
        Assert.areEqual('PAY', again.state);
        Assert.areEqual(new List<String>{ 'C3', 'C4' }, again.result.seats);
        Test.stopTest();
    }

    @IsTest
    static void anApprovalThatLapsesCanBeRequestedAgain() {
        Id ai = ev('AI Night');
        String token = approvedRequest(ai, 'A', 'va@example.com', 1);
        Id a = [SELECT Id FROM Opportunity WHERE Pay_Token__c = :token].Id;
        update new Opportunity(Id = a, Approval_Expires__c = System.now().addMinutes(-5));

        Assert.areEqual('EXPIRED', GatherlyCheckout.payInfo(token).state);
        Assert.areEqual('EXPIRED', GatherlyCheckout.startVipPayment(token).state);
        GatherlyCheckout.requestAgain(token);
        Opportunity o = [SELECT StageName, Pay_Token__c FROM Opportunity WHERE Id = :a];
        Assert.areEqual('Requested', o.StageName, 'back in the approver inbox');
        Assert.isNull(o.Pay_Token__c);
        Assert.areEqual('INVALID', GatherlyCheckout.payInfo('not-a-real-token-at-all-xxx').state);
    }

    @IsTest
    static void everyGuestIsALeadOncePerEventAsSoonAsWeHaveTheirDetails() {
        Id dinner = ev('Paid Dinner');
        GatherlyService.Guest g = guest('Abe', 'abe@example.com');
        GatherlyCheckout.captureLead(dinner, g);
        GatherlyCheckout.captureLead(dinner, g); // same event again: same lead
        Assert.areEqual(1, [SELECT COUNT() FROM Lead WHERE Email = 'abe@example.com' AND Event_Interest__c = :dinner]);
        Assert.areEqual(0, [SELECT COUNT() FROM Contact WHERE Email = 'abe@example.com']);
    }

    @IsTest
    static void paymentsGoThroughTheSwappableGateway() {
        Assert.isTrue(GatherlyPayments.gateway() instanceof GatherlyFakeGateway);
        Assert.isTrue(GatherlyPayments.isTestGateway());
        GatherlyPayments.gatewayOverride = 'GatherlyRazorpayGateway'; // the gateway is chosen by class name in the settings
        Assert.isTrue(GatherlyPayments.gateway() instanceof GatherlyRazorpayGateway);
        Assert.isFalse(GatherlyPayments.isTestGateway());
        Assert.areEqual(7, GatherlyPayments.holdMinutes());
        Assert.areEqual(48, GatherlyPayments.approvalHours());
    }
    @IsTest
    static void guestsChooseHowManyTicketsAndTheNumbersAreHandedOut() {
        Id dinner = ev('Paid Dinner');
        GatherlyCheckout.Checkout a = GatherlyCheckout.startPayment(dinner, guest('Ann', 'ann@example.com'), 3);
        Assert.areEqual('PAY', a.state);
        Assert.areEqual('A1, A2, A3', booking(a.session.ref).Seat_Labels__c);
        GatherlyCheckout.Checkout b = GatherlyCheckout.startPayment(dinner, guest('Bob', 'bob@example.com'), 2);
        Assert.areEqual('A4, A5', booking(b.session.ref).Seat_Labels__c, 'the next guest continues where the first stopped');
        GatherlyCheckout.fail(a.session.ref);
        Assert.areEqual(new List<String>{ 'A1', 'A2' }, GatherlyService.bookTickets(dinner, guest('Cy', 'cy@example.com'), 2).seats, 'released numbers are reused');
    }

    @IsTest
    static void askingForMoreTicketsThanAreLeftIsRefused() {
        Id dinner = ev('Paid Dinner');
        GatherlyService.bookTickets(dinner, guest('Fill', 'fill@example.com'), 8);
        try {
            GatherlyCheckout.startPayment(dinner, guest('Greedy', 'greedy@example.com'), 3);
            Assert.fail('3 tickets should not fit when only 2 are left');
        } catch (GatherlyService.GatherlyException ex) {
            Assert.isTrue(ex.getMessage().contains('Only 2 tickets are left'), ex.getMessage());
        }
        GatherlyService.bookTickets(dinner, guest('Last', 'last@example.com'), 2);
        try {
            GatherlyCheckout.startPayment(dinner, guest('Late', 'late@example.com'), 1);
            Assert.fail('a full event should refuse');
        } catch (GatherlyService.GatherlyException ex) {
            Assert.isTrue(ex.getMessage().contains('sold out'), ex.getMessage());
        }
    }

    @IsTest
    static void freeEventsConfirmAtOnceWithTicketNumbers() {
        GatherlyCheckout.Checkout c = GatherlyCheckout.startPayment(ev('Free Meetup'), guest('Free', 'free2@example.com'), 2);
        Assert.areEqual('CONFIRMED', c.state);
        Assert.areEqual(new List<String>{ 'A1', 'A2' }, c.result.seats);
    }
}
