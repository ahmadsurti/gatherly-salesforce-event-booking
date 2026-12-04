/**
 * Rules for Gatherly events and venues that a validation rule cannot express:
 *  - two events cannot overlap at the same venue
 *  - once people have registered, the venue and VIP setup are frozen (seat numbers must stay valid)
 *  - a venue's seat layout is frozen once any of its events has registrations
 *  - publishing an event invites interested leads of the same event type
 *  - every event keeps a Standard Price Book entry that matches its ticket price
 * Events are Products with Is_Event__c on; the trigger only passes those in.
 */
public with sharing class GatherlyEventTriggerHandler {
    /** Tests and data loads switch this off; real users must upload a picture before publishing. */
    @TestVisible
    public static Boolean requireImage = !Test.isRunningTest();

    private static void checkImages(List<Product2> events, Map<Id, Product2> oldMap) {
        if (!requireImage) {
            return;
        }
        List<Product2> publishing = new List<Product2>();
        for (Product2 e : events) {
            Product2 old = oldMap == null ? null : oldMap.get(e.Id);
            if (e.Status__c == 'Published' && (old == null || old.Status__c != 'Published')) {
                publishing.add(e);
            }
        }
        if (publishing.isEmpty()) {
            return;
        }
        for (Product2 e : publishing) {
            if (String.isBlank(e.Image_URL__c)) {
                e.addError(
                    'Every event needs a picture before it goes live. Save it as a Draft, upload a poster (1200 x 1500 px, portrait) under Files, plus an optional 1920 x 1080 banner, then publish.'
                );
            }
        }
    }

    public static void beforeSave(List<Product2> events, Map<Id, Product2> oldMap) {
        GatherlyTypeHandler.syncEvents(events);
        checkImages(events, oldMap);
        Set<Id> venueIds = new Set<Id>();
        Datetime minStart, maxEnd;
        for (Product2 e : events) {
            Product2 old = oldMap == null ? null : oldMap.get(e.Id);
            if (old == null && e.Event_Owner__c == null) {
                e.Event_Owner__c = UserInfo.getUserId();
            }
            if (old != null && old.Total_Demand__c > 0 && e.Venue__c != old.Venue__c) {
                e.addError('People have already registered for this event, so the venue can no longer change.');
            }
            // VIP can be switched on, or its extra seats raised, at any time (that is the point: turn it on as the event fills).
            // It cannot shrink below the VIP seats already given out or held for someone who is paying.
            if (old != null) {
                Decimal taken = (old.VIP_Seats_Given__c == null ? 0 : old.VIP_Seats_Given__c) + (old.VIP_Seats_Held__c == null ? 0 : old.VIP_Seats_Held__c);
                Decimal extra = e.Special_Requests__c && e.Reserved_VIP_Seats__c != null ? e.Reserved_VIP_Seats__c : 0;
                if (extra < taken) {
                    e.addError('Extra VIP seats cannot go below the ' + taken.intValue() + ' already given out or being paid for.');
                }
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
                if (o.Id != e.Id && o.Venue__c == e.Venue__c && o.Start__c < e.End__c && o.End__c > e.Start__c) {
                    e.addError('This venue is already booked for "' + o.Name + '" at that time.');
                    break;
                }
            }
        }
    }

    public static void afterSave(List<Product2> events, Map<Id, Product2> oldMap) {
        GatherlyPricing.syncEntries(events);
        Set<Id> published = new Set<Id>();
        for (Product2 e : events) {
            Boolean wasPublished = oldMap != null && oldMap.get(e.Id).Status__c == 'Published';
            if (e.Status__c == 'Published' && !wasPublished && e.Start__c > System.now()) {
                published.add(e.Id);
            }
        }
        if (!published.isEmpty()) {
            System.enqueueJob(new GatherlyInviteJob(published));
        }
    }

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
