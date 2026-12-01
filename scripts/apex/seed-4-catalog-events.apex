// Gatherly sample data, step 4: the Event Type catalog + a spread of new events that cover every booking situation.
// Run: sf apex run --file scripts/apex/seed-4-catalog-events.apex --target-org practice
// Then fill bookings per event with scripts/apex/seed-5-run-bookings.ps1.
// Seeded events skip the "needs a picture" rule (real organizers can't): they show the per-type gradient instead.
GatherlyEventTriggerHandler.requireImage = false;
Datetime anchor = Datetime.newInstanceGmt(Date.today(), Time.newInstance(13, 0, 0, 0)); // 13:00 GMT = 18:30 IST

// ---- 1. the catalog: name, three-word catchphrase, line colour
List<List<String>> catalog = new List<List<String>>{
    new List<String>{ 'AI', 'Build. Ship. Learn.', 'Green' },
    new List<String>{ 'Dinner', 'Gather. Share. Connect.', 'Orange' },
    new List<String>{ 'Workshop/Seminar', 'Learn. Practice. Create.', 'Lime' },
    new List<String>{ 'Conference', 'Listen. Learn. Lead.', 'Green' },
    new List<String>{ 'Hackathon', 'Code. Compete. Ship.', 'Lime' },
    new List<String>{ 'Meetup', 'Show. Share. Grow.', 'Mint' },
    new List<String>{ 'Networking Mixer', 'Meet. Mingle. Match.', 'Ice' },
    new List<String>{ 'Panel Discussion', 'Ask. Debate. Decide.', 'Orange' },
    new List<String>{ 'Product Launch', 'Reveal. Demo. Celebrate.', 'Lime' },
    new List<String>{ 'Masterclass', 'Study. Master. Apply.', 'Green' },
    new List<String>{ 'Pitch Night', 'Pitch. Prove. Fund.', 'Orange' },
    new List<String>{ 'Career Fair', 'Meet. Hire. Grow.', 'Ice' },
    new List<String>{ 'Gala', 'Dress. Give. Celebrate.', 'Mint' }
};
Map<String, Gatherly_Type__c> types = new Map<String, Gatherly_Type__c>();
for (Gatherly_Type__c t : [SELECT Id, Name FROM Gatherly_Type__c]) {
    types.put(t.Name, t);
}
List<Gatherly_Type__c> upsertTypes = new List<Gatherly_Type__c>();
for (List<String> c : catalog) {
    Gatherly_Type__c t = types.containsKey(c[0]) ? types.get(c[0]) : new Gatherly_Type__c(Name = c[0]);
    t.Catchphrase__c = c[1];
    t.Line_Color__c = c[2];
    upsertTypes.add(t);
}
upsert upsertTypes;
for (Gatherly_Type__c t : upsertTypes) {
    types.put(t.Name, t);
}

// ---- 2. venues sized for the situation each event tests
List<Venue__c> venues = new List<Venue__c>{
    new Venue__c(Name = 'Innovation Dome', City__c = 'Hyderabad', Address__c = 'HITEC City, Phase 2', Rows__c = 12, Seats_Per_Row__c = 20),
    new Venue__c(Name = 'Commons Hall', City__c = 'Kolkata', Address__c = 'Park Street 18', Rows__c = 8, Seats_Per_Row__c = 12),
    new Venue__c(Name = 'Pitch Pavilion', City__c = 'Chennai', Address__c = 'Anna Salai 220', Rows__c = 6, Seats_Per_Row__c = 10),
    new Venue__c(Name = 'Garden Terrace', City__c = 'Goa', Address__c = 'Candolim Beach Road', Rows__c = 4, Seats_Per_Row__c = 6),
    new Venue__c(Name = 'The Studio Room', City__c = 'Delhi', Address__c = 'Hauz Khas Village', Rows__c = 2, Seats_Per_Row__c = 6),
    new Venue__c(Name = 'Harbor Ballroom', City__c = 'Mumbai', Address__c = 'Nariman Point', Rows__c = 10, Seats_Per_Row__c = 15)
};
insert venues;
Map<String, Id> v = new Map<String, Id>();
for (Venue__c x : venues) {
    v.put(x.Name, x.Id);
}
// existing venues from seed 1
for (Venue__c x : [SELECT Id, Name FROM Venue__c WHERE Name IN ('The Loft', 'Skyline Hall', 'Studio 9', 'Chef\'s Table')]) {
    v.put(x.Name, x.Id);
}

