// Support cases: before a case is saved, GatherlyCases fills in its contact, booking, event, region, topic and priority.
// The queue is then chosen by the Case assignment rule "Gatherly Case Routing" (Setup > Case Assignment Rules).
// After it is saved, GatherlyOmni asks Omni-Channel to find an available agent with the right skills.
trigger GatherlyCaseTrigger on Case(before insert, after insert) {
    if (Trigger.isBefore) {
        GatherlyCases.beforeInsert(Trigger.new);
    } else {
        GatherlyOmni.route(Trigger.new);
    }
}
