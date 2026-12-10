/**
 * The core booking rules: seat labels, checking the people on a booking, free (no payment) bookings, VIP requests, the waitlist
 * (stage Interested), Approver decisions, and the "one Lead per person per event" rules. Paid bookings are in GatherlyCheckout,
 * which calls back into this class for the event lock, seats, bookings and people.
 *
 * Double booking is prevented in two layers:
 *  1. The event row is locked (SELECT ... FOR UPDATE) before seats are checked, so two
 *     bookings for the same event run one after the other, never at the same time.
 *  2. Booked_Seat__c.Seat_Key__c (event Id + seat) is a unique field, so even if the lock were
 *     bypassed the database itself rejects a second copy of the same seat.
 *
 * An event is a Product2 and a booking / VIP request / interested-list entry is an Opportunity (stage = what it is):
 * Pending Payment (seats held while the guest pays), Confirmed, Requested, Approved, Rejected, Expired, Interested.
 * Each Opportunity carries one Opportunity Product for its seats, and one Attendee__c per person (GatherlyAttendees).
 *
 * Who calls it: GatherlySiteController (the public site API used by the gatherlySite component), GatherlyCheckout,
 * GatherlyWaitlist (event lock), GatherlyAttendees (leads, contacts), GatherlyEnquiry and GatherlyEmailLeadHandler (leads from
 * the contact form and from email), GatherlyApprovalController (approve and reject, from the gatherlyApprovalInbox component),
 * GatherlyEventView and GatherlySeatMapController (seat lists).
 * What it calls: GatherlyPricing (price book entry and prices), GatherlyPayments (tokens, approval expiry), GatherlyAttendees.
 * Side effects it relies on: every Opportunity save runs GatherlyOpportunityTrigger (tokens, QR code, seat counts through
 * GatherlyRollup), and record-triggered flows send the emails. This class never sends an email.
 *
 * Runs without sharing because public site guests have no record access of their own.
 * Callers (the controllers) decide who may call what.
 */
