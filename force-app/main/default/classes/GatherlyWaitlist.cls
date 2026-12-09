/**
 * The waitlist. A full event keeps taking names: a guest who joins is a booking in stage Interested, and the order of the list
 * is the order they joined. Whenever seats free up (a payment fails, a hold or an approval lapses, the organizer adds room) the
 * next people in line are emailed a pay link, and the first to pay gets the seat. That is the whole cycle:
 *
 *   Interested --offer--> Approved (Waitlist_Offer__c, with a pay link)  --pays--> Confirmed
 *                              |  link runs out      -> Expired
 *                              |  seat taken first   -> back to Interested, same place in line (see GatherlyCheckout.startVipPayment)
 *
 * It is a "wave": a few more people are offered than there are seats (WAVE), because the first to pay wins and some will not.
 * Only ordinary seats are offered from the list. Once an event is full, extra seats (VIP approvals) are the Approver's to give, not the waitlist's.
 * The offer email is sent by the "Waitlist offer" flow when the stage changes.
 */
public without sharing class GatherlyWaitlist {
    @TestVisible
    private static final Integer WAVE = 2; // people offered per free seat
    private static final Integer MAX_EVENTS_PER_RUN = 50;

    /** Offer freed seats of these events (all events that have a waitlist when null). Safe to run as often as you like. */
    public static void offer(Set<Id> eventIds) {
        Datetime now = System.now();
        if (eventIds == null) {
            eventIds = new Set<Id>();
            for (AggregateResult r : [SELECT Event__c e FROM Opportunity WHERE StageName = 'Interested' AND Event__c != NULL WITH SYSTEM_MODE GROUP BY Event__c LIMIT :MAX_EVENTS_PER_RUN]) {
                eventIds.add((Id) r.get('e'));
            }
        }
        for (Id eventId : eventIds) {
            Product2 e = GatherlyService.lockEvent(eventId); // fresh seat numbers, and no one books while we count
            if (e.Status__c != 'Published' || e.Start__c <= now) {
                continue;
            }
            offerFor(e, now);
        }
    }

    private static void offerFor(Product2 e, Datetime now) {
        Integer free = e.Public_Seats_Left__c.intValue(); // a full event offers nothing: extra seats are the Approver's to give, not the waitlist's
        if (free <= 0) {
            return;
        }
        // people who already hold a live waitlist pay link: they may still pay, so they count against the wave
        Integer outstanding = 0;
        for (Opportunity o : [
            SELECT Seats__c
            FROM Opportunity
            WHERE Event__c = :e.Id AND StageName = 'Approved' AND Waitlist_Offer__c = TRUE AND Approval_Expires__c > :now
            WITH SYSTEM_MODE
        ]) {
            outstanding += o.Seats__c.intValue();
        }
        Integer room = free * WAVE - outstanding;
        if (room <= 0) {
            return;
        }
        List<Opportunity> offers = new List<Opportunity>();
        for (Opportunity w : [
            SELECT Id, Seats__c
            FROM Opportunity
            WHERE Event__c = :e.Id AND StageName = 'Interested'
            WITH SYSTEM_MODE
            ORDER BY CreatedDate ASC, Id ASC
        ]) {
            Integer wants = w.Seats__c.intValue();
            if (room <= 0) {
                break;
            }
            if (wants > free) {
                continue; // cannot be given what they asked for: they keep their place in line
            }
            offers.add(
                new Opportunity(
                    Id = w.Id, StageName = 'Approved', Waitlist_Offer__c = true, Is_VIP__c = false,
                    Pay_Token__c = GatherlyPayments.token(), Approval_Expires__c = GatherlyPayments.offerExpiry(e.Start__c)
                )
            );
            room -= wants;
        }
        if (!offers.isEmpty()) {
            update as system offers; // the "Waitlist offer" flow emails each pay link
        }
    }
}
