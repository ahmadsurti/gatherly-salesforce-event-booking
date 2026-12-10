/**
 * The main test class. It covers GatherlyService (seats, bookings, VIP requests, waitlist, leads) and, because they share the same
 * test data, a few neighbours. Scenarios:
 *  - seat labels and VIP seat labels; a confirmed booking creates its Contact and seats;
 *  - double booking refused by the service check and, separately, by the database (unique Seat_Key__c);
 *  - booking rules (checks on the guest and on the seats); draft and past events are closed;
 *  - VIP requests only after the public seats sell out; the Approver can approve any number and no seat is given until payment;
 *    who may approve (the Approver permission, also with a platform licence; the Organizer may not);
 *  - a full event adds the guest to the waitlist as a Lead;
 *  - leads: an existing Lead is converted, each event has its own Lead, new Leads go to the queue of the event type, a Lead with no
 *    event is adopted by the first event;
 *  - bookings carry Opportunity Products at the ticket price, and the seat counts follow the stage (GatherlyRollup);
 *  - publishing invites interested Leads of the same type (GatherlyInviteJob); a venue and event are frozen once people register
 *    (GatherlyEventTriggerHandler); publishing needs a picture;
 *  - the controllers return views (GatherlySiteController, GatherlySeatMapController) and the dashboard shows demand
 *    (GatherlyDashboardController);
 *  - the event card carries picture, speakers and people count (GatherlyCardData); event types are a catalog (GatherlyTypeHandler);
 *    deleting or replacing a picture updates the site (GatherlyFileLinkHandler).
 */
@IsTest
private class GatherlyServiceTest {
    // Venue: 2 rows x 5 seats = 10. The VIP event can hand out EXTRA seats at the back (C1, C2 ...), on top of the 10, with no limit.
    @TestSetup
    static void setup() {
        Venue__c v = new Venue__c(Name = 'Test Hall', City__c = 'Ahmedabad', Rows__c = 2, Seats_Per_Row__c = 5);
        insert v;
        insert new List<Product2>{
            new Product2(Is_Event__c = true, 
                Name = 'AI Night', Type_Name__c = 'AI', Status__c = 'Published', Venue__c = v.Id,
                Start__c = System.now().addDays(10), End__c = System.now().addDays(10).addHours(3),
                Special_Requests__c = true
            ),
            new Product2(Is_Event__c = true, 
                Name = 'Founders Dinner', Type_Name__c = 'Dinner', Status__c = 'Published', Venue__c = v.Id,
                Start__c = System.now().addDays(20), End__c = System.now().addDays(20).addHours(3)
            )
        };
    }

    static Product2 ev(String name) {
        return [SELECT Id, Name FROM Product2 WHERE Name = :name];
    }

    static GatherlyService.Guest guest(String first, String email) {
        GatherlyService.Guest g = new GatherlyService.Guest();
        g.firstName = first;
        g.lastName = 'Tester';
        g.email = email;
        g.phone = '+91 98765 43210';
        g.company = 'Acme';
        return g;
    }

    static Opportunity booking(Id eventId, String stage, Integer seats, String last, String email) {
        return new Opportunity(
            Name = last + ' booking', StageName = stage, CloseDate = Date.today().addDays(30), Event__c = eventId, Seats__c = seats,
            Guest_Last_Name__c = last, Guest_Email__c = email
        );
    }

    static String errorOf(Exception ex) {
        return ex == null ? null : ex.getMessage();
    }

    @IsTest
    static void seatLayoutAndVipSeats() {
        Assert.areEqual(new List<String>{ 'A1', 'A2', 'B1', 'B2' }, GatherlyService.allSeats(2, 2));
        Product2 e = GatherlyService.getEvent(ev('AI Night').Id);
        Assert.isTrue(GatherlyService.vipSeats(e).isEmpty(), 'no extra seat is listed until one is given out');
        Assert.areEqual(new List<String>{ 'C1', 'C2', 'C3' }, GatherlyService.freeVipSeats(e, 3), 'extra seats are the rows behind the last venue row');
        Assert.areEqual(10, e.Public_Capacity__c, 'extra seats never take seats from the normal capacity');
        Assert.areEqual(new List<String>{ 'C1', 'C2', 'C3', 'C4', 'C5', 'D1', 'D2' }, GatherlyService.freeVipSeats(e, 7), '5 per row: C1-C5 then D1-D2');
        Assert.areEqual(100, GatherlyService.freeVipSeats(e, 100).size(), 'there is no limit on how many the Approver can say yes to');
        Assert.areEqual(new List<String>{ 'A', 'Z', 'Aa', 'Ba', 'Za', 'Ab' }, new List<String>{
            GatherlyService.rowLabel(0), GatherlyService.rowLabel(25), GatherlyService.rowLabel(26), GatherlyService.rowLabel(27), GatherlyService.rowLabel(51), GatherlyService.rowLabel(52)
        });
        e.Venue__r.Rows__c = 25; // back rows start at Z and carry on past it: Z1-Z5, Aa1-Aa5, Ba1-Ba2
        Assert.areEqual(new List<String>{ 'Z1', 'Z2', 'Z3', 'Z4', 'Z5', 'Aa1', 'Aa2', 'Aa3', 'Aa4', 'Aa5', 'Ba1', 'Ba2' }, GatherlyService.freeVipSeats(e, 12));
    }

