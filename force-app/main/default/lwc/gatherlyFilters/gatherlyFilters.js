// The filter bar on the home page: a row of chips ("Date  in the next  2 weeks"), each editable, plus "+ Add filter".
// It holds the filters and draws them. The rules (what a filter means) live in c/gatherlyFilterRules.
// The parent (c-gatherly-site) passes `events` and `shown` (how many pass), and listens for `change` (detail = the filters).
//
// How it connects
//   Placed by: c-gatherly-site only (the public Experience Cloud site, home page). It is not exposed to App Builder and calls no Apex.
//   The component keeps the list of filters itself and never filters events. On every edit it fires `change`; the site then calls
//   applyFilters() from c/gatherlyFilterRules and passes the number of matches back in as `shown`.
//
// Inputs (@api)
//   events  the full list of event objects, used only to build the option lists (types, cities, venues) and to label chips.
//   shown   how many events currently pass the filters, used for the button text "Showing 3 of 12 events".
//   docked  false = "hero mode": the bar sits in the home hero under the headline.
//           true  = "docked mode": the site has scrolled past the hero and floats the bar at the bottom of the screen as separate pills
//           (the site decides when, in gatherlySite.js updateBarDock, and positions the element in gatherlySite.css).
//           The only differences inside this component are the CSS class (barClass), the lime button (a back-to-top arrow while docked),
//           and the direction menus open (upward while docked, see placeMenus).
//   clear() public method: removes every filter. The site calls it from its "no events match" message.
//
// Events fired (plain CustomEvents: they do not bubble and are not composed, so only the parent that placed the element hears them)
//   change  detail = the whole filters array after every edit. Bar-owned state; the parent should treat the array as read-only.
//   more    the lime "N events" button was pressed in hero mode; the site scrolls down to the event list.
//   top     the arrow button was pressed in docked mode; the site scrolls back to the top.
//
// The filter object (created by defaultFilter() in c/gatherlyFilterRules):  { id, field, op, value }
//   id     unique key for the chip, e.g. 'f3'
//   field  'type' | 'date' | 'price' | 'city' | 'venue' | 'seats' | 'day' | 'time' | 'name'
//   op     the operator, e.g. 'any' / 'not' for lists, 'soon' / 'on' / 'before' / 'after' / 'between' for dates, 'free' / 'upto', 'has' / 'hasnot'
//   value  its shape depends on the field kind: array of option values (lists), { n, unit } or { from, to } (dates), a number (price), text.
// The full table of shapes is at the top of c/gatherlyFilterRules.
import { LightningElement, api } from 'lwc';
import {
    FIELDS,
    UNITS,
    QUICK_RANGES,
    defaultFilter,
    fieldOf,
    isActive,
    opLabel,
    operatorsFor,
    optionsFor,
    valueLabel
} from 'c/gatherlyFilterRules';

// one small line icon per field (24x24, drawn with a stroke). The text is an SVG path, used in the template as <path d={c.icon}>.
const ICONS = {
    type: 'M20.6 13.4l-7.2 7.2a2 2 0 01-2.8 0L3 13V3h10l7.6 7.6a2 2 0 010 2.8zM7.5 7.5h.01',
    date: 'M7 3v4M17 3v4M4 9h16M5 5h14a1 1 0 011 1v13a1 1 0 01-1 1H5a1 1 0 01-1-1V6a1 1 0 011-1z',
    price: 'M7 5h10M7 9h10M7 5c5 0 7 2 7 4s-2 4-7 4l7 6',
    city: 'M12 21s-6-5.3-6-10a6 6 0 1112 0c0 4.7-6 10-6 10zM12 11.5h.01',
    venue: 'M4 21V5l8-2 8 2v16M9 21v-5h6v5M8 9h.01M12 9h.01M16 9h.01',
    seats: 'M6 11V6a2 2 0 012-2h8a2 2 0 012 2v5M4 11h16v5H4zM6 16v4M18 16v4',
    day: 'M12 8a4 4 0 100 8 4 4 0 000-8zM12 2v2M12 20v2M2 12h2M20 12h2',
    time: 'M12 3a9 9 0 100 18 9 9 0 000-18zM12 7v5l3 2',
    name: 'M11 4a7 7 0 100 14 7 7 0 000-14zM21 21l-5-5'
};
// The grey help text beside each field name in the "Add filter" menu.
const HINTS = {
    type: 'Meetup, dinner, workshop',
    date: 'Next 2 weeks, or exact dates',
    price: 'Free, or within a budget',
    city: 'Where it happens',
    venue: 'Which hall',
    seats: 'Open, VIP, sold out',
    day: 'Weekends, Fridays',
    time: 'Morning to evening',
    name: 'Words in the title'
};
const BUDGETS = [200, 500, 1000, 2000]; // quick-pick amounts (rupees) for the "Up to a budget" price filter
const LONG_LIST = 6; // lists longer than this get a search box

