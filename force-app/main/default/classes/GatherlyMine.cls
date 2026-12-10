/**
 * "My events" without a login. A booking can only be listed by the secret made for it (Manage_Token__c), never by an email address:
 *   - the guest's own device keeps the secrets of the bookings made on it, and asks for exactly those (forTokens);
 *   - a new device types an email and is sent a one-time link, to that address only (requestLink, then the "My events link" flow);
 *   - opening the link hands that device the secrets of every booking made with the address (openLink), and the link stops working.
 * Typing an email therefore reveals nothing: the answer is the same whether or not the address has booked.
 *
 * Who calls it: GatherlySiteController.myBookings, sendMyEventsLink and openMyEventsLink (the My events screens of gatherlySite), and
 * GatherlyOpportunityTrigger (stamp). The email itself is sent by the flow Gatherly_Opp_My_Events_Link when Access_Link_Token__c
 * changes. Its statuses mirror the stages in GatherlyCheckout and GatherlyWaitlist.
 */
public without sharing class GatherlyMine {
    @TestVisible
    private static final Integer LINK_MINUTES = 30; // how long an emailed link works
    @TestVisible
    private static final Integer COOLDOWN_MINUTES = 10; // how often one address may ask for a link
    // the most bookings one request may ask for
    private static final Integer MAX_TOKENS = 30;

    public class Booking {
        @AuraEnabled
        public String manageToken;
        @AuraEnabled
        public String reference;
        @AuraEnabled
        public String guestEmail;
        @AuraEnabled
        public Id eventId;
        @AuraEnabled
        public String eventName;
        @AuraEnabled
        public Datetime eventStart;
        @AuraEnabled
        public String venue;
        @AuraEnabled
        public Boolean eventOver;
        @AuraEnabled
        public Integer seats;
        @AuraEnabled
        public String seatLabels;
        @AuraEnabled
        public Boolean isVip;
        // CONFIRMED | OFFER | APPROVED | HOLD | WAITLIST | REQUESTED | EXPIRED | REJECTED | REFUNDED
        @AuraEnabled
        public String status;
        @AuraEnabled
        public Integer position; // place in line, for WAITLIST
        @AuraEnabled
        public Datetime deadline; // pay-by time (OFFER, APPROVED) or the end of the seat hold (HOLD)
        @AuraEnabled
        public String payToken; // when there is a live pay link to open
        @AuraEnabled
        public String ticketToken; // when confirmed
        @AuraEnabled
        public Boolean canRefund; // confirmed, the event has not started and someone is left to refund
        @AuraEnabled
        public List<Person> people = new List<Person>();
    }

    /** One person on a booking, with their own ticket once the booking is confirmed. */
    public class Person {
        @AuraEnabled
        public String name;
        @AuraEnabled
        public String ticketNumber;
        @AuraEnabled
        public String ticketToken; // only when the booking is confirmed
        @AuraEnabled
        public Boolean isBooker;
        @AuraEnabled
        public Boolean hasEmail; // a person with an email was sent their own ticket
        @AuraEnabled
        public Boolean refunded; // this person's ticket was refunded (it no longer works)
    }

    public class Mine {
        @AuraEnabled
        public Boolean ok = true;
        @AuraEnabled
        public List<Booking> bookings = new List<Booking>();
    }

    /** Secret for every new booking (an unguessable 32 characters, like the pay and ticket tokens). */
    public static void stamp(List<Opportunity> opps) {
        for (Opportunity o : opps) {
            if (o.Event__c != null && String.isBlank(o.Manage_Token__c)) {
                o.Manage_Token__c = GatherlyPayments.token();
            }
        }
    }

    /** The bookings behind the secrets a device holds. A value that is not exactly 32 characters cannot be a secret and is ignored. */
    public static Mine forTokens(List<String> tokens) {
        Set<String> wanted = new Set<String>();
        for (String t : tokens == null ? new List<String>() : tokens) {
            if (t != null && t.length() == 32 && wanted.size() < MAX_TOKENS) {
                wanted.add(t);
            }
        }
        Mine m = new Mine();
        if (!wanted.isEmpty()) {
            m.bookings = view([SELECT Id FROM Opportunity WHERE Manage_Token__c IN :wanted WITH SYSTEM_MODE]);
        }
        return m;
    }

    /** Neutral by design: the caller learns nothing, whether or not the address has bookings or is asking too often. */
    public static void requestLink(String email) {
        try {
            String address = String.isBlank(email) ? '' : email.trim().toLowerCase();
            if (address.length() > 80 || !Pattern.matches('[a-z0-9._%+\\-]+@[a-z0-9.\\-]+\\.[a-z]{2,}', address)) {
                return;
            }
            Datetime now = System.now();
            List<Opportunity> mine = [
                SELECT Id, Access_Link_Sent__c FROM Opportunity
                WHERE Guest_Email__c = :address AND Event__c != NULL AND Manage_Token__c != NULL
                WITH SYSTEM_MODE ORDER BY CreatedDate DESC LIMIT 50
            ];
            if (mine.isEmpty()) {
                return;
            }
            // rate limit: if any booking of this address was sent a link recently, quietly do nothing
            for (Opportunity o : mine) {
                if (o.Access_Link_Sent__c != null && o.Access_Link_Sent__c > now.addMinutes(-COOLDOWN_MINUTES)) {
                    return;
                }
            }
            // the link is stored on the newest booking only; openLink then lists every booking of the address
            // the "My events link" flow emails the link when this changes; it goes only to the booking's own address
            update as system new Opportunity(
                Id = mine[0].Id, Access_Link_Token__c = GatherlyPayments.token(), Access_Link_Expires__c = now.addMinutes(LINK_MINUTES), Access_Link_Sent__c = now
            );
        } catch (Exception ignored) {
            // the same answer either way
        }
    }

    /** The one-time link: used once, it is cleared. ok is false when it is wrong, used or out of date. */
    public static Mine openLink(String token) {
        Mine m = new Mine();
        Datetime now = System.now();
        List<Opportunity> hit = String.isBlank(token) || token.length() != 32
            ? new List<Opportunity>()
            : [SELECT Id, Guest_Email__c FROM Opportunity WHERE Access_Link_Token__c = :token AND Access_Link_Expires__c > :now WITH SYSTEM_MODE LIMIT 1];
        if (hit.isEmpty()) {
            m.ok = false;
            return m;
        }
        // one-time: the link is cleared before anything is returned, so it cannot be used again
        update as system new Opportunity(Id = hit[0].Id, Access_Link_Token__c = null, Access_Link_Expires__c = null);
        String address = hit[0].Guest_Email__c;
        m.bookings = view([SELECT Id FROM Opportunity WHERE Guest_Email__c = :address AND Event__c != NULL AND Manage_Token__c != NULL WITH SYSTEM_MODE LIMIT 50]);
        return m;
    }

    /**
     * Turns bookings into what the My events screen shows. It reads everything it needs in a few queries (the waitlist order once per
     * event, all people in one go) so that a guest with many bookings stays inside the query limits.
     */
    private static List<Booking> view(List<Opportunity> ids) {
        Datetime now = System.now();
        List<Opportunity> rows = [
            SELECT Id, Manage_Token__c, Reference__c, Guest_Email__c, Event__c, Event__r.Name, Event__r.Start__c, Event__r.Venue__r.Name, Event__r.Venue__r.City__c, Seats__c,
                Seat_Labels__c, Is_VIP__c, StageName, Waitlist_Offer__c, Hold_Expires__c, Approval_Expires__c, Pay_Token__c, Ticket_Token__c, CreatedDate
            FROM Opportunity WHERE Id IN :ids WITH SYSTEM_MODE ORDER BY Event__r.Start__c ASC, CreatedDate ASC
        ];
        // the order here (oldest first, then Id) is the same order GatherlyWaitlist.offerFor uses, so the place shown is the place served
        Map<Id, List<Id>> lines = new Map<Id, List<Id>>(); // event -> its waitlist in order, read once per event
        for (Opportunity o : rows) {
            if (o.StageName == 'Interested' && !lines.containsKey(o.Event__c)) {
                lines.put(o.Event__c, new List<Id>());
            }
        }
        for (Id eventId : lines.keySet()) {
            for (Opportunity w : [SELECT Id FROM Opportunity WHERE Event__c = :eventId AND StageName = 'Interested' WITH SYSTEM_MODE ORDER BY CreatedDate ASC, Id ASC LIMIT 2000]) {
                lines.get(eventId).add(w.Id);
            }
        }
        Map<Id, List<Attendee__c>> crowd = new Map<Id, List<Attendee__c>>();
        for (Attendee__c a : [
            SELECT Booking__c, Position__c, First_Name__c, Last_Name__c, Email__c, Seat_Label__c, Ticket_Token__c, Refunded_On__c
            FROM Attendee__c WHERE Booking__c IN :ids WITH SYSTEM_MODE ORDER BY Position__c ASC
        ]) {
            if (!crowd.containsKey(a.Booking__c)) {
                crowd.put(a.Booking__c, new List<Attendee__c>());
            }
            crowd.get(a.Booking__c).add(a);
        }
        List<Booking> out = new List<Booking>();
        for (Opportunity o : rows) {
            Booking b = new Booking();
            b.manageToken = o.Manage_Token__c;
            b.reference = o.Reference__c;
            b.guestEmail = o.Guest_Email__c;
            b.eventId = o.Event__c;
            b.eventName = o.Event__r.Name;
            b.eventStart = o.Event__r.Start__c;
            b.venue = o.Event__r.Venue__r.Name + (String.isBlank(o.Event__r.Venue__r.City__c) ? '' : ', ' + o.Event__r.Venue__r.City__c);
            b.eventOver = o.Event__r.Start__c <= now;
            b.seats = o.Seats__c == null ? 0 : o.Seats__c.intValue();
            b.seatLabels = o.Seat_Labels__c;
            b.isVip = o.Is_VIP__c == true;
            setStatus(b, o, lines.get(o.Event__c), now);
            for (Attendee__c a : crowd.containsKey(o.Id) ? crowd.get(o.Id) : new List<Attendee__c>()) {
                Person p = new Person();
                p.name = ((a.First_Name__c == null ? '' : a.First_Name__c) + ' ' + (a.Last_Name__c == null ? '' : a.Last_Name__c)).trim();
                p.ticketNumber = a.Seat_Label__c;
                // a ticket link is handed out only once the booking is confirmed
                p.refunded = a.Refunded_On__c != null;
                p.ticketToken = b.status == 'CONFIRMED' && !p.refunded ? a.Ticket_Token__c : null;
                p.isBooker = a.Position__c == 1;
                p.hasEmail = a.Email__c != null;
                b.people.add(p);
            }
            // a refund can be asked for while the booking is confirmed, the event is ahead and someone still holds a valid ticket
            b.canRefund = b.status == 'CONFIRMED' && !b.eventOver && b.people.size() > 0;
            Boolean anyLeft = false;
            for (Person p : b.people) {
                anyLeft = anyLeft || p.refunded != true;
            }
            b.canRefund = b.canRefund && anyLeft;
            if (!b.people.isEmpty() && b.people[0].refunded == true) {
                b.ticketToken = null; // the booker's own ticket was refunded
            }
            out.add(b);
        }
        return out;
    }

    /**
     * Works out the status the guest sees. CONFIRMED: paid. OFFER: a live waitlist pay link. APPROVED: a live VIP pay link. HOLD: seats
     * held right now while they pay. WAITLIST: in line (position = place in line). REQUESTED: VIP request waiting for the Approver.
     * REJECTED / EXPIRED: over. A pay link that has run out shows as EXPIRED.
     */
    private static void setStatus(Booking b, Opportunity o, List<Id> waitlist, Datetime now) {
        Boolean linkLive = o.Pay_Token__c != null && o.Approval_Expires__c != null && o.Approval_Expires__c > now;
        if (o.StageName == 'Confirmed') {
            b.status = 'CONFIRMED';
            b.ticketToken = o.Ticket_Token__c;
        } else if (o.StageName == 'Approved') {
            b.status = linkLive ? (o.Waitlist_Offer__c == true ? 'OFFER' : 'APPROVED') : 'EXPIRED';
            b.deadline = linkLive ? o.Approval_Expires__c : null;
            b.payToken = linkLive ? o.Pay_Token__c : null;
        } else if (o.StageName == 'Pending Payment') {
            Boolean held = o.Hold_Expires__c != null && o.Hold_Expires__c > now;
            b.status = held ? 'HOLD' : 'EXPIRED';
            b.deadline = held ? o.Hold_Expires__c : null;
            // a hold that started from an approval or an offer still carries its pay token, so payment can be reopened
            b.payToken = held && linkLive ? o.Pay_Token__c : null;
        } else if (o.StageName == 'Interested') {
            b.status = 'WAITLIST';
            b.position = waitlist == null ? null : waitlist.indexOf(o.Id) + 1;
        } else if (o.StageName == 'Requested') {
            b.status = 'REQUESTED';
        } else if (o.StageName == 'Rejected') {
            b.status = 'REJECTED';
        } else if (o.StageName == 'Refunded') {
            b.status = 'REFUNDED';
        } else {
            b.status = 'EXPIRED';
        }
    }
}
