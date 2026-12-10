/**
 * The people on a booking. A booking (Opportunity) is paid, approved, waitlisted or expired as one unit, but every person on it
 * (Attendee__c, the booker is person 1) is a Lead from the moment the booking is made, becomes their own Contact and Account once it
 * is paid, and has their own QR ticket.
 *
 *   add      at booking time: one Attendee per person, each with a lead and a secret ticket token
 *   confirm  at payment: every lead is converted, each person gets a ticket number, and their ticket is marked ready
 *
 * Who calls it: GatherlyService (book, requestVip, joinInterested) and GatherlyCheckout (start) call add; GatherlyService.book and
 * GatherlyCheckout.confirm call confirm. It calls GatherlyService (leads, contacts, people) and GatherlyTicket (QR code, link).
 * Emails (sent by flows, never by Apex): the booker gets the Gatherly_Opp_Booking_Confirmation flow's email, which also lists a ticket
 * link for everyone (Attendee_Links_Html__c). Every other person with an email gets their own ticket from the
 * Gatherly_Attendee_Ticket_Email flow, which fires when Ticket_Ready__c is set on their Attendee__c.
 */
public without sharing class GatherlyAttendees {
    /** Saves the people of a booking. The booker's ticket token is the booking's own (made by newBooking); the others get their own. */
    public static void add(Opportunity booking, Product2 e, List<GatherlyService.Guest> people) {
        List<Attendee__c> rows = new List<Attendee__c>();
        for (Integer i = 0; i < people.size(); i++) {
            GatherlyService.Guest p = people[i];
            rows.add(
                new Attendee__c(
                    Booking__c = booking.Id,
                    Position__c = i + 1,
                    First_Name__c = p.firstName,
                    Last_Name__c = p.lastName,
                    Email__c = p.email,
                    Phone__c = p.phone,
                    Company__c = p.company,
                    Job_Title__c = p.jobTitle,
                    Lead__c = i == 0 ? booking.Lead__c : GatherlyService.leadFor(p, e),
                    Ticket_Token__c = i == 0 && booking.Ticket_Token__c != null ? booking.Ticket_Token__c : GatherlyPayments.token()
                )
            );
        }
        // system mode: site guests cannot create Attendee__c records themselves
        insert as system rows;
    }

    /**
     * The booking was paid. Converts each person's lead into their own Contact and Account, gives them their ticket number (in order, so
     * person 1 gets the first seat) and marks the tickets ready. Sets the booker's Contact and the list of everyone's tickets on the
     * booking, which the caller saves. Returns the booker's Contact.
     */
    public static Id confirm(Opportunity booking, Product2 e, List<String> seats) {
        // the rows come back in Position__c order: person 1 (the booker) first, so tickets are handed out in that order
        List<Attendee__c> rows = load(booking.Id);
        if (rows.isEmpty()) {
            add(booking, e, GatherlyService.people(GatherlyService.guestOf(booking), seats.size() == 0 ? 1 : seats.size())); // a booking made before people were recorded
            rows = load(booking.Id);
        }
        List<String> sorted = new List<String>(seats);
        sorted.sort();
        List<OpportunityContactRole> roles = new List<OpportunityContactRole>();
        for (Integer i = 0; i < rows.size(); i++) {
            Attendee__c a = rows[i];
            a.Contact__c = GatherlyService.contactFor(GatherlyService.guestOf(a), a.Lead__c, e.Event_Owner__c); // lead converts HERE
            a.Seat_Label__c = i < sorted.size() ? sorted[i] : null;
            a.Ticket_Ready__c = true;
            // The booker's own role is added by the caller (GatherlyService.linkContactRole). The booker's QR code is drawn on the booking
            // itself (GatherlyTicket.stamp), so only the other people's codes are drawn here.
            if (i > 0) {
                roles.add(new OpportunityContactRole(OpportunityId = booking.Id, ContactId = a.Contact__c, IsPrimary = false));
                a.Ticket_QR_Html__c = a.Email__c == null ? null : GatherlyTicket.qrHtml(a.Ticket_Token__c); // the booker's code is drawn on the booking
            }
        }
        // setting Ticket_Ready__c on an Attendee__c is what starts the attendee ticket email flow (people 2 and up that have an email)
        update as system rows;
        if (!roles.isEmpty()) {
            insert as system roles;
        }
        booking.Attendee_Links_Html__c = rows.size() > 1 ? links(rows) : null;
        return rows[0].Contact__c;
    }

    /** The people of one booking in order (person 1 is the booker). */
    public static List<Attendee__c> load(Id bookingId) {
        return [
            SELECT Id, Position__c, First_Name__c, Last_Name__c, Email__c, Phone__c, Company__c, Job_Title__c, Lead__c, Contact__c, Ticket_Token__c, Seat_Label__c
            FROM Attendee__c
            WHERE Booking__c = :bookingId
            WITH SYSTEM_MODE
            ORDER BY Position__c ASC
        ];
    }

    /** Everyone's ticket as a small table for the booker's email: the booker can pass any ticket on from here. */
    private static String links(List<Attendee__c> rows) {
        String cell = 'padding:8px 6px;border-bottom:1px solid #d9ebdc;';
        String h = '<p style="margin:0 0 8px;font-weight:700;">Everyone on this booking</p><table width="100%" cellpadding="0" cellspacing="0" style="border-top:1px solid #d9ebdc;">';
        for (Attendee__c a : rows) {
            // names and seat labels are guest input that ends up in an email, so they are HTML-escaped
            String name = ((a.First_Name__c == null ? '' : a.First_Name__c) + ' ' + (a.Last_Name__c == null ? '' : a.Last_Name__c)).trim();
            h += '<tr><td style="' + cell + '">' + name.escapeHtml4() + '</td><td style="' + cell + 'color:#5b7a6a;">' + (a.Seat_Label__c == null ? '' : a.Seat_Label__c.escapeHtml4())
                + '</td><td style="' + cell + 'text-align:right;"><a href="' + GatherlyTicket.link(a.Ticket_Token__c) + '" style="color:#0f3b27;">Open ticket</a></td></tr>';
        }
        return h + '</table><p style="margin:10px 0 0;color:#5b7a6a;font-size:13px;">People who gave their own email get their ticket there too. For everyone else, share their link.</p>';
    }
}
