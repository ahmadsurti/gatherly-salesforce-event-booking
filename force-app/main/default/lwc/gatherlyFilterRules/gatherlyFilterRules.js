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
//
// Where this fits: it is a plain ES module with no Lightning imports, so it is used in two places and checked outside Salesforce.
//   - c-gatherly-filters imports FIELDS, UNITS, QUICK_RANGES, defaultFilter, optionsFor, operatorsFor, isActive, opLabel and valueLabel
//     to draw the chips and menus.
//   - c-gatherly-site imports applyFilters to decide which events to list.
//   - scripts/check-filter-rules.mjs imports it directly in Node: run `node scripts/check-filter-rules.mjs` after any change here.
// The event objects it reads come from GatherlySiteController (fields used: startsAt, ticketPrice, name, isFull, specialRequests,
// eventType, city, venueName). Filters on different fields combine with AND; the values inside one list filter combine with OR.

// Every formatter below pins a time zone so that "today", "Saturday" and "evening" mean the same for every visitor, whatever their device clock says.
const TZ = 'Asia/Kolkata';
const dayKeyFmt = new Intl.DateTimeFormat('en-CA', { timeZone: TZ, year: 'numeric', month: '2-digit', day: '2-digit' });
const weekdayFmt = new Intl.DateTimeFormat('en-US', { timeZone: TZ, weekday: 'short' });
const hourFmt = new Intl.DateTimeFormat('en-GB', { timeZone: TZ, hour: 'numeric', hourCycle: 'h23' });
// The two formatters below only print a chip label from a 'YYYY-MM-DD' key. The key is read as midnight UTC, so they use UTC to avoid shifting the day.
const shownDateFmt = new Intl.DateTimeFormat('en-IN', { timeZone: 'UTC', day: 'numeric', month: 'short' });
const shownYearFmt = new Intl.DateTimeFormat('en-IN', { timeZone: 'UTC', day: 'numeric', month: 'short', year: 'numeric' });

// The fields a visitor can filter by, in the order the "Add filter" menu lists them. `kind` decides which operators (OPS) and which
// value shape the field uses: list (array of option values), date, price (number) or text (string).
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
// Units for the lazy date filter ("in the next 2 weeks").
export const UNITS = [
    { value: 'days', label: 'days' },
    { value: 'weeks', label: 'weeks' },
    { value: 'months', label: 'months' }
];
// One-click presets shown with the lazy date filter.
export const QUICK_RANGES = [
    { label: 'Next 7 days', n: 7, unit: 'days' },
    { label: 'Next 2 weeks', n: 2, unit: 'weeks' },
    { label: 'Next month', n: 1, unit: 'months' },
    { label: 'Next 3 months', n: 3, unit: 'months' }
];
// Options that never change, so they do not depend on which events exist. The other list fields (type, city, venue) are built from
// the events themselves in optionsFor().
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
// Which property of an event object each event-based list field reads.
const FROM_EVENTS = { type: 'eventType', city: 'city', venue: 'venueName' };
// The operators offered for each kind of field. `value` is stored in the filter; `label` is the word shown in the chip and operator menu.
// Date and price operators are also read in matches() and defaultFilter(), so keep the three in step.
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

// Look up a field definition by id, and make a unique id for each new chip (the component uses it as the list key).
export const fieldOf = (id) => FIELDS.find((f) => f.id === id);
let counter = 0;
export const newId = () => 'f' + ++counter;

// A new chip starts with a sensible default operator and an empty or neutral value. List and text chips are empty (so unfinished and
// matching everything); date starts as "in the next 2 weeks"; price starts as "Free".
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

// The operators allowed for this filter's field.
export const operatorsFor = (filter) => OPS[fieldOf(filter.field).kind];

// ---- dates (all as 'YYYY-MM-DD' strings, which compare correctly as text)
// dayKey turns a Date into that string for the India calendar day.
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
// The last day (inclusive) covered by "in the next n units", counted from today. Months use addMonths so month lengths are respected.
const untilKey = (today, { n, unit }) => (unit === 'months' ? addMonths(today, n) : addDays(today, unit === 'weeks' ? 7 * n : n));

// ---- is the filter finished enough to use?
// An unfinished filter returns false here and is skipped by matches() and applyFilters(), so a half-built chip never empties the list.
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

// Availability words for one event. VIP seats are open only when the event is full AND VIP requests (specialRequests) are switched on;
// the three values are mutually exclusive: vip, soldout or open.
const availability = (e) => {
    const vip = e.isFull && e.specialRequests;
    if (vip) return ['vip'];
    return e.isFull ? ['soldout'] : ['open'];
};
// Morning is before 12:00, afternoon 12:00 to 16:59, evening from 17:00 (India time), matching the hints in FIXED.time.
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
            // 'between': the two dates may be entered in either order, so sort them first.
            const [a, b] = v.from <= v.to ? [v.from, v.to] : [v.to, v.from];
            return k >= a && k <= b;
        }
        case 'price':
            // Free means no ticket price at all; 'upto' includes the price itself.
            return f.op === 'free' ? !e.ticketPrice : (e.ticketPrice || 0) <= v;
        case 'name': {
            const found = (e.name || '').toLowerCase().includes(String(v).trim().toLowerCase());
            return f.op === 'has' ? found : !found;
        }
        default: {
            // List fields: collect the event's own value(s) for this field, then see whether any is among the chosen ones.
            // 'any' keeps events that match, 'not' keeps events that do not.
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

// Returns the events that pass every finished filter (AND). With no finished filter the original array is returned unchanged.
// `now` is a parameter only so the check script can fix "today".
export function applyFilters(events, filters, now = new Date()) {
    const today = dayKey(now);
    const live = filters.filter(isActive);
    return live.length ? events.filter((e) => live.every((f) => matches(e, f, today))) : events;
}

// ---- words for the chip
// The operator word: with several list values it reads "is any of" / "is none of", with one value just "is".
export const opLabel = (f) => {
    const kind = fieldOf(f.field).kind;
    if (kind === 'list' && f.value.length > 1) return f.op === 'any' ? 'is any of' : 'is none of';
    if (kind === 'list' && f.op === 'any') return 'is';
    return OPS[kind].find((o) => o.value === f.op).label;
};
// the year is shown only when it is not this year
const prettyDay = (key) => (key ? (key.slice(0, 4) === dayKey(new Date()).slice(0, 4) ? shownDateFmt : shownYearFmt).format(new Date(key + 'T00:00:00Z')) : 'pick a date');
// "1 month", "2 months".
const plural = (n, unit) => (n === 1 ? unit.slice(0, -1) : unit);
// The value text shown on the chip, or a prompt such as "choose" while the filter is unfinished. `events` is needed only to look up
// the label of a single chosen type, city or venue.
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
