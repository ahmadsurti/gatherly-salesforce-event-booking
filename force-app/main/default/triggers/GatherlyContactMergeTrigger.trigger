trigger GatherlyContactMergeTrigger on Contact(after delete) {
    GatherlyMergeHandler.keepLosingValues(Trigger.old);
}
