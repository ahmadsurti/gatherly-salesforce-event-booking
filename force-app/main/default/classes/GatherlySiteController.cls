/**
 * The public (guest, no login) API of the Gatherly site. The gatherlySite component calls it through @salesforce/apex imports; it is
 * the only Apex that component uses. Guests have no record access of their own, so it runs without sharing, and every rule lives in
 * the classes it calls: GatherlyService, GatherlyCheckout, GatherlyTicket, GatherlyMine and GatherlyEnquiry.
 *
 * Every method follows one pattern: check what only the site can check (requireDetails: the phone and everyone's details), call the
 * rule class, and turn any exception into a message that is safe for guests (toAura). Several methods first free lapsed seat holds
 * (GatherlyCheckout.releaseExpired), so seats are never wrongly shown as taken.
 * Event lists show only Published, upcoming events; the event page needs a Published event. The staff screens use their own
 * controllers (GatherlyApprovalController, GatherlyDashboardController, GatherlySeatMapController).
 * book() is not used by the site (it sells by ticket count through startCheckout); the tests use it.
 */
public without sharing class GatherlySiteController {
    // ---- events and the live event page

    /** The home page list: published events that have not started (at most 100), with speakers and pictures. Called by gatherlySite on load. */
    @AuraEnabled
    public static List<GatherlyEventView> getEvents() {
        GatherlyCheckout.releaseExpired(null); // holds that ran out give their seats back before anyone sees availability
        List<GatherlyEventView> out = new List<GatherlyEventView>();
        for (Product2 e : [
            SELECT Id, Name, Status__c, Type_Name__c, Start__c, End__c, Description, Image_URL__c, Image_URLs__c, Tagline__c,
                Special_Requests__c, Ticket_Price__c, VIP_Price__c, Capacity__c, Public_Seats_Left__c,
                Seats_Booked__c, Seats_Held__c, VIP_Seats_Given__c, Interested_Seats__c, Venue__r.Name, Venue__r.City__c, Venue__r.Address__c
            FROM Product2
            WHERE Is_Event__c = TRUE AND Status__c = 'Published' AND Start__c > :System.now()
            WITH SYSTEM_MODE ORDER BY Start__c
            LIMIT 100
        ]) {
            out.add(new GatherlyEventView(e));
        }
        GatherlyCardData.fill(out);
        return out;
    }

    /** One event for the event page, with the seat map data (taken and VIP seats). Called by gatherlySite when a guest opens an event. */
    @AuraEnabled
    public static GatherlyEventView getEvent(Id eventId) {
        try {
            GatherlyCheckout.releaseExpired(new Set<Id>{ eventId });
            Product2 e = GatherlyService.getEvent(eventId);
            if (e.Status__c != 'Published') {
                throw new GatherlyService.GatherlyException('This event is not available.');
            }
            GatherlyEventView view = new GatherlyEventView(e).withSeatMap(e);
            GatherlyCardData.fill(new List<GatherlyEventView>{ view });
            return view;
        } catch (Exception ex) {
            throw toAura(ex);
        }
    }

    /** What changes while someone looks at an event page: the numbers behind the filling vessel. Small, so the page can ask every few seconds. */
    public class Pulse {
        @AuraEnabled
        public Integer seatsBooked;
        @AuraEnabled
        public Integer seatsHeld; // paying right now
        @AuraEnabled
        public Integer seatsOffered; // offered to the waitlist, waiting for payment
        @AuraEnabled
        public Integer seatsFilled;
        @AuraEnabled
        public Integer publicSeatsLeft;
        @AuraEnabled
        public Integer waitlistSeats;
        @AuraEnabled
        public Boolean isFull;
        @AuraEnabled
        public Datetime nextRelease; // the soonest moment a held or offered seat may come back
    }

    /**
     * The live numbers of one event for the filling vessel (gatherlyVessel). gatherlySite asks for it every 20 seconds while an event page
     * is visible. It frees lapsed holds first, so a seat that has just come back shows up.
     */
    @AuraEnabled
    public static Pulse pulse(Id eventId) {
        try {
            GatherlyCheckout.releaseExpired(new Set<Id>{ eventId }); // lapsed holds free their seats, and the waitlist is offered them
            Product2 e = GatherlyService.getEvent(eventId);
            if (e.Status__c != 'Published') {
                throw new GatherlyService.GatherlyException('This event is not available.');
            }
            GatherlyEventView v = new GatherlyEventView(e);
            Pulse p = new Pulse();
            p.seatsBooked = v.seatsBooked;
            p.seatsHeld = v.seatsHeld;
            p.seatsFilled = v.seatsFilled;
            p.publicSeatsLeft = v.publicSeatsLeft;
            p.waitlistSeats = v.waitlistSeats;
            p.isFull = v.isFull;
            Datetime now = System.now();
            p.seatsOffered = 0;
            for (Opportunity o : [
                SELECT Seats__c, Hold_Expires__c, Approval_Expires__c, StageName, Waitlist_Offer__c FROM Opportunity
                WHERE Event__c = :eventId AND ((StageName = 'Pending Payment' AND Hold_Expires__c > :now) OR (StageName = 'Approved' AND Waitlist_Offer__c = TRUE AND Approval_Expires__c > :now))
                WITH SYSTEM_MODE
            ]) {
                Datetime ends = o.StageName == 'Approved' ? o.Approval_Expires__c : o.Hold_Expires__c;
                p.nextRelease = p.nextRelease == null || ends < p.nextRelease ? ends : p.nextRelease;
                p.seatsOffered += o.StageName == 'Approved' ? o.Seats__c.intValue() : 0;
            }
            return p;
        } catch (Exception ex) {
            throw toAura(ex);
        }
    }

    // ---- booking without payment, VIP request and waitlist

    /** Confirms named seats without payment. Not called by the site (see the class comment); the tests use it. */
    @AuraEnabled
    public static GatherlyService.Result book(Id eventId, GatherlyService.Guest guest, List<String> seats) {
        try {
            GatherlyService.requireDetails(guest, seats == null ? null : seats.size());
            return GatherlyService.bookSeats(eventId, guest, seats);
        } catch (Exception ex) {
            throw toAura(ex);
        }
    }

    /** "Ask for a place": a VIP request once the event is full and VIP approvals are on. Called by gatherlySite. */
    @AuraEnabled
    public static GatherlyService.Result requestVip(Id eventId, GatherlyService.Guest guest, Integer seats, String note) {
        try {
            GatherlyService.requireDetails(guest, seats);
            return GatherlyService.requestVip(eventId, guest, seats, note);
        } catch (Exception ex) {
            throw toAura(ex);
        }
    }

    /** "Join the waitlist" when the seats asked for are not available. Called by gatherlySite. */
    @AuraEnabled
    public static GatherlyService.Result joinInterested(Id eventId, GatherlyService.Guest guest, Integer seats) {
        try {
            GatherlyService.requireDetails(guest, seats);
            return GatherlyService.joinInterested(eventId, guest, seats);
        } catch (Exception ex) {
            throw toAura(ex);
        }
    }

    // ---- lead first, then pay (see GatherlyCheckout)

    /** The booking form's heads-up: which of these emails already have a booking, request or waitlist place for this event. */
    @AuraEnabled
    public static Map<String, String> alreadyBooked(Id eventId, List<String> emails) {
        try {
            return GatherlyService.alreadyBooked(eventId, emails);
        } catch (Exception ex) {
            throw toAura(ex);
        }
    }

    /** Saves every person on the form as a Lead before any payment. gatherlySite calls it when the guest continues from the details step. */
    @AuraEnabled
    public static void captureLead(Id eventId, GatherlyService.Guest guest) {
        try {
            GatherlyService.requireDetails(guest, null);
            GatherlyCheckout.captureLead(eventId, guest);
        } catch (Exception ex) {
            throw toAura(ex);
        }
    }

    /** The Pay step: holds the seats and returns a payment session (see GatherlyCheckout.start). Called by gatherlySite. */
    @AuraEnabled
    public static GatherlyCheckout.Checkout startCheckout(Id eventId, GatherlyService.Guest guest, Integer tickets) {
        try {
            GatherlyService.requireDetails(guest, tickets);
            return GatherlyCheckout.startPayment(eventId, guest, tickets);
        } catch (Exception ex) {
            throw toAura(ex);
        }
    }

    /** What a pay link (?pay=<token>, a VIP approval or a waitlist offer) shows before the guest taps Pay. Called by gatherlySite. */
    @AuraEnabled
    public static GatherlyCheckout.PayInfo payInfo(String token) {
        try {
            GatherlyCheckout.releaseExpired(null);
            return GatherlyCheckout.payInfo(token);
        } catch (Exception ex) {
            throw toAura(ex);
        }
    }

    // ---- tickets

    /** The ticket page (?ticket=<token>) and the card shown right after payment. Called by gatherlySite. */
    @AuraEnabled
    public static GatherlyTicket.Info ticket(String token) {
        try {
            return GatherlyTicket.info(token);
        } catch (Exception ex) {
            throw toAura(ex);
        }
    }

    // ---- pay links and payment

    /** The Pay button on a pay link: takes the seats if they are still free and returns a payment session. Called by gatherlySite. */
    @AuraEnabled
    public static GatherlyCheckout.Checkout startVipCheckout(String token) {
        try {
            return GatherlyCheckout.startVipPayment(token);
        } catch (Exception ex) {
            throw toAura(ex);
        }
    }

    /** "Ask again" on a pay link that has run out: back to the Approver's inbox, or back on the waitlist. Called by gatherlySite. */
    @AuraEnabled
    public static void requestAgain(String token) {
        try {
            GatherlyCheckout.requestAgain(token);
        } catch (Exception ex) {
            throw toAura(ex);
        }
    }

    /**
     * What happened to a payment reference. gatherlySite polls it (every 2 seconds, up to a minute) after Razorpay's window says "paid",
     * because only Razorpay's webhook confirms a booking, never the browser.
     */
    @AuraEnabled
    public static GatherlyService.Result paymentStatus(String ref) {
        try {
            return GatherlyCheckout.status(ref);
        } catch (Exception ex) {
            throw toAura(ex);
        }
    }

    /**
     * The test payment screen's two buttons (called by gatherlySite). Only works while the test gateway is active: with a real gateway
     * the payment result comes from the gateway itself, never from the browser.
     */
    @AuraEnabled
    public static GatherlyService.Result payTest(String ref, Boolean success) {
        try {
            if (!GatherlyPayments.isTestGateway()) {
                throw new GatherlyService.GatherlyException('Test payments are switched off.');
            }
            if (success) {
                return GatherlyCheckout.confirm(ref);
            }
            GatherlyCheckout.fail(ref);
            GatherlyService.Result r = new GatherlyService.Result();
            r.status = 'Failed';
            return r;
        } catch (Exception ex) {
            throw toAura(ex);
        }
    }

    /** Real gateway: the guest tapped Pay. Returns what the payment window needs (Razorpay: key, amount, reference). Called by gatherlySite. */
    @AuraEnabled
    public static GatherlyPayments.Session gatewaySession(String ref) {
        try {
            return GatherlyCheckout.gatewaySession(ref);
        } catch (Exception ex) {
            throw toAura(ex);
        }
    }

    // ---- contact form (Web-to-Lead) with a captcha

    /** The public Turnstile key the contact form needs to draw its spam check. Called by gatherlySite. */
    @AuraEnabled
    public static String captchaSiteKey() {
        return GatherlyCaptcha.siteKey();
    }

    /** The contact form: checks the spam answer and saves a Lead (see GatherlyEnquiry.submitForm). Called by gatherlySite. */
    @AuraEnabled
    public static void submitEnquiry(GatherlyService.Guest guest, Id eventId, String message, String captchaToken, String website) {
        try {
            GatherlyEnquiry.submitForm(guest, eventId, message, captchaToken, website);
        } catch (Exception ex) {
            throw toAura(ex);
        }
    }

    /** The "Help with a booking" choice of the contact form: checks the spam answer and opens a support Case (see GatherlyCases.createFromWeb). Called by gatherlySite. */
    @AuraEnabled
    public static void submitHelp(GatherlyService.Guest guest, String reference, String topic, String message, String captchaToken, String website) {
        try {
            GatherlyCases.createFromWeb(guest, reference, topic, message, captchaToken, website);
        } catch (Exception ex) {
            throw toAura(ex);
        }
    }

    // ---- Help page (Knowledge)

    /** The Help page list: every article guests may read, without its text. Called by gatherlySite. */
    @AuraEnabled
    public static List<GatherlyHelp.Article> helpArticles() {
        return GatherlyHelp.articles();
    }

    /** One Help article with its text, or null when it does not exist for guests. Called by gatherlySite. */
    @AuraEnabled
    public static GatherlyHelp.Article helpArticle(String urlName) {
        return GatherlyHelp.article(urlName);
    }

    // ---- Refunds (My events)

    /** Step 1 of a guest refund: asks for the people to be refunded; a confirmation link goes to the booker's email. Called by gatherlySite (My events). */
    @AuraEnabled
    public static void requestRefund(String manageToken, List<String> ticketTokens) {
        try {
            GatherlyRefunds.requestByGuest(manageToken, ticketTokens);
        } catch (Exception ex) {
            throw toAura(ex);
        }
    }

    /** Step 2: what the emailed refund link (?refund=<token>) is about. Called by gatherlySite. */
    @AuraEnabled
    public static GatherlyRefunds.Offer refundOffer(String token) {
        try {
            return GatherlyRefunds.offerFor(token);
        } catch (Exception ex) {
            throw toAura(ex);
        }
    }

    /** Step 3: the booker pressed Confirm on the refund page. Called by gatherlySite. */
    @AuraEnabled
    public static GatherlyRefunds.Summary confirmRefund(String token) {
        try {
            return GatherlyRefunds.confirmByGuest(token);
        } catch (Exception ex) {
            throw toAura(ex);
        }
    }

    /**
     * Turns an exception into one the site can show. A GatherlyException message is written for guests and passes through; anything
     * else is logged and replaced by a general message, so internal details never reach a guest. GatherlyApprovalController uses it too.
     */
    public static AuraHandledException toAura(Exception ex) {
        String msg = ex instanceof GatherlyService.GatherlyException
            ? ex.getMessage()
            : 'Something went wrong. Please try again.';
        if (!(ex instanceof GatherlyService.GatherlyException)) {
            System.debug(LoggingLevel.ERROR, ex.getMessage() + '\n' + ex.getStackTraceString());
        }
        AuraHandledException aura = new AuraHandledException(msg);
        aura.setMessage(msg);
        return aura;
    }

    // ---- My events (no login)

    /** My events: the bookings behind the secrets this device holds. Nothing else is ever looked up by email. Called by gatherlySite. */
    @AuraEnabled
    public static GatherlyMine.Mine myBookings(List<String> tokens) {
        try {
            GatherlyCheckout.releaseExpired(null);
            return GatherlyMine.forTokens(tokens);
        } catch (Exception e) {
            throw toAura(e);
        }
    }

    /** A new device asks for a link. The answer is always the same, so it cannot be used to find out who has booked. Called by gatherlySite. */
    @AuraEnabled
    public static void sendMyEventsLink(String email) {
        // no try / catch here: requestLink never throws, so the answer cannot differ
        GatherlyMine.requestLink(email);
    }

    /** Opens the one-time link from the email (?mine=<token>): this device then holds the bookings of that address. Called by gatherlySite. */
    @AuraEnabled
    public static GatherlyMine.Mine openMyEventsLink(String token) {
        try {
            return GatherlyMine.openLink(token);
        } catch (Exception e) {
            throw toAura(e);
        }
    }
}
