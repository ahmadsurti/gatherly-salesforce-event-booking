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
        Set<Id> bookingIds = new Set<Id>();
        for (Case c : cases) {
            if (c.Booking__c != null) {
                bookingIds.add(c.Booking__c);
            }
            String ref = c.Origin == 'Web' ? null : referenceIn(c.Subject, c.Description); // web cases are linked by the form, never by free text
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
            SELECT Id, Reference__c, Guest_Email__c, Event__c, Contact__c, Is_VIP__c
            FROM Opportunity
            WHERE Reference__c IN :refs OR Guest_Email__c IN :emails OR Id IN :bookingIds
            ORDER BY CreatedDate DESC
            LIMIT 500
        ]) {
            byRef.put(o.Reference__c, o);
            if (o.Guest_Email__c != null && !byEmail.containsKey(o.Guest_Email__c.toLowerCase())) {
                byEmail.put(o.Guest_Email__c.toLowerCase(), o);
            }
        }
        Map<Id, Opportunity> byId = new Map<Id, Opportunity>();
        for (Opportunity o : byRef.values()) {
            byId.put(o.Id, o);
        }
        for (Opportunity o : byEmail.values()) {
            byId.put(o.Id, o);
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

        Map<String, Id> entitlements = new Map<String, Id>();
        for (Entitlement e : [SELECT Id, Name FROM Entitlement WHERE Name IN ('Standard Support', 'VIP Support') AND Status = 'Active']) {
            entitlements.put(e.Name, e.Id);
        }
        Map<String, Id> hours = new Map<String, Id>();
        for (BusinessHours h : [SELECT Id, Name FROM BusinessHours WHERE Name IN ('Gatherly India', 'Gatherly US East')]) {
            hours.put(h.Name, h.Id);
        }
        for (Case c : cases) {
            String email = c.SuppliedEmail == null ? null : c.SuppliedEmail.toLowerCase();
            String ref = c.Origin == 'Web' ? null : referenceIn(c.Subject, c.Description);
            Opportunity booking = c.Booking__c != null ? null : (ref != null && byRef.containsKey(ref) ? byRef.get(ref) : byEmail.get(email));
            if (booking != null) {
                c.Booking__c = booking.Id;
                c.Event__c = c.Event__c == null ? booking.Event__c : c.Event__c;
            }
            // a case that already names its booking (the help form, a refund case) still needs the booking's event
            if (c.Event__c == null && c.Booking__c != null && byId.containsKey(c.Booking__c)) {
                c.Event__c = byId.get(c.Booking__c).Event__c;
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
            setSupportLevel(c, event, byId.get(c.Booking__c), entitlements, hours);
        }
    }

    /**
     * The support deadlines (SLA) of a case: the VIP Support entitlement for a VIP booking or an event starting within 24 hours, the
     * Standard Support one for everything else, and the business hours of the case's region (India, United States, else the org default).
     * Nothing is set when the entitlement or hours do not exist yet, so the trigger works before they are created.
     */
    private static void setSupportLevel(Case c, Product2 event, Opportunity booking, Map<String, Id> entitlements, Map<String, Id> hours) {
        Boolean urgent = event != null && event.Start__c != null && event.Start__c > System.now() && event.Start__c < System.now().addHours(24);
        Boolean vip = booking != null && booking.Is_VIP__c == true;
        if (c.EntitlementId == null) {
            c.EntitlementId = entitlements.get(vip || urgent ? 'VIP Support' : 'Standard Support');
        }
        if (c.BusinessHoursId == null && c.Region__c != null) {
            c.BusinessHoursId = hours.get(c.Region__c == 'India' ? 'Gatherly India' : c.Region__c == 'United States' ? 'Gatherly US East' : '');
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

    /**
     * The "Get help" part of the website contact form. The spam check runs first; a filled honeypot is dropped without a word.
     * The booking reference is only believed when the booking was made with this same email address, so nobody can attach a case to
     * somebody else's booking. The guest's own words never choose the booking (beforeInsert ignores references in web cases).
     * Called by GatherlySiteController.submitHelp (from gatherlySite).
     */
    public static void createFromWeb(GatherlyService.Guest guest, String reference, String topic, String message, String captchaToken, String honeypot) {
        if (String.isNotBlank(honeypot)) {
            return;
        }
        GatherlyService.Guest g = GatherlyService.clean(guest);
        if (String.isBlank(message)) {
            throw new GatherlyService.GatherlyException('Please tell us what you need help with.');
        }
        if (!GatherlyCaptcha.verify(captchaToken)) {
            throw new GatherlyService.GatherlyException('We could not confirm you are human. Please try again.');
        }
        String note = '';
        Opportunity booking = null;
        String ref = referenceIn(reference, null);
        if (ref != null) {
            for (Opportunity o : [SELECT Id, Event__c, Guest_Email__c FROM Opportunity WHERE Reference__c = :ref LIMIT 1]) {
                if (o.Guest_Email__c != null && o.Guest_Email__c.equalsIgnoreCase(g.email)) {
                    booking = o;
                }
            }
            if (booking == null) {
                note = '\n\n(The booking reference given, ' + ref + ', does not match this email address, so it was not linked.)';
            }
        } else if (String.isNotBlank(reference)) {
            note = '\n\n(The booking reference given, "' + reference.left(40) + '", is not in the GTH-00000 format, so it was not linked.)';
        }
        Case c = new Case(
            Origin = 'Web',
            Subject = ('Help' + (booking == null ? '' : ' with booking ' + ref) + ': ' + message.trim().replaceAll('\\s+', ' ')).left(100),
            Description = (message.trim() + note).left(32000),
            SuppliedName = (g.firstName == null ? '' : g.firstName + ' ') + g.lastName,
            SuppliedEmail = g.email,
            SuppliedPhone = g.phone,
            Booking__c = booking?.Id,
            Event__c = booking?.Event__c,
            Topic__c = new Set<String>{ 'Payments', 'Registration', 'Technical' }.contains(topic) ? topic : null // blank = guessed from the words
        );
        insertRouted(new List<Case>{ c });
    }

    /**
     * A paid booking whose seats were lost, or whose amount was wrong, is flagged Needs Refund. This opens one Payments case for it
     * (never a second while one is still open) so the refund team sees it without anyone watching a checkbox. It is High priority.
     * The guest gets no auto-response (the case has no web email); the refund email comes from the refund itself.
     * It never throws: the payment flow that calls it must go on even if the case cannot be saved.
     */
    public static void openRefundCase(Id bookingId) {
        try {
            Opportunity o = [
                SELECT Id, Reference__c, Event__c, Contact__c, Guest_First_Name__c, Guest_Last_Name__c, Guest_Email__c, Gateway_Payment_Id__c
                FROM Opportunity WHERE Id = :bookingId
            ];
            if (![SELECT Id FROM Case WHERE Booking__c = :o.Id AND Origin = 'System' AND Topic__c = 'Payments' AND IsClosed = FALSE LIMIT 1].isEmpty()) {
                return;
            }
            insertRouted(new List<Case>{ new Case(
                Origin = 'System',
                Priority = 'High',
                Topic__c = 'Payments',
                Subject = 'Refund needed: ' + o.Reference__c,
                Description = 'This booking was paid but could not be confirmed (the seats were taken, or the amount paid was not the price). '
                    + 'The money must go back to the guest.\n\nBooking: ' + o.Reference__c + '\nGuest: ' + o.Guest_First_Name__c + ' ' + o.Guest_Last_Name__c
                    + ' <' + o.Guest_Email__c + '>\nGateway payment id: ' + o.Gateway_Payment_Id__c,
                Booking__c = o.Id,
                Event__c = o.Event__c,
                ContactId = o.Contact__c
            ) });
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Could not open the refund case: ' + e.getMessage());
        }
    }

    /**
     * A guest refunded their own tickets on the website. The seats are free and the booker is emailed, but this org cannot return money in
     * Razorpay by itself, so this opens one Payments case (Priority Medium) telling the team which payment to refund and by how much.
     * It never throws: the refund that calls it has already happened.
     */
    public static void openMoneyCase(Id bookingId, String what) {
        try {
            Opportunity o = [
                SELECT Id, Reference__c, Event__c, Contact__c, Guest_Email__c, Gateway_Payment_Id__c FROM Opportunity WHERE Id = :bookingId
            ];
            if (String.isBlank(o.Gateway_Payment_Id__c)) {
                return; // a free or test booking: no money to return
            }
            insertRouted(new List<Case>{ new Case(
                Origin = 'System',
                Priority = 'Medium',
                Topic__c = 'Payments',
                Subject = 'Return refund money: ' + o.Reference__c,
                Description = 'The guest refunded their own tickets on the website: ' + what + '.\n\nBooking: ' + o.Reference__c + '\nGateway payment id: '
                    + o.Gateway_Payment_Id__c + '\n\nRefund that amount of this payment in the Razorpay dashboard, then set Refund Status to Money returned on each refunded person and close this case.',
                Booking__c = o.Id,
                Event__c = o.Event__c,
                ContactId = o.Contact__c
            ) });
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'Could not open the money case: ' + e.getMessage());
        }
    }
}
