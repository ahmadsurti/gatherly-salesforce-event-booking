/**
 * Tests for GatherlyCases (the rules that run when a support Case is created) and the "Gatherly Case Routing" assignment rule.
 * Scenarios:
 *  - the topic is guessed from the words: money is Payments, bookings and tickets are Registration, anything else is Technical;
 *  - a booking reference in the text links the case to that booking, its event and the venue country;
 *  - with no reference, the sender's latest booking is used; with no booking at all nothing is linked and nothing breaks;
 *  - a case about an event starting within 24 hours is raised to High priority, a later one is not;
 *  - a topic that was already chosen (for example on the web form) is never overwritten;
 *  - insertRouted puts each case in the queue of its topic, and Technical catches everything else.
 */
@IsTest
private class GatherlyCasesTest {
    @TestSetup
    static void setup() {
        Venue__c v = new Venue__c(Name = 'Case Hall', City__c = 'Surat', Country__c = 'India', Rows__c = 2, Seats_Per_Row__c = 5);
        insert v;
        insert new List<Product2>{
            new Product2(Is_Event__c = true, Name = 'Case Night', Type_Name__c = 'Meetup', Status__c = 'Published', Venue__c = v.Id,
                Start__c = System.now().addDays(5), End__c = System.now().addDays(5).addHours(3)),
            new Product2(Is_Event__c = true, Name = 'Case Tomorrow', Type_Name__c = 'Meetup', Status__c = 'Published', Venue__c = v.Id,
                Start__c = System.now().addHours(10), End__c = System.now().addHours(13))
        };
        // made here, not in the test: a callout (the spam check) is not allowed after unsaved work in the same transaction
        GatherlyService.bookTickets([SELECT Id FROM Product2 WHERE Name = 'Case Night'].Id, person('web@example.com'), 1);
    }

    static Id event(String name) {
        return [SELECT Id FROM Product2 WHERE Name = :name].Id;
    }

    static GatherlyService.Guest person(String email) {
        GatherlyService.Guest g = new GatherlyService.Guest();
        g.firstName = 'Cara';
        g.lastName = 'Tester';
        g.email = email;
        g.phone = '+91 98765 43210';
        return g;
    }

    static Case make(String subject, String body, String email) {
        return new Case(Subject = subject, Description = body, SuppliedEmail = email, Origin = 'Email');
    }

    @IsTest
    static void theTopicIsGuessedFromTheWords() {
        Assert.areEqual('Payments', GatherlyCases.detectTopic('Refund please', ''));
        Assert.areEqual('Payments', GatherlyCases.detectTopic('Help', 'I was charged twice on my card'));
        Assert.areEqual('Registration', GatherlyCases.detectTopic('Where is my ticket?', ''));
        Assert.areEqual('Registration', GatherlyCases.detectTopic('Waitlist question', ''));
        Assert.areEqual('Technical', GatherlyCases.detectTopic('The page is blank on my phone', ''));
        Assert.areEqual('Technical', GatherlyCases.detectTopic(null, null));
        Assert.areEqual('Payments', GatherlyCases.detectTopic('Ticket payment problem', ''), 'money wins when both are mentioned');
    }

    @IsTest
    static void aBookingReferenceLinksTheBookingEventAndRegion() {
        // the booking from the test setup is used: references (an autonumber) can repeat between a test setup and a test method
        Opportunity booking = [SELECT Id, Reference__c FROM Opportunity WHERE Guest_Email__c = 'web@example.com'];
        Case c = make('Problem with ' + booking.Reference__c.toLowerCase(), 'It does not open', 'someone.else@example.com');
        insert c;
        c = [SELECT Booking__c, Event__c, Region__c, Priority FROM Case WHERE Id = :c.Id];
        Assert.areEqual(booking.Id, c.Booking__c);
        Assert.areEqual(event('Case Night'), c.Event__c);
        Assert.areEqual('India', c.Region__c);
        Assert.areNotEqual('High', c.Priority, 'five days away is not urgent');
    }

