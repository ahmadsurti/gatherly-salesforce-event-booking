// The rules behind the home-page filter bar. No screen code here: just "what can be filtered" and "does this event match".
// The filter bar (c-gatherly-filters) draws the chips; the site (c-gatherly-site) calls applyFilters() to pick the events to show.
//
// A filter is a plain object:  { id, field, op, value }
//   list fields (type, city, venue, seats, day, time): op 'any' | 'not',  value = array of option values
//   date:   op 'soon' (lazy: "in the next 2 weeks")  value = { n, unit: 'days'|'weeks'|'months' }
//           op 'on' | 'before' | 'after' (exact)      value = { from: 'YYYY-MM-DD' }
//           op 'between' (exact)                      value = { from, to }
//   price:  op 'free' | 'upto'   value = max price in rupees (upto only)
//   name:   op 'has' | 'hasnot'  value = text
// An unfinished filter (empty list, no date yet, empty text) matches everything, so a half-built chip never hides events.
// Days and times are worked out in India time (Asia/Kolkata), the same clock the site shows.

const TZ = 'Asia/Kolkata';
const dayKeyFmt = new Intl.DateTimeFormat('en-CA', { timeZone: TZ, year: 'numeric', month: '2-digit', day: '2-digit' });
const weekdayFmt = new Intl.DateTimeFormat('en-US', { timeZone: TZ, weekday: 'short' });
const hourFmt = new Intl.DateTimeFormat('en-GB', { timeZone: TZ, hour: 'numeric', hourCycle: 'h23' });
const shownDateFmt = new Intl.DateTimeFormat('en-IN', { timeZone: 'UTC', day: 'numeric', month: 'short' });
const shownYearFmt = new Intl.DateTimeFormat('en-IN', { timeZone: 'UTC', day: 'numeric', month: 'short', year: 'numeric' });

export const FIELDS = [
    { id: 'type', label: 'Type', kind: 'list' },
    { id: 'date', label: 'Date', kind: 'date' },
    { id: 'price', label: 'Price', kind: 'price' },
    { id: 'city', label: 'City', kind: 'list' },
    { id: 'venue', label: 'Venue', kind: 'list' },
    { id: 'seats', label: 'Availability', kind: 'list' },
    { id: 'day', label: 'Day', kind: 'list' },
    { id: 'time', label: 'Time of day', kind: 'list' },
    { id: 'name', label: 'Name', kind: 'text' }
];
export const UNITS = [
    { value: 'days', label: 'days' },
    { value: 'weeks', label: 'weeks' },
    { value: 'months', label: 'months' }
];
export const QUICK_RANGES = [
    { label: 'Next 7 days', n: 7, unit: 'days' },
    { label: 'Next 2 weeks', n: 2, unit: 'weeks' },
    { label: 'Next month', n: 1, unit: 'months' },
    { label: 'Next 3 months', n: 3, unit: 'months' }
];
const FIXED = {
    seats: [
        { value: 'open', label: 'Seats available' },
        { value: 'vip', label: 'VIP seats open' },
        { value: 'soldout', label: 'Sold out' }
    ],
    day: ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'].map((d) => ({ value: d, label: d })),
    time: [
        { value: 'morning', label: 'Morning', hint: 'before 12' },
        { value: 'afternoon', label: 'Afternoon', hint: '12 to 5' },
        { value: 'evening', label: 'Evening', hint: 'after 5' }
    ]
};
const FROM_EVENTS = { type: 'eventType', city: 'city', venue: 'venueName' };
const OPS = {
    list: [
        { value: 'any', label: 'is any of' },
        { value: 'not', label: 'is not' }
    ],
    date: [
        { value: 'soon', label: 'in the next' },
        { value: 'on', label: 'on' },
        { value: 'before', label: 'before' },
        { value: 'after', label: 'after' },
        { value: 'between', label: 'between' }
    ],
    price: [
        { value: 'free', label: 'is' },
        { value: 'upto', label: 'up to' }
    ],
    text: [
        { value: 'has', label: 'contains' },
        { value: 'hasnot', label: 'does not contain' }
    ]
};

export const fieldOf = (id) => FIELDS.find((f) => f.id === id);
let counter = 0;
export const newId = () => 'f' + ++counter;

export function defaultFilter(field) {
    const kind = fieldOf(field).kind;
    const base = { id: newId(), field };
    if (kind === 'list') return { ...base, op: 'any', value: [] };
    if (kind === 'date') return { ...base, op: 'soon', value: { n: 2, unit: 'weeks' } };
    if (kind === 'price') return { ...base, op: 'free', value: 0 };
    return { ...base, op: 'has', value: '' };
}

/** Options for a list field. Type, city and venue come from the events themselves (with how many each has). */
export function optionsFor(field, events) {
    if (FIXED[field]) return FIXED[field];
    const counts = new Map();
    for (const e of events) {
        const v = e[FROM_EVENTS[field]];
        if (v) counts.set(v, (counts.get(v) || 0) + 1);
    }
    return [...counts].sort((a, b) => a[0].localeCompare(b[0])).map(([value, count]) => ({ value, label: value, count }));
}

