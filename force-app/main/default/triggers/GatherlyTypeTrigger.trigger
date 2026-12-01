trigger GatherlyTypeTrigger on Gatherly_Type__c(before insert, before update) {
    GatherlyTypeHandler.beforeSave(Trigger.new, Trigger.oldMap);
}