    @IsTest
    static void withoutAReferenceTheSendersLatestBookingIsUsed() {
        GatherlyService.bookTickets(event('Case Night'), person('cara@example.com'), 1);
        GatherlyService.Result later = GatherlyService.bookTickets(event('Case Tomorrow'), person('cara@example.com'), 1);
        Case c = make('Question', 'Hello', 'CARA@example.com');
        insert c;
        Assert.areEqual(later.registrationId, [SELECT Booking__c FROM Case WHERE Id = :c.Id].Booking__c);
    }

    @IsTest
    static void aStrangerWithNoBookingGetsACaseWithNothingLinked() {
        Case c = make('Is there parking?', 'Asking before I book', 'nobody@example.com');
        insert c;
        c = [SELECT Booking__c, Event__c, Region__c, Topic__c FROM Case WHERE Id = :c.Id];
        Assert.isNull(c.Booking__c);
        Assert.isNull(c.Event__c);
        Assert.isNull(c.Region__c);
        Assert.areEqual('Technical', c.Topic__c);
    }

    @IsTest
    static void anEventStartingWithin24HoursIsHighPriority() {
        GatherlyService.Result r = GatherlyService.bookTickets(event('Case Tomorrow'), person('cara@example.com'), 1);
        Case c = make('Where do I go?', '', 'cara@example.com');
        insert c;
        Assert.areEqual('High', [SELECT Priority FROM Case WHERE Id = :c.Id].Priority);
    }

    @IsTest
    static void aTopicThatWasAlreadyChosenIsKept() {
        Case c = make('Refund please', '', 'x@example.com');
        c.Topic__c = 'Registration';
        insert c;
        Assert.areEqual('Registration', [SELECT Topic__c FROM Case WHERE Id = :c.Id].Topic__c);
    }

