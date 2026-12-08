// A File is deleted: remember which events/speakers it was on, then refresh their picture links. Logic: GatherlyFileLinkHandler.
trigger GatherlyDocumentTrigger on ContentDocument(before delete, after delete) {
    if (Trigger.isBefore) {
        GatherlyFileLinkHandler.beforeDocumentDelete(Trigger.oldMap.keySet());
    } else {
        GatherlyFileLinkHandler.afterDocumentDelete();
    }
}
