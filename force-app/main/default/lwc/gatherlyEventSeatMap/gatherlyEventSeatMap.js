// Seat map card for the Salesforce record pages of a Venue and of a Gatherly event (Product2). Internal staff only; the public site does not use it.
//
// How it connects
//   Where it is placed: record pages in flexipages/ (Gatherly_Event_Product_Page for Product2, Venue_Record_Page for Venue__c). It is exposed to
//   App Builder for those two objects only (lightning__RecordPage).
//   Child: c-gatherly-seat-map, which draws the grid. This component only loads the data, shows the numbers above the grid and passes
//   the data down. It reacts to nothing from the child (the grid is view-only here) and fires no events.
//   Apex: GatherlySeatMapController.getSeatMap(recordId). For a Venue it returns the layout only (rows, seats per row, capacity). For an
//   event it also returns takenSeats, vipSeats, seatOwners (seat label -> "reference . guest name") and the seat counts. The code tells
//   the two apart by the presence of seatOwners (see isEvent).
//   Shared: c/gatherlyFonts (fonts) and c/gatherlyTheme (CSS).
import { LightningElement, api } from 'lwc';
import { loadFonts } from 'c/gatherlyFonts';
import getSeatMap from '@salesforce/apex/GatherlySeatMapController.getSeatMap';

/** Seat map card for Venue and Gatherly Event record pages. Hover a seat to see who booked it. */
export default class GatherlyEventSeatMap extends LightningElement {
    @api recordId; // supplied by the record page: the Id of the Venue or event being viewed
    data; // the GatherlyEventView returned by Apex
    error;
    loading = true;

    connectedCallback() {
        loadFonts(this);
        this.load();
    }

    async load() {
        this.loading = true;
        try {
            this.data = await getSeatMap({ recordId: this.recordId });
            this.error = undefined;
        } catch (e) {
            this.error = e?.body?.message || 'Could not load the seat map.';
        } finally {
            this.loading = false;
        }
    }

    // True for an event record, false for a venue (only events come back with seatOwners).
    get isEvent() {
        return this.data && this.data.seatOwners !== undefined && this.data.seatOwners !== null;
    }

    // The numbers shown above the grid: layout figures for a venue; capacity and fill counts for an event (plus VIP seats given when
    // VIP approvals are on for that event).
    get stats() {
        const d = this.data;
        if (!d) return [];
        if (!this.isEvent) {
            return [
                { label: 'Rows', value: d.rows },
                { label: 'Seats per row', value: d.seatsPerRow },
                { label: 'Capacity', value: d.capacity }
            ];
        }
        const out = [
            { label: 'Capacity', value: d.capacity },
            { label: 'Seats filled', value: d.seatsFilled },
            { label: 'Public seats left', value: d.publicSeatsLeft }
        ];
        if (d.specialRequests) {
            out.push({ label: 'Extra VIP seats given', value: (d.vipSeats || []).length });
        }
        return out;
    }

    get title() {
        return this.isEvent ? 'Seat map' : 'Seat layout';
    }
}
