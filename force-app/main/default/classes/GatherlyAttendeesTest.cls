/**
 * Tests for GatherlyAttendees (the people on a group booking) and the per-person checks in GatherlyService.people / requireDetails.
 * Scenarios:
 *  - every person on a booking is a Lead from the start, with their own ticket token, and has no Contact until payment;
 *  - paying gives each person their own Contact, Account, seat and ticket;
 *  - each person's ticket page (GatherlyTicket) shows them and their own seat, and My events (GatherlyMine) lists everyone;
 *  - the site API needs the booker's phone and everyone's details, with a name and an email for each person;
 *  - an email cannot be used for two people, and a job title belongs only to a company attendee;
 *  - a waitlisted group waits together as one booking.
 */
@IsTest
private class GatherlyAttendeesTest {
    @TestSetup
    static void setup() {
        Venue__c v = new Venue__c(Name = 'Group Hall', City__c = 'Surat', Rows__c = 3, Seats_Per_Row__c = 5);
        insert v;
        insert new Product2(
            Is_Event__c = true, Name = 'Group Night', Type_Name__c = 'Meetup', Status__c = 'Published', Venue__c = v.Id, Ticket_Price__c = 500,
            Start__c = System.now().addDays(5), End__c = System.now().addDays(5).addHours(3)
        );
    }

    static Id event() {
        return [SELECT Id FROM Product2 WHERE Name = 'Group Night'].Id;
    }

    static GatherlyService.Guest person(String first, String email, String company) {
        GatherlyService.Guest g = new GatherlyService.Guest();
        g.firstName = first;
        g.lastName = 'Tester';
        g.email = email;
        g.company = company;
        return g;
    }

    /** A booker (with phone) and two more people: one from a company with a job title, one an individual. Everyone has an email. */
    static GatherlyService.Guest group() {
        GatherlyService.Guest booker = person('Bea', 'bea@example.com', 'EvoqTech');
        booker.phone = '+91 98765 43210';
        GatherlyService.Guest two = person('Cal', 'cal@example.com', 'EvoqTech');
        two.jobTitle = 'Engineer';
        GatherlyService.Guest three = person('Dee', 'dee@example.com', null);
        booker.others = new List<GatherlyService.Guest>{ two, three };
        return booker;
    }

    @IsTest
    static void everyPersonOnABookingIsALeadFromTheStart() {
        GatherlyCheckout.Checkout co = GatherlyCheckout.startPayment(event(), group(), 3);
        Assert.areEqual('PAY', co.state);
        List<Attendee__c> rows = [SELECT Position__c, First_Name__c, Lead__c, Contact__c, Attendee_Type__c, Ticket_Token__c FROM Attendee__c ORDER BY Position__c];
        Assert.areEqual(3, rows.size());
        Assert.areEqual('Bea', rows[0].First_Name__c, 'the booker is person 1');
        Assert.areEqual('Company', rows[0].Attendee_Type__c);
        Assert.areEqual('Individual', rows[2].Attendee_Type__c);
        for (Attendee__c a : rows) {
            Assert.isNotNull(a.Lead__c, 'a lead for ' + a.First_Name__c);
            Assert.isNull(a.Contact__c, 'no contact until the booking is paid');
        }
        Assert.areEqual(3, [SELECT COUNT() FROM Lead], 'one lead each');
        Assert.areEqual(3, new Set<String>{ rows[0].Ticket_Token__c, rows[1].Ticket_Token__c, rows[2].Ticket_Token__c }.size(), 'three different tickets');
        Assert.areEqual([SELECT Ticket_Token__c FROM Opportunity WHERE Id = :co.result.registrationId].Ticket_Token__c, rows[0].Ticket_Token__c, 'the booker holds the booking\'s own ticket');
    }

