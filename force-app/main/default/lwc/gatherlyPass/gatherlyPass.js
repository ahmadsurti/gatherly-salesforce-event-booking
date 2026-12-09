// One person's ticket, drawn the same way everywhere: on the page the QR code and the email link open (?ticket=<token>), and on the page
// shown right after payment. gatherlySite loads the data (GatherlySiteController.ticket -> GatherlyTicket.Info) and hands it in as `info`.
// Add-to-calendar and directions are plain links built by GatherlyCalendar; the Apple/Outlook one downloads a .ics file.
import { LightningElement, api } from 'lwc';

const IST = { timeZone: 'Asia/Kolkata' };
const dateFmt = new Intl.DateTimeFormat('en-IN', { ...IST, weekday: 'long', day: 'numeric', month: 'long', year: 'numeric' });
const timeFmt = new Intl.DateTimeFormat('en-IN', { ...IST, hour: 'numeric', minute: '2-digit' });

export default class GatherlyPass extends LightningElement {
    @api info;

    get when() {
        const start = this.info?.eventStart ? new Date(this.info.eventStart) : null;
        if (!start) return '';
        const end = this.info.eventEnd ? ` – ${timeFmt.format(new Date(this.info.eventEnd))}` : '';
        return `${dateFmt.format(start)} · ${timeFmt.format(start)}${end} IST`;
    }
    get bookedByOther() {
        return Boolean(this.info?.bookedBy) && this.info.bookedBy !== this.info.guestName;
    }
    get hasGroup() {
        return this.info?.seats > 1;
    }
    get groupNote() {
        return `This booking has ${this.info.seats} tickets. Each person has their own, sent to the email given for them.`;
    }
    get hasQr() {
        return Boolean(this.info?.qrRows);
    }
    /** The code is drawn from its rows of 0 and 1: one small vector picture, sharp at any size, nothing to download. */
    get qr() {
        const rows = this.info?.qrRows;
        if (!rows) return '';
        const edge = rows.length + 8; // 4 blank modules on every side
        const cells = [];
        rows.forEach((row, y) => {
            for (let x = 0; x < row.length; x++) {
                if (row[x] === '1') cells.push(`M${x + 4} ${y + 4}h1v1h-1z`);
            }
        });
        const svg = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${edge} ${edge}" shape-rendering="crispEdges"><rect width="${edge}" height="${edge}" fill="#fff"/><path d="${cells.join('')}"/></svg>`;
        return `data:image/svg+xml;charset=utf-8,${encodeURIComponent(svg)}`;
    }
}
