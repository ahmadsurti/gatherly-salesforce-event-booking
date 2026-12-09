/*
 * The whole public Gatherly website is this one component (guests, no login). It is a small single-page app:
 *   - home: title, filter chips (c-gatherly-filters, rules in c-gatherly-filter-rules), event cards (GatherlySiteController.getEvents)
 *   - event page: details, speakers, the did-you-know box and the filling vessel, then the booking steps (details > tickets > review > pay)
 *   - contact page: the enquiry form, checked by Cloudflare Turnstile
 *   - pay links: a VIP guest opens the emailed link and lands on the payment step
 * Every call goes to GatherlySiteController (Apex). The page never touches records directly.
 * Read order here: constants at the top, then connectedCallback, loadEvents/openEvent, the booking steps
 * (startBooking > next > submit > beginPayment > waitForConfirmation), then the pay-link and contact code.
 * Layout is gatherlySite.html, styling is gatherlySite.css plus the shared gatherlyTheme.
 */
import { LightningElement } from 'lwc';
import { loadFonts } from 'c/gatherlyFonts';
import { applyFilters } from 'c/gatherlyFilterRules';
import CAPTCHA_PAGE from '@salesforce/resourceUrl/GatherlyCaptcha';
import HERO_ART from '@salesforce/resourceUrl/GatherlyIllustration';
import getEvents from '@salesforce/apex/GatherlySiteController.getEvents';
import getEvent from '@salesforce/apex/GatherlySiteController.getEvent';
import requestVip from '@salesforce/apex/GatherlySiteController.requestVip';
import joinInterested from '@salesforce/apex/GatherlySiteController.joinInterested';
import captureLead from '@salesforce/apex/GatherlySiteController.captureLead';
import alreadyBooked from '@salesforce/apex/GatherlySiteController.alreadyBooked';
import startCheckout from '@salesforce/apex/GatherlySiteController.startCheckout';
import payInfo from '@salesforce/apex/GatherlySiteController.payInfo';
import ticketInfo from '@salesforce/apex/GatherlySiteController.ticket';
import startVipCheckout from '@salesforce/apex/GatherlySiteController.startVipCheckout';
import requestAgain from '@salesforce/apex/GatherlySiteController.requestAgain';
import payTest from '@salesforce/apex/GatherlySiteController.payTest';
import gatewaySession from '@salesforce/apex/GatherlySiteController.gatewaySession';
import paymentStatus from '@salesforce/apex/GatherlySiteController.paymentStatus';
import RAZORPAY_PAGE from '@salesforce/resourceUrl/GatherlyRazorpay';
import captchaSiteKey from '@salesforce/apex/GatherlySiteController.captchaSiteKey';
import submitEnquiry from '@salesforce/apex/GatherlySiteController.submitEnquiry';
import pulse from '@salesforce/apex/GatherlySiteController.pulse';
import myBookings from '@salesforce/apex/GatherlySiteController.myBookings';
import sendMyEventsLink from '@salesforce/apex/GatherlySiteController.sendMyEventsLink';
import openMyEventsLink from '@salesforce/apex/GatherlySiteController.openMyEventsLink';

const EMAIL = /^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$/;
const PHONE = /^\+?[0-9 ()-]{7,20}$/;
const STEPS = ['Tickets', 'Details', 'Review'];
// how the booking form words what an email already has for the event (see GatherlyService.alreadyBooked)
const BOOKED_AS = {
    Confirmed: 'already has a ticket for this event',
    Approved: 'already has a booking for this event that is waiting for payment',
    'Pending Payment': 'already has a booking for this event that is waiting for payment',
    Requested: 'already has a VIP request for this event waiting for approval',
    Interested: 'is already on the waitlist for this event'
};

const NAV_SLOP = 8; // px of scrolling in one direction before the header hides or returns
const HEADER_PX = 69; // the sticky header's height and border (also in gatherlySite.css)
const blankPerson = () => ({ firstName: '', lastName: '', email: '', phone: '', type: 'individual', company: '', jobTitle: '' });

// My events: this device remembers a secret for each booking made on it. Nothing else is ever kept, and no email address can look bookings up.
const PULSE_MS = 20000; // the event page asks for fresh seat numbers this often while it is open
const PULSE_MAX_MS = 15 * 60 * 1000; // a tab left open stops asking after this long; tapping the vessel starts it again
const DEVICE_KEY = 'gatherly.mine';
const readDevice = () => {
    try {
        const list = JSON.parse(window.localStorage.getItem(DEVICE_KEY));
        return Array.isArray(list) ? list.filter((x) => x && typeof x.t === 'string' && x.t.length === 32) : [];
    } catch (e) {
        return [];
    }
};
const writeDevice = (list) => {
    try {
        window.localStorage.setItem(DEVICE_KEY, JSON.stringify(list.slice(-30)));
    } catch (e) {
        // private browsing: My events then needs the emailed link
    }
};

const fmt = (opts) => new Intl.DateTimeFormat('en-IN', { timeZone: 'Asia/Kolkata', ...opts });
const longDate = fmt({ weekday: 'long', day: 'numeric', month: 'long' });
const timeFmt = fmt({ hour: 'numeric', minute: '2-digit' });
const wkLongFmt = fmt({ weekday: 'long' });
const shortDate = fmt({ day: 'numeric', month: 'short', year: 'numeric' });

// the catchphrase and line colour come from the Event Type record; this is only the fallback
const FALLBACK_CATCH = ['Gather.', 'Learn.', 'Grow.'];
const catchWords = (e) => {
    const words = (e.typeCatch || '').split(/\s+/).filter(Boolean);
    return words.length === 3 ? words : FALLBACK_CATCH;
};
// fallback artwork when an event has no picture yet: Move Green into a different palette colour per type
const GRADIENT = {
    green: 'linear-gradient(135deg,#0f3b27 0%,#2b7a5b 55%,#bff2f0 100%)',
    orange: 'linear-gradient(135deg,#0f3b27 0%,#7a5a3a 55%,#ff7036 100%)',
    lime: 'linear-gradient(135deg,#0f3b27 0%,#3f9a3f 55%,#92ff55 100%)',
    ice: 'linear-gradient(135deg,#0f3b27 0%,#4a8a8a 55%,#bff2f0 100%)',
    mint: 'linear-gradient(135deg,#0f3b27 0%,#4a8a62 55%,#cff1d2 100%)'
};
// Notionists avatar style from DiceBear, seeded by name so each speaker keeps the same face
const avatar = (name) => 'https://api.dicebear.com/9.x/notionists/svg?backgroundColor=cff1d2&seed=' + encodeURIComponent(name);
const people = (n) => (n >= 1000 ? (n / 1000).toFixed(1).replace('.0', '') + 'K+' : String(n));
const speakerRow = (list) => list.map((p, k) => ({ key: k + '-' + p.name, name: p.name, designation: p.designation, avatar: p.photoUrl || avatar(p.name) }));

