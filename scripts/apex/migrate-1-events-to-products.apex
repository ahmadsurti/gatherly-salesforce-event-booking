// Iteration 2, step 3: copy Gatherly Events -> Products and Registrations -> Opportunities.
// Run once, BEFORE deploying the code that reads Product2 / Opportunity:
//   sf apex run -o practice -f scripts/apex/migrate-1-events-to-products.apex
// It runs in one transaction, so it either copies everything or nothing. The old records are left untouched.
// ponytail: created dates are not preserved (Opportunity.CreatedDate = today), see README / PR notes.

if ([SELECT COUNT() FROM Product2 WHERE Is_Event__c = TRUE AND Venue__c != NULL] > 0) {
    throw new IllegalArgumentException('Events already migrated - stop, this would duplicate them.');
}

// 0. products that existed before Gatherly are not events
List<Product2> other = [SELECT Id FROM Product2 WHERE Is_Event__c = TRUE];
for (Product2 p : other) {
    p.Is_Event__c = false;
}
update other;

// 1. the Standard Price Book must be active to hold prices
Pricebook2 std = [SELECT Id, IsActive FROM Pricebook2 WHERE IsStandard = TRUE LIMIT 1];
if (!std.IsActive) {
    std.IsActive = true;
    update std;
}

// 2. events -> products (+ a price book entry each)
List<Gatherly_Event__c> oldEvents = [
    SELECT Id, Name, OwnerId, Status__c, Type__c, Type_Name__c, Venue__c, Start__c, End__c, Description__c, Tagline__c,
        Image_URL__c, Image_URLs__c, Special_Requests__c, Reserved_VIP_Seats__c, Seats_Booked__c, VIP_Seats_Given__c,
        Pending_Requests__c, Pending_Request_Seats__c, Interested_Seats__c, Total_Demand__c
    FROM Gatherly_Event__c
    ORDER BY CreatedDate, Name
];
List<Product2> products = new List<Product2>();
for (Gatherly_Event__c e : oldEvents) {
    products.add(new Product2(
        Name = e.Name, IsActive = true, Is_Event__c = true, Status__c = e.Status__c, Type__c = e.Type__c, Type_Name__c = e.Type_Name__c,
        Venue__c = e.Venue__c, Start__c = e.Start__c, End__c = e.End__c,
        Description = e.Description__c == null ? null : e.Description__c.left(4000), Tagline__c = e.Tagline__c,
        Image_URL__c = e.Image_URL__c, Image_URLs__c = e.Image_URLs__c, Special_Requests__c = e.Special_Requests__c,
        Reserved_VIP_Seats__c = e.Reserved_VIP_Seats__c, Event_Owner__c = e.OwnerId, Ticket_Price__c = 0, VIP_Price__c = 0,
        Seats_Booked__c = e.Seats_Booked__c, VIP_Seats_Given__c = e.VIP_Seats_Given__c, Pending_Requests__c = e.Pending_Requests__c,
        Pending_Request_Seats__c = e.Pending_Request_Seats__c, Interested_Seats__c = e.Interested_Seats__c, Total_Demand__c = e.Total_Demand__c
    ));
}
insert products;
Map<Id, Id> newEvent = new Map<Id, Id>(); // old event -> product
Map<Id, Id> entryOf = new Map<Id, Id>(); // product -> price book entry
List<PricebookEntry> entries = new List<PricebookEntry>();
for (Integer i = 0; i < oldEvents.size(); i++) {
    newEvent.put(oldEvents[i].Id, products[i].Id);
    entries.add(new PricebookEntry(Pricebook2Id = std.Id, Product2Id = products[i].Id, UnitPrice = 0, IsActive = true));
}
insert entries;
for (PricebookEntry pe : entries) {
    entryOf.put(pe.Product2Id, pe.Id);
}
Map<Id, Gatherly_Event__c> oldById = new Map<Id, Gatherly_Event__c>(oldEvents);

