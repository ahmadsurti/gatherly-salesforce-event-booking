// One person's ticket, drawn the same way everywhere: on the page the QR code and the email link open (?ticket=<token>), and on the page
// shown right after payment. gatherlySite loads the data (GatherlySiteController.ticket -> GatherlyTicket.Info) and hands it in as `info`.
// Add-to-calendar and directions are plain links built by GatherlyCalendar; the Apple/Outlook one downloads a .ics file.
//
// How it connects
//   Parent: c-gatherly-site only, in two places: the ticket page (opened from the link in the email, ?ticket=<token>) and the "done" page
//   right after payment (the booker's own ticket). It is not exposed to App Builder and calls no Apex itself.
//   Input: `info`, a GatherlyTicket.Info object from Apex. Fields used: eventName, eventStart, eventEnd, reference, guestName, bookedBy, seats,
//   seatLabels (this person's ticket number), venueName, address, isVip, qrRows, googleUrl, icsUrl, mapUrl. The parent only shows this card
//   for a valid ticket; the void and invalid states are handled by the parent.
//   Events: none. The calendar and directions buttons are ordinary links, so no JavaScript runs for them.
import { LightningElement, api } from 'lwc';

const IST = { timeZone: 'Asia/Kolkata' };
const dateFmt = new Intl.DateTimeFormat('en-IN', { ...IST, weekday: 'long', day: 'numeric', month: 'long', year: 'numeric' });
const timeFmt = new Intl.DateTimeFormat('en-IN', { ...IST, hour: 'numeric', minute: '2-digit' });

export default class GatherlyPass extends LightningElement {
    @api info;

    // One line such as "Saturday, 12 December 2026 . 6:30 pm - 9:30 pm IST". All times are shown in India time, whatever the visitor's device says.
    get when() {
        const start = this.info?.eventStart ? new Date(this.info.eventStart) : null;
        if (!start) return '';
        const end = this.info.eventEnd ? ` – ${timeFmt.format(new Date(this.info.eventEnd))}` : '';
        return `${dateFmt.format(start)} · ${timeFmt.format(start)}${end} IST`;
    }
    // The "Booked by" row is shown only when someone else booked this person's ticket.
    get bookedByOther() {
        return Boolean(this.info?.bookedBy) && this.info.bookedBy !== this.info.guestName;
    }
    // Group bookings (more than one ticket) get a note under the card.
    get hasGroup() {
        return this.info?.seats > 1;
    }
    get groupNote() {
        return `This booking has ${this.info.seats} tickets. Each person has their own, sent to the email given for them.`;
    }
    // False when Apex sent no code rows (for example a ticket that is not ready); the template then simply leaves the picture out.
    get hasQr() {
        return Boolean(this.info?.qrRows);
    }
    /** The code is drawn from its rows of 0 and 1: one small vector picture, sharp at any size, nothing to download. */
    get qr() {
        const rows = this.info?.qrRows;
        if (!rows) return '';
        // Each '1' becomes one black unit square in a single SVG path; the white margin of 4 units is the "quiet zone" scanners need.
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
