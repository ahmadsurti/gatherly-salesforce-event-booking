/**
 * Tests for GatherlyRefunds, the per-person refund of tickets (see the class for the whole story).
 * Scenarios:
 *  - refunding one person of two: their seat is free again and their ticket is VOID, the other person keeps a valid ticket and the seat,
 *    the booking drops to one seat and stays Confirmed, the booker is told (Last_Refund_At__c), the case gets a comment with the payment id;
 *  - refunding the last person makes the booking Refunded;
 *  - a person cannot be refunded twice, nor can a stranger's attendee id be used, nor a booking that is not confirmed;
 *  - an event that has started cannot be refunded;
 *  - the freed seat goes to the waitlist at once;
 *  - the console methods need the custom permission Gatherly_Issue_Refunds.
 */
@IsTest
private class GatherlyRefundsTest {
    @TestSetup
    static void setup() {
        Venue__c v = new Venue__c(Name = 'Refund Hall', City__c = 'Surat', Country__c = 'India', Rows__c = 1, Seats_Per_Row__c = 3);
        insert v;
        insert new Product2(Is_Event__c = true, Name = 'Refund Night', Type_Name__c = 'Meetup', Status__c = 'Published', Venue__c = v.Id,
            Start__c = System.now().addDays(5), End__c = System.now().addDays(5).addHours(3), Ticket_Price__c = 500);
    }

    static Id event() {
        return [SELECT Id FROM Product2 WHERE Name = 'Refund Night'].Id;
    }

    static GatherlyService.Guest person(String first, String email) {
        GatherlyService.Guest g = new GatherlyService.Guest();
        g.firstName = first;
        g.lastName = 'Tester';
        g.email = email;
        return g;
    }

    /** A confirmed booking of two people (Ann the booker and Bob) and its Razorpay payment id. */
    static Opportunity twoPeople() {
        GatherlyService.Guest ann = person('Ann', 'ann@example.com');
        ann.others = new List<GatherlyService.Guest>{ person('Bob', 'bob@example.com') };
        GatherlyService.Result r = GatherlyService.bookTickets(event(), ann, 2);
        update new Opportunity(Id = r.registrationId, Gateway_Payment_Id__c = 'pay_test123');
        return [SELECT Id, StageName, Seats__c, Seat_Labels__c, Reference__c FROM Opportunity WHERE Id = :r.registrationId];
    }

    static Attendee__c attendee(Id booking, String first) {
        return [SELECT Id, Ticket_Token__c, Seat_Label__c, Refunded_On__c, Refund_Amount__c, Refund_Status__c FROM Attendee__c WHERE Booking__c = :booking AND First_Name__c = :first];
    }

    @IsTest
    static void refundingOnePersonFreesTheirSeatAndVoidsTheirTicket() {
        Opportunity o = twoPeople();
        Assert.areEqual('Confirmed', o.StageName);
        Case c = new Case(Subject = 'Refund Bob', Origin = 'Email', Booking__c = o.Id);
        insert c;
        Attendee__c bob = attendee(o.Id, 'Bob');
        Attendee__c ann = attendee(o.Id, 'Ann');
        GatherlyRefunds.Summary s = GatherlyRefunds.refundPeople(o.Id, new Set<Id>{ bob.Id }, c.Id);
        Assert.areEqual(1, s.tickets);
        Assert.areEqual(500, s.amount);
        Opportunity after = [SELECT StageName, Seats__c, Seat_Labels__c, Last_Refund_At__c, Last_Refund_Summary__c FROM Opportunity WHERE Id = :o.Id];
        Assert.areEqual('Confirmed', after.StageName);
        Assert.areEqual(1, after.Seats__c);
        Assert.areEqual(ann.Seat_Label__c, after.Seat_Labels__c, 'only Ann keeps a seat');
        Assert.isNotNull(after.Last_Refund_At__c, 'this starts the email to the booker');
        Assert.areEqual('1 ticket, INR 500.00', after.Last_Refund_Summary__c);
        Assert.areEqual(1, [SELECT COUNT() FROM Booked_Seat__c WHERE Opportunity__c = :o.Id]);
        Assert.areEqual(0, [SELECT COUNT() FROM Booked_Seat__c WHERE Opportunity__c = :o.Id AND Seat_Label__c = :bob.Seat_Label__c], 'Bob\'s seat is free again');
        Attendee__c bobAfter = attendee(o.Id, 'Bob');
        Assert.isNotNull(bobAfter.Refunded_On__c);
        Assert.areEqual(500, bobAfter.Refund_Amount__c);
        Assert.areEqual('Money to return', bobAfter.Refund_Status__c, 'the Razorpay payment still has to be refunded by hand');
        Assert.areEqual('VOID', GatherlyTicket.lookup(bob.Ticket_Token__c).state);
        Assert.areEqual('VALID', GatherlyTicket.lookup(ann.Ticket_Token__c).state);
        CaseComment note = [SELECT CommentBody, IsPublished FROM CaseComment WHERE ParentId = :c.Id];
        Assert.isFalse(note.IsPublished);
        Assert.isTrue(note.CommentBody.contains('pay_test123'));
        Assert.isTrue(note.CommentBody.contains('Bob'));
    }