// the liquid in the event page's vessel takes the event type's colour
const LIQUID = { green: '#0f3b27', orange: '#ff7036', lime: '#92ff55', ice: '#bff2f0', mint: '#cff1d2' };
const fillWords = (share, full) => {
    if (full) return 'Full house';
    if (share >= 0.9) return 'Last few spots';
    if (share >= 0.75) return 'Nearly full';
    if (share >= 0.5) return 'Over half full';
    if (share >= 0.2) return 'Filling up';
    return 'Plenty of room';
};

const colorKey = (e) => (e.typeColor || 'Green').toLowerCase();
const money = (n) => '\u20B9' + new Intl.NumberFormat('en-IN', { maximumFractionDigits: 2 }).format(n || 0);
const errorText = (e) => e?.body?.message || e?.message || 'Something went wrong. Please try again.';

export default class GatherlySite extends LightningElement {
    view = 'list'; // list | detail | book | pay | paylink | ticket | contact | mine | done
    loading = true;
    error;
    events = [];
    shapes = {}; // picture url -> "tall" | "wide", measured once it loads
    heroArt = HERO_ART;
    activeFilters = []; // set by the filter bar (c-gatherly-filters)

    event;
    step = 1;
    guest = blankPerson(); // the booker, person 1
    others = []; // people 2 and up, one per extra ticket
    fieldErrors = {};
    seatCount = 1; // tickets wanted: guests choose how many, ticket numbers are handed out for them
    note = '';
    submitting = false;
    formError;
    _result;
    doneTicket; // the booker's own ticket, shown on the done page once the booking is Confirmed

    get result() {
        return this._result;
    }
    set result(r) {
        this._result = r;
        this.doneTicket = undefined;
        if (r?.status === 'Confirmed' && r.ticketToken) {
            this.loadDoneTicket(r.ticketToken);
        }
    }

    async loadDoneTicket(token) {
        try {
            const t = await ticketInfo({ token });
            if (this._result?.ticketToken === token && t.state === 'VALID') this.doneTicket = t; // the guest may have left the page meanwhile
        } catch (e) {
            // the page then shows the success banner and the email note, without the card
        }
    }
    checkout; // an open payment: { session, result }
    link; // the VIP pay-link page: { token, info }
    flash; // 'gone' | 'refund' | 'again' | undefined: special end screens
    pulseTimer;
    pulseSince; // when the current run of checks began
    pulseAt; // when the numbers on the event page were last checked
    pulsing = false;
    mineRows = []; // My events: the bookings this device holds secrets for
    mineEmail = ''; // which address's bookings are showing
    navHidden = false; // the header has slid out of view (scrolling down)
    navAnchor = 0; // where the scroll last changed direction
    barPast = false; // home page: the filter bar has scrolled up under the header
    barSlotHeight = 0;
    bookedBefore = []; // booking form: emails that already have something for this event
    checking = false; // booking form: looking that up
    mineLoading = false;
    mineBadLink = false;
    mineAsk = '';
    mineAskError;
    mineAsked = false;
    mineAsking = false;
    secondsLeft = 0;
    timer;
    enq = { firstName: '', lastName: '', email: '', phone: '', company: '', message: '', eventId: '', website: '' };
    enqErrors = {};
    enqSent = false;
    enqError;
    captchaToken = '';
    rzpOpen = false;
    rzpSrc = RAZORPAY_PAGE;
    rzpSession;
    rzpFailReason = '';
    captchaSrc;
    captchaOpen = false; // true only while Cloudflare is not sure and needs a click

    connectedCallback() {
        window.addEventListener('scroll', this.onPageScroll, { passive: true });
        loadFonts(this);
        const params = new URLSearchParams(window.location.search);
        const deepLink = params.get('event');
        const payToken = params.get('pay');
        if (payToken) {
            this.openPayLink(payToken);
            return;
        }
        const ticketToken = params.get('ticket');
        if (ticketToken) {
            this.openTicket(ticketToken);
            return;
        }
        const mineToken = params.get('mine');
        if (mineToken) {
            this.openMineLink(mineToken);
            return;
        }
        this.startCaptcha();
        this.loadEvents().then(() => deepLink && this.openEvent(deepLink));
    }

    /** The spam check starts quietly as the site opens, so by the time someone sends the contact form it is already done. */
    async startCaptcha() {
        window.addEventListener('message', this.onCaptchaMessage);
        try {
            const key = await captchaSiteKey();
            if (key) this.captchaSrc = `${CAPTCHA_PAGE}?k=${encodeURIComponent(key)}`;
        } catch (e) {
            // the form reports it when someone tries to send
        }
    }

    /** After every render: the home page may have just opened with the page already scrolled (back from an event), so check the bar. */
    renderedCallback() {
        this.updateBarDock();
    }

    onPageScroll = () => {
        this.updateNav();
        this.updateBarDock();
    };

    /** The header slides away while scrolling down and returns as soon as the visitor scrolls up (or is near the top). */
    updateNav() {
        const y = window.scrollY;
        if (y < HEADER_PX) {
            this.navHidden = false;
            this.navAnchor = y;
        } else if (y > this.navAnchor + NAV_SLOP) {
            this.navHidden = true;
            this.navAnchor = y;
        } else if (y < this.navAnchor - NAV_SLOP) {
            this.navHidden = false;
            this.navAnchor = y;
        }
    }

    get mastClass() {
        return this.navHidden ? 'masthead masthead--hidden' : 'masthead';
    }

    /**
     * Home page filter bar: at the top it is part of the hero. Once it has scrolled up under the header it is fixed to the bottom of the
     * screen instead. Its slot in the hero keeps the bar's height, so nothing jumps, and scrolling back up puts it back in place.
     */
    updateBarDock = () => {
        const slot = this.template.querySelector('.hero__bar');
        const past = Boolean(slot) && slot.getBoundingClientRect().bottom < HEADER_PX;
        if (past === this.barPast) return;
        if (past) this.barSlotHeight = slot.offsetHeight; // measured while the bar is still in the slot
        this.barPast = past;
    };

    get barDocked() {
        return this.isList && this.barPast;
    }
    get barClass() {
        return this.barDocked ? 'is-docked' : '';
    }
    get barSlotStyle() {
        return this.barDocked ? `min-height: ${this.barSlotHeight}px` : '';
    }

    disconnectedCallback() {
        window.removeEventListener('scroll', this.onPageScroll);
        clearInterval(this.timer);
        clearInterval(this.pulseTimer);
        window.removeEventListener('message', this.onCaptchaMessage);
        window.removeEventListener('message', this.onRzpMessage);
    }