// 3. registrations -> opportunities, oldest first so references stay in the same order
List<Registration__c> regs = [
    SELECT Id, Name, Event__c, Status__c, Seats__c, Seat_Labels__c, Guest_First_Name__c, Guest_Last_Name__c, Guest_Email__c,
        Guest_Phone__c, Guest_Company__c, Request_Note__c, Decided_By__c, Decided_On__c, Contact__c, Contact__r.AccountId, Lead__c
    FROM Registration__c
    ORDER BY CreatedDate, Name
];
List<Opportunity> opps = new List<Opportunity>();
for (Registration__c r : regs) {
    Gatherly_Event__c oe = oldById.get(r.Event__c);
    String who = (r.Guest_First_Name__c == null ? '' : r.Guest_First_Name__c + ' ') + r.Guest_Last_Name__c;
    opps.add(new Opportunity(
        Name = (who + ' - ' + oe.Name).left(120), StageName = r.Status__c, CloseDate = oe.Start__c.date(), Pricebook2Id = std.Id,
        OwnerId = oe.OwnerId, AccountId = r.Contact__r.AccountId, Event__c = newEvent.get(r.Event__c), Seats__c = r.Seats__c,
        Seat_Labels__c = r.Seat_Labels__c, Guest_First_Name__c = r.Guest_First_Name__c, Guest_Last_Name__c = r.Guest_Last_Name__c,
        Guest_Email__c = r.Guest_Email__c, Guest_Phone__c = r.Guest_Phone__c, Guest_Company__c = r.Guest_Company__c,
        Request_Note__c = r.Request_Note__c, Decided_By__c = r.Decided_By__c, Decided_On__c = r.Decided_On__c,
        Contact__c = r.Contact__c, Lead__c = r.Lead__c
    ));
}
insert opps;
Map<Id, Id> newOpp = new Map<Id, Id>(); // old registration -> opportunity
List<OpportunityLineItem> lines = new List<OpportunityLineItem>();
List<OpportunityContactRole> roles = new List<OpportunityContactRole>();
for (Integer i = 0; i < regs.size(); i++) {
    newOpp.put(regs[i].Id, opps[i].Id);
    lines.add(new OpportunityLineItem(
        OpportunityId = opps[i].Id, PricebookEntryId = entryOf.get(opps[i].Event__c), Quantity = regs[i].Seats__c, UnitPrice = 0
    ));
    if (regs[i].Contact__c != null) {
        roles.add(new OpportunityContactRole(OpportunityId = opps[i].Id, ContactId = regs[i].Contact__c, IsPrimary = true));
    }
}
insert lines;
insert roles;

// 4. booked seats follow their booking; the unique key moves to the new event Id
List<Booked_Seat__c> seats = [SELECT Id, Seat_Label__c, Registration__c, Registration__r.Event__c FROM Booked_Seat__c];
for (Booked_Seat__c s : seats) {
    Id ev = newEvent.get(s.Registration__r.Event__c);
    s.Opportunity__c = newOpp.get(s.Registration__c);
    s.Event__c = ev;
    s.Seat_Key__c = String.valueOf(ev) + '-' + s.Seat_Label__c;
}
update seats;

// 5. speakers, lead links
List<Event_Speaker__c> speakers = [SELECT Id, Event__c FROM Event_Speaker__c];
for (Event_Speaker__c sp : speakers) {
    sp.Event_Product__c = newEvent.get(sp.Event__c);
}
update speakers;
List<Lead> leads = [SELECT Id, Interested_Event__c, Gatherly_Invite_Event__c FROM Lead WHERE Interested_Event__c != NULL OR Gatherly_Invite_Event__c != NULL];
for (Lead l : leads) {
    l.Event_Interest__c = newEvent.get(l.Interested_Event__c);
    l.Invite_Product__c = newEvent.get(l.Gatherly_Invite_Event__c);
}
Database.DMLOptions opts = new Database.DMLOptions();
opts.duplicateRuleHeader.allowSave = true;
Database.update(leads, opts);

// 6. pictures: link the same Files to the new products (the public links are copied above)
List<ContentDocumentLink> links = new List<ContentDocumentLink>();
for (ContentDocumentLink l : [SELECT ContentDocumentId, LinkedEntityId FROM ContentDocumentLink WHERE LinkedEntityId IN :oldById.keySet()]) {
    links.add(new ContentDocumentLink(ContentDocumentId = l.ContentDocumentId, LinkedEntityId = newEvent.get(l.LinkedEntityId), ShareType = 'I'));
}
insert links;

System.debug('MIGRATED events=' + products.size() + ' bookings=' + opps.size() + ' seats=' + seats.size() + ' speakers=' + speakers.size() + ' leads=' + leads.size() + ' files=' + links.size());
