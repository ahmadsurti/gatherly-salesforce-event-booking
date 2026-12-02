/**
 * Email-to-Lead. Anything sent to the Gatherly leads address (Setup > Email Services > GatherlyEmailToLead) becomes a lead:
 * the sender is the lead, the subject and body are saved on it, and it goes to the General Enquiries queue.
 * Auto-replies and bulk mail are ignored so mailing-list noise does not turn into leads.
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
            List<String> name = String.isBlank(email.fromName) ? new List<String>() : email.fromName.trim().split('\\s+');
            g.email = sender;
            g.firstName = name.size() > 1 ? name[0] : null;
            g.lastName = name.size() > 1 ? String.join(rest(name), ' ') : (name.size() == 1 ? name[0] : sender.substringBefore('@'));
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

    private static List<String> rest(List<String> parts) {
        List<String> out = new List<String>();
        for (Integer i = 1; i < parts.size(); i++) {
            out.add(parts[i]);
        }
        return out;
    }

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