    @IsTest
    static void payingGivesEveryoneTheirOwnContactAccountSeatAndTicket() {
        GatherlyCheckout.Checkout co = GatherlyCheckout.startPayment(event(), group(), 3);
        String ref = co.session.ref;
        Test.startTest();
        GatherlyCheckout.confirm(ref);
        Test.stopTest();

        List<Attendee__c> rows = [SELECT First_Name__c, Contact__c, Seat_Label__c, Ticket_Token__c, Ticket_Ready__c, Ticket_QR_Html__c, Contact__r.AccountId, Contact__r.Title FROM Attendee__c ORDER BY Position__c];
        Assert.areEqual('A1', rows[0].Seat_Label__c);
        Assert.areEqual('A2', rows[1].Seat_Label__c);
        Assert.areEqual('A3', rows[2].Seat_Label__c);
        Assert.areEqual(3, new Set<Id>{ rows[0].Contact__c, rows[1].Contact__c, rows[2].Contact__c }.size(), 'three contacts');
        Assert.areEqual(3, new Set<Id>{ rows[0].Contact__r.AccountId, rows[1].Contact__r.AccountId, rows[2].Contact__r.AccountId }.size(), 'and three accounts: nothing is shared');
        Assert.areEqual('Engineer', rows[1].Contact__r.Title, 'the job title lands on the contact');
        Assert.areEqual(2, [SELECT COUNT() FROM Account WHERE Name = 'EvoqTech'], 'five people from one company would be five accounts');
        Assert.areEqual(1, [SELECT COUNT() FROM Account WHERE Name = 'Dee Tester'], 'an individual is named after themselves');
        for (Attendee__c a : rows) {
            Assert.isTrue(a.Ticket_Ready__c);
        }
        Assert.isNotNull(rows[1].Ticket_QR_Html__c, 'every other person gets their own code for their ticket email');
        Assert.isNotNull(rows[2].Ticket_QR_Html__c);
        Assert.areEqual(0, [SELECT COUNT() FROM Lead WHERE IsConverted = FALSE], 'every lead became a contact');
        Opportunity o = [SELECT StageName, Attendee_Links_Html__c, (SELECT ContactId FROM OpportunityContactRoles) FROM Opportunity LIMIT 1];
        Assert.areEqual('Confirmed', o.StageName);
        Assert.areEqual(3, o.OpportunityContactRoles.size());
        Assert.isTrue(o.Attendee_Links_Html__c.contains(GatherlyTicket.link(rows[2].Ticket_Token__c)), 'the booker\'s email lists everyone\'s ticket link');
    }

    @IsTest
    static void eachPersonsTicketPageShowsThemAndTheirOwnSeat() {
        GatherlyCheckout.Checkout co = GatherlyCheckout.startPayment(event(), group(), 3);
        Test.startTest();
        GatherlyCheckout.confirm(co.session.ref);
        Test.stopTest();
        Attendee__c dee = [SELECT Ticket_Token__c FROM Attendee__c WHERE First_Name__c = 'Dee'];
        GatherlyTicket.Info i = GatherlyTicket.info(dee.Ticket_Token__c);
        Assert.areEqual('VALID', i.state);
        Assert.areEqual('Dee Tester', i.guestName);
        Assert.areEqual('Bea Tester', i.bookedBy);
        Assert.areEqual('A3', i.seatLabels);
        Assert.areEqual(3, i.seats);
        Assert.isNotNull(i.qrRows);
    }

    @IsTest
    static void myEventsListsEveryoneWithTheirTicketOnceConfirmed() {
        GatherlyCheckout.Checkout co = GatherlyCheckout.startPayment(event(), group(), 3);
        String manage = co.result.manageToken;
        GatherlyMine.Booking held = GatherlyMine.forTokens(new List<String>{ manage }).bookings[0];
        Assert.areEqual(3, held.people.size());
        Assert.isNull(held.people[1].ticketToken, 'no tickets while it is only held');
        Test.startTest();
        GatherlyCheckout.confirm(co.session.ref);
        Test.stopTest();
        GatherlyMine.Booking done = GatherlyMine.forTokens(new List<String>{ manage }).bookings[0];
        Assert.areEqual('CONFIRMED', done.status);
        Assert.isTrue(done.people[0].isBooker);
        Assert.isFalse(done.people[0].isBooker == done.people[1].isBooker);
        Assert.isTrue(done.people[2].hasEmail);
        Assert.isNotNull(done.people[2].ticketToken);
        Assert.areEqual('A2', done.people[1].ticketNumber);
    }

