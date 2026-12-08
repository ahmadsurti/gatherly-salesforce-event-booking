/**
 * The ticket of a confirmed booking. When a booking becomes Confirmed it gets a secret Ticket_Token__c and its QR code for the
 * confirmation email (Ticket_QR_Html__c, drawn by GatherlyQr as a table, so there is no picture file to host: a site guest can
 * create files but not publish them). The email links to the ticket page: the site opens ?ticket=<token> and draws the same code
 * full size, ready to be scanned at the door. The code holds that same link, so a phone camera is all the door staff need.
 */
public without sharing class GatherlyTicket {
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
        public String venue;
        @AuraEnabled
        public Integer seats;
        @AuraEnabled
        public String seatLabels;
        @AuraEnabled
        public Boolean isVip;
        @AuraEnabled
        public List<String> qrRows; // one line of 0 and 1 per row of the code; the page draws it
    }

    public static String link(String token) {
        return SITE + '?ticket=' + token;
    }

    /** Before save: every confirmed booking gets its token, and its email code if it has none yet. */
    public static void stamp(List<Opportunity> rows) {
        for (Opportunity o : rows) {
            if (o.StageName != 'Confirmed') {
                continue;
            }
            if (String.isBlank(o.Ticket_Token__c)) {
                o.Ticket_Token__c = GatherlyPayments.token();
            }
            if (String.isBlank(o.Ticket_QR_Html__c) && made < MAX_CODES_PER_TRANSACTION) {
                made++;
                try {
                    o.Ticket_QR_Html__c = GatherlyQr.html(GatherlyQr.encode(link(o.Ticket_Token__c)), EMAIL_MODULE_PX);
                } catch (Exception ex) {
                    // the booking must still save: the email then has the link, and the next save of the booking tries again
                    System.debug(LoggingLevel.WARN, 'Ticket QR failed: ' + ex.getMessage());
                }
            }
        }
    }

    /** What the ticket page shows. Read only: opening a ticket never changes the booking. */
    public static Info info(String token) {
        Info i = new Info();
        if (String.isBlank(token) || token.length() < 20) {
            i.state = 'INVALID';
            return i;
        }
        List<Opportunity> rows = [
            SELECT
                Reference__c, StageName, Seats__c, Seat_Labels__c, Is_VIP__c, Guest_First_Name__c, Guest_Last_Name__c,
                Event__r.Name, Event__r.Start__c, Event__r.Venue__r.Name, Event__r.Venue__r.City__c
            FROM Opportunity
            WHERE Ticket_Token__c = :token
            WITH SYSTEM_MODE
            LIMIT 1
        ];
        if (rows.isEmpty()) {
            i.state = 'INVALID';
            return i;
        }
        Opportunity o = rows[0];
        i.state = o.StageName == 'Confirmed' ? 'VALID' : 'VOID';
        i.reference = o.Reference__c;
        i.guestName = (o.Guest_First_Name__c + ' ' + o.Guest_Last_Name__c).trim();
        i.eventName = o.Event__r.Name;
        i.eventStart = o.Event__r.Start__c;
        i.venue = o.Event__r.Venue__r.Name + ', ' + o.Event__r.Venue__r.City__c;
        i.seats = o.Seats__c == null ? 1 : o.Seats__c.intValue();
        i.seatLabels = o.Seat_Labels__c;
        i.isVip = o.Is_VIP__c == true;
        if (i.state == 'VALID') {
            i.qrRows = GatherlyQr.rows(GatherlyQr.encode(link(token)));
        }
        return i;
    }
}
