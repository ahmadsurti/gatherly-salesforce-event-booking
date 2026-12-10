/**
 * The "Refund tickets" quick action on a support Case (console). Loads the booking linked to the case (GatherlyRefunds.forCase), lets the
 * agent tick the people to refund, asks once more, then refunds them (GatherlyRefunds.refund). The server checks the permission
 * Gatherly_Issue_Refunds and every rule again, so hiding things here is only for convenience.
 * The money itself is not moved by this: the agent returns it in the Razorpay dashboard (see GatherlyRefunds).
 */
import { LightningElement, api } from 'lwc';
import { CloseActionScreenEvent } from 'lightning/actions';
import { getRecordNotifyChange } from 'lightning/uiRecordApi';
import forCase from '@salesforce/apex/GatherlyRefunds.forCase';
import refund from '@salesforce/apex/GatherlyRefunds.refund';

const errorText = (e) => e?.body?.message || e?.message || 'Something went wrong. Please try again.';
const money = (n) => (Number(n) || 0).toFixed(2);

export default class GatherlyRefundAction extends LightningElement {
    @api recordId;
    view;
    picked = new Set();
    loading = true;
    confirming = false;
    error;
    done;

    connectedCallback() {
        this.load();
    }

    async load() {
        this.loading = true;
        this.error = undefined;
        try {
            this.view = await forCase({ caseId: this.recordId });
        } catch (e) {
            this.error = errorText(e);
        } finally {
            this.loading = false;
        }
    }

    get people() {
        return (this.view?.people || []).map((p) => ({
            id: p.id,
            label: `${p.name}${p.seat ? ' (' + p.seat + ')' : ''}${p.refundedOn ? ' , already refunded' : ''}`,
            checked: this.picked.has(p.id),
            disabled: !!p.refundedOn || this.confirming
        }));
    }
    get pickedCount() {
        return this.picked.size;
    }
    get noneSelected() {
        return this.picked.size === 0;
    }
    get canAsk() {
        return this.view?.canRefund && !this.confirming && !this.done;
    }
    get perSeatText() {
        return money(this.view?.perSeat);
    }
    get totalText() {
        return money((this.view?.perSeat || 0) * this.picked.size);
    }
    get amountText() {
        return money(this.done?.amount);
    }

    handlePick(evt) {
        const next = new Set(this.picked);
        if (evt.target.checked) next.add(evt.target.dataset.id);
        else next.delete(evt.target.dataset.id);
        this.picked = next;
    }

    ask() {
        this.confirming = true;
    }

    async confirm() {
        this.loading = true;
        this.error = undefined;
        try {
            this.done = await refund({ caseId: this.recordId, attendeeIds: [...this.picked] });
            this.confirming = false;
            getRecordNotifyChange([{ recordId: this.recordId }]); // the new comment shows on the case
        } catch (e) {
            this.error = errorText(e);
            this.confirming = false;
        } finally {
            this.loading = false;
        }
    }

    close() {
        this.dispatchEvent(new CloseActionScreenEvent());
    }
}
