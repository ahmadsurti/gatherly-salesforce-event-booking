/*
 * gatherlySite: the whole public Gatherly website as one Lightning web component. Guests need no login. It is a small single-page
 * app: this one component swaps between screens (views), and every call to Salesforce goes to GatherlySiteController (Apex). The page
 * never reads or writes records directly.
 *
 * How it connects
 *   Template and style: gatherlySite.html (layout) and gatherlySite.css, plus the shared theme c/gatherlyTheme (colours, fonts).
 *   Child components used in the template:
 *     c-gatherly-mark     the logo (header and footer)
 *     c-gatherly-filters  the filter chips on the home page. This file passes in the events and the count of matches and listens
 *                         for its 'change' event. What each filter means is decided in c/gatherlyFilterRules (applyFilters below).
 *     c-gatherly-quip     the "Did you know?" box on the event page
 *     c-gatherly-vessel   the filling vessel on the event page (how full the event is)
 *     c-gatherly-pass     the ticket card, on the ticket page and on the done page
 *   Not used here: c-gatherly-seat-map and c-gatherly-event-seat-map. They belong to Salesforce record pages, not the public site.
 *   Static resources: GatherlyIllustration (home drawing), GatherlyRazorpay (payment window page), GatherlyCaptcha (spam check page).
 *   Apex methods called (all in GatherlySiteController), by area:
 *     events         getEvents, getEvent, pulse
 *     booking        captureLead, alreadyBooked, startCheckout, requestVip, joinInterested
 *     payment        gatewaySession, paymentStatus, payTest (test gateway only)
 *     pay links      payInfo, startVipCheckout, requestAgain
 *     ticket         ticket
 *     My events      myBookings, sendMyEventsLink, openMyEventsLink
 *     refunds        requestRefund (My events, emails the booker a link), refundOffer and confirmRefund (the refund page, ?refund=token)
 *     contact form   captchaSiteKey, submitEnquiry (a question: makes a Lead), submitHelp (help with a booking: makes a support Case)
 *
 * Views (the `view` field; each one is a block in gatherlySite.html)
 *   list      home: headline, filters, event cards. The start screen (goHome).
 *   detail    one event: facts, speakers, availability, vessel (openEvent).
 *   book      booking form. Steps 1 Tickets, 2 Details, 3 Review, held in `step` (startBooking, next, submit).
 *   pay       payment page with the seat-hold countdown (beginPayment): test buttons, or the Razorpay window for a real gateway.
 *   paylink   pay page opened from an emailed link (?pay=token) or from My events: a VIP approval or a waitlist offer (openPayLink).
 *   done      end screens: confirmed, request sent, on the waitlist, and special cases chosen by `flash` (afterPayment, handleLinkPay).
 *   mine      My events: the bookings this device holds secrets for (openMine, openMineLink).
 *   ticket    one person's ticket, the page a QR code opens (?ticket=token) (openTicket).
 *   refund    confirm a refund from the emailed link (?refund=token) (openRefund, handleRefundConfirm).
 *   contact   one form with two choices: a question or event idea (a Lead) or help with a booking (a Case), both behind a Cloudflare Turnstile spam check (openContact).
 * State that works across views: header hide on scroll (navHidden), the floating filter bar (barPast), the live seat-number checks
 * (pulseTimer), the payment hold countdown (secondsLeft, timer) and the payment window (rzpOpen).
 *
 * Read order: constants and helpers, state fields, connectedCallback, loadEvents and openEvent, the booking steps
 * (startBooking > next > submit > beginPayment > waitForConfirmation > afterPayment), then pay links, My events and the contact form.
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
import submitHelp from '@salesforce/apex/GatherlySiteController.submitHelp';
import requestRefund from '@salesforce/apex/GatherlySiteController.requestRefund';
import refundOffer from '@salesforce/apex/GatherlySiteController.refundOffer';
import confirmRefund from '@salesforce/apex/GatherlySiteController.confirmRefund';
import helpArticles from '@salesforce/apex/GatherlySiteController.helpArticles';
import helpArticle from '@salesforce/apex/GatherlySiteController.helpArticle';
import pulse from '@salesforce/apex/GatherlySiteController.pulse';
import myBookings from '@salesforce/apex/GatherlySiteController.myBookings';
import sendMyEventsLink from '@salesforce/apex/GatherlySiteController.sendMyEventsLink';
import openMyEventsLink from '@salesforce/apex/GatherlySiteController.openMyEventsLink';

// Quick checks in the browser, for instant feedback only. The server checks again (GatherlyService.requireDetails and
// GatherlyService.people), so these are never the only line of defence.
const EMAIL = /^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$/;
const PHONE = /^\+?[0-9 ()-]{7,20}$/;
// Labels of the three booking steps. The current step is the number in `step` (1 Tickets, 2 Details, 3 Review).
const STEPS = ['Tickets', 'Details', 'Review'];
// how the booking form words what an email already has for the event (see GatherlyService.alreadyBooked)
const BOOKED_AS = {
    Confirmed: 'already has a ticket for this event',
    Approved: 'already has a booking for this event that is waiting for payment',
    'Pending Payment': 'already has a booking for this event that is waiting for payment',
    Requested: 'already has a VIP request for this event waiting for approval',
    Interested: 'is already on the waitlist for this event'
};

// Header hide-on-scroll (see updateNav). NAV_SLOP is a dead zone: the page must scroll this far in one direction before the header
// changes state, so trackpad jitter and touch-screen bounce do not make it flicker. HEADER_PX is the header's height (68px) plus its
// 1px border. gatherlySite.css repeats the number (.hero__stage top, .sheet min-height), so change both places together.
const NAV_SLOP = 8; // px of scrolling in one direction before the header hides or returns
const HEADER_PX = 69; // the sticky header's height and border (also in gatherlySite.css)
// An empty person card for the booking form. `type` is 'individual' or 'company'; company and jobTitle only count for company.
const blankPerson = () => ({ firstName: '', lastName: '', email: '', phone: '', type: 'individual', company: '', jobTitle: '' });

// Live seat numbers on the event page (see startPulse): how often to check, and when to give up on a tab left open.
const PULSE_MS = 20000; // the event page asks for fresh seat numbers this often while it is open
const PULSE_MAX_MS = 15 * 60 * 1000; // a tab left open stops asking after this long; tapping the vessel starts it again
// My events without a login. Guests have no account, so each booking gets a secret (its manage token, 32 characters) from the
// server, and this browser keeps only that secret in localStorage. The My events page sends the secrets to the server and gets the
// bookings back. There is no lookup by email address, so typing someone else's email shows nothing. On a new device the guest asks
// for a one-time emailed link instead (sendMineLink, openMineLink). Nothing else is stored, and only the newest 30 secrets are kept.
const DEVICE_KEY = 'gatherly.mine';
// Reads the saved secrets. Anything that is not a 32-character string is ignored, so a damaged entry cannot break the page.
const readDevice = () => {
    try {
        const list = JSON.parse(window.localStorage.getItem(DEVICE_KEY));
        return Array.isArray(list) ? list.filter((x) => x && typeof x.t === 'string' && x.t.length === 32) : [];
    } catch (e) {
        return [];
    }
};
// Saves the secrets (newest 30 only).
const writeDevice = (list) => {
    try {
        window.localStorage.setItem(DEVICE_KEY, JSON.stringify(list.slice(-30)));
    } catch (e) {
        // private browsing: My events then needs the emailed link
    }
};

// Every date and time on the site is shown in India time (IST), whatever time zone the visitor is in. The page labels times 'IST'.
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

// The event type's colour name (Green, Orange, Lime, Ice, Mint) as a lower-case key into GRADIENT, LIQUID and the .type-line--* classes.
const colorKey = (e) => (e.typeColor || 'Green').toLowerCase();
const money = (n) => '\u20B9' + new Intl.NumberFormat('en-IN', { maximumFractionDigits: 2 }).format(n || 0);
// Apex errors reach the page as e.body.message. The controller turns its own exceptions into readable text (GatherlySiteController.toAura).
const errorText = (e) => e?.body?.message || e?.message || 'Something went wrong. Please try again.';

export default class GatherlySite extends LightningElement {
    // ---------------------------------------------------------- state
    // `view` decides which block of gatherlySite.html is shown. The other fields belong to one view each; the comments say which.
    view = 'list'; // list | detail | book | pay | paylink | ticket | contact | mine | refund | help | done
    loading = true;
    error;
    events = [];
    shapes = {}; // picture url -> "tall" | "wide", measured once it loads
    heroArt = HERO_ART;
    activeFilters = []; // set by the filter bar (c-gatherly-filters)

    // Help page (view help): the Knowledge articles guests may read, the search box text, and the article that is open
    helpList = [];
    helpQuery = '';
    helpOpen;
    helpLoading = false;

    // event page and booking form (views detail and book)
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

    // `result` is what the server returned for a finished booking, request or waitlist join (reference, status, ticket numbers, tokens).
    // Setting it also loads the booker's ticket for the done page when the booking is already Confirmed.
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

    /** Fetches the booker's own ticket (GatherlySiteController.ticket) so the done page can show the ticket card straight away. */
    async loadDoneTicket(token) {
        try {
            const t = await ticketInfo({ token });
            if (this._result?.ticketToken === token && t.state === 'VALID') this.doneTicket = t; // the guest may have left the page meanwhile
        } catch (e) {
            // the page then shows the success banner and the email note, without the card
        }
    }
    // payment and pay link (views pay, paylink and done)
    checkout; // an open payment: { session, result }
    link; // the VIP pay-link page: { token, info }
    flash; // 'gone' | 'refund' | 'again' | undefined: special end screens
    pulseTimer;
    pulseSince; // when the current run of checks began
    pulseAt; // when the numbers on the event page were last checked
    pulsing = false;
    mineRows = []; // My events: the bookings this device holds secrets for
    mineEmail = ''; // which address's bookings are showing
    // header and filter bar behaviour while scrolling (see updateNav and updateBarDock)
    navHidden = false; // the header has slid out of view (scrolling down)
    navAnchor = 0; // where the scroll last changed direction
    barPast = false; // home page: the filter bar has scrolled up under the header
    barSlotHeight = 0;
    // booking form, step 3: the notice about emails that already have something for this event
    bookedBefore = []; // booking form: emails that already have something for this event
    checking = false; // booking form: looking that up
    // My events: loading state, the bad-link notice and the "email me a link" form
    mineLoading = false;
    mineBadLink = false;
    mineAsk = '';
    mineAskError;
    mineAsked = false;
    mineAsking = false;
    // payment page: seconds left of the seat hold (timer redraws it every second)
    secondsLeft = 0;
    timer;
    // refunds: the panel open on a My events card (refundKey = that booking's secret), the tickets ticked, and the confirmation page (view refund)
    refundKey;
    refundPick = [];
    refundBusy = false;
    refundError;
    refundSentTo; // the booker's email once the confirmation link has been sent
    refundOfferData;
    refundResult;
    refundToken;

    // contact form (view contact) and its spam check
    enq = { kind: 'question', reference: '', topic: '', firstName: '', lastName: '', email: '', phone: '', company: '', message: '', eventId: '', website: '' };
    enqErrors = {};
    enqSent = false;
    enqError;
    captchaToken = '';
    // real gateway: the full-screen payment window (an iframe) and what it reported
    rzpOpen = false;
    rzpSrc = RAZORPAY_PAGE;
    rzpSession;
    rzpFailReason = '';
    // Cloudflare Turnstile frame (see startCaptcha)
    captchaSrc;
    captchaOpen = false; // true only while Cloudflare is not sure and needs a click

    /**
     * Runs when the component is added to the page. The URL decides the first screen: ?pay=<token> (VIP approval or waitlist offer
     * email), ?ticket=<token> (QR code or ticket email) and ?mine=<token> (My events email) each open their own page and skip the event
     * list. Otherwise the event list loads, and ?event=<id> then opens that event. The scroll listener is on window because the whole
     * page scrolls, not an inner box; disconnectedCallback removes it again.
     */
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
        const refundToken = params.get('refund');
        if (refundToken) {
            this.openRefund(refundToken);
            return;
        }
        if (params.has('help')) {
            this.startCaptcha(); // the Help page links to the contact form, which needs the spam check
            this.openHelp(params.get('help'));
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

    // ---------------------------------------------------------- hero and header scroll behaviour

    /** After every render: the home page may have just opened with the page already scrolled (back from an event), so check the bar. */
    renderedCallback() {
        this.updateBarDock();
        // the Help article text is rich text from Knowledge (cleaned of scripts when saved), put in by hand: lwc:dom="manual" cannot bind html
        const answer = this.template.querySelector('.help__answer');
        if (answer && this.helpOpen && answer.dataset.shown !== this.helpOpen.urlName) {
            answer.innerHTML = this.helpOpen.answer || '';
            answer.dataset.shown = this.helpOpen.urlName;
        }
    }

    // The window scroll listener. An arrow property (not a method) so that the very same function can be removed in disconnectedCallback.
    // Only fields the template reads (navHidden, barPast) cause a re-render, so most scroll events cost almost nothing.
    onPageScroll = () => {
        this.updateNav();
        this.updateBarDock();
    };

    /**
     * The header slides away while scrolling down and returns as soon as the visitor scrolls up (or is near the top).
     * navAnchor is the scroll position where the direction last changed. The header only flips once the page has moved more than
     * NAV_SLOP px past that anchor, and the anchor then moves to the current position. Within HEADER_PX of the top it is always shown.
     * The sliding itself is CSS (.masthead--hidden in gatherlySite.css).
     */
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
     * screen instead (class is-docked in gatherlySite.css). A fixed box leaves the page flow, so the hero's slot (.hero__bar) is given the
     * bar's measured height (barSlotHeight) and nothing below it jumps. Scrolling back up puts the bar back in its slot.
     * Runs on every scroll and after every render, because the page can open already scrolled (for example when returning from an
     * event). The height is measured only while the bar is still in the slot: once it is fixed, the slot is empty. It returns early
     * when nothing changed, so scrolling does not cause re-renders.
     */
    updateBarDock = () => {
        const slot = this.template.querySelector('.hero__bar');
        const past = Boolean(slot) && slot.getBoundingClientRect().bottom < HEADER_PX;
        if (past === this.barPast) return;
        if (past) this.barSlotHeight = slot.offsetHeight; // measured while the bar is still in the slot
        this.barPast = past;
    };

    // barClass and barSlotStyle apply the docked look and the placeholder height in the template. The bar only docks on the home page.
    get barDocked() {
        return this.isList && this.barPast;
    }
    get barClass() {
        return this.barDocked ? 'is-docked' : '';
    }
    get barSlotStyle() {
        return this.barDocked ? `min-height: ${this.barSlotHeight}px` : '';
    }

    // ---------------------------------------------------------- clean-up and the spam check frame

    /** Runs when the component is removed: stops the timers and window listeners so nothing keeps running after the page is gone. */
    disconnectedCallback() {
        window.removeEventListener('scroll', this.onPageScroll);
        clearInterval(this.timer);
        clearInterval(this.pulseTimer);
        window.removeEventListener('message', this.onCaptchaMessage);
        window.removeEventListener('message', this.onRzpMessage);
    }

    /**
     * The check runs in its own frame (Cloudflare's script cannot run inside the site's sandbox) and reports back by message.
     * Only messages from our own origin that are marked source 'gatherly-captcha' are accepted.
     */
    onCaptchaMessage = (evt) => {
        const d = evt.data;
        if (!d || d.source !== 'gatherly-captcha' || evt.origin !== window.location.origin) return;
        if (typeof d.token === 'string') this.captchaToken = d.token;
        if (typeof d.open === 'boolean') this.captchaOpen = d.open;
    };

    // ------------------------------------------------------------ data loading (event list, one event, live seat numbers)

    /** Loads the event list for the home page (getEvents). Runs at start and on every return home, so seat counts are fresh. */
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

    /**
     * Picks an event's pictures: a tall one (poster) and a wide one (banner), falling back to whichever exists. The CSS shows the poster
     * on wide cards, and the banner on stacked cards and on the event page cover (.art--poster and .art--banner).
     */
    pictures(e) {
        const urls = e.imageUrls || [];
        const poster = urls.find((u) => this.shapes[u] === 'tall');
        const banner = urls.find((u) => this.shapes[u] === 'wide');
        const any = poster || banner;
        return { poster: poster || any, banner: banner || any, has: Boolean(any) };
    }

    /** Opens the event page (view detail). Used by every "open this event" button (handleOpen) and by the ?event= link. */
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

    /** One live check (pulse). Skipped while the previous one is still running; the answer is dropped if the guest has already moved to another page or event. */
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

    // ------------------------------------------------------------ views: which screen is showing (getters the template reads)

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
    get isRefund() {
        return this.view === 'refund';
    }
    get isMine() {
        return this.view === 'mine';
    }
    // Header highlight: Events stays on for every page except Contact and My events.
    get eventsNavClass() {
        return `nav-link${this.view === 'contact' || this.view === 'mine' || this.view === 'help' ? '' : ' nav-link--on'}`;
    }
    get contactNavClass() {
        return `nav-link${this.view === 'contact' ? ' nav-link--on' : ''}`;
    }
    get mineNavClass() {
        return `nav-link${this.view === 'mine' ? ' nav-link--on' : ''}`;
    }
    get eventsNavCurrent() {
        return this.view === 'contact' || this.view === 'mine' || this.view === 'help' ? null : 'page';
    }
    get contactNavCurrent() {
        return this.view === 'contact' ? 'page' : null;
    }
    get mineNavCurrent() {
        return this.view === 'mine' ? 'page' : null;
    }
    get isHelpPage() {
        return this.view === 'help';
    }
    get helpNavClass() {
        return `nav-link${this.view === 'help' ? ' nav-link--on' : ''}`;
    }
    get helpNavCurrent() {
        return this.view === 'help' ? 'page' : null;
    }
    get isPayLink() {
        return this.view === 'paylink';
    }

    // ---------------------------------------------------------- home page: filters, event cards, navigation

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

    /**
     * The header's "Let's Gather" button: scrolls to the events sheet (the block marked data-section="events"). From another page it goes
     * home first and waits 150 ms for the home page to render, because the target does not exist until then.
     */
    jump(evt) {
        const id = evt.currentTarget.dataset.to;
        if (this.view !== 'list') this.goHome();
        // eslint-disable-next-line @lwc/lwc/no-async-operation
        setTimeout(() => {
            const el = this.template.querySelector(`[data-section="${id}"]`);
            if (el) el.scrollIntoView({ behavior: 'smooth', block: 'start' });
        }, 150);
    }

    /**
     * Adds everything the template needs to one event: formatted dates, vessel shares, texts, class names and picture styles. Used for the
     * list rows (rows), the open event (ev) and "also coming up". `i` staggers the entrance animation of the cards (rowStyle).
     */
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

    /** The filter bar's `change` event: detail is the list of active filters. `matching`, `rows` and the count follow from it. */
    handleFilters(evt) {
        this.activeFilters = evt.detail;
    }
    /** The filters' "See N events" button: bring the events sheet up under the pinned filters (its scroll-margin leaves room for them). */
    scrollToEvents() {
        const sheet = this.template.querySelector('.sheet');
        if (sheet) sheet.scrollIntoView({ behavior: 'smooth', block: 'start' });
    }
    /** The "Clear filters" button of the empty list: asks the filter bar (its public clear method) to reset itself. */
    clearFilters() {
        this.template.querySelector('c-gatherly-filters').clear();
    }

    /** Any button that carries data-id (cards, "also coming up", My events, the done page) opens that event. */
    handleOpen(evt) {
        this.openEvent(evt.currentTarget.dataset.id);
    }

    // ------------------------------------------------------------ help (Knowledge articles)

    /** Header "Help" (or ?help=<article name>): the list of articles, or one article when a name is given. Reads Knowledge through GatherlyHelp. */
    async openHelp(urlName) {
        clearInterval(this.timer);
        this.flash = undefined;
        this.link = undefined;
        this.helpOpen = undefined;
        this.helpQuery = '';
        this.view = 'help';
        this.helpLoading = true;
        try {
            if (!this.helpList.length) {
                this.helpList = await helpArticles();
            }
            if (urlName) {
                this.helpOpen = (await helpArticle({ urlName })) || undefined;
            }
        } catch (e) {
            this.error = errorText(e);
        }
        this.helpLoading = false;
        this.scrollTop();
    }
    handleHelpNav() {
        this.openHelp();
    }
    handleHelpSearch(evt) {
        this.helpQuery = evt.target.value;
    }
    async handleHelpPick(evt) {
        const urlName = evt.currentTarget.dataset.url;
        this.helpLoading = true;
        try {
            this.helpOpen = (await helpArticle({ urlName })) || undefined;
        } catch (e) {
            this.error = errorText(e);
        }
        this.helpLoading = false;
        this.scrollTop();
    }
    handleHelpBack() {
        this.helpOpen = undefined;
        this.scrollTop();
    }
    /** "Still need help?": the contact form with "Help with a booking" already chosen. */
    async handleHelpContact() {
        await this.openContact();
        this.enq = { ...this.enq, kind: 'help' };
    }
    /** The articles that match the search box (title or summary), grouped by topic in the order Registration, Payments, Technical. */
    get helpGroups() {
        const q = this.helpQuery.trim().toLowerCase();
        const hits = this.helpList.filter((a) => !q || `${a.title} ${a.summary || ''}`.toLowerCase().includes(q));
        return ['Registration', 'Payments', 'Technical']
            .map((t) => ({ topic: t, articles: hits.filter((a) => a.topic === t) }))
            .filter((g) => g.articles.length);
    }
    get helpNoResults() {
        return !this.helpLoading && !this.helpGroups.length;
    }
    get helpNoneOpen() {
        return !this.helpOpen;
    }

    /** Header "Contact": shows the contact form fresh. It makes sure the events are loaded, for its "Interested in" list. */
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

    /** Logo, "Events" and "See all events": back to the home page. Drops any pay link, end screen and open event, and reloads the list. */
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

    // ------------------------------------------------------------ detail (the event page)

    // The open event with all display fields added (see decorate). An empty object when no event is open, so the template can read ev.* safely.
    get ev() {
        return this.event ? this.decorate(this.event) : {};
    }

    // Up to three other events for the "Also coming up" strip.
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

    /** The event page's main button: opens the booking form on step 1. The booker's details already typed are kept, so going back and forth loses nothing. */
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

    // ------------------------------------------------------------ booking form and validation (steps 1 Tickets, 2 Details, 3 Review)

    // Feeds the progress list at the top of the form: each step is done, now or todo.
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

    // Person 0 is the booker (this.guest); person i is others[i - 1].
    setPerson(i, patch) {
        if (i === 0) this.guest = { ...this.guest, ...patch };
        else this.others = this.others.map((p, k) => (k === i - 1 ? { ...p, ...patch } : p));
    }

    // One handler for every text field: data-index says which person, `name` says which field. Typing clears that field's error.
    handlePersonInput(evt) {
        const i = Number(evt.target.dataset.index);
        const field = evt.target.name;
        this.setPerson(i, { [field]: evt.target.value });
        if (this.fieldErrors[`${i}.${field}`]) this.fieldErrors = { ...this.fieldErrors, [`${i}.${field}`]: undefined };
    }

    // The Individual / Company switch. Choosing Individual blanks company and job title, so they cannot be sent by mistake.
    handleType(evt) {
        const { index, type } = evt.currentTarget.dataset;
        this.setPerson(Number(index), type === 'company' ? { type } : { type, company: '', jobTitle: '' });
    }

    /**
     * One card per ticket: the booker first, then everyone else. Every person needs a name and an email; only the booker needs a phone.
     * Autocomplete hints are given to the booker's card only, so the browser does not offer the booker's saved details for other people.
     */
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

    /**
     * Step 2 "Continue": checks every person's card and fills fieldErrors. An email repeated inside one booking is rejected, because each
     * person gets their own Lead and ticket and an email is how they are found. The server repeats the important checks.
     */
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

    // Keeps `others` at seatCount - 1 cards. Fewer tickets drop cards from the end and more tickets add blank ones, so typed details survive.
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

    /**
     * "Continue" on steps 1 and 2. Leaving step 2 validates the cards, then saves a Lead for every person (captureLead): from here on
     * they are a Lead for this event whether or not they ever pay. That call is fire and forget: if it fails the booking still works,
     * because startCheckout creates the Leads again. Then the already-booked check runs. `checking` stops a second click meanwhile.
     */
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

    /**
     * Who on this form already has a booking, request or waitlist place for this event (alreadyBooked). The answer maps each lower-case
     * email to an Opportunity stage, worded by BOOKED_AS. It is only a heads-up on step 3, never a block (booking again for a colleague
     * is legitimate), so any failure just means no notice.
     */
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

    /**
     * The last button of step 3. Which Apex call it makes depends on `mode` (see the getter): BOOK calls startCheckout, and state 'PAY' means
     * a payment is needed so the pay view opens (a free event comes back confirmed and goes straight to done); REQUEST calls requestVip;
     * INTEREST calls joinInterested. The booking secret is remembered on this device (remember) so it shows under My events.
     */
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
    /** The choice at the top of the contact form: 'help' shows the booking reference and topic, and sends a support Case instead of a Lead. */
    get isHelp() {
        return this.enq.kind === 'help';
    }
    get kindOptions() {
        return [
            { value: 'question', label: 'A question or an event idea', selected: !this.isHelp },
            { value: 'help', label: 'Help with a booking', selected: this.isHelp }
        ];
    }
    get topicOptions() {
        return [['', 'Not sure'], ['Payments', 'Payment or refund'], ['Registration', 'My ticket or booking'], ['Technical', 'The website or something else']].map(([value, label]) => ({
            value, label, selected: this.enq.topic === value
        }));
    }
    get isOptionalMessage() {
        return !this.isHelp;
    }
    get contactTitle() {
        return this.isHelp ? 'Get help' : 'Get in touch';
    }
    get contactLede() {
        return this.isHelp
            ? 'Tell us what went wrong with your booking, ticket or payment. Add the booking reference from your email if you have it.'
            : 'Questions, a group booking, or an event you would like us to run? Tell us and we will reply.';
    }
    get enqMessageClass() {
        return `input${this.enqErrors.message ? ' input--error' : ''}`;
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

    /** After a failed send: forgets the used token and asks the frame (postMessage) for a fresh one, because a Turnstile token works only once. */
    resetCaptcha() {
        this.captchaToken = '';
        const frame = this.template.querySelector('.captcha');
        if (frame && frame.contentWindow) frame.contentWindow.postMessage({ reset: true }, '*');
    }

    /**
     * "Send message" on the contact form. Checks name and email here, waits for the spam-check token, then calls submitEnquiry, which
     * creates a Lead. `website` is a honeypot (a hidden input, class .hp): people never see it, bots fill it, and the server drops those.
     */
    async submitEnq() {
        this.enqError = undefined;
        const g = this.enq;
        const errors = {};
        if (!g.firstName.trim()) errors.firstName = 'Enter your first name.';
        if (!g.lastName.trim()) errors.lastName = 'Enter your last name.';
        if (!EMAIL.test(g.email.trim())) errors.email = 'Enter a valid email, like name@company.com.';
        if (this.isHelp && !g.message.trim()) errors.message = 'Tell us what you need help with.';
        this.enqErrors = errors;
        if (Object.keys(errors).length) return;
        this.submitting = true;
        try {
            await this.waitForCaptcha();
            if (!this.captchaToken) {
                this.enqError = "We couldn't confirm you're human yet. Please wait a moment and try again, or reload the page.";
                return;
            }
            const guest = { firstName: g.firstName.trim(), lastName: g.lastName.trim(), email: g.email.trim(), phone: g.phone.trim(), company: g.company.trim() };
            if (this.isHelp) {
                await submitHelp({ guest, reference: g.reference.trim(), topic: g.topic, message: g.message, captchaToken: this.captchaToken, website: g.website });
            } else {
                await submitEnquiry({ guest, eventId: g.eventId || null, message: g.message, captchaToken: this.captchaToken, website: g.website });
            }
            this.enqSent = true;
            this.scrollTop();
        } catch (e) {
            this.enqError = errorText(e);
            this.resetCaptcha();
        } finally {
            this.submitting = false;
        }
    }

    // ------------------------------------------------------------ checkout and payment

    /**
     * Opens the payment page for an open checkout `co` (from startCheckout or startVipCheckout): co.session has the reference, amount and
     * hold end (expiresAt), co.result the reference and seats. The countdown is only a display; the server frees the seats when the hold
     * ends (7 minutes by default, set in Gatherly_Settings).
     */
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

    // The two buttons of the test payment screen (test gateway only): pay, or make the payment fail on purpose.
    async handlePay() {
        await this.finishPayment(true);
    }
    async handlePayFail() {
        await this.finishPayment(false);
    }

    // session.mode is FAKE for the built-in test gateway. Any other value is a real gateway (Razorpay), which uses the payment window.
    get isFakePay() {
        return this.checkout?.session?.mode === 'FAKE';
    }

    /**
     * "Pay" with a real gateway: asks the server to create the gateway order (gatewaySession), then opens the payment window in a
     * full-screen frame. The window is a static resource page (GatherlyRazorpay) on our own origin, because Razorpay's script cannot run
     * inside the site's sandbox. The page and this component talk by postMessage (see onRzpMessage).
     */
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

    /**
     * Messages from the payment window. Only messages from our own origin marked source 'gatherly-razorpay' are accepted.
     *   ready:             the window has loaded; answer with the gateway session so it can open Razorpay's checkout
     *   paid:              Razorpay reported success inside the browser. This is not trusted: close the window and wait for the server
     *   failed:            remember the reason, to show it if the guest then closes the window
     *   dismissed / error: the guest closed the window or it broke; close it and show a message (the tickets stay held until the hold ends)
     */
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
     * The payment window said "paid", but the browser's word confirms nothing: Razorpay's signed webhook does (GatherlyRazorpayWebhook
     * confirms the booking on the server). Ask the server (paymentStatus) every 2 seconds, up to 30 times (a minute), until the booking is
     * Confirmed, or NeedsRefund when the money arrived after the seats were lost. Any other status, even Expired (the hold may have
     * lapsed while the webhook is on its way), only means "not yet". After a minute the guest is told not to pay again.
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

    /** Test gateway only: tells the server the test payment succeeded or failed (payTest) and shows the outcome. */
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

    /**
     * The one place where every payment ends. Confirmed: the done page. NeedsRefund: the done page with the refund notice (the money
     * arrived after the seats were gone). Anything else means the payment failed or was cancelled and the seats are free again, so the
     * guest goes back to the form (or to the pay link) with the event reloaded to show the real seat count.
     */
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

    /**
     * Opens the ticket page: from ?ticket=<token> (QR code, ticket email) or an "Open ticket" button in My events. The server answers
     * state VALID, VOID (booking cancelled or expired) or INVALID. Any error is shown as INVALID, so a bad link never reveals anything.
     */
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

    // ------------------------------------------------------------ VIP and waitlist pay link

    /**
     * Opens the pay page for ?pay=<token> (the link in a VIP approval or waitlist offer email) or "Pay now" in My events. payInfo returns
     * state READY, PAID, EXPIRED or INVALID, and isOffer tells a waitlist offer from an approved VIP request. The guest is greeted by name.
     */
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

    /**
     * "Pay for my ticket" on a pay link. The server tries to hold the seats now (startVipCheckout): PAY opens the payment page,
     * CONFIRMED means it was already paid, GONE means someone paid first (the guest keeps their place on the waitlist), and any other
     * state reloads the link page to show what changed.
     */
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

    /** An expired offer or approval: "Back on the waitlist" or "Request again" (requestAgain), then the matching end screen. */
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

    // ------------------------------------------------------------ my events (no login: the bookings this device holds secrets for)

    /**
     * Called after a booking is made (submit): saves its manage token on this device, with the email it was made with, so the booking
     * shows under My events. The token is a secret handed out by the server; it is the only thing kept here.
     */
    remember(res) {
        if (!res?.manageToken) return;
        const email = (this.guest.email || '').trim().toLowerCase();
        writeDevice([...readDevice().filter((x) => x.t !== res.manageToken), { t: res.manageToken, e: email }]);
    }

    /** Header "My events" (and the link on the done page): shows the page and loads the bookings for the secrets held on this device. */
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

    /**
     * Asks for exactly the bookings this device holds secrets for; secrets nobody recognises are dropped. Whatever comes back is written
     * to storage again, so storage only ever holds secrets the server still knows.
     */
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

    // Stores the bookings and keeps the selected "made with" email valid (it falls back to the first address).
    takeMine(bookings) {
        this.mineRows = bookings || [];
        const emails = this.mineEmails;
        if (!emails.includes(this.mineEmail)) this.mineEmail = emails[0] || '';
    }

    /**
     * Opens My events from ?mine=<token>, the one-time link in the "On a new device?" email: this device then holds the secrets of that
     * address's bookings, and loadMine reads them all. A used or expired link shows a notice instead.
     */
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

    /**
     * Turns one booking from the server into the card the template shows. b.status is CONFIRMED, OFFER (waitlist offer), APPROVED (VIP
     * approved, not paid), HOLD (payment in progress), WAITLIST, REQUESTED, REJECTED, or anything else (expired). The status sets the
     * label, the colour (tone) and the detail line, and the buttons: Pay now when there is a pay token, Open ticket per person.
     */
    mineCard(b) {
        const when = `${longDate.format(new Date(b.eventStart))}, ${timeFmt.format(new Date(b.eventStart))}`;
        const by = b.deadline ? `${longDate.format(new Date(b.deadline))}, ${timeFmt.format(new Date(b.deadline))}` : '';
        const n = b.seats || 1;
        const tickets = `${n} ${b.isVip ? 'VIP ' : ''}ticket${n > 1 ? 's' : ''}`;
        const card = {
            key: b.manageToken, eventId: b.eventId, name: b.eventName, when, venue: b.venue, tickets, reference: b.reference,
            label: '', detail: '', tone: 'status', payToken: b.payToken, ticketToken: b.ticketToken
        };
        card.canRefund = Boolean(b.canRefund);
        card.refundOpen = card.canRefund && this.refundKey === b.manageToken;
        card.refundSent = card.refundOpen && Boolean(this.refundSentTo);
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
            case 'REFUNDED':
                card.label = 'Refunded';
                card.detail = 'These tickets were refunded. The money goes back to the card or account you paid with.';
                break;
            default:
                card.label = 'Expired';
                card.detail = b.eventOver ? '' : 'This one ran out before it was paid.';
        }
        card.people = (b.people || []).map((p, i) => ({
            key: `${b.manageToken}-${i}`,
            name: p.name,
            line: [p.isBooker ? 'you' : '', p.ticketNumber ? `ticket ${p.ticketNumber}` : '', p.refunded ? 'refunded' : ''].filter(Boolean).join(' · '),
            ticketToken: p.ticketToken,
            hasTicket: Boolean(p.ticketToken),
            refunded: Boolean(p.refunded),
            picked: this.refundPick.includes(p.ticketToken)
        }));
        card.refundPeople = card.people.filter((p) => p.hasTicket);
        card.showPeople = card.people.length > 1;
        card.hasPay = Boolean(b.payToken);
        card.hasTicket = Boolean(b.ticketToken) && !card.showPeople;
        return card;
    }
    // The bookings of the selected email address, split into upcoming and past by the server's eventOver flag.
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

    // "Pay now" reuses the pay link page and "Open ticket" reuses the ticket page; both are opened with the secret in data-token.
    handleMinePay(evt) {
        this.openPayLink(evt.currentTarget.dataset.token);
    }
    handleMineTicket(evt) {
        this.openTicket(evt.currentTarget.dataset.token);
    }
    // ---- refunds on My events: tick people, then "Email me a confirmation link" (requestRefund). The refund itself waits for that link.
    handleRefundOpen(evt) {
        this.refundKey = this.refundKey === evt.currentTarget.dataset.key ? undefined : evt.currentTarget.dataset.key;
        this.refundPick = [];
        this.refundError = undefined;
        this.refundSentTo = undefined;
    }
    handleRefundPick(evt) {
        const t = evt.target.dataset.token;
        this.refundPick = evt.target.checked ? [...this.refundPick, t] : this.refundPick.filter((x) => x !== t);
    }
    get refundNothingPicked() {
        return this.refundPick.length === 0;
    }
    async handleRefundRequest() {
        this.refundBusy = true;
        this.refundError = undefined;
        try {
            await requestRefund({ manageToken: this.refundKey, ticketTokens: this.refundPick });
            this.refundSentTo = this.mineRows.find((b) => b.manageToken === this.refundKey)?.guestEmail;
        } catch (e) {
            this.refundError = errorText(e);
        } finally {
            this.refundBusy = false;
        }
    }

    // ---- the refund page, opened by the emailed link (?refund=token): shows what will be refunded, and Confirm does it
    async openRefund(token) {
        this.refundToken = token;
        this.view = 'refund';
        this.refundBusy = true;
        this.refundError = undefined;
        this.refundResult = undefined;
        window.history.replaceState(null, '', window.location.pathname); // keep the secret out of the address bar
        try {
            this.refundOfferData = await refundOffer({ token });
        } catch (e) {
            this.refundOfferData = undefined;
            this.refundError = errorText(e);
        } finally {
            this.refundBusy = false;
        }
    }
    async handleRefundConfirm() {
        this.refundBusy = true;
        this.refundError = undefined;
        try {
            this.refundResult = await confirmRefund({ token: this.refundToken });
            this.refundOfferData = undefined;
        } catch (e) {
            this.refundError = errorText(e);
        } finally {
            this.refundBusy = false;
        }
    }
    get refundAmountText() {
        return this.refundOfferData ? `INR ${Number(this.refundOfferData.amount).toFixed(2)}` : '';
    }
    get refundPeopleText() {
        return (this.refundOfferData?.people || []).join(', ');
    }
    get refundWhen() {
        const d = this.refundOfferData?.eventStart ? new Date(this.refundOfferData.eventStart) : null;
        return d ? `${longDate.format(d)}, ${timeFmt.format(d)}` : '';
    }
    goMineFromRefund() {
        this.openMine();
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
    /** "Forget this device": clears the saved secrets and the list on screen. Nothing is cancelled; an emailed link brings the bookings back. */
    forgetDevice() {
        writeDevice([]);
        this.mineRows = [];
        this.mineEmail = '';
    }

    // ------------------------------------------------------------ done (end screens)

    // Which end screen shows: a booking outcome comes from result.status (Confirmed, Requested, Interested), and special cases set
    // `flash` ('gone', 'refund', 'again', 'rejoined'). Each getter below matches one block of the DONE section in gatherlySite.html.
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

    /** Used after every screen change. Waits one frame so the new screen is drawn first, then scrolls smoothly to the top. */
    scrollTop() {
        // eslint-disable-next-line @lwc/lwc/no-async-operation
        requestAnimationFrame(() => window.scrollTo({ top: 0, behavior: 'smooth' }));
    }

    get year() {
        return new Date().getFullYear();
    }
}
