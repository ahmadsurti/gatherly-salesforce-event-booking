// Tests for the website contact form (GatherlyEnquiry, GatherlyCaptcha) and Email-to-Lead (GatherlyEmailLeadHandler). Cloudflare is mocked.
@IsTest
private class GatherlyEnquiryTest {
    class CaptchaMock implements HttpCalloutMock {
        Boolean ok;
        CaptchaMock(Boolean ok) {
            this.ok = ok;
        }
        public HttpResponse respond(HttpRequest req) {
            Assert.areEqual('https://challenges.cloudflare.com/turnstile/v0/siteverify', req.getEndpoint());
            HttpResponse res = new HttpResponse();
            res.setStatusCode(200);
            res.setBody('{"success": ' + ok + '}');
            return res;
        }
    }

    @TestSetup
    static void setup() {
        Venue__c v = new Venue__c(Name = 'Hall', City__c = 'Ahmedabad', Rows__c = 2, Seats_Per_Row__c = 5);
        insert v;
        insert new Product2(
            Is_Event__c = true, Name = 'AI Night', Type_Name__c = 'AI', Status__c = 'Published', Venue__c = v.Id,
            Start__c = System.now().addDays(10), End__c = System.now().addDays(10).addHours(3)
        );
    }

    static GatherlyService.Guest guest(String email) {
        GatherlyService.Guest g = new GatherlyService.Guest();
        g.firstName = 'Wen';
        g.lastName = 'Lee';
        g.email = email;
        return g;
    }

    static Messaging.InboundEmail mail(String sender, String name, String subject, String body) {
        Messaging.InboundEmail m = new Messaging.InboundEmail();
        m.fromAddress = sender;
        m.fromName = name;
        m.subject = subject;
        m.plainTextBody = body;
        return m;
    }

    @IsTest
    static void aSecretIsRequiredSoTheFormFailsClosedUntilItIsSet() {
        GatherlyCaptcha.secretOverride = ''; // as if no "Captcha" secret record were set (the real org has one)
        Exception err;
        try {
            GatherlyEnquiry.submitForm(guest('a@example.com'), null, 'hi', 'token', null);
        } catch (GatherlyService.GatherlyException ex) {
            err = ex;
        }
        Assert.isTrue(err.getMessage().contains('not set up'), err?.getMessage());
        Assert.areEqual(0, [SELECT COUNT() FROM Lead WHERE Email = 'a@example.com']);
    }

    @IsTest
    static void cloudflareDecidesAndAFailedCheckCreatesNoLead() {
        GatherlyCaptcha.secretOverride = 'test-secret';
        Test.setMock(HttpCalloutMock.class, new CaptchaMock(false));
        Exception err;
        try {
            GatherlyEnquiry.submitForm(guest('no@example.com'), null, 'hello', 'bad-token', null);
        } catch (GatherlyService.GatherlyException ex) {
            err = ex;
        }
        Assert.isTrue(err.getMessage().contains('human'), err?.getMessage());
        Assert.areEqual(0, [SELECT COUNT() FROM Lead WHERE Email = 'no@example.com']);

        Test.setMock(HttpCalloutMock.class, new CaptchaMock(true));
        Assert.isTrue(GatherlyCaptcha.verify('good-token'));
        Assert.isFalse(GatherlyCaptcha.verify(''), 'no token, no pass');
        GatherlyEnquiry.submitForm(guest('ok@example.com'), null, 'hello', 'good-token', null);
        Assert.areEqual(1, [SELECT COUNT() FROM Lead WHERE Email = 'ok@example.com']);
        Assert.isNotNull([SELECT Last_Enquiry_At__c FROM Lead WHERE Email = 'ok@example.com'].Last_Enquiry_At__c, 'marked, so the thank-you email goes out');
    }

    @IsTest
    static void aBotThatFillsTheHiddenFieldIsDroppedSilently() {
        GatherlyEnquiry.submitForm(guest('bot@example.com'), null, 'buy now', 'x', 'http://spam');
        Assert.areEqual(0, [SELECT COUNT() FROM Lead WHERE Email = 'bot@example.com']);
    }

