// Purpose: sample data for a fresh or practice org: 20 events with speakers, built so every booking case can be tried by hand.
// When to run: once, after the metadata is deployed and before demonstrating the site. Not for production.
// What it changes: inserts Venue__c, Gatherly_Type__c (only 'Community' if missing), Product2 (events) and Event_Speaker__c records.
//   It creates no bookings, leads or users. Inserting the events fires the normal event trigger (GatherlyEventTriggerHandler).
// What it needs: the metadata deployed, and these records already in the org because the script only looks them up and fails if one
//   is missing: the event types named in the plan below (Creative, Workshop/Seminar, Dinner, Meetup, Panel Discussion, Pitch Night,
//   Product Launch, Gala, Career Fair, Conference, Masterclass, Networking Mixer, Hackathon) and the venues Chef's Table, Skyline Hall,
//   Studio 9, Pitch Pavilion, Harbor Ballroom, Garden Terrace, Commons Hall, Innovation Dome, The Loft and The Studio Room.
//   (The script itself creates the type Community and six venues.)
//   sf apex run -o practice -f scripts/apex/seed-demo.apex
// Venues and types are reused by name, but events are added again, so run it once (clear events first to re-run).
// Set dryRun = true to try it: everything is rolled back at the end.
//
// What each event is for:
//   Tonight: Acoustic Jam ........... starts in 5 hours (shortest waitlist offer window)
//   Window Table Tasting ............ 2 seats: fill it with one booking, then join the waitlist
//   Reading Nook Book Club .......... 5 seats: "5 left, booking 2 or 3", then sell out
//   Supper Club, Gala, Summit,
//   Masterclass ..................... VIP seats (request, approve, pay)
//   Founders' Chai Circle ........... no speakers (card without a speaker row)
//   Pitch and Pakoda Night .......... six speakers (crowded speaker row)
//   Annual Gathering of ... ......... a very long name and tagline
//   Ideas in Motion (ended) ......... already over, booking must be closed
//   Coming Soon: Jazz on the Water .. Draft, must not show on the site
// Every event is paid. No pictures are set, so the site shows its own default card art; upload pictures under Files.
Boolean dryRun = false;
Savepoint sp = Database.setSavepoint(); // used by the dry run to undo everything
GatherlyEventTriggerHandler.requireImage = false; // normally a Published event must have a picture; the seed events have none, so skip that check for this run

// ---- step 1: types. Load the existing event types by name; add 'Community' (used by the Acoustic Jam) if it is missing.
Map<String, Gatherly_Type__c> types = new Map<String, Gatherly_Type__c>();
for (Gatherly_Type__c t : [SELECT Id, Name FROM Gatherly_Type__c]) {
    types.put(t.Name, t);
}
if (!types.containsKey('Community')) {
    Gatherly_Type__c c = new Gatherly_Type__c(Name = 'Community', Catchphrase__c = 'Meet. Neighbour. Belong.', Line_Color__c = 'Ice');
    insert c;
    types.put('Community', c);
}

