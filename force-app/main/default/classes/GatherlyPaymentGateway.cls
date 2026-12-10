/**
 * The one swappable piece of payments. A gateway (Cashfree, Razorpay, ...) only has to do this:
 * open a payment session for an order. Everything else (seat holds, pending status, lead conversion on paid,
 * late payments, refund flag) is gateway independent and lives in GatherlyCheckout.
 *
 * Implemented by GatherlyFakeGateway and GatherlyRazorpayGateway. GatherlyPayments.gateway() creates the one named in the settings,
 * and GatherlyCheckout.gatewaySession calls createSession when the guest taps Pay.
 *
 * To plug in a real gateway:
 *   1. write a class that implements this interface (createSession calls the gateway and returns its checkout URL);
 *   2. when the gateway tells us the payment went through (its webhook), call GatherlyCheckout.confirm(order.ref), or
 *      GatherlyCheckout.confirmPaid if you also want the paid amount checked first (the Razorpay webhook does this);
 *      when it failed or was cancelled, call GatherlyCheckout.fail(order.ref);
 *   3. put the class name in Setup > Custom Metadata > Gatherly Setting > Default > Payment Gateway Class.
 */
public interface GatherlyPaymentGateway {
    GatherlyPayments.Session createSession(GatherlyPayments.Order order);
}