// ---- 3. events: name, type, venue, day offset, hours, status, VIP seats (0 = no special requests), tagline, description
List<List<Object>> plan = new List<List<Object>>{
    // plenty of seats, lots of speakers: the big conference card
    new List<Object>{ 'TechSummit 2026', 'Conference', 'Innovation Dome', 21, 8, 'Published', 0, 'The next frontier of collaboration',
        'Join industry leaders, innovators and creators for a full day of keynotes, hands-on sessions and meaningful networking.' },
    // nearly full: only a handful of public seats left
    new List<Object>{ '24-Hour Build Sprint', 'Hackathon', 'Commons Hall', 24, 6, 'Published', 0, 'Teams of four. One problem. One night.',
        'Form a team on the spot, pick a real-world brief and ship a working demo by sunrise. Mentors on the floor all night.' },
    // open, small
    new List<Object>{ 'Product Builders Meetup', 'Meetup', 'Skyline Hall', 18, 3, 'Published', 0, 'Five-minute demos, honest feedback',
        'Show what you shipped this month, get feedback from people who build for a living, and stay for the open mic.' },
    // FULL, special requests off: guests land on the interested list
    new List<Object>{ 'Startup Pitch Night', 'Pitch Night', 'Pitch Pavilion', 12, 3, 'Published', 0, 'Eight founders. Five minutes each.',
        'Early-stage founders pitch a room of operators and angels. Questions are allowed, mercy is not.' },
    // public seats full, VIP seats still free: guests can send a reserved-seat request
    new List<Object>{ 'Investor Networking Mixer', 'Networking Mixer', 'Garden Terrace', 14, 3, 'Published', 6, 'Sunset, small tables, the right people',
        'A relaxed evening that puts founders and investors at the same table. Six seats are held for invited guests.' },
    // public full AND all VIP seats given: guests land on the interested list again
    new List<Object>{ 'Design Leaders Panel', 'Panel Discussion', 'The Studio Room', 10, 2, 'Published', 4, 'Four leaders, one hard question',
        'Heads of design debate how product teams should decide what not to build. Audience questions close the evening.' },
    // open launch
    new List<Object>{ 'Lumen 2.0 Launch', 'Product Launch', 'Harbor Ballroom', 28, 3, 'Published', 0, 'See what we built, first',
        'The first public demo of Lumen 2.0, with the team that built it and a live walkthrough of what changed.' },
    // masterclass at an existing venue
    new List<Object>{ 'RAG Systems Masterclass', 'Masterclass', 'The Loft', 22, 5, 'Published', 0, 'From toy demo to production retrieval',
        'A full-afternoon masterclass on chunking, ranking, evaluation and the failure modes nobody mentions in tutorials.' },
    // career fair
    new List<Object>{ 'Campus Hiring Day', 'Career Fair', 'Studio 9', 40, 6, 'Published', 0, 'Twenty teams, real openings',
        'Meet hiring managers from twenty product teams. Bring a resume or just your portfolio link.' },
    // DRAFT with a type that has interested leads waiting: publish it to test the invite emails
    new List<Object>{ 'Annual Gatherly Gala', 'Gala', 'Harbor Ballroom', 45, 4, 'Draft', 0, 'An evening for the people who show up',
        'Our yearly dinner, awards and dancing. Black tie optional. (Draft: add a picture, then publish to send invites to the interested list.)' },
    // PAST
    new List<Object>{ 'Hackathon 2025 Finals', 'Hackathon', 'Commons Hall', -20, 6, 'Published', 0, 'Last year\'s winners, on stage',
        'Final demos from last year\'s Build Sprint, with the judges\' notes.' }
};
List<Gatherly_Event__c> events = new List<Gatherly_Event__c>();
for (List<Object> p : plan) {
    Integer vip = (Integer) p[6];
    Integer day = (Integer) p[3];
    Integer hours = (Integer) p[4];
    events.add(
        new Gatherly_Event__c(
            Name = (String) p[0],
            Type__c = types.get((String) p[1]).Id,
            Venue__c = v.get((String) p[2]),
            Start__c = anchor.addDays(day),
            End__c = anchor.addDays(day).addHours(hours),
            Status__c = (String) p[5],
            Special_Requests__c = vip > 0,
            Reserved_VIP_Seats__c = vip > 0 ? vip : null,
            Tagline__c = (String) p[7],
            Description__c = (String) p[8]
        )
    );
}
insert events;

