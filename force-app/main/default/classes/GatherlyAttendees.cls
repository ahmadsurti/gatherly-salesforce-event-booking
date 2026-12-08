/**
 * The people on a booking. A booking (Opportunity) is paid, approved, waitlisted or expired as one unit, but every person on it
 * (Attendee__c, the booker is person 1) is a Lead from the moment the booking is made, becomes their own Contact and Account once it
 * is paid, and has their own QR ticket.
 *
 *   add      at booking time: one Attendee per person, each with a lead and a secret ticket token
 *   confirm  at payment: every lead is converted, each person gets a ticket number, and the ticket emails go out (a flow sends the
 *            ones for people who gave an email; everyone's ticket link is also in the booker's confirmation email)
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
        insert as system rows;
    }

    /**
     * The booking was paid. Converts each person's lead into their own Contact and Account, gives them their ticket number (in order, so
     * person 1 gets the first seat) and marks the tickets ready. Sets the booker's Contact and the list of everyone's tickets on the
     * booking, which the caller saves. Returns the booker's Contact.
     */
    public static Id confirm(Opportunity booking, Product2 e, List<String> seats) {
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
            if (i > 0) {
                roles.add(new OpportunityContactRole(OpportunityId = booking.Id, ContactId = a.Contact__c, IsPrimary = false));
                a.Ticket_QR_Html__c = a.Email__c == null ? null : GatherlyTicket.qrHtml(a.Ticket_Token__c); // the booker's code is drawn on the booking
            }
        }
        update as system rows;
        if (!roles.isEmpty()) {
            insert as system roles;
        }
        booking.Attendee_Links_Html__c = rows.size() > 1 ? links(rows) : null;
        return rows[0].Contact__c;
    }

    public static List<Attendee__c> load(Id bookingId) {
        return [
            SELECT Id, Position__c, First_Name__c, Last_Name__c, Email__c, Phone__c, Company__c, Job_Title__c, Lead__c, Contact__c, Ticket_Token__c, Seat_Label__c
            FROM Attendee__c
            WHERE Booking__c = :bookingId
            WITH SYSTEM_MODE
            ORDER BY Position__c ASC
        ];
    }

    /** Everyone's ticket as a small table for the booker's email: people with no email of their own are reached through these links. */
    private static String links(List<Attendee__c> rows) {
        String cell = 'padding:8px 6px;border-bottom:1px solid #d9ebdc;';
        String h = '<p style="margin:0 0 8px;font-weight:700;">Everyone on this booking</p><table width="100%" cellpadding="0" cellspacing="0" style="border-top:1px solid #d9ebdc;">';
        for (Attendee__c a : rows) {
            String name = ((a.First_Name__c == null ? '' : a.First_Name__c) + ' ' + (a.Last_Name__c == null ? '' : a.Last_Name__c)).trim();
            h += '<tr><td style="' + cell + '">' + name.escapeHtml4() + '</td><td style="' + cell + 'color:#5b7a6a;">' + (a.Seat_Label__c == null ? '' : a.Seat_Label__c.escapeHtml4())
                + '</td><td style="' + cell + 'text-align:right;"><a href="' + GatherlyTicket.link(a.Ticket_Token__c) + '" style="color:#0f3b27;">Open ticket</a></td></tr>';
        }
        return h + '</table><p style="margin:10px 0 0;color:#5b7a6a;font-size:13px;">People who gave their own email get their ticket there too. For everyone else, share their link.</p>';
    }
}
