// Events are Products with Is_Event__c ticked. Only those go to GatherlyEventTriggerHandler (picture check, venue overlap and freeze
// rules, price book entry, invites to interested leads).
trigger GatherlyProductTrigger on Product2(before insert, before update, after insert, after update) {
    List<Product2> events = new List<Product2>();
    for (Product2 p : Trigger.new) {
        if (p.Is_Event__c == true) {
            events.add(p);
        }
    }
    if (events.isEmpty()) {
        return;
    }
    if (Trigger.isBefore) {
        GatherlyEventTriggerHandler.beforeSave(events, Trigger.oldMap);
    } else {
        GatherlyEventTriggerHandler.afterSave(events, Trigger.oldMap);
    }
}
