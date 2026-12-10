/**
 * Tests for GatherlyTicket (the ticket token, link, QR code and ticket page) and GatherlyCalendar (calendar and map links, .ics file
 * and its REST endpoint). Scenarios:
 *  - a confirmed booking gets a token and a working link, which never changes on later saves; an unconfirmed booking has no ticket;
 *  - the email QR code is stored on the booking and holds the ticket link;
 *  - the ticket page shows the booking, and shows VOID once the booking is no longer Confirmed; unknown or short tokens are INVALID;
 *  - the ticket carries calendar and map links; the organizer's map link is used exactly, and a link that is not https is never used;
 *  - the .ics file is one event with two reminders and escaped, folded text, and is served only for a valid ticket.
 */
@IsTest
private class GatherlyTicketTest {
    private static final String CRLF = '\r\n';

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
    static void theTicketCarriesCalendarAndMapLinks() {
        GatherlyService.Result r = GatherlyService.bookTickets(event(), guest(), 1);
        String token = [SELECT Ticket_Token__c FROM Opportunity WHERE Id = :r.registrationId].Ticket_Token__c;
        GatherlyTicket.Info i = GatherlyTicket.info(token);
        Assert.areEqual('Surat', i.address, 'a venue with no street shows just its city');
        Assert.isTrue(i.googleUrl.startsWith('https://calendar.google.com/calendar/render?action=TEMPLATE&text=Ticket+Night&dates='), i.googleUrl);
        Assert.isTrue(i.icsUrl.endsWith('/services/apexrest/gatherly/calendar?token=' + token), i.icsUrl);
        Assert.isTrue(i.mapUrl.startsWith('https://www.google.com/maps/search/?api=1&query=Ticket+Hall'), i.mapUrl);
    }

    @IsTest
    static void theOrganizersMapLinkIsTheExactPlaceInEveryCalendarAndDirectionsLink() {
        String pasted = 'https://maps.app.goo.gl/AbC123';
        update new Product2(Id = event(), Map_Link__c = pasted);
        GatherlyService.Result r = GatherlyService.bookTickets(event(), guest(), 1);
        String token = [SELECT Ticket_Token__c FROM Opportunity WHERE Id = :r.registrationId].Ticket_Token__c;
        GatherlyTicket.Info i = GatherlyTicket.info(token);
        Assert.areEqual(pasted, i.mapUrl, 'Directions opens the very place');
        Assert.isTrue(i.googleUrl.contains(EncodingUtil.urlEncode(pasted, 'UTF-8')), 'the Google Calendar entry carries the map link');
        Assert.isTrue(i.googleUrl.contains(EncodingUtil.urlEncode(GatherlyTicket.link(token), 'UTF-8')), 'and the ticket link');
        String ics = GatherlyCalendar.ics(i, GatherlyTicket.link(token)).replace(CRLF + ' ', ''); // unfold the long lines
        Assert.isTrue(ics.contains('Directions: ' + pasted), 'the calendar file too');
        Assert.isTrue(ics.contains('Your ticket: ' + GatherlyTicket.link(token)));
    }

    @IsTest
    static void aMapLinkThatIsNotHttpsIsNeverUsed() {
        GatherlyTicket.Info i = new GatherlyTicket.Info();
        i.venueName = 'Hall';
        i.address = 'Surat';
        Assert.isTrue(GatherlyCalendar.mapUrl(i, 'javascript:alert(1)').startsWith('https://www.google.com/maps/search/'));
        Assert.isTrue(GatherlyCalendar.mapUrl(i, '').startsWith('https://www.google.com/maps/search/'));
        Assert.isTrue(GatherlyCalendar.mapUrl(i, null).startsWith('https://www.google.com/maps/search/'));
    }

    @IsTest
    static void theCalendarFileIsOneEventWithRemindersAndEscapedText() {
        GatherlyService.Result r = GatherlyService.bookTickets(event(), guest(), 1);
        String token = [SELECT Ticket_Token__c FROM Opportunity WHERE Id = :r.registrationId].Ticket_Token__c;
        String ics = GatherlyCalendar.ics(GatherlyTicket.lookup(token), GatherlyTicket.link(token));
        Assert.isTrue(ics.startsWith('BEGIN:VCALENDAR\r\n') && ics.endsWith('END:VCALENDAR\r\n'));
        Assert.areEqual(1, ics.countMatches('BEGIN:VEVENT'));
        Assert.areEqual(2, ics.countMatches('BEGIN:VALARM'));
        Assert.isTrue(ics.contains('SUMMARY:Ticket Night\r\n'));
        Assert.isTrue(ics.contains('LOCATION:Ticket Hall\\, Surat'), 'a comma inside a field is escaped');
        for (String line : ics.split('\r\n')) {
            Assert.isTrue(line.length() <= 75, 'long lines are folded: ' + line);
        }
    }

    @IsTest
    static void theCalendarFileIsServedOnlyForAValidTicket() {
        GatherlyService.Result r = GatherlyService.bookTickets(event(), guest(), 1);
        String token = [SELECT Ticket_Token__c FROM Opportunity WHERE Id = :r.registrationId].Ticket_Token__c;
        RestContext.request = new RestRequest();
        RestContext.response = new RestResponse();
        RestContext.request.params.put('token', token);
        GatherlyCalendar.download();
        Assert.isTrue(RestContext.response.responseBody.toString().contains('BEGIN:VEVENT'));
        Assert.areEqual('text/calendar; charset=utf-8', RestContext.response.headers.get('Content-Type'));

        RestContext.response = new RestResponse();
        RestContext.request.params.put('type', 'google');
        GatherlyCalendar.download();
        Assert.areEqual(302, RestContext.response.statusCode);
        Assert.isTrue(RestContext.response.headers.get('Location').startsWith('https://calendar.google.com/'));

        RestContext.response = new RestResponse();
        RestContext.request.params.put('type', 'map');
        GatherlyCalendar.download();
        Assert.isTrue(RestContext.response.headers.get('Location').startsWith('https://www.google.com/maps/'));

        RestContext.response = new RestResponse();
        RestContext.request.params.put('token', 'nope');
        GatherlyCalendar.download();
        Assert.areEqual(404, RestContext.response.statusCode);
    }

    @IsTest
    static void unknownOrShortTokensAreInvalid() {
        Assert.areEqual('INVALID', GatherlyTicket.info(null).state);
        Assert.areEqual('INVALID', GatherlyTicket.info('abc').state);
        Assert.areEqual('INVALID', GatherlyTicket.info(GatherlyPayments.token()).state, 'well formed but unknown');
    }
}
