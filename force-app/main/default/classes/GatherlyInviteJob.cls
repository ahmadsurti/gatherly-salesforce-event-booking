/**
 * When an event is published, finds open Leads interested in the same event type and stamps
 * Lead.Invite_Product__c. The "Gatherly - Send Event Invite" flow emails them from there
 * (flow email alerts have a much higher daily limit than Apex email in this org).
 *
 * Gatherly keeps one lead per person per event, so a person can have several leads of one type; they still
 * get a single invite (the newest lead is stamped).
 *
 * A lead counts as interested in a type if they joined the interested list / were rejected for an
 * event of that type, or a sales rep set Gatherly Interest on them.
 *
 * Who calls it: GatherlyEventTriggerHandler.afterSave queues it (System.enqueueJob) when an event becomes Published. The flow
 * Gatherly_Event_Invite_Email fires when Lead.Invite_Product__c changes and sends the email.
 */
public without sharing class GatherlyInviteJob implements Queueable {
    private final Set<Id> eventIds;

    public GatherlyInviteJob(Set<Id> eventIds) {
        this.eventIds = eventIds;
    }

    public void execute(QueueableContext ctx) {
        List<Lead> updates = new List<Lead>();
        Set<String> invited = new Set<String>(); // one invite per person, even if they have several event leads
        for (Product2 e : [SELECT Id, Type_Name__c FROM Product2 WHERE Id IN :eventIds WITH SYSTEM_MODE]) {
            Set<Id> leadIds = new Set<Id>();
            for (Opportunity r : [
                SELECT Lead__c
                FROM Opportunity
                WHERE Lead__c != NULL AND Event__r.Type_Name__c = :e.Type_Name__c AND Event__c != :e.Id WITH SYSTEM_MODE
            ]) {
                leadIds.add(r.Lead__c);
            }
            for (Lead l : [
                SELECT Id, Email
                FROM Lead
                WHERE
                    IsConverted = FALSE
                    AND Email != NULL
                    AND (Id IN :leadIds
                    OR Interest_Type__c = :e.Type_Name__c)
                    AND (Invite_Product__c = NULL
                    OR Invite_Product__c != :e.Id)
                WITH SYSTEM_MODE ORDER BY CreatedDate DESC LIMIT 5000
            ]) {
                if (invited.add(e.Id + l.Email.toLowerCase())) {
                    updates.add(new Lead(Id = l.Id, Invite_Product__c = e.Id));
                }
            }
        }
        Database.update(updates, false, AccessLevel.SYSTEM_MODE); // one bad lead should not stop the rest
    }
}
