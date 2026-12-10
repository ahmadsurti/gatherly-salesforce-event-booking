/**
 * Tests for GatherlyMine ("My events" without a login) and the My events calls of GatherlySiteController. Scenarios:
 *  - every booking gets its own secret, and a device sees only the bookings whose secrets it holds;
 *  - waitlist places show their position in line;
 *  - offers, lapsed links and tickets are described correctly for the guest;
 *  - an emailed link is sent only to an address that has booked, opens once, and then hands over that address's bookings;
 *  - a wrong or out-of-date link shows nothing;
 *  - the site controller passes the calls through.
 */
@IsTest
private class GatherlyMineTest {
    @TestSetup
    static void setup() {
        Venue__c v = new Venue__c(Name = 'Mine Hall', City__c = 'Surat', Rows__c = 2, Seats_Per_Row__c = 5);
        insert v;
        insert new List<Product2>{
            new Product2(
                Is_Event__c = true, Name = 'Mine Dinner', Type_Name__c = 'Dinner', Status__c = 'Published', Venue__c = v.Id, Ticket_Price__c = 500,
                Start__c = System.now().addDays(20), End__c = System.now().addDays(20).addHours(3)
            ),
            new Product2(
                Is_Event__c = true, Name = 'Mine Lunch', Type_Name__c = 'Dinner', Status__c = 'Published', Venue__c = v.Id,
                Start__c = System.now().addDays(25), End__c = System.now().addDays(25).addHours(3)
            )
        };
    }

    static Product2 ev(String name) {
        return GatherlyService.getEvent([SELECT Id FROM Product2 WHERE Name = :name].Id);
    }

    static GatherlyService.Guest guest(String first, String email) {
        GatherlyService.Guest g = new GatherlyService.Guest();
        g.firstName = first;
        g.lastName = 'Mine';
        g.email = email;
        g.phone = '+91 98765 43210';
        g.company = 'MineCo';
        return g;
    }

    /** A booking saved the way the site saves it (with its product line), in the stage given. */
    static Opportunity booking(String eventName, String first, String email, String stage, Integer seats) {
        Product2 e = ev(eventName);
        Opportunity o = GatherlyService.newBooking(e, GatherlyService.clean(guest(first, email)), stage, seats);
        GatherlyService.saveBooking(o, e, false);
        return [SELECT Id, Manage_Token__c, Access_Link_Token__c, Access_Link_Expires__c, Access_Link_Sent__c FROM Opportunity WHERE Id = :o.Id];
    }

    static GatherlyMine.Booking only(GatherlyMine.Mine m, String token) {
        for (GatherlyMine.Booking b : m.bookings) {
            if (b.manageToken == token) {
                return b;
            }
        }
        return null;
    }

    @IsTest
    static void everyBookingGetsItsOwnSecret() {
        Opportunity a = booking('Mine Dinner', 'Ann', 'ann@example.com', 'Interested', 1);
        Opportunity b = booking('Mine Dinner', 'Ann', 'ann@example.com', 'Interested', 1);
        Assert.areEqual(32, a.Manage_Token__c.length());
        Assert.areNotEqual(a.Manage_Token__c, b.Manage_Token__c);
        GatherlyService.Result r = GatherlyService.bookTickets(ev('Mine Lunch').Id, guest('Bo', 'bo@example.com'), 1);
        Assert.areEqual(32, r.manageToken.length(), 'the site gets the secret back to keep on the device');
    }