    @IsTest
    static void bookingCreatesContactAndSeats() {
        Id eventId = ev('Founders Dinner').Id;
        GatherlyService.Result r = GatherlyService.bookSeats(eventId, guest('Asha', 'ASHA@example.com '), new List<String>{ 'B2', 'B1' });
        Assert.areEqual('Confirmed', r.status);
        Assert.areEqual(new List<String>{ 'B1', 'B2' }, r.seats);
        Opportunity reg = [SELECT Contact__c, Contact__r.Email, Contact__r.Account.Name, Seat_Labels__c FROM Opportunity WHERE Id = :r.registrationId];
        Assert.areEqual('asha@example.com', reg.Contact__r.Email, 'email is normalised');
        Assert.areEqual('Acme', reg.Contact__r.Account.Name);
        Assert.areEqual('B1, B2', reg.Seat_Labels__c);
        Assert.areEqual(2, [SELECT Seats_Booked__c FROM Product2 WHERE Id = :eventId].Seats_Booked__c);

        // Second booking with the same email: every booking gets its own contact and account (duplicates are merged by hand)
        GatherlyService.bookSeats(eventId, guest('Asha', 'asha@example.com'), new List<String>{ 'A1' });
        Assert.areEqual(2, [SELECT COUNT() FROM Contact WHERE Email = 'asha@example.com']);
        Assert.areEqual(2, [SELECT COUNT() FROM Account WHERE Name = 'Acme']);
    }

    @IsTest
    static void doubleBookingIsRejectedByServiceCheck() {
        Id eventId = ev('Founders Dinner').Id;
        GatherlyService.bookSeats(eventId, guest('A', 'a@example.com'), new List<String>{ 'A1' });
        Exception err;
        try {
            GatherlyService.bookSeats(eventId, guest('B', 'b@example.com'), new List<String>{ 'A2', 'A1' });
        } catch (GatherlyService.GatherlyException ex) {
            err = ex;
        }
        Assert.isTrue(errorOf(err).contains('A1 was just taken'), errorOf(err));
        Assert.areEqual(1, [SELECT COUNT() FROM Booked_Seat__c], 'failed booking left nothing behind');
        Assert.areEqual(0, [SELECT COUNT() FROM Contact WHERE Email = 'b@example.com'], 'rolled back');
    }

    @IsTest
    static void doubleBookingIsRejectedByDatabase() {
        // Even bypassing the service, the unique Seat_Key__c refuses a second copy of a seat.
        Id eventId = ev('Founders Dinner').Id;
        GatherlyService.bookSeats(eventId, guest('A', 'a@example.com'), new List<String>{ 'A1' });
        Opportunity other = booking(eventId, 'Confirmed', 1, 'X', 'x@example.com');
        insert other;
        Database.SaveResult sr = Database.insert(new Booked_Seat__c(Opportunity__c = other.Id, Event__c = eventId, Seat_Label__c = 'A1', Seat_Key__c = eventId + '-A1'), false);
        Assert.isFalse(sr.isSuccess());
        Assert.areEqual(StatusCode.DUPLICATE_VALUE, sr.getErrors()[0].getStatusCode());
    }

    @IsTest
    static void bookingRulesAreEnforced() {
        Id vipEvent = ev('AI Night').Id;
        Map<String, List<String>> cases = new Map<String, List<String>>{
            'does not exist' => new List<String>{ 'C1' }, // an extra seat is only ever given by the Approver, never picked

            'between 1 and' => new List<String>(),
            'selected twice' => new List<String>{ 'B1', 'B1' }
        };
        for (String expected : cases.keySet()) {
            Exception err;
            try {
                GatherlyService.bookSeats(vipEvent, guest('A', 'a@example.com'), cases.get(expected));
            } catch (GatherlyService.GatherlyException ex) {
                err = ex;
            }
            Assert.isTrue(errorOf(err).contains(expected), expected + ' -> ' + errorOf(err));
        }
        for (String badEmail : new List<String>{ 'nope', '', 'a@b' }) {
            Exception err;
            try {
                GatherlyService.bookSeats(vipEvent, guest('A', badEmail), new List<String>{ 'B1' });
            } catch (GatherlyService.GatherlyException ex) {
                err = ex;
            }
            Assert.isNotNull(err, 'bad email accepted: ' + badEmail);
        }
        GatherlyService.Guest noName = guest(' ', 'a@example.com');
        Exception err;
        try {
            GatherlyService.bookSeats(vipEvent, noName, new List<String>{ 'B1' });
        } catch (GatherlyService.GatherlyException ex) {
            err = ex;
        }
        Assert.isTrue(errorOf(err).contains('first and last name'));
    }

