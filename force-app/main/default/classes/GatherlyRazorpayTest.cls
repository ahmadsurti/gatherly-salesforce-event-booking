// Tests for the Razorpay flow: the webhook signature check, the amount check, and what happens on a wrong amount.
@IsTest
private class GatherlyRazorpayTest {
    @TestSetup
    static void setup() {
        Venue__c v = new Venue__c(Name = 'Hall', City__c = 'Ahmedabad', Rows__c = 2, Seats_Per_Row__c = 5);
        insert v;
        insert new Product2(
            Is_Event__c = true, Name = 'Paid Night', Type_Name__c = 'AI', Status__c = 'Published', Venue__c = v.Id, Ticket_Price__c = 499.50,
            Start__c = System.now().addDays(10), End__c = System.now().addDays(10).addHours(3)
        );
    }

    static GatherlyService.Guest guest() {
        GatherlyService.Guest g = new GatherlyService.Guest();
        g.firstName = 'Ravi';
        g.lastName = 'Shah';
        g.email = 'ravi@example.com';
        return g;
    }

    static String sign(String data, String secret) {
        return EncodingUtil.convertToHex(Crypto.generateMac('HmacSHA256', Blob.valueOf(data), Blob.valueOf(secret)));
    }

    /** A held booking (the test gateway opens the hold), then Razorpay takes over for the Pay tap. */
    static String heldBooking() {
        Id ev = [SELECT Id FROM Product2 WHERE Name = 'Paid Night'].Id;
        GatherlyPayments.gatewayOverride = 'GatherlyFakeGateway'; // the org's real setting is now Razorpay
        GatherlyCheckout.Checkout c = GatherlyCheckout.startPayment(ev, guest(), new List<String>{ 'A1', 'A2' });
        Assert.areEqual('FAKE', c.session.mode);
        GatherlyPayments.gatewayOverride = 'GatherlyRazorpayGateway';
        GatherlyRazorpayGateway.secretOverride = 'test-secret';
        GatherlyRazorpayGateway.keyIdOverride = 'rzp_test_abc';
        return c.session.ref;
    }

    static String captured(String ref, Integer paise, String paymentId) {
        return '{"event":"payment.captured","payload":{"payment":{"entity":{"id":"' + paymentId + '","amount":' + paise + ',"currency":"INR","notes":{"booking":"' + ref + '"}}}}}';
    }

    @IsTest
    static void tapPayGivesTheWindowItsDetailsWithoutCallingRazorpay() {
        String ref = heldBooking(); // no HTTP mock is set: a callout here would fail the test
        GatherlyPayments.Session s = GatherlyCheckout.gatewaySession(ref);
        Assert.areEqual('RAZORPAY', s.mode);
        Assert.areEqual('rzp_test_abc', s.keyId);
        Assert.areEqual(ref, s.ref, 'the booking reference travels to Razorpay as a note');
        Assert.areEqual(999.00, s.amount, '2 seats x 499.50, worked out on the server');
    }

    @IsTest
    static void withoutAKeyIdTheGatewayRefuses() {
        String ref = heldBooking();
        GatherlyRazorpayGateway.keyIdOverride = '';
        Exception err;
        try {
            GatherlyCheckout.gatewaySession(ref);
        } catch (GatherlyService.GatherlyException ex) {
            err = ex;
        }
        Assert.isTrue(err.getMessage().contains('not set up'), err?.getMessage());
    }

    @IsTest
    static void theWebhookSignatureMustMatch() {
        heldBooking();
        String body = '{"event":"payment.captured"}';
        Assert.isFalse(GatherlyRazorpayGateway.verifyWebhook(body, 'nope'));
        Assert.isFalse(GatherlyRazorpayGateway.verifyWebhook(body, ''));
        Assert.isTrue(GatherlyRazorpayGateway.verifyWebhook(body, sign(body, 'test-secret')));
        Assert.isFalse(GatherlyRazorpayGateway.verifyWebhook(body, sign(body, 'someone-elses-secret')));
        GatherlyRazorpayGateway.secretOverride = '';
        Assert.isFalse(GatherlyRazorpayGateway.verifyWebhook(body, sign(body, 'x')), 'no secret set: nothing is ever trusted');
    }

    @IsTest
    static void aCapturedPaymentForTheRightAmountConfirmsOnce() {
        String ref = heldBooking();
        String body = captured(ref, 99900, 'pay_9');
        GatherlyRazorpayWebhook.handle(body);
        GatherlyRazorpayWebhook.handle(body); // Razorpay may send it twice
        Opportunity o = [SELECT StageName, Gateway_Payment_Id__c, Contact__c, Needs_Refund__c FROM Opportunity WHERE Payment_Ref__c = :ref];
        Assert.areEqual('Confirmed', o.StageName);
        Assert.areEqual('pay_9', o.Gateway_Payment_Id__c);
        Assert.isNotNull(o.Contact__c, 'the lead becomes a contact only now');
        Assert.isFalse(o.Needs_Refund__c);
        Assert.areEqual(1, [SELECT COUNT() FROM Contact WHERE Email = 'ravi@example.com']);
        Assert.areEqual('Confirmed', GatherlyCheckout.status(ref).status);
    }

    @IsTest
    static void aWrongAmountNeverConfirmsAndIsFlaggedForRefund() {
        String ref = heldBooking();
        GatherlyRazorpayWebhook.handle(captured(ref, 100, 'pay_cheap')); // the guest lowered the amount in their browser
        Opportunity o = [SELECT StageName, Needs_Refund__c, Gateway_Payment_Id__c FROM Opportunity WHERE Payment_Ref__c = :ref];
        Assert.areEqual('Pending Payment', o.StageName);
        Assert.isTrue(o.Needs_Refund__c);
        Assert.areEqual('pay_cheap', o.Gateway_Payment_Id__c, 'kept so the organizer can refund it');
        Assert.areEqual('NeedsRefund', GatherlyCheckout.status(ref).status);
    }

    @IsTest
    static void anAuthorizedPaymentCountsOnlyWithATestKey() {
        String ref = heldBooking(); // key is rzp_test_abc
        String live = captured(ref, 99900, 'pay_live').replace('payment.captured', 'payment.authorized');
        GatherlyRazorpayGateway.keyIdOverride = 'rzp_live_abc';
        GatherlyRazorpayWebhook.handle(live);
        Assert.areEqual('Pending Payment', [SELECT StageName FROM Opportunity WHERE Payment_Ref__c = :ref].StageName, 'live key: authorized is not paid');
        GatherlyRazorpayGateway.keyIdOverride = 'rzp_test_abc';
        GatherlyRazorpayWebhook.handle(live);
        Assert.areEqual('Confirmed', [SELECT StageName FROM Opportunity WHERE Payment_Ref__c = :ref].StageName, 'test key: authorized confirms');
    }

    @IsTest
    static void otherPaymentsAndEventsChangeNothing() {
        String ref = heldBooking();
        GatherlyRazorpayWebhook.handle('{"event":"payment.failed","payload":{}}');
        GatherlyRazorpayWebhook.handle(captured('not-a-booking-ref-at-all-xxxxxxxx', 99900, 'pay_x'));
        GatherlyRazorpayWebhook.handle('{"event":"payment.captured","payload":{"payment":{"entity":{"id":"pay_y","amount":99900,"currency":"INR","notes":[]}}}}');
        Assert.areEqual('Pending Payment', [SELECT StageName FROM Opportunity WHERE Payment_Ref__c = :ref].StageName);
    }
}
