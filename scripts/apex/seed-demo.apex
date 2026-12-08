// Sample data for a fresh org: 10 published events across types, prices and cities (with the venues they need).
//   sf apex run -o practice -f scripts/apex/seed-demo.apex
// Safe to run twice: venues and types are reused by name, but events are added again, so run it once.
// Set dryRun = true to try it: everything is rolled back at the end.
Boolean dryRun = false;
Savepoint sp = Database.setSavepoint();
GatherlyEventTriggerHandler.requireImage = false; // sample events have no picture; real users must upload one before publishing

// ---- types: the new "Community" type is for local, neighbourhood events
Map<String, Gatherly_Type__c> types = new Map<String, Gatherly_Type__c>();
for (Gatherly_Type__c t : [SELECT Id, Name FROM Gatherly_Type__c]) {
    types.put(t.Name, t);
}
if (!types.containsKey('Community')) {
    Gatherly_Type__c c = new Gatherly_Type__c(Name = 'Community', Catchphrase__c = 'Meet. Neighbour. Belong.', Line_Color__c = 'Ice');
    insert c;
    types.put('Community', c);
}

// ---- venues: name, city, address, rows, seats per row (new ones only)
Map<String, Venue__c> venues = new Map<String, Venue__c>();
for (Venue__c v : [SELECT Id, Name FROM Venue__c]) {
    venues.put(v.Name, v);
}
List<Venue__c> newVenues = new List<Venue__c>();
for (Venue__c v : new List<Venue__c>{
    new Venue__c(Name = 'Charcoal & Chai Studio', City__c = 'Ahmedabad', Address__c = 'Law Garden Road', Rows__c = 4, Seats_Per_Row__c = 8),
    new Venue__c(Name = 'Lamplight Cafe', City__c = 'Bengaluru', Address__c = 'Indiranagar, 12th Main', Rows__c = 4, Seats_Per_Row__c = 6),
    new Venue__c(Name = 'The Rooftop Commons', City__c = 'Pune', Address__c = 'Baner Road', Rows__c = 6, Seats_Per_Row__c = 10),
    new Venue__c(Name = 'Backwater Barn', City__c = 'Kochi', Address__c = 'Fort Kochi Waterfront', Rows__c = 4, Seats_Per_Row__c = 10)
}) {
    if (!venues.containsKey(v.Name)) {
        newVenues.add(v);
    }
}
insert newVenues;
for (Venue__c v : newVenues) {
    venues.put(v.Name, v);
}

// ---- events: name, type, venue, days from today, hour (IST, 24h), hours long, ticket price, VIP price, VIP seats, tagline, description
List<List<Object>> plan = new List<List<Object>>{
    new List<Object>{ 'Sunday Sketch Social', 'Creative', 'Charcoal & Chai Studio', 5, 16, 3, 350, 0, 0, 'Pencils, chai, no talent required',
        'A relaxed afternoon of drawing together. Paper, charcoal and chai are provided, and a local illustrator shows two warm-up exercises. Beginners are the point.' },
    new List<Object>{ 'Founders\' Chai Circle', 'Meetup', 'The Rooftop Commons', 9, 18, 2, 0, 0, 0, 'Ten founders, one honest hour',
        'A small, free circle for early founders to share what is stuck and what is working. No pitching, no slides, just good conversation over chai.' },
    new List<Object>{ 'Lamplight Cafe Grand Opening', 'Community', 'Lamplight Cafe', 11, 17, 3, 0, 0, 0, 'Come for the coffee, stay for the neighbours',
        'Our neighbourhood cafe opens its doors. Free first cup for everyone who books a seat, live acoustic set at seven, and the founders will be pouring.' },
    new List<Object>{ 'Open Mic and Filter Coffee', 'Community', 'Backwater Barn', 14, 19, 3, 150, 0, 0, 'Poems, songs, stand-up, or just listen',
        'Five minutes on stage for anyone who wants it, and a warm seat for anyone who does not. Filter coffee and banana chips at the break.' },
    new List<Object>{ 'Supper Club: Coastal Kitchen', 'Dinner', 'Chef\'s Table', 12, 20, 3, 2200, 4000, 4, 'Seven courses, one long table',
        'A seven-course coastal menu cooked in front of you by a guest chef. Four front-of-table seats can be requested as VIP.' },
    new List<Object>{ 'Pitch and Pakoda Night', 'Pitch Night', 'Pitch Pavilion', 16, 18, 3, 499, 0, 0, 'Six founders, five minutes each',
        'Six early-stage founders pitch a room of operators and angels while the pakodas keep coming. Questions are allowed, mercy is not.' },
    new List<Object>{ 'Prompting for Product Teams', 'Workshop/Seminar', 'Studio 9', 19, 10, 4, 1200, 0, 0, 'Laptops open, hands dirty',
        'A hands-on workshop for PMs and designers: write prompts that hold up, test them against real cases and leave with a working template.' },
    new List<Object>{ 'New Year\'s Eve Gala by the Sea', 'Gala', 'Garden Terrace', 24, 21, 5, 6000, 12000, 4, 'Dress up, count down, dance',
        'Dinner, a live band and fireworks over the water to see the year out. Four terrace-edge seats can be requested as VIP.' },
    new List<Object>{ 'Ship in 24: Weekend Hack', 'Hackathon', 'Commons Hall', 40, 10, 24, 199, 0, 0, 'Teams of four, one brief, one night',
        'Form a team on the spot, take a real-world brief and ship a working demo by morning. Mentors and midnight snacks on the floor.' },
    new List<Object>{ 'Indie Founders Summit', 'Conference', 'Innovation Dome', 33, 9, 9, 3500, 8000, 8, 'Build small, last long',
        'A full day for bootstrapped and indie founders: keynotes, honest revenue talks and a closing fireside. Eight front-row seats can be requested as VIP.' }
};

Datetime today = Datetime.newInstanceGmt(Date.today(), Time.newInstance(0, 0, 0, 0));
List<Product2> events = new List<Product2>();
for (List<Object> p : plan) {
    Datetime start = today.addDays((Integer) p[3]).addMinutes((Integer) p[4] * 60 - 330); // IST hour -> GMT
    Integer vipSeats = (Integer) p[8];
    events.add(new Product2(
        Name = (String) p[0], Is_Event__c = true, IsActive = true, Status__c = 'Published',
        Type__c = types.get((String) p[1]).Id, Venue__c = venues.get((String) p[2]).Id,
        Start__c = start, End__c = start.addHours((Integer) p[5]),
        Ticket_Price__c = (Integer) p[6], VIP_Price__c = (Integer) p[7],
        Special_Requests__c = vipSeats > 0, Reserved_VIP_Seats__c = vipSeats,
        Tagline__c = (String) p[9], Description = (String) p[10]));
}
insert events;

System.debug('Seeded ' + events.size() + ' events');
if (dryRun) {
    Database.rollback(sp);
    System.debug('Dry run: rolled back.');
}
