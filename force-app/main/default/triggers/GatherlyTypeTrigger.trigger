// Event Type rules (unique names, no rename while in use). Logic: GatherlyTypeHandler.
trigger GatherlyTypeTrigger on Gatherly_Type__c(before insert, before update) {
    GatherlyTypeHandler.beforeSave(Trigger.new, Trigger.oldMap);
}
