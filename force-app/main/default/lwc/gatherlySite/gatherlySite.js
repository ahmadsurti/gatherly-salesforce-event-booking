import { LightningElement } from 'lwc';
import CAPTCHA_PAGE from '@salesforce/resourceUrl/GatherlyCaptcha';
import getEvents from '@salesforce/apex/GatherlySiteController.getEvents';
import getEvent from '@salesforce/apex/GatherlySiteController.getEvent';
import requestVip from '@salesforce/apex/GatherlySiteController.requestVip';
import joinInterested from '@salesforce/apex/GatherlySiteController.joinInterested';
import captureLead from '@salesforce/apex/GatherlySiteController.captureLead';
import startCheckout from '@salesforce/apex/GatherlySiteController.startCheckout';
import payInfo from '@salesforce/apex/GatherlySiteController.payInfo';
import startVipCheckout from '@salesforce/apex/GatherlySiteController.startVipCheckout';
import requestAgain from '@salesforce/apex/GatherlySiteController.requestAgain';
import payTest from '@salesforce/apex/GatherlySiteController.payTest';
import captchaSiteKey from '@salesforce/apex/GatherlySiteController.captchaSiteKey';
import submitEnquiry from '@salesforce/apex/GatherlySiteController.submitEnquiry';

const EMAIL = /^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$/;
const PHONE = /^\+?[0-9 ()-]{7,20}$/;
const STEPS = ['Your details', 'Seats', 'Review'];

const fmt = (opts) => new Intl.DateTimeFormat('en-IN', { timeZone: 'Asia/Kolkata', ...opts });
const longDate = fmt({ weekday: 'long', day: 'numeric', month: 'long' });
const timeFmt = fmt({ hour: 'numeric', minute: '2-digit' });
const dayFmt = fmt({ day: '2-digit' });
const monFmt = fmt({ month: 'short' });
const wkFmt = fmt({ weekday: 'short' });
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

const colorKey = (e) => (e.typeColor || 'Green').toLowerCase();
const typeKey = (type) => (type || '').toLowerCase().replace(/[^a-z]/g, '');
const money = (n) => '\u20B9' + new Intl.NumberFormat('en-IN', { maximumFractionDigits: 2 }).format(n || 0);
const errorText = (e) => e?.body?.message || e?.message || 'Something went wrong. Please try again.';

export default class GatherlySite extends LightningElement {
    view = 'list'; // list | detail | book | pay | paylink | contact | done
    loading = true;
    error;
    events = [];
    shapes = {}; // picture url -> "tall" | "wide", measured once it loads
    filter = 'All';

    event;
    step = 1;
    guest = { firstName: '', lastName: '', email: '', phone: '', company: '' };
    fieldErrors = {};
    selectedSeats = [];
    seatCount = 1;
    note = '';
    submitting = false;
    formError;
    result;
    checkout; // an open payment: { session, result }
    link; // the VIP pay-link page: { token, info }
    flash; // 'gone' | 'refund' | 'again' | undefined: special end screens
    secondsLeft = 0;
    timer;
    enq = { firstName: '', lastName: '', email: '', phone: '', company: '', message: '', eventId: '', website: '' };
    enqErrors = {};
    enqSent = false;
    enqError;
    captchaToken = '';
    captchaSrc;
    captchaHeight = 84;

    connectedCallback() {
        const params = new URLSearchParams(window.location.search);
        const deepLink = params.get('event');
        const payToken = params.get('pay');
        if (payToken) {
            this.openPayLink(payToken);
            return;
        }
        this.loadEvents().then(() => deepLink && this.openEvent(deepLink));
    }

    disconnectedCallback() {
        clearInterval(this.timer);
        window.removeEventListener('message', this.onCaptchaMessage);
    }