    /** The check runs in its own frame (Cloudflare's script cannot run inside the site's sandbox) and reports back by message. */
    onCaptchaMessage = (evt) => {
        const d = evt.data;
        if (!d || d.source !== 'gatherly-captcha' || evt.origin !== window.location.origin) return;
        if (typeof d.token === 'string') this.captchaToken = d.token;
        if (typeof d.open === 'boolean') this.captchaOpen = d.open;
    };

    // ------------------------------------------------------------ data

    async loadEvents() {
        this.loading = true;
        this.error = undefined;
        try {
            this.events = await getEvents();
            this.events.forEach((e) => this.measure(e.imageUrls));
        } catch (e) {
            this.error = errorText(e);
        } finally {
            this.loading = false;
        }
    }

    /** Learn whether each uploaded picture is portrait or landscape, so the right one is shown at each screen size. */
    measure(urls) {
        (urls || []).forEach((url) => {
            if (this.shapes[url]) return;
            const probe = new Image();
            probe.onload = () => {
                this.shapes = { ...this.shapes, [url]: probe.naturalWidth > probe.naturalHeight ? 'wide' : 'tall' };
            };
            probe.src = url;
        });
    }

    pictures(e) {
        const urls = e.imageUrls || [];
        const poster = urls.find((u) => this.shapes[u] === 'tall');
        const banner = urls.find((u) => this.shapes[u] === 'wide');
        const any = poster || banner;
        return { poster: poster || any, banner: banner || any, has: Boolean(any) };
    }

    async openEvent(id) {
        this.loading = true;
        this.error = undefined;
        try {
            this.event = await getEvent({ eventId: id });
            this.measure(this.event.imageUrls);
            this.view = 'detail';
            this.scrollTop();
            this.startPulse();
        } catch (e) {
            this.error = errorText(e);
            this.view = 'list';
        } finally {
            this.loading = false;
        }
    }

    /**
     * The filling vessel is live: while the event page is open the seat numbers are re-read every 20 seconds (not while the tab is hidden),
     * and tapping the vessel checks at once. It stops by itself when the guest leaves the page, so a booking in progress never shifts.
     */
    startPulse() {
        clearInterval(this.pulseTimer);
        this.pulseAt = Date.now();
        this.pulseSince = Date.now();
        this.refreshPulse();
        // eslint-disable-next-line @lwc/lwc/no-async-operation
        this.pulseTimer = setInterval(() => {
            if (this.view !== 'detail' || !this.event || Date.now() - this.pulseSince > PULSE_MAX_MS) {
                clearInterval(this.pulseTimer);
            } else if (!document.hidden) {
                this.refreshPulse();
            }
        }, PULSE_MS);
    }

    async refreshPulse() {
        const eventId = this.event?.id;
        if (!eventId || this.pulsing) return;
        this.pulsing = true;
        try {
            const p = await pulse({ eventId });
            if (this.event?.id === eventId && this.view === 'detail') {
                this.event = { ...this.event, ...p };
                this.pulseAt = Date.now();
            }
        } catch (e) {
            // keep what is on screen; the next check tries again
        } finally {
            this.pulsing = false;
        }
    }
    handleVesselTap() {
        this.startPulse(); // checks now, and restarts the 20 second checks if they had stopped
    }

    // ------------------------------------------------------------ views

    get isList() {
        return this.view === 'list';
    }
    /** The home page sits on the tinted ground the drawing is blended into; every other page stays white. */
    get pageClass() {
        return this.isList ? 'page page--home' : 'page';
    }
    get isDetail() {
        return this.view === 'detail';
    }
    get isBook() {
        return this.view === 'book';
    }
    get isDone() {
        return this.view === 'done';
    }
    get isPay() {
        return this.view === 'pay';
    }
    get isContact() {
        return this.view === 'contact';
    }
    get isMine() {
        return this.view === 'mine';
    }
    get eventsNavClass() {
        return `nav-link${this.view === 'contact' || this.view === 'mine' ? '' : ' nav-link--on'}`;
    }
    get contactNavClass() {
        return `nav-link${this.view === 'contact' ? ' nav-link--on' : ''}`;
    }
    get mineNavClass() {
        return `nav-link${this.view === 'mine' ? ' nav-link--on' : ''}`;
    }
    get eventsNavCurrent() {
        return this.view === 'contact' || this.view === 'mine' ? null : 'page';
    }
    get contactNavCurrent() {
        return this.view === 'contact' ? 'page' : null;
    }
    get mineNavCurrent() {
        return this.view === 'mine' ? 'page' : null;
    }
    get isPayLink() {
        return this.view === 'paylink';
    }

    // the events that pass the filter bar (all of them while no filter is set)
    get matching() {
        return applyFilters(this.events, this.activeFilters);
    }
    get shown() {
        return this.matching.length;
    }
    get rows() {
        return this.matching.map((e, i) => this.decorate(e, i));
    }
    get hasRows() {
        return this.shown > 0;
    }
    /** True when the list is empty because of the filters (not because there are no events at all). */
    get hasFiltered() {
        return this.events.length > 0;
    }

    /** Nav buttons: scroll to a block on the home page (going home first if we are elsewhere). */
    jump(evt) {
        const id = evt.currentTarget.dataset.to;
        if (this.view !== 'list') this.goHome();
        // eslint-disable-next-line @lwc/lwc/no-async-operation
        setTimeout(() => {
            const el = this.template.querySelector(`[data-section="${id}"]`);
            if (el) el.scrollIntoView({ behavior: 'smooth', block: 'start' });
        }, 150);
    }

