/**
 * Product cannot roll up from Opportunity the way the old Event could from Registration, so this keeps the
 * seat counts on each event in step with its bookings. Called from GatherlyOpportunityTrigger after every Opportunity save or delete.
 *   Seats_Booked__c = Confirmed (paid) public seats   VIP_Seats_Given__c = Confirmed VIP seats
 *   Seats_Held__c / VIP_Seats_Held__c = seats held for Pending Payment bookings
 *   Pending_Requests__c / _Seats = Requested   Interested_Seats__c = Interested + Rejected seats
 *   Total_Demand__c = every seat anyone asked for (lapsed bookings excluded)
 * Formula fields on the event are built on these numbers: Public_Seats_Left__c = Public_Capacity__c - Seats_Booked__c - Seats_Held__c,
 * and Overflow_Demand__c = the part of Total_Demand__c above Capacity__c. VIP counts are kept apart because VIP seats sit on top of the venue
 * capacity and must not reduce Public_Seats_Left__c.
 * The real seat availability check does not use these counts: it reads the Booked_Seat__c rows (GatherlyService.takenSeats).
 * The counts decide what a guest is offered (book, request, waitlist) and what the site, the vessel and the dashboard show.
 */
public without sharing class GatherlyRollup {
    /**
     * Recounts these events from scratch (not +1 / -1), so the result is always right and calling it twice does no harm.
     * The trigger passes both the old and the new event when a booking moves between events.
     */
    public static void recalc(Set<Id> eventIds) {
        // an Opportunity without an event (not a Gatherly booking) contributes a null Id
        eventIds.remove(null);
        if (eventIds.isEmpty()) {
            return;
        }
        // "fresh" holds each event with every counter reset to 0; the loop below adds up the bookings
        Map<Id, Product2> fresh = new Map<Id, Product2>();
        for (Id id : eventIds) {
            fresh.put(id, new Product2(
                Id = id, Seats_Booked__c = 0, VIP_Seats_Given__c = 0, Seats_Held__c = 0, VIP_Seats_Held__c = 0, Pending_Requests__c = 0,
                Pending_Request_Seats__c = 0, Interested_Seats__c = 0, Total_Demand__c = 0
            ));
        }
        // summed in code: an event has at most a few hundred bookings, and this avoids aggregate-query quirks
        for (Opportunity o : [SELECT Event__c, StageName, Seats__c, Is_VIP__c FROM Opportunity WHERE Event__c IN :eventIds WITH SYSTEM_MODE]) {
            Product2 p = fresh.get(o.Event__c);
            Decimal seats = o.Seats__c == null ? 0 : o.Seats__c;
            if (o.StageName == 'Expired') {
                continue; // a lapsed hold or approval is no longer demand
            }
            p.Total_Demand__c += seats;
            if (o.StageName == 'Confirmed') {
                if (o.Is_VIP__c) {
                    p.VIP_Seats_Given__c += seats;
                } else {
                    p.Seats_Booked__c += seats;
                }
            } else if (o.StageName == 'Pending Payment') {
                if (o.Is_VIP__c) {
                    p.VIP_Seats_Held__c += seats;
                } else {
                    p.Seats_Held__c += seats;
                }
            } else if (o.StageName == 'Requested') {
                p.Pending_Requests__c += 1;
                p.Pending_Request_Seats__c += seats;
            } else if (o.StageName == 'Interested' || o.StageName == 'Rejected') {
                p.Interested_Seats__c += seats;
            }
        }
        // only write events whose numbers actually changed (each Product2 update runs the product trigger again)
        List<Product2> changed = new List<Product2>();
        for (Product2 old : [
            SELECT Id, Seats_Booked__c, VIP_Seats_Given__c, Seats_Held__c, VIP_Seats_Held__c, Pending_Requests__c, Pending_Request_Seats__c, Interested_Seats__c, Total_Demand__c
            FROM Product2 WHERE Id IN :eventIds WITH SYSTEM_MODE
        ]) {
            Product2 p = fresh.get(old.Id);
            if (
                old.Seats_Booked__c != p.Seats_Booked__c || old.VIP_Seats_Given__c != p.VIP_Seats_Given__c || old.Seats_Held__c != p.Seats_Held__c ||
                old.VIP_Seats_Held__c != p.VIP_Seats_Held__c ||
                old.Pending_Requests__c != p.Pending_Requests__c || old.Pending_Request_Seats__c != p.Pending_Request_Seats__c ||
                old.Interested_Seats__c != p.Interested_Seats__c || old.Total_Demand__c != p.Total_Demand__c
            ) {
                changed.add(p);
            }
        }
        update as system changed;
    }
}
