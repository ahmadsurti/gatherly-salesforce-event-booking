/**
 * A person's ticket. Every person on a booking (Attendee__c) has a secret Ticket_Token__c; the booker's is the booking's own. When a
 * booking becomes Confirmed the booking gets its QR code for the confirmation email, and each other attendee with an email gets theirs
 * (GatherlyAttendees.confirm) (Ticket_QR_Html__c, drawn by GatherlyQr as a table, so there is no picture file to host: a site guest can
 * create files but not publish them). The email links to the ticket page: the site opens ?ticket=<token> and draws the same code
 * full size, ready to be scanned at the door. The code holds that same link, so a phone camera is all the door staff need.
 *
 * Who calls it: GatherlyOpportunityTrigger (stamp), GatherlyAttendees (qrHtml, link), GatherlySiteController.ticket (info, for the
 * ticket page and the screen shown right after payment) and GatherlyCalendar (lookup). It calls GatherlyQr (the code) and
 * GatherlyCalendar (the calendar and map links shown on the ticket).
 */
public without sharing class GatherlyTicket {
    // the public site address; every emailed link and the QR code are built from it, so change it here if the site moves
    public static final String SITE = 'https://orgfarm-f671cb47f6-dev-ed.develop.my.site.com/gatherly/';
    private static final Integer EMAIL_MODULE_PX = 4; // 49 modules x 4 = 196 px wide
    private static final Integer MAX_CODES_PER_TRANSACTION = 20; // a code takes about 0.15 s of CPU; a data load must not time out
    private static Integer made = 0;

    public class Info {
        @AuraEnabled
        public String state; // VALID | VOID (booking no longer confirmed) | INVALID (unknown link)
        @AuraEnabled
        public String reference;
        @AuraEnabled
        public String guestName;
        @AuraEnabled
        public String eventName;
        @AuraEnabled
        public Datetime eventStart;
        @AuraEnabled
        public Datetime eventEnd;
        @AuraEnabled
        public String venueName;
        @AuraEnabled
        public String address; // "Street, City" for the door, or just the city when the venue has no street
        @AuraEnabled
        public String googleUrl; // add to Google Calendar
        @AuraEnabled
        public String icsUrl; // add to Apple / Outlook calendar (GatherlyCalendar serves the file)
        @AuraEnabled
        public String mapUrl; // directions: the organizer's Google Maps link, else a search for the venue
        @AuraEnabled
        public String bookedBy; // the booker, shown when the ticket is someone else's
        @AuraEnabled
        public Integer seats; // tickets on the whole booking
        @AuraEnabled
        public String seatLabels; // this person's ticket number
        @AuraEnabled
        public Boolean isVip;
        @AuraEnabled
        public List<String> qrRows; // one line of 0 and 1 per row of the code; the page draws it
    }

    /** The ticket page address for a token. The QR code holds exactly this link. */
    public static String link(String token) {
        return SITE + '?ticket=' + token;
    }

    /**
     * Before save: every confirmed booking gets its token, and its email code if it has none yet. It runs BEFORE save so these are part of
     * the same save that sets the stage to Confirmed, and the confirmation email flow (which runs after save) can already use them.
     */
    public static void stamp(List<Opportunity> rows) {
        for (Opportunity o : rows) {
            if (o.StageName != 'Confirmed') {
                continue;
            }
            if (String.isBlank(o.Ticket_Token__c)) {
                o.Ticket_Token__c = GatherlyPayments.token();
            }
            if (String.isBlank(o.Ticket_QR_Html__c)) {
                o.Ticket_QR_Html__c = qrHtml(o.Ticket_Token__c);
            }
        }
    }

    /** The QR code as an email table, or null if it cannot be drawn (the email then has the link, and the next save tries again). */
    public static String qrHtml(String token) {
        if (made >= MAX_CODES_PER_TRANSACTION) {
            return null;
        }
        made++;
        try {
            return GatherlyQr.html(GatherlyQr.encode(link(token)), EMAIL_MODULE_PX);
        } catch (Exception ex) {
            System.debug(LoggingLevel.WARN, 'Ticket QR failed: ' + ex.getMessage());
            return null;
        }
    }

    /** What the ticket page shows. Read only: opening a ticket never changes the booking. */
    public static Info info(String token) {
        Info i = lookup(token);
        if (i.state == 'VALID') {
            i.qrRows = GatherlyQr.rows(GatherlyQr.encode(link(token)));
        }
        return i;
    }

    /** The same without the QR code (which costs CPU): enough for a calendar file. */
    public static Info lookup(String token) {
        Info i = new Info();
        if (String.isBlank(token) || token.length() < 20) {
            i.state = 'INVALID';
            return i;
        }
        // a ticket is looked up by its Attendee__c token (the booker is person 1 and shares the booking's token)
        List<Attendee__c> rows = [
            SELECT
                First_Name__c, Last_Name__c, Seat_Label__c, Refunded_On__c, Booking__r.Reference__c, Booking__r.StageName, Booking__r.Seats__c, Booking__r.Is_VIP__c,
                Booking__r.Guest_First_Name__c, Booking__r.Guest_Last_Name__c, Booking__r.Event__r.Name, Booking__r.Event__r.Start__c,
                Booking__r.Event__r.End__c, Booking__r.Event__r.Map_Link__c, Booking__r.Event__r.Venue__r.Name, Booking__r.Event__r.Venue__r.City__c,
                Booking__r.Event__r.Venue__r.Address__c
            FROM Attendee__c
            WHERE Ticket_Token__c = :token
            WITH SYSTEM_MODE
            LIMIT 1
        ];
        if (rows.isEmpty()) {
            i.state = 'INVALID';
            return i;
        }
        Attendee__c a = rows[0];
        Opportunity o = a.Booking__r;
        // the ticket follows the booking: if the booking stops being Confirmed, or this person was refunded, the same link shows VOID
        i.state = o.StageName == 'Confirmed' && a.Refunded_On__c == null ? 'VALID' : 'VOID';
        i.reference = o.Reference__c;
        i.guestName = ((a.First_Name__c == null ? '' : a.First_Name__c) + ' ' + (a.Last_Name__c == null ? '' : a.Last_Name__c)).trim();
        i.bookedBy = (o.Guest_First_Name__c + ' ' + o.Guest_Last_Name__c).trim();
        i.eventName = o.Event__r.Name;
        i.eventStart = o.Event__r.Start__c;
        i.eventEnd = o.Event__r.End__c;
        Venue__c v = o.Event__r.Venue__r;
        i.venueName = v.Name;
        i.address = String.isBlank(v.Address__c) ? v.City__c : v.Address__c + ', ' + v.City__c;
        i.seats = o.Seats__c == null ? 1 : o.Seats__c.intValue();
        i.seatLabels = a.Seat_Label__c;
        i.isVip = o.Is_VIP__c == true;
        i.mapUrl = GatherlyCalendar.mapUrl(i, o.Event__r.Map_Link__c); // first: the calendar entry carries it
        i.googleUrl = GatherlyCalendar.googleUrl(i, link(token));
        i.icsUrl = GatherlyCalendar.icsUrl(token);
        return i;
    }
}