    @IsTest
    static void aDeviceSeesOnlyTheBookingsItHoldsSecretsFor() {
        Opportunity mine = booking('Mine Dinner', 'Ann', 'ann@example.com', 'Interested', 2);
        Opportunity sameEmail = booking('Mine Lunch', 'Ann', 'ann@example.com', 'Interested', 1);
        Opportunity other = booking('Mine Dinner', 'Cy', 'cy@example.com', 'Interested', 1);

        GatherlyMine.Mine m = GatherlyMine.forTokens(new List<String>{ mine.Manage_Token__c, 'short', null, 'x'.repeat(32) });
        Assert.areEqual(1, m.bookings.size(), 'a secret for one booking lists that booking, not the guest or the address');
        Assert.areEqual('Mine Dinner', m.bookings[0].eventName);
        Assert.areEqual(2, m.bookings[0].seats);
        Assert.areEqual(0, GatherlyMine.forTokens(null).bookings.size());
        Assert.areEqual(0, GatherlyMine.forTokens(new List<String>()).bookings.size());
    }

    @IsTest
    static void waitingStatesShowTheirPlaceInLine() {
        Opportunity wait1 = booking('Mine Dinner', 'W1', 'w1@example.com', 'Interested', 1);
        Opportunity wait2 = booking('Mine Dinner', 'W2', 'w2@example.com', 'Interested', 1);
        Opportunity req = booking('Mine Dinner', 'Rq', 'rq@example.com', 'Requested', 1);
        GatherlyMine.Mine m = GatherlyMine.forTokens(new List<String>{ wait1.Manage_Token__c, wait2.Manage_Token__c, req.Manage_Token__c });
        Assert.areEqual('WAITLIST', only(m, wait1.Manage_Token__c).status);
        Assert.areEqual(1, only(m, wait1.Manage_Token__c).position);
        Assert.areEqual(2, only(m, wait2.Manage_Token__c).position, 'second in line');
        Assert.areEqual('REQUESTED', only(m, req.Manage_Token__c).status);
    }

    @IsTest
    static void offersLapsesAndTicketsAreDescribedForTheGuest() {
        Opportunity offer = booking('Mine Dinner', 'Of', 'of@example.com', 'Interested', 1);
        update new Opportunity(Id = offer.Id, StageName = 'Approved', Waitlist_Offer__c = true, Pay_Token__c = GatherlyPayments.token(), Approval_Expires__c = System.now().addHours(5));
        Opportunity lapsed = booking('Mine Dinner', 'La', 'la@example.com', 'Interested', 1);
        update new Opportunity(Id = lapsed.Id, StageName = 'Approved', Pay_Token__c = GatherlyPayments.token(), Approval_Expires__c = System.now().addMinutes(-5));
        Test.startTest();
        GatherlyService.Result sold = GatherlyService.bookTickets(ev('Mine Lunch').Id, guest('Pa', 'pa@example.com'), 2);
        String soldToken = [SELECT Manage_Token__c FROM Opportunity WHERE Id = :sold.registrationId].Manage_Token__c;

        GatherlyMine.Mine m = GatherlyMine.forTokens(new List<String>{ offer.Manage_Token__c, lapsed.Manage_Token__c, soldToken });
        GatherlyMine.Booking o = only(m, offer.Manage_Token__c);
        Assert.areEqual('OFFER', o.status);
        Assert.isNotNull(o.payToken, 'a live offer can be paid from here');
        Assert.isNotNull(o.deadline);
        Assert.areEqual('EXPIRED', only(m, lapsed.Manage_Token__c).status);
        Assert.isNull(only(m, lapsed.Manage_Token__c).payToken, 'a dead link is not offered');
        GatherlyMine.Booking c = only(m, soldToken);
        Assert.areEqual('CONFIRMED', c.status);
        Assert.isNotNull(c.ticketToken);
        Assert.areEqual('Mine Hall, Surat', c.venue);
        Assert.isFalse(c.eventOver);
        Test.stopTest();
    }

