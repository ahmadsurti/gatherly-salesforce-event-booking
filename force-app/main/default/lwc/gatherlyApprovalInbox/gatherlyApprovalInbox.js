// "Gatherly Approvals" app home. Lists VIP requests; the Event Approver approves or rejects each one. Data: GatherlyApprovalController.
//
// How it connects
//   Where it is placed: the Lightning app page Gatherly_Approvals_Home (flexipages/), which is the only tab of the "Gatherly Approvals" app.
//   It is also exposed to App Builder (lightning__AppPage, lightning__HomePage). It is not used on the public site.
//   It has no parent or child components; it is a whole screen. Shared pieces: c/gatherlyFonts (fonts) and c/gatherlyTheme (CSS).
//   Apex it calls (all in GatherlyApprovalController):
//     getInbox()                 -> { canDecide, pending[], recent[] }. pending = requests in stage Requested; recent = requests decided in
//                                   the last 30 days (newest first). canDecide is true only for users with the "Gatherly: Approve Requests"
//                                   custom permission, so other users can look but the buttons stay disabled.
//     approve(registrationId)    -> GatherlyService.approve: stage becomes Approved, a pay link is created and the "VIP approved" flow emails it.
//                                   Approving gives no seat; the seat is given when the guest pays. There is no seat limit.
//     reject(registrationId)     -> GatherlyService.reject: stage becomes Rejected and the guest is kept as a Lead for this event.
//   registrationId is the Opportunity Id (the booking record). After every decision the list is reloaded.
//   Events: none fired to a parent; it shows a standard toast (ShowToastEvent) after each decision.
import { LightningElement } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { loadFonts } from 'c/gatherlyFonts';
import getInbox from '@salesforce/apex/GatherlyApprovalController.getInbox';
import approve from '@salesforce/apex/GatherlyApprovalController.approve';
import reject from '@salesforce/apex/GatherlyApprovalController.reject';

// Words for the "Decision" column; the key is the Opportunity stage returned by Apex.
const STATUS_LABEL = { Approved: 'Approved, awaiting payment', 'Pending Payment': 'Paying now', Confirmed: 'Paid, seat confirmed', Rejected: 'Rejected', Expired: 'Expired, not paid' };

// Date format used for the event time, the asked-on time and the decided-on time (shown in the browser's own time zone).
const fmt = new Intl.DateTimeFormat('en-IN', { day: 'numeric', month: 'short', hour: 'numeric', minute: '2-digit' });

export default class GatherlyApprovalInbox extends LightningElement {
    inbox; // the whole answer from getInbox()
    error; // message shown in the red box when loading fails
    loading = true;
    busyId; // Id of the request being decided; its buttons are disabled meanwhile so it cannot be sent twice

    connectedCallback() {
        loadFonts(this);
        this.load();
    }

    async load() {
        this.loading = true;
        try {
            this.inbox = await getInbox();
            this.error = undefined;
        } catch (e) {
            this.error = e?.body?.message || 'Could not load requests.';
        } finally {
            this.loading = false;
        }
    }

    // Requests waiting for a decision, with the display text added (event date, asked-on time, "2 seats") and the buttons' disabled state.
    get pending() {
        return (this.inbox?.pending || []).map((r) => ({
            ...r,
            when: fmt.format(new Date(r.eventStart)),
            asked: fmt.format(new Date(r.requestedOn)),
            seatsText: `${r.seats} seat${r.seats > 1 ? 's' : ''}`,
            approveDisabled: !this.inbox.canDecide || this.busyId === r.id,
            rejectDisabled: !this.inbox.canDecide || this.busyId === r.id
        }));
    }

    get hasPending() {
        return this.pending.length > 0;
    }

    get pendingCount() {
        return this.pending.length;
    }

    // The "Decided in the last 30 days" table rows. Approved, Pending Payment and Confirmed show in the positive style; everything else in the negative one.
    get recent() {
        return (this.inbox?.recent || []).map((r) => ({
            ...r,
            decided: r.decidedOn ? fmt.format(new Date(r.decidedOn)) : '',
            status: STATUS_LABEL[r.status] || r.status,
            statusClass: ['Approved', 'Pending Payment', 'Confirmed'].includes(r.status) ? 'status status--ok' : 'status status--no',
            seatsText: r.seatLabels || `${r.seats} seat${r.seats > 1 ? 's' : ''}`
        }));
    }

    get hasRecent() {
        return this.recent.length > 0;
    }

    // True when the user may view the inbox but does not hold the approver permission (shows a notice and disables the buttons).
    get cannotDecide() {
        return this.inbox && !this.inbox.canDecide;
    }

    handleApprove(evt) {
        this.decide(evt.currentTarget.dataset.id, true);
    }

    handleReject(evt) {
        this.decide(evt.currentTarget.dataset.id, false);
    }

    // Send the decision to Apex, show the result as a toast (Apex errors such as "already decided" are shown too), then reload the list.
    async decide(id, isApprove) {
        this.busyId = id;
        try {
            const res = isApprove ? await approve({ registrationId: id }) : await reject({ registrationId: id });
            this.dispatchEvent(
                new ShowToastEvent({
                    title: isApprove ? 'Approved' : 'Rejected',
                    message: isApprove
                        ? `${res.reference}: approved. The guest is being emailed a payment link, and the first to pay gets the seat.`
                        : `${res.reference}: the guest was added to the interested list as a lead.`,
                    variant: isApprove ? 'success' : 'info'
                })
            );
        } catch (e) {
            this.dispatchEvent(
                new ShowToastEvent({ title: 'Could not save', message: e?.body?.message || 'Please try again.', variant: 'error' })
            );
        } finally {
            this.busyId = undefined;
            await this.load();
        }
    }
}