    decorate(e, i = 0) {
        const start = new Date(e.startsAt);
        const fill = e.capacity ? Math.round((100 * e.seatsFilled) / e.capacity) : 0;
        const pics = this.pictures(e);
        return {
            ...e,
            dateLabel: longDate.format(start),
            timeLabel: `${timeFmt.format(start)} – ${timeFmt.format(new Date(e.endsAt))}`,
            meterClass: `meter${e.isFull ? ' meter--full' : ''}`,
            meterStyle: `width:${Math.min(100, fill)}%`,
            vesselKind: (e.vessel || 'Vessel').toLowerCase(),
            vesselColor: LIQUID[colorKey(e)] || LIQUID.green,
            fillShare: e.capacity ? Math.min(1, e.seatsBooked / e.capacity) : 0,
            heldShare: e.capacity ? Math.min(1, e.seatsHeld / e.capacity) : 0,
            fillTitle: e.isFull && (e.seatsHeld || e.seatsOffered) ? 'Full house, for now' : fillWords(e.capacity ? e.seatsBooked / e.capacity : 0, e.isFull),
            fillText:
                `${e.seatsBooked} of ${e.capacity} spots taken` +
                (e.seatsHeld ? `, ${e.seatsHeld} being paid for right now` : '') +
                (e.seatsOffered ? `, ${e.seatsOffered} offered to the waitlist` : ''),
            releaseText: this.releaseLine(e),
            waitlistText: e.waitlistSeats ? `${e.waitlistSeats} ${e.waitlistSeats === 1 ? 'person is' : 'people are'} waiting for a seat.` : '',
            liveText: this.pulseAt ? `Live. Checked ${timeFmt.format(new Date(this.pulseAt))}. Tap the picture to check again.` : '',
            busyClass: this.pulsing ? 'vessel-tap vessel-tap--busy' : 'vessel-tap',
            fillLabel: `${e.seatsBooked} of ${e.capacity} spots taken`,
            lineClass: `type-line type-line--${colorKey(e)}`,
            mediaStyle: 'background:' + (GRADIENT[colorKey(e)] || GRADIENT.green),
            catchOne: catchWords(e)[0],
            catchTwo: catchWords(e)[1],
            catchThree: catchWords(e)[2],
            dateShort: shortDate.format(start),
            wkLong: wkLongFmt.format(start),
            hasSpeakers: (e.speakers || []).length > 0,
            allSpeakers: speakerRow(e.speakers || []),
            shownSpeakers: speakerRow((e.speakers || []).slice(0, 2)),
            moreSpeakers: Math.max(0, (e.speakers || []).length - 2),
            posterUrl: pics.poster,
            bannerUrl: pics.banner,
            hasPicture: pics.has,
            posterStyle: pics.poster ? `background-image:url("${pics.poster}")` : '',
            bannerStyle: pics.banner ? `background-image:url("${pics.banner}")` : '',
            hasAttendees: e.attendees > 0,
            attendeesLabel: people(e.attendees || 0),
            rowStyle: `animation-delay:${i * 70}ms`
        };
    }

    handleFilters(evt) {
        this.activeFilters = evt.detail;
    }
    /** The filters' "See N events" button: bring the events sheet up under the pinned filters (its scroll-margin leaves room for them). */
    scrollToEvents() {
        const sheet = this.template.querySelector('.sheet');
        if (sheet) sheet.scrollIntoView({ behavior: 'smooth', block: 'start' });
    }
    clearFilters() {
        this.template.querySelector('c-gatherly-filters').clear();
    }

    handleOpen(evt) {
        this.openEvent(evt.currentTarget.dataset.id);
    }

    async openContact() {
        clearInterval(this.timer);
        this.flash = undefined;
        this.link = undefined;
        this.enqSent = false;
        this.enqError = undefined;
        this.view = 'contact';
        if (!this.events.length) {
            await this.loadEvents();
        }
        this.scrollTop();
    }

    goHome() {
        clearInterval(this.timer);
        this.flash = undefined;
        this.link = undefined;
        this.view = 'list';
        this.event = undefined;
        this.result = undefined;
        this.loadEvents();
        this.scrollTop();
    }

    // ------------------------------------------------------------ detail

    get ev() {
        return this.event ? this.decorate(this.event) : {};
    }

    get otherEvents() {
        return this.events
            .filter((e) => this.event && e.id !== this.event.id)
            .slice(0, 3)
            .map((e) => this.decorate(e));
    }

    get hasOtherEvents() {
        return this.otherEvents.length > 0;
    }

    /** BOOK while regular seats remain; once the event is full, REQUEST if VIP approvals are on (no limit), else INTEREST. */
    get mode() {
        const e = this.event;
        if (!e || e.publicSeatsLeft > 0) return 'BOOK';
        if (e.specialRequests) return 'REQUEST';
        return 'INTEREST';
    }
    get isBookMode() {
        return this.mode === 'BOOK';
    }
    get isRequestMode() {
        return this.mode === 'REQUEST';
    }
    get isInterestMode() {
        return this.mode === 'INTEREST';
    }

    get availabilityTitle() {
        const e = this.event;
        if (!e) return '';
        return e.isFull ? 'Fully booked' : `${e.publicSeatsLeft} of ${e.capacity} tickets left`;
    }

    get availabilityText() {
        const e = this.event;
        if (!e) return '';
        if (!e.isFull) {
            return e.specialRequests
                ? "If every regular ticket sells out, you can still ask to join. Each request needs our team's approval."
                : 'Choose how many tickets in the next step. We give you your ticket numbers.';
        }
        if (e.specialRequests) {
            return 'Every regular ticket is taken, but we can often make room. Send a request and our team will review it.';
        }
        return `All ${e.capacity} tickets are taken. Join the waitlist and, if a seat frees up, we email you a pay link. The first to pay gets it.`;
    }

    /** When the soonest held or offered seat may come back, in plain words. */
    releaseLine(e) {
        if (!e.nextRelease || !(e.seatsHeld || e.seatsOffered)) return '';
        const mins = Math.max(1, Math.round((new Date(e.nextRelease).getTime() - Date.now()) / 60000));
        const when = mins < 60 ? `${mins} minute${mins === 1 ? '' : 's'}` : `${Math.round(mins / 60)} hour${Math.round(mins / 60) === 1 ? '' : 's'}`;
        if (!e.seatsHeld) return `Offers to the waitlist run out in about ${when}.`;
        return e.isFull ? `If they do not pay, a seat may come back in about ${when}.` : `Held seats are given back in about ${when} if they are not paid for.`;
    }

    get ctaLabel() {
        const e = this.event;
        if (!e || !e.isFull) return 'Get tickets';
        if (e.specialRequests) return 'Request a VIP ticket';
        return 'Join the waitlist';
    }

    /** Short version of the paragraph above, shown when the button is hovered or focused. */
    get ctaTip() {
        const e = this.event;
        if (!e || !e.isFull) return '';
        if (e.specialRequests) return 'Regular tickets are gone. Our team reviews requests to add more people.';
        return "Sold out, not over. We'll add you to the waitlist and email you if a seat frees up.";
    }

    startBooking() {
        this.view = 'book';
        this.step = 1;
        this.seatCount = 1;
        this.others = [];
        this.note = '';
        this.formError = undefined;
        this.fieldErrors = {};
        this.scrollTop();
    }

    backToDetail() {
        this.view = 'detail';
        this.scrollTop();
    }

    // ------------------------------------------------------------ form

    get stepItems() {
        return STEPS.map((label, i) => {
            const n = i + 1;
            const state = n < this.step ? 'done' : n === this.step ? 'now' : 'todo';
            return { n: `0${n}`, label, className: `step step--${state}`, current: n === this.step ? 'step' : null };
        });
    }
    get isStep1() {
        return this.step === 1;
    }
    get isStep2() {
        return this.step === 2;
    }
    get isStep3() {
        return this.step === 3;
    }

    setPerson(i, patch) {
        if (i === 0) this.guest = { ...this.guest, ...patch };
        else this.others = this.others.map((p, k) => (k === i - 1 ? { ...p, ...patch } : p));
    }

    handlePersonInput(evt) {
        const i = Number(evt.target.dataset.index);
        const field = evt.target.name;
        this.setPerson(i, { [field]: evt.target.value });
        if (this.fieldErrors[`${i}.${field}`]) this.fieldErrors = { ...this.fieldErrors, [`${i}.${field}`]: undefined };
    }

