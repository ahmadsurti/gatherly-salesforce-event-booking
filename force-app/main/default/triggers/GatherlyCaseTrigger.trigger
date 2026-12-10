// Support cases: before a case is saved, GatherlyCases fills in its contact, booking, event, region, topic and priority.
// The queue is then chosen by the Case assignment rule "Gatherly Case Routing" (Setup > Case Assignment Rules).
trigger GatherlyCaseTrigger on Case(before insert) {
    GatherlyCases.beforeInsert(Trigger.new);
}
