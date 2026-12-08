// When two Leads are merged, keep the losing record's email and phone on the winner. Logic: GatherlyMergeHandler.
trigger GatherlyLeadMergeTrigger on Lead(after delete) {
    GatherlyMergeHandler.keepLosingValues(Trigger.old);
}