    handleType(evt) {
        const { index, type } = evt.currentTarget.dataset;
        this.setPerson(Number(index), type === 'company' ? { type } : { type, company: '', jobTitle: '' });
    }

    /** One card per ticket: the booker first, then everyone else. Only the booker's email and phone are required. */
    get people() {
        const all = [this.guest, ...this.others];
        return all.map((p, i) => {
            const e = (f) => this.fieldErrors[`${i}.${f}`];
            const cls = (f) => `input${e(f) ? ' input--error' : ''}`;
            const company = p.type === 'company';
            const booker = i === 0;
            return {
                ...p,
                key: `p${i}`,
                index: i,
                isBooker: booker,
                heading: booker ? (all.length > 1 ? 'Person 1 (you)' : 'Your details') : `Person ${i + 1}`,
                isCompany: company,
                indClass: company ? 'seg__btn' : 'seg__btn seg__btn--on',
                coClass: company ? 'seg__btn seg__btn--on' : 'seg__btn',
                indPressed: String(!company),
                coPressed: String(company),
                cls: { firstName: cls('firstName'), lastName: cls('lastName'), email: cls('email'), phone: cls('phone'), company: cls('company') },
                err: { firstName: e('firstName'), lastName: e('lastName'), email: e('email'), phone: e('phone'), company: e('company') },
                ac: booker
                    ? { given: 'given-name', family: 'family-name', email: 'email', tel: 'tel', org: 'organization' }
                    : { given: 'off', family: 'off', email: 'off', tel: 'off', org: 'off' }
            };
        });
    }

    validateDetails() {
        const errors = {};
        const seen = new Set();
        [this.guest, ...this.others].forEach((p, i) => {
            const k = (f) => `${i}.${f}`;
            const email = p.email.trim().toLowerCase();
            const phone = p.phone.trim();
            if (!p.firstName.trim()) errors[k('firstName')] = 'Enter a first name.';
            if (!p.lastName.trim()) errors[k('lastName')] = 'Enter a last name.';
            if (!EMAIL.test(email)) {
                errors[k('email')] = 'Enter a valid email, like name@company.com.';
            } else if (seen.has(email)) {
                errors[k('email')] = 'This email is already used for someone else on this booking.';
            }
            seen.add(email);
            if (i === 0 && !phone) errors[k('phone')] = 'Enter a phone number so we can reach you.';
            else if (phone && !PHONE.test(phone)) errors[k('phone')] = 'Digits only, e.g. +91 98765 43210.';
            if (p.type === 'company' && !p.company.trim()) errors[k('company')] = 'Enter the company name.';
        });
        this.fieldErrors = errors;
        return Object.keys(errors).length === 0;
    }

    /** What the server gets: the booker, with the other people inside. Company and job title only count for company attendees. */
    payload() {
        const tidy = (p) => ({
            firstName: p.firstName.trim(),
            lastName: p.lastName.trim(),
            email: p.email.trim(),
            phone: p.phone.trim(),
            company: p.type === 'company' ? p.company.trim() : '',
            jobTitle: p.type === 'company' ? p.jobTitle.trim() : ''
        });
        return { ...tidy(this.guest), others: this.others.map(tidy) };
    }

    syncOthers() {
        const n = Math.max(0, this.seatCount - 1);
        const kept = this.others.slice(0, n);
        while (kept.length < n) kept.push(blankPerson());
        this.others = kept;
    }

    get hasOthers() {
        return this.others.length > 0;
    }
    get reviewOthers() {
        return this.others.map((p, i) => ({
            key: `r${i}`,
            line: `${`${p.firstName} ${p.lastName}`.trim()} · ${p.type === 'company' ? p.company.trim() : 'Individual'}`
        }));
    }

    // the most tickets one booking can hold: bookings stop at what is left, requests and interest at the usual limit
    get maxPick() {
        return this.isBookMode ? Math.min(this.event.maxSeats, this.event.publicSeatsLeft) : this.event.maxSeats;
    }

    get atMinTickets() {
        return this.seatCount <= 1;
    }
    get atMaxTickets() {
        return this.seatCount >= this.maxPick;
    }
    handleFewer() {
        if (!this.atMinTickets) this.seatCount -= 1;
        this.syncOthers();
    }
    handleMore() {
        if (!this.atMaxTickets) this.seatCount += 1;
        this.syncOthers();
    }

    handleNote(evt) {
        this.note = evt.target.value;
    }

    get ticketHint() {
        if (this.maxPick === 1) return "Only 1 ticket left. You'll get its number as soon as you book.";
        return `Up to ${this.maxPick} per booking. Next you'll enter each person's details, and every person gets their own ticket.`;
    }

    get requestHint() {
        if (this.isRequestMode) {
            return 'If approved, we email you a payment link, and the ticket is yours once you pay.';
        }
        return "There are no tickets left, so you'll join the waitlist.";
    }

    get isPaid() {
        return this.isBookMode && (this.event?.ticketPrice || 0) > 0;
    }
    get priceLine() {
        return this.event && this.event.ticketPrice > 0 ? `${money(this.event.ticketPrice)} per ticket` : '';
    }
    get total() {
        return (this.event?.ticketPrice || 0) * this.seatCount;
    }
    get totalLabel() {
        return money(this.total);
    }

    get finalLabel() {
        if (this.isBookMode) return this.isPaid ? `Pay ${this.totalLabel}` : 'Confirm booking';
        if (this.isRequestMode) return 'Send request';
        return 'Join the waitlist';
    }

    get reviewSeats() {
        return `${this.seatCount} ticket${this.seatCount > 1 ? 's' : ''}`;
    }

    get guestName() {
        return `${this.guest.firstName} ${this.guest.lastName}`.trim();
    }

    async next() {
        if (this.checking) return;
        this.formError = undefined;
        if (this.step === 2 && !this.validateDetails()) return;
        if (this.step === 2) {
            // lead first: from here on everyone on the booking is a lead for this event, whether or not they ever pay
            captureLead({ eventId: this.event.id, guest: this.payload() }).catch(() => {});
            this.checking = true;
            this.bookedBefore = await this.findExistingBookings();
            this.checking = false;
        }
        this.step += 1;
        this.scrollTop();
    }

    /** Who on this form already has a booking, request or waitlist place for this event. Only a heads-up: any failure just means no notice. */
    async findExistingBookings() {
        const people = [this.guest, ...this.others];
        try {
            const found = await alreadyBooked({ eventId: this.event.id, emails: people.map((p) => p.email.trim()) });
            return people
                .filter((p) => found[p.email.trim().toLowerCase()])
                .map((p, i) => ({ key: `b${i}`, text: `${p.email.trim()} ${BOOKED_AS[found[p.email.trim().toLowerCase()]]}.` }));
        } catch (ignored) {
            return [];
        }
    }

