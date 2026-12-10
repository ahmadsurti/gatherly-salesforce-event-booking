/**
 * Paid bookings: seat holds, payment, confirmation, failure and lapsed holds. Gateway independent: the gateway (see
 * GatherlyPaymentGateway) only opens a payment session and tells us "paid" or "failed". Everything that matters happens here.
 *
 * Lead first: a guest is a lead as soon as we have their details. Stages of a booking (Opportunity):
 *   Pending Payment  seats are HELD for them (real Booked_Seat rows, so nobody else can take them) until Hold_Expires__c
 *   Confirmed        paid. Only now is the lead converted into a contact and account.
 *   Expired          the hold ran out (or the approval lapsed). Seats are released.
 *   Approved         VIP: approved by the Approver, holds NO seat yet. Their pay link works until Approval_Expires__c,
 *                    and every click starts a fresh seat hold if a VIP seat is free. First to pay gets the seat.
 *                    A waitlist offer (GatherlyWaitlist) is also an Approved booking, marked Waitlist_Offer__c.
 * A payment that arrives late still confirms if its seats are still free. Only when the seats are gone is Needs_Refund__c set.
 *
 * The hold lasts GatherlyPayments.holdMinutes() minutes (Gatherly Setting > Hold Minutes, 7 as shipped). Lapsed holds are freed by
 * releaseExpired. The steps that hold or confirm seats (start, startVipPayment, confirm) take a savepoint, lock the event first
 * (GatherlyService.lockEvent) and roll everything back on any error, so a failed step never leaves a half-made booking.
 *
 * Who calls it: GatherlySiteController (captureLead, startCheckout, payInfo, startVipCheckout, requestAgain, gatewaySession, paymentStatus,
 * payTest, and releaseExpired before it shows availability), GatherlyRazorpayWebhook (confirmPaid), GatherlyHoldSweeper (releaseExpired).
 * What it calls: GatherlyService (event lock, seats, bookings, leads), GatherlyAttendees, GatherlyPricing, GatherlyPayments (hold
 * length, gateway), and GatherlyWaitlist.offer whenever seats come back.
 * Emails: the flow Gatherly_Opp_Booking_Confirmation sends the confirmation when the stage becomes Confirmed. Apex sends none.
 */
