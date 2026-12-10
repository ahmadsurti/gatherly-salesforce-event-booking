/**
 * Rules for Gatherly events and venues that a validation rule cannot express:
 *  - two events cannot overlap at the same venue (an event may start exactly when another ends)
 *  - once people have registered, the event's venue cannot change
 *  - once any event at a venue has registrations, the venue's seat layout (rows, seats per row) is frozen, so seat numbers stay valid
 *  - publishing an event needs a picture, and invites interested leads of the same event type
 *  - every event keeps a Standard Price Book entry that matches its ticket price
 * Events are Products with Is_Event__c on; GatherlyProductTrigger only passes those in.
 *
 * Who calls it: GatherlyProductTrigger (beforeSave, afterSave) and VenueTrigger (beforeVenueUpdate). It calls GatherlyTypeHandler
 * (event type name), GatherlyPricing (price book entry) and queues GatherlyInviteJob. "Has registrations" means
 * Total_Demand__c > 0, a number kept by GatherlyRollup. Its queries run in system mode, so the checks see every event whatever
 * the current user may read.
 */
public with sharing class GatherlyEventTriggerHandler {
    /** Tests and data loads switch this off; real users must upload a picture before publishing. */
    @TestVisible
    public static Boolean requireImage = !Test.isRunningTest();

    // the picture is demanded only on the change TO Published, not on every later save of an event that is already live
    private static void checkImages(List<Product2> events, Map<Id, Product2> oldMap) {
        for (Product2 e : events) {
            Product2 old = oldMap == null ? null : oldMap.get(e.Id);
            if (requireImage && e.Status__c == 'Published' && (old == null || old.Status__c != 'Published') && String.isBlank(e.Image_URL__c)) {
                e.addError(
                    'Every event needs a picture before it goes live. Save it as a Draft, upload a poster (1200 x 1500 px, portrait) under Files, plus an optional 1920 x 1080 banner, then publish.'
                );
            }
        }
    }

    /**
     * GatherlyProductTrigger, before insert and update: sets the event type and owner, requires the picture to publish, and refuses
     * a venue change after people registered or a time overlap at the same venue. Problems are shown to the user with addError.
     */
    public static void beforeSave(List<Product2> events, Map<Id, Product2> oldMap) {
        // first: copies the Event Type name onto the event, which the rest of Gatherly (invites, dashboard) matches by name
        GatherlyTypeHandler.syncEvents(events);
        checkImages(events, oldMap);
        Set<Id> venueIds = new Set<Id>();
        // One query for the whole batch: minStart and maxEnd are the widest time window of the events being saved, so only events that
        // could overlap are read. The exact overlap test is then done in memory, per event, below.
        Datetime minStart, maxEnd;
        for (Product2 e : events) {
            Product2 old = oldMap == null ? null : oldMap.get(e.Id);
            if (old == null && e.Event_Owner__c == null) {
                e.Event_Owner__c = UserInfo.getUserId();
            }
            // Total_Demand__c > 0 means someone has asked for seats (GatherlyRollup); their seat numbers belong to this venue layout
            if (old != null && old.Total_Demand__c > 0 && e.Venue__c != old.Venue__c) {
                e.addError('People have already registered for this event, so the venue can no longer change.');
            }
            if (e.Venue__c != null && e.Start__c != null && e.End__c != null) {
                venueIds.add(e.Venue__c);
                minStart = minStart == null || e.Start__c < minStart ? e.Start__c : minStart;
                maxEnd = maxEnd == null || e.End__c > maxEnd ? e.End__c : maxEnd;
            }
        }
        if (venueIds.isEmpty()) {
            return;
        }
        List<Product2> others = [
            SELECT Id, Name, Venue__c, Start__c, End__c
            FROM Product2
            WHERE Is_Event__c = TRUE AND Venue__c IN :venueIds AND Start__c < :maxEnd AND End__c > :minStart WITH SYSTEM_MODE
        ];
        for (Product2 e : events) {
            for (Product2 o : others) {
                // overlap test: each starts before the other ends. An event may start exactly when the previous one ends.
                if (o.Id != e.Id && o.Venue__c == e.Venue__c && o.Start__c < e.End__c && o.End__c > e.Start__c) {
                    e.addError('This venue is already booked for "' + o.Name + '" at that time.');
                    break;
                }
            }
        }
    }

    /** GatherlyProductTrigger, after insert and update: keeps the price book entry in step and queues the invitations when an event goes live. */
    public static void afterSave(List<Product2> events, Map<Id, Product2> oldMap) {
        // after save, because a new event only has its Id now, and the price book entry needs it
        GatherlyPricing.syncEntries(events);
        Set<Id> published = new Set<Id>();
        for (Product2 e : events) {
            Boolean wasPublished = oldMap != null && oldMap.get(e.Id).Status__c == 'Published';
            // only the moment an event goes live, and only if it has not started: a past event is never announced
            if (e.Status__c == 'Published' && !wasPublished && e.Start__c > System.now()) {
                published.add(e.Id);
            }
        }
        if (!published.isEmpty()) {
            // queued, so the invitation work gets its own limits and does not slow down saving the event
            System.enqueueJob(new GatherlyInviteJob(published));
        }
    }

    /** VenueTrigger: the seat layout (rows or seats per row) cannot change once any event at the venue has registrations. */
    public static void beforeVenueUpdate(List<Venue__c> venues, Map<Id, Venue__c> oldMap) {
        Set<Id> changed = new Set<Id>();
        for (Venue__c v : venues) {
            Venue__c old = oldMap.get(v.Id);
            if (v.Rows__c != old.Rows__c || v.Seats_Per_Row__c != old.Seats_Per_Row__c) {
                changed.add(v.Id);
            }
        }
        if (changed.isEmpty()) {
            return;
        }
        Set<Id> locked = new Set<Id>();
        for (Product2 e : [SELECT Venue__c FROM Product2 WHERE Is_Event__c = TRUE AND Venue__c IN :changed AND Total_Demand__c > 0 WITH SYSTEM_MODE]) {
            locked.add(e.Venue__c);
        }
        for (Venue__c v : venues) {
            if (locked.contains(v.Id)) {
                v.addError('This venue has events with registrations, so its seat layout can no longer change.');
            }
        }
    }
}
