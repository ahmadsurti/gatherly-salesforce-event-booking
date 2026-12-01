@IsTest
private class GatherlyServiceTest {
    // Venue: 2 rows x 5 seats = 10. VIP event reserves 4 (A1-A4), leaving 6 public seats.
    @TestSetup
    static void setup() {
        Venue__c v = new Venue__c(Name = 'Test Hall', City__c = 'Ahmedabad', Rows__c = 2, Seats_Per_Row__c = 5);
        insert v;
        insert new List<Gatherly_Event__c>{
            new Gatherly_Event__c(
                Name = 'AI Night', Type_Name__c = 'AI', Status__c = 'Published', Venue__c = v.Id,
                Start__c = System.now().addDays(10), End__c = System.now().addDays(10).addHours(3),
                Special_Requests__c = true, Reserved_VIP_Seats__c = 4
            ),
            new Gatherly_Event__c(
                Name = 'Founders Dinner', Type_Name__c = 'Dinner', Status__c = 'Published', Venue__c = v.Id,
                Start__c = System.now().addDays(20), End__c = System.now().addDays(20).addHours(3)
            )
        };
    }

    static Gatherly_Event__c ev(String name) {
        return [SELECT Id, Name FROM Gatherly_Event__c WHERE Name = :name];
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

    static String errorOf(Exception ex) {
        return ex == null ? null : ex.getMessage();
    }

    @IsTest
    static void seatLayoutAndVipSeats() {
        Assert.areEqual(new List<String>{ 'A1', 'A2', 'B1', 'B2' }, GatherlyService.allSeats(2, 2));
        Gatherly_Event__c e = GatherlyService.getEvent(ev('AI Night').Id);
        Assert.areEqual(new List<String>{ 'A1', 'A2', 'A3', 'A4' }, GatherlyService.vipSeats(e));
        Assert.areEqual(6, e.Public_Capacity__c);
    }

    @IsTest
    static void bookingCreatesContactAndSeats() {
        Id eventId = ev('Founders Dinner').Id;
        GatherlyService.Result r = GatherlyService.bookSeats(eventId, guest('Asha', 'ASHA@example.com '), new List<String>{ 'B2', 'B1' });
        Assert.areEqual('Confirmed', r.status);
        Assert.areEqual(new List<String>{ 'B1', 'B2' }, r.seats);
        Registration__c reg = [SELECT Contact__c, Contact__r.Email, Contact__r.Account.Name, Seat_Labels__c FROM Registration__c WHERE Id = :r.registrationId];
        Assert.areEqual('asha@example.com', reg.Contact__r.Email, 'email is normalised');
        Assert.areEqual('Acme', reg.Contact__r.Account.Name);
        Assert.areEqual('B1, B2', reg.Seat_Labels__c);
        Assert.areEqual(2, [SELECT Seats_Booked__c FROM Gatherly_Event__c WHERE Id = :eventId].Seats_Booked__c);

        // Second booking with the same email reuses the contact - no duplicates
        GatherlyService.bookSeats(eventId, guest('Asha', 'asha@example.com'), new List<String>{ 'A1' });
        Assert.areEqual(1, [SELECT COUNT() FROM Contact WHERE Email = 'asha@example.com']);
        Assert.areEqual(1, [SELECT COUNT() FROM Account WHERE Name = 'Acme']);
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
        Registration__c other = new Registration__c(Event__c = eventId, Status__c = 'Confirmed', Seats__c = 1, Guest_Last_Name__c = 'X', Guest_Email__c = 'x@example.com');
        insert other;
        Database.SaveResult sr = Database.insert(new Booked_Seat__c(Registration__c = other.Id, Seat_Label__c = 'A1', Seat_Key__c = eventId + '-A1'), false);
        Assert.isFalse(sr.isSuccess());
        Assert.areEqual(StatusCode.DUPLICATE_VALUE, sr.getErrors()[0].getStatusCode());
    }

    @IsTest
    static void bookingRulesAreEnforced() {
        Id vipEvent = ev('AI Night').Id;
        Map<String, List<String>> cases = new Map<String, List<String>>{
            'reserved for VIP' => new List<String>{ 'A1' },
            'does not exist' => new List<String>{ 'Z9' },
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
        Gatherly_Event__c e = ev('Founders Dinner');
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
        GatherlyService.bookSeats(eventId, guest('Fill', 'fill@example.com'), new List<String>{ 'A5', 'B1', 'B2', 'B3', 'B4', 'B5' });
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
            GatherlyService.requestVip(eventId, guest('W', 'w@example.com'), 5, null);
        } catch (GatherlyService.GatherlyException ex) {
            err = ex;
        }
        Assert.isTrue(errorOf(err).contains('not enough VIP seats'));
    }

    static User approver() {
        return testUser(true);
    }

    static User testUser(Boolean withApproverPermission) {
        User u = new User(
            Alias = 'gapprov', Email = 'approver@example.com', EmailEncodingKey = 'UTF-8', LastName = 'Approver',
            LanguageLocaleKey = 'en_US', LocaleSidKey = 'en_US', TimeZoneSidKey = 'Asia/Kolkata',
            ProfileId = [SELECT Id FROM Profile WHERE Name = 'Standard User'].Id,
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
    static void approverApprovesIntoReservedSeatsUntilTheyRunOut() {
        Id eventId = ev('AI Night').Id;
        fillPublicSeats(eventId);
        Id first = GatherlyService.requestVip(eventId, guest('V1', 'v1@example.com'), 3, null).registrationId;
        Id second = GatherlyService.requestVip(eventId, guest('V2', 'v2@example.com'), 2, null).registrationId;
        User u = approver();

        System.runAs(u) {
            GatherlyApprovalController.Inbox box = GatherlyApprovalController.getInbox();
            Assert.isTrue(box.canDecide);
            Assert.areEqual(2, box.pending.size());

            GatherlyService.Result r = GatherlyApprovalController.approve(first);
            Assert.areEqual('Approved', r.status);
            Assert.areEqual(new List<String>{ 'A1', 'A2', 'A3' }, r.seats);

            Exception err;
            try {
                GatherlyApprovalController.approve(second); // needs 2, only A4 left
            } catch (AuraHandledException ex) {
                err = ex;
            }
            Assert.isTrue(errorOf(err).contains('Only 1 VIP seat'), errorOf(err));

            err = null;
            try {
                GatherlyApprovalController.approve(first); // already decided
            } catch (AuraHandledException ex) {
                err = ex;
            }
            Assert.isTrue(errorOf(err).contains('already been decided'));

            GatherlyApprovalController.reject(second);
            Assert.areEqual(2, GatherlyApprovalController.getInbox().recent.size());
        }
        Registration__c approved = [SELECT Status__c, Contact__r.Email, Decided_By__c FROM Registration__c WHERE Id = :first];
        Assert.areEqual('v1@example.com', approved.Contact__r.Email);
        Assert.areEqual(u.Id, approved.Decided_By__c);
        Assert.areEqual(3, [SELECT COUNT() FROM Booked_Seat__c WHERE Is_VIP__c = TRUE]);
        Registration__c rejected = [SELECT Status__c, Lead__c, Lead__r.Interest_Type__c FROM Registration__c WHERE Id = :second];
        Assert.areEqual('Rejected', rejected.Status__c);
        Assert.areEqual('AI', rejected.Lead__r.Interest_Type__c, 'rejected guest becomes a lead');

        Gatherly_Event__c e = GatherlyService.getEvent(eventId);
        Assert.areEqual(1, e.VIP_Seats_Left__c);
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

        // An existing customer who joins the interested list stays a contact, no lead is created
        GatherlyService.joinInterested(eventId, guest('Fill', 'fill@example.com'), 1);
        Assert.areEqual(0, [SELECT COUNT() FROM Lead WHERE Email = 'fill@example.com']);

        Gatherly_Event__c e = [SELECT Interested_Seats__c, Total_Demand__c, Overflow_Demand__c FROM Gatherly_Event__c WHERE Id = :eventId];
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
        Gatherly_Event__c dinner = GatherlyService.getEvent(ev('Founders Dinner').Id);
        Gatherly_Event__c ai = GatherlyService.getEvent(ev('AI Night').Id);
        GatherlyService.Guest g = guest('Mia', 'mia@example.com');

        GatherlyService.linkAsProspect(new Registration__c(), g, dinner);
        GatherlyService.linkAsProspect(new Registration__c(), g, dinner); // same event again: reused
        GatherlyService.linkAsProspect(new Registration__c(), g, ai); // another event: new lead
        List<Lead> leads = [SELECT Interested_Event__c FROM Lead WHERE Email = 'mia@example.com' ORDER BY CreatedDate];
        Assert.areEqual(2, leads.size(), 'one lead per person per event');
        Assert.areEqual(dinner.Id, leads[0].Interested_Event__c);
        Assert.areEqual(ai.Id, leads[1].Interested_Event__c);

        GatherlyService.bookSeats(dinner.Id, g, new List<String>{ 'A1' });
        Assert.areEqual(1, [SELECT COUNT() FROM Lead WHERE Email = 'mia@example.com' AND IsConverted = TRUE AND Interested_Event__c = :dinner.Id]);
        Assert.areEqual(1, [SELECT COUNT() FROM Lead WHERE Email = 'mia@example.com' AND IsConverted = FALSE AND Interested_Event__c = :ai.Id], 'the other event lead stays open');
        Assert.areEqual(1, [SELECT COUNT() FROM Contact WHERE Email = 'mia@example.com']);

        // She is a contact now: booking the AI event converts her AI lead into the SAME contact
        GatherlyService.bookSeats(ai.Id, g, new List<String>{ 'B1' });
        Assert.areEqual(0, [SELECT COUNT() FROM Lead WHERE Email = 'mia@example.com' AND IsConverted = FALSE]);
        Assert.areEqual(1, [SELECT COUNT() FROM Contact WHERE Email = 'mia@example.com']);
    }

    @IsTest
    static void newLeadsGoToTheQueueOfTheirEventType() {
        Group q = new Group(Name = 'Test Dinner Team', DeveloperName = 'Test_Dinner_Team', Type = 'Queue');
        System.runAs(new User(Id = UserInfo.getUserId())) { // setup objects and normal records cannot mix in one transaction
            insert q;
            insert new QueueSobject(QueueId = q.Id, SobjectType = 'Lead');
        }
        Gatherly_Event__c dinner = [SELECT Type__c FROM Gatherly_Event__c WHERE Name = 'Founders Dinner'];
        update new Gatherly_Type__c(Id = dinner.Type__c, Lead_Queue__c = 'Test_Dinner_Team');

        GatherlyService.linkAsProspect(new Registration__c(), guest('Q', 'q@example.com'), GatherlyService.getEvent(ev('Founders Dinner').Id));
        GatherlyService.linkAsProspect(new Registration__c(), guest('N', 'n@example.com'), GatherlyService.getEvent(ev('AI Night').Id));
        Assert.areEqual(q.Id, [SELECT OwnerId FROM Lead WHERE Email = 'q@example.com'].OwnerId, 'Dinner leads go to the Dinner queue');
        Assert.areEqual(UserInfo.getUserId(), [SELECT OwnerId FROM Lead WHERE Email = 'n@example.com'].OwnerId, 'a type with no queue falls back to the event owner');
    }

    @IsTest
    static void aLeadWithNoEventIsAdoptedByTheFirstEvent() {
        insert new Lead(LastName = 'Rep', Email = 'rep@example.com', Company = 'Acme');
        Gatherly_Event__c dinner = GatherlyService.getEvent(ev('Founders Dinner').Id);
        GatherlyService.linkAsProspect(new Registration__c(), guest('Rep', 'rep@example.com'), dinner);
        Lead l = [SELECT Interested_Event__c FROM Lead WHERE Email = 'rep@example.com'];
        Assert.areEqual(dinner.Id, l.Interested_Event__c, 'a rep-made lead is adopted, not duplicated');
    }

    @IsTest
    static void publishingInvitesInterestedLeadsOfSameType() {
        Id dinner = ev('Founders Dinner').Id;
        Lead fromList = new Lead(LastName = 'Old', Email = 'old@example.com', Company = 'Old');
        Lead tagged = new Lead(LastName = 'Tag', Email = 'tag@example.com', Company = 'Tag', Interest_Type__c = 'Dinner');
        Lead other = new Lead(LastName = 'AI', Email = 'ai@example.com', Company = 'AI', Interest_Type__c = 'AI');
        insert new List<Lead>{ fromList, tagged, other };
        insert new Registration__c(Event__c = dinner, Status__c = 'Interested', Seats__c = 1, Guest_Last_Name__c = 'Old', Guest_Email__c = 'old@example.com', Lead__c = fromList.Id);

        Venue__c v = [SELECT Id FROM Venue__c LIMIT 1];
        Gatherly_Event__c next = new Gatherly_Event__c(Name = 'Dinner 2', Type_Name__c = 'Dinner', Status__c = 'Draft', Venue__c = v.Id,
            Start__c = System.now().addDays(40), End__c = System.now().addDays(40).addHours(2));
        insert next;
        Test.startTest();
        next.Status__c = 'Published';
        update next;
        Test.stopTest();
        Assert.areEqual(next.Id, [SELECT Gatherly_Invite_Event__c FROM Lead WHERE Id = :fromList.Id].Gatherly_Invite_Event__c);
        Assert.areEqual(next.Id, [SELECT Gatherly_Invite_Event__c FROM Lead WHERE Id = :tagged.Id].Gatherly_Invite_Event__c);
        Assert.isNull([SELECT Gatherly_Invite_Event__c FROM Lead WHERE Id = :other.Id].Gatherly_Invite_Event__c, 'other types not invited');
    }

    @IsTest
    static void venueAndEventSetupFreezeOnceRegistered() {
        Gatherly_Event__c e = ev('AI Night');
        Venue__c v = [SELECT Id FROM Venue__c LIMIT 1];
        // Overlap at same venue
        Database.SaveResult overlap = Database.insert(new Gatherly_Event__c(Name = 'Clash', Type_Name__c = 'AI', Venue__c = v.Id,
            Start__c = System.now().addDays(10).addHours(1), End__c = System.now().addDays(10).addHours(2)), false);
        Assert.isFalse(overlap.isSuccess());
        Assert.isTrue(overlap.getErrors()[0].getMessage().contains('already booked'));

        GatherlyService.bookSeats(e.Id, guest('A', 'a@example.com'), new List<String>{ 'B1' });
        e.Reserved_VIP_Seats__c = 2;
        Assert.isFalse(Database.update(e, false).isSuccess());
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
        Assert.areEqual(4, detail.vipSeats.size());
        Assert.areEqual(5, detail.publicSeatsLeft);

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
        Gatherly_Event__c draft = ev('Founders Dinner');
        draft.Status__c = 'Draft';
        update draft;

        draft.Status__c = 'Published';
        Database.SaveResult bad = Database.update(draft, false);
        Assert.isFalse(bad.isSuccess(), 'no picture, no publish');
        Assert.isTrue(bad.getErrors()[0].getMessage().contains('needs a picture'));

        attachPicture(draft.Id, 'png');
        draft = [SELECT Id, Image_URL__c FROM Gatherly_Event__c WHERE Id = :draft.Id];
        Assert.isNotNull(draft.Image_URL__c, 'the public link is stamped on the event');
        draft.Status__c = 'Published';
        Assert.isTrue(Database.update(draft, false).isSuccess(), 'a picture unlocks publishing');
    }

    @IsTest
    static void cardCarriesPictureSpeakersAndPeopleCount() {
        Gatherly_Event__c e = ev('AI Night');
        attachPicture(e.Id, 'jpg');
        Event_Speaker__c sp = new Event_Speaker__c(Name = 'Sarah Chen', Designation__c = 'CEO, InnovateX', Event__c = e.Id);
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
        Assert.isNotNull(v.imageUrl, 'public link was created for the event picture');
        Assert.isTrue(v.imageUrl.contains('download'));
    }

    @IsTest
    static void eventTypesAreACatalog() {
        // the setup events named their type as plain text: the catalog records were made for them
        Assert.areEqual(1, [SELECT COUNT() FROM Gatherly_Type__c WHERE Name = 'AI']);
        Gatherly_Event__c e = [SELECT Type__c, Type_Name__c, Type__r.Name FROM Gatherly_Event__c WHERE Name = 'AI Night'];
        Assert.areEqual('AI', e.Type__r.Name);

        // a brand new type picked by an organizer flows into the event's name field
        Gatherly_Type__c hack = new Gatherly_Type__c(Name = 'Hackathon', Catchphrase__c = 'Code. Compete. Ship.', Line_Color__c = 'Lime');
        insert hack;
        Venue__c v = [SELECT Id FROM Venue__c LIMIT 1];
        Gatherly_Event__c h = new Gatherly_Event__c(
            Name = 'Night Hack', Type__c = hack.Id, Status__c = 'Draft', Venue__c = v.Id,
            Start__c = System.now().addDays(40), End__c = System.now().addDays(40).addHours(3)
        );
        insert h;
        Assert.areEqual('Hackathon', [SELECT Type_Name__c FROM Gatherly_Event__c WHERE Id = :h.Id].Type_Name__c);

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
        Gatherly_Event__c e = ev('AI Night');
        Id v1 = attachPicture(e.Id, 'png');
        String first = [SELECT Image_URL__c FROM Gatherly_Event__c WHERE Id = :e.Id].Image_URL__c;
        Assert.isNotNull(first);

        // a second picture is added: both are listed, newest first
        Id v2 = attachPicture(e.Id, 'jpg');
        List<String> urls = [SELECT Image_URLs__c FROM Gatherly_Event__c WHERE Id = :e.Id].Image_URLs__c.split('\n');
        Assert.areEqual(2, urls.size());
        Assert.areNotEqual(first, urls[0], 'newest picture comes first');

        // deleting the newest File leaves the older one
        Id docOld = [SELECT ContentDocumentId FROM ContentVersion WHERE Id = :v1].ContentDocumentId;
        Id docNew = [SELECT ContentDocumentId FROM ContentVersion WHERE Id = :v2].ContentDocumentId;
        delete [SELECT Id FROM ContentDocument WHERE Id = :docNew];
        Assert.areEqual(first, [SELECT Image_URL__c FROM Gatherly_Event__c WHERE Id = :e.Id].Image_URL__c);

        // deleting the last picture clears the event, which stays published and shows the type artwork
        delete [SELECT Id FROM ContentDocument WHERE Id = :docOld];
        Gatherly_Event__c after = [SELECT Image_URL__c, Image_URLs__c, Status__c FROM Gatherly_Event__c WHERE Id = :e.Id];
        Assert.isNull(after.Image_URL__c);
        Assert.isNull(after.Image_URLs__c);
        Assert.areEqual('Published', after.Status__c);
        Assert.isTrue(GatherlySiteController.getEvents().size() > 0);
    }

    @IsTest
    static void removingAFileFromTheEventClearsItsPicture() {
        Gatherly_Event__c e = ev('AI Night');
        attachPicture(e.Id, 'png');
        Assert.isNotNull([SELECT Image_URL__c FROM Gatherly_Event__c WHERE Id = :e.Id].Image_URL__c);
        // Remove (not delete) the File from the record: only the link row goes away
        delete [SELECT Id FROM ContentDocumentLink WHERE LinkedEntityId = :e.Id];
        Assert.isNull([SELECT Image_URL__c FROM Gatherly_Event__c WHERE Id = :e.Id].Image_URL__c);
    }
}