public without sharing class GatherlyCheckout {
    /** What the site is told after a payment step. state: PAY (open payment), CONFIRMED, GONE (the seats went to others), EXPIRED, INVALID. */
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
        public Integer seats;
        @AuraEnabled
        public Decimal amount;
        @AuraEnabled
        public Datetime payBy;
        @AuraEnabled
        public String guestName;
        @AuraEnabled
        public Boolean isVip;
        @AuraEnabled
        public Boolean isOffer; // a seat offered from the waitlist, not an Approver's approval
    }

    private static final String PENDING = 'Pending Payment';
    private static final String EXPIRED = 'Expired';

    private static final String BOOKING_FIELDS =
        'Id, Event__c, StageName, Seats__c, Seat_Labels__c, Is_VIP__c, Hold_Expires__c, Approval_Expires__c, Pay_Token__c, Payment_Ref__c, ' +
        'Reference__c, Waitlist_Offer__c, Wants_VIP__c, Needs_Refund__c, Gateway_Payment_Id__c, Guest_First_Name__c, Guest_Last_Name__c, Guest_Email__c, Guest_Phone__c, Guest_Company__c, Contact__c, Lead__c, Ticket_Token__c';

    // ---------------------------------------------------------------- 1. lead first

    /**
     * Called when the guest finishes the details step (GatherlySiteController.captureLead), so even someone who never pays is a lead.
     * Every person on the booking who gave an email is a lead now; a person without one gets their lead when the booking is made
     * (nothing could match it to this one).
     */
    public static void captureLead(Id eventId, GatherlyService.Guest guest) {
        List<GatherlyService.Guest> people = GatherlyService.people(guest, 1 + (guest.others == null ? 0 : guest.others.size()));
        Product2 e = GatherlyService.getEvent(eventId);
        for (GatherlyService.Guest p : people) {
            if (p.email != null) {
                GatherlyService.leadFor(p, e);
            }
        }
    }

    // ---------------------------------------------------------------- 2. public seats

    /** Named-seat variant. The site does not use it (it sells by ticket count); the tests do. */
    public static Checkout startPayment(Id eventId, GatherlyService.Guest guest, List<String> seatLabels) {
        return start(eventId, guest, seatLabels, null);
    }

    /**
     * The booking form's Pay step (GatherlySiteController.startCheckout). The guest chose how many tickets, not which seats: the
     * first free ticket numbers are held for them. Makes a Lead and an Attendee__c per person and a Pending Payment booking, holds the
     * seats and returns a payment session. A free event is booked at once instead (nothing to pay).
     */
    public static Checkout startPayment(Id eventId, GatherlyService.Guest guest, Integer tickets) {
        return start(eventId, guest, null, tickets);
    }

    private static Checkout start(Id eventId, GatherlyService.Guest guest, List<String> seatLabels, Integer tickets) {
        Set<String> wanted = seatLabels == null ? null : GatherlyService.wantedSeats(seatLabels);
        if (wanted == null) {
            GatherlyService.assertSeatCount(tickets);
        }
        List<GatherlyService.Guest> people = GatherlyService.people(guest, wanted == null ? tickets : wanted.size());
        GatherlyService.Guest g = people[0];
        // a first read, outside the lock, only to learn the price
        Product2 preview = GatherlyService.getEvent(eventId);
        Decimal amount = GatherlyPricing.ticketPrice(preview) * (wanted == null ? tickets : wanted.size());
        if (amount <= 0) {
            // free event: nothing to pay, book it straight away (still lead first, then converted)
            Checkout done = new Checkout();
            done.state = 'CONFIRMED';
            done.result = wanted == null ? GatherlyService.bookTickets(eventId, guest, tickets) : GatherlyService.bookSeats(eventId, guest, seatLabels);
            return done;
        }
        // from here on it is one unit: lock the event, free lapsed holds, pick the seats, save. Any error undoes all of it
        Savepoint sp = Database.setSavepoint();
        try {
            Product2 e = GatherlyService.lockEvent(eventId);
            GatherlyService.assertOpen(e);
            // free lapsed holds first, otherwise their seats would still look taken
            releaseExpired(new Set<Id>{ eventId });
            e = GatherlyService.getEvent(eventId); // fresh numbers once expired holds are gone
            List<String> sorted = wanted == null ? GatherlyService.firstFreeSeats(e, tickets) : GatherlyService.checkPublicSeats(e, wanted);

            Opportunity o = GatherlyService.newBooking(e, g, PENDING, sorted.size());
            o.Lead__c = GatherlyService.leadFor(g, e);
            o.Seat_Labels__c = String.join(sorted, ', ');
            // the hold: the seats stay with this booking until this time; releaseExpired frees them after that
            o.Hold_Expires__c = System.now().addMinutes(GatherlyPayments.holdMinutes());
            // our own unguessable payment reference: the payment window sends it to Razorpay as a note and the webhook sends it back,
            // which is how a payment finds its booking
            o.Payment_Ref__c = GatherlyPayments.token();
            GatherlyService.saveBooking(o, e, false);
            GatherlyAttendees.add(o, e, people); // everyone on the booking is a lead now
            GatherlyService.insertSeats(o.Id, eventId, sorted, false); // the hold: unique Seat_Key__c keeps everyone else out

            Checkout c = new Checkout();
            c.state = 'PAY';
            c.session = openSession(o, amount);
            c.result = GatherlyService.resultOf(o.Id, sorted);
            return c;
        } catch (Exception ex) {
            Database.rollback(sp);
            throw GatherlyService.asGatherly(ex);
        }
    }

    // ---------------------------------------------------------------- 3. VIP pay link

    /**
     * Read only. What the pay-link page shows before the guest taps Pay: event, seats, amount and whether the link can still be used.
     * Called by GatherlySiteController.payInfo when the site opens ?pay=<token> (a VIP approval or a waitlist offer).
     */
    public static PayInfo payInfo(String token) {
        PayInfo info = new PayInfo();
        Opportunity o = find('Pay_Token__c', token, false);
        if (o == null) {
            info.state = 'INVALID';
            return info;
        }
        Product2 e = GatherlyService.getEvent(o.Event__c);
        info.eventId = e.Id;
        info.seats = o.Seats__c.intValue();
        info.amount = GatherlyPricing.seatPrice(e, o.Is_VIP__c) * o.Seats__c;
        info.isVip = o.Is_VIP__c == true;
        info.isOffer = o.Waitlist_Offer__c == true;
        info.payBy = o.Approval_Expires__c;
        info.guestName = o.Guest_First_Name__c;
        // READY while the booking can still be paid, PAID once confirmed, otherwise EXPIRED
        info.state = o.StageName == 'Confirmed' ? 'PAID' : (isLive(o) ? 'READY' : 'EXPIRED');
        return info;
    }

    /**
     * Each tap on a pay link (a VIP approval or a waitlist offer): take the seats if some are free and open payment; otherwise the
     * guest is back on the waitlist, in the same place in the queue. Called by GatherlySiteController.startVipCheckout.
     */
    public static Checkout startVipPayment(String token) {
        Checkout c = new Checkout();
        Opportunity o = find('Pay_Token__c', token, true);
        if (o == null) {
            c.state = 'INVALID';
            c.message = 'This payment link is not valid.';
            return c;
        }
        Savepoint sp = Database.setSavepoint();
        try {
            // lock the event, then free lapsed holds, so this guest sees every seat that is really free
            Product2 e = GatherlyService.lockEvent(o.Event__c);
            releaseExpired(new Set<Id>{ e.Id });
            o = find('Pay_Token__c', token, true); // re-read: a lapsed hold may just have been released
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
            Boolean vip = o.Is_VIP__c == true;
            Decimal amount = GatherlyPricing.seatPrice(e, vip) * o.Seats__c;
            if (o.StageName == PENDING) {
                // they already hold seats: just open payment again
                c.state = 'PAY';
                c.session = openSession(o, amount);
                c.result = GatherlyService.resultOf(o.Id, labels(o));
                return c;
            }
            // a VIP approval takes the next free seats behind the last venue row; a waitlist offer takes the next free ordinary seats.
            // Until this moment the approval or offer held no seat at all.
            List<String> free = vip ? GatherlyService.freeVipSeats(e, o.Seats__c) : GatherlyService.freePublicSeats(e, o.Seats__c.intValue());
            if (free.size() < o.Seats__c) {
                // the seats went to people who paid first: no payment is taken, and they wait in line again (a VIP guest is first in line for the next VIP seat)
                o.StageName = 'Interested';
                o.Wants_VIP__c = o.Wants_VIP__c == true || vip;
                o.Is_VIP__c = false;
                o.Waitlist_Offer__c = false;
                o.Pay_Token__c = null;
                o.Approval_Expires__c = null;
                update as system o;
                GatherlyService.repriceBooking(o.Id, GatherlyPricing.seatPrice(e, false));
                c.state = 'GONE';
                c.message = 'Those seats went to guests who paid first. You are still on the waitlist, and we will email you if one frees up.';
                return c;
            }
            o.StageName = PENDING;
            o.Seat_Labels__c = String.join(free, ', ');
            o.Hold_Expires__c = System.now().addMinutes(GatherlyPayments.holdMinutes());
            o.Payment_Ref__c = GatherlyPayments.token();
            update as system o;
            GatherlyService.insertSeats(o.Id, e.Id, free, true);
            if (amount <= 0) {
                c.state = 'CONFIRMED';
                c.result = confirm(o.Payment_Ref__c);
                return c;
            }
            c.state = 'PAY';
            c.session = openSession(o, amount);
            c.result = GatherlyService.resultOf(o.Id, free);
            return c;
        } catch (Exception ex) {
            Database.rollback(sp);
            throw GatherlyService.asGatherly(ex);
        }
    }

    /**
     * The approval lapsed and the guest still wants in: back to the Approver's inbox. A waitlist offer that ran out goes back on the
     * waitlist instead. Called by GatherlySiteController.requestAgain from the pay-link page.
     */
    public static void requestAgain(String token) {
        Opportunity o = find('Pay_Token__c', token, true);
        if (o == null || o.StageName == 'Confirmed' || isLive(o)) {
            throw new GatherlyService.GatherlyException('Nothing to request again here.');
        }
        if (o.Waitlist_Offer__c == true) { // a waitlist offer that ran out: back on the waitlist, as a public ticket
            Boolean wasVip = o.Is_VIP__c == true;
            o.Wants_VIP__c = o.Wants_VIP__c == true || wasVip;
            o.StageName = 'Interested';
            o.Is_VIP__c = false;
            o.Waitlist_Offer__c = false;
            o.Pay_Token__c = null;
            o.Approval_Expires__c = null;
            o.Hold_Expires__c = null;
            update as system o;
            if (wasVip) {
                GatherlyService.repriceBooking(o.Id, GatherlyPricing.seatPrice(GatherlyService.getEvent(o.Event__c), false));
            }
            return;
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
     * The payment went through. Called by confirmPaid (the Razorpay webhook), by startVipPayment when the amount is zero, and by
     * GatherlySiteController.payTest (the test gateway's Pay button).
     * Safe to call twice. A late payment confirms if its seats are still free, otherwise it is flagged for a refund.
     */
    public static GatherlyService.Result confirm(String ref) {
        Opportunity o = find('Payment_Ref__c', ref, true);
        if (o == null) {
            throw new GatherlyService.GatherlyException('Unknown payment reference.');
        }
        if (o.StageName == 'Confirmed') {
            return GatherlyService.resultOf(o.Id, labels(o)); // already done (duplicate message from the gateway)
        }
        Savepoint sp = Database.setSavepoint();
        try {
            // lock the event, so a late payment cannot take seats that someone else is booking at the same moment
            Product2 e = GatherlyService.lockEvent(o.Event__c);
            List<String> seats = labels(o);
            // Late payment: the hold was released (Expired), or this is an approval or offer that holds no seats yet.
            // Take seats again if they are free, otherwise the money has arrived for nothing and the booking is flagged for a refund.
            if (o.StageName != PENDING) {
                // the hold was released: take the same seats back if they are still free (any free VIP seats for a VIP booking)
                if (o.StageName != EXPIRED && o.StageName != 'Approved') {
                    throw new GatherlyService.GatherlyException('This payment does not match an open booking.');
                }
                List<String> retake = new List<String>();
                if (o.Is_VIP__c) {
                    retake = GatherlyService.freeVipSeats(e, o.Seats__c);
                } else if (seats.isEmpty()) {
                    retake = GatherlyService.freePublicSeats(e, o.Seats__c.intValue()); // an offer holds no seats until it is paid
                } else {
                    Set<String> taken = GatherlyService.takenSeats(e.Id);
                    Set<String> layout = new Set<String>(GatherlyService.allSeats(e));
                    for (String s : seats) {
                        if (layout.contains(s) && !taken.contains(s)) {
                            retake.add(s);
                        }
                    }
                }
                if (retake.size() < o.Seats__c) {
                    // the organizer refunds this one by hand in Razorpay and then clears the box
                    o.Needs_Refund__c = true;
                    update as system o;
                    GatherlyCases.openRefundCase(o.Id);
                    GatherlyService.Result lost = GatherlyService.resultOf(o.Id, new List<String>());
                    // "NeedsRefund" is a status only the site sees; it is not an Opportunity stage
                    lost.status = 'NeedsRefund';
                    return lost;
                }
                seats = retake;
                GatherlyService.insertSeats(o.Id, e.Id, seats, o.Is_VIP__c == true);
            }
            // sorted, so GatherlyAttendees.confirm gives person 1 the first ticket number, person 2 the next, and so on
            seats.sort();
            // People are confirmed BEFORE the booking is saved as Confirmed: confirm also fills Attendee_Links_Html__c on o, so the links
            // are part of the very save that makes the confirmation email flow fire.
            o.Contact__c = GatherlyAttendees.confirm(o, e, seats); // every person's lead converts HERE, into their own contact and account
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

    /**
     * The payment failed or was cancelled: free the seats now instead of waiting for the hold to run out. Only the test payment
     * screen calls it (GatherlySiteController.payTest, the Fail button); with Razorpay an unpaid hold simply lapses.
     */
    public static void fail(String ref) {
        Opportunity o = find('Payment_Ref__c', ref, true);
        if (o != null && o.StageName == PENDING) {
            // lock before releasing, like every other change of seats
            GatherlyService.lockEvent(o.Event__c);
            release(new List<Opportunity>{ o }, System.now());
            GatherlyWaitlist.offer(new Set<Id>{ o.Event__c }); // the seat is free again: offer it to the waitlist now
        }
    }

    /**
     * What happened to a payment reference. The site polls this (GatherlySiteController.paymentStatus, every 2 seconds for up to a
     * minute) after Razorpay's window says "paid", until the webhook has really confirmed the booking.
     */
    public static GatherlyService.Result status(String ref) {
        Opportunity o = find('Payment_Ref__c', ref, true);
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

    /**
     * Lapsed holds give their seats back; lapsed approvals expire. Run lazily whenever the site loads events, an event, a pulse, a pay
     * link or My events (GatherlySiteController), and every 15 minutes by GatherlyHoldSweeper. null = every event.
     */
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

    /**
     * Two kinds of lapse:
     *  - a Pending Payment hold whose time is up: its Booked_Seat__c rows are deleted. If the booking came from a VIP approval or a
     *    waitlist offer whose pay link is still valid it goes back to Approved (the link works again), otherwise it is Expired;
     *  - an Approved pay link whose time is up: it becomes Expired (it held no seats).
     * Afterwards the freed seats are offered to the waitlist straight away.
     */
    private static void release(List<Opportunity> due, Datetime now) {
        if (due.isEmpty()) {
            return;
        }
        Set<Id> holding = new Set<Id>();
        List<Opportunity> changes = new List<Opportunity>();
        for (Opportunity o : due) {
            Boolean stillApproved = o.Approval_Expires__c != null && o.Approval_Expires__c > now; // a VIP approval or a waitlist offer that has not lapsed
            Opportunity c = new Opportunity(Id = o.Id, StageName = o.StageName == PENDING && stillApproved ? 'Approved' : EXPIRED, Hold_Expires__c = null);
            if (o.StageName == PENDING) {
                holding.add(o.Id);
                if (o.Approval_Expires__c != null) {
                    c.Seat_Labels__c = null; // an approval or offer gets whichever seats are free when they next pay
                }
            }
            changes.add(c);
        }
        delete as system [SELECT Id FROM Booked_Seat__c WHERE Opportunity__c IN :holding WITH SYSTEM_MODE];
        update as system changes;
        Set<Id> events = new Set<Id>();
        for (Opportunity o : due) {
            events.add(o.Event__c);
        }
        GatherlyWaitlist.offer(events); // seats that came back go to the next people in line at once, not at the next sweep
    }

    // ---------------------------------------------------------------- helpers

    /**
     * The payment "session" the site shows right after seats are held. It makes no gateway call (Salesforce does not allow a
     * callout after saving data in the same step): the test gateway is ready at once, a real gateway is called when the guest
     * taps Pay (gatewaySession).
     */
    private static GatherlyPayments.Session openSession(Opportunity o, Decimal amount) {
        GatherlyPayments.Session s = new GatherlyPayments.Session();
        s.mode = GatherlyPayments.isTestGateway() ? 'FAKE' : 'GATEWAY';
        s.ref = o.Payment_Ref__c;
        s.amount = amount;
        s.expiresAt = o.Hold_Expires__c;
        return s;
    }

    /** The guest tapped Pay on a real gateway: what its payment window needs. Called by GatherlySiteController.gatewaySession. */
    public static GatherlyPayments.Session gatewaySession(String ref) {
        Opportunity o = find('Payment_Ref__c', ref, false);
        if (o == null || o.StageName != PENDING) {
            throw new GatherlyService.GatherlyException('This payment is no longer open. Please start your booking again.');
        }
        Product2 e = GatherlyService.getEvent(o.Event__c);
        GatherlyPayments.Order order = new GatherlyPayments.Order();
        order.ref = ref;
        order.amount = GatherlyPricing.seatPrice(e, o.Is_VIP__c) * o.Seats__c;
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
        Opportunity o = find('Payment_Ref__c', ref, false);
        // unknown reference or already confirmed: nothing to do (the webhook still answers 200, so Razorpay stops retrying)
        if (o == null || o.StageName == 'Confirmed') {
            return;
        }
        // the price is worked out again here from the event; the amount the browser sent to Razorpay is never trusted
        Decimal price = GatherlyPricing.seatPrice(GatherlyService.getEvent(o.Event__c), o.Is_VIP__c);
        // Razorpay reports paise (100 paise = 1 rupee)
        Long expected = (price * o.Seats__c * 100).setScale(0, RoundingMode.HALF_UP).longValue();
        Boolean right = paise == expected && currencyCode == 'INR';
        // the payment id is saved even when the amount is wrong, so the organizer can find that payment in Razorpay and refund it
        update as system new Opportunity(Id = o.Id, Gateway_Payment_Id__c = paymentId, Needs_Refund__c = right ? o.Needs_Refund__c : true);
        if (right) {
            confirm(ref);
        } else {
            GatherlyCases.openRefundCase(o.Id);
        }
    }

    /** The seat labels saved on the booking (a comma separated text) as a list. */
    private static List<String> labels(Opportunity o) {
        List<String> out = new List<String>();
        if (String.isNotBlank(o.Seat_Labels__c)) {
            for (String s : o.Seat_Labels__c.split(',')) {
                out.add(s.trim());
            }
        }
        return out;
    }

    /**
     * A booking the guest can still pay for: holding seats right now, or approved and not yet lapsed. A Pending Payment booking that came
     * from an approval or offer lives until that approval expires; an ordinary one until its hold ends.
     */
    private static Boolean isLive(Opportunity o) {
        Datetime now = System.now();
        if (o.StageName == PENDING) {
            return o.Approval_Expires__c != null ? o.Approval_Expires__c > now : o.Hold_Expires__c > now;
        }
        return o.StageName == 'Approved' && o.Approval_Expires__c != null && o.Approval_Expires__c > now;
    }

    /**
     * One booking found by its Pay_Token__c (VIP link) or Payment_Ref__c (payment), or null if the value is blank, too short to be
     * real, or unknown. lock = hold the row until the end of the transaction. `field` is always one of the two constants above.
     */
    private static Opportunity find(String field, String value, Boolean lock) {
        // real tokens are 32 characters long; a blank or short value must never match a row
        if (String.isBlank(value) || value.length() < 20) {
            return null;
        }
        List<Opportunity> rows = Database.query(
            'SELECT ' + BOOKING_FIELDS + ' FROM Opportunity WHERE ' + field + ' = :value LIMIT 1' + (lock ? ' FOR UPDATE' : ''), AccessLevel.SYSTEM_MODE
        );
        return rows.isEmpty() ? null : rows[0];
    }
}