// ---- step 2: venues: name, city, address, rows, seats per row (new ones only). Capacity is rows x seats per row; the small ones
//      (Window Table, Reading Nook) exist so the sold-out and waitlist cases are quick to reach.
Map<String, Venue__c> venues = new Map<String, Venue__c>();
for (Venue__c v : [SELECT Id, Name FROM Venue__c]) {
    venues.put(v.Name, v);
}
List<Venue__c> newVenues = new List<Venue__c>();
for (Venue__c v : new List<Venue__c>{
    new Venue__c(Name = 'Charcoal & Chai Studio', City__c = 'Ahmedabad', Address__c = 'Law Garden Road', Rows__c = 4, Seats_Per_Row__c = 8),
    new Venue__c(Name = 'Lamplight Cafe', City__c = 'Bengaluru', Address__c = 'Indiranagar, 12th Main', Rows__c = 4, Seats_Per_Row__c = 6),
    new Venue__c(Name = 'The Rooftop Commons', City__c = 'Pune', Address__c = 'Baner Road', Rows__c = 6, Seats_Per_Row__c = 10),
    new Venue__c(Name = 'Backwater Barn', City__c = 'Kochi', Address__c = 'Fort Kochi Waterfront', Rows__c = 4, Seats_Per_Row__c = 10),
    new Venue__c(Name = 'Window Table', City__c = 'Kochi', Address__c = 'Princess Street, Fort Kochi', Rows__c = 1, Seats_Per_Row__c = 2),
    new Venue__c(Name = 'Reading Nook', City__c = 'Jaipur', Address__c = 'C-Scheme, Ashok Marg', Rows__c = 1, Seats_Per_Row__c = 5)
}) {
    if (!venues.containsKey(v.Name)) {
        newVenues.add(v);
    }
}
insert newVenues;
for (Venue__c v : newVenues) {
    venues.put(v.Name, v);
}

