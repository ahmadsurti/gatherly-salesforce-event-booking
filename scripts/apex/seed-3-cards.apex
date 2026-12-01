// Card content for the seeded events: tagline + speakers (photos come from generated avatars on the site).
// Pictures are uploaded as Files on each event (Files related list); a public link is made automatically.
Map<String, String> taglines = new Map<String, String>{
    'AI Product Teardown Night' => 'Seven real AI products, taken apart live',
    'GenAI Builders Meetup' => 'Demos from teams shipping LLM features',
    'Founders\' Dinner: Bootstrapped to Series A' => 'One long table, honest numbers',
    'Prompt Engineering Workshop' => 'Hands-on, laptop open, from first prompt to eval'
};
Map<String, List<List<String>>> speakers = new Map<String, List<List<String>>>{
    'AI Product Teardown Night' => new List<List<String>>{
        new List<String>{ 'Sarah Chen', 'CEO, InnovateX' },
        new List<String>{ 'David Kumar', 'CTO, TechNext' },
        new List<String>{ 'Emily Davis', 'Head of Product, Loom Labs' }
    },
    'GenAI Builders Meetup' => new List<List<String>>{
        new List<String>{ 'Priya Nair', 'ML Lead, Skyline AI' },
        new List<String>{ 'Arjun Mehta', 'Founder, Promptly' }
    },
    'Founders\' Dinner: Bootstrapped to Series A' => new List<List<String>>{
        new List<String>{ 'Rhea Kapoor', 'Co-founder, Ledgerly' },
        new List<String>{ 'Karan Shah', 'Partner, Seed Route' }
    },
    'Prompt Engineering Workshop' => new List<List<String>>{ new List<String>{ 'Meera Iyer', 'Applied Scientist' } }
};
List<Gatherly_Event__c> evs = [SELECT Id, Name FROM Gatherly_Event__c WHERE Name IN :taglines.keySet()];
List<Event_Speaker__c> toAdd = new List<Event_Speaker__c>();
for (Gatherly_Event__c e : evs) {
    e.Tagline__c = taglines.get(e.Name);
    for (List<String> p : speakers.get(e.Name)) {
        toAdd.add(new Event_Speaker__c(Event__c = e.Id, Name = p[0], Designation__c = p[1]));
    }
}
update evs;
insert toAdd;
System.debug('events ' + evs.size() + ', speakers ' + toAdd.size());
