/**
 * Merging keeps one value per field, so the losing record's email, phone (or account name) would be lost.
 * Salesforce deletes the loser and fires the delete trigger with MasterRecordId set; this copies those values
 * into the winner's "Other ..." fields so nothing is thrown away.
 * The winner is locked while the merge runs ("a trigger can not update it"), so the copy runs a moment later
 * in a Queueable.
 * Limit: if you pick the loser's value as the winner's main value in the merge screen, the winner's old value
 * is gone before anything can see it. Keep the record whose email/phone you want as the master.
 *
 * Who calls it: GatherlyLeadMergeTrigger, GatherlyContactMergeTrigger and GatherlyAccountMergeTrigger (after delete). The Event
 * Organizer merges duplicates by hand from the Potential Duplicates panel. GatherlyMergeTest covers it.
 */
public with sharing class GatherlyMergeHandler {
    // main field on the record => where its losing values are kept
    private static final Map<String, Map<String, String>> KEEP = new Map<String, Map<String, String>>{
        'Lead' => new Map<String, String>{ 'Email' => 'Other_Emails__c', 'Phone' => 'Other_Phones__c' },
        'Contact' => new Map<String, String>{ 'Email' => 'Other_Emails__c', 'Phone' => 'Other_Phones__c' },
        'Account' => new Map<String, String>{ 'Name' => 'Other_Names__c', 'Phone' => 'Other_Phones__c' }
    };

    /** Called from the after-delete triggers; only merge losers carry a MasterRecordId. */
    public static void keepLosingValues(List<SObject> deleted) {
        List<SObject> losers = new List<SObject>();
        for (SObject s : deleted) {
            if (s.get('MasterRecordId') != null) {
                losers.add(s);
            }
        }
        if (!losers.isEmpty()) {
            System.enqueueJob(new Keep(losers));
        }
    }

    public class Keep implements Queueable {
        private final List<SObject> losers;

        public Keep(List<SObject> losers) {
            this.losers = losers;
        }

        public void execute(QueueableContext ctx) {
            apply(losers);
        }
    }

    private static void apply(List<SObject> deleted) {
        Map<Id, List<SObject>> losersByMaster = new Map<Id, List<SObject>>();
        for (SObject s : deleted) {
            Id master = (Id) s.get('MasterRecordId');
            if (!losersByMaster.containsKey(master)) {
                losersByMaster.put(master, new List<SObject>());
            }
            losersByMaster.get(master).add(s);
        }
        String type = String.valueOf(deleted[0].getSObjectType());
        Map<String, String> keep = KEEP.get(type);
        List<String> cols = new List<String>();
        for (String main : keep.keySet()) {
            cols.add(main);
            cols.add(keep.get(main));
        }
        Set<Id> masterIds = losersByMaster.keySet();
        List<SObject> changed = new List<SObject>();
        for (SObject m : Database.query(
            'SELECT Id, ' + String.join(cols, ', ') + ' FROM ' + type + ' WHERE Id IN :masterIds WITH SYSTEM_MODE'
        )) {
            Boolean touched = false;
            for (String main : keep.keySet()) {
                String dest = keep.get(main);
                String now = (String) m.get(dest);
                String merged = combine(now, (String) m.get(main), losersByMaster.get(m.Id), main, dest);
                if (merged != now) {
                    m.put(dest, merged);
                    touched = true;
                }
            }
            if (touched) {
                changed.add(m);
            }
        }
        if (!changed.isEmpty()) {
            for (Database.SaveResult r : Database.update(changed, false, AccessLevel.SYSTEM_MODE)) {
                if (!r.isSuccess()) {
                    System.debug(LoggingLevel.WARN, 'Merge: could not keep losing values: ' + r.getErrors()[0].getMessage());
                }
            }
        }
    }

    /** Existing list plus each loser's main value and its own list, skipping blanks, repeats and the winner's main value. */
    private static String combine(String existing, String winnerMain, List<SObject> losers, String main, String dest) {
        Set<String> seen = new Set<String>();
        List<String> out = new List<String>();
        if (winnerMain != null) {
            seen.add(winnerMain.toLowerCase());
        }
        List<String> candidates = new List<String>();
        if (existing != null) {
            candidates.addAll(existing.split(';'));
        }
        for (SObject l : losers) {
            candidates.add((String) l.get(main));
            String theirs = (String) l.get(dest);
            if (theirs != null) {
                candidates.addAll(theirs.split(';'));
            }
        }
        for (String c : candidates) {
            String v = c == null ? '' : c.trim();
            if (v != '' && seen.add(v.toLowerCase())) {
                out.add(v);
            }
        }
        return out.isEmpty() ? null : String.join(out, '; ').left(1000);
    }
}