// ---- 4. speakers (avatars are generated on the site)
Map<String, List<List<String>>> speakers = new Map<String, List<List<String>>>{
    'TechSummit 2026' => new List<List<String>>{
        new List<String>{ 'Sarah Chen', 'CEO, InnovateX' }, new List<String>{ 'David Kumar', 'CTO, TechNext' },
        new List<String>{ 'Emily Davis', 'Head of Product, Loom Labs' }, new List<String>{ 'Ravi Menon', 'VP Engineering, Orbit' }
    },
    '24-Hour Build Sprint' => new List<List<String>>{ new List<String>{ 'Tanvi Rao', 'Mentor, Finch Labs' }, new List<String>{ 'Omar Khan', 'Judge, Kite Commerce' } },
    'Product Builders Meetup' => new List<List<String>>{ new List<String>{ 'Neha Verma', 'Host, Product Guild' } },
    'Startup Pitch Night' => new List<List<String>>{
        new List<String>{ 'Aditi Bose', 'Partner, Seed Route' }, new List<String>{ 'Sameer Gill', 'Angel Investor' }, new List<String>{ 'Lakshmi Nair', 'COO, Banyan Capital' }
    },
    'Investor Networking Mixer' => new List<List<String>>{ new List<String>{ 'Farhan Ali', 'GP, Tidewater Capital' }, new List<String>{ 'Julia Park', 'Founder, Ledgerly' } },
    'Design Leaders Panel' => new List<List<String>>{
        new List<String>{ 'Mira Sen', 'Head of Design, Nimbus' }, new List<String>{ 'Karthik Raman', 'Design Director, Sutra' }, new List<String>{ 'Anya Fischer', 'VP Design, Kite' }
    },
    'Lumen 2.0 Launch' => new List<List<String>>{ new List<String>{ 'Ishita Rao', 'Co-founder, Lumen' }, new List<String>{ 'Dev Malhotra', 'Lead Engineer, Lumen' } },
    'RAG Systems Masterclass' => new List<List<String>>{ new List<String>{ 'Meera Iyer', 'Applied Scientist' } },
    'Campus Hiring Day' => new List<List<String>>{ new List<String>{ 'Rohit Jain', 'Talent Lead, Orbit AI' }, new List<String>{ 'Pooja Shah', 'People Ops, Sutra Health' } }
};
List<Event_Speaker__c> sp = new List<Event_Speaker__c>();
for (Gatherly_Event__c e : events) {
    if (speakers.containsKey(e.Name)) {
        for (List<String> p : speakers.get(e.Name)) {
            sp.add(new Event_Speaker__c(Event__c = e.Id, Name = p[0], Designation__c = p[1]));
        }
    }
}
insert sp;

// ---- 5. people already waiting for a Gala (so publishing the draft has someone to invite)
List<Lead> waiting = new List<Lead>();
for (Integer i = 0; i < 3; i++) {
    waiting.add(new Lead(FirstName = 'Gala' + i, LastName = 'Waiting', Company = 'Sample Co', Email = 'gala.waiting' + i + '@example.com', Interest_Type__c = 'Gala', LeadSource = 'Web'));
}
insert waiting;
System.debug('SEEDED types ' + upsertTypes.size() + ', venues ' + venues.size() + ', events ' + events.size() + ', speakers ' + sp.size());
