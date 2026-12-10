// The booking trigger. In Gatherly an Opportunity is a booking, a VIP request, an approval or a waitlist place, and this trigger
// holds no booking rules (those are in GatherlyService, GatherlyCheckout and GatherlyWaitlist). It only does housekeeping:
//   before save    GatherlyTicket.stamp gives a Confirmed booking its ticket token and QR code; GatherlyMine.stamp gives every
//                  booking its My events secret. They run before save so the values are part of the same save, and so the
//                  record-triggered email flows (which run after save) can already use them.
//   before delete  the booking's Booked_Seat__c rows are deleted, so a deleted booking frees its seats.
//   after any DML  GatherlyRollup.recalc refreshes the seat counts of the event (Seats_Booked__c, Seats_Held__c and so on), which
//                  the formula Public_Seats_Left__c, the site, the vessel and the dashboard read.
trigger GatherlyOpportunityTrigger on Opportunity(before insert, before update, before delete, after insert, after update, after delete, after undelete) {
    if (Trigger.isBefore) {
        if (Trigger.isDelete) {
            // a deleted booking frees its seats (the old Registration did this through master-detail)
            delete as system [SELECT Id FROM Booked_Seat__c WHERE Opportunity__c IN :Trigger.oldMap.keySet() WITH SYSTEM_MODE];
        } else {
            GatherlyTicket.stamp(Trigger.new); // a confirmed booking gets its ticket token and QR picture
            GatherlyMine.stamp(Trigger.new); // every booking gets the secret that lists it under My events on the guest's device
        }
        return;
    }
    // after insert, update, delete or undelete: recount every event touched, using the old and the new event when a booking moves
    Set<Id> eventIds = new Set<Id>();
    for (Opportunity o : Trigger.isDelete ? Trigger.old : Trigger.new) {
        eventIds.add(o.Event__c);
    }
    if (Trigger.isUpdate) {
        for (Opportunity o : Trigger.old) {
            eventIds.add(o.Event__c); // an opportunity moved to another event
        }
    }
    GatherlyRollup.recalc(eventIds);
}
