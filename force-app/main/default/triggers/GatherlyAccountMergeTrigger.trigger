// When two Accounts are merged, keep the losing record's name and phone on the winner. Logic: GatherlyMergeHandler.
trigger GatherlyAccountMergeTrigger on Account(after delete) {
    GatherlyMergeHandler.keepLosingValues(Trigger.old);
}
