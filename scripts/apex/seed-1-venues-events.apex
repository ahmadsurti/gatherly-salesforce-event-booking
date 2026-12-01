// Gatherly sample data, step 1: venues and events.
// Run: sf apex run --file scripts/apex/seed-1-venues-events.apex --target-org practice
Datetime anchor = Datetime.newInstanceGmt(Date.today(), Time.newInstance(13, 0, 0, 0)); // 13:00 GMT = 18:30 IST

List<Venue__c> venues = new List<Venue__c>{
    new Venue__c(Name = 'The Loft', City__c = 'Ahmedabad', Address__c = '4th Floor, SG Highway', Rows__c = 6, Seats_Per_Row__c = 10),
    new Venue__c(Name = 'Skyline Hall', City__c = 'Bengaluru', Address__c = '12 Residency Road', Rows__c = 10, Seats_Per_Row__c = 16),
    new Venue__c(Name = 'Chef\'s Table', City__c = 'Mumbai', Address__c = 'Bandra West', Rows__c = 3, Seats_Per_Row__c = 8),
    new Venue__c(Name = 'Studio 9', City__c = 'Pune', Address__c = 'Koregaon Park Lane 7', Rows__c = 5, Seats_Per_Row__c = 8)
};
insert venues;
Map<String, Id> v = new Map<String, Id>();
for (Venue__c x : venues) {
    v.put(x.Name, x.Id);
}

insert new List<Gatherly_Event__c>{
    new Gatherly_Event__c(Name = 'AI Product Teardown Night', Type_Name__c = 'AI', Status__c = 'Published', Venue__c = v.get('The Loft'),
        Start__c = anchor.addDays(5), End__c = anchor.addDays(5).addHours(3),
        Description__c = 'Three founders take apart AI products live: what works, what breaks, and what users actually do.'),
    new Gatherly_Event__c(Name = 'Founders\' Dinner: Bootstrapped to Series A', Type_Name__c = 'Dinner', Status__c = 'Published', Venue__c = v.get('Chef\'s Table'),
        Start__c = anchor.addDays(8), End__c = anchor.addDays(8).addHours(3), Special_Requests__c = true, Reserved_VIP_Seats__c = 6,
        Description__c = 'An intimate long-table dinner with founders who raised after years of bootstrapping. Six seats are held for invited VIP guests.'),
    new Gatherly_Event__c(Name = 'GenAI Builders Meetup', Type_Name__c = 'AI', Status__c = 'Published', Venue__c = v.get('Skyline Hall'),
        Start__c = anchor.addDays(12), End__c = anchor.addDays(12).addHours(3),
        Description__c = 'Lightning demos from teams shipping LLM features in production, followed by open networking.'),
    new Gatherly_Event__c(Name = 'Prompt Engineering Workshop', Type_Name__c = 'Workshop/Seminar', Status__c = 'Published', Venue__c = v.get('Studio 9'),
        Start__c = anchor.addDays(15), End__c = anchor.addDays(15).addHours(4),
        Description__c = 'A hands-on, laptops-open workshop: structure prompts, evaluate outputs and build a small agent.'),
    new Gatherly_Event__c(Name = 'Women in AI Dinner', Type_Name__c = 'Dinner', Status__c = 'Draft', Venue__c = v.get('Chef\'s Table'),
        Start__c = anchor.addDays(25), End__c = anchor.addDays(25).addHours(3),
        Description__c = 'Dinner and conversation with women leading AI teams. (Draft: publish it to see the invite emails go out.)'),
    new Gatherly_Event__c(Name = 'AI Agents 101', Type_Name__c = 'AI', Status__c = 'Published', Venue__c = v.get('Studio 9'),
        Start__c = anchor.addDays(30), End__c = anchor.addDays(30).addHours(3),
        Description__c = 'Beginner-friendly seminar on how AI agents plan, use tools and fail.')
};
System.debug('Seeded venues and events');
