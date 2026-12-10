/**
 * Tests for GatherlyService.alreadyBooked, the "Just so you know" notice on the booking form (called through
 * GatherlySiteController.alreadyBooked). Scenarios:
 *  - a booker and everyone added to their booking are found, whatever the case or spacing of the email;
 *  - a waitlist place (Interested) counts;
 *  - only the same event counts, and an Expired booking does not;
 *  - empty input (no event, no emails, blank emails) returns nothing.
 */
@IsTest
private class GatherlyAlreadyBookedTest {
    @TestSetup
    static void setup() {
        Venue__c v = new Venue__c(Name = 'Notice Hall', City__c = 'Surat', Rows__c = 2, Seats_Per_Row__c = 5);
        Venue__c tiny = new Venue__c(Name = 'Tiny Hall', City__c = 'Surat', Rows__c = 1, Seats_Per_Row__c = 1);
        insert new List<Venue__c>{ v, tiny };
        insert new List<Product2>{
            new Product2(
                Is_Event__c = true, Name = 'Tiny Night', Type_Name__c = 'Meetup', Status__c = 'Published', Venue__c = tiny.Id,
                Start__c = System.now().addDays(7), End__c = System.now().addDays(7).addHours(3)
            ),
            new Product2(
                Is_Event__c = true, Name = 'Notice Night', Type_Name__c = 'Meetup', Status__c = 'Published', Venue__c = v.Id,
                Start__c = System.now().addDays(5), End__c = System.now().addDays(5).addHours(3)
            ),
            new Product2(
                Is_Event__c = true, Name = 'Other Night', Type_Name__c = 'Meetup', Status__c = 'Published', Venue__c = v.Id,
                Start__c = System.now().addDays(6), End__c = System.now().addDays(6).addHours(3)
            )
        };
    }

    static Id event(String name) {
        return [SELECT Id FROM Product2 WHERE Name = :name].Id;
    }

    static GatherlyService.Guest person(String first, String email) {
        GatherlyService.Guest g = new GatherlyService.Guest();
        g.firstName = first;
        g.lastName = 'Tester';
        g.email = email;
        g.phone = '+91 98765 43210';
        return g;
    }

    @IsTest
    static void aBookerAndEveryoneOnTheirBookingAreFoundWhateverTheCase() {
        GatherlyService.Guest booker = person('Tia', 'tia@example.com');
        booker.others = new List<GatherlyService.Guest>{ person('Bo', 'bo@example.com') };
        GatherlyService.bookTickets(event('Notice Night'), booker, 2);

        Map<String, String> found = GatherlySiteController.alreadyBooked(event('Notice Night'), new List<String>{ 'TIA@example.com ', 'bo@example.com', 'new@example.com' });
        Assert.areEqual('Confirmed', found.get('tia@example.com'), 'the booker');
        Assert.areEqual('Confirmed', found.get('bo@example.com'), 'a person added to the booking');
        Assert.isFalse(found.containsKey('new@example.com'), 'someone with no booking is not mentioned');
    }

    @IsTest
    static void aWaitlistPlaceCountsToo() {
        GatherlyService.bookTickets(event('Tiny Night'), person('Tia', 'tia@example.com'), 1); // the only seat
        GatherlyService.joinInterested(event('Tiny Night'), person('Wes', 'wes@example.com'), 1);
        Assert.areEqual('Interested', GatherlyService.alreadyBooked(event('Tiny Night'), new List<String>{ 'wes@example.com' }).get('wes@example.com'));
    }

    @IsTest
    static void onlyThisEventCountsAndAnExpiredBookingDoesNot() {
        GatherlyService.Result r = GatherlyService.bookTickets(event('Notice Night'), person('Tia', 'tia@example.com'), 1);
        Assert.isTrue(GatherlyService.alreadyBooked(event('Other Night'), new List<String>{ 'tia@example.com' }).isEmpty(), 'a different event');
        update new Opportunity(Id = r.registrationId, StageName = 'Expired');
        Assert.isTrue(GatherlyService.alreadyBooked(event('Notice Night'), new List<String>{ 'tia@example.com' }).isEmpty(), 'an expired booking is over');
    }

    @IsTest
    static void emptyInputIsFine() {
        Assert.isTrue(GatherlyService.alreadyBooked(null, new List<String>{ 'a@b.com' }).isEmpty());
        Assert.isTrue(GatherlyService.alreadyBooked(event('Notice Night'), null).isEmpty());
        Assert.isTrue(GatherlyService.alreadyBooked(event('Notice Night'), new List<String>{ '', null }).isEmpty());
    }
}