    @IsTest
    static void refundingTheLastPersonMakesTheBookingRefunded() {
        Opportunity o = twoPeople();
        GatherlyRefunds.refundPeople(o.Id, new Set<Id>{ attendee(o.Id, 'Ann').Id, attendee(o.Id, 'Bob').Id }, null);
        Opportunity after = [SELECT StageName, Seats__c FROM Opportunity WHERE Id = :o.Id];
        Assert.areEqual('Refunded', after.StageName);
        Assert.areEqual(0, after.Seats__c);
        Assert.areEqual(0, [SELECT Seats_Booked__c FROM Product2 WHERE Id = :event()].Seats_Booked__c, 'the event counts follow');
    }

    @IsTest
    static void aPersonIsRefundedOnlyOnce() {
        Opportunity o = twoPeople();
        Id bob = attendee(o.Id, 'Bob').Id;
        GatherlyRefunds.refundPeople(o.Id, new Set<Id>{ bob }, null);
        try {
            GatherlyRefunds.refundPeople(o.Id, new Set<Id>{ bob }, null);
            Assert.fail('a second refund must be refused');
        } catch (GatherlyService.GatherlyException e) {
            Assert.isTrue(e.getMessage().contains('already refunded'));
        }
        Assert.areEqual(1, [SELECT Seats__c FROM Opportunity WHERE Id = :o.Id].Seats__c);
    }

    @IsTest
    static void aStrangersAttendeeCannotBeUsed() {
        Opportunity o = twoPeople();
        GatherlyService.Result other = GatherlyService.bookTickets(event(), person('Cy', 'cy@example.com'), 1);
        Id cy = attendee(other.registrationId, 'Cy').Id;
        try {
            GatherlyRefunds.refundPeople(o.Id, new Set<Id>{ cy }, null);
            Assert.fail('someone from another booking must be refused');
        } catch (GatherlyService.GatherlyException e) {
            Assert.isTrue(e.getMessage().contains('not on this booking'));
        }
        Assert.isNull(attendee(other.registrationId, 'Cy').Refunded_On__c);
    }

    @IsTest
    static void nothingIsRefundedAfterTheEventStarts() {
        Opportunity o = twoPeople();
        update new Product2(Id = event(), Start__c = System.now().addMinutes(-30), End__c = System.now().addHours(2));
        try {
            GatherlyRefunds.refundPeople(o.Id, new Set<Id>{ attendee(o.Id, 'Bob').Id }, null);
            Assert.fail('the event has started');
        } catch (GatherlyService.GatherlyException e) {
            Assert.isTrue(e.getMessage().contains('already started'));
        }
    }

    @IsTest
    static void aBookingThatIsNotConfirmedCannotBeRefunded() {
        Opportunity o = twoPeople();
        update new Opportunity(Id = o.Id, StageName = 'Expired');
        try {
            GatherlyRefunds.refundPeople(o.Id, new Set<Id>{ attendee(o.Id, 'Bob').Id }, null);
            Assert.fail('only a confirmed booking');
        } catch (GatherlyService.GatherlyException e) {
            Assert.isTrue(e.getMessage().contains('Only a confirmed booking'));
        }
        try {
            GatherlyRefunds.refundPeople(o.Id, new Set<Id>(), null);
            Assert.fail('nobody chosen');
        } catch (GatherlyService.GatherlyException e) {
            Assert.isTrue(e.getMessage().contains('at least one'));
        }
    }

