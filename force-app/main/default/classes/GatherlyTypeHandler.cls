/**
 * Event Type catalog rules.
 *  - names are unique (ignoring case)
 *  - a type in use cannot be renamed (Leads remember the name for invite emails)
 *  - events copy their type's name into Type_Name__c, so every other part of Gatherly keeps working by name;
 *    an event created with only a name (data loads, tests) gets its catalog record made automatically
 *
 * Who calls it: GatherlyTypeTrigger (beforeSave, on Gatherly_Type__c) and GatherlyEventTriggerHandler.beforeSave (syncEvents, on events).
 */
public with sharing class GatherlyTypeHandler {
    private static final List<String> COLORS = new List<String>{ 'Green', 'Orange', 'Lime', 'Ice', 'Mint' };

    /** Called by GatherlyTypeTrigger before an Event Type is saved: checks the name is unique and not renamed. */
    public static void beforeSave(List<Gatherly_Type__c> types, Map<Id, Gatherly_Type__c> oldMap) {
        Map<String, Gatherly_Type__c> seen = new Map<String, Gatherly_Type__c>();
        for (Gatherly_Type__c t : types) {
            if (t.Name == null) {
                continue;
            }
            t.Name = t.Name.trim();
            String key = t.Name.toLowerCase();
            if (seen.containsKey(key)) {
                t.addError('Two of these types have the same name.');
            }
            seen.put(key, t);
            Gatherly_Type__c old = oldMap == null ? null : oldMap.get(t.Id);
            if (old != null && old.Name != t.Name) {
                t.addError('Rename is blocked because events and interested leads use this name. Create a new type instead.');
            }
        }
        for (Gatherly_Type__c existing : [SELECT Id, Name FROM Gatherly_Type__c WHERE Name IN :nameSet(types) WITH SYSTEM_MODE]) {
            Gatherly_Type__c t = seen.get(existing.Name.toLowerCase());
            if (t != null && t.Id != existing.Id) {
                t.addError('An event type called "' + existing.Name + '" already exists. Pick it from the list instead.');
            }
        }
    }

    private static Set<String> nameSet(List<Gatherly_Type__c> types) {
        Set<String> out = new Set<String>();
        for (Gatherly_Type__c t : types) {
            if (t.Name != null) {
                out.add(t.Name);
            }
        }
        return out;
    }

    /** Called by GatherlyEventTriggerHandler.beforeSave: links each event to its type and copies the type name onto the event. */
    public static void syncEvents(List<Product2> events) {
        Set<Id> typeIds = new Set<Id>();
        Set<String> names = new Set<String>();
        for (Product2 e : events) {
            if (e.Type__c != null) {
                typeIds.add(e.Type__c);
            } else if (String.isNotBlank(e.Type_Name__c)) {
                names.add(e.Type_Name__c);
            }
        }
        if (typeIds.isEmpty() && names.isEmpty()) {
            return;
        }
        Map<Id, Gatherly_Type__c> byId = new Map<Id, Gatherly_Type__c>(
            [SELECT Id, Name FROM Gatherly_Type__c WHERE Id IN :typeIds WITH SYSTEM_MODE]
        );
        Map<String, Gatherly_Type__c> byName = new Map<String, Gatherly_Type__c>();
        for (Gatherly_Type__c t : [SELECT Id, Name FROM Gatherly_Type__c WHERE Name IN :names WITH SYSTEM_MODE]) {
            byName.put(t.Name.toLowerCase(), t);
        }
        // names with no catalog record yet: create one so nothing is lost
        List<Gatherly_Type__c> toMake = new List<Gatherly_Type__c>();
        Set<String> queued = new Set<String>();
        Integer total = [SELECT COUNT() FROM Gatherly_Type__c WITH SYSTEM_MODE];
        for (Product2 e : events) {
            if (e.Type__c == null && String.isNotBlank(e.Type_Name__c) && !byName.containsKey(e.Type_Name__c.toLowerCase()) && queued.add(e.Type_Name__c.toLowerCase())) {
                toMake.add(
                    new Gatherly_Type__c(
                        Name = e.Type_Name__c,
                        Catchphrase__c = 'Gather. Learn. Grow.',
                        Line_Color__c = COLORS[Math.mod(total + toMake.size(), COLORS.size())]
                    )
                );
            }
        }
        if (!toMake.isEmpty()) {
            insert as system toMake;
            for (Gatherly_Type__c t : toMake) {
                byName.put(t.Name.toLowerCase(), t);
            }
        }
        for (Product2 e : events) {
            if (e.Type__c != null && byId.containsKey(e.Type__c)) {
                e.Type_Name__c = byId.get(e.Type__c).Name;
            } else if (e.Type__c == null && String.isNotBlank(e.Type_Name__c)) {
                Gatherly_Type__c t = byName.get(e.Type_Name__c.toLowerCase());
                if (t != null) {
                    e.Type__c = t.Id;
                    e.Type_Name__c = t.Name;
                }
            }
        }
    }
}
