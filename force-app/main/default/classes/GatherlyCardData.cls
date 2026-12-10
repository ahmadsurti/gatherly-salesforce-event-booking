/**
 * Extra data for the event card: public picture URL, speakers and the live attendee count.
 * Pictures are plain Salesforce Files on the event / speaker. GatherlyFileLinkHandler gives each one a public link
 * and stamps it on the record (Image_URL__c / Photo_URL__c), because guests on the site cannot read Files themselves.
 *
 * Who calls it: GatherlySiteController.getEvents and getEvent call fill after building each GatherlyEventView. It reads
 * Event_Speaker__c, Opportunity (for the people count) and Gatherly_Type__c (catchphrase, colour and vessel drawing of the event type).
 */
public without sharing class GatherlyCardData {
    public class SpeakerView {
        @AuraEnabled
        public String name;
        @AuraEnabled
        public String designation;
        @AuraEnabled
        public String photoUrl; // null = the site draws a generated avatar
    }

    /** Completes the views in place: speakers, attendee count and event type artwork. A fixed number of queries serves any number of events. */
    public static void fill(List<GatherlyEventView> views) {
        if (views.isEmpty()) {
            return;
        }
        Set<Id> eventIds = new Set<Id>();
        for (GatherlyEventView v : views) {
            eventIds.add(v.id);
        }

        Map<Id, List<Event_Speaker__c>> speakers = new Map<Id, List<Event_Speaker__c>>();
        for (Event_Speaker__c s : [
            SELECT Id, Name, Designation__c, Photo_URL__c, Event_Product__c
            FROM Event_Speaker__c
            WHERE Event_Product__c IN :eventIds
            WITH SYSTEM_MODE
            ORDER BY CreatedDate, Id
        ]) {
            if (!speakers.containsKey(s.Event_Product__c)) {
                speakers.put(s.Event_Product__c, new List<Event_Speaker__c>());
            }
            speakers.get(s.Event_Product__c).add(s);
        }

        // people, not seats: one guest booking three seats counts once
        Map<Id, Integer> attendees = new Map<Id, Integer>();
        for (AggregateResult ar : [
            SELECT Event__c ev, COUNT_DISTINCT(Guest_Email__c) n
            FROM Opportunity
            WHERE Event__c IN :eventIds AND StageName IN ('Confirmed', 'Approved')
            WITH SYSTEM_MODE
            GROUP BY Event__c
        ]) {
            attendees.put((Id) ar.get('ev'), (Integer) ar.get('n'));
        }

        Map<String, Gatherly_Type__c> typeByName = new Map<String, Gatherly_Type__c>();
        for (Gatherly_Type__c t : [SELECT Name, Catchphrase__c, Line_Color__c, Vessel__c FROM Gatherly_Type__c WITH SYSTEM_MODE]) {
            typeByName.put(t.Name, t);
        }

        for (GatherlyEventView v : views) {
            Gatherly_Type__c type = typeByName.get(v.eventType);
            if (type != null) {
                v.typeCatch = type.Catchphrase__c;
                v.typeColor = type.Line_Color__c;
                v.vessel = type.Vessel__c;
            }
            v.attendees = attendees.containsKey(v.id) ? attendees.get(v.id) : 0;
            v.speakers = new List<SpeakerView>();
            List<Event_Speaker__c> mine = speakers.containsKey(v.id) ? speakers.get(v.id) : new List<Event_Speaker__c>();
            for (Event_Speaker__c s : mine) {
                SpeakerView sv = new SpeakerView();
                sv.name = s.Name;
                sv.designation = s.Designation__c;
                sv.photoUrl = s.Photo_URL__c;
                v.speakers.add(sv);
            }
        }
    }
}