    @IsTest
    static void aGeneralLeadIsReusedAndKeepsEveryMessage() {
        Id first = GatherlyEnquiry.leadFor(guest('wen@example.com'), null, 'Website message: first', 'Web');
        Id second = GatherlyEnquiry.leadFor(guest('wen@example.com'), null, 'Website message: second', 'Web');
        Assert.areEqual(first, second, 'same person, same lead');
        Lead l = [SELECT Description, LeadSource, Event_Interest__c, Owner.Name FROM Lead WHERE Id = :first];
        Assert.isTrue(l.Description.contains('first') && l.Description.contains('second'));
        Assert.areEqual('Web', l.LeadSource);
        Assert.isNull(l.Event_Interest__c);
    }

    @IsTest
    static void aLeadWithAnEventBelongsToThatEvent() {
        Id ev = [SELECT Id FROM Product2 WHERE Name = 'AI Night'].Id;
        Id lead = GatherlyEnquiry.leadFor(guest('ev@example.com'), ev, 'Website message: tell me more', 'Web');
        Lead l = [SELECT Event_Interest__c, Description, Interest_Type__c FROM Lead WHERE Id = :lead];
        Assert.areEqual(ev, l.Event_Interest__c);
        Assert.areEqual('AI', l.Interest_Type__c);
        Assert.isTrue(l.Description.contains('tell me more'));
    }

    @IsTest
    static void anEmailBecomesALeadWithItsSubjectAndBody() {
        Messaging.InboundEmailResult r = new GatherlyEmailLeadHandler().handleInboundEmail(
            mail('Jo.Smith@Example.com', 'Jo van Smith', 'Do you run workshops?', 'Hello, we would like a workshop for 30 people.'), new Messaging.InboundEnvelope()
        );
        Assert.isTrue(r.success);
        Lead l = [SELECT FirstName, LastName, Email, Description, LeadSource FROM Lead WHERE Email = 'jo.smith@example.com'];
        Assert.areEqual('Jo', l.FirstName);
        Assert.areEqual('van Smith', l.LastName);
        Assert.isTrue(l.Description.contains('Do you run workshops?') && l.Description.contains('30 people'));
        Assert.areEqual('Other', l.LeadSource);
    }

    @IsTest
    static void autoRepliesAndBulkMailAreIgnoredAndADuplicateSenderReusesTheLead() {
        GatherlyEmailLeadHandler h = new GatherlyEmailLeadHandler();
        h.handleInboundEmail(mail('away@example.com', 'Away', 'Out of office: back Monday', 'I am away'), new Messaging.InboundEnvelope());
        Messaging.InboundEmail bulkMail = mail('news@example.com', 'News', 'Weekly digest', 'ads');
        Messaging.InboundEmail.Header hd = new Messaging.InboundEmail.Header();
        hd.name = 'Precedence';
        hd.value = 'bulk';
        bulkMail.headers = new List<Messaging.InboundEmail.Header>{ hd };
        h.handleInboundEmail(bulkMail, new Messaging.InboundEnvelope());
        Assert.areEqual(0, [SELECT COUNT() FROM Lead WHERE Email IN ('away@example.com', 'news@example.com')]);

        h.handleInboundEmail(mail('same@example.com', 'Sam', 'One', 'first'), new Messaging.InboundEnvelope());
        h.handleInboundEmail(mail('same@example.com', 'Sam', 'Two', 'second'), new Messaging.InboundEnvelope());
        Assert.areEqual(1, [SELECT COUNT() FROM Lead WHERE Email = 'same@example.com']);
    }

    @IsTest
    static void aSenderWithNoNameStillBecomesALead() {
        new GatherlyEmailLeadHandler().handleInboundEmail(mail('solo@example.com', null, null, null), new Messaging.InboundEnvelope());
        Assert.areEqual('solo', [SELECT LastName FROM Lead WHERE Email = 'solo@example.com'].LastName);
    }
}
