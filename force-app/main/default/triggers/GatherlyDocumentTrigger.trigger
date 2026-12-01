trigger GatherlyDocumentTrigger on ContentDocument(before delete, after delete) {
    if (Trigger.isBefore) {
        GatherlyFileLinkHandler.beforeDocumentDelete(Trigger.oldMap.keySet());
    } else {
        GatherlyFileLinkHandler.afterDocumentDelete();
    }
}
