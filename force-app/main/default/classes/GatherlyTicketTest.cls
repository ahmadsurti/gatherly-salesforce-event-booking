@IsTest
private class GatherlyTicketTest {
    @TestSetup
    static void setup() {
        Venue__c v = new Venue__c(Name = 'Ticket Hall', City__c = 'Surat', Rows__c = 2, Seats_Per_Row__c = 5);
        insert v;
        insert new Product2(
            Is_Event__c = true, Name = 'Ticket Night', Type_Name__c = 'Meetup', Status__c = 'Published', Venue__c = v.Id,
            Start__c = System.now().addDays(5), End__c = System.now().addDays(5).addHours(3)
        );
    }

    static Id event() {
        return [SELECT Id FROM Product2 WHERE Name = 'Ticket Night'].Id;
    }

    static GatherlyService.Guest guest() {
        GatherlyService.Guest g = new GatherlyService.Guest();
        g.firstName = 'Tia';
        g.lastName = 'Door';
        g.email = 'tia@example.com';
        g.phone = '+91 98765 43210';
        g.company = 'DoorCo';
        return g;
    }

    @IsTest
    static void aConfirmedBookingGetsATokenAndAWorkingLink() {
        GatherlyService.Result r = GatherlyService.bookTickets(event(), guest(), 2);
        Opportunity o = [SELECT Ticket_Token__c, Ticket_Link__c FROM Opportunity WHERE Id = :r.registrationId];
        Assert.areEqual(32, o.Ticket_Token__c.length());
        Assert.areEqual(GatherlyTicket.link(o.Ticket_Token__c), o.Ticket_Link__c, 'the formula and the code must agree: the QR holds this link');
    }

    @IsTest
    static void aBookingThatIsNotConfirmedHasNoTicket() {
        Product2 e = GatherlyService.getEvent(event());
        Opportunity o = GatherlyService.newBooking(e, GatherlyService.clean(guest()), 'Pending Payment', 1);
        insert o;
        Assert.isNull([SELECT Ticket_QR_Html__c FROM Opportunity WHERE Id = :o.Id].Ticket_QR_Html__c, 'no code is drawn before payment');
        o.StageName = 'Confirmed';
        update o;
        Assert.isNotNull([SELECT Ticket_QR_Html__c FROM Opportunity WHERE Id = :o.Id].Ticket_QR_Html__c, 'the ticket appears when it is paid');
    }

    @IsTest
    static void theTokenNeverChangesOnLaterSaves() {
        GatherlyService.Result r = GatherlyService.bookTickets(event(), guest(), 1);
        String first = [SELECT Ticket_Token__c FROM Opportunity WHERE Id = :r.registrationId].Ticket_Token__c;
        update new Opportunity(Id = r.registrationId, Guest_Company__c = 'Changed');
        Assert.areEqual(first, [SELECT Ticket_Token__c FROM Opportunity WHERE Id = :r.registrationId].Ticket_Token__c);
    }

    @IsTest
    static void theEmailCodeIsStoredOnTheBookingAndHoldsTheTicketLink() {
        GatherlyService.Result r = GatherlyService.bookTickets(event(), guest(), 1);
        Opportunity o = [SELECT Ticket_Token__c, Ticket_QR_Html__c FROM Opportunity WHERE Id = :r.registrationId];
        Assert.isTrue(o.Ticket_QR_Html__c.startsWith('<table'), 'the email shows it as a table');
        Assert.areEqual(49, o.Ticket_QR_Html__c.countMatches('<tr>'), '41 rows of modules and a 4 module border on each side');
        Assert.isTrue(o.Ticket_QR_Html__c.length() < 90000, 'after the rich text cleaner adds its attributes it is about 65 KB: under the 128 KB field limit and the 102 KB email clip of Gmail');
        Assert.isNotNull(GatherlyTicket.info(o.Ticket_Token__c).qrRows, 'the page draws the same code');
    }

    @IsTest
    static void ticketPageShowsTheBookingAndOnlyTheBooking() {
        GatherlyService.Result r = GatherlyService.bookTickets(event(), guest(), 2);
        Opportunity o = [SELECT Ticket_Token__c FROM Opportunity WHERE Id = :r.registrationId];
        GatherlyTicket.Info i = GatherlyTicket.info(o.Ticket_Token__c);
        Assert.areEqual('VALID', i.state);
        Assert.areEqual(r.reference, i.reference);
        Assert.areEqual('Tia Door', i.guestName);
        Assert.areEqual('Ticket Night', i.eventName);
        Assert.areEqual('Ticket Hall, Surat', i.venue);
        Assert.areEqual(2, i.seats);
        Assert.areEqual('A1', i.seatLabels, 'the booker is person 1, so ticket A1');
        Assert.isFalse(i.isVip);
    }

    @IsTest
    static void aTicketStopsBeingValidWhenTheBookingIsNoLongerConfirmed() {
        GatherlyService.Result r = GatherlyService.bookTickets(event(), guest(), 1);
        Opportunity o = [SELECT Ticket_Token__c FROM Opportunity WHERE Id = :r.registrationId];
        update new Opportunity(Id = o.Id, StageName = 'Expired');
        Assert.areEqual('VOID', GatherlyTicket.info(o.Ticket_Token__c).state);
    }

    @IsTest
    static void unknownOrShortTokensAreInvalid() {
        Assert.areEqual('INVALID', GatherlyTicket.info(null).state);
        Assert.areEqual('INVALID', GatherlyTicket.info('abc').state);
        Assert.areEqual('INVALID', GatherlyTicket.info(GatherlyPayments.token()).state, 'well formed but unknown');
    }
}
