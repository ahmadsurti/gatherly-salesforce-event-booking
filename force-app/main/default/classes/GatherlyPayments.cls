/**
 * Shared payment types and the settings record: which gateway is used, how long seats are held, how long a pay link lives, and the
 * unguessable tokens used everywhere (pay links, payment references, ticket and My events secrets).
 *
 * Who calls it: GatherlyCheckout (hold length, gateway, sessions), GatherlyService (tokens, approval expiry), GatherlyWaitlist (offer
 * expiry), GatherlyMine and GatherlyAttendees (tokens), GatherlySiteController.payTest (isTestGateway), GatherlyRazorpayGateway,
 * GatherlyCaptcha and GatherlyEnquiry (settings). The settings are the custom metadata record Gatherly_Settings.Default.
 */
public without sharing class GatherlyPayments {
    /** What we ask a gateway to charge. ref is our own payment reference (unique, unguessable). */
    public class Order {
        public String ref;
        public Decimal amount;
        public String description;
        public String guestName;
        public String guestEmail;
        public String guestPhone;
        public Datetime expiresAt; // the gateway session should expire together with the seat hold
    }

    /** What the site needs to take the guest to payment. mode FAKE = the built-in test page; GATEWAY / RAZORPAY = a real payment window. */
    public class Session {
        @AuraEnabled
        public String mode;
        @AuraEnabled
        public String ref;
        @AuraEnabled
        public Decimal amount;
        @AuraEnabled
        public Datetime expiresAt;
        // Razorpay-style checkout (mode RAZORPAY): what its payment window needs
        @AuraEnabled
        public String keyId;
        @AuraEnabled
        public String description;
        @AuraEnabled
        public String guestName;
        @AuraEnabled
        public String guestEmail;
        @AuraEnabled
        public String guestPhone;
    }

    // the Gatherly_Settings.Default record, read once and kept for the rest of the transaction
    private static Gatherly_Settings__mdt cached;

    /** The Gatherly_Settings.Default record. It is null if the record does not exist, which is why callers read it with ?. and fall back. */
    public static Gatherly_Settings__mdt settings() {
        if (cached == null) {
            cached = Gatherly_Settings__mdt.getInstance('Default');
        }
        return cached;
    }

    /** How long seats stay held while a guest pays: Gatherly Setting > Hold Minutes (7 as shipped). 15 only if the record has no value. */
    public static Integer holdMinutes() {
        Decimal d = settings()?.Hold_Minutes__c;
        return d == null ? 15 : d.intValue();
    }

    /** How long a VIP approval link works: Gatherly Setting > Approval Hours (48 as shipped; 48 also if the record has no value). */
    public static Integer approvalHours() {
        Decimal d = settings()?.Approval_Hours__c;
        return d == null ? 48 : d.intValue();
    }

    /** Hours from now to the event start (negative once it has started). */
    private static Decimal hoursUntil(Datetime eventStart) {
        return (eventStart.getTime() - System.now().getTime()) / 3600000.0;
    }

    /**
     * A VIP approval lasts the usual hours, but never past one hour before the event starts (a link for tomorrow's event must not
     * outlive it). It always lasts at least 5 minutes.
     */
    public static Datetime approvalExpiry(Datetime eventStart) {
        Decimal hours = Math.min(approvalHours(), hoursUntil(eventStart) - 1);
        return System.now().addMinutes(Math.max(5, (hours * 60).intValue()));
    }

    /**
     * How long someone offered a freed seat from the waitlist has to pay: 24 hours when the event is more than 3 days away,
     * 6 hours inside 3 days, 1 hour on the last day, and never past the start of the event (in practice it ends 30 minutes before the
     * start at the latest, and it lasts at least 5 minutes).
     */
    public static Datetime offerExpiry(Datetime eventStart) {
        Decimal left = hoursUntil(eventStart);
        Decimal hours = left > 72 ? 24 : (left > 24 ? 6 : 1);
        return System.now().addMinutes(Math.max(5, (Math.min(hours, left - 0.5) * 60).intValue()));
    }

    @TestVisible
    private static String gatewayOverride; // tests choose the gateway without touching the settings record

    /**
     * The payment gateway named in Gatherly Setting > Payment Gateway Class, created by name. Blank means the test gateway
     * (GatherlyFakeGateway); a name that is not an Apex class is an error the guest sees as a message.
     */
    public static GatherlyPaymentGateway gateway() {
        String name = gatewayOverride != null ? gatewayOverride : settings()?.Payment_Gateway__c;
        Type t = Type.forName(String.isBlank(name) ? 'GatherlyFakeGateway' : name);
        if (t == null) {
            throw new GatherlyService.GatherlyException('The payment gateway "' + name + '" does not exist.');
        }
        return (GatherlyPaymentGateway) t.newInstance();
    }

    /** True while the test gateway is active (no money moves). GatherlySiteController.payTest refuses to confirm anything otherwise. */
    public static Boolean isTestGateway() {
        return gateway() instanceof GatherlyFakeGateway;
    }

    /** Unguessable secret: 128 random bits as 32 hex characters. Used for payment references, pay links, tickets and My events. */
    public static String token() {
        return EncodingUtil.convertToHex(Crypto.generateAesKey(128));
    }
}