    /** The captcha runs in its own frame (Google's script cannot run inside the site's sandbox) and reports back by message. */
    onCaptchaMessage = (evt) => {
        const d = evt.data;
        if (!d || d.source !== 'gatherly-captcha' || evt.origin !== window.location.origin) return;
        if (typeof d.token === 'string') this.captchaToken = d.token;
        if (d.height) this.captchaHeight = d.height;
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
        } catch (e) {
            this.error = errorText(e);
            this.view = 'list';
        } finally {
            this.loading = false;
        }
    }

    // ------------------------------------------------------------ views

    get isList() {
        return this.view === 'list';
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
    get eventsNavClass() {
        return `nav-link${this.view === 'contact' ? '' : ' nav-link--on'}`;
    }
    get contactNavClass() {
        return `nav-link${this.view === 'contact' ? ' nav-link--on' : ''}`;
    }
    get eventsNavCurrent() {
        return this.view === 'contact' ? null : 'page';
    }
    get contactNavCurrent() {
        return this.view === 'contact' ? 'page' : null;
    }
    get isPayLink() {
        return this.view === 'paylink';
    }

    get filters() {
        const types = ['All', ...new Set(this.events.map((e) => e.eventType).filter(Boolean))];
        return types.map((t) => ({
            label: t,
            className: `tab${this.filter === t ? ' tab--on' : ''}`,
            pressed: String(this.filter === t)
        }));
    }

    get rows() {
        return this.events.filter((e) => this.filter === 'All' || e.eventType === this.filter).map((e, i) => this.decorate(e, i));
    }

    get hasRows() {
        return this.rows.length > 0;
    }

    /** The big number in the hero card: how many events are on, once they have loaded. */
    get heroCount() {
        return this.loading ? undefined : this.events.length;
    }

    decorate(e, i = 0) {
        const start = new Date(e.startsAt);
        const fill = e.capacity ? Math.round((100 * e.seatsFilled) / e.capacity) : 0;
        let status = 'On sale';
        let statusClass = 'status';
        if (e.isFull && e.specialRequests && e.vipSeatsLeft > 0) {
            status = 'Reserved seats open';
            statusClass = 'status status--hot';
        } else if (e.isFull) {
            status = 'Sold out';
            statusClass = 'status status--hot';
        } else if (e.publicSeatsLeft <= 10) {
            status = 'Selling fast';
            statusClass = 'status status--hot';
        }
        return {
            ...e,
            day: dayFmt.format(start),
            mon: monFmt.format(start),
            wk: wkFmt.format(start),
            dateLabel: longDate.format(start),
            timeLabel: `${timeFmt.format(start)} – ${timeFmt.format(new Date(e.endsAt))}`,
            status,
            statusClass,
            meterClass: `meter${e.isFull ? ' meter--full' : ''}`,
            meterStyle: `width:${Math.min(100, fill)}%`,
            tagClass: `tag tag--${typeKey(e.eventType)}`,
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
            posterUrl: this.pictures(e).poster,
            bannerUrl: this.pictures(e).banner,
            hasPicture: this.pictures(e).has,
            posterStyle: this.pictures(e).poster ? `background-image:url("${this.pictures(e).poster}")` : '',
            bannerStyle: this.pictures(e).banner ? `background-image:url("${this.pictures(e).banner}")` : '',
            hasAttendees: e.attendees > 0,
            attendeesLabel: people(e.attendees || 0),
            rowStyle: `animation-delay:${i * 70}ms`
        };
    }

    handleFilter(evt) {
        this.filter = evt.currentTarget.dataset.type;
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
        this.captchaToken = '';
        this.captchaHeight = 84;
        this.view = 'contact';
        window.addEventListener('message', this.onCaptchaMessage);
        if (!this.captchaSrc) {
            try {
                this.captchaSrc = `${CAPTCHA_PAGE}?k=${encodeURIComponent(await captchaSiteKey())}`;
            } catch (e) {
                this.enqError = errorText(e);
            }
        }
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

    /** BOOK while public seats remain, REQUEST if VIP seats can cover the ask, else INTEREST. */
    get mode() {
        const e = this.event;
        if (!e || e.publicSeatsLeft > 0) return 'BOOK';
        if (e.specialRequests && e.vipSeatsLeft >= this.seatCount) return 'REQUEST';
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
        return e.isFull ? 'Fully booked' : `${e.publicSeatsLeft} of ${e.capacity - e.reservedVipSeats} seats left`;
    }

    get availabilityText() {
        const e = this.event;
        if (!e) return '';
        if (!e.isFull) {
            return e.specialRequests
                ? `The front ${e.reservedVipSeats} seats are held for guests our team invites.`
                : 'You choose your exact seats in the next step.';
        }
        if (e.specialRequests && e.vipSeatsLeft > 0) {
            return `Every public seat is taken, but ${e.vipSeatsLeft} reserved seat(s) remain. Send a request and our team will review it.`;
        }
        return `All ${e.capacity} seats are taken. Continue anyway and we'll put you on the interested list, so you hear first when we run it again.`;
    }

    get ctaLabel() {
        const e = this.event;
        if (!e || !e.isFull) return 'Choose seats';
        if (e.specialRequests && e.vipSeatsLeft > 0) return 'Request a reserved seat';
        return 'Continue anyway';
    }

    /** Short version of the paragraph above, shown when the button is hovered or focused. */
    get ctaTip() {
        const e = this.event;
        if (!e || !e.isFull) return '';
        if (e.specialRequests && e.vipSeatsLeft > 0) return 'Public seats are gone. Our team reviews requests for the reserved ones.';
        return "Sold out, not over. We'll add you to the interested list and tell you first when it's back.";
    }

    startBooking() {
        this.view = 'book';
        this.step = 1;
        this.selectedSeats = [];
        this.seatCount = 1;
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

    handleInput(evt) {
        const field = evt.target.name;
        this.guest = { ...this.guest, [field]: evt.target.value };
        if (this.fieldErrors[field]) this.fieldErrors = { ...this.fieldErrors, [field]: undefined };
    }

    get err() {
        return this.fieldErrors;
    }
    cls(field) {
        return `input${this.fieldErrors[field] ? ' input--error' : ''}`;
    }
    get firstNameClass() {
        return this.cls('firstName');
    }
    get lastNameClass() {
        return this.cls('lastName');
    }
    get emailClass() {
        return this.cls('email');
    }
    get phoneClass() {
        return this.cls('phone');
    }

    validateDetails() {
        const g = this.guest;
        const errors = {};
        if (!g.firstName.trim()) errors.firstName = 'Enter your first name.';
        if (!g.lastName.trim()) errors.lastName = 'Enter your last name.';
        if (!EMAIL.test(g.email.trim())) errors.email = 'Enter a valid email, like name@company.com.';
        if (g.phone.trim() && !PHONE.test(g.phone.trim())) errors.phone = 'Digits only, e.g. +91 98765 43210.';
        this.fieldErrors = errors;
        return Object.keys(errors).length === 0;
    }

    get maxPick() {
        return Math.min(this.event.maxSeats, this.event.publicSeatsLeft);
    }

    seatSort(a, b) {
        return a[0] === b[0] ? Number(a.slice(1)) - Number(b.slice(1)) : a.localeCompare(b);
    }

    get seatSummary() {
        const n = this.selectedSeats.length;
        if (!n) return 'No seats chosen yet';
        return `${n} seat${n > 1 ? 's' : ''} · ${[...this.selectedSeats].sort(this.seatSort).join(', ')}`;
    }

    handleSeatChange(evt) {
        this.selectedSeats = evt.detail.selected;
        this.formError = undefined;
    }

    get seatCountOptions() {
        return Array.from({ length: this.event.maxSeats }, (_, i) => ({
            value: String(i + 1),
            label: String(i + 1),
            selected: i + 1 === this.seatCount
        }));
    }

    handleSeatCount(evt) {
        this.seatCount = Number(evt.target.value);
    }

    handleNote(evt) {
        this.note = evt.target.value;
    }

    get requestHint() {
        const e = this.event;
        if (this.isRequestMode) {
            return `${e.vipSeatsLeft} reserved seat(s) left. If approved, we email you a payment link, and the seat is yours once you pay.`;
        }
        if (e.specialRequests && e.vipSeatsLeft > 0) {
            return `Only ${e.vipSeatsLeft} reserved seat(s) remain, so a request for ${this.seatCount} can't be approved. You'll join the interested list instead.`;
        }
        return "There are no seats left, so you'll join the interested list.";
    }

    get isPaid() {
        return this.isBookMode && (this.event?.ticketPrice || 0) > 0;
    }
    get priceLine() {
        return this.event && this.event.ticketPrice > 0 ? `${money(this.event.ticketPrice)} per seat` : '';
    }
    get total() {
        return (this.event?.ticketPrice || 0) * this.selectedSeats.length;
    }
    get totalLabel() {
        return money(this.total);
    }

    get finalLabel() {
        if (this.isBookMode) return this.isPaid ? `Pay ${this.totalLabel}` : 'Confirm booking';
        if (this.isRequestMode) return 'Send request';
        return 'Join the interested list';
    }

    get reviewSeats() {
        if (this.isBookMode) return [...this.selectedSeats].sort(this.seatSort).join(', ');
        return `${this.seatCount} seat${this.seatCount > 1 ? 's' : ''} wanted`;
    }

    get guestName() {
        return `${this.guest.firstName} ${this.guest.lastName}`.trim();
    }

    next() {
        this.formError = undefined;
        if (this.step === 1 && !this.validateDetails()) return;
        if (this.step === 2 && this.isBookMode && this.selectedSeats.length === 0) {
            this.formError = 'Choose at least one seat to continue.';
            return;
        }
        if (this.step === 1) {
            // lead first: from here on they are a lead for this event, whether or not they ever pay
            const guest = Object.fromEntries(Object.entries(this.guest).map(([k, v]) => [k, v.trim()]));
            captureLead({ eventId: this.event.id, guest }).catch(() => {});
        }
        this.step += 1;
        this.scrollTop();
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
        const guest = Object.fromEntries(Object.entries(this.guest).map(([k, v]) => [k, v.trim()]));
        const eventId = this.event.id;
        try {
            if (this.isBookMode) {
                const co = await startCheckout({ eventId, guest, seats: this.selectedSeats });
                if (co.state === 'PAY') {
                    this.beginPayment(co);
                    return;
                }
                this.result = co.result;
            } else if (this.isRequestMode) {
                this.result = await requestVip({ eventId, guest, seats: this.seatCount, note: this.note });
            } else {
                this.result = await joinInterested({ eventId, guest, seats: this.seatCount });
            }
            this.view = 'done';
            this.scrollTop();
        } catch (e) {
            this.formError = errorText(e);
            // someone may have just taken a seat: show the fresh map, keep the seats still free
            if (this.isBookMode) {
                try {
                    this.event = await getEvent({ eventId });
                    const taken = new Set(this.event.takenSeats);
                    this.selectedSeats = this.selectedSeats.filter((s) => !taken.has(s));
                    this.step = 2;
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

    get captchaStyle() {
        return `width:100%;max-width:340px;height:${this.captchaHeight}px;border:0;display:block;`;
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
        if (!this.captchaToken) {
            this.enqError = 'Please tick "I\'m not a robot" first.';
            return;
        }
        this.submitting = true;
        try {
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

    async finishPayment(success) {
        this.submitting = true;
        this.formError = undefined;
        try {
            const res = await payTest({ ref: this.checkout.session.ref, success });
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
                    this.selectedSeats = [];
                    this.view = 'book';
                    this.step = 2;
                }
                this.formError = 'The payment did not go through, so your seats were released. You can try again.';
            }
            this.scrollTop();
        } catch (e) {
            this.formError = errorText(e);
        } finally {
            this.submitting = false;
        }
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
        return `${n} reserved seat${n > 1 ? 's' : ''}`;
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
            this.flash = 'again';
            this.view = 'done';
        } catch (e) {
            this.formError = errorText(e);
        } finally {
            this.submitting = false;
        }
    }

    // ------------------------------------------------------------ done

    get doneConfirmed() {
        return !this.flash && this.result?.status === 'Confirmed';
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
    get doneSeats() {
        return (this.result?.seats || []).join(', ');
    }

    scrollTop() {
        // eslint-disable-next-line @lwc/lwc/no-async-operation
        requestAnimationFrame(() => window.scrollTo({ top: 0, behavior: 'smooth' }));
    }

    get year() {
        return new Date().getFullYear();
    }
}
