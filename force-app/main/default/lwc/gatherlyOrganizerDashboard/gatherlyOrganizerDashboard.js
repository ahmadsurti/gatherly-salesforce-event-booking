import { LightningElement } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import { loadStyle } from 'lightning/platformResourceLoader';
import getDashboard from '@salesforce/apex/GatherlyDashboardController.getDashboard';

const dateFmt = new Intl.DateTimeFormat('en-IN', { day: 'numeric', month: 'short' });
const FONTS = 'https://fonts.googleapis.com/css2?family=Comfortaa:wght@300..700&family=Forum&display=swap';

export default class GatherlyOrganizerDashboard extends NavigationMixin(LightningElement) {
    data;
    error;
    loading = true;
    scope = 'upcoming'; // upcoming | past

    connectedCallback() {
        loadStyle(this, FONTS).catch(() => {}); // ponytail: falls back to Georgia/system if blocked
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

    get scopeOptions() {
        return [
            { value: 'upcoming', label: 'Upcoming' },
            { value: 'past', label: 'Past 6 months' }
        ].map((o) => ({ ...o, className: `tab${this.scope === o.value ? ' tab--on' : ''}`, pressed: String(this.scope === o.value) }));
    }

    handleScope(evt) {
        this.scope = evt.currentTarget.dataset.value;
    }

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

    openRecord(evt) {
        this[NavigationMixin.Navigate]({
            type: 'standard__recordPage',
            attributes: { recordId: evt.currentTarget.dataset.id, actionName: 'view' }
        });
    }

    newEvent() {
        this[NavigationMixin.Navigate]({
            type: 'standard__objectPage',
            attributes: { objectApiName: 'Gatherly_Event__c', actionName: 'new' }
        });
    }
}
