/**
 * Leads that do not come from a booking: the website contact form (Web-to-Lead) and incoming emails (Email-to-Lead).
 * With an event it is that event's lead (one per person per event, like everywhere else); without one it is a general lead
 * owned by the General Enquiries queue. Someone already a general lead is reused, never duplicated; duplicate rules only warn.
 *
 * Who calls it: GatherlySiteController.submitEnquiry (submitForm, from the contact form of gatherlySite) and
 * GatherlyEmailLeadHandler (leadFor). It calls GatherlyCaptcha and GatherlyService (clean, leadFor, openLeadFor, saveAllowingDuplicates).
 * Emails: submitForm sets Lead.Last_Enquiry_At__c, which fires the flow Gatherly_Enquiry_Received_Email ("we got your message"). An
 * email-to-lead does not set it, so it gets no automatic reply.
 */
public without sharing class GatherlyEnquiry {
    private static final Integer NOTE_LIMIT = 4000;

    /** The website contact form. Bots that fill the hidden field are dropped without a word. */
    public static void submitForm(GatherlyService.Guest guest, Id eventId, String message, String captchaToken, String honeypot) {
        if (String.isNotBlank(honeypot)) {
            return;
        }
        GatherlyService.Guest g = GatherlyService.clean(guest);
        if (!GatherlyCaptcha.verify(captchaToken)) {
            throw new GatherlyService.GatherlyException('We could not confirm you are human. Please try again.');
        }
        String note = String.isBlank(message) ? null : 'Website message: ' + message.trim();
        Id leadId = leadFor(g, eventId, note, 'Web');
        update as system new Lead(Id = leadId, Last_Enquiry_At__c = System.now()); // starts the "we got your message" email (flow)
    }

    /** Shared by the form and the email handler. Returns the lead Id. */
    public static Id leadFor(GatherlyService.Guest g, Id eventId, String note, String source) {
        Id leadId;
        if (eventId != null) {
            leadId = GatherlyService.leadFor(g, GatherlyService.getEvent(eventId));
        } else {
            Lead found = GatherlyService.openLeadFor(g.email, null);
            Lead l;
            if (found != null) {
                l = new Lead(Id = found.Id);
                if (g.phone != null) {
                    l.Phone = g.phone;
                }
            } else {
                l = new Lead(
                    FirstName = g.firstName, LastName = g.lastName, Email = g.email, Phone = g.phone,
                    Company = g.company != null ? g.company : 'Individual', LeadSource = source, OwnerId = generalOwner()
                );
            }
            GatherlyService.saveAllowingDuplicates(l);
            leadId = l.Id;
        }
        if (String.isNotBlank(note)) {
            Lead cur = [SELECT Description FROM Lead WHERE Id = :leadId WITH SYSTEM_MODE];
            String text = String.isBlank(cur.Description) ? note : cur.Description + '\n\n' + note;
            update as system new Lead(Id = leadId, Description = text.left(32000));
        }
        return leadId;
    }

    /** The queue named in Gatherly Setting > General Lead Queue; if it is missing, the oldest active System Administrator. */
    private static Id generalOwner() {
        String queue = GatherlyPayments.settings()?.General_Lead_Queue__c;
        if (String.isNotBlank(queue)) {
            List<Group> q = [SELECT Id FROM Group WHERE Type = 'Queue' AND DeveloperName = :queue.trim() WITH SYSTEM_MODE LIMIT 1];
            if (!q.isEmpty()) {
                return q[0].Id;
            }
        }
        return [SELECT Id FROM User WHERE IsActive = TRUE AND Profile.Name = 'System Administrator' WITH SYSTEM_MODE ORDER BY CreatedDate LIMIT 1].Id;
    }

    /** Keeps at most 4000 characters of an email body. */
    public static String clip(String s) {
        return s == null ? null : s.left(NOTE_LIMIT);
    }
}