    get hasBookedBefore() {
        return this.bookedBefore.length > 0;
    }

    back() {
        this.formError = undefined;
        if (this.step === 1) {
            this.backToDetail();
            return;
        }
        this.step -= 1;
    }

    async submit() {
        this.submitting = true;
        this.formError = undefined;
        const guest = this.payload();
        const eventId = this.event.id;
        try {
            if (this.isBookMode) {
                const co = await startCheckout({ eventId, guest, tickets: this.seatCount });
                if (co.state === 'PAY') {
                    this.remember(co.result);
                    this.beginPayment(co);
                    return;
                }
                this.result = co.result;
            } else if (this.isRequestMode) {
                this.result = await requestVip({ eventId, guest, seats: this.seatCount, note: this.note });
            } else {
                this.result = await joinInterested({ eventId, guest, seats: this.seatCount });
            }
            this.remember(this.result);
            this.view = 'done';
            this.scrollTop();
        } catch (e) {
            this.formError = errorText(e);
            // someone may have just taken tickets: show the fresh count and keep what still fits
            if (this.isBookMode) {
                try {
                    this.event = await getEvent({ eventId });
                    this.seatCount = Math.max(1, Math.min(this.seatCount, this.maxPick));
                    this.syncOthers();
                    this.step = 1;
                } catch (ignored) {
                    // keep the original message
                }
            }
        } finally {
            this.submitting = false;
        }
    }

    // ------------------------------------------------------------ contact form (Web-to-Lead) + captcha

    get eventOptions() {
        return [{ value: '', label: 'Not sure yet', selected: !this.enq.eventId }].concat(
            this.events.map((e) => ({ value: e.id, label: e.name, selected: e.id === this.enq.eventId }))
        );
    }
    get enqEmailClass() {
        return `input${this.enqErrors.email ? ' input--error' : ''}`;
    }
    get enqFirstClass() {
        return `input${this.enqErrors.firstName ? ' input--error' : ''}`;
    }
    get enqLastClass() {
        return `input${this.enqErrors.lastName ? ' input--error' : ''}`;
    }

    handleEnqInput(evt) {
        const field = evt.target.name;
        this.enq = { ...this.enq, [field]: evt.target.value };
        if (this.enqErrors[field]) this.enqErrors = { ...this.enqErrors, [field]: undefined };
    }

    /** Tiny and invisible while Cloudflare is sure; a small box in the middle of the screen only if it needs a click. */
    get captchaClass() {
        return `captcha${this.captchaOpen && this.isContact ? ' captcha--open' : ''}`;
    }
    get captchaBackdropClass() {
        return `captcha-backdrop${this.captchaOpen && this.isContact ? ' captcha-backdrop--open' : ''}`;
    }

    /** The answer normally arrives long before the form is sent; if not, wait a few seconds for it. */
    async waitForCaptcha() {
        for (let i = 0; i < 20 && !this.captchaToken && this.captchaSrc !== undefined; i++) {
            await new Promise((resolve) => setTimeout(resolve, 500)); // eslint-disable-line @lwc/lwc/no-async-operation
        }
    }

    resetCaptcha() {
        this.captchaToken = '';
        const frame = this.template.querySelector('.captcha');
        if (frame && frame.contentWindow) frame.contentWindow.postMessage({ reset: true }, '*');
    }

    async submitEnq() {
        this.enqError = undefined;
        const g = this.enq;
        const errors = {};
        if (!g.firstName.trim()) errors.firstName = 'Enter your first name.';
        if (!g.lastName.trim()) errors.lastName = 'Enter your last name.';
        if (!EMAIL.test(g.email.trim())) errors.email = 'Enter a valid email, like name@company.com.';
        this.enqErrors = errors;
        if (Object.keys(errors).length) return;
        this.submitting = true;
        try {
            await this.waitForCaptcha();
            if (!this.captchaToken) {
                this.enqError = "We couldn't confirm you're human yet. Please wait a moment and try again, or reload the page.";
                return;
            }
            await submitEnquiry({
                guest: { firstName: g.firstName.trim(), lastName: g.lastName.trim(), email: g.email.trim(), phone: g.phone.trim(), company: g.company.trim() },
                eventId: g.eventId || null,
                message: g.message,
                captchaToken: this.captchaToken,
                website: g.website
            });
            this.enqSent = true;
            this.scrollTop();
        } catch (e) {
            this.enqError = errorText(e);
            this.resetCaptcha();
        } finally {
            this.submitting = false;
        }
    }

    // ------------------------------------------------------------ pay

    beginPayment(co) {
        this.checkout = co;
        this.formError = undefined;
        this.view = 'pay';
        clearInterval(this.timer);
        const end = new Date(co.session.expiresAt).getTime();
        const tick = () => {
            this.secondsLeft = Math.max(0, Math.round((end - Date.now()) / 1000));
        };
        tick();
        // eslint-disable-next-line @lwc/lwc/no-async-operation
        this.timer = setInterval(tick, 1000);
        this.scrollTop();
    }

    get payAmount() {
        return money(this.checkout?.session?.amount);
    }
    get payReference() {
        return this.checkout?.result?.reference;
    }
    get paySeats() {
        return (this.checkout?.result?.seats || []).join(', ');
    }
    get holdClock() {
        const m = Math.floor(this.secondsLeft / 60);
        const s = this.secondsLeft % 60;
        return `${m}:${String(s).padStart(2, '0')}`;
    }
    get holdOver() {
        return this.secondsLeft <= 0;
    }
    get payLabel() {
        return this.submitting ? 'Processing...' : `Pay ${this.payAmount}`;
    }

    async handlePay() {
        await this.finishPayment(true);
    }
    async handlePayFail() {
        await this.finishPayment(false);
    }

    get isFakePay() {
        return this.checkout?.session?.mode === 'FAKE';
    }

    /** A real gateway: create its order, then open its payment window in a full-screen frame (it cannot run inside the site's sandbox). */
    async handleGatewayPay() {
        this.submitting = true;
        this.formError = undefined;
        try {
            this.rzpSession = await gatewaySession({ ref: this.checkout.session.ref });
            this.rzpFailReason = '';
            window.addEventListener('message', this.onRzpMessage);
            this.rzpOpen = true;
        } catch (e) {
            this.formError = errorText(e);
        } finally {
            this.submitting = false;
        }
    }

    onRzpMessage = async (evt) => {
        const d = evt.data;
        if (!d || d.source !== 'gatherly-razorpay' || evt.origin !== window.location.origin) return;
        if (d.ready) {
            const frame = this.template.querySelector('.rzp');
            if (frame && frame.contentWindow) frame.contentWindow.postMessage({ init: this.rzpSession }, window.location.origin);
        } else if (d.paid) {
            this.closeRzp();
            await this.waitForConfirmation();
        } else if (d.failed) {
            this.rzpFailReason = d.reason || 'The payment did not go through.';
        } else if (d.dismissed || d.error) {
            this.closeRzp();
            this.formError = d.error || (this.rzpFailReason ? `${this.rzpFailReason} Your tickets are still held, so you can try again.` : undefined);
        }
    };

