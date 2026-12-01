trigger GatherlyEventTrigger on Gatherly_Event__c(before insert, before update, after insert, after update) {
    if (Trigger.isBefore) {
        GatherlyEventTriggerHandler.beforeSave(Trigger.new, Trigger.oldMap);
    } else {
        GatherlyEventTriggerHandler.afterSave(Trigger.new, Trigger.oldMap);
    }
}
