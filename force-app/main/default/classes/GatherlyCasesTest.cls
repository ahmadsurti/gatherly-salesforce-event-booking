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
        GatherlyService.Result r = GatherlyService.bookTickets(event('Case Night'), person('cara@example.com'), 1);
        String ref = [SELECT Reference__c FROM Opportunity WHERE Id = :r.registrationId].Reference__c;
        Case c = make('Problem with ' + ref.toLowerCase(), 'It does not open', 'someone.else@example.com');
        insert c;
        c = [SELECT Booking__c, Event__c, Region__c, Priority FROM Case WHERE Id = :c.Id];
        Assert.areEqual(r.registrationId, c.Booking__c);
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
}
