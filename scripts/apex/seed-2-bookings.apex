// Gatherly sample data, step 2: bookings, VIP requests and interested lists for ONE event.
// Set EVENT_NAME / BOOKINGS / SEATS_EACH / INTERESTED / VIP_REQUESTS below, then run:
// sf apex run --file scripts/apex/seed-2-bookings.apex --target-org practice
// (one event per run keeps each run inside Apex limits)
String EVENT_NAME = 'AI Product Teardown Night';
Integer START = 0;          // guest number to start from (lets you split big events over runs)
Integer BOOKINGS = 12;       // confirmed bookings
Integer SEATS_EACH = 5;      // seats per booking
List<Integer> INTERESTED = new List<Integer>{ 4, 5, 3, 6, 4, 5, 4, 4 }; // seats wanted per interested guest
List<Integer> VIP_REQUESTS = new List<Integer>(); // seats per VIP request (special-request events only)
Boolean APPROVE = false;     // approve every pending request right away (uses up the reserved VIP seats)

String tag = EVENT_NAME.replaceAll('[^A-Za-z]', '').left(10).toLowerCase();

GatherlyService.Guest makeGuest(Integer i, String kind, String tag) {
    List<String> FIRST = new List<String>{ 'Aarav', 'Diya', 'Kabir', 'Meera', 'Rohan', 'Isha', 'Vivaan', 'Anaya', 'Arjun', 'Sara', 'Neel', 'Tara', 'Yash', 'Riya', 'Dev', 'Kiara', 'Ishaan', 'Myra', 'Aditya', 'Zoya' };
    List<String> LAST = new List<String>{ 'Shah', 'Patel', 'Mehta', 'Iyer', 'Reddy', 'Kapoor', 'Nair', 'Desai', 'Joshi', 'Rao' };
    List<String> COMPANY = new List<String>{ 'Finch Labs', 'Orbit AI', 'Sutra Health', 'Kite Commerce', 'Nimbus Data', 'Banyan Capital' };
    GatherlyService.Guest g = new GatherlyService.Guest();
    g.firstName = FIRST[Math.mod(i, FIRST.size())];
    g.lastName = LAST[Math.mod(i * 7 + kind.length(), LAST.size())];
    g.email = (g.firstName + '.' + g.lastName + '.' + kind + i + '.' + tag + '@example.com').toLowerCase();
    g.phone = '+91 98' + String.valueOf(10000000 + i * 7919).left(8);
    g.company = COMPANY[Math.mod(i, COMPANY.size())];
    return g;
}

Gatherly_Event__c e = GatherlyService.getEvent([SELECT Id FROM Gatherly_Event__c WHERE Name = :EVENT_NAME LIMIT 1].Id);
Set<String> vip = new Set<String>(GatherlyService.vipSeats(e));
Set<String> taken = GatherlyService.takenSeats(e.Id);
List<String> free = new List<String>();
for (String s : GatherlyService.allSeats(e)) {
    if (!vip.contains(s) && !taken.contains(s)) {
        free.add(s);
    }
}
Integer cursor = 0;
for (Integer i = START; i < START + BOOKINGS && cursor < free.size(); i++) {
    List<String> seats = new List<String>();
    for (Integer k = 0; k < SEATS_EACH && cursor < free.size(); k++) {
        seats.add(free[cursor++]);
    }
    GatherlyService.bookSeats(e.Id, makeGuest(i, 'b', tag), seats);
}
for (Integer i = 0; i < VIP_REQUESTS.size(); i++) {
    GatherlyService.requestVip(e.Id, makeGuest(i, 'vip', tag), VIP_REQUESTS[i], 'Angel investor - would love to meet the speakers.');
}
if (APPROVE) {
    for (Registration__c r : [SELECT Id FROM Registration__c WHERE Event__c = :e.Id AND Status__c = 'Requested' ORDER BY CreatedDate]) {
        GatherlyService.approve(r.Id);
    }
}
for (Integer i = 0; i < INTERESTED.size(); i++) {
    GatherlyService.joinInterested(e.Id, makeGuest(i, 'int', tag), INTERESTED[i]);
}
System.debug('Seeded ' + EVENT_NAME + '; SOQL used ' + Limits.getQueries());
