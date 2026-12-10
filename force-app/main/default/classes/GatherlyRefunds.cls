/**
 * Refunds, one person at a time. A guest can ask for a full refund of any ticket at any time before the event starts; an agent on the
 * Payments team does it from the support case (the "Refund tickets" button, component gatherlyRefundAction).
 *
 * What a refund does, in one transaction with the event locked (like every other change of seats):
 *   1. the person's seat is released (the Booked_Seat__c row is deleted), so it is on sale again at once;
 *   2. the person (Attendee__c) is marked refunded: Refunded_On__c, Refund_Amount__c, and Refund_Status__c "Money to return";
 *   3. the booking loses those seats (Seats__c, Seat_Labels__c); with none left it becomes Refunded; the event's counts follow by themselves
 *      (GatherlyOpportunityTrigger > GatherlyRollup);
 *   4. the waitlist is offered the freed seats straight away (GatherlyWaitlist.offer);
 *   5. the booking's Last_Refund_At__c is set, which makes the flow Gatherly_Opp_Refund_Email tell the booker (Apex sends no email);
 *   6. a private comment on the case records who was refunded and which Razorpay payment to refund.
 * The ticket of a refunded person shows VOID (GatherlyTicket.lookup); the other people on the booking keep theirs.
 *
 * Rules, checked here on the server and never in the browser: the booking is Confirmed, the event has not started, each person is
 * refunded once, and everyone belongs to the one booking. The amount is what a seat costs now for that booking (ticket or VIP price).
 *
 * MONEY: this org cannot call Razorpay's API (see GatherlyRazorpayGateway), so the payment itself is returned by hand in the Razorpay
 * dashboard, using the payment id in the case comment. Until then the person shows Refund_Status__c "Money to return"; the agent sets it
 * to "Money returned" when done. Nothing here pretends the money has moved.
 *
 * Who calls it: gatherlyRefundAction (the console button) through forCase and refund, which need the custom permission
 * Gatherly_Issue_Refunds. refundPeople is the permission-free core, for the tests and for the guest self-service refund later.
 */