export const operatorsFor = (filter) => OPS[fieldOf(filter.field).kind];

// ---- dates (all as 'YYYY-MM-DD' strings, which compare correctly as text)
export const dayKey = (date) => dayKeyFmt.format(date);
export function addDays(key, n) {
    const d = new Date(key + 'T00:00:00Z');
    d.setUTCDate(d.getUTCDate() + n);
    return d.toISOString().slice(0, 10);
}
export function addMonths(key, n) {
    const [y, m, day] = key.split('-').map(Number);
    const last = new Date(Date.UTC(y, m - 1 + n + 1, 0)).getUTCDate(); // last day of the target month, so Jan 31 + 1 month = Feb 28
    return new Date(Date.UTC(y, m - 1 + n, Math.min(day, last))).toISOString().slice(0, 10);
}
const untilKey = (today, { n, unit }) => (unit === 'months' ? addMonths(today, n) : addDays(today, unit === 'weeks' ? 7 * n : n));

// ---- is the filter finished enough to use?
export function isActive(f) {
    const v = f.value;
    switch (fieldOf(f.field).kind) {
        case 'list':
            return v.length > 0;
        case 'date':
            if (f.op === 'soon') return v.n > 0;
            return Boolean(v.from) && (f.op !== 'between' || Boolean(v.to));
        case 'price':
            return f.op === 'free' || v > 0;
        default:
            return String(v).trim() !== '';
    }
}

const availability = (e) => {
    const vip = e.isFull && e.specialRequests && e.vipSeatsLeft > 0;
    if (vip) return ['vip'];
    return e.isFull ? ['soldout'] : ['open'];
};
const timeOfDay = (date) => {
    const h = Number(hourFmt.format(date));
    if (h < 12) return 'morning';
    return h < 17 ? 'afternoon' : 'evening';
};

/** Does one event pass one filter? `today` is today's 'YYYY-MM-DD' in India time. */
export function matches(e, f, today) {
    if (!isActive(f)) return true;
    const when = new Date(e.startsAt);
    const v = f.value;
    switch (f.field) {
        case 'date': {
            const k = dayKey(when);
            if (f.op === 'soon') return k >= today && k <= untilKey(today, v);
            if (f.op === 'on') return k === v.from;
            if (f.op === 'before') return k < v.from;
            if (f.op === 'after') return k > v.from;
            const [a, b] = v.from <= v.to ? [v.from, v.to] : [v.to, v.from];
            return k >= a && k <= b;
        }
        case 'price':
            return f.op === 'free' ? !e.ticketPrice : (e.ticketPrice || 0) <= v;
        case 'name': {
            const found = (e.name || '').toLowerCase().includes(String(v).trim().toLowerCase());
            return f.op === 'has' ? found : !found;
        }
        default: {
            const mine = {
                seats: () => availability(e),
                day: () => [weekdayFmt.format(when)],
                time: () => [timeOfDay(when)]
            }[f.field]?.() || [e[FROM_EVENTS[f.field]]];
            const hit = mine.some((m) => v.includes(m));
            return f.op === 'any' ? hit : !hit;
        }
    }
}

export function applyFilters(events, filters, now = new Date()) {
    const today = dayKey(now);
    const live = filters.filter(isActive);
    return live.length ? events.filter((e) => live.every((f) => matches(e, f, today))) : events;
}

// ---- words for the chip
export const opLabel = (f) => {
    const kind = fieldOf(f.field).kind;
    if (kind === 'list' && f.value.length > 1) return f.op === 'any' ? 'is any of' : 'is none of';
    if (kind === 'list' && f.op === 'any') return 'is';
    return OPS[kind].find((o) => o.value === f.op).label;
};
// the year is shown only when it is not this year
const prettyDay = (key) => (key ? (key.slice(0, 4) === dayKey(new Date()).slice(0, 4) ? shownDateFmt : shownYearFmt).format(new Date(key + 'T00:00:00Z')) : 'pick a date');
const plural = (n, unit) => (n === 1 ? unit.slice(0, -1) : unit);
export function valueLabel(f, events = []) {
    const v = f.value;
    switch (fieldOf(f.field).kind) {
        case 'list':
            if (!v.length) return 'choose';
            if (v.length > 1) return v.length + ' selected';
            return (optionsFor(f.field, events).find((o) => o.value === v[0]) || { label: v[0] }).label;
        case 'date':
            if (f.op === 'soon') return `${v.n || '?'} ${plural(v.n, v.unit)}`;
            if (f.op !== 'between') return prettyDay(v.from);
            return v.from || v.to ? `${prettyDay(v.from)} to ${prettyDay(v.to)}` : 'pick dates';
        case 'price':
            if (f.op === 'free') return 'Free';
            return v > 0 ? '₹' + v : 'amount';
        default:
            return v ? `"${v}"` : 'type a word';
    }
}
