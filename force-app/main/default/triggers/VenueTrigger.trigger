// A venue's seat layout is locked once any of its events has bookings. Logic: GatherlyEventTriggerHandler.beforeVenueUpdate.
trigger VenueTrigger on Venue__c(before update) {
    GatherlyEventTriggerHandler.beforeVenueUpdate(Trigger.new, Trigger.oldMap);
}
