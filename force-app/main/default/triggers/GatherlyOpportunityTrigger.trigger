trigger GatherlyOpportunityTrigger on Opportunity(before delete, after insert, after update, after delete, after undelete) {
    if (Trigger.isBefore) {
        // a deleted booking frees its seats (the old Registration did this through master-detail)
        delete as system [SELECT Id FROM Booked_Seat__c WHERE Opportunity__c IN :Trigger.oldMap.keySet() WITH SYSTEM_MODE];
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