// Small helpers for the template: the CSS class of a menu row, and aria attribute text.
const on = (flag) => 'item' + (flag ? ' item--on' : '');
const tf = (flag) => (flag ? 'true' : 'false'); // aria attributes want text, not booleans

export default class GatherlyFilters extends LightningElement {
    @api events = [];
    @api shown = 0;
    @api docked = false; // the page floats the bar at the bottom of the screen once the visitor has scrolled past it

    filters = []; // the filter objects described above; always replaced, never edited in place (see set())
    open = null; // { id, part: 'op' | 'val' } while a chip menu is open
    addOpen = false; // the "Add filter" field menu is open
    search = '';
    inside = false; // set by clicks on the bar, so a click anywhere else can close the menus

    /** Remove every filter (the site calls this from its "no events match" message). */
    @api clear() {
        this.set([]);
    }

    // Menus close when the visitor clicks anywhere else on the page. Clicks on the bar set `inside` first (markInside runs on the
    // section's click, which fires before this document listener), so only clicks outside the bar reach closeMenus().
    connectedCallback() {
        this.away = () => {
            if (!this.inside) this.closeMenus();
            this.inside = false;
        };
        document.addEventListener('click', this.away);
    }
    // Remove the page-level listener, or it would stay behind after the bar is removed from the page.
    disconnectedCallback() {
        document.removeEventListener('click', this.away);
    }
    markInside() {
        this.inside = true;
    }
    handleKey(evt) {
        if (evt.key === 'Escape') this.closeMenus();
    }
    closeMenus() {
        this.open = null;
        this.addOpen = false;
    }

    // ---- state changes: always build a new array, then tell the parent
    // The one place filters change. A new array (not a mutated one) makes LWC re-render and gives the parent a fresh value in `change`.
    set(filters) {
        this.filters = filters;
        this.dispatchEvent(new CustomEvent('change', { detail: filters }));
    }
    update(id, patch) {
        this.set(this.filters.map((f) => (f.id === id ? { ...f, ...patch } : f)));
    }
    find(id) {
        return this.filters.find((f) => f.id === id);
    }
    idOf(evt) {
        return evt.currentTarget.dataset.id;
    }

    // ---- what the template draws
    // One plain object per filter holding everything the template needs for that chip (labels, which menu is open, the options with
    // their checked state, ...). LWC templates cannot call functions, so all of it is worked out here.
    get chips() {
        return this.filters.map((f) => {
            const kind = fieldOf(f.field).kind;
            const v = f.value;
            const here = this.open && this.open.id === f.id ? this.open.part : '';
            const soon = f.op === 'soon';
            const chip = {
                id: f.id,
                icon: ICONS[f.field],
                fieldLabel: fieldOf(f.field).label,
                opLabel: opLabel(f),
                valueLabel: valueLabel(f, this.events),
                removeLabel: 'Remove ' + fieldOf(f.field).label + ' filter',
                opOpen: here === 'op',
                valOpen: here === 'val',
                opAria: tf(here === 'op'),
                valAria: tf(here === 'val'),
                ops: operatorsFor(f).map((o) => ({ ...o, checked: tf(o.value === f.op), className: on(o.value === f.op) })),
                isList: kind === 'list',
                isDate: kind === 'date',
                isPrice: kind === 'price',
                isText: kind === 'text'
            };
            // list fields: checkbox rows, with a search box when there are many options
            if (kind === 'list') {
                const all = optionsFor(f.field, this.events);
                const q = this.search.trim().toLowerCase();
                const options = all.filter((o) => !q || o.label.toLowerCase().includes(q));
                chip.showSearch = all.length > LONG_LIST;
                chip.noOptions = options.length === 0;
                chip.options = options.map((o) => ({
                    ...o,
                    hint: o.count || o.hint || '',
                    checked: tf(v.includes(o.value)),
                    className: on(v.includes(o.value))
                }));
            }
            // date: "Roughly" (op 'soon', shows quick ranges and a number + unit) or "Exactly" (on / before / after / between, shows date pickers)
            if (kind === 'date') {
                chip.isSoon = soon;
                chip.isExact = !soon;
                chip.roughAria = tf(soon);
                chip.exactAria = tf(!soon);
                chip.roughClass ='seg__btn' + (soon ? ' seg__btn--on' : '');
                chip.exactClass = 'seg__btn' + (soon ? '' : ' seg__btn--on');
                chip.ranges = QUICK_RANGES.map((r) => ({
                    ...r,
                    className: 'pill' + (soon && v.n === r.n && v.unit === r.unit ? ' pill--on' : '')
                }));
                chip.n = soon ? v.n || '' : '';
                chip.units = UNITS.map((u) => ({ ...u, selected: soon && u.value === v.unit }));
                chip.exactOps = operatorsFor(f)
                    .filter((o) => o.value !== 'soon')
                    .map((o) => ({ ...o, className: 'pill' + (o.value === f.op ? ' pill--on' : '') }));
                chip.isBetween = f.op === 'between';
                chip.fromLabel = { on: 'Date', before: 'Before', after: 'After', between: 'From' }[f.op];
                chip.from = soon ? '' : v.from || '';
                chip.to = soon ? '' : v.to || '';
            }
            // price: "Free only", or "Up to a budget" with a number box and quick amounts
            if (kind === 'price') {
                chip.isFree = f.op === 'free';
                chip.isUpTo = f.op === 'upto';
                chip.freeAria = tf(chip.isFree);
                chip.upToAria = tf(chip.isUpTo);
                chip.freeClass = on(chip.isFree);
                chip.upToClass = on(chip.isUpTo);
                chip.amount = chip.isUpTo && v > 0 ? v : '';
                chip.budgets = BUDGETS.map((b) => ({ amount: b, label: '₹' + b, className: 'pill' + (chip.isUpTo && v === b ? ' pill--on' : '') }));
            }
            if (kind === 'text') chip.text = v;
            return chip;
        });
    }

