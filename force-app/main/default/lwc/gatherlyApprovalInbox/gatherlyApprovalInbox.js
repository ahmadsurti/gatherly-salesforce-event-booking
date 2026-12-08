// "Gatherly Approvals" app home. Lists VIP requests; the Event Approver approves or rejects each one. Data: GatherlyApprovalController.
import { LightningElement } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { loadFonts } from 'c/gatherlyFonts';
import getInbox from '@salesforce/apex/GatherlyApprovalController.getInbox';
import approve from '@salesforce/apex/GatherlyApprovalController.approve';
import reject from '@salesforce/apex/GatherlyApprovalController.reject';

const STATUS_LABEL = { Approved: 'Approved, awaiting payment', 'Pending Payment': 'Paying now', Confirmed: 'Paid, seat confirmed', Rejected: 'Rejected', Expired: 'Expired, not paid' };

const fmt = new Intl.DateTimeFormat('en-IN', { day: 'numeric', month: 'short', hour: 'numeric', minute: '2-digit' });

export default class GatherlyApprovalInbox extends LightningElement {
    inbox;
    error;
    loading = true;
    busyId;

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

    get pending() {
        return (this.inbox?.pending || []).map((r) => ({
            ...r,
            when: fmt.format(new Date(r.eventStart)),
            asked: fmt.format(new Date(r.requestedOn)),
            seatsText: `${r.seats} seat${r.seats > 1 ? 's' : ''}`,
            vipText: `${r.vipSeatsLeft} of ${r.reservedVipSeats} VIP seats left`,
            fitClass: r.fits ? 'fit fit--ok' : 'fit fit--no',
            fitText: r.fits ? 'Seats available' : 'More requests than seats: first to pay gets them',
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

    get cannotDecide() {
        return this.inbox && !this.inbox.canDecide;
    }

    handleApprove(evt) {
        this.decide(evt.currentTarget.dataset.id, true);
    }

    handleReject(evt) {
        this.decide(evt.currentTarget.dataset.id, false);
    }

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