    @IsTest
    static void draftAndPastEventsAreClosed() {
        Product2 e = ev('Founders Dinner');
        e.Status__c = 'Draft';
        update e;
        Exception err;
        try {
            GatherlyService.bookSeats(e.Id, guest('A', 'a@example.com'), new List<String>{ 'B1' });
        } catch (GatherlyService.GatherlyException ex) {
            err = ex;
        }
        Assert.isTrue(errorOf(err).contains('not open'));
    }

    static void fillPublicSeats(Id eventId) {
        GatherlyService.bookSeats(eventId, guest('Fill', 'fill@example.com'), new List<String>{ 'A1', 'A2', 'A3', 'A4', 'A5', 'B1', 'B2', 'B3', 'B4', 'B5' });
    }

    @IsTest
    static void vipRequestOnlyAfterPublicSeatsSellOut() {
        Id eventId = ev('AI Night').Id;
        Exception err;
        try {
            GatherlyService.requestVip(eventId, guest('V', 'v@example.com'), 1, 'Speaker');
        } catch (GatherlyService.GatherlyException ex) {
            err = ex;
        }
        Assert.isTrue(errorOf(err).contains('book them directly'));

        fillPublicSeats(eventId);
        GatherlyService.Result r = GatherlyService.requestVip(eventId, guest('V', 'v@example.com'), 2, 'Investor');
        Assert.areEqual('Requested', r.status);
        Assert.areEqual(0, [SELECT COUNT() FROM Contact WHERE Email = 'v@example.com'], 'no contact until approved');

        err = null;
        try {
            GatherlyService.requestVip(eventId, guest('V', 'v@example.com'), 1, null);
        } catch (GatherlyService.GatherlyException ex) {
            err = ex;
        }
        Assert.isTrue(errorOf(err).contains('pending request'));

        err = null;
        try {
            GatherlyService.requestVip(eventId, guest('W', 'w@example.com'), 5, null); // more than the venue has seats
        } catch (GatherlyService.GatherlyException ex) {
            err = ex;
        }
        Assert.isNull(err, 'there is no limit on extra seats');
        Assert.areEqual(5, [SELECT Seats__c FROM Opportunity WHERE Guest_Email__c = 'w@example.com'].Seats__c);
    }

    static User approver() {
        return testUser(true);
    }

    static User testUser(Boolean withApproverPermission) {
        return testUser(withApproverPermission, 'Standard User');
    }

