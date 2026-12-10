/**
 * Razorpay, browser-only. Salesforce never calls Razorpay's API (Razorpay answers "Access Denied" to calls from this org's
 * US servers), so:
 *   1. createSession only hands the site what Razorpay's payment window needs: the public Key Id, the amount (worked out here
 *      on the server) and our booking reference, which the window sends to Razorpay as a note.
 *   2. Razorpay's webhook ("payment.captured") tells us the payment went through. Nothing is believed unless the webhook's
 *      signature checks out, and the booking is only confirmed when the paid amount is exactly what the booking costs
 *      (see GatherlyRazorpayWebhook and GatherlyCheckout.confirmPaid).
 * Keys: the public Key Id is in Gatherly Setting > Default. The webhook secret is never in the repo: it is the Gatherly Secret
 * record named "RazorpayWebhook" (Setup > Custom Metadata Types > Gatherly Secret > Manage Records). The Razorpay Key Secret is
 * not needed. Switch it on by putting GatherlyRazorpayGateway in Gatherly Setting > Default > Payment Gateway Class.
 *
 * Who calls it: GatherlyPayments.gateway() creates it; GatherlyCheckout.gatewaySession calls createSession; GatherlyRazorpayWebhook
 * calls verifyWebhook and acceptsAuthorized. The payment window itself is opened in the browser by gatherlySite (the GatherlyRazorpay
 * static resource).
 */
public without sharing class GatherlyRazorpayGateway implements GatherlyPaymentGateway {
    @TestVisible
    private static String secretOverride; // tests cannot create the secret records

    @TestVisible
    private static String keyIdOverride;

    public GatherlyPayments.Session createSession(GatherlyPayments.Order order) {
        String keyId = keyIdOverride != null ? keyIdOverride : GatherlyPayments.settings()?.Razorpay_Key_Id__c;
        if (String.isBlank(keyId)) {
            throw new GatherlyService.GatherlyException('Online payment is not set up yet. Please try again later.');
        }
        GatherlyPayments.Session s = new GatherlyPayments.Session();
        s.mode = 'RAZORPAY';
        s.ref = order.ref;
        s.keyId = keyId;
        s.amount = order.amount;
        s.description = order.description;
        s.guestName = order.guestName;
        s.guestEmail = order.guestEmail;
        s.guestPhone = order.guestPhone;
        s.expiresAt = order.expiresAt;
        return s;
    }

    /**
     * Without an order Razorpay leaves a payment "authorized" and never captures it by itself (capturing needs an API call, which
     * Razorpay refuses from this org). With a TEST key that is fine, so test payments confirm on "payment.authorized" too. With a
     * live key only a captured payment counts: an authorized one is refunded to the guest after a few days.
     */
    public static Boolean acceptsAuthorized() {
        String keyId = keyIdOverride != null ? keyIdOverride : GatherlyPayments.settings()?.Razorpay_Key_Id__c;
        return keyId != null && keyId.startsWith('rzp_test_');
    }

    /** The webhook signs the raw body with its own secret (Gatherly Secret record "RazorpayWebhook"). */
    public static Boolean verifyWebhook(String rawBody, String signature) {
        String secret = secretOverride != null ? secretOverride : Gatherly_Secret__mdt.getInstance('RazorpayWebhook')?.Secret_Value__c;
        if (String.isBlank(secret) || String.isBlank(signature) || rawBody == null) {
            return false;
        }
        String expected = EncodingUtil.convertToHex(Crypto.generateMac('HmacSHA256', Blob.valueOf(rawBody), Blob.valueOf(secret)));
        return expected == signature.toLowerCase();
    }
}
