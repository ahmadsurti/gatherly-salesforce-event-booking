/**
 * Product cannot roll up from Opportunity the way the old Event could from Registration, so this keeps the
 * seat counts on each event in step with its bookings. Called from the Opportunity trigger.
 *   Seats_Booked__c = Confirmed seats          VIP_Seats_Given__c = Approved seats
 *   Pending_Requests__c / _Seats = Requested   Interested_Seats__c = Interested + Rejected seats
 *   Total_Demand__c = every seat anyone asked for
 */
public without sharing class GatherlyRollup {
    public static void recalc(Set<Id> eventIds) {
        eventIds.remove(null);
        if (eventIds.isEmpty()) {
            return;
        }
        Map<Id, Product2> fresh = new Map<Id, Product2>();
        for (Id id : eventIds) {
            fresh.put(id, new Product2(
                Id = id, Seats_Booked__c = 0, VIP_Seats_Given__c = 0, Pending_Requests__c = 0, Pending_Request_Seats__c = 0,
                Interested_Seats__c = 0, Total_Demand__c = 0
            ));
        }
        // summed in code: an event has at most a few hundred bookings, and this avoids aggregate-query quirks
        for (Opportunity o : [SELECT Event__c, StageName, Seats__c FROM Opportunity WHERE Event__c IN :eventIds WITH SYSTEM_MODE]) {
            Product2 p = fresh.get(o.Event__c);
            Decimal seats = o.Seats__c == null ? 0 : o.Seats__c;
            p.Total_Demand__c += seats;
            if (o.StageName == 'Confirmed') {
                p.Seats_Booked__c += seats;
            } else if (o.StageName == 'Approved') {
                p.VIP_Seats_Given__c += seats;
            } else if (o.StageName == 'Requested') {
                p.Pending_Requests__c += 1;
                p.Pending_Request_Seats__c += seats;
            } else if (o.StageName == 'Interested' || o.StageName == 'Rejected') {
                p.Interested_Seats__c += seats;
            }
        }
        // only write events whose numbers actually changed
        List<Product2> changed = new List<Product2>();
        for (Product2 old : [
            SELECT Id, Seats_Booked__c, VIP_Seats_Given__c, Pending_Requests__c, Pending_Request_Seats__c, Interested_Seats__c, Total_Demand__c
            FROM Product2 WHERE Id IN :eventIds WITH SYSTEM_MODE
        ]) {
            Product2 p = fresh.get(old.Id);
            if (
                old.Seats_Booked__c != p.Seats_Booked__c || old.VIP_Seats_Given__c != p.VIP_Seats_Given__c ||
                old.Pending_Requests__c != p.Pending_Requests__c || old.Pending_Request_Seats__c != p.Pending_Request_Seats__c ||
                old.Interested_Seats__c != p.Interested_Seats__c || old.Total_Demand__c != p.Total_Demand__c
            ) {
                changed.add(p);
            }
        }
        update as system changed;
    }
}