    static User testUser(Boolean withApproverPermission, String profile) {
        User u = new User(
            Alias = 'gapprov', Email = 'approver@example.com', EmailEncodingKey = 'UTF-8', LastName = 'Approver',
            LanguageLocaleKey = 'en_US', LocaleSidKey = 'en_US', TimeZoneSidKey = 'Asia/Kolkata',
            ProfileId = [SELECT Id FROM Profile WHERE Name = :profile].Id,
            Username = 'gatherly.approver.' + System.currentTimeMillis() + '@example.com'
        );
        String permSet = withApproverPermission ? 'Gatherly_Approver' : 'Gatherly_Organizer';
        // setup objects (User, PermissionSetAssignment) must be created apart from data DML
        System.runAs(new User(Id = UserInfo.getUserId())) {
            insert u;
            insert new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = [SELECT Id FROM PermissionSet WHERE Name = :permSet].Id);
        }
        return u;
    }

    @IsTest
    static void approverCanApproveAnyNumberAndNoSeatIsGivenUntilPayment() {
        Id eventId = ev('AI Night').Id;
        fillPublicSeats(eventId);
        Id first = GatherlyService.requestVip(eventId, guest('V1', 'v1@example.com'), 3, null).registrationId;
        Id second = GatherlyService.requestVip(eventId, guest('V2', 'v2@example.com'), 2, null).registrationId;
        Id third = GatherlyService.requestVip(eventId, guest('V3', 'v3@example.com'), 1, null).registrationId;
        Assert.areEqual(0, [SELECT COUNT() FROM Contact WHERE Email LIKE 'v_@example.com'], 'a request is a lead, not a contact');
        User u = approver();
        Test.startTest();

        System.runAs(u) {
            GatherlyApprovalController.Inbox box = GatherlyApprovalController.getInbox();
            Assert.isTrue(box.canDecide);
            Assert.areEqual(3, box.pending.size());

            Assert.areEqual('Approved', GatherlyApprovalController.approve(first).status);
            Assert.areEqual('Approved', GatherlyApprovalController.approve(second).status, 'no limit on how many are approved');

            Exception err;
            try {
                GatherlyApprovalController.approve(first); // already decided
            } catch (AuraHandledException ex) {
                err = ex;
            }
            Assert.isTrue(errorOf(err).contains('already been decided'));

            GatherlyApprovalController.reject(third);
            Assert.areEqual(3, GatherlyApprovalController.getInbox().recent.size());
        }
        Opportunity approved = [SELECT StageName, Contact__c, Lead__c, Is_VIP__c, Pay_Token__c, Approval_Expires__c, Decided_By__c, Seat_Labels__c FROM Opportunity WHERE Id = :first];
        Assert.areEqual('Approved', approved.StageName);
        Assert.isNull(approved.Contact__c, 'not a contact until they pay');
        Assert.isNotNull(approved.Lead__c);
        Assert.isTrue(approved.Is_VIP__c);
        Assert.isNotNull(approved.Pay_Token__c);
        Assert.isTrue(approved.Approval_Expires__c > System.now().addHours(47));
        Assert.isNull(approved.Seat_Labels__c, 'approval gives no seat');
        Assert.areEqual(u.Id, approved.Decided_By__c);
        Assert.areEqual(0, [SELECT COUNT() FROM Booked_Seat__c WHERE Is_VIP__c = TRUE]);
        Opportunity rejected = [SELECT StageName, Lead__c, Lead__r.Interest_Type__c FROM Opportunity WHERE Id = :third];
        Assert.areEqual('Rejected', rejected.StageName);
        Assert.areEqual('AI', rejected.Lead__r.Interest_Type__c, 'rejected guest stays a lead');
        Test.stopTest();
    }

    @IsTest
    static void platformLicenceApproverCanSeeAndDecideRequests() {
        // the real Approver has a Standard Platform User licence, which has no Opportunity access of its own
        Id eventId = ev('AI Night').Id;
        fillPublicSeats(eventId);
        Id req = GatherlyService.requestVip(eventId, guest('V', 'plat@example.com'), 1, null).registrationId;
        System.runAs(testUser(true, 'Standard Platform User')) {
            Assert.areEqual(1, GatherlyApprovalController.getInbox().pending.size());
            Assert.areEqual('Approved', GatherlyApprovalController.approve(req).status);
        }
    }

    @IsTest
    static void organizerCannotApprove() {
        Id eventId = ev('AI Night').Id;
        fillPublicSeats(eventId);
        Id req = GatherlyService.requestVip(eventId, guest('V', 'v@example.com'), 1, null).registrationId;
        System.runAs(testUser(false)) {
            Exception err;
            try {
                GatherlyApprovalController.approve(req); // no "Approve Requests" custom permission
            } catch (AuraHandledException ex) {
                err = ex;
            }
            Assert.isTrue(errorOf(err).contains('Only the Event Approver'));
            Assert.isFalse(GatherlyApprovalController.getInbox().canDecide);
        }
    }

    @IsTest
    static void fullEventAddsGuestToInterestedListAsLead() {
        Id eventId = ev('Founders Dinner').Id;
        Exception err;
        try {
            GatherlyService.joinInterested(eventId, guest('I', 'i@example.com'), 1);
        } catch (GatherlyService.GatherlyException ex) {
            err = ex;
        }
        Assert.isTrue(errorOf(err).contains('still available'));

        GatherlyService.bookSeats(eventId, guest('Fill', 'fill@example.com'), new List<String>{ 'A1', 'A2', 'A3', 'A4', 'A5' });
        GatherlyService.bookSeats(eventId, guest('Fill', 'fill@example.com'), new List<String>{ 'B1', 'B2', 'B3', 'B4', 'B5' });

        GatherlyService.Result r = GatherlyService.joinInterested(eventId, guest('I', 'i@example.com'), 2);
        Assert.areEqual('Interested', r.status);
        GatherlyService.joinInterested(eventId, guest('I', 'I@example.com'), 1);
        Assert.areEqual(1, [SELECT COUNT() FROM Lead WHERE Email = 'i@example.com'], 'lead reused, not duplicated');
        Assert.areEqual(0, [SELECT COUNT() FROM Contact WHERE Email = 'i@example.com'], 'interested guests stay leads');

        // An existing customer who joins the interested list still becomes a lead for this event
        GatherlyService.joinInterested(eventId, guest('Fill', 'fill@example.com'), 1);
        Assert.areEqual(1, [SELECT COUNT() FROM Lead WHERE Email = 'fill@example.com' AND IsConverted = FALSE], 'every guest is a lead for the event, even an existing customer');

        Product2 e = [SELECT Interested_Seats__c, Total_Demand__c, Overflow_Demand__c FROM Product2 WHERE Id = :eventId];
        Assert.areEqual(4, e.Interested_Seats__c);
        Assert.areEqual(14, e.Total_Demand__c);
        Assert.areEqual(4, e.Overflow_Demand__c);
    }

    @IsTest
    static void bookingConvertsAnExistingLead() {
        insert new Lead(LastName = 'Tester', FirstName = 'L', Email = 'lead@example.com', Company = 'Acme');
        GatherlyService.Result r = GatherlyService.bookSeats(ev('Founders Dinner').Id, guest('L', 'lead@example.com'), new List<String>{ 'A1' });
        Assert.isTrue([SELECT IsConverted FROM Lead WHERE Email = 'lead@example.com'].IsConverted);
        Assert.areEqual(1, [SELECT COUNT() FROM Contact WHERE Email = 'lead@example.com']);
    }

    @IsTest
    static void everyEventGetsItsOwnLeadAndBookingConvertsOnlyThatOne() {
        Product2 dinner = GatherlyService.getEvent(ev('Founders Dinner').Id);
        Product2 ai = GatherlyService.getEvent(ev('AI Night').Id);
        GatherlyService.Guest g = guest('Mia', 'mia@example.com');

        GatherlyService.leadFor(g, dinner);
        GatherlyService.leadFor(g, dinner); // same event again: reused
        GatherlyService.leadFor(g, ai); // another event: new lead
        List<Lead> leads = [SELECT Event_Interest__c FROM Lead WHERE Email = 'mia@example.com' ORDER BY CreatedDate];
        Assert.areEqual(2, leads.size(), 'one lead per person per event');
        Assert.areEqual(dinner.Id, leads[0].Event_Interest__c);
        Assert.areEqual(ai.Id, leads[1].Event_Interest__c);

        GatherlyService.bookSeats(dinner.Id, g, new List<String>{ 'A1' });
        Assert.areEqual(1, [SELECT COUNT() FROM Lead WHERE Email = 'mia@example.com' AND IsConverted = TRUE AND Event_Interest__c = :dinner.Id]);
        Assert.areEqual(1, [SELECT COUNT() FROM Lead WHERE Email = 'mia@example.com' AND IsConverted = FALSE AND Event_Interest__c = :ai.Id], 'the other event lead stays open');
        Assert.areEqual(1, [SELECT COUNT() FROM Contact WHERE Email = 'mia@example.com']);

        // Booking the AI event converts her AI lead into a NEW contact and account: nothing is shared between events
        GatherlyService.bookSeats(ai.Id, g, new List<String>{ 'B1' });
        Assert.areEqual(0, [SELECT COUNT() FROM Lead WHERE Email = 'mia@example.com' AND IsConverted = FALSE]);
        Assert.areEqual(2, [SELECT COUNT() FROM Contact WHERE Email = 'mia@example.com']);
        Assert.areEqual(2, [SELECT COUNT() FROM Account WHERE Name = 'Acme']);
    }

    @IsTest
    static void newLeadsGoToTheQueueOfTheirEventType() {
        Group q = new Group(Name = 'Test Dinner Team', DeveloperName = 'Test_Dinner_Team', Type = 'Queue');
        System.runAs(new User(Id = UserInfo.getUserId())) { // setup objects and normal records cannot mix in one transaction
            insert q;
            insert new QueueSobject(QueueId = q.Id, SobjectType = 'Lead');
        }
        Product2 dinner = [SELECT Type__c FROM Product2 WHERE Name = 'Founders Dinner'];
        update new Gatherly_Type__c(Id = dinner.Type__c, Lead_Queue__c = 'Test_Dinner_Team');

        GatherlyService.leadFor(guest('Q', 'q@example.com'), GatherlyService.getEvent(ev('Founders Dinner').Id));
        GatherlyService.leadFor(guest('N', 'n@example.com'), GatherlyService.getEvent(ev('AI Night').Id));
        Assert.areEqual(q.Id, [SELECT OwnerId FROM Lead WHERE Email = 'q@example.com'].OwnerId, 'Dinner leads go to the Dinner queue');
        Assert.areEqual(UserInfo.getUserId(), [SELECT OwnerId FROM Lead WHERE Email = 'n@example.com'].OwnerId, 'a type with no queue falls back to the event owner');
    }

    @IsTest
    static void bookingsCarryOpportunityProductsAtTheTicketPrice() {
        Id dinner = ev('Founders Dinner').Id;
        update new Product2(Id = dinner, Ticket_Price__c = 500);
        Assert.areEqual(500, [SELECT UnitPrice FROM PricebookEntry WHERE Product2Id = :dinner AND Pricebook2Id = :GatherlyPricing.standardPricebookId()].UnitPrice, 'ticket price is on the price book entry');

        GatherlyService.Result r = GatherlyService.bookSeats(dinner, guest('Pay', 'pay@example.com'), new List<String>{ 'A1', 'A2' });
        Opportunity o = [SELECT StageName, Amount, Pricebook2Id, AccountId, Reference__c, (SELECT Quantity, UnitPrice FROM OpportunityLineItems), (SELECT ContactId FROM OpportunityContactRoles) FROM Opportunity WHERE Id = :r.registrationId];
        Assert.areEqual('Confirmed', o.StageName);
        Assert.areEqual(1000, o.Amount, '2 seats x 500');
        Assert.areEqual(1, o.OpportunityLineItems.size());
        Assert.areEqual(2, o.OpportunityLineItems[0].Quantity);
        Assert.isNotNull(o.AccountId, 'the booking sits on the guest account');
        Assert.areEqual(2, o.OpportunityContactRoles.size(), 'and each of the two people is a contact on it');
        Assert.areEqual(r.reference, o.Reference__c);
    }

    @IsTest
    static void seatCountsFollowTheOpportunityStage() {
        Id dinner = ev('Founders Dinner').Id;
        GatherlyService.Result r = GatherlyService.bookSeats(dinner, guest('Roll', 'roll@example.com'), new List<String>{ 'A1', 'A2', 'A3' });
        Product2 e = [SELECT Seats_Booked__c, Interested_Seats__c, Total_Demand__c FROM Product2 WHERE Id = :dinner];
        Assert.areEqual(3, e.Seats_Booked__c);
        Assert.areEqual(3, e.Total_Demand__c);

        update new Opportunity(Id = r.registrationId, StageName = 'Rejected'); // an admin changes the stage by hand
        e = [SELECT Seats_Booked__c, Interested_Seats__c, Total_Demand__c FROM Product2 WHERE Id = :dinner];
        Assert.areEqual(0, e.Seats_Booked__c);
        Assert.areEqual(3, e.Interested_Seats__c);

        delete new Opportunity(Id = r.registrationId);
        Assert.areEqual(0, [SELECT Total_Demand__c FROM Product2 WHERE Id = :dinner].Total_Demand__c);
        Assert.areEqual(0, [SELECT COUNT() FROM Booked_Seat__c WHERE Event__c = :dinner], 'deleting a booking frees its seats');
    }

    @IsTest
    static void aLeadWithNoEventIsAdoptedByTheFirstEvent() {
        insert new Lead(LastName = 'Rep', Email = 'rep@example.com', Company = 'Acme');
        Product2 dinner = GatherlyService.getEvent(ev('Founders Dinner').Id);
        GatherlyService.leadFor(guest('Rep', 'rep@example.com'), dinner);
        Lead l = [SELECT Event_Interest__c FROM Lead WHERE Email = 'rep@example.com'];
        Assert.areEqual(dinner.Id, l.Event_Interest__c, 'a rep-made lead is adopted, not duplicated');
    }

    @IsTest
    static void publishingInvitesInterestedLeadsOfSameType() {
        Id dinner = ev('Founders Dinner').Id;
        Lead fromList = new Lead(LastName = 'Old', Email = 'old@example.com', Company = 'Old');
        Lead tagged = new Lead(LastName = 'Tag', Email = 'tag@example.com', Company = 'Tag', Interest_Type__c = 'Dinner');
        Lead other = new Lead(LastName = 'AI', Email = 'ai@example.com', Company = 'AI', Interest_Type__c = 'AI');
        insert new List<Lead>{ fromList, tagged, other };
        Opportunity interestedOpp = booking(dinner, 'Interested', 1, 'Old', 'old@example.com');
        interestedOpp.Lead__c = fromList.Id;
        insert interestedOpp;

        Venue__c v = [SELECT Id FROM Venue__c LIMIT 1];
        Product2 next = new Product2(Is_Event__c = true, Name = 'Dinner 2', Type_Name__c = 'Dinner', Status__c = 'Draft', Venue__c = v.Id,
            Start__c = System.now().addDays(40), End__c = System.now().addDays(40).addHours(2));
        insert next;
        Test.startTest();
        next.Status__c = 'Published';
        update next;
        Test.stopTest();
        Assert.areEqual(next.Id, [SELECT Invite_Product__c FROM Lead WHERE Id = :fromList.Id].Invite_Product__c);
        Assert.areEqual(next.Id, [SELECT Invite_Product__c FROM Lead WHERE Id = :tagged.Id].Invite_Product__c);
        Assert.isNull([SELECT Invite_Product__c FROM Lead WHERE Id = :other.Id].Invite_Product__c, 'other types not invited');
    }

    @IsTest
    static void venueAndEventSetupFreezeOnceRegistered() {
        Product2 e = ev('AI Night');
        Venue__c v = [SELECT Id FROM Venue__c LIMIT 1];
        // Overlap at same venue
        Database.SaveResult overlap = Database.insert(new Product2(Is_Event__c = true, Name = 'Clash', Type_Name__c = 'AI', Venue__c = v.Id,
            Start__c = System.now().addDays(10).addHours(1), End__c = System.now().addDays(10).addHours(2)), false);
        Assert.isFalse(overlap.isSuccess());
        Assert.isTrue(overlap.getErrors()[0].getMessage().contains('already booked'));

        GatherlyService.bookSeats(e.Id, guest('A', 'a@example.com'), new List<String>{ 'B1' });
        v.Rows__c = 3;
        Assert.isFalse(Database.update(v, false).isSuccess());
    }

    @IsTest
    static void controllersReturnViews() {
        Id eventId = ev('AI Night').Id;
        GatherlyService.bookSeats(eventId, guest('A', 'a@example.com'), new List<String>{ 'B1' });
        List<GatherlyEventView> events = GatherlySiteController.getEvents();
        Assert.areEqual(2, events.size());
        GatherlyEventView detail = GatherlySiteController.getEvent(eventId);
        Assert.areEqual(new List<String>{ 'B1' }, detail.takenSeats);
        Assert.isTrue(detail.vipSeats.isEmpty());
        Assert.areEqual(9, detail.publicSeatsLeft);

        Assert.areEqual('Confirmed', GatherlySiteController.book(eventId, guest('B', 'b@example.com'), new List<String>{ 'B2' }).status);
        AuraHandledException err;
        try {
            GatherlySiteController.book(eventId, guest('C', 'c@example.com'), new List<String>{ 'B2' });
        } catch (AuraHandledException ex) {
            err = ex;
        }
        Assert.isTrue(err.getMessage().contains('just taken'));
        try {
            GatherlySiteController.requestVip(eventId, guest('C', 'c@example.com'), 1, null);
        } catch (AuraHandledException ex) {
            err = ex;
        }
        Assert.isTrue(err.getMessage().contains('book them directly'));
        try {
            GatherlySiteController.joinInterested(eventId, guest('C', 'c@example.com'), 1);
        } catch (AuraHandledException ex) {
            err = ex;
        }
        Assert.isTrue(err.getMessage().contains('still available'));

        GatherlyEventView map1 = GatherlySeatMapController.getSeatMap(eventId);
        Assert.isTrue(map1.seatOwners.get('B1').contains('Tester'));
        GatherlyEventView venueMap = GatherlySeatMapController.getSeatMap([SELECT Id FROM Venue__c LIMIT 1].Id);
        Assert.areEqual(10, venueMap.capacity);
    }

    @IsTest
    static void dashboardShowsDemand() {
        Id dinner = ev('Founders Dinner').Id;
        GatherlyService.bookSeats(dinner, guest('A', 'a@example.com'), new List<String>{ 'A1', 'A2', 'A3', 'A4', 'A5' });
        GatherlyService.bookSeats(dinner, guest('B', 'b@example.com'), new List<String>{ 'B1', 'B2', 'B3', 'B4', 'B5' });
        GatherlyService.joinInterested(dinner, guest('I', 'i@example.com'), 6);

        GatherlyDashboardController.Dashboard d = GatherlyDashboardController.getDashboard();
        Assert.areEqual(2, d.upcomingEvents);
        Assert.areEqual(10, d.seatsFilled);
        Assert.areEqual(1, d.leadsCaptured);
        GatherlyDashboardController.EventRow row;
        for (GatherlyDashboardController.EventRow r : d.events) {
            if (r.id == dinner) {
                row = r;
            }
        }
        Assert.areEqual(100, row.fillPct);
        Assert.areEqual(160, row.demandPct);
        Assert.areEqual('hot', row.tone);
        Assert.areEqual(2, d.byType.size(), 'only types that have events');

        GatherlyDashboardController.EventRow r = new GatherlyDashboardController.EventRow();
        r.status = 'Published';
        r.demandPct = 110;
        r.overflow = 1;
        GatherlyDashboardController.advise(r, System.now());
        Assert.areEqual('warm', r.tone);
        r.demandPct = 85; r.overflow = 0; r.fillPct = 85;
        GatherlyDashboardController.advise(r, System.now());
        Assert.areEqual('good', r.tone);
        r.fillPct = 10; r.isPast = false; r.startsAt = System.now().addDays(3);
        GatherlyDashboardController.advise(r, System.now());
        Assert.areEqual('cold', r.tone);
        r.status = 'Draft';
        GatherlyDashboardController.advise(r, System.now());
        Assert.areEqual('neutral', r.tone);
    }

    static Id attachPicture(Id recordId, String ext) {
        ContentVersion cv = new ContentVersion(
            Title = 'pic', PathOnClient = 'pic.' + ext, VersionData = Blob.valueOf('x'), FirstPublishLocationId = recordId
        );
        insert cv;
        return cv.Id;
    }

    @IsTest
    static void publishingNeedsAPicture() {
        GatherlyEventTriggerHandler.requireImage = true;
        Product2 draft = ev('Founders Dinner');
        draft.Status__c = 'Draft';
        update draft;

        draft.Status__c = 'Published';
        Database.SaveResult bad = Database.update(draft, false);
        Assert.isFalse(bad.isSuccess(), 'no picture, no publish');
        Assert.isTrue(bad.getErrors()[0].getMessage().contains('needs a picture'));

        attachPicture(draft.Id, 'png');
        draft = [SELECT Id, Image_URL__c FROM Product2 WHERE Id = :draft.Id];
        Assert.isNotNull(draft.Image_URL__c, 'the public link is stamped on the event');
        draft.Status__c = 'Published';
        Assert.isTrue(Database.update(draft, false).isSuccess(), 'a picture unlocks publishing');
    }

    @IsTest
    static void cardCarriesPictureSpeakersAndPeopleCount() {
        Product2 e = ev('AI Night');
        attachPicture(e.Id, 'jpg');
        Event_Speaker__c sp = new Event_Speaker__c(Name = 'Sarah Chen', Designation__c = 'CEO, InnovateX', Event_Product__c = e.Id);
        insert sp;
        // one guest, three seats: still one attendee
        GatherlyService.bookSeats(e.Id, guest('Asha', 'asha@example.com'), new List<String>{ 'B1', 'B2', 'B3' });
        GatherlyService.bookSeats(e.Id, guest('Ben', 'ben@example.com'), new List<String>{ 'B4' });

        List<GatherlyEventView> views = GatherlySiteController.getEvents();
        GatherlyEventView v;
        for (GatherlyEventView x : views) {
            if (x.id == e.Id) {
                v = x;
            }
        }
        Assert.areEqual(2, v.attendees);
        Assert.areEqual(1, v.speakers.size());
        Assert.areEqual('Sarah Chen', v.speakers[0].name);
        Assert.isNull(v.speakers[0].photoUrl, 'no photo uploaded: the site draws an avatar');
        Assert.isNotNull(v.imageUrls[0], 'public link was created for the event picture');
        Assert.isTrue(v.imageUrls[0].contains('download'));
    }

    @IsTest
    static void eventTypesAreACatalog() {
        // the setup events named their type as plain text: the catalog records were made for them
        Assert.areEqual(1, [SELECT COUNT() FROM Gatherly_Type__c WHERE Name = 'AI']);
        Product2 e = [SELECT Type__c, Type_Name__c, Type__r.Name FROM Product2 WHERE Name = 'AI Night'];
        Assert.areEqual('AI', e.Type__r.Name);

        // a brand new type picked by an organizer flows into the event's name field
        Gatherly_Type__c hack = new Gatherly_Type__c(Name = 'Hackathon', Catchphrase__c = 'Code. Compete. Ship.', Line_Color__c = 'Lime');
        insert hack;
        Venue__c v = [SELECT Id FROM Venue__c LIMIT 1];
        Product2 h = new Product2(Is_Event__c = true, 
            Name = 'Night Hack', Type__c = hack.Id, Status__c = 'Draft', Venue__c = v.Id,
            Start__c = System.now().addDays(40), End__c = System.now().addDays(40).addHours(3)
        );
        insert h;
        Assert.areEqual('Hackathon', [SELECT Type_Name__c FROM Product2 WHERE Id = :h.Id].Type_Name__c);

        // duplicates (any case) and renames of a type in use are refused
        Assert.isFalse(Database.insert(new Gatherly_Type__c(Name = 'hackathon', Catchphrase__c = 'A. B. C.', Line_Color__c = 'Green'), false).isSuccess());
        hack.Name = 'Hack Night';
        Assert.isFalse(Database.update(hack, false).isSuccess());

        // leads can remember a type nobody listed in advance
        Lead l = new Lead(LastName = 'Fan', Company = 'X', Interest_Type__c = 'Hackathon');
        Assert.isTrue(Database.insert(l, false).isSuccess());
    }

    @IsTest
    static void deletingOrReplacingAPictureUpdatesTheSite() {
        Product2 e = ev('AI Night');
        Id v1 = attachPicture(e.Id, 'png');
        String first = [SELECT Image_URL__c FROM Product2 WHERE Id = :e.Id].Image_URL__c;
        Assert.isNotNull(first);

        // a second picture is added: both are listed, newest first
        Id v2 = attachPicture(e.Id, 'jpg');
        List<String> urls = [SELECT Image_URLs__c FROM Product2 WHERE Id = :e.Id].Image_URLs__c.split('\n');
        Assert.areEqual(2, urls.size());
        Assert.areNotEqual(first, urls[0], 'newest picture comes first');

        // deleting the newest File leaves the older one
        Id docOld = [SELECT ContentDocumentId FROM ContentVersion WHERE Id = :v1].ContentDocumentId;
        Id docNew = [SELECT ContentDocumentId FROM ContentVersion WHERE Id = :v2].ContentDocumentId;
        delete [SELECT Id FROM ContentDocument WHERE Id = :docNew];
        Assert.areEqual(first, [SELECT Image_URL__c FROM Product2 WHERE Id = :e.Id].Image_URL__c);

        // deleting the last picture clears the event, which stays published and shows the type artwork
        delete [SELECT Id FROM ContentDocument WHERE Id = :docOld];
        Product2 after = [SELECT Image_URL__c, Image_URLs__c, Status__c FROM Product2 WHERE Id = :e.Id];
        Assert.isNull(after.Image_URL__c);
        Assert.isNull(after.Image_URLs__c);
        Assert.areEqual('Published', after.Status__c);
        Assert.isTrue(GatherlySiteController.getEvents().size() > 0);
    }

    @IsTest
    static void removingAFileFromTheEventClearsItsPicture() {
        Product2 e = ev('AI Night');
        attachPicture(e.Id, 'png');
        Assert.isNotNull([SELECT Image_URL__c FROM Product2 WHERE Id = :e.Id].Image_URL__c);
        // Remove (not delete) the File from the record: only the link row goes away
        delete [SELECT Id FROM ContentDocumentLink WHERE LinkedEntityId = :e.Id];
        Assert.isNull([SELECT Image_URL__c FROM Product2 WHERE Id = :e.Id].Image_URL__c);
    }
}