    /**
     * The payment window said "paid", but the browser's word confirms nothing: Razorpay's signed webhook does. Ask the server every
     * 2 seconds (up to a minute) until the booking is confirmed.
     */
    async waitForConfirmation() {
        this.submitting = true;
        this.formError = undefined;
        try {
            for (let i = 0; i < 30; i++) {
                const res = await paymentStatus({ ref: this.checkout.session.ref });
                if (res.status === 'Confirmed' || res.status === 'NeedsRefund') { // anything else (even Expired: the hold may have lapsed) means the webhook has not arrived yet
                    await this.afterPayment(res);
                    return;
                }
                await new Promise((resolve) => setTimeout(resolve, 2000));
            }
            this.formError =
                "We haven't heard back from Razorpay yet. If your payment went through, your booking will be confirmed and emailed to you in a minute or two, so there's no need to pay again.";
        } catch (e) {
            this.formError = errorText(e);
        } finally {
            this.submitting = false;
        }
    }

    closeRzp() {
        this.rzpOpen = false;
        window.removeEventListener('message', this.onRzpMessage);
    }

    async finishPayment(success) {
        this.submitting = true;
        this.formError = undefined;
        try {
            await this.afterPayment(await payTest({ ref: this.checkout.session.ref, success }));
        } catch (e) {
            this.formError = errorText(e);
        } finally {
            this.submitting = false;
        }
    }

    async afterPayment(res) {
        {
            clearInterval(this.timer);
            if (res.status === 'Confirmed') {
                this.result = res;
                this.flash = undefined;
                this.view = 'done';
            } else if (res.status === 'NeedsRefund') {
                this.result = res;
                this.flash = 'refund';
                this.view = 'done';
            } else {
                // payment failed or was cancelled: the seats are free again
                if (this.link) {
                    await this.openPayLink(this.link.token);
                } else {
                    this.event = await getEvent({ eventId: this.event.id });
                    this.view = 'book';
                    this.step = 2;
                }
                this.formError = 'The payment did not go through, so your tickets were released. You can try again.';
            }
            this.scrollTop();
        }
    }

    // ------------------------------------------------------------ ticket (the page a QR code opens)

    ticket; // undefined while it loads

    async openTicket(token) {
        this.view = 'ticket';
        try {
            this.ticket = await ticketInfo({ token });
        } catch (e) {
            this.ticket = { state: 'INVALID' };
        }
    }

    get isTicket() {
        return this.view === 'ticket';
    }
    get ticketLoading() {
        return !this.ticket;
    }
    get ticketValid() {
        return this.ticket?.state === 'VALID';
    }
    get ticketVoid() {
        return this.ticket?.state === 'VOID';
    }
    get ticketInvalid() {
        return this.ticket?.state === 'INVALID';
    }

    // ------------------------------------------------------------ VIP pay link

    async openPayLink(token) {
        this.loading = true;
        try {
            const info = await payInfo({ token });
            this.link = { token, info };
            if (info.eventId) {
                this.event = await getEvent({ eventId: info.eventId });
                this.guest = { ...this.guest, firstName: info.guestName || '', lastName: '' };
            }
            this.view = 'paylink';
        } catch (e) {
            this.error = errorText(e);
            this.view = 'list';
        } finally {
            this.loading = false;
        }
    }

    get linkInfo() {
        return this.link?.info || {};
    }
    get linkReady() {
        return this.linkInfo.state === 'READY';
    }
    get linkPaid() {
        return this.linkInfo.state === 'PAID';
    }
    get linkEyebrow() {
        return this.linkIsOffer ? 'Gatherly · Waitlist' : 'Gatherly · VIP tickets';
    }
    get linkIsOffer() {
        return this.linkInfo.isOffer === true;
    }
    get linkIsRequest() {
        return !this.linkIsOffer;
    }
    get linkExpired() {
        return this.linkInfo.state === 'EXPIRED';
    }
    get linkInvalid() {
        return this.linkInfo.state === 'INVALID';
    }
    get linkAmount() {
        return money(this.linkInfo.amount);
    }
    get linkSeatsText() {
        const n = this.linkInfo.seats;
        return `${n} ${this.linkInfo.isVip ? 'VIP ' : ''}ticket${n > 1 ? 's' : ''}`;
    }
    get linkPayBy() {
        return this.linkInfo.payBy ? `${longDate.format(new Date(this.linkInfo.payBy))}, ${timeFmt.format(new Date(this.linkInfo.payBy))}` : '';
    }

    async handleLinkPay() {
        this.submitting = true;
        this.formError = undefined;
        try {
            const co = await startVipCheckout({ token: this.link.token });
            if (co.state === 'PAY') {
                this.beginPayment(co);
            } else if (co.state === 'CONFIRMED') {
                this.result = co.result;
                this.flash = undefined;
                this.view = 'done';
            } else if (co.state === 'GONE') {
                this.flash = 'gone';
                this.view = 'done';
            } else {
                await this.openPayLink(this.link.token);
            }
        } catch (e) {
            this.formError = errorText(e);
        } finally {
            this.submitting = false;
        }
    }

    async handleRequestAgain() {
        this.submitting = true;
        try {
            await requestAgain({ token: this.link.token });
            this.flash = this.linkIsOffer ? 'rejoined' : 'again';
            this.view = 'done';
        } catch (e) {
            this.formError = errorText(e);
        } finally {
            this.submitting = false;
        }
    }

    // ------------------------------------------------------------ my events

    /** This device keeps the secret of a booking made on it (never the booking itself). */
    remember(res) {
        if (!res?.manageToken) return;
        const email = (this.guest.email || '').trim().toLowerCase();
        writeDevice([...readDevice().filter((x) => x.t !== res.manageToken), { t: res.manageToken, e: email }]);
    }

    async openMine() {
        clearInterval(this.timer);
        this.flash = undefined;
        this.link = undefined;
        this.mineBadLink = false;
        this.mineAsked = false;
        this.mineAskError = undefined;
        this.view = 'mine';
        this.scrollTop();
        await this.loadMine();
    }

    /** Asks for exactly the bookings this device holds secrets for; secrets nobody recognises are dropped. */
    async loadMine() {
        const held = readDevice();
        this.mineLoading = true;
        try {
            const res = held.length ? await myBookings({ tokens: held.map((x) => x.t) }) : { bookings: [] };
            this.takeMine(res.bookings);
            writeDevice(res.bookings.map((b) => ({ t: b.manageToken, e: (b.guestEmail || '').toLowerCase() })));
        } catch (e) {
            this.error = errorText(e);
        } finally {
            this.mineLoading = false;
        }
    }