    @IsTest
    static void aRefundedSeatGoesToTheWaitlistAtOnce() {
        // a 3 seat event: Ann and Bob book two, Cy takes the last one, Dee joins the waitlist
        Opportunity o = twoPeople();
        GatherlyService.bookTickets(event(), person('Cy', 'cy@example.com'), 1);
        GatherlyService.Result dee = GatherlyService.joinInterested(event(), person('Dee', 'dee@example.com'), 1);
        Assert.areEqual('Interested', [SELECT StageName FROM Opportunity WHERE Id = :dee.registrationId].StageName);
        GatherlyRefunds.refundPeople(o.Id, new Set<Id>{ attendee(o.Id, 'Bob').Id }, null);
        Opportunity offered = [SELECT StageName, Waitlist_Offer__c FROM Opportunity WHERE Id = :dee.registrationId];
        Assert.areEqual('Approved', offered.StageName, 'the freed seat is offered to Dee');
        Assert.isTrue(offered.Waitlist_Offer__c);
    }

    @IsTest
    static void theConsoleMethodsNeedThePermission() {
        Opportunity o = twoPeople();
        Case c = new Case(Subject = 'Refund', Origin = 'Email', Booking__c = o.Id);
        insert c;
        // no one in a test has the custom permission unless it is assigned, so the console calls must refuse
        try {
            GatherlyRefunds.forCase(c.Id);
            Assert.fail('forCase needs Gatherly_Issue_Refunds');
        } catch (AuraHandledException e) {
            Assert.isTrue(e.getMessage().contains('permission') || e.getMessage().contains('Script-thrown'), e.getMessage());
        }
        try {
            GatherlyRefunds.refund(c.Id, new List<Id>{ attendee(o.Id, 'Bob').Id });
            Assert.fail('refund needs Gatherly_Issue_Refunds');
        } catch (AuraHandledException e) {
            Assert.isNull(attendee(o.Id, 'Bob').Refunded_On__c, 'nothing was refunded');
        }
    }

    // ---- the guest's own refund (My events)

    static String manageToken(Id booking) {
        return [SELECT Manage_Token__c FROM Opportunity WHERE Id = :booking].Manage_Token__c;
    }

    @IsTest
    static void aGuestRefundNeedsTheEmailedLinkAndWorksOnce() {
        Opportunity o = twoPeople();
        Attendee__c bob = attendee(o.Id, 'Bob');
        GatherlyRefunds.requestByGuest(manageToken(o.Id), new List<String>{ bob.Ticket_Token__c });
        Opportunity asked = [SELECT Refund_Token__c, Refund_Link__c, Refund_Token_Expires__c, Seats__c FROM Opportunity WHERE Id = :o.Id];
        Assert.isNotNull(asked.Refund_Token__c);
        Assert.isTrue(asked.Refund_Link__c.endsWith('?refund=' + asked.Refund_Token__c), 'the link is what the email carries');
        Assert.areEqual(2, asked.Seats__c, 'asking refunds nothing');
        Assert.isNull(attendee(o.Id, 'Bob').Refunded_On__c);

        GatherlyRefunds.Offer offer = GatherlyRefunds.offerFor(asked.Refund_Token__c);
        Assert.areEqual(1, offer.people.size());
        Assert.areEqual(500, offer.amount);

        GatherlyRefunds.Summary s = GatherlyRefunds.confirmByGuest(asked.Refund_Token__c);
        Assert.areEqual(1, s.tickets);
        Assert.isNotNull(attendee(o.Id, 'Bob').Refunded_On__c);
        Opportunity done = [SELECT Refund_Token__c, Refund_Link__c, Seats__c FROM Opportunity WHERE Id = :o.Id];
        Assert.isNull(done.Refund_Token__c, 'one-time: the link is cleared');
        Assert.isNull(done.Refund_Link__c);
        Assert.areEqual(1, done.Seats__c);
        Case money = [SELECT Topic__c, Origin, Subject, Description FROM Case WHERE Booking__c = :o.Id];
        Assert.areEqual('Payments', money.Topic__c, 'the Payments team gets the money to return');
        Assert.isTrue(money.Description.contains('pay_test123'));
        try {
            GatherlyRefunds.confirmByGuest(asked.Refund_Token__c);
            Assert.fail('the link works only once');
        } catch (GatherlyService.GatherlyException e) {
            Assert.isTrue(e.getMessage().contains('not valid any more'));
        }
    }

