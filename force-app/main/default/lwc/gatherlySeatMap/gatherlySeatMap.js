// Reusable seat grid (presentation only): it draws the seats it is given and, when `selectable`, lets the user pick some. It loads no data.
//
// How it connects
//   Parent: c-gatherly-event-seat-map (Venue and event record pages in Salesforce), which passes the data from
//   GatherlySeatMapController.getSeatMap. The public site (gatherlySite) does not use it. It has no child components and calls no Apex.
//   Inputs (@api): rows, seatsPerRow, takenSeats (labels like "A3"), vipSeats (the extra VIP labels placed in back rows), seatOwners
//   (label -> text for the hover title, internal pages only), selectable, maxSelect, stageLabel, selected.
//   Event fired: `seatchange`, detail { selected: [labels] }, only when `selectable` is true and the user picks or drops a seat. The
//   record pages leave `selectable` off, so nothing fires there; the parent would have to listen for it if selection is ever used.
import { LightningElement, api } from 'lwc';

// Row letters run A to Z, then continue with two letters (see rowLabel).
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

    _selected = []; // labels the user has picked, kept as a private copy so the parent's array is never changed
    message; // shown below the grid, e.g. when the user tries to pick more than maxSelect seats

    @api
    get selected() {
        return this._selected;
    }
    set selected(value) {
        this._selected = value ? [...value] : [];
    }

    // The rows to draw: each seat gets a state (open, taken, chosen, vip, vip-taken), a hover title and a CSS class. Normal rows come first; the
    // extra VIP rows (labels beyond the venue's last row) are added after them.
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
                // only a free, non-VIP seat can be clicked, and only when the grid is selectable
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

    // The seat numbers printed above the grid; the middle column gets the aisle class so it lines up with the aisle gap in each row.
    get columnNumbers() {
        return Array.from({ length: this.seatsPerRow }, (_, i) => ({
            n: i + 1,
            className: this.seatsPerRow >= 8 && i + 1 === Math.ceil(this.seatsPerRow / 2) ? 'col col--aisle' : 'col'
        }));
    }

    get hasVip() {
        return (this.vipSeats || []).length > 0;
    }

    // Pick or drop one seat, up to maxSelect, then tell the parent.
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
