/**
 * Support cases: the rules that run when a Case is created, from any source (Email-to-Case, the site's help form, the Needs Refund
 * automation or an agent in the console).
 *
 * What happens to a new case, in order:
 *   1. beforeInsert (called by GatherlyCaseTrigger) fills in what the agent would otherwise look up by hand: the Contact (by the
 *      sender's email), the Booking (by a GTH-00000 reference in the text, else the sender's latest booking), the Event and its
 *      Region (the venue country), and the Topic (Payments, Registration or Technical, guessed from the words used).
 *      A case about an event that starts within 24 hours is raised to High priority.
 *   2. The active Case assignment rule "Gatherly Case Routing" then puts the case in the queue for its Topic. Technical is the
 *      catch-all. Use insertRouted so Apex-created cases run that rule too (UI and Email-to-Case cases run it by themselves).
 *
 * Who calls it: GatherlyCaseTrigger (beforeInsert). The site help form and the Needs Refund automation call insertRouted.
 */
public without sharing class GatherlyCases {
    /** A booking reference as the guest sees it, for example GTH-00012. */
    private static final Pattern REFERENCE = Pattern.compile('(?i)GTH-\\d{5,}');
    /** Words that mean the question is about money. Matched at the start of a word, so "refunded" and "payments" count. */
    private static final Pattern PAYMENT_WORDS = Pattern.compile('(?i)\\b(refund|payment|paid|pay |charge|razorpay|money|invoice|receipt|transaction|deducted|upi)');
    /** Words that mean the question is about a booking or ticket. */
    private static final Pattern REGISTRATION_WORDS = Pattern.compile('(?i)\\b(ticket|booking|booked|qr|seat|waitlist|register|registration|cancel|confirmation|vip|attendee|reschedule)');

    /** Payments if the words are about money, Registration if about a booking or ticket, otherwise Technical (the catch-all team). */
    public static String detectTopic(String subject, String body) {
        String text = (subject == null ? '' : subject) + ' ' + (body == null ? '' : body);
        if (PAYMENT_WORDS.matcher(text).find()) {
            return 'Payments';
        }
        if (REGISTRATION_WORDS.matcher(text).find()) {
            return 'Registration';
        }
        return 'Technical';
    }

    /** The first booking reference written in the text, upper-cased, or null. */
    public static String referenceIn(String subject, String body) {
        Matcher m = REFERENCE.matcher((subject == null ? '' : subject) + ' ' + (body == null ? '' : body));
        return m.find() ? m.group().toUpperCase() : null;
    }

    /** Fills in the Contact, Booking, Event, Region, Topic and Priority of new cases. Never overwrites a value that is already set. */
    public static void beforeInsert(List<Case> cases) {
        Set<String> refs = new Set<String>();
        Set<String> emails = new Set<String>();
        for (Case c : cases) {
            String ref = referenceIn(c.Subject, c.Description);
            if (ref != null) {
                refs.add(ref);
            }
            if (String.isNotBlank(c.SuppliedEmail)) {
                emails.add(c.SuppliedEmail.toLowerCase());
            }
        }
        // bookings by reference, and the latest booking of each sender (newest first, so the first one seen per email wins)
        Map<String, Opportunity> byRef = new Map<String, Opportunity>();
        Map<String, Opportunity> byEmail = new Map<String, Opportunity>();
        for (Opportunity o : [
            SELECT Id, Reference__c, Guest_Email__c, Event__c, Contact__c
            FROM Opportunity
            WHERE Reference__c IN :refs OR Guest_Email__c IN :emails
            ORDER BY CreatedDate DESC
            LIMIT 500
        ]) {
            byRef.put(o.Reference__c, o);
            if (o.Guest_Email__c != null && !byEmail.containsKey(o.Guest_Email__c.toLowerCase())) {
                byEmail.put(o.Guest_Email__c.toLowerCase(), o);
            }
        }
        Map<String, Id> contactByEmail = new Map<String, Id>();
        for (Contact ct : [SELECT Id, Email FROM Contact WHERE Email IN :emails ORDER BY CreatedDate DESC LIMIT 500]) {
            if (!contactByEmail.containsKey(ct.Email.toLowerCase())) {
                contactByEmail.put(ct.Email.toLowerCase(), ct.Id);
            }
        }
        Set<Id> eventIds = new Set<Id>();
        for (Opportunity o : byRef.values()) {
            eventIds.add(o.Event__c);
        }
        for (Opportunity o : byEmail.values()) {
            eventIds.add(o.Event__c);
        }
        for (Case c : cases) {
            if (c.Event__c != null) {
                eventIds.add(c.Event__c);
            }
        }
        Map<Id, Product2> events = new Map<Id, Product2>([SELECT Id, Start__c, Venue__r.Country__c FROM Product2 WHERE Id IN :eventIds]);

        for (Case c : cases) {
            String email = c.SuppliedEmail == null ? null : c.SuppliedEmail.toLowerCase();
            String ref = referenceIn(c.Subject, c.Description);
            Opportunity booking = c.Booking__c != null ? null : (ref != null && byRef.containsKey(ref) ? byRef.get(ref) : byEmail.get(email));
            if (booking != null) {
                c.Booking__c = booking.Id;
                c.Event__c = c.Event__c == null ? booking.Event__c : c.Event__c;
            }
            if (c.ContactId == null && email != null) {
                c.ContactId = contactByEmail.get(email);
            }
            Product2 event = events.get(c.Event__c);
            if (event != null) {
                c.Region__c = String.isBlank(c.Region__c) ? event.Venue__r?.Country__c : c.Region__c;
                // an event that starts within the next 24 hours: the guest needs an answer today
                if (event.Start__c != null && event.Start__c > System.now() && event.Start__c < System.now().addHours(24)) {
                    c.Priority = 'High';
                }
            }
            if (String.isBlank(c.Topic__c)) {
                c.Topic__c = detectTopic(c.Subject, c.Description);
            }
        }
    }

    /**
     * Inserts cases and runs the active assignment rule and the auto-response rule, which Apex DML skips by default.
     * The auto-response email only goes out when the case has a web email (SuppliedEmail) to reply to.
     */
    public static void insertRouted(List<Case> cases) {
        Database.DMLOptions opts = new Database.DMLOptions();
        opts.assignmentRuleHeader.useDefaultRule = true;
        opts.emailHeader.triggerAutoResponseEmail = true;
        Database.insert(cases, opts);
    }
}