public without sharing class GatherlyRefunds {
    public class Person {
        @AuraEnabled
        public Id id;
        @AuraEnabled
        public String name;
        @AuraEnabled
        public String seat;
        @AuraEnabled
        public Datetime refundedOn;
    }

    public class View {
        @AuraEnabled
        public String reference;
        @AuraEnabled
        public String eventName;
        @AuraEnabled
        public Datetime eventStart;
        @AuraEnabled
        public String stage;
        @AuraEnabled
        public Decimal perSeat; // what one ticket refunds
        @AuraEnabled
        public String paymentId; // to find the payment in the Razorpay dashboard
        @AuraEnabled
        public Boolean canRefund; // the booking is confirmed, the event has not started and someone is left to refund
        @AuraEnabled
        public String reason; // why not, in words, when canRefund is false
        @AuraEnabled
        public List<Person> people = new List<Person>();
    }

    public class Summary {
        @AuraEnabled
        public Integer tickets;
        @AuraEnabled
        public Decimal amount;
        @AuraEnabled
        public String text; // "2 tickets, INR 1000.00"
    }

    private static void requirePermission() {
        if (!FeatureManagement.checkPermission('Gatherly_Issue_Refunds')) {
            throw new GatherlyService.GatherlyException('You do not have permission to refund tickets. Ask the Payments team.');
        }
    }

    /** The booking linked to a case, with its people and whether a refund is possible. Called by gatherlyRefundAction. */
    @AuraEnabled
    public static View forCase(Id caseId) {
        try {
            requirePermission();
            Id bookingId = [SELECT Booking__c FROM Case WHERE Id = :caseId WITH SYSTEM_MODE].Booking__c;
            View v = new View();
            if (bookingId == null) {
                v.canRefund = false;
                v.reason = 'This case has no booking linked. Open the case, set the Booking, then try again.';
                return v;
            }
            Opportunity o = [
                SELECT Reference__c, StageName, Is_VIP__c, Gateway_Payment_Id__c, Event__r.Name, Event__r.Start__c, Event__c
                FROM Opportunity WHERE Id = :bookingId WITH SYSTEM_MODE
            ];
            v.reference = o.Reference__c;
            v.eventName = o.Event__r.Name;
            v.eventStart = o.Event__r.Start__c;
            v.stage = o.StageName;
            v.paymentId = o.Gateway_Payment_Id__c;
            v.perSeat = GatherlyPricing.seatPrice(GatherlyService.getEvent(o.Event__c), o.Is_VIP__c) ?? 0;
            Integer left = 0;
            for (Attendee__c a : [SELECT First_Name__c, Last_Name__c, Seat_Label__c, Refunded_On__c FROM Attendee__c WHERE Booking__c = :o.Id WITH SYSTEM_MODE ORDER BY Position__c]) {
                Person p = new Person();
                p.id = a.Id;
                p.name = ((a.First_Name__c == null ? '' : a.First_Name__c) + ' ' + (a.Last_Name__c == null ? '' : a.Last_Name__c)).trim();
                p.seat = a.Seat_Label__c;
                p.refundedOn = a.Refunded_On__c;
                left += a.Refunded_On__c == null ? 1 : 0;
                v.people.add(p);
            }
            v.canRefund = o.StageName == 'Confirmed' && o.Event__r.Start__c > System.now() && left > 0;
            if (!v.canRefund) {
                v.reason = o.StageName != 'Confirmed' ? 'This booking is ' + o.StageName + ', so there is nothing to refund.'
                    : o.Event__r.Start__c <= System.now() ? 'The event has already started, so its tickets can no longer be refunded.'
                    : 'Every ticket on this booking is already refunded.';
            }
            return v;
        } catch (Exception e) {
            throw GatherlySiteController.toAura(e);
        }
    }

    /** Refunds the chosen people of the case's booking. Called by gatherlyRefundAction. */
    @AuraEnabled
    public static Summary refund(Id caseId, List<Id> attendeeIds) {
        try {
            requirePermission();
            Id bookingId = [SELECT Booking__c FROM Case WHERE Id = :caseId WITH SYSTEM_MODE].Booking__c;
            if (bookingId == null) {
                throw new GatherlyService.GatherlyException('This case has no booking linked.');
            }
            return refundPeople(bookingId, new Set<Id>(attendeeIds), caseId);
        } catch (Exception e) {
            throw GatherlySiteController.toAura(e);
        }
    }

    /**
     * The refund itself, with no permission check (callers decide who may). All the people must be on this booking; caseId is optional and
     * only gets the comment. Throws a GatherlyException with a message for the agent when a rule is broken.
     */
    public static Summary refundPeople(Id bookingId, Set<Id> attendeeIds, Id caseId) {
        if (attendeeIds == null || attendeeIds.isEmpty()) {
            throw new GatherlyService.GatherlyException('Choose at least one person to refund.');
        }
        Id eventId = [SELECT Event__c FROM Opportunity WHERE Id = :bookingId WITH SYSTEM_MODE].Event__c;
        Product2 e = GatherlyService.lockEvent(eventId); // no one books or refunds this event at the same moment
        Opportunity o = [
            SELECT Id, Reference__c, StageName, Seats__c, Is_VIP__c, Seat_Labels__c, Gateway_Payment_Id__c
            FROM Opportunity WHERE Id = :bookingId WITH SYSTEM_MODE
        ];
        checkOpen(o.StageName, e.Start__c);
        List<Attendee__c> people = [
            SELECT Id, First_Name__c, Last_Name__c, Seat_Label__c, Refunded_On__c FROM Attendee__c
            WHERE Id IN :attendeeIds AND Booking__c = :bookingId WITH SYSTEM_MODE
        ];
        if (people.size() != attendeeIds.size()) {
            throw new GatherlyService.GatherlyException('Some of these people are not on this booking.');
        }
        Decimal each = GatherlyPricing.seatPrice(e, o.Is_VIP__c) ?? 0;
        Set<String> labels = new Set<String>();
        List<String> names = new List<String>();
        Datetime now = System.now();
        for (Attendee__c a : people) {
            if (a.Refunded_On__c != null) {
                throw new GatherlyService.GatherlyException('A ticket you chose is already refunded.');
            }
            if (a.Seat_Label__c != null) {
                labels.add(a.Seat_Label__c);
            }
            names.add(((a.First_Name__c == null ? '' : a.First_Name__c) + ' ' + (a.Last_Name__c == null ? '' : a.Last_Name__c)).trim() + (a.Seat_Label__c == null ? '' : ' (' + a.Seat_Label__c + ')'));
            a.Refunded_On__c = now;
            a.Refund_Amount__c = each;
            a.Refund_Status__c = each > 0 && String.isNotBlank(o.Gateway_Payment_Id__c) ? 'Money to return' : null; // a free or test booking has no money to return
        }
        delete as system [SELECT Id FROM Booked_Seat__c WHERE Opportunity__c = :o.Id AND Seat_Label__c IN :labels WITH SYSTEM_MODE];
        update as system people;
        List<String> kept = new List<String>();
        if (String.isNotBlank(o.Seat_Labels__c)) {
            for (String s : o.Seat_Labels__c.split(',')) {
                if (!labels.contains(s.trim())) {
                    kept.add(s.trim());
                }
            }
        }
        Summary s = new Summary();
        s.tickets = people.size();
        s.amount = each * people.size();
        s.text = s.tickets + (s.tickets == 1 ? ' ticket' : ' tickets') + ', INR ' + s.amount.setScale(2);
        Decimal seatsLeft = Math.max(0, (o.Seats__c ?? 0) - people.size());
        update as system new Opportunity(
            Id = o.Id, Seats__c = seatsLeft, Seat_Labels__c = String.join(kept, ', '), StageName = seatsLeft == 0 ? 'Refunded' : o.StageName,
            Last_Refund_At__c = now, Last_Refund_Summary__c = s.text
        );
        GatherlyWaitlist.offer(new Set<Id>{ eventId }); // the freed seats are offered to the waitlist at once
        if (caseId != null) {
            insert as system new CaseComment(
                ParentId = caseId, IsPublished = false,
                CommentBody = 'Refunded in Gatherly: ' + String.join(names, ', ') + '. ' + s.text + '. Booking ' + o.Reference__c + '.'
                    + (each > 0 && String.isNotBlank(o.Gateway_Payment_Id__c)
                        ? ' MONEY: refund INR ' + s.amount.setScale(2) + ' of Razorpay payment ' + o.Gateway_Payment_Id__c + ' in the Razorpay dashboard, then set Refund Status to Money returned on each person.'
                        : ' No money to return (free or test booking).')
            );
        }
        return s;
    }

    // ---------------------------------------------------------------- the guest's own refund (My events)

    @TestVisible
    private static final Integer LINK_MINUTES = 30; // how long the emailed confirmation link works

    /** What the confirmation page shows before the booker presses Confirm. */
    public class Offer {
        @AuraEnabled
        public String reference;
        @AuraEnabled
        public String eventName;
        @AuraEnabled
        public Datetime eventStart;
        @AuraEnabled
        public List<String> people = new List<String>();
        @AuraEnabled
        public Decimal amount;
    }

    /**
     * Step 1 of a refund the guest asks for on My events. The guest proves they hold the booking with its secret (manageToken) and picks
     * people by their ticket secrets. Nothing is refunded yet: a one-time link goes to the BOOKER'S email (the flow
     * Gatherly_Opp_Refund_Confirm_Email), and only opening it can refund. So a lost phone or a shared screen cannot refund anything alone.
     * The same rules as the agent's refund are checked here too, so a request that could never work is refused at once.
     */
    public static void requestByGuest(String manageToken, List<String> ticketTokens) {
        if (String.isBlank(manageToken) || manageToken.length() != 32 || ticketTokens == null || ticketTokens.isEmpty()) {
            throw new GatherlyService.GatherlyException('Choose at least one ticket to refund.');
        }
        List<Opportunity> found = [
            SELECT Id, StageName, Event__r.Start__c FROM Opportunity WHERE Manage_Token__c = :manageToken WITH SYSTEM_MODE LIMIT 1
        ];
        if (found.isEmpty()) {
            throw new GatherlyService.GatherlyException('We could not find this booking. Open My events again and try once more.');
        }
        Opportunity o = found[0];
        checkOpen(o.StageName, o.Event__r.Start__c);
        Set<String> wanted = new Set<String>(ticketTokens);
        List<Attendee__c> people = [
            SELECT Id FROM Attendee__c WHERE Booking__c = :o.Id AND Ticket_Token__c IN :wanted AND Refunded_On__c = NULL WITH SYSTEM_MODE
        ];
        if (people.size() != wanted.size()) {
            throw new GatherlyService.GatherlyException('One of these tickets is not on this booking or is already refunded.');
        }
        List<String> ids = new List<String>();
        for (Attendee__c a : people) {
            ids.add(a.Id);
        }
        String token = GatherlyPayments.token();
        update as system new Opportunity(
            Id = o.Id, Refund_Token__c = token, Refund_Token_Expires__c = System.now().addMinutes(LINK_MINUTES),
            Refund_Request_Ids__c = String.join(ids, ','), Refund_Link__c = GatherlyTicket.SITE + '?refund=' + token
        );
    }

    /** Step 2: what the emailed link is about. Throws a message for the page when the link is wrong, used or out of date. */
    public static Offer offerFor(String token) {
        Opportunity o = byLink(token);
        Offer f = new Offer();
        f.reference = o.Reference__c;
        f.eventName = o.Event__r.Name;
        f.eventStart = o.Event__r.Start__c;
        Set<Id> ids = requested(o);
        for (Attendee__c a : [SELECT First_Name__c, Last_Name__c FROM Attendee__c WHERE Id IN :ids AND Booking__c = :o.Id AND Refunded_On__c = NULL WITH SYSTEM_MODE ORDER BY Position__c]) {
            f.people.add(((a.First_Name__c == null ? '' : a.First_Name__c) + ' ' + (a.Last_Name__c == null ? '' : a.Last_Name__c)).trim());
        }
        if (f.people.isEmpty()) {
            throw new GatherlyService.GatherlyException('These tickets are already refunded.');
        }
        f.amount = (GatherlyPricing.seatPrice(GatherlyService.getEvent(o.Event__c), o.Is_VIP__c) ?? 0) * f.people.size();
        return f;
    }

    /**
     * Step 3: the booker opened the link and pressed Confirm. The link is one-time: it is cleared in the same transaction as the refund,
     * so if the refund is refused (the event has started meanwhile, say) nothing changes and the link still works until it runs out.
     * A Payments case is opened so the money is returned in Razorpay (this org cannot do that itself).
     */
    public static Summary confirmByGuest(String token) {
        Opportunity o = byLink(token);
        Summary s = refundPeople(o.Id, requested(o), null);
        update as system new Opportunity(Id = o.Id, Refund_Token__c = null, Refund_Token_Expires__c = null, Refund_Request_Ids__c = null, Refund_Link__c = null);
        GatherlyCases.openMoneyCase(o.Id, s.text);
        return s;
    }

    private static Opportunity byLink(String token) {
        List<Opportunity> hit = String.isBlank(token) || token.length() != 32
            ? new List<Opportunity>()
            : [
                SELECT Id, Reference__c, Is_VIP__c, Event__c, Event__r.Name, Event__r.Start__c, StageName, Refund_Request_Ids__c
                FROM Opportunity WHERE Refund_Token__c = :token AND Refund_Token_Expires__c > :System.now() WITH SYSTEM_MODE LIMIT 1
            ];
        if (hit.isEmpty()) {
            throw new GatherlyService.GatherlyException('This refund link is not valid any more. Open My events and ask for the refund again.');
        }
        checkOpen(hit[0].StageName, hit[0].Event__r.Start__c);
        return hit[0];
    }

    private static Set<Id> requested(Opportunity o) {
        Set<Id> ids = new Set<Id>();
        for (String s : String.isBlank(o.Refund_Request_Ids__c) ? new List<String>() : o.Refund_Request_Ids__c.split(',')) {
            ids.add((Id) s.trim());
        }
        return ids;
    }

    /** The two rules every refund path shares: a confirmed booking, and an event that has not started. */
    private static void checkOpen(String stage, Datetime eventStart) {
        if (stage != 'Confirmed') {
            throw new GatherlyService.GatherlyException('Only a confirmed booking can be refunded. This one is ' + stage + '.');
        }
        if (eventStart <= System.now()) {
            throw new GatherlyService.GatherlyException('The event has already started, so its tickets can no longer be refunded.');
        }
    }
}
