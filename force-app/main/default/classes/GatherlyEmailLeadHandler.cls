/**
 * Email-to-Lead. Anything sent to the Gatherly leads address (Setup > Email Services > GatherlyEmailToLead) becomes a lead:
 * the sender is the lead, the subject and body are saved on it, and it goes to the General Enquiries queue.
 * Auto-replies and bulk mail are ignored so mailing-list noise does not turn into leads.
 *
 * Who calls it: Salesforce Email Services hands every incoming email to handleInboundEmail. It uses GatherlyService.clean (name and
 * email checks; a one-word or missing display name is allowed) and GatherlyEnquiry.leadFor (Lead Source "Other"). It never
 * bounces a sender, and it sends no reply.
 */
global without sharing class GatherlyEmailLeadHandler implements Messaging.InboundEmailHandler {
    global Messaging.InboundEmailResult handleInboundEmail(Messaging.InboundEmail email, Messaging.InboundEnvelope envelope) {
        Messaging.InboundEmailResult result = new Messaging.InboundEmailResult();
        result.success = true; // never bounce: a sender must not be told why their mail was or was not kept
        try {
            String sender = String.isBlank(email.fromAddress) ? null : email.fromAddress.trim().toLowerCase();
            if (sender == null || isAutomatic(email)) {
                return result;
            }
            GatherlyService.Guest g = new GatherlyService.Guest();
            String full = String.isBlank(email.fromName) ? '' : email.fromName.normalizeSpace(); // "Jo van Smith": first name Jo, last name van Smith
            g.email = sender;
            g.firstName = full.contains(' ') ? full.substringBefore(' ') : null;
            g.lastName = full.contains(' ') ? full.substringAfter(' ') : (full == '' ? sender.substringBefore('@') : full);
            String body = email.plainTextBody;
            if (String.isBlank(body) && String.isNotBlank(email.htmlBody)) {
                body = email.htmlBody.replaceAll('<[^>]+>', ' ').replaceAll('\\s+', ' ');
            }
            String note = 'Email: ' + (String.isBlank(email.subject) ? '(no subject)' : email.subject) + '\n' + GatherlyEnquiry.clip(body);
            GatherlyEnquiry.leadFor(GatherlyService.clean(g, false), null, note, 'Other');
        } catch (Exception ex) {
            System.debug(LoggingLevel.ERROR, 'Email-to-Lead skipped: ' + ex.getMessage());
        }
        return result;
    }

    /** True for out-of-office, delivery-failure and bulk or list mail, judged by the subject and the Auto-Submitted and Precedence headers. */
    private static Boolean isAutomatic(Messaging.InboundEmail email) {
        String subject = email.subject == null ? '' : email.subject.toLowerCase();
        if (subject.startsWith('out of office') || subject.startsWith('automatic reply') || subject.startsWith('undeliverable') || subject.startsWith('delivery status')) {
            return true;
        }
        for (Messaging.InboundEmail.Header h : email.headers == null ? new List<Messaging.InboundEmail.Header>() : email.headers) {
            String n = h.name == null ? '' : h.name.toLowerCase();
            String v = h.value == null ? '' : h.value.toLowerCase();
            if ((n == 'auto-submitted' && v != 'no') || (n == 'precedence' && (v == 'bulk' || v == 'junk' || v == 'list'))) {
                return true;
            }
        }
        return false;
    }
}
