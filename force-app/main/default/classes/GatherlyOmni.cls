/**
 * Omni-Channel routing of support cases by skill.
 *
 * Every new open case is handed to Omni-Channel (the service channel "Gatherly Cases") with a skill requirement: the Topic skill
 * (Topic_Payments, Topic_Registration or Topic_Technical) is REQUIRED, so only agents with that skill are offered the case; the Region
 * skill of the event's country (Region_India, ...) is only PREFERRED, so an agent covering that country is chosen first but a case is
 * never stuck because nobody covers a country. High priority cases are offered before the others. Omni-Channel then offers the case to
 * the available agent with the least work (MostAvailable, using the capacity in the presence configuration).
 *
 * The case stays in its team's queue (set by the assignment rule) until an agent accepts it, so if nobody is online the team
 * can still pick it from the queue by hand. Nothing here can stop a case being saved: any problem is logged and the case simply
 * waits in its queue.
 *
 * Who calls it: GatherlyCaseTrigger (after insert). Skills are Setup > Skills; the agents' skills are ServiceResourceSkill records
 * created by scripts/apex/create-support-users.apex (Setup > Omni-Channel Skills / Service Resources).
 */
public without sharing class GatherlyOmni {
    private static final String CHANNEL = 'Gatherly_Cases';
    @TestVisible
    private static String lastError; // the last problem, for the tests (a failed routing is only logged)

    /** Skill API name for a Topic ("Payments" gives Topic_Payments). */
    @TestVisible
    private static String topicSkill(String topic) {
        return topic == null ? null : 'Topic_' + topic.replaceAll('[^A-Za-z0-9]+', '_');
    }

    /** Skill API name for a country ("United States" gives Region_United_States). */
    @TestVisible
    private static String regionSkill(String country) {
        return String.isBlank(country) ? null : 'Region_' + country.trim().replaceAll('[^A-Za-z0-9]+', '_');
    }

    /** Hands the open cases in the list to Omni-Channel. */
    public static void route(List<Case> cases) {
        try {
            List<ServiceChannel> channels = [SELECT Id FROM ServiceChannel WHERE DeveloperName = :CHANNEL LIMIT 1];
            if (channels.isEmpty()) {
                return;
            }
            Map<String, Id> skills = new Map<String, Id>();
            for (Skill s : [SELECT Id, DeveloperName FROM Skill]) {
                skills.put(s.DeveloperName, s.Id);
            }
            List<Case> open = new List<Case>();
            List<PendingServiceRouting> pending = new List<PendingServiceRouting>();
            for (Case c : cases) {
                if (c.IsClosed || !skills.containsKey(topicSkill(c.Topic__c))) {
                    continue;
                }
                open.add(c);
                pending.add(new PendingServiceRouting(
                    ServiceChannelId = channels[0].Id,
                    WorkItemId = c.Id,
                    RoutingType = 'SkillsBased',
                    RoutingModel = 'MostAvailable',
                    RoutingPriority = c.Priority == 'High' ? 1 : 2,
                    CapacityWeight = 1,
                    IsReadyForRouting = false // set to true only once the skill requirements are saved
                ));
            }
            if (pending.isEmpty()) {
                return;
            }
            insert pending;
            List<SkillRequirement> needs = new List<SkillRequirement>();
            List<PendingServiceRouting> ready = new List<PendingServiceRouting>();
            for (Integer i = 0; i < pending.size(); i++) {
                needs.add(new SkillRequirement(RelatedRecordId = pending[i].Id, SkillId = skills.get(topicSkill(open[i].Topic__c)), IsAdditionalSkill = false));
                Id region = skills.get(regionSkill(open[i].Region__c));
                if (region != null) {
                    needs.add(new SkillRequirement(RelatedRecordId = pending[i].Id, SkillId = region, IsAdditionalSkill = true));
                }
                ready.add(new PendingServiceRouting(Id = pending[i].Id, IsReadyForRouting = true));
            }
            insert needs;
            update ready; // only the one field: the others cannot be changed after the insert
        } catch (Exception e) {
            lastError = e.getMessage();
            System.debug(LoggingLevel.ERROR, 'Omni-Channel routing failed, the case stays in its queue: ' + lastError);
        }
    }
}
