import { LightningElement, api } from 'lwc';
import { loadStyle } from 'lightning/platformResourceLoader';
import getSeatMap from '@salesforce/apex/GatherlySeatMapController.getSeatMap';

/** Seat map card for Venue and Gatherly Event record pages. Hover a seat to see who booked it. */
export default class GatherlyEventSeatMap extends LightningElement {
    @api recordId;
    data;
    error;
    loading = true;

    connectedCallback() {
        loadStyle(this, 'https://fonts.googleapis.com/css2?family=Comfortaa:wght@300..700&family=Forum&display=swap').catch(() => {});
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

    get isEvent() {
        return this.data && this.data.seatOwners !== undefined && this.data.seatOwners !== null;
    }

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
            out.push({ label: 'VIP seats left', value: `${d.vipSeatsLeft} / ${d.reservedVipSeats}` });
        }
        return out;
    }

    get title() {
        return this.isEvent ? 'Seat map' : 'Seat layout';
    }
}
