// When two Contacts are merged, keep the losing record's email and phone on the winner. Logic: GatherlyMergeHandler.
trigger GatherlyContactMergeTrigger on Contact(after delete) {
    GatherlyMergeHandler.keepLosingValues(Trigger.old);
}
