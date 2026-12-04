import { LightningElement, api } from 'lwc';

const LETTERS = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ';

/** Row names: A ... Z, then Aa, Ba ... Za, then Ab, Bb ... (same rule as GatherlyService.rowLabel). */
function rowLabel(r) {
    const base = LETTERS[r % 26];
    return r < 26 ? base : base + LETTERS[Math.floor(r / 26) - 1].toLowerCase();
}

/**
 * Visual seat grid. Row A is closest to the stage. Extra VIP seats are in the BACK rows, after the venue's last row (vipSeats lists them).
 * Fires `seatchange` with { selected: [...] } when the guest picks or drops a seat.
 */
export default class GatherlySeatMap extends LightningElement {
    @api rows = 0;
    @api seatsPerRow = 0;
    @api takenSeats = [];
    @api vipSeats = [];
    @api seatOwners; // { A1: 'GTH-00001 · Asha Patel' } on internal pages
    @api selectable = false;
    @api maxSelect = 10;
    @api stageLabel = 'Stage';

    _selected = [];
    message;

    @api
    get selected() {
        return this._selected;
    }
    set selected(value) {
        this._selected = value ? [...value] : [];
    }

    get grid() {
        const taken = new Set(this.takenSeats || []);
        const vip = new Set(this.vipSeats || []);
        const chosen = new Set(this._selected);
        const owners = this.seatOwners || {};
        const out = [];
        for (let r = 0; r < this.rows; r++) {
            const letter = rowLabel(r);
            const seats = [];
            for (let s = 1; s <= this.seatsPerRow; s++) {
                const label = letter + s;
                const isVip = vip.has(label);
                const isTaken = taken.has(label);
                const isChosen = chosen.has(label);
                let state = 'open';
                let title = `Seat ${label} - available`;
                if (isTaken) {
                    state = isVip ? 'vip-taken' : 'taken';
                    title = owners[label] ? `${label}: ${owners[label]}` : `Seat ${label} - taken`;
                } else if (isChosen) {
                    state = 'chosen';
                    title = `Seat ${label} - your seat`;
                } else if (isVip) {
                    state = 'vip';
                    title = `Seat ${label} - reserved for VIP approvals`;
                }
                const canClick = this.selectable && !isTaken && !isVip;
                // a gap in the middle of each row looks like an aisle
                const aisle = this.seatsPerRow >= 8 && s === Math.ceil(this.seatsPerRow / 2);
                seats.push({
                    label,
                    title,
                    disabled: !canClick,
                    className: `seat seat--${state}${canClick ? ' seat--clickable' : ''}${aisle ? ' seat--aisle' : ''}`
                });
            }
            out.push({ letter, seats, className: 'row' });
        }
        // extra VIP rows at the back: group the VIP labels (K1, K2 ... L1) by their row letter
        const extra = new Map();
        for (const label of this.vipSeats || []) {
            const letter = label.match(/^[A-Za-z]+/)[0];
            if (!extra.has(letter)) extra.set(letter, []);
            extra.get(letter).push(label);
        }
        let first = true;
        for (const [letter, labels] of extra) {
            const seats = labels.map((label) => {
                const isTaken = taken.has(label);
                const state = isTaken ? 'vip-taken' : 'vip';
                const aisle = this.seatsPerRow >= 8 && Number(label.match(/\d+$/)[0]) === Math.ceil(this.seatsPerRow / 2);
                return {
                    label,
                    title: isTaken ? owners[label] ? `${label}: ${owners[label]}` : `Seat ${label} - VIP, taken` : `Seat ${label} - VIP, opens when every normal seat is taken (needs approval)`,
                    disabled: true,
                    className: `seat seat--${state}${aisle ? ' seat--aisle' : ''}`
                };
            });
            out.push({ letter, seats, vipStart: first, className: first ? 'row row--vip-start' : 'row' });
            first = false;
        }
        return out;
    }

    get columnNumbers() {
        return Array.from({ length: this.seatsPerRow }, (_, i) => ({
            n: i + 1,
            className: this.seatsPerRow >= 8 && i + 1 === Math.ceil(this.seatsPerRow / 2) ? 'col col--aisle' : 'col'
        }));
    }

    get hasVip() {
        return (this.vipSeats || []).length > 0;
    }

    handleSeat(event) {
        const label = event.currentTarget.dataset.seat;
        const chosen = new Set(this._selected);
        this.message = undefined;
        if (chosen.has(label)) {
            chosen.delete(label);
        } else if (chosen.size >= this.maxSelect) {
            this.message = `You can pick up to ${this.maxSelect} seats at a time.`;
            return;
        } else {
            chosen.add(label);
        }
        this._selected = [...chosen];
        this.dispatchEvent(new CustomEvent('seatchange', { detail: { selected: [...this._selected] } }));
    }
}