    /** Cloudflare answers "yes, human". */
    class HumanMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(200);
            res.setBody('{"success":true}');
            return res;
        }
    }

    @IsTest
    static void theHelpFormOnlyLinksABookingMadeWithTheSameEmail() {
        GatherlyCaptcha.secretOverride = 'test-secret';
        Test.setMock(HttpCalloutMock.class, new HumanMock());
        Opportunity booking = [SELECT Id, Reference__c FROM Opportunity WHERE Guest_Email__c = 'web@example.com'];
        String ref = booking.Reference__c;
        GatherlyCases.createFromWeb(person('web@example.com'), ref, 'Registration', 'My ticket will not open', 'token', '');
        Case mine = [SELECT Booking__c, Origin, Topic__c, Event__c FROM Case WHERE SuppliedEmail = 'web@example.com'];
        Assert.areEqual(booking.Id, mine.Booking__c);
        Assert.areEqual('Web', mine.Origin);
        Assert.areEqual('Registration', mine.Topic__c, 'the topic chosen on the form is kept');
        Assert.areEqual(event('Case Night'), mine.Event__c);
    }

    @IsTest
    static void theHelpFormDoesNotLinkSomeoneElsesBooking() {
        GatherlyCaptcha.secretOverride = 'test-secret';
        Test.setMock(HttpCalloutMock.class, new HumanMock());
        String ref = [SELECT Reference__c FROM Opportunity WHERE Guest_Email__c = 'web@example.com'].Reference__c;
        GatherlyCases.createFromWeb(person('thief@example.com'), ref, null, 'Cancel it. ' + ref + ' please refund', 'token', '');
        Case other = [SELECT Booking__c, Description, Topic__c FROM Case WHERE SuppliedEmail = 'thief@example.com'];
        Assert.isNull(other.Booking__c, 'a reference typed with a different email, or inside the message, links nothing');
        Assert.isTrue(other.Description.contains('does not match'));
        Assert.areEqual('Payments', other.Topic__c, 'no topic chosen: guessed from the words');
    }

    @IsTest
    static void theHelpFormDropsBotsAndEmptyMessages() {
        GatherlyCaptcha.secretOverride = 'test-secret';
        Test.setMock(HttpCalloutMock.class, new HumanMock());
        GatherlyCases.createFromWeb(person('bot@example.com'), null, null, 'Buy my pills', 'token', 'http://spam');
        Assert.areEqual(0, [SELECT COUNT() FROM Case]);
        try {
            GatherlyCases.createFromWeb(person('cara@example.com'), null, null, '  ', 'token', '');
            Assert.fail('an empty message must be refused');
        } catch (GatherlyService.GatherlyException e) {
            Assert.isTrue(e.getMessage().contains('what you need help with'));
        }
    }

    @IsTest
    static void aNeedsRefundBookingOpensOnePaymentsCaseOnly() {
        GatherlyService.Result r = GatherlyService.bookTickets(event('Case Night'), person('cara@example.com'), 1);
        GatherlyCases.openRefundCase(r.registrationId);
        GatherlyCases.openRefundCase(r.registrationId); // a second call must not add another
        List<Case> cases = [SELECT Topic__c, Priority, Origin, Booking__c, Subject FROM Case];
        Assert.areEqual(1, cases.size());
        Assert.areEqual('Payments', cases[0].Topic__c);
        Assert.areEqual('High', cases[0].Priority);
        Assert.areEqual('System', cases[0].Origin);
        Assert.areEqual(r.registrationId, cases[0].Booking__c);
        Assert.isTrue(cases[0].Subject.startsWith('Refund needed: GTH-'));
    }

    @IsTest
    static void theAssignmentRulePutsEachCaseInTheQueueOfItsTopic() {
        List<Case> cases = new List<Case>{
            make('Refund please', '', 'a@example.com'),
            make('Where is my ticket', '', 'b@example.com'),
            make('The site is broken', '', 'c@example.com')
        };
        GatherlyCases.insertRouted(cases);
        Map<Id, String> queueName = new Map<Id, String>();
        for (Group g : [SELECT Id, DeveloperName FROM Group WHERE Type = 'Queue' AND DeveloperName LIKE 'Gatherly%']) {
            queueName.put(g.Id, g.DeveloperName);
        }
        Map<String, String> owner = new Map<String, String>();
        for (Case c : [SELECT Subject, OwnerId FROM Case WHERE Id IN :cases]) {
            owner.put(c.Subject, queueName.get(c.OwnerId));
        }
        Assert.areEqual('Gatherly_Payments', owner.get('Refund please'));
        Assert.areEqual('Gatherly_Registration', owner.get('Where is my ticket'));
        Assert.areEqual('Gatherly_Technical', owner.get('The site is broken'));
    }

    // The support level (entitlement) needs the Service Cloud licence, which the admin of this developer org does not hold: the test
    // runs as the demo Payments agent, and is skipped where that user does not exist (another org).
    @IsTest
    static void aCaseGetsItsSupportLevelAndOpeningHours() {
        List<User> agents = [SELECT Id FROM User WHERE Username LIKE 'payments.agent@gatherly-practice.com%' AND IsActive = true LIMIT 1];
        if (agents.isEmpty()) {
            return;
        }
        Account a = new Account(Name = 'Support Test');
        insert a;
        insert new List<Entitlement>{
            new Entitlement(Name = 'Standard Support', AccountId = a.Id, StartDate = Date.today().addDays(-1)),
            new Entitlement(Name = 'VIP Support', AccountId = a.Id, StartDate = Date.today().addDays(-1))
        };
        Opportunity booking = [SELECT Id FROM Opportunity WHERE Guest_Email__c = 'web@example.com'];
        // no SuppliedEmail: the agent profile cannot write it, and this case is linked to its booking directly
        Case later = new Case(Subject = 'Question', Description = 'Hello', Origin = 'Phone', Booking__c = booking.Id);
        System.runAs(agents[0]) {
            insert later;
            Case got = [SELECT Entitlement.Name, BusinessHours.Name FROM Case WHERE Id = :later.Id];
            Assert.areEqual('Standard Support', got.Entitlement.Name, 'an event days away is standard support');
            Assert.areEqual('Gatherly India', got.BusinessHours.Name, 'an Indian venue uses the India hours');
        }
    }
}
