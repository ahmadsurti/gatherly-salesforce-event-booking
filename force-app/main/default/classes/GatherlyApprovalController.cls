/**
 * The Event Approver's inbox: VIP requests waiting for a decision, and the decisions of the last 30 days. Only users with the
 * "Gatherly: Approve Requests" custom permission (given by the Gatherly_Approver permission set) may decide. This is checked here in
 * Apex, not only in the screen.
 *
 * Who calls it: the gatherlyApprovalInbox component (getInbox, approve, reject). The decisions themselves are made by
 * GatherlyService.approve and reject. After an approval the flow Gatherly_Opp_VIP_Approved emails the guest a pay link, and the guest
 * then pays through GatherlyCheckout.startVipPayment.
 */
public with sharing class GatherlyApprovalController {
    public class RequestRow {
        @AuraEnabled
        public Id id;
        @AuraEnabled
        public String reference;
        @AuraEnabled
        public String status;
        @AuraEnabled
        public String guestName;
        @AuraEnabled
        public String email;
        @AuraEnabled
        public String phone;
        @AuraEnabled
        public String company;
        @AuraEnabled
        public String note;
        @AuraEnabled
        public Integer seats;
        @AuraEnabled
        public String seatLabels;
        @AuraEnabled
        public Datetime requestedOn;
        @AuraEnabled
        public Datetime decidedOn;
        @AuraEnabled
        public String decidedBy;
        @AuraEnabled
        public Id eventId;
        @AuraEnabled
        public String eventName;
        @AuraEnabled
        public Datetime eventStart;
        @AuraEnabled
        public String venue;
    }

    public class Inbox {
        @AuraEnabled
        public Boolean canDecide;
        @AuraEnabled
        public List<RequestRow> pending = new List<RequestRow>();
        @AuraEnabled
        public List<RequestRow> recent = new List<RequestRow>();
    }

    /** Pending requests plus the decisions of the last 30 days. canDecide tells the screen whether to show Approve and Reject. */
    @AuraEnabled
    public static Inbox getInbox() {
        Inbox box = new Inbox();
        box.canDecide = canDecide();
        if (!box.canDecide && !Schema.sObjectType.Opportunity.isAccessible()) {
            return box; // nothing to show someone who can neither decide nor see bookings
        }
        // the Approver's licence has no Opportunity access of its own, so the inbox reads in system mode (gated above)
        for (Opportunity r : [
            SELECT Id, Reference__c, StageName, Guest_First_Name__c, Guest_Last_Name__c, Guest_Email__c, Guest_Phone__c,
                Guest_Company__c, Request_Note__c, Seats__c, Seat_Labels__c, CreatedDate, Decided_On__c,
                Decided_By__r.Name, Event__c, Event__r.Name, Event__r.Start__c, Event__r.Venue__r.Name
            FROM Opportunity
            WHERE Event__c != NULL AND (StageName = 'Requested' OR (Decided_On__c = LAST_N_DAYS:30 AND StageName IN ('Approved', 'Pending Payment', 'Confirmed', 'Rejected', 'Expired')))
            WITH SYSTEM_MODE
            ORDER BY CreatedDate
            LIMIT 500
        ]) {
            RequestRow row = new RequestRow();
            row.id = r.Id;
            row.reference = r.Reference__c;
            row.status = r.StageName;
            row.guestName = (r.Guest_First_Name__c == null ? '' : r.Guest_First_Name__c + ' ') + r.Guest_Last_Name__c;
            row.email = r.Guest_Email__c;
            row.phone = r.Guest_Phone__c;
            row.company = r.Guest_Company__c;
            row.note = r.Request_Note__c;
            row.seats = r.Seats__c.intValue();
            row.seatLabels = r.Seat_Labels__c;
            row.requestedOn = r.CreatedDate;
            row.decidedOn = r.Decided_On__c;
            row.decidedBy = r.Decided_By__r?.Name;
            row.eventId = r.Event__c;
            row.eventName = r.Event__r.Name;
            row.eventStart = r.Event__r.Start__c;
            row.venue = r.Event__r.Venue__r.Name;
            if (r.StageName == 'Requested') {
                box.pending.add(row);
            } else {
                box.recent.add(row);
            }
        }
        // newest decisions first
        List<RequestRow> newestFirst = new List<RequestRow>();
        for (Integer i = box.recent.size() - 1; i >= 0; i--) {
            newestFirst.add(box.recent[i]);
        }
        box.recent = newestFirst;
        return box;
    }

    /** Approve a request: no seat is given, the guest is emailed a pay link (see GatherlyService.approve). Called by gatherlyApprovalInbox. */
    @AuraEnabled
    public static GatherlyService.Result approve(Id registrationId) {
        assertCanDecide();
        try {
            return GatherlyService.approve(registrationId);
        } catch (Exception ex) {
            throw GatherlySiteController.toAura(ex);
        }
    }

    /** Turn a request down (see GatherlyService.reject). Called by gatherlyApprovalInbox. */
    @AuraEnabled
    public static GatherlyService.Result reject(Id registrationId) {
        assertCanDecide();
        try {
            return GatherlyService.reject(registrationId);
        } catch (Exception ex) {
            throw GatherlySiteController.toAura(ex);
        }
    }

    private static Boolean canDecide() {
        return FeatureManagement.checkPermission('Gatherly_Approve_Requests');
    }

    // the real gate: hiding the buttons in the screen is not enough, so every decision checks the permission again
    private static void assertCanDecide() {
        if (!canDecide()) {
            throw GatherlySiteController.toAura(new GatherlyService.GatherlyException('Only the Event Approver can decide special requests.'));
        }
    }
}