    // Fields not yet used: each field can have only one chip, so a chosen field leaves the "Add filter" menu.
    get addFields() {
        const used = new Set(this.filters.map((f) => f.field));
        return FIELDS.filter((f) => !used.has(f.id)).map((f) => ({ id: f.id, label: f.label, icon: ICONS[f.id], hint: HINTS[f.id] }));
    }
    get noFieldsLeft() {
        return this.addFields.length === 0;
    }
    get addOpenAria() {
        return tf(this.addOpen);
    }
    // The pill reads "Add filter" when empty and just "Add" once there are chips, to save width.
    get addLabel() {
        return this.filters.length ? 'Add' : 'Add filter';
    }
    get hasFilters() {
        return this.filters.length > 0;
    }
    // Text of the lime button: "12 events" with no active filter, "Showing 3 of 12 events" with one. Empty (button hidden) until events load.
    get countText() {
        const total = this.events.length;
        if (!total) return '';
        return this.filters.some(isActive) ? `Showing ${this.shown} of ${total} events` : `${total} event${total === 1 ? '' : 's'}`;
    }

    // ---- chip menus
    // Open or close one part of a chip (data-part is 'op' for the operator menu, 'val' for the value editor). Only one menu is open at a time.
    toggleMenu(evt) {
        const id = this.idOf(evt);
        const part = evt.currentTarget.dataset.part;
        const same = this.open && this.open.id === id && this.open.part === part;
        this.open = same ? null : { id, part };
        this.addOpen = false;
        this.search = '';
    }
    removeFilter(evt) {
        this.closeMenus();
        this.set(this.filters.filter((f) => f.id !== this.idOf(evt)));
    }
    clearAll() {
        this.closeMenus();
        this.set([]);
    }

    /** Change the operator. The value changes shape with it (e.g. "in the next" holds a number, "between" holds two dates). */
    pickOp(evt) {
        const f = this.find(this.idOf(evt));
        const op = evt.currentTarget.dataset.op;
        const kind = fieldOf(f.field).kind;
        let value = f.value;
        if (kind === 'date') {
            const prev = f.op === 'soon' ? {} : f.value;
            value = op === 'soon' ? { n: 2, unit: 'weeks' } : { from: prev.from || '', to: op === 'between' ? prev.to || '' : undefined };
        }
        if (kind === 'price') value = op === 'free' ? 0 : f.op === 'upto' ? f.value : 500;
        if (this.open && this.open.part === 'op') this.open = null; // the operator menu closes; an editor stays open
        this.update(f.id, { op, value });
    }

    // ---- list editor
    // Tick or untick one option: the value array gains or loses that option.
    onSearch(evt) {
        this.search = evt.target.value;
    }
    toggleOption(evt) {
        const f = this.find(this.idOf(evt));
        const v = evt.currentTarget.dataset.value;
        this.update(f.id, { value: f.value.includes(v) ? f.value.filter((x) => x !== v) : [...f.value, v] });
    }

    // ---- date editor: "Roughly" (in the next N days/weeks/months) or "Exactly" (on, before, after, between)
    // Switch between Roughly and Exactly. Each mode starts from a clean default value, because the two modes store different shapes.
    pickMode(evt) {
        const f = this.find(this.idOf(evt));
        const soon = evt.currentTarget.dataset.mode === 'soon';
        if (soon === (f.op === 'soon')) return;
        this.update(f.id, soon ? { op: 'soon', value: { n: 2, unit: 'weeks' } } : { op: 'on', value: { from: '' } });
    }
    // A quick range pill ("Next 7 days"): data-n and data-unit come from QUICK_RANGES.
    pickRange(evt) {
        const { n, unit } = evt.currentTarget.dataset;
        this.update(this.idOf(evt), { value: { n: Number(n), unit } });
    }
    onUnit(evt) {
        const f = this.find(this.idOf(evt));
        this.update(f.id, { value: { ...f.value, unit: evt.target.value } });
    }
    // The date pickers: data-which is 'from' or 'to'. Values are 'YYYY-MM-DD' strings.
    onDate(evt) {
        const f = this.find(this.idOf(evt));
        this.update(f.id, { value: { ...f.value, [evt.target.dataset.which]: evt.target.value } });
    }

