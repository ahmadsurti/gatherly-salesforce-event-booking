/**
 * Paid bookings. Gateway independent: the gateway (see GatherlyPaymentGateway) only opens a payment session and tells us
 * "paid" or "failed". Everything that matters happens here.
 *
 * Lead first: a guest is a lead as soon as we have their details. Stages of a booking (Opportunity):
 *   Pending Payment  seats are HELD for them (real Booked_Seat rows, so nobody else can take them) until Hold_Expires__c
 *   Confirmed        paid. Only now is the lead converted into a contact and account.
 *   Expired          the hold ran out (or the approval lapsed). Seats are released.
 *   Approved         VIP: approved by the Approver, holds NO seat yet. Their pay link works until Approval_Expires__c,
 *                    and every click starts a fresh seat hold if a VIP seat is free. First to pay gets the seat.
 * A payment that arrives late still confirms if its seats are still free. Only when the seats are gone is Needs_Refund__c set.
 */
public without sharing class GatherlyCheckout {
    public class Checkout {
        @AuraEnabled
        public String state; // PAY | CONFIRMED | GONE | EXPIRED | INVALID
        @AuraEnabled
        public String message;
        @AuraEnabled
        public GatherlyPayments.Session session;
        @AuraEnabled
        public GatherlyService.Result result;
    }

    /** What the pay-link page shows before the guest taps Pay. */
    public class PayInfo {
        @AuraEnabled
        public String state; // READY | PAID | EXPIRED | INVALID
        @AuraEnabled
        public Id eventId;
        @AuraEnabled
        public String eventName;
        @AuraEnabled
        public Datetime eventStart;
        @AuraEnabled
        public String venue;
        @AuraEnabled
        public Integer seats;
        @AuraEnabled
        public Decimal amount;
        @AuraEnabled
        public Datetime payBy;
        @AuraEnabled
        public String guestName;
        @AuraEnabled
        public String reference;
    }

    private static final String PENDING = 'Pending Payment';
    private static final String EXPIRED = 'Expired';

    private static final String BOOKING_FIELDS =
        'Id, Event__c, StageName, Seats__c, Seat_Labels__c, Is_VIP__c, Hold_Expires__c, Approval_Expires__c, Pay_Token__c, Payment_Ref__c, ' +
        'Reference__c, Needs_Refund__c, Gateway_Order_Id__c, Gateway_Payment_Id__c, Guest_First_Name__c, Guest_Last_Name__c, Guest_Email__c, Guest_Phone__c, Guest_Company__c, Contact__c, Lead__c';

    // ---------------------------------------------------------------- 1. lead first

    /** Called when the guest finishes the details step, so even someone who never pays is a lead. */
    public static void captureLead(Id eventId, GatherlyService.Guest guest) {
        GatherlyService.Guest g = GatherlyService.clean(guest);
        GatherlyService.leadFor(g, GatherlyService.getEvent(eventId));
    }

    // ---------------------------------------------------------------- 2. public seats

    public static Checkout startPayment(Id eventId, GatherlyService.Guest guest, List<String> seatLabels) {
        GatherlyService.Guest g = GatherlyService.clean(guest);
        Set<String> wanted = new Set<String>(seatLabels == null ? new List<String>() : seatLabels);
        GatherlyService.assertSeatCount(wanted.size());
        if (seatLabels.size() != wanted.size()) {
            throw new GatherlyService.GatherlyException('The same seat was selected twice.');
        }
        Product2 preview = GatherlyService.getEvent(eventId);
        Decimal amount = GatherlyPricing.ticketPrice(preview) * wanted.size();
        if (amount <= 0) {
            // free event: nothing to pay, book it straight away (still lead first, then converted)
            Checkout done = new Checkout();
            done.state = 'CONFIRMED';
            done.result = GatherlyService.bookSeats(eventId, g, seatLabels);
            return done;
        }
        Savepoint sp = Database.setSavepoint();
        try {
            Product2 e = GatherlyService.lockEvent(eventId);
            GatherlyService.assertOpen(e);
            releaseExpired(new Set<Id>{ eventId });
            e = GatherlyService.getEvent(eventId); // fresh numbers once expired holds are gone
            List<String> sorted = GatherlyService.checkPublicSeats(e, wanted);

            Opportunity o = GatherlyService.newBooking(e, g, PENDING, sorted.size());
            o.Lead__c = GatherlyService.leadFor(g, e);
            o.Seat_Labels__c = String.join(sorted, ', ');
            o.Hold_Expires__c = System.now().addMinutes(GatherlyPayments.holdMinutes());
            o.Payment_Ref__c = GatherlyPayments.token();
            GatherlyService.saveBooking(o, e, false);
            GatherlyService.insertSeats(o.Id, eventId, sorted, false); // the hold: unique Seat_Key__c keeps everyone else out

            Checkout c = new Checkout();
            c.state = 'PAY';
            c.session = openSession(o, e, g, amount);
            c.result = GatherlyService.resultOf(o.Id, sorted);
            return c;
        } catch (Exception ex) {
            Database.rollback(sp);
            throw GatherlyService.asGatherly(ex);
        }
    }

    // ---------------------------------------------------------------- 3. VIP pay link

    public static PayInfo payInfo(String token) {
        PayInfo info = new PayInfo();
        Opportunity o = byToken(token, false);
        if (o == null) {
            info.state = 'INVALID';
            return info;
        }
        Product2 e = GatherlyService.getEvent(o.Event__c);
        info.eventId = e.Id;
        info.eventName = e.Name;
        info.eventStart = e.Start__c;
        info.venue = e.Venue__r.Name + ', ' + e.Venue__r.City__c;
        info.seats = o.Seats__c.intValue();
        info.amount = GatherlyPricing.vipPrice(e) * o.Seats__c;
        info.payBy = o.Approval_Expires__c;
        info.guestName = o.Guest_First_Name__c;
        info.reference = o.Reference__c;
        if (o.StageName == 'Confirmed') {
            info.state = 'PAID';
        } else if (isLive(o)) {
            info.state = 'READY';
        } else {
            info.state = 'EXPIRED';
        }
        return info;
    }

    /** Each tap on the pay link: take VIP seats if some are free and open payment; otherwise the guest joins the interested list. */
    public static Checkout startVipPayment(String token) {
        Checkout c = new Checkout();
        Opportunity o = byToken(token, true);
        if (o == null) {
            c.state = 'INVALID';
            c.message = 'This payment link is not valid.';
            return c;
        }
        Savepoint sp = Database.setSavepoint();
        try {
            Product2 e = GatherlyService.lockEvent(o.Event__c);
            releaseExpired(new Set<Id>{ e.Id });
            o = byToken(token, true); // re-read: a lapsed hold may just have been released
            if (o.StageName == 'Confirmed') {
                c.state = 'CONFIRMED';
                c.result = GatherlyService.resultOf(o.Id, labels(o));
                return c;
            }
            if (!isLive(o)) {
                c.state = 'EXPIRED';
                c.message = 'This approval has expired.';
                return c;
            }
            GatherlyService.assertOpen(e);
            GatherlyService.Guest g = GatherlyService.guestOf(o);
            if (o.StageName == PENDING) {
                // they already hold seats: just open payment again
                c.state = 'PAY';
                c.session = openSession(o, e, g, GatherlyPricing.vipPrice(e) * o.Seats__c);
                c.result = GatherlyService.resultOf(o.Id, labels(o));
                return c;
            }
            e = GatherlyService.getEvent(e.Id);
            Set<String> taken = GatherlyService.takenSeats(e.Id);
            List<String> free = new List<String>();
            for (String s : GatherlyService.vipSeats(e)) {
                if (!taken.contains(s) && free.size() < o.Seats__c) {
                    free.add(s);
                }
            }
            if (free.size() < o.Seats__c) {
                // the VIP seats went to people who paid first: no payment is taken, they join the interested list
                o.StageName = 'Interested';
                o.Is_VIP__c = false;
                o.Pay_Token__c = null;
                o.Approval_Expires__c = null;
                update as system o;
                c.state = 'GONE';
                c.message = 'The VIP seats went to guests who paid first. We have added you to the interested list.';
                return c;
            }
            o.StageName = PENDING;
            o.Seat_Labels__c = String.join(free, ', ');
            o.Hold_Expires__c = System.now().addMinutes(GatherlyPayments.holdMinutes());
            o.Payment_Ref__c = GatherlyPayments.token();
            update as system o;
            GatherlyService.insertSeats(o.Id, e.Id, free, true);
            Decimal amount = GatherlyPricing.vipPrice(e) * o.Seats__c;
            if (amount <= 0) {
                c.state = 'CONFIRMED';
                c.result = confirm(o.Payment_Ref__c);
                return c;
            }
            c.state = 'PAY';
            c.session = openSession(o, e, g, amount);
            c.result = GatherlyService.resultOf(o.Id, free);
            return c;
        } catch (Exception ex) {
            Database.rollback(sp);
            throw GatherlyService.asGatherly(ex);
        }
    }

    /** The approval lapsed and the guest still wants in: back to the Approver's inbox. */
    public static void requestAgain(String token) {
        Opportunity o = byToken(token, true);
        if (o == null || o.StageName == 'Confirmed' || isLive(o)) {
            throw new GatherlyService.GatherlyException('Nothing to request again here.');
        }
        o.StageName = 'Requested';
        o.Is_VIP__c = true;
        o.Pay_Token__c = null;
        o.Approval_Expires__c = null;
        o.Hold_Expires__c = null;
        update as system o;
    }

    // ---------------------------------------------------------------- 4. gateway callbacks

    /**
     * The payment went through (the gateway's webhook calls this; the test gateway calls it from the test screen).
     * Safe to call twice. A late payment confirms if its seats are still free, otherwise it is flagged for a refund.
     */
    public static GatherlyService.Result confirm(String ref) {
        Opportunity o = byRef(ref);
        if (o == null) {
            throw new GatherlyService.GatherlyException('Unknown payment reference.');
        }
        if (o.StageName == 'Confirmed') {
            return GatherlyService.resultOf(o.Id, labels(o)); // already done (duplicate message from the gateway)
        }
        Savepoint sp = Database.setSavepoint();
        try {
            Product2 e = GatherlyService.lockEvent(o.Event__c);
            List<String> seats = labels(o);
            if (o.StageName != PENDING) {
                // the hold was released: take the same seats back if they are still free (any free VIP seats for a VIP booking)
                if (o.StageName != EXPIRED && o.StageName != 'Approved') {
                    throw new GatherlyService.GatherlyException('This payment does not match an open booking.');
                }
                Set<String> taken = GatherlyService.takenSeats(e.Id);
                List<String> retake = new List<String>();
                if (o.Is_VIP__c) {
                    for (String s : GatherlyService.vipSeats(e)) {
                        if (!taken.contains(s) && retake.size() < o.Seats__c) {
                            retake.add(s);
                        }
                    }
                } else {
                    Set<String> layout = new Set<String>(GatherlyService.allSeats(e));
                    for (String s : seats) {
                        if (layout.contains(s) && !taken.contains(s)) {
                            retake.add(s);
                        }
                    }
                }
                if (retake.size() < o.Seats__c) {
                    o.Needs_Refund__c = true;
                    update as system o;
                    GatherlyService.Result lost = GatherlyService.resultOf(o.Id, new List<String>());
                    lost.status = 'NeedsRefund';
                    return lost;
                }
                seats = retake;
                GatherlyService.insertSeats(o.Id, e.Id, seats, o.Is_VIP__c == true);
            }
            seats.sort();
            o.Contact__c = GatherlyService.findOrCreateContact(GatherlyService.guestOf(o), e.Event_Owner__c, e.Id); // lead converts HERE
            o.AccountId = [SELECT AccountId FROM Contact WHERE Id = :o.Contact__c WITH SYSTEM_MODE].AccountId;
            o.StageName = 'Confirmed';
            o.Hold_Expires__c = null;
            o.Seat_Labels__c = String.join(seats, ', ');
            update as system o; // the booking confirmation flow emails the guest
            GatherlyService.linkContactRole(o);
            return GatherlyService.resultOf(o.Id, seats);
        } catch (Exception ex) {
            Database.rollback(sp);
            throw GatherlyService.asGatherly(ex);
        }
    }

    /** The payment failed or was cancelled: free the seats now instead of waiting for the hold to run out. */
    public static void fail(String ref) {
        Opportunity o = byRef(ref);
        if (o != null && o.StageName == PENDING) {
            Product2 e = GatherlyService.lockEvent(o.Event__c);
            release(new List<Opportunity>{ o }, System.now());
        }
    }

    /** For redirect gateways: the page the guest returns to asks what happened. */
    public static GatherlyService.Result status(String ref) {
        Opportunity o = byRef(ref);
        if (o == null) {
            throw new GatherlyService.GatherlyException('Unknown payment reference.');
        }
        GatherlyService.Result r = GatherlyService.resultOf(o.Id, o.StageName == 'Confirmed' ? labels(o) : new List<String>());
        if (o.StageName != 'Confirmed' && o.Needs_Refund__c == true) {
            r.status = 'NeedsRefund'; // paid, but the seats are gone or the amount was wrong
        }
        return r;
    }

    // ---------------------------------------------------------------- holds

    /** Lapsed holds give their seats back; lapsed approvals expire. Run lazily on every look at an event, and hourly by the sweeper. */
    public static void releaseExpired(Set<Id> eventIds) {
        Datetime now = System.now();
        if (eventIds == null) {
            eventIds = new Map<Id, Product2>([SELECT Id FROM Product2 WHERE Is_Event__c = TRUE WITH SYSTEM_MODE]).keySet();
        }
        List<Opportunity> due = [
            SELECT Id, Event__c, StageName, Is_VIP__c, Approval_Expires__c, Hold_Expires__c
            FROM Opportunity
            WHERE Event__c IN :eventIds AND ((StageName = :PENDING AND Hold_Expires__c < :now) OR (StageName = 'Approved' AND Approval_Expires__c < :now))
            WITH SYSTEM_MODE
        ];
        release(due, now);
    }

    private static void release(List<Opportunity> due, Datetime now) {
        if (due.isEmpty()) {
            return;
        }
        Set<Id> holding = new Set<Id>();
        List<Opportunity> changes = new List<Opportunity>();
        for (Opportunity o : due) {
            Boolean stillApproved = o.Is_VIP__c == true && o.Approval_Expires__c != null && o.Approval_Expires__c > now;
            Opportunity c = new Opportunity(Id = o.Id, StageName = o.StageName == PENDING && stillApproved ? 'Approved' : EXPIRED, Hold_Expires__c = null);
            if (o.StageName == PENDING) {
                holding.add(o.Id);
                if (o.Is_VIP__c == true) {
                    c.Seat_Labels__c = null; // a VIP booking gets whichever VIP seats are free when they next pay
                }
            }
            changes.add(c);
        }
        delete as system [SELECT Id FROM Booked_Seat__c WHERE Opportunity__c IN :holding WITH SYSTEM_MODE];
        update as system changes;
    }

    // ---------------------------------------------------------------- helpers

    /**
     * The payment "session" the site shows right after seats are held. It makes no gateway call (Salesforce does not allow a
     * callout after saving data in the same step): the test gateway is ready at once, a real gateway is called when the guest
     * taps Pay (gatewaySession).
     */
    private static GatherlyPayments.Session openSession(Opportunity o, Product2 e, GatherlyService.Guest g, Decimal amount) {
        GatherlyPayments.Session s = new GatherlyPayments.Session();
        s.mode = GatherlyPayments.isTestGateway() ? 'FAKE' : 'GATEWAY';
        s.ref = o.Payment_Ref__c;
        s.amount = amount;
        s.expiresAt = o.Hold_Expires__c;
        return s;
    }

    /** The guest tapped Pay on a real gateway: what its payment window needs. */
    public static GatherlyPayments.Session gatewaySession(String ref) {
        Opportunity o = peek(ref);
        if (o == null || o.StageName != PENDING) {
            throw new GatherlyService.GatherlyException('This payment is no longer open. Please start your booking again.');
        }
        Product2 e = GatherlyService.getEvent(o.Event__c);
        GatherlyPayments.Order order = new GatherlyPayments.Order();
        order.ref = ref;
        order.amount = (o.Is_VIP__c == true ? GatherlyPricing.vipPrice(e) : GatherlyPricing.ticketPrice(e)) * o.Seats__c;
        order.description = e.Name + ' - ' + o.Seats__c.intValue() + ' seat(s)';
        order.guestName = o.Guest_First_Name__c + ' ' + o.Guest_Last_Name__c;
        order.guestEmail = o.Guest_Email__c;
        order.guestPhone = o.Guest_Phone__c;
        order.expiresAt = o.Hold_Expires__c;
        return GatherlyPayments.gateway().createSession(order);
    }

    /**
     * The Razorpay webhook says a payment was captured for this booking reference. The amount must be exactly what the booking
     * costs: the browser chose the amount it sent to Razorpay, so a guest could have lowered it. A wrong amount never confirms;
     * it is flagged Needs Refund instead. Safe to repeat.
     */
    public static void confirmPaid(String ref, String paymentId, Long paise, String currencyCode) {
        Opportunity o = peek(ref);
        if (o == null || o.StageName == 'Confirmed') {
            return;
        }
        Product2 e = GatherlyService.getEvent(o.Event__c);
        Decimal price = o.Is_VIP__c == true ? GatherlyPricing.vipPrice(e) : GatherlyPricing.ticketPrice(e);
        Long expected = (price * o.Seats__c * 100).setScale(0, RoundingMode.HALF_UP).longValue();
        Boolean right = paise == expected && currencyCode == 'INR';
        update as system new Opportunity(Id = o.Id, Gateway_Payment_Id__c = paymentId, Needs_Refund__c = right ? o.Needs_Refund__c : true);
        if (right) {
            confirm(ref);
        }
    }

    private static Opportunity peek(String ref) {
        if (String.isBlank(ref) || ref.length() < 20) {
            return null;
        }
        List<Opportunity> rows = Database.query('SELECT ' + BOOKING_FIELDS + ' FROM Opportunity WHERE Payment_Ref__c = :ref LIMIT 1', AccessLevel.SYSTEM_MODE);
        return rows.isEmpty() ? null : rows[0];
    }

    private static List<String> labels(Opportunity o) {
        List<String> out = new List<String>();
        if (String.isNotBlank(o.Seat_Labels__c)) {
            for (String s : o.Seat_Labels__c.split(',')) {
                out.add(s.trim());
            }
        }
        return out;
    }

    /** A booking the guest can still pay for: holding seats right now, or approved and not yet lapsed. */
    private static Boolean isLive(Opportunity o) {
        Datetime now = System.now();
        if (o.StageName == PENDING) {
            return o.Is_VIP__c == true ? o.Approval_Expires__c == null || o.Approval_Expires__c > now : o.Hold_Expires__c > now;
        }
        return o.StageName == 'Approved' && o.Approval_Expires__c != null && o.Approval_Expires__c > now;
    }

    private static Opportunity byToken(String token, Boolean lock) {
        if (String.isBlank(token) || token.length() < 20) {
            return null;
        }
        String q = 'SELECT ' + BOOKING_FIELDS + ' FROM Opportunity WHERE Pay_Token__c = :token LIMIT 1' + (lock ? ' FOR UPDATE' : '');
        List<Opportunity> rows = Database.query(q, AccessLevel.SYSTEM_MODE);
        return rows.isEmpty() ? null : rows[0];
    }

    private static Opportunity byRef(String ref) {
        if (String.isBlank(ref) || ref.length() < 20) {
            return null;
        }
        List<Opportunity> rows = Database.query('SELECT ' + BOOKING_FIELDS + ' FROM Opportunity WHERE Payment_Ref__c = :ref LIMIT 1 FOR UPDATE', AccessLevel.SYSTEM_MODE);
        return rows.isEmpty() ? null : rows[0];
    }
}
