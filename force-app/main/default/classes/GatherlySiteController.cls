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
                Special_Requests__c, Reserved_VIP_Seats__c, Ticket_Price__c, VIP_Price__c, Capacity__c, Public_Seats_Left__c, VIP_Seats_Left__c,
                Seats_Booked__c, VIP_Seats_Given__c, Venue__r.Name, Venue__r.City__c, Venue__r.Address__c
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

    @AuraEnabled
    public static GatherlyService.Result book(Id eventId, GatherlyService.Guest guest, List<String> seats) {
        try {
            return GatherlyService.bookSeats(eventId, guest, seats);
        } catch (Exception ex) {
            throw toAura(ex);
        }
    }

    @AuraEnabled
    public static GatherlyService.Result requestVip(Id eventId, GatherlyService.Guest guest, Integer seats, String note) {
        try {
            return GatherlyService.requestVip(eventId, guest, seats, note);
        } catch (Exception ex) {
            throw toAura(ex);
        }
    }

    @AuraEnabled
    public static GatherlyService.Result joinInterested(Id eventId, GatherlyService.Guest guest, Integer seats) {
        try {
            return GatherlyService.joinInterested(eventId, guest, seats);
        } catch (Exception ex) {
            throw toAura(ex);
        }
    }

    // ---- lead first, then pay (see GatherlyCheckout)

    @AuraEnabled
    public static void captureLead(Id eventId, GatherlyService.Guest guest) {
        try {
            GatherlyCheckout.captureLead(eventId, guest);
        } catch (Exception ex) {
            throw toAura(ex);
        }
    }

    @AuraEnabled
    public static GatherlyCheckout.Checkout startCheckout(Id eventId, GatherlyService.Guest guest, List<String> seats) {
        try {
            return GatherlyCheckout.startPayment(eventId, guest, seats);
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
}