    /** One handler for the two number boxes: "in the next [n]" (date) and "up to rupees [n]" (price). */
    onAmount(evt) {
        const f = this.find(this.idOf(evt));
        const num = Math.max(0, parseInt(evt.target.value, 10) || 0);
        // negative or non-numeric input becomes 0 (an unfinished filter, which matches everything); the date count is capped at 60
        this.update(f.id, { value: f.field === 'date' ? { ...f.value, n: Math.min(num, 60) } : num });
    }
    pickBudget(evt) {
        this.update(this.idOf(evt), { value: Number(evt.currentTarget.dataset.amount) });
    }
    onText(evt) {
        this.update(this.idOf(evt), { value: evt.target.value });
    }

    // ---- adding filters
    // Open or close the "Add filter" field menu.
    toggleAdd() {
        this.addOpen = !this.addOpen;
        this.open = null;
    }
    // Add a new chip for the chosen field with its default value and open its editor straight away.
    pickField(evt) {
        const f = defaultFilter(evt.currentTarget.dataset.field);
        this.addOpen = false;
        this.open = { id: f.id, part: 'val' }; // open its editor straight away
        this.search = '';
        this.set([...this.filters, f]);
    }
    // Runs after every render, which is when a menu has just appeared, so its position can be measured and corrected.
    renderedCallback() {
        this.placeMenus();
    }

    /**
     * Keep every open menu inside the screen, on any screen size. A menu starts below its chip (above it when the bar floats at the bottom)
     * and left-aligned to it; here it is moved sideways if it would run off an edge, flipped to the roomier side if it does not fit, and
     * given a scroll if even that side is too short. On phones the CSS makes menus a bottom sheet instead, which needs nothing.
     */
    placeMenus() {
        const EDGE = 12; // minimum gap (px) kept between a menu and the screen edge
        this.template.querySelectorAll('.menu').forEach((m) => {
            // Phones (max-width 560px): the CSS already makes the menu position: fixed as a bottom sheet, so there is nothing to place.
            if (getComputedStyle(m).position === 'fixed') return;
            // Clear what an earlier pass set, so the menu is measured at its natural spot (below its chip, left edges aligned).
            m.style.left = '';
            m.style.top = '';
            m.style.bottom = '';
            m.style.maxHeight = '';
            const chip = m.parentElement.getBoundingClientRect(); // the .chipwrap that holds the chip and its menu
            const wide = m.getBoundingClientRect();
            // Sideways: shift left if it runs off the right edge, then right if that pushed it off the left edge.
            let dx = 0;
            if (wide.right > window.innerWidth - EDGE) dx = window.innerWidth - EDGE - wide.right;
            if (wide.left + dx < EDGE) dx = EDGE - wide.left;
            m.style.left = `${dx}px`;
            // Vertical room on each side of the chip (8px is the gap between chip and menu).
            const roomBelow = window.innerHeight - chip.bottom - 8 - EDGE;
            const roomAbove = chip.top - 8 - EDGE;
            const height = m.offsetHeight;
            // Open upward when: docked, unless it does not fit above and there is more room below; hero mode, only when it does not fit
            // below and there is more room above. The bar floats at the bottom of the screen when docked, so up is the natural direction there.
            const up = this.docked ? !(height > roomAbove && roomBelow > roomAbove) : height > roomBelow && roomAbove > roomBelow;
            if (up) {
                m.style.top = 'auto';
                m.style.bottom = 'calc(100% + 8px)';
            }
            // If even the chosen side is too short, limit the height to it (never below 120px) and let the menu scroll.
            m.style.maxHeight = `${Math.max(120, up ? roomAbove : roomBelow)}px`;
            m.style.overflowY = 'auto';
        });
    }

    // The CSS class that switches the bar to its floating look (see .bar--docked in gatherlyFilters.css).
    get barClass() {
        return this.docked ? 'bar bar--docked' : 'bar';
    }

    /** The lime button: at the top it says how many events there are and scrolls down to them; floating at the bottom it takes you back up. */
    scrollDown() {
        // `more` and `top` carry no detail; the site does the scrolling because it owns the page layout.
        this.dispatchEvent(new CustomEvent(this.docked ? 'top' : 'more'));
    }
}