    @IsTest
    static void aGuestRequestIsCheckedLikeAnyRefund() {
        Opportunity o = twoPeople();
        Attendee__c bob = attendee(o.Id, 'Bob');
        for (List<String> bad : new List<List<String>>{ null, new List<String>(), new List<String>{ 'x'.repeat(32) } }) {
            try {
                GatherlyRefunds.requestByGuest(manageToken(o.Id), bad);
                Assert.fail('nobody, or a ticket from nowhere, must be refused');
            } catch (GatherlyService.GatherlyException e) {
                Assert.isNotNull(e.getMessage());
            }
        }
        try {
            GatherlyRefunds.requestByGuest('too short', new List<String>{ bob.Ticket_Token__c });
            Assert.fail('a wrong booking secret');
        } catch (GatherlyService.GatherlyException e) {
            Assert.isNotNull(e.getMessage());
        }
        update new Product2(Id = event(), Start__c = System.now().addMinutes(-5), End__c = System.now().addHours(2));
        try {
            GatherlyRefunds.requestByGuest(manageToken(o.Id), new List<String>{ bob.Ticket_Token__c });
            Assert.fail('the event has started');
        } catch (GatherlyService.GatherlyException e) {
            Assert.isTrue(e.getMessage().contains('already started'));
        }
        Assert.isNull([SELECT Refund_Token__c FROM Opportunity WHERE Id = :o.Id].Refund_Token__c);
    }

    @IsTest
    static void anExpiredRefundLinkIsRefused() {
        Opportunity o = twoPeople();
        GatherlyRefunds.requestByGuest(manageToken(o.Id), new List<String>{ attendee(o.Id, 'Bob').Ticket_Token__c });
        Opportunity asked = [SELECT Refund_Token__c FROM Opportunity WHERE Id = :o.Id];
        update new Opportunity(Id = o.Id, Refund_Token_Expires__c = System.now().addMinutes(-1));
        try {
            GatherlyRefunds.offerFor(asked.Refund_Token__c);
            Assert.fail('the link ran out');
        } catch (GatherlyService.GatherlyException e) {
            Assert.isTrue(e.getMessage().contains('not valid any more'));
        }
        Assert.isNull(attendee(o.Id, 'Bob').Refunded_On__c);
    }

    @IsTest
    static void myEventsShowsWhoCanBeRefundedAndWhoWas() {
        Opportunity o = twoPeople();
        GatherlyMine.Booking before = GatherlyMine.forTokens(new List<String>{ manageToken(o.Id) }).bookings[0];
        Assert.isTrue(before.canRefund);
        Assert.areEqual('CONFIRMED', before.status);
        GatherlyRefunds.refundPeople(o.Id, new Set<Id>{ attendee(o.Id, 'Bob').Id }, null);
        GatherlyMine.Booking mid = GatherlyMine.forTokens(new List<String>{ manageToken(o.Id) }).bookings[0];
        Assert.isTrue(mid.canRefund, 'Ann can still be refunded');
        Assert.isTrue(mid.people[1].refunded);
        Assert.isNull(mid.people[1].ticketToken, 'a refunded ticket is not handed out');
        GatherlyRefunds.refundPeople(o.Id, new Set<Id>{ attendee(o.Id, 'Ann').Id }, null);
        GatherlyMine.Booking after = GatherlyMine.forTokens(new List<String>{ manageToken(o.Id) }).bookings[0];
        Assert.areEqual('REFUNDED', after.status);
        Assert.isFalse(after.canRefund);
    }
}