    takeMine(bookings) {
        this.mineRows = bookings || [];
        const emails = this.mineEmails;
        if (!emails.includes(this.mineEmail)) this.mineEmail = emails[0] || '';
    }

    /** The one-time link from the email: this device then holds the secrets of that address's bookings. */
    async openMineLink(token) {
        this.view = 'mine';
        this.mineLoading = true;
        window.history.replaceState(null, '', window.location.pathname); // the link is used up: do not keep it in the address bar
        try {
            const res = await openMyEventsLink({ token });
            if (res.ok) {
                const known = readDevice().filter((x) => !res.bookings.some((b) => b.manageToken === x.t));
                writeDevice([...known, ...res.bookings.map((b) => ({ t: b.manageToken, e: (b.guestEmail || '').toLowerCase() }))]);
            } else {
                this.mineBadLink = true;
            }
        } catch (e) {
            this.mineBadLink = true;
        }
        await this.loadMine();
    }

    get mineEmails() {
        return [...new Set(this.mineRows.map((b) => (b.guestEmail || '').toLowerCase()))].filter(Boolean);
    }
    get mineEmailOptions() {
        return this.mineEmails.map((e) => ({ value: e, label: e, selected: e === this.mineEmail }));
    }
    get mineManyEmails() {
        return this.mineEmails.length > 1;
    }
    get mineHasRows() {
        return this.mineRows.length > 0;
    }
    get mineEmpty() {
        return !this.mineLoading && !this.mineHasRows;
    }
    handleMineEmail(evt) {
        this.mineEmail = evt.target.value;
    }

    mineCard(b) {
        const when = `${longDate.format(new Date(b.eventStart))}, ${timeFmt.format(new Date(b.eventStart))}`;
        const by = b.deadline ? `${longDate.format(new Date(b.deadline))}, ${timeFmt.format(new Date(b.deadline))}` : '';
        const n = b.seats || 1;
        const tickets = `${n} ${b.isVip ? 'VIP ' : ''}ticket${n > 1 ? 's' : ''}`;
        const card = {
            key: b.manageToken, eventId: b.eventId, name: b.eventName, when, venue: b.venue, tickets, reference: b.reference,
            label: '', detail: '', tone: 'status', payToken: b.payToken, ticketToken: b.ticketToken
        };
        switch (b.status) {
            case 'CONFIRMED':
                card.label = 'Confirmed';
                card.tone = 'status status--ok';
                card.detail = b.seatLabels ? `Ticket numbers ${b.seatLabels}.` : '';
                break;
            case 'OFFER':
                card.label = 'A seat is waiting';
                card.tone = 'status status--hot';
                card.detail = `Pay by ${by}. The first to pay gets it.`;
                break;
            case 'APPROVED':
                card.label = 'Approved, pay to confirm';
                card.tone = 'status status--hot';
                card.detail = `Pay by ${by}. Pay before then and the ticket is yours.`;
                break;
            case 'HOLD':
                card.label = 'Payment in progress';
                card.tone = 'status status--hot';
                card.detail = `Your tickets are held until ${timeFmt.format(new Date(b.deadline))}. If the payment fails they go back on sale.`;
                break;
            case 'WAITLIST':
                card.label = 'On the waitlist';
                card.detail = b.position ? `You are number ${b.position} in line. We email you a pay link if a seat frees up.` : 'We email you a pay link if a seat frees up.';
                break;
            case 'REQUESTED':
                card.label = 'Waiting for approval';
                card.detail = 'Our team reads every VIP request and will email you.';
                break;
            case 'REJECTED':
                card.label = 'Not approved';
                break;
            default:
                card.label = 'Expired';
                card.detail = b.eventOver ? '' : 'This one ran out before it was paid.';
        }
        card.people = (b.people || []).map((p, i) => ({
            key: `${b.manageToken}-${i}`,
            name: p.name,
            line: [p.isBooker ? 'you' : '', p.ticketNumber ? `ticket ${p.ticketNumber}` : ''].filter(Boolean).join(' · '),
            ticketToken: p.ticketToken,
            hasTicket: Boolean(p.ticketToken)
        }));
        card.showPeople = card.people.length > 1;
        card.hasPay = Boolean(b.payToken);
        card.hasTicket = Boolean(b.ticketToken) && !card.showPeople;
        return card;
    }
    get mineShown() {
        return this.mineRows.filter((b) => (b.guestEmail || '').toLowerCase() === this.mineEmail);
    }
    get mineUpcoming() {
        return this.mineShown.filter((b) => !b.eventOver).map((b) => this.mineCard(b));
    }
    get minePast() {
        return this.mineShown.filter((b) => b.eventOver).map((b) => this.mineCard(b));
    }
    get hasUpcoming() {
        return this.mineUpcoming.length > 0;
    }
    get hasPast() {
        return this.minePast.length > 0;
    }

    handleMinePay(evt) {
        this.openPayLink(evt.currentTarget.dataset.token);
    }
    handleMineTicket(evt) {
        this.openTicket(evt.currentTarget.dataset.token);
    }
    handleMineAsk(evt) {
        this.mineAsk = evt.target.value;
        this.mineAskError = undefined;
    }
    get mineAskClass() {
        return this.mineAskError ? 'input input--error' : 'input';
    }
    /** Always the same answer, whether or not the address has booked: it shows nothing about who has. */
    async sendMineLink() {
        const email = this.mineAsk.trim();
        if (!EMAIL.test(email)) {
            this.mineAskError = 'Enter the email address you booked with.';
            return;
        }
        this.mineAsking = true;
        try {
            await sendMyEventsLink({ email });
        } catch (e) {
            // the answer is the same either way
        }
        this.mineAsking = false;
        this.mineAsked = true;
    }
    forgetDevice() {
        writeDevice([]);
        this.mineRows = [];
        this.mineEmail = '';
    }

    // ------------------------------------------------------------ done

    get doneConfirmed() {
        return !this.flash && this.result?.status === 'Confirmed';
    }
    get doneRejoined() {
        return this.flash === 'rejoined';
    }
    get doneGone() {
        return this.flash === 'gone';
    }
    get doneRefund() {
        return this.flash === 'refund';
    }
    get doneAgain() {
        return this.flash === 'again';
    }
    get mailTo() {
        return this.guest.email || 'your email';
    }
    get doneRequested() {
        return this.result?.status === 'Requested';
    }
    get doneInterested() {
        return this.result?.status === 'Interested';
    }

    scrollTop() {
        // eslint-disable-next-line @lwc/lwc/no-async-operation
        requestAnimationFrame(() => window.scrollTo({ top: 0, behavior: 'smooth' }));
    }

    get year() {
        return new Date().getFullYear();
    }
}