public without sharing class GatherlyService {
    public static final Integer MAX_SEATS = 10;
    public static final String CONFIRMED = 'Confirmed';
    public static final String REQUESTED = 'Requested';
    public static final String APPROVED = 'Approved';
    public static final String REJECTED = 'Rejected';
    public static final String INTERESTED = 'Interested';

    public class GatherlyException extends Exception {
    }

    public class Guest {
        @AuraEnabled
        public String firstName { get; set; }
        @AuraEnabled
        public String lastName { get; set; }
        @AuraEnabled
        public String email { get; set; }
        @AuraEnabled
        public String phone { get; set; }
        @AuraEnabled
        public String company { get; set; } // a company attendee's company; empty for an individual
        @AuraEnabled
        public String jobTitle { get; set; }
        @AuraEnabled
        public List<Guest> others { get; set; } // booker only: the other people on the booking, in order (tickets - 1 of them)
    }

    public class Result {
        @AuraEnabled
        public String reference;
        @AuraEnabled
        public String status;
        @AuraEnabled
        public List<String> seats = new List<String>();
        @AuraEnabled
        public String manageToken; // lets this device list the booking under My events
        @AuraEnabled
        public String ticketToken; // once Confirmed: opens the booker's ticket (GatherlyTicket.info)
        public Id registrationId;
    }

    // ---------------------------------------------------------------- seat layout

    public static final Integer MAX_ROWS = 702; // A-Z, then Aa-Za, Ab-Zb ... Az-Zz

    /** Row names: A ... Z, then Aa, Ba ... Za, then Ab, Bb ... (the lowercase letter counts the laps). */
    public static String rowLabel(Integer r) {
        String letters = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ';
        String base = letters.substring(Math.mod(r, 26), Math.mod(r, 26) + 1);
        return r < 26 ? base : base + letters.substring(r / 26 - 1, r / 26).toLowerCase();
    }

    /** Row-major seat labels: A1, A2 ... B1, B2 ... */
    public static List<String> allSeats(Integer rows, Integer perRow) {
        List<String> seats = new List<String>();
        for (Integer r = 0; r < rows; r++) {
            for (Integer s = 1; s <= perRow; s++) {
                seats.add(rowLabel(r) + s);
            }
        }
        return seats;
    }

    /** The seat labels of the event's venue. The event must have Venue__r.Rows__c and Seats_Per_Row__c loaded (getEvent does). */
    public static List<String> allSeats(Product2 e) {
        return allSeats(Integer.valueOf(e.Venue__r.Rows__c), Integer.valueOf(e.Venue__r.Seats_Per_Row__c));
    }

    /**
     * Extra VIP seats have no limit: when VIP approvals are on, the Approver can say yes to as many people as they like. Each approved guest
     * gets the next free seat BEHIND the last venue row: the rows carry on from the venue's last row, and after Z come Aa, Ba ... (a 10-row
     * venue with 10 seats per row hands out K1, K2 ... K10, then L1 ...). They are on top of the venue capacity, never taken from it.
     * Only the seats actually given out or held are listed (what the seat map draws).
     */
    public static List<String> vipSeats(Product2 e) {
        Set<String> extra = takenSeats(e.Id);
        extra.removeAll(allSeats(e));
        Integer rows = Integer.valueOf(e.Venue__r.Rows__c);
        Integer perRow = Integer.valueOf(e.Venue__r.Seats_Per_Row__c);
        List<String> vip = new List<String>();
        for (Integer i = 0; vip.size() < extra.size() && rows + i / perRow < MAX_ROWS; i++) { // in seat order: K1, K2 ... K10, L1
            String s = rowLabel(rows + i / perRow) + (Math.mod(i, perRow) + 1);
            if (extra.contains(s)) {
                vip.add(s);
            }
        }
        return vip;
    }

    /** The next n extra VIP seats that nobody has taken or is holding. Fewer only if the seat labels run out (702 rows). */
    public static List<String> freeVipSeats(Product2 e, Decimal n) {
        Set<String> taken = takenSeats(e.Id);
        Integer rows = Integer.valueOf(e.Venue__r.Rows__c);
        Integer perRow = Integer.valueOf(e.Venue__r.Seats_Per_Row__c);
        List<String> free = new List<String>();
        for (Integer i = 0; free.size() < n && rows + i / perRow < MAX_ROWS; i++) {
            String s = rowLabel(rows + i / perRow) + (Math.mod(i, perRow) + 1);
            if (!taken.contains(s)) {
                free.add(s);
            }
        }
        return free;
    }

    /** Every seat row of the event: paid seats AND seats held for someone who is paying (a hold is a real Booked_Seat__c row). */
    public static Set<String> takenSeats(Id eventId) {
        Set<String> taken = new Set<String>();
        for (Booked_Seat__c s : [SELECT Seat_Label__c FROM Booked_Seat__c WHERE Event__c = :eventId WITH SYSTEM_MODE]) {
            taken.add(s.Seat_Label__c);
        }
        return taken;
    }

    // ---------------------------------------------------------------- reading the event, and the lock

    /** The one query used for an event everywhere. System mode: site guests have no read access to Product2 or Venue__c. */
    public static Product2 getEvent(Id eventId) {
        List<Product2> events = [
            SELECT Id, Name, Event_Owner__c, Status__c, Type_Name__c, Type__r.Lead_Queue__c, Start__c, End__c, Description, Ticket_Price__c, VIP_Price__c, Is_Event__c, Image_URL__c, Image_URLs__c, Tagline__c,
                Special_Requests__c, Capacity__c, Public_Capacity__c, Public_Seats_Left__c,
                Seats_Booked__c, Seats_Held__c, VIP_Seats_Given__c, Pending_Requests__c, Interested_Seats__c,
                Venue__c, Venue__r.Name, Venue__r.City__c, Venue__r.Address__c, Venue__r.Rows__c, Venue__r.Seats_Per_Row__c
            FROM Product2
            WHERE Id = :eventId AND Is_Event__c = TRUE WITH SYSTEM_MODE
        ];
        if (events.isEmpty()) {
            throw new GatherlyException('This event no longer exists.');
        }
        return events[0];
    }

    /**
     * Locks the event row for the rest of the transaction. Concurrent bookings queue behind it. Call this BEFORE reading seat
     * availability: the numbers are read again after the lock is held, because another booking may have committed while we waited.
     * The lock is released on commit or rollback. If the wait times out, asGatherly turns the error into "please try again".
     */
    public static Product2 lockEvent(Id eventId) {
        List<Product2> locked = [SELECT Id FROM Product2 WHERE Id = :eventId WITH SYSTEM_MODE FOR UPDATE];
        if (locked.isEmpty()) {
            throw new GatherlyException('This event no longer exists.');
        }
        return getEvent(eventId); // fresh numbers, read after the lock is held
    }

    /** An event takes bookings only while it is Published and has not started. */
    public static void assertOpen(Product2 e) {
        if (e.Status__c != 'Published' || e.Start__c <= System.now()) {
            throw new GatherlyException('This event is not open for registration.');
        }
    }

    public static void assertSeatCount(Integer n) {
        if (n == null || n < 1 || n > MAX_SEATS) {
            throw new GatherlyException('You can choose between 1 and ' + MAX_SEATS + ' seats.');
        }
    }

    /** The seats a guest picked, as a set: between 1 and MAX_SEATS of them, none twice. */
    public static Set<String> wantedSeats(List<String> labels) {
        Set<String> wanted = new Set<String>(labels == null ? new List<String>() : labels);
        assertSeatCount(wanted.size());
        if (labels.size() != wanted.size()) {
            throw new GatherlyException('The same seat was selected twice.');
        }
        return wanted;
    }

    // ---------------------------------------------------------------- guest validation

    private static final Pattern EMAIL = Pattern.compile('^[A-Za-z0-9._%+\\-]+@[A-Za-z0-9.\\-]+\\.[A-Za-z]{2,}$');
    private static final Pattern PHONE = Pattern.compile('^\\+?[0-9 ()\\-]{7,20}$');

    /** Trims and checks one person (name, email, optional phone). Throws a GatherlyException with a message written for the guest. */
    public static Guest clean(Guest g) {
        return clean(g, true);
    }

    /** firstNameRequired = false for email senders, whose display name may be a single word or missing. */
    public static Guest clean(Guest g, Boolean firstNameRequired) {
        if (g == null) {
            throw new GatherlyException('Please fill in your details.');
        }
        trim(g);
        if ((firstNameRequired && g.firstName == null) || g.lastName == null) {
            throw new GatherlyException('Please enter your first and last name.');
        }
        if (g.email == null || !EMAIL.matcher(g.email).matches()) {
            throw new GatherlyException('Please enter a valid email address.');
        }
        if (g.phone != null && !PHONE.matcher(g.phone).matches()) {
            throw new GatherlyException('Please enter a valid phone number.');
        }
        return g;
    }

    // Emails are stored in lowercase so the same person is matched the same way everywhere (leads, already-booked notice, My events).
    private static void trim(Guest g) {
        g.firstName = String.isBlank(g.firstName) ? null : g.firstName.trim().left(40);
        g.lastName = String.isBlank(g.lastName) ? null : g.lastName.trim().left(80);
        g.email = String.isBlank(g.email) ? null : g.email.trim().toLowerCase();
        g.phone = String.isBlank(g.phone) ? null : g.phone.trim();
        g.company = String.isBlank(g.company) ? null : g.company.trim().left(120);
        g.jobTitle = String.isBlank(g.jobTitle) || g.company == null ? null : g.jobTitle.trim().left(80); // a job title belongs to a company attendee
    }

    /**
     * A guest who calls the site API must give the booker's phone and every other person's details: one entry in others per extra
     * ticket. Internal callers (tests, data loads) may leave others empty and get placeholder people instead (see people).
     */
    public static void requireDetails(Guest booker, Integer tickets) {
        if (booker == null || String.isBlank(booker.phone)) {
            throw new GatherlyException('Please enter a phone number so we can reach you about this booking.');
        }
        Integer others = booker.others == null ? 0 : booker.others.size();
        if (tickets != null && others != tickets - 1) {
            throw new GatherlyException('Please fill in the details of all ' + tickets + ' people.');
        }
    }

    /**
     * Everyone on a booking, booker first, each cleaned. Every person needs a name and an email (the one way to reach them); a phone
     * is optional for the others. Emails must differ, because an email is how a person's ticket and lead are found.
     */
    public static List<Guest> people(Guest booker, Integer tickets) {
        Guest first = clean(booker);
        List<Guest> out = new List<Guest>{ first };
        Set<String> emails = new Set<String>{ first.email };
        List<Guest> rest = first.others;
        for (Integer i = 0; i < tickets - 1; i++) {
            Guest p;
            // others is empty only for internal callers (tests, data loads); the site API always sends everyone, see requireDetails
            if (rest == null) {
                p = new Guest(); // placeholder: only internal callers leave others empty
                p.firstName = 'Guest ' + (i + 2);
                p.lastName = 'of ' + first.firstName + ' ' + first.lastName;
            } else {
                p = i < rest.size() ? rest[i] : null;
                if (p == null) {
                    throw new GatherlyException('Please fill in the details of all ' + tickets + ' people.');
                }
                trim(p);
                String who = 'person ' + (i + 2);
                if (p.firstName == null || p.lastName == null) {
                    throw new GatherlyException('Please enter the first and last name of ' + who + '.');
                }
                if (p.email == null || !EMAIL.matcher(p.email).matches()) {
                    throw new GatherlyException('Please enter a valid email for ' + who + '.');
                }
                if (p.phone != null && !PHONE.matcher(p.phone).matches()) {
                    throw new GatherlyException('Please enter a valid phone number for ' + who + ', or leave it empty.');
                }
                if (!emails.add(p.email)) {
                    throw new GatherlyException('The email ' + p.email + ' is used for two people. Each person needs their own email.');
                }
            }
            out.add(p);
        }
        return out;
    }

    // ---------------------------------------------------------------- building and saving a booking

    /**
     * An unsaved Opportunity for one booking, request or interest. The stage says which kind it is. The Opportunity belongs to the
     * event owner, and its Close Date is the event day (Salesforce needs one). Callers add the stage-specific fields, then call saveBooking.
     */
    public static Opportunity newBooking(Product2 e, Guest g, String stage, Integer seats) {
        return new Opportunity(
            Name = (g.firstName + ' ' + g.lastName + ' - ' + e.Name).left(120),
            StageName = stage,
            CloseDate = e.Start__c.date(),
            Pricebook2Id = GatherlyPricing.standardPricebookId(),
            OwnerId = e.Event_Owner__c,
            Event__c = e.Id,
            Seats__c = seats,
            Guest_First_Name__c = g.firstName,
            Guest_Last_Name__c = g.lastName,
            Guest_Email__c = g.email,
            Guest_Phone__c = g.phone,
            Guest_Company__c = g.company,
            Ticket_Token__c = GatherlyPayments.token() // the booker's own ticket; it only shows as valid once the booking is Confirmed
        );
    }

    /**
     * Saves the booking with its Opportunity Product (one line: the seats, at the ticket price or, for VIP, the VIP price)
     * and links the guest's Contact (account + contact role) when there is one.
     */
    public static void saveBooking(Opportunity o, Product2 e, Boolean vip) {
        if (o.Contact__c != null) {
            o.AccountId = [SELECT AccountId FROM Contact WHERE Id = :o.Contact__c WITH SYSTEM_MODE].AccountId;
        }
        // This insert runs GatherlyOpportunityTrigger: the Manage and Ticket tokens are stamped and the event's seat counts are recalculated.
        insert as system o;
        insert as system new OpportunityLineItem(
            OpportunityId = o.Id, PricebookEntryId = GatherlyPricing.entryFor(e), Quantity = o.Seats__c,
            UnitPrice = GatherlyPricing.seatPrice(e, vip)
        );
        linkContactRole(o);
    }

    /** The booking's single product line follows the kind of ticket the guest ends up with (VIP and ordinary seats cost differently). */
    public static void repriceBooking(Id oppId, Decimal unitPrice) {
        List<OpportunityLineItem> lines = [SELECT Id FROM OpportunityLineItem WHERE OpportunityId = :oppId WITH SYSTEM_MODE];
        for (OpportunityLineItem l : lines) {
            l.UnitPrice = unitPrice;
        }
        update as system lines;
    }

    /** Makes the guest's Contact the primary Contact Role of the booking. Does nothing until the booking has a Contact. */
    public static void linkContactRole(Opportunity o) {
        if (o.Contact__c != null) {
            insert as system new OpportunityContactRole(OpportunityId = o.Id, ContactId = o.Contact__c, IsPrimary = true);
        }
    }

    /** Rebuilds a Guest from a saved person, or (next method) from the booker's own fields on a saved booking, for work done later. */
    public static Guest guestOf(Attendee__c a) {
        Guest g = new Guest();
        g.firstName = a.First_Name__c;
        g.lastName = a.Last_Name__c;
        g.email = a.Email__c;
        g.phone = a.Phone__c;
        g.company = a.Company__c;
        g.jobTitle = a.Job_Title__c;
        return g;
    }

    public static Guest guestOf(Opportunity r) {
        Guest g = new Guest();
        g.firstName = r.Guest_First_Name__c;
        g.lastName = r.Guest_Last_Name__c;
        g.email = r.Guest_Email__c;
        g.phone = r.Guest_Phone__c;
        g.company = r.Guest_Company__c;
        return g;
    }

    // ---------------------------------------------------------------- availability

    /**
     * What the guest can do for a given number of seats:
     *  BOOK      enough ordinary seats are left;
     *  REQUEST   the event is completely full and VIP approvals are on (the Approver may add seats at the back);
     *  INTEREST  anything else: the guest joins the waitlist.
     * It reads the seat counts on the event, which GatherlyRollup keeps up to date.
     */
    private static String optionFor(Product2 e, Integer seats) {
        if (e.Public_Seats_Left__c >= seats) {
            return 'BOOK';
        }
        if (e.Special_Requests__c && e.Public_Seats_Left__c <= 0) { // extra seats open only once the event is full, and have no limit
            return 'REQUEST';
        }
        return 'INTEREST';
    }

    // ---------------------------------------------------------------- 1. confirmed booking

    /**
     * A confirmed booking for named seats, with no payment step. Used for free events (GatherlyCheckout.startPayment) and by
     * GatherlySiteController.book, which the site itself does not call; the tests use it to set up bookings quickly.
     */
    public static Result bookSeats(Id eventId, Guest guest, List<String> seatLabels) {
        return book(eventId, guest, seatLabels, null);
    }

    /** The guest chose how many tickets, not which seats: the first free ticket numbers are handed out under the event lock. */
    public static Result bookTickets(Id eventId, Guest guest, Integer tickets) {
        return book(eventId, guest, null, tickets);
    }

    private static Result book(Id eventId, Guest guest, List<String> seatLabels, Integer tickets) {
        // Checks that need no database run first, so a bad request fails before the savepoint and the event lock are taken.
        Set<String> wanted = seatLabels == null ? null : wantedSeats(seatLabels);
        if (wanted == null) {
            assertSeatCount(tickets);
        }
        List<Guest> people = people(guest, wanted == null ? tickets : wanted.size());
        Guest g = people[0];

        // One unit of work: if any step below fails, the rollback undoes the booking, its people, its seats and any converted leads.
        Savepoint sp = Database.setSavepoint();
        try {
            // Lock first, then check the seats: two guests booking the same event run one after the other.
            Product2 e = lockEvent(eventId);
            assertOpen(e);

            List<String> sorted = wanted == null ? firstFreeSeats(e, tickets) : checkPublicSeats(e, wanted);
            Opportunity reg = newBooking(e, g, CONFIRMED, sorted.size());
            reg.Seat_Labels__c = String.join(sorted, ', ');
            reg.Lead__c = leadFor(g, e); // lead first, always: it is converted below because the seats are paid for (or free)
            saveBooking(reg, e, false);
            GatherlyAttendees.add(reg, e, people);
            // The seat rows go in before the people are confirmed. The unique Seat_Key__c is the last defence against a double booking.
            insertSeats(reg.Id, eventId, sorted, false);
            reg.Contact__c = GatherlyAttendees.confirm(reg, e, sorted); // every person's lead becomes their own contact and account
            reg.AccountId = [SELECT AccountId FROM Contact WHERE Id = :reg.Contact__c WITH SYSTEM_MODE].AccountId;
            update as system reg;
            linkContactRole(reg);
            return resultOf(reg.Id, sorted);
        } catch (Exception ex) {
            // Roll back everything and give the guest a readable message (a lost seat race becomes "just taken").
            Database.rollback(sp);
            throw asGatherly(ex);
        }
    }

    /** Up to n free ordinary ticket numbers in row order; fewer (or none) if the event cannot supply them. Never throws. */
    public static List<String> freePublicSeats(Product2 e, Integer n) {
        Set<String> taken = takenSeats(e.Id);
        List<String> free = new List<String>();
        for (String s : allSeats(e)) {
            if (!taken.contains(s) && free.size() < n) {
                free.add(s);
            }
        }
        return free;
    }

    /** The first n public ticket numbers nobody has taken or is holding, in row order (A1, A2 ...). Call it with the event locked. */
    public static List<String> firstFreeSeats(Product2 e, Integer n) {
        Set<String> taken = takenSeats(e.Id);
        List<String> free = new List<String>();
        for (String s : allSeats(e)) {
            if (!taken.contains(s)) {
                free.add(s);
                if (free.size() == n) {
                    return free;
                }
            }
        }
        throw new GatherlyException(
            free.isEmpty() ? 'Sorry, this event just sold out.' : 'Only ' + free.size() + ' ticket' + (free.size() > 1 ? 's are' : ' is') + ' left. Please lower the number.'
        );
    }

    /** Checks the chosen public seats are real, not VIP and not taken (or held). Returns them sorted. */
    public static List<String> checkPublicSeats(Product2 e, Set<String> wanted) {
        Set<String> layout = new Set<String>(allSeats(e));
        Set<String> taken = takenSeats(e.Id);
        List<String> unavailable = new List<String>();
        for (String s : wanted) {
            if (!layout.contains(s)) {
                throw new GatherlyException('Seat ' + s + ' does not exist at this venue.');
            }
            if (taken.contains(s)) {
                unavailable.add(s);
            }
        }
        if (!unavailable.isEmpty()) {
            unavailable.sort();
            throw new GatherlyException('Sorry, seat ' + String.join(unavailable, ', ') + ' was just taken. Please pick another seat.');
        }
        List<String> sorted = new List<String>(wanted);
        sorted.sort();
        return sorted;
    }

    // ---------------------------------------------------------------- 2. VIP special request

    /**
     * A VIP request: allowed only when every ordinary seat is taken and the event has VIP Approvals on. It saves a Requested booking
     * priced at the VIP price and holds NO seat; the Approver decides later (approve / reject). Called by GatherlySiteController.requestVip.
     */
    public static Result requestVip(Id eventId, Guest guest, Integer seats, String note) {
        assertSeatCount(seats);
        List<Guest> people = people(guest, seats);
        Guest g = people[0];
        Product2 e = getEvent(eventId);
        assertOpen(e);
        if (optionFor(e, seats) != 'REQUEST') {
            throw new GatherlyException(
                e.Public_Seats_Left__c > 0
                    ? 'Seats are still available - you can book them directly. Extra seats open only once every regular seat is taken.'
                    : 'This event does not take extra requests.'
            );
        }
        // One open request per email per event, so a guest cannot queue up several.
        Integer open = [
            SELECT COUNT()
            FROM Opportunity
            WHERE Event__c = :eventId AND Guest_Email__c = :g.email AND StageName = :REQUESTED WITH SYSTEM_MODE
        ];
        if (open > 0) {
            throw new GatherlyException('You already have a pending request for this event.');
        }
        Opportunity reg = newBooking(e, g, REQUESTED, seats);
        reg.Request_Note__c = String.isBlank(note) ? null : note.trim().left(255);
        reg.Is_VIP__c = true;
        reg.Lead__c = leadFor(g, e); // a lead from the moment they ask; a contact only once they have paid
        // true = the Opportunity Product line is priced at the VIP price
        saveBooking(reg, e, true);
        GatherlyAttendees.add(reg, e, people);
        return resultOf(reg.Id, new List<String>());
    }

    // ---------------------------------------------------------------- 3. interested list

    /**
     * Puts the booking on the waitlist (stage Interested), only when the seats asked for are not available. No seat and no payment
     * yet: GatherlyWaitlist later offers freed seats in the order people joined. Called by GatherlySiteController.joinInterested.
     */
    public static Result joinInterested(Id eventId, Guest guest, Integer seats) {
        assertSeatCount(seats);
        List<Guest> people = people(guest, seats);
        Guest g = people[0];
        Product2 e = getEvent(eventId);
        assertOpen(e);
        if (optionFor(e, seats) != 'INTEREST') {
            throw new GatherlyException('Seats are still available for this event.');
        }
        Opportunity reg = newBooking(e, g, INTERESTED, seats);
        reg.Lead__c = leadFor(g, e);
        saveBooking(reg, e, false);
        GatherlyAttendees.add(reg, e, people);
        return resultOf(reg.Id, new List<String>());
    }

    // ---------------------------------------------------------------- approver decisions

    /**
     * The Approver can approve as many requests as they like. Approving does NOT give a seat: it emails a payment link, and the
     * seat is given when they pay (see GatherlyCheckout.startVipPayment). The approval is valid for Approval_Hours.
     * Called by GatherlyApprovalController.approve (the gatherlyApprovalInbox component); the Approver permission is checked there.
     */
    public static Result approve(Id registrationId) {
        Opportunity reg = pendingRequest(registrationId);
        reg.StageName = APPROVED;
        reg.Is_VIP__c = true;
        reg.Pay_Token__c = GatherlyPayments.token();
        reg.Approval_Expires__c = GatherlyPayments.approvalExpiry(getEvent(reg.Event__c).Start__c);
        reg.Decided_By__c = UserInfo.getUserId();
        reg.Decided_On__c = System.now();
        update as system reg; // the "VIP approved" flow emails the payment link
        return resultOf(reg.Id, new List<String>());
    }

    /**
     * Turns a request down. The guest stays a Lead for the event, and the rollup counts the rejected seats as demand (Interested_Seats__c),
     * so the organizer sees how many people were turned away. Called by GatherlyApprovalController.reject.
     */
    public static Result reject(Id registrationId) {
        Opportunity reg = pendingRequest(registrationId);
        Product2 e = getEvent(reg.Event__c);
        reg.StageName = REJECTED;
        reg.Decided_By__c = UserInfo.getUserId();
        reg.Decided_On__c = System.now();
        reg.Lead__c = leadFor(guestOf(reg), e);
        update as system reg;
        return resultOf(reg.Id, new List<String>());
    }

    // FOR UPDATE locks the request, so two clicks (or two Approvers) cannot both decide it: the second one sees "already decided".
    private static Opportunity pendingRequest(Id registrationId) {
        List<Opportunity> regs = [
            SELECT Id, Event__c, StageName, Seats__c, Is_VIP__c, Guest_First_Name__c, Guest_Last_Name__c, Guest_Email__c,
                Guest_Phone__c, Guest_Company__c, Contact__c, Lead__c
            FROM Opportunity
            WHERE Id = :registrationId
            WITH SYSTEM_MODE FOR UPDATE
        ];
        if (regs.isEmpty() || regs[0].StageName != REQUESTED) {
            throw new GatherlyException('This request has already been decided.');
        }
        return regs[0];
    }

    // ---------------------------------------------------------------- seats

    /**
     * Creates the Booked_Seat__c rows. The same call makes a hold (booking in Pending Payment) and a final seat (Confirmed).
     * isVip marks the extra seats behind the last venue row.
     */
    public static void insertSeats(Id regId, Id eventId, List<String> labels, Boolean isVip) {
        List<Booked_Seat__c> rows = new List<Booked_Seat__c>();
        for (String s : labels) {
            rows.add(
                new Booked_Seat__c(
                    Opportunity__c = regId,
                    Event__c = eventId,
                    Seat_Label__c = s,
                    Is_VIP__c = isVip,
                    Seat_Key__c = String.valueOf(eventId) + '-' + s
                )
            );
        }
        insert as system rows; // unique Seat_Key__c: a duplicate seat throws DUPLICATE_VALUE and rolls everything back
    }

    // ---------------------------------------------------------------- "you already have a booking" notice

    // oldest to furthest along: when a person is in two stages, the later one is the one worth mentioning
    private static final List<String> LIVE_STAGES = new List<String>{ 'Interested', 'Requested', 'Approved', 'Pending Payment', 'Confirmed' };
    // keeps the lookup small on a public endpoint
    private static final Integer MAX_NOTICE_EMAILS = 20;

    /**
     * Which of these emails already hold a live booking, request or waitlist place for this event, as lowercase email -> stage. The booker
     * and everyone added to a booking count. It only feeds a heads-up on the booking form: nobody is ever stopped from booking again.
     * Rejected and expired bookings do not count. It says nothing about who or what else is on the booking.
     * Called by GatherlySiteController.alreadyBooked when the guest continues from the details step of the gatherlySite component.
     */
    public static Map<String, String> alreadyBooked(Id eventId, List<String> emails) {
        Set<String> wanted = new Set<String>();
        for (String e : emails == null ? new List<String>() : emails) {
            if (!String.isBlank(e) && wanted.size() < MAX_NOTICE_EMAILS) {
                wanted.add(e.trim().toLowerCase());
            }
        }
        Map<String, String> found = new Map<String, String>();
        if (eventId == null || wanted.isEmpty()) {
            return found;
        }
        for (Opportunity o : [
            SELECT Guest_Email__c, StageName FROM Opportunity
            WHERE Event__c = :eventId AND Guest_Email__c IN :wanted AND StageName IN :LIVE_STAGES WITH SYSTEM_MODE
        ]) {
            noteStage(found, o.Guest_Email__c, o.StageName);
        }
        for (Attendee__c a : [
            SELECT Email__c, Booking__r.StageName FROM Attendee__c
            WHERE Booking__r.Event__c = :eventId AND Email__c IN :wanted AND Booking__r.StageName IN :LIVE_STAGES WITH SYSTEM_MODE
        ]) {
            noteStage(found, a.Email__c, a.Booking__r.StageName);
        }
        return found;
    }

    private static void noteStage(Map<String, String> found, String email, String stage) {
        String key = email.toLowerCase();
        if (!found.containsKey(key) || LIVE_STAGES.indexOf(stage) > LIVE_STAGES.indexOf(found.get(key))) {
            found.put(key, stage);
        }
    }

    // ---------------------------------------------------------------- people (no duplicates)

    /**
     * One person's own new Account and Contact, made from their Lead when they have paid (called per person by GatherlyAttendees.confirm).
     * Rules: every paid event gets its OWN Account and Contact (nothing is reused between events or between people). A company
     * attendee's Account is named after the company, an individual's after themselves, so five people from one company make five
     * Accounts. The Lead for THIS event is converted into them, so the same person's Leads for other events stay open. Duplicate
     * rules only warn; the event organizer merges duplicates by hand (Potential Duplicates panel).
     */
    public static Id contactFor(Guest g, Id leadId, Id ownerId) {
        Account acc = newAccount(g, ownerId);
        if (leadId != null) {
            Id converted = convertLead(leadId, acc.Id, ownerId);
            if (converted != null) {
                return converted;
            }
        }
        Contact c = new Contact(
            FirstName = g.firstName,
            LastName = g.lastName,
            Title = g.jobTitle,
            Email = g.email,
            Phone = g.phone,
            AccountId = acc.Id,
            LeadSource = 'Web',
            OwnerId = ownerId
        );
        saveAllowingDuplicates(c);
        return c.Id;
    }

    /** The open lead for this person and event; failing that, an open lead that is not tied to any event yet. */
    public static Lead openLeadFor(String email, Id eventId) {
        if (String.isBlank(email)) {
            return null; // a person without an email can never be matched to an earlier lead
        }
        List<Lead> leads = [
            SELECT Id
            FROM Lead
            WHERE Email = :email AND IsConverted = FALSE AND (Event_Interest__c = :eventId OR Event_Interest__c = NULL)
            WITH SYSTEM_MODE
            ORDER BY Event_Interest__c NULLS LAST, CreatedDate
            LIMIT 1
        ];
        return leads.isEmpty() ? null : leads[0];
    }

    /**
     * Soft duplicate warnings: Salesforce duplicate rules still run and record the match (Duplicate Record Sets,
     * the "Potential Duplicates" panel), but a possible duplicate never stops a guest from booking.
     */
    public static void saveAllowingDuplicates(SObject rec) {
        Database.DMLOptions opts = new Database.DMLOptions();
        opts.duplicateRuleHeader.allowSave = true;
        Database.SaveResult res = rec.Id == null
            ? Database.insert(rec, opts, AccessLevel.SYSTEM_MODE)
            : Database.update(rec, opts, AccessLevel.SYSTEM_MODE);
        if (!res.isSuccess()) {
            throw new GatherlyException(res.getErrors()[0].getMessage());
        }
    }

    // always a new Account: Accounts are never shared or reused between people
    private static Account newAccount(Guest g, Id ownerId) {
        String name = g.company != null ? g.company : (g.firstName + ' ' + g.lastName);
        Account a = new Account(Name = name, OwnerId = ownerId);
        saveAllowingDuplicates(a);
        return a;
    }

    // the Lead Status that means "converted", looked up once per transaction
    private static String convertedLabel;

    /**
     * Converts the Lead into the Account made for this person and returns the new Contact. No Opportunity is created (the booking
     * already is one). Returns null on any failure, so contactFor falls back to making a plain Contact and the booking still completes.
     */
    private static Id convertLead(Id leadId, Id accountId, Id ownerId) {
        try {
            if (convertedLabel == null) {
                convertedLabel = [SELECT MasterLabel FROM LeadStatus WHERE IsConverted = TRUE WITH SYSTEM_MODE LIMIT 1].MasterLabel;
            }
            Database.LeadConvert lc = new Database.LeadConvert();
            lc.setLeadId(leadId);
            lc.setAccountId(accountId);
            lc.setConvertedStatus(convertedLabel);
            lc.setDoNotCreateOpportunity(true);
            lc.setOwnerId(ownerId);
            Database.DMLOptions opts = new Database.DMLOptions();
            opts.duplicateRuleHeader.allowSave = true; // converting must not stop on a possible duplicate
            Database.LeadConvertResult res = Database.convertLead(lc, opts, AccessLevel.SYSTEM_MODE);
            return res.isSuccess() ? res.getContactId() : null;
        } catch (Exception ex) {
            System.debug(LoggingLevel.WARN, 'Lead conversion skipped: ' + ex.getMessage());
            return null;
        }
    }

    /**
     * Every guest is a lead for the event the moment we have their details, paying or not. One lead per person per event:
     * this event's lead is reused (or a lead with no event is adopted), otherwise a new one is made. Duplicate rules only warn.
     * The lead is converted into a contact only when they have paid (contactFor).
     */
    public static Id leadFor(Guest g, Product2 e) {
        Lead found = openLeadFor(g.email, e.Id);
        Lead l = new Lead(Interest_Type__c = e.Type_Name__c, Event_Interest__c = e.Id);
        if (found == null) {
            l.FirstName = g.firstName;
            l.LastName = g.lastName;
            l.Email = g.email;
            l.Company = g.company != null ? g.company : 'Individual';
            l.Title = g.jobTitle;
            l.LeadSource = 'Web';
            l.OwnerId = leadOwnerFor(e);
        } else {
            l.Id = found.Id;
        }
        if (g.phone != null) {
            l.Phone = g.phone;
        }
        saveAllowingDuplicates(l);
        return l.Id;
    }

    // queue name -> queue Id, remembered for the rest of the transaction
    private static final Map<String, Id> queueIds = new Map<String, Id>(); // a group of ten people is ten leads, one queue lookup

    /** New leads go to the queue set on the event's type (the team that follows up that kind of event), else to the event owner. */
    private static Id leadOwnerFor(Product2 e) {
        String queue = e.Type__r?.Lead_Queue__c;
        if (String.isNotBlank(queue)) {
            queue = queue.trim();
            if (!queueIds.containsKey(queue)) {
                List<Group> q = [SELECT Id FROM Group WHERE Type = 'Queue' AND DeveloperName = :queue WITH SYSTEM_MODE LIMIT 1];
                queueIds.put(queue, q.isEmpty() ? null : q[0].Id);
            }
            if (queueIds.get(queue) != null) {
                return queueIds.get(queue);
            }
        }
        return e.Event_Owner__c;
    }

    // ---------------------------------------------------------------- helpers

    /** The small answer the site needs after a booking step: reference, stage, seats, and the secrets (My events, ticket). */
    public static Result resultOf(Id regId, List<String> seats) {
        Opportunity r = [SELECT Reference__c, StageName, Manage_Token__c, Ticket_Token__c FROM Opportunity WHERE Id = :regId WITH SYSTEM_MODE];
        Result res = new Result();
        res.manageToken = r.Manage_Token__c;
        res.ticketToken = r.Ticket_Token__c;
        res.reference = r.Reference__c;
        res.status = r.StageName;
        res.seats = seats;
        res.registrationId = regId;
        return res;
    }

    /**
     * Turns any exception into one with a message safe to show a guest. DUPLICATE_VALUE means the unique Seat_Key__c refused a seat
     * (someone else got it first). "Record Currently Unavailable" means the event lock could not be obtained in time.
     */
    public static GatherlyException asGatherly(Exception ex) {
        if (ex instanceof GatherlyException) {
            return (GatherlyException) ex;
        }
        if (ex instanceof DmlException && ((DmlException) ex).getDmlType(0) == StatusCode.DUPLICATE_VALUE) {
            return new GatherlyException('Sorry, one of those seats was just taken. Please pick another seat.');
        }
        if (ex instanceof QueryException && ex.getMessage().contains('Record Currently Unavailable')) {
            return new GatherlyException('Lots of people are booking right now. Please try again in a moment.');
        }
        return new GatherlyException(ex.getMessage());
    }
}
