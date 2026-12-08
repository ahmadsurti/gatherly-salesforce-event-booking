// A File is attached to or removed from an event/speaker: refresh its public picture links. Logic: GatherlyFileLinkHandler.
trigger GatherlyFileLinkTrigger on ContentDocumentLink(after insert, after delete) {
    GatherlyFileLinkHandler.afterLinkChange(Trigger.isInsert ? Trigger.new : Trigger.old);
}
