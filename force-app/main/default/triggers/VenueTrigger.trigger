trigger VenueTrigger on Venue__c(before update) {
    GatherlyEventTriggerHandler.beforeVenueUpdate(Trigger.new, Trigger.oldMap);
}
