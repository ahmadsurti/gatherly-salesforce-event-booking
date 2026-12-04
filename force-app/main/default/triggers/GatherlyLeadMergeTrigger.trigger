trigger GatherlyLeadMergeTrigger on Lead(after delete) {
    GatherlyMergeHandler.keepLosingValues(Trigger.old);
}