    @IsTest
    static void aLinkIsSentOnlyToAnAddressThatHasBooked() {
        booking('Mine Dinner', 'Ann', 'ann@example.com', 'Interested', 1);
        booking('Mine Lunch', 'Ann', 'ann@example.com', 'Interested', 1);

        GatherlyMine.requestLink('  Ann@Example.com ');
        List<Opportunity> withLink = [SELECT Id, Access_Link_Token__c, Access_Link_Expires__c FROM Opportunity WHERE Access_Link_Token__c != NULL];
        Assert.areEqual(1, withLink.size(), 'one link for the address');
        Opportunity newest = withLink[0];
        Opportunity sent = newest;
        Assert.areEqual(32, sent.Access_Link_Token__c.length());
        Assert.isTrue(sent.Access_Link_Expires__c > System.now().addMinutes(25) && sent.Access_Link_Expires__c <= System.now().addMinutes(31));

        String before = sent.Access_Link_Token__c;
        GatherlyMine.requestLink('ann@example.com');
        Assert.areEqual(before, [SELECT Access_Link_Token__c FROM Opportunity WHERE Id = :newest.Id].Access_Link_Token__c, 'asking again at once changes nothing');

        // nothing happens, and nothing throws, for an address with no bookings or one that is not an address
        GatherlyMine.requestLink('nobody@example.com');
        GatherlyMine.requestLink('not an email');
        GatherlyMine.requestLink(null);
        Assert.areEqual(1, [SELECT COUNT() FROM Opportunity WHERE Access_Link_Token__c != NULL]);
    }

    @IsTest
    static void theLinkOpensOnceAndHandsOverTheBookingsOfThatAddress() {
        booking('Mine Dinner', 'Ann', 'ann@example.com', 'Interested', 1);
        booking('Mine Lunch', 'Ann', 'ann@example.com', 'Interested', 1);
        booking('Mine Dinner', 'Cy', 'cy@example.com', 'Interested', 1);
        GatherlyMine.requestLink('ann@example.com');
        String link = [SELECT Access_Link_Token__c FROM Opportunity WHERE Access_Link_Token__c != NULL].Access_Link_Token__c;

        GatherlyMine.Mine m = GatherlyMine.openLink(link);
        Assert.isTrue(m.ok);
        Assert.areEqual(2, m.bookings.size(), 'both of Ann, none of Cy');
        for (GatherlyMine.Booking b : m.bookings) {
            Assert.areEqual('ann@example.com', b.guestEmail);
            Assert.areEqual(32, b.manageToken.length());
        }
        Assert.isFalse(GatherlyMine.openLink(link).ok, 'one time only');
        Assert.areEqual(0, [SELECT COUNT() FROM Opportunity WHERE Access_Link_Token__c != NULL]);
    }

    @IsTest
    static void aWrongOrOutOfDateLinkShowsNothing() {
        Opportunity a = booking('Mine Dinner', 'Ann', 'ann@example.com', 'Interested', 1);
        GatherlyMine.requestLink('ann@example.com');
        String link = [SELECT Access_Link_Token__c FROM Opportunity WHERE Id = :a.Id].Access_Link_Token__c;
        update new Opportunity(Id = a.Id, Access_Link_Expires__c = System.now().addMinutes(-1));
        GatherlyMine.Mine late = GatherlyMine.openLink(link);
        Assert.isFalse(late.ok);
        Assert.areEqual(0, late.bookings.size());
        Assert.isFalse(GatherlyMine.openLink('short').ok);
        Assert.isFalse(GatherlyMine.openLink(null).ok);
        Assert.isFalse(GatherlyMine.openLink('y'.repeat(32)).ok);
    }

    @IsTest
    static void theSiteControllerPassesTheCallsThrough() {
        Opportunity a = booking('Mine Dinner', 'Ann', 'ann@example.com', 'Interested', 1);
        Assert.areEqual(1, GatherlySiteController.myBookings(new List<String>{ a.Manage_Token__c }).bookings.size());
        GatherlySiteController.sendMyEventsLink('ann@example.com');
        String link = [SELECT Access_Link_Token__c FROM Opportunity WHERE Id = :a.Id].Access_Link_Token__c;
        Assert.isTrue(GatherlySiteController.openMyEventsLink(link).ok);
    }
}
