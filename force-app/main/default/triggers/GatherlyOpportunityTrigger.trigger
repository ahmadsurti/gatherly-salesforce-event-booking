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