// ---- step 3: the event plan (data only, nothing is saved here). One list per event: name, type, venue, days from today (-1000 = starts in 5 hours), hour (IST, 24h), hours long, ticket price,
//      VIP price, VIP approvals (1 = on, no seat limit), status, tagline, description, speakers ("Name|Designation;Name|Designation")
List<List<Object>> plan = new List<List<Object>>{
    new List<Object>{ 'Tonight: Acoustic Jam', 'Community', 'Backwater Barn', -1000, 0, 3, 100, 0, 0, 'Published', 'Bring a song, or just your ears',
        'An easy evening of live acoustic music. Two regulars open, then the floor is yours. Filter coffee at the break.',
        'Arjun Nair|Guitarist and singer;Lakshmi Menon|Vocalist' },
    new List<Object>{ 'Sketch Night with Meera', 'Creative', 'Charcoal & Chai Studio', 1, 18, 3, 350, 0, 0, 'Published', 'Pencils, chai, no talent required',
        'A relaxed evening of drawing together. Paper, charcoal and chai are provided, and Meera shows two warm-up exercises. Beginners are the point.',
        'Meera Joshi|Illustrator' },
    new List<Object>{ 'Latte Art Lab', 'Workshop/Seminar', 'Lamplight Cafe', 2, 17, 2, 600, 0, 0, 'Published', 'Pour a heart before the milk goes cold',
        'Two hours at the espresso machine learning to steam milk and pour a heart, a tulip and, if you are brave, a swan.',
        'Kabir Rao|Head barista, Lamplight' },
    new List<Object>{ 'Window Table Tasting', 'Dinner', 'Window Table', 4, 19, 2, 1500, 0, 0, 'Published', 'Two seats, five small plates',
        'The smallest dinner in Kochi: one table by the window, two seats, a five-plate tasting cooked in front of you.',
        'Anita D\'Souza|Chef-owner' },
    new List<Object>{ 'Reading Nook Book Club', 'Meetup', 'Reading Nook', 6, 11, 2, 250, 0, 0, 'Published', 'Five chairs, one book, no spoilers',
        'A tiny book club in a tiny room. This month: The Salt Road, with the author in the fifth chair.',
        'Farah Siddiqui|Author, The Salt Road' },
    new List<Object>{ 'Supper Club: Coastal Kitchen', 'Dinner', 'Chef\'s Table', 9, 19, 3, 2200, 4000, 1, 'Published', 'Seven courses, one long table',
        'A seven-course coastal menu cooked in front of you by a guest chef. Once it is full, extra guests can ask to join (VIP approval).',
        'Rohan Pillai|Guest chef;Sana Kapoor|Sommelier' },
    new List<Object>{ 'The AI Product Panel', 'Panel Discussion', 'Skyline Hall', 11, 18, 2, 300, 0, 0, 'Published', 'What shipped, what broke, what we would redo',
        'Four people who ship AI features for a living talk about what worked, what quietly died and what they would never do again.',
        'Isha Verma|Head of Product;Karthik Iyer|ML engineer;Neha Shah|Design lead;Dev Malhotra|Founder, Tessera' },
    new List<Object>{ 'Prompting for Product Teams', 'Workshop/Seminar', 'Studio 9', 13, 10, 4, 1200, 0, 0, 'Published', 'Laptops open, hands dirty',
        'A hands-on workshop for PMs and designers: write prompts that hold up, test them against real cases and leave with a working template.',
        'Isha Verma|Head of Product;Karthik Iyer|ML engineer;Neha Shah|Design lead' },
    new List<Object>{ 'Pitch and Pakoda Night', 'Pitch Night', 'Pitch Pavilion', 16, 18, 3, 499, 0, 0, 'Published', 'Six founders, five minutes each',
        'Six early-stage founders pitch a room of operators and angels while the pakodas keep coming. Questions are allowed, mercy is not.',
        'Ritu Bansal|Founder, Loomly;Sameer Khan|Founder, Paddle;Tara Nambiar|Angel investor;Vikram Rao|Operator, ex-Zoho;Pooja Desai|Founder, Kinfolk;Imran Sheikh|Partner, Seed Lane' },
    new List<Object>{ 'Founders\' Chai Circle', 'Meetup', 'The Rooftop Commons', 19, 18, 2, 99, 0, 0, 'Published', 'Ten founders, one honest hour',
        'A small circle for early founders to share what is stuck and what is working. No pitching, no slides, just good conversation over chai.', '' },
    new List<Object>{ 'Launch Party: Kettle One', 'Product Launch', 'Harbor Ballroom', 22, 19, 3, 750, 0, 0, 'Published', 'The first kettle that remembers your tea',
        'Meet Kettle One, the smart kettle that learns how you take your tea. Live demo, tasting bar and early-bird pricing for guests.',
        'Aditi Rao|Co-founder, Kettle;Manoj Pillai|Industrial designer' },
    new List<Object>{ 'New Year\'s Eve Gala by the Sea', 'Gala', 'Garden Terrace', 23, 21, 5, 6000, 12000, 1, 'Published', 'Dress up, count down, dance',
        'Dinner, a live band and fireworks over the water to see the year out. Once it is full, extra guests can ask to join (VIP approval).',
        'Zara Khan|Headline DJ' },
    new List<Object>{ 'Resume Clinic and Career Fair', 'Career Fair', 'Commons Hall', 27, 10, 6, 99, 0, 0, 'Published', 'Twenty hiring teams, one room',
        'Get your resume reviewed in ten minutes by someone who hires, then meet twenty teams that are looking.',
        'Nikhil Joshi|Talent lead, Zesty;Shreya Menon|Recruiter, Nimbus;Arvind Kulkarni|Hiring manager' },
    new List<Object>{ 'Indie Founders Summit', 'Conference', 'Innovation Dome', 30, 9, 9, 3500, 8000, 1, 'Published', 'Build small, last long',
        'A full day for bootstrapped and indie founders: keynotes, honest revenue talks and a closing fireside. Once it is full, extra guests can ask to join (VIP approval).',
        'Rahul Mehra|Founder, Bootstrapped;Divya Nair|Indie hacker;Samar Qureshi|Author, Small Bets;Pallavi Rao|Investor;Rohit Sinha|Founder, Plainbook' },
    new List<Object>{ 'Masterclass: Pricing Your Product', 'Masterclass', 'The Loft', 34, 18, 3, 1800, 3000, 1, 'Published', 'Stop guessing your price',
        'Three hours on how to price a product: anchors, tiers, discounts that do not hurt and the one number to track. Once it is full, extra guests can ask to join (VIP approval).',
        'Aarav Mehta|Pricing strategist' },
    new List<Object>{ 'Networking Mixer: Operators Only', 'Networking Mixer', 'The Studio Room', 38, 18, 2, 400, 0, 0, 'Published', 'Twelve operators, no sales pitches',
        'A small mixer for people who run things: ops leads, chiefs of staff, founders who still do their own books.',
        'Kavya Reddy|Chief of staff;Anil Gupta|COO, Fernlane' },
    new List<Object>{ 'Ship in 24: Weekend Hack', 'Hackathon', 'Commons Hall', 40, 10, 24, 199, 0, 0, 'Published', 'Teams of four, one brief, one night',
        'Form a team on the spot, take a real-world brief and ship a working demo by morning. Mentors and midnight snacks on the floor.',
        'Siddharth Rao|Mentor, ex-Razorpay;Meghna Iyer|Mentor, design' },
    new List<Object>{ 'The Annual Gathering of Independent Bookbinders, Letterpress Printers and Paper Makers', 'Creative', 'Skyline Hall', 45, 11, 4, 800, 0, 0, 'Published',
        'A long day for people who make books by hand, with ink under the nails and glue on the sleeves',
        'Stalls, demonstrations and a swap table for offcuts, type and tools. Bring something you made and something you want to learn.',
        'Leela Fernandes|Master bookbinder' },
    new List<Object>{ 'Ideas in Motion (ended)', 'Creative', 'The Loft', -4, 18, 2, 100, 0, 0, 'Published', 'This one is over',
        'An evening of short talks that has already happened. Booking should be closed.',
        'Mitali Shah|Host' },
    new List<Object>{ 'Coming Soon: Jazz on the Water', 'Creative', 'Garden Terrace', 50, 19, 3, 1000, 0, 0, 'Draft', 'Not announced yet',
        'A draft event. It should not appear on the site.',
        'Tomas Ferreira|Saxophonist' }
};

