trigger GatherlyAccountMergeTrigger on Account(after delete) {
    GatherlyMergeHandler.keepLosingValues(Trigger.old);
}
