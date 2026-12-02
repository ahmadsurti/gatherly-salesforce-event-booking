/**
 * The test gateway: no money moves. The site shows its own "test payment" screen and calls GatherlySiteController.payTest
 * when the guest taps Pay or Fail. Used until a real gateway is plugged in (see GatherlyPaymentGateway).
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
