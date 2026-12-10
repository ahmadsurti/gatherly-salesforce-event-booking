/**
 * The test gateway: no money moves. The site shows its own "test payment" screen and calls GatherlySiteController.payTest
 * when the guest taps Pay or Fail. Used until a real gateway is plugged in (see GatherlyPaymentGateway).
 *
 * Who calls it: GatherlyPayments.gateway() creates it when Gatherly Setting > Payment Gateway Class is blank or names it.
 * GatherlyCheckout.openSession reports mode FAKE while it is active, which makes gatherlySite draw the test payment screen.
 * Its Pay and Fail buttons reach GatherlyCheckout.confirm and fail through payTest.
 */
public without sharing class GatherlyFakeGateway implements GatherlyPaymentGateway {
    public GatherlyPayments.Session createSession(GatherlyPayments.Order order) {
        GatherlyPayments.Session s = new GatherlyPayments.Session();
        s.mode = 'FAKE';
        s.ref = order.ref;
        s.amount = order.amount;
        s.expiresAt = order.expiresAt;
        return s;
    }
}
