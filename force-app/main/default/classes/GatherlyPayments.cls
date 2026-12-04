/** Shared payment types and the settings record (which gateway, how long seats are held). */
public without sharing class GatherlyPayments {
    /** What we ask a gateway to charge. ref is our own payment reference (unique, unguessable). */
    public class Order {
        public String ref;
        public Decimal amount;
        public String currencyCode = 'INR';
        public String description;
        public String guestName;
        public String guestEmail;
        public String guestPhone;
        public Datetime expiresAt; // the gateway session should expire together with the seat hold
    }

    /** What the site needs to take the guest to payment. mode FAKE = the built-in test page; REDIRECT = go to url. */
    public class Session {
        @AuraEnabled
        public String mode;
        @AuraEnabled
        public String ref;
        @AuraEnabled
        public String url;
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

    private static Gatherly_Settings__mdt cached;

    public static Gatherly_Settings__mdt settings() {
        if (cached == null) {
            cached = Gatherly_Settings__mdt.getInstance('Default');
        }
        return cached;
    }

    public static Integer holdMinutes() {
        Decimal d = settings()?.Hold_Minutes__c;
        return d == null ? 15 : d.intValue();
    }

    public static Integer approvalHours() {
        Decimal d = settings()?.Approval_Hours__c;
        return d == null ? 48 : d.intValue();
    }

    @TestVisible
    private static String gatewayOverride; // tests choose the gateway without touching the settings record

    public static GatherlyPaymentGateway gateway() {
        String name = gatewayOverride != null ? gatewayOverride : settings()?.Payment_Gateway__c;
        Type t = Type.forName(String.isBlank(name) ? 'GatherlyFakeGateway' : name);
        if (t == null) {
            throw new GatherlyService.GatherlyException('The payment gateway "' + name + '" does not exist.');
        }
        return (GatherlyPaymentGateway) t.newInstance();
    }

    public static Boolean isTestGateway() {
        return gateway() instanceof GatherlyFakeGateway;
    }

    /** Unguessable reference for payment sessions and pay links. */
    public static String token() {
        return EncodingUtil.convertToHex(Crypto.generateAesKey(128));
    }
}