// ---- step 4: turn each plan row into a Product2 event. Start time = midnight GMT of the chosen day plus the IST hour (hour x 60 minutes, less
//      the 330 minute offset of India time); the "-1000" marker means five hours from now. Column 8 fills the VIP Approvals checkbox.
Datetime today = Datetime.newInstanceGmt(Date.today(), Time.newInstance(0, 0, 0, 0));
List<Product2> events = new List<Product2>();
for (List<Object> p : plan) {
    Integer day = (Integer) p[3];
    Datetime start = day == -1000 ? Datetime.now().addHours(5) : today.addDays(day).addMinutes((Integer) p[4] * 60 - 330); // IST hour -> GMT
        events.add(new Product2(
        Name = (String) p[0], Is_Event__c = true, IsActive = true, Status__c = (String) p[9],
        Type__c = types.get((String) p[1]).Id, Venue__c = venues.get((String) p[2]).Id,
        Start__c = start, End__c = start.addHours((Integer) p[5]),
        Ticket_Price__c = (Integer) p[6], VIP_Price__c = (Integer) p[7],
        Special_Requests__c = (Integer) p[8] > 0,
        Tagline__c = (String) p[10], Description = (String) p[11]));
}
insert events; // one insert, so the event trigger runs once for the whole batch

// ---- step 5: speakers. Parse each "Name|Designation;Name|Designation" string and attach the speakers to the event just inserted (same list position).

List<Event_Speaker__c> speakers = new List<Event_Speaker__c>();
for (Integer i = 0; i < plan.size(); i++) {
    String list1 = (String) plan[i][12];
    if (String.isBlank(list1)) {
        continue;
    }
    for (String s : list1.split(';')) {
        String[] parts = s.split('\\|');
        speakers.add(new Event_Speaker__c(Name = parts[0], Designation__c = parts[1], Event_Product__c = events[i].Id));
    }
}
insert speakers;

// ---- step 6: report, and undo everything when dryRun is true.

System.debug('Seeded ' + events.size() + ' events and ' + speakers.size() + ' speakers');
if (dryRun) {
    Database.rollback(sp);
    System.debug('Dry run: rolled back.');
}
