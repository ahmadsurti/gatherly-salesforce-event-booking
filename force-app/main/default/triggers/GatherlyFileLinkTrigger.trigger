trigger GatherlyFileLinkTrigger on ContentDocumentLink(after insert, after delete) {
    if (Trigger.isInsert) {
        GatherlyFileLinkHandler.afterInsert(Trigger.new);
    } else {
        GatherlyFileLinkHandler.afterLinkDelete(Trigger.old);
    }
}