    @IsTest
    static void theSiteNeedsThePhoneAndEveryonesDetails() {
        GatherlyService.Guest g = group();
        g.phone = null;
        try {
            GatherlyService.requireDetails(g, 3);
            Assert.fail('the booker needs a phone');
        } catch (GatherlyService.GatherlyException ex) {
            Assert.isTrue(ex.getMessage().contains('phone'));
        }
        g = group();
        g.others.remove(1);
        try {
            GatherlyService.requireDetails(g, 3);
            Assert.fail('three tickets need two more people');
        } catch (GatherlyService.GatherlyException ex) {
            Assert.isTrue(ex.getMessage().contains('all 3 people'));
        }
        GatherlyService.requireDetails(group(), 3);
        GatherlyService.Guest alone = person('Solo', 'solo@example.com', null);
        alone.phone = '+91 98765 43210';
        alone.others = new List<GatherlyService.Guest>();
        GatherlyService.requireDetails(alone, 1);
    }

    @IsTest
    static void everyonesNameAndEmailAreRequired() {
        GatherlyService.Guest g = group();
        g.others[1].lastName = null;
        try {
            GatherlyService.people(g, 3);
            Assert.fail('a name is needed');
        } catch (GatherlyService.GatherlyException ex) {
            Assert.isTrue(ex.getMessage().contains('person 3'), ex.getMessage());
        }
        g = group();
        g.others[0].email = 'not-an-email';
        try {
            GatherlyService.people(g, 3);
            Assert.fail('a given email must be valid');
        } catch (GatherlyService.GatherlyException ex) {
            Assert.isTrue(ex.getMessage().contains('person 2'), ex.getMessage());
        }
        g = group();
        g.others[1].email = null;
        try {
            GatherlyService.people(g, 3);
            Assert.fail('everyone needs an email');
        } catch (GatherlyService.GatherlyException ex) {
            Assert.isTrue(ex.getMessage().contains('person 3'), ex.getMessage());
        }
        Assert.areEqual(3, GatherlyService.people(group(), 3).size());
    }

    @IsTest
    static void anEmailCannotBeUsedForTwoPeople() {
        GatherlyService.Guest g = group();
        g.others[0].email = 'BEA@example.com';
        try {
            GatherlyService.people(g, 3);
            Assert.fail('the same email twice');
        } catch (GatherlyService.GatherlyException ex) {
            Assert.isTrue(ex.getMessage().contains('two people'), ex.getMessage());
        }
    }

    @IsTest
    static void aJobTitleOnlyBelongsToACompanyAttendee() {
        GatherlyService.Guest g = person('Gus', 'gus@example.com', null);
        g.jobTitle = 'Ignored';
        g.phone = '+91 98765 43210';
        Assert.isNull(GatherlyService.people(g, 1)[0].jobTitle);
    }

    @IsTest
    static void aWaitlistedGroupWaitsTogether() {
        // fill the event so the group lands on the waitlist
        GatherlyService.Guest booker = person('Fill', 'fill@example.com', null);
        Product2 e = GatherlyService.getEvent(event());
        Opportunity filler = GatherlyService.newBooking(e, GatherlyService.clean(booker), 'Confirmed', 15);
        GatherlyService.saveBooking(filler, e, false);
        List<String> all = GatherlyService.allSeats(e);
        GatherlyService.insertSeats(filler.Id, e.Id, all, false);
        Test.startTest();
        GatherlyService.Result r = GatherlyService.joinInterested(event(), group(), 3);
        Test.stopTest();
        Assert.areEqual('Interested', r.status);
        Assert.areEqual(3, [SELECT COUNT() FROM Attendee__c WHERE Booking__c = :r.registrationId], 'the whole group waits together');
    }
}
