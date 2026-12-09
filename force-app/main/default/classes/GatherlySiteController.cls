/**
 * Public (guest, no login) API for the Gatherly site.
 * Only exposes published, upcoming events and the three guest actions. Guests never get record
 * access of their own; all rules live in GatherlyService.
 */
public without sharing class GatherlySiteController {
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

    @AuraEnabled
    public static GatherlyService.Result book(Id eventId, GatherlyService.Guest guest, List<String> seats) {
        try {
            GatherlyService.requireDetails(guest, seats == null ? null : seats.size());
            return GatherlyService.bookSeats(eventId, guest, seats);
        } catch (Exception ex) {
            throw toAura(ex);
        }
    }

    @AuraEnabled
    public static GatherlyService.Result requestVip(Id eventId, GatherlyService.Guest guest, Integer seats, String note) {
        try {
            GatherlyService.requireDetails(guest, seats);
            return GatherlyService.requestVip(eventId, guest, seats, note);
        } catch (Exception ex) {
            throw toAura(ex);
        }
    }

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

    @AuraEnabled
    public static void captureLead(Id eventId, GatherlyService.Guest guest) {
        try {
            GatherlyService.requireDetails(guest, null);
            GatherlyCheckout.captureLead(eventId, guest);
        } catch (Exception ex) {
            throw toAura(ex);
        }
    }

    @AuraEnabled
    public static GatherlyCheckout.Checkout startCheckout(Id eventId, GatherlyService.Guest guest, Integer tickets) {
        try {
            GatherlyService.requireDetails(guest, tickets);
            return GatherlyCheckout.startPayment(eventId, guest, tickets);
        } catch (Exception ex) {
            throw toAura(ex);
        }
    }

    @AuraEnabled
    public static GatherlyCheckout.PayInfo payInfo(String token) {
        try {
            GatherlyCheckout.releaseExpired(null);
            return GatherlyCheckout.payInfo(token);
        } catch (Exception ex) {
            throw toAura(ex);
        }
    }

    @AuraEnabled
    public static GatherlyTicket.Info ticket(String token) {
        try {
            return GatherlyTicket.info(token);
        } catch (Exception ex) {
            throw toAura(ex);
        }
    }

    @AuraEnabled
    public static GatherlyCheckout.Checkout startVipCheckout(String token) {
        try {
            return GatherlyCheckout.startVipPayment(token);
        } catch (Exception ex) {
            throw toAura(ex);
        }
    }

    @AuraEnabled
    public static void requestAgain(String token) {
        try {
            GatherlyCheckout.requestAgain(token);
        } catch (Exception ex) {
            throw toAura(ex);
        }
    }

    /** The result of a redirect payment: the page the guest returns to asks what happened. */
    @AuraEnabled
    public static GatherlyService.Result paymentStatus(String ref) {
        try {
            return GatherlyCheckout.status(ref);
        } catch (Exception ex) {
            throw toAura(ex);
        }
    }

    /**
     * The test payment screen's two buttons. Only works while the test gateway is active: with a real gateway the payment
     * result comes from the gateway itself, never from the browser.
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

    /** Real gateway: the guest tapped Pay. Returns what the payment window needs. */
    @AuraEnabled
    public static GatherlyPayments.Session gatewaySession(String ref) {
        try {
            return GatherlyCheckout.gatewaySession(ref);
        } catch (Exception ex) {
            throw toAura(ex);
        }
    }

    // ---- contact form (Web-to-Lead) with a captcha

    @AuraEnabled
    public static String captchaSiteKey() {
        return GatherlyCaptcha.siteKey();
    }

    @AuraEnabled
    public static void submitEnquiry(GatherlyService.Guest guest, Id eventId, String message, String captchaToken, String website) {
        try {
            GatherlyEnquiry.submitForm(guest, eventId, message, captchaToken, website);
        } catch (Exception ex) {
            throw toAura(ex);
        }
    }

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
    /** My events: the bookings behind the secrets this device holds. Nothing else is ever looked up by email. */
    @AuraEnabled
    public static GatherlyMine.Mine myBookings(List<String> tokens) {
        try {
            GatherlyCheckout.releaseExpired(null);
            return GatherlyMine.forTokens(tokens);
        } catch (Exception e) {
            throw toAura(e);
        }
    }

    /** A new device asks for a link. The answer is always the same, so it cannot be used to find out who has booked. */
    @AuraEnabled
    public static void sendMyEventsLink(String email) {
        GatherlyMine.requestLink(email);
    }

    /** Opens the one-time link from the email: this device then holds the bookings of that address. */
    @AuraEnabled
    public static GatherlyMine.Mine openMyEventsLink(String token) {
        try {
            return GatherlyMine.openLink(token);
        } catch (Exception e) {
            throw toAura(e);
        }
    }
}
