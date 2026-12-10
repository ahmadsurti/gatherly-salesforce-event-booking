// "Gatherly" app home for organizers: how full each event is, unmet demand, and advice. Data: GatherlyDashboardController.
//
// How it connects
//   Where it is placed: the Lightning app page Gatherly_Home (flexipages/), the first tab of the "Gatherly" app that Event Organizers use.
//   It is also exposed to App Builder (lightning__AppPage, lightning__HomePage). It is not used on the public site.
//   It has no parent or child components; it is a whole screen. Shared pieces: c/gatherlyFonts and c/gatherlyTheme.
//   Apex: GatherlyDashboardController.getDashboard() (read once on load and again on Refresh). It returns the totals (upcoming events, seats
//   filled, capacity, demand, overflow, leads, pending VIP requests), one row per event (events published or started in the last 180 days
//   or in the future, each with demand, advice text and a tone) and one summary per event type (byType). All advice wording and
//   demand percentages are worked out in Apex; this file only formats them.
//   "Demand" is Product2.Total_Demand__c: every seat anyone asked for (booked, VIP, pending, rejected and interested), so it can be larger
//   than the capacity.
//   Navigation (NavigationMixin): clicking an event name opens that Product2 record page; "New event" opens the new-Product2 form.
//   Events: none fired to a parent.
import { LightningElement } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import { loadFonts } from 'c/gatherlyFonts';
import getDashboard from '@salesforce/apex/GatherlyDashboardController.getDashboard';

// Short date such as "12 Dec" for the event rows.
const dateFmt = new Intl.DateTimeFormat('en-IN', { day: 'numeric', month: 'short' });

export default class GatherlyOrganizerDashboard extends NavigationMixin(LightningElement) {
    data; // the whole answer from getDashboard()
    error; // message shown in the red box when loading fails
    loading = true;
    scope = 'upcoming'; // upcoming | past

    connectedCallback() {
        loadFonts(this);
        this.load();
    }

    async load() {
        this.loading = true;
        try {
            this.data = await getDashboard();
            this.error = undefined;
        } catch (e) {
            this.error = e?.body?.message || 'Could not load the dashboard.';
        } finally {
            this.loading = false;
        }
    }

    // The five headline figures across the top. The "People who wanted a seat" tile turns amber when demand beat the seats on offer.
    get tiles() {
        const d = this.data;
        if (!d) return [];
        return [
            { key: 'up', value: d.upcomingEvents, label: 'Upcoming events', sub: 'published and on sale' },
            { key: 'fill', value: `${d.fillPct}%`, label: 'Seats filled', sub: `${d.seatsFilled} of ${d.capacity} seats` },
            {
                key: 'demand',
                value: d.demand,
                label: 'People who wanted a seat',
                sub: d.overflow > 0 ? `${d.overflow} more than we could seat` : 'everyone who asked got a seat',
                accent: d.overflow > 0
            },
            { key: 'leads', value: d.leadsCaptured, label: 'Leads captured', sub: 'from interested lists' },
            { key: 'vip', value: d.pendingRequests, label: 'VIP requests waiting', sub: 'for the approver' }
        ].map((t) => ({ ...t, className: `figure${t.accent ? ' figure--accent' : ''}` }));
    }

    // The Upcoming / Past 6 months tabs (Apex sends about 180 days of past events). `pressed` feeds aria-pressed, which needs text.
    get scopeOptions() {
        return [
            { value: 'upcoming', label: 'Upcoming' },
            { value: 'past', label: 'Past 6 months' }
        ].map((o) => ({ ...o, className: `tab${this.scope === o.value ? ' tab--on' : ''}`, pressed: String(this.scope === o.value) }));
    }

    handleScope(evt) {
        this.scope = evt.currentTarget.dataset.value;
    }

    // One row per event for the chosen tab. The bar's scale is whichever is larger, capacity or demand, so that overflow past the venue's
    // capacity can be drawn: filled seats from the left, a tick at the capacity, and an amber stretch beyond it for demand we could not seat.
    // Past events are listed most recent first.
    get eventRows() {
        if (!this.data) return [];
        const rows = this.data.events.filter((e) => (this.scope === 'past' ? e.isPast : !e.isPast));
        if (this.scope === 'past') rows.reverse();
        return rows.map((e) => {
            const filled = e.booked + e.vip;
            const scale = Math.max(e.capacity, e.demand, 1);
            const pct = (n) => `${Math.round((100 * n) / scale)}%`;
            const overflow = Math.max(0, e.demand - e.capacity);
            const parts = [`${filled} of ${e.capacity} seats filled`];
            if (e.vip) parts.push(`${e.vip} VIP`);
            if (e.pending) parts.push(`${e.pending} seats in VIP requests`);
            if (e.interested) parts.push(`${e.interested} on interested list`);
            return {
                ...e,
                dateLabel: dateFmt.format(new Date(e.startsAt)),
                summary: parts.join(' · '),
                filledStyle: `width:${pct(filled)}`,
                capacityStyle: `left:${pct(e.capacity)}`,
                overflowStyle: `left:${pct(e.capacity)};width:${pct(overflow)}`,
                hasOverflow: overflow > 0,
                demandLabel: `${e.demandPct}%`,
                pillClass: `pill pill--${e.tone}`,
                tagClass: `tag tag--${(e.typeColor || 'Green').toLowerCase()}`
            };
        });
    }

    get hasEventRows() {
        return this.eventRows.length > 0;
    }

    // One card per event type: its demand as a share of the seats offered and a short verdict (100% or more, 70% or more, or below).
    // The type with the highest demand gets the "Most wanted" label.
    get typeCards() {
        if (!this.data) return [];
        const top = Math.max(...this.data.byType.map((t) => t.demandPct), 0);
        return this.data.byType.map((t) => {
            let verdict = 'No events yet';
            if (t.events > 0) {
                if (t.demandPct >= 100) verdict = 'Demand beats seats - run more of these, or bigger';
                else if (t.demandPct >= 70) verdict = 'Healthy demand';
                else verdict = 'Room to grow - promote harder';
            }
            const isTop = t.events > 0 && t.demandPct === top && top > 0;
            return {
                ...t,
                isTop,
                verdict,
                barStyle: `width:${Math.min(100, t.demandPct)}%`,
                className: `type${isTop ? ' type--top' : ''}`,
                tagClass: `tag tag--${(t.typeColor || 'Green').toLowerCase()}`
            };
        });
    }

    // Open the event's own record page in the Salesforce app.
    openRecord(evt) {
        this[NavigationMixin.Navigate]({
            type: 'standard__recordPage',
            attributes: { recordId: evt.currentTarget.dataset.id, actionName: 'view' }
        });
    }

    // Open the standard "New" form for events (Product2; the Gatherly event page layout shows the event fields).
    newEvent() {
        this[NavigationMixin.Navigate]({
            type: 'standard__objectPage',
            attributes: { objectApiName: 'Product2', actionName: 'new' }
        });
    }
}
