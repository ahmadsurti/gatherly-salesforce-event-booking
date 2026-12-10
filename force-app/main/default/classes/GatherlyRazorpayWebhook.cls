/**
 * The ONLY way a Razorpay payment confirms a booking. Razorpay Dashboard > Settings > Webhooks > URL:
 * https://<site domain>/services/apexrest/gatherly/razorpay (no /gatherly before services), events "payment.captured" and
 * (test keys only) "payment.authorized".
 * Nothing is trusted unless the X-Razorpay-Signature header matches the body signed with the webhook secret
 * (Gatherly Secret record "RazorpayWebhook"). The booking is found by the reference the payment window sent as the note "booking".
 *
 * Flow: receive checks the signature (GatherlyRazorpayGateway.verifyWebhook) > handle reads the event > GatherlyCheckout.confirmPaid
 * checks the amount > GatherlyCheckout.confirm makes the booking Confirmed, which the confirmation email flow reacts to.
 * Answers: 401 for a bad signature, 500 on an error (Razorpay then retries), 200 otherwise, including events it ignores.
 */
@RestResource(urlMapping='/gatherly/razorpay/*')
global without sharing class GatherlyRazorpayWebhook {
    @HttpPost
    global static void receive() {
        RestRequest req = RestContext.request;
        RestResponse res = RestContext.response;
        String raw = req.requestBody == null ? '' : req.requestBody.toString();
        if (!GatherlyRazorpayGateway.verifyWebhook(raw, req.headers.get('X-Razorpay-Signature'))) {
            res.statusCode = 401;
            return;
        }
        try {
            handle(raw);
        } catch (Exception ex) {
            System.debug(LoggingLevel.ERROR, 'Razorpay webhook: ' + ex.getMessage());
            res.statusCode = 500; // Razorpay retries
            return;
        }
        res.statusCode = 200;
    }

    @TestVisible
    private static void handle(String raw) {
        Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(raw);
        Object event = body.get('event');
        if (event != 'payment.captured' && !(event == 'payment.authorized' && GatherlyRazorpayGateway.acceptsAuthorized())) {
            return; // only a captured payment confirms a booking (an authorized one too, but only with a test key)
        }
        Map<String, Object> payment = (Map<String, Object>) ((Map<String, Object>) ((Map<String, Object>) body.get('payload')).get('payment')).get('entity');
        // a payment with no notes has notes = [] (a list), not a map
        Object notes = payment.get('notes');
        String ref = notes instanceof Map<String, Object> ? (String) ((Map<String, Object>) notes).get('booking') : null;
        GatherlyCheckout.confirmPaid(ref, (String) payment.get('id'), Long.valueOf(String.valueOf(payment.get('amount'))), (String) payment.get('currency'));
    }
}
