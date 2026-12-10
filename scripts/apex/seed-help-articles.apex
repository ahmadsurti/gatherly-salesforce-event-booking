// Seeds the Knowledge articles behind the website Help page (and one internal article for agents).
// When to run: once, after the Knowledge metadata is deployed and Knowledge is switched on in Setup.
// Safe to run again: an article whose URL name already exists is skipped.
// Run: sf apex run --file scripts/apex/seed-help-articles.apex --target-org practice
// Public articles are ticked "Show On Website", which is what the Help page shows (GatherlyHelp).

List<Object> rows = new List<Object>{
    // urlName, title, topic, summary, html answer, public?
    new List<Object>{ 'how-long-is-my-seat-held', 'How long is my seat held while I pay?', 'Registration',
        'Seats are held for 7 minutes.',
        '<p>When you choose your tickets and continue to payment, your seats are held for <b>7 minutes</b>. If the payment is not completed in that time, the seats go back on sale and you will need to start again.</p><p>If you paid but the time ran out, contact us right away with your booking reference and we will sort it out.</p>', true },
    new List<Object>{ 'where-is-my-ticket', 'Where is my ticket?', 'Registration',
        'Your ticket is emailed to you and always available under My events.',
        '<p>Once payment is confirmed, we email your ticket with its QR code. Everyone on a group booking gets their own ticket at their own email address.</p><ul><li>Check your spam or promotions folder.</li><li>Open <b>My events</b> on this website. On the same device your bookings are already there; on a new device, type your email and we send a one-time link.</li></ul><p>Show the QR code at the entrance. A refunded ticket shows as void.</p>', true },
    new List<Object>{ 'how-do-i-get-a-refund', 'How do I get a refund?', 'Payments',
        'Full refund, per person, any time before the event starts.',
        '<p>You can get a <b>full refund for any ticket at any time before the event starts</b>. You can refund some of the people on a booking and keep the rest.</p><ol><li>Open <b>My events</b> and choose the booking.</li><li>Choose <b>Refund tickets</b> and tick the people to refund.</li><li>We email a confirmation link to the person who made the booking. Open it within 30 minutes and confirm.</li></ol><p>The refunded seat goes back on sale at once and the ticket stops working. After the event has started, refunds are no longer possible.</p>', true },
    new List<Object>{ 'when-will-i-get-my-money-back', 'When will I get my money back?', 'Payments',
        'The refund is confirmed straight away; the money is returned by our team.',
        '<p>When you confirm a refund, we email you at once. Our payments team then returns the money to the payment you used. How long it takes to appear depends on your bank or card.</p><p>If the money has not appeared after a week, contact us with your booking reference.</p>', true },
    new List<Object>{ 'charged-but-no-ticket', 'I was charged but I have no ticket', 'Payments',
        'What to do when a payment went through but no ticket arrived.',
        '<p>A ticket is issued only when the payment is confirmed to us, which normally takes a few seconds. If you were charged and have no ticket after 15 minutes:</p><ol><li>Look under <b>My events</b>, and in your spam folder.</li><li>Use <b>Contact</b>, choose <b>Help with a booking</b>, and give your booking reference or the email you booked with, and the payment details from your bank message.</li></ol><p>If the seats were lost before payment was confirmed, you will be refunded in full.</p>', true },
    new List<Object>{ 'what-is-the-waitlist', 'What is the waitlist?', 'Registration',
        'If an event is full, you can ask to be told when seats come back.',
        '<p>When an event is full you can join the waitlist. If seats come back, for example after a refund, we email a pay link to people on the waitlist, first come first served. The first to pay gets the seats; the others keep their place for the next ones.</p>', true },
    new List<Object>{ 'what-is-a-vip-request', 'What is a VIP request?', 'Registration',
        'Some events let you ask for a VIP seat when every regular seat is taken.',
        '<p>On events that offer it, you can ask for a VIP seat once all regular seats are taken. The organizer reviews your request. If approved, you get an email with a pay link that is valid for 48 hours. You are given a seat only when you pay.</p>', true },
    new List<Object>{ 'add-to-calendar', 'How do I add the event to my calendar?', 'Registration',
        'Your ticket page has Google Calendar and Apple/Outlook buttons.',
        '<p>Open your ticket from the email or from <b>My events</b>. Under the ticket you will find <b>Google Calendar</b> and a calendar file for Apple Calendar and Outlook, plus a <b>Directions</b> button for the venue.</p>', true },
    new List<Object>{ 'payment-window-does-not-open', 'The payment window does not open', 'Technical',
        'Pop-up blockers and ad blockers are the usual cause.',
        '<p>The payment window is opened by our payment partner. If it does not appear:</p><ul><li>Allow pop-ups for this site and turn off ad or privacy blockers for it.</li><li>Try another browser or your phone.</li><li>Check your seats are still held (they are held for 7 minutes); if not, choose them again.</li></ul><p>Still stuck? Use <b>Contact</b> and choose <b>Help with a booking</b>.</p>', true },
    new List<Object>{ 'agent-how-to-refund-on-a-case', 'Agents: how to refund tickets from a case', 'Payments',
        'Internal: the refund button, and what to do about the money.',
        '<p>Only the Payments team (permission set Gatherly Refund Agent) can refund.</p><ol><li>Open the case that is linked to the booking and choose <b>Refund tickets</b>.</li><li>Tick the people and confirm. Seats are freed, tickets voided, the waitlist is offered the seats and the booker is emailed.</li><li>The money is NOT moved by Salesforce. Open the Razorpay dashboard, refund the payment whose id is in the private case comment, then set the person\'s refund status to <b>Money returned</b>.</li></ol>', false }
};

Map<String, Knowledge__kav> existing = new Map<String, Knowledge__kav>();
for (Knowledge__kav k : [SELECT UrlName FROM Knowledge__kav WHERE UrlName LIKE '%' AND PublishStatus IN ('Online', 'Draft')]) {
    existing.put(k.UrlName, k);
}
Integer made = 0;
List<Knowledge__kav> inserted = new List<Knowledge__kav>();
for (Object row : rows) {
    List<Object> r = (List<Object>) row;
    if (existing.containsKey((String) r[0])) {
        continue;
    }
    inserted.add(new Knowledge__kav(
        UrlName = (String) r[0], Title = (String) r[1], Topic__c = (String) r[2], Summary = (String) r[3],
        Answer__c = (String) r[4], Show_On_Website__c = (Boolean) r[5]
    ));
}
insert inserted;
for (Knowledge__kav k : [SELECT KnowledgeArticleId FROM Knowledge__kav WHERE Id IN :inserted]) {
    KbManagement.PublishingService.publishArticle(k.KnowledgeArticleId, true);
    made++;
}
System.debug('Help articles published: ' + made);
