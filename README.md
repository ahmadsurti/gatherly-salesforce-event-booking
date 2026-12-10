<p align="center">
  <img src="branding/gatherly-banner.webp" alt="Gatherly, a Traction product" width="720">
</p>

# Gatherly

![Salesforce](https://img.shields.io/badge/Salesforce-Developer%20Edition-00A1E0?logo=salesforce&logoColor=white)
![Apex](https://img.shields.io/badge/Apex-API%2068.0-1798c1)
![LWC](https://img.shields.io/badge/Lightning%20Web%20Components-LWR%20site-0f3b27)
![Razorpay](https://img.shields.io/badge/Payments-Razorpay-0C2451)
![Turnstile](https://img.shields.io/badge/Spam%20check-Cloudflare%20Turnstile-F38020)
![License](https://img.shields.io/badge/License-Apache%202.0-blue)

Gatherly is an event-booking platform built entirely on Salesforce. Events are `Product2` records, bookings are `Opportunity` records, and people stay `Lead` records until they pay. A public Experience Cloud (LWR) site written as one Lightning Web Component lets guests browse events, pick a ticket count, pay through Razorpay and get a QR ticket, with no login anywhere. Apex holds the booking rules, record-triggered flows send the emails, and organizers and approvers work inside two Lightning apps.

**Public site:** https://orgfarm-f671cb47f6-dev-ed.develop.my.site.com/gatherly/
**New to the code?** Read [docs/START_HERE.md](docs/START_HERE.md) for the reading order.

## Features

| Module | What it does |
|--------|---------------|
| **Public site** | One LWC (`gatherlySite`) on an Experience Cloud LWR site: event list with on-page filters, event page, booking, contact form, ticket page and My events. Guests never get record access; the site calls `GatherlySiteController` only. |
| **Booking and seat holds** | The guest chooses 1 to 10 tickets; the first free seat numbers are assigned under a `FOR UPDATE` lock on the event. Seats are held as real `Booked_Seat__c` rows for 7 minutes (a setting), and a unique `Seat_Key__c` makes the database refuse a double booking. |
| **Payments** | `GatherlyPaymentGateway` interface with two implementations: `GatherlyRazorpayGateway` and a test gateway, `GatherlyFakeGateway`. Razorpay is browser-only; a booking is confirmed only by Razorpay's signed webhook, and only when the paid amount in paise matches the price. |
| **Group bookings** | The ticket counter sets the number of people. Person 1 is the booker; every other ticket needs that person's first and last name, Individual or Company, company name (if Company), optional job title, a required email (our one way to reach them) and an optional phone. Each person is stored as an `Attendee__c` (master-detail to the Opportunity, so deleting a booking deletes its attendees). The booker pays the total; payment, VIP approval and waitlist are all or nothing for the whole booking. Emails must be unique within a booking. |
| **Already-booked notice** | When a guest continues from the details step, the site asks `GatherlyService.alreadyBooked` which of the emails on the form already hold a live booking, VIP request or waitlist place for this event (the booker or anyone added to a booking; rejected and expired ones do not count). If any do, the review step shows a "Just so you know" box naming the email and what it has. It is only a notice: nobody is stopped from booking again, and the lookup says nothing else about the booking. |
| **Home hero** | A centred headline, one row with the "Add filter" pill and a lime "N events" button that scrolls to the events, then the animated drawing (`branding/hero.gif`, cropped, in the `GatherlyIllustration` static resource). Its white background is blended into the page with CSS `mix-blend-mode: multiply`. On scroll the headline and the filter row leave and the drawing is held in place under the header while the white events sheet slides up over it (plain `position: sticky`, no scroll script; the page uses `overflow-x: clip` because `hidden` would stop sticky from working). Once the filter row has scrolled under the header, the same filter component floats at the bottom of the screen as separate pills (`gatherlySite.js` `updateBarDock`, `.is-docked`; the slot in the hero keeps its height), its menus open upward, and the lime button becomes a back-to-top arrow. Scrolling back up puts it back in the hero. Filter menus are clamped to the viewport (`gatherlyFilters.js` `placeMenus`, they flip up or down and scroll if short on room; phones use a bottom sheet). The header slides out when scrolling down and returns on any scroll up (`updateNav`, `.masthead--hidden`). At 425px and below the list cards drop their picture and keep the text. |
| **Lead to customer** | Every person in a booking is their own Lead for that event until paid. Payment converts each Lead into its own Contact and Account and confirms the Opportunity. Accounts are never shared or reused: five people from the same company make five same-named Accounts, and an individual's Account is named after them. A failed or abandoned payment frees the seats and leaves the Leads. |
| **QR tickets** | `GatherlyQr` is a small QR encoder (byte mode, error correction M, versions 1 to 6). Each person gets their own ticket and token. The code is drawn as an HTML table for the email and as rows for the ticket page (`?ticket=<token>`), which shows valid, void or invalid, the guest, who booked it and the seat. Every attendee has an email and gets their ticket directly (`Gatherly_Attendee_Ticket_Email` flow); the booker's confirmation also lists everyone's ticket links. The same ticket card (`gatherlyPass`) is shown on the ticket page and straight after payment, with the venue address, a directions link and add-to-calendar buttons. |
| **Waitlist** | The Interested stage is the waitlist, first come first served. When seats come back, `GatherlyWaitlist.offer` emails a pay link to about twice as many people as there are free seats; the first to pay wins and the rest keep their place. |
| **VIP requests** | When VIP Approvals is on for an event and every regular seat is taken, guests can ask to join. There is no limit: the Approver can say yes to as many people as they like until the event closes. Each approved guest gets a pay link (48 hours) and, once they pay, the next free seat at the back, on top of capacity. Nobody is approved onto a seat; the seat is given at payment. Guarded by the custom permission *Gatherly: Approve Requests*, in the UI and in Apex. |
| **My events (no login)** | A device remembers the secrets of its own bookings in browser storage. On a new device the guest types an email and receives a one-time link; the reply is identical whether or not the address has booked, so typing an email never reveals bookings. |
| **Live event page** | The "How full is it?" vessel (`gatherlyVessel`) polls `GatherlySiteController.pulse` every 20 seconds while the tab is visible, and refreshes on tap. |
| **Leads** | Contact form checked by Cloudflare Turnstile, Email-to-Lead through an Email Service (`GatherlyEmailLeadHandler`), lead queues, duplicate and matching rules that warn only, and a merge handler that keeps the loser's emails, phones and names. Duplicates are merged by hand by the Event Organizer from the Potential Duplicates panel. |
| **Add to calendar** | `GatherlyCalendar` builds the Google Calendar and map links and serves a `.ics` file (Apple Calendar, Outlook) from an Apex REST endpoint on the site domain: `/services/apexrest/gatherly/calendar?token=<ticket token>`, plus `&type=google` or `&type=map` to redirect. Only the ticket's own secret token opens it. The ticket page and both ticket emails link to it. The calendar entry (Google and `.ics`) carries the ticket link and the directions link in its description, so the guest finds both from the calendar alone. The organizer can paste a Google Maps link on the event (`Product2.Map_Link__c`, "Google Maps Link"); every Directions button opens exactly that place, and without one they search for the venue name and address. Only `https://` links are used. |
| **Emails** | Seven record-triggered flows call workflow email alerts: booking confirmed (with QR and every attendee's ticket link), attendee ticket, VIP approved, waitlist offer, My events link, event invite, enquiry received. |
| **Organizer workspace** | Organizer dashboard, approver inbox, seat maps on the event and venue record pages, custom record pages for Lead, Contact and Account. The Organizer has full access (Modify All) to Leads, Contacts and Accounts, so they can merge duplicates by hand; bookings and attendees are view-only for them, and only the Approver can approve VIP requests. |
| **Service Cloud** | Cases from the site's help form, from email and from the system; Payments, Registration and Technical queues with an Escalations queue; skills-based Omni-Channel routing; Standard and VIP entitlements with first-response and resolution milestones in regional business hours; escalation rules; the Gatherly Support console, quick texts, reports and a dashboard; Knowledge articles, shown to guests on the site Help page (search, grouped by topic). Guests and the Payments team can refund tickets before the event starts (seat freed, ticket voided, waitlist offered); the money itself is returned by hand in Razorpay because this org cannot call its API. See [docs/SERVICE_CLOUD.md](docs/SERVICE_CLOUD.md). |
| **Hold sweeper** | `GatherlyHoldSweeper` runs every 15 minutes (four scheduled jobs), releases lapsed holds and then offers the freed seats to the waitlist. |

## Prerequisites

| Requirement | Why | Check |
|-------------|-----|-------|
| Salesforce CLI (`sf`) | Deploy, run Apex and tests, publish the site | `sf --version` |
| A Salesforce org with Digital Experiences and Email Services available | The project was built and tested on a Developer Edition org (API 68.0) | `sf org list` |
| Node.js (optional) | `scripts/check-filter-rules.mjs`, ESLint and Prettier. ESLint 9 needs 18.18 or newer | `node --version` |
| A Razorpay account in test mode (optional) | Real payment window and webhook | |
| A Cloudflare Turnstile site (optional) | Contact form spam check; without it the form refuses to send | |
| A Gmail account for an Email Relay (optional) | Gmail rejects Gmail-From mail sent directly by Salesforce (DKIM), so outbound mail goes through a relay | |

## Setup from scratch

I developed against a single Developer Edition org. A first deploy into a brand-new org has not been repeated from zero, so expect to fix small org-level gaps (a missing feature switch, a verified sender) as the deploy tells you.

### 1. Clone the repository

```bash
git clone https://github.com/ahmadsurti/gatherly-salesforce-event-booking.git
cd gatherly-salesforce-event-booking
```

### 2. Log in to your org

```bash
sf org login web --alias practice
```

### 3. Install the dev tooling (optional)

```bash
npm install
```

### 4. Deploy

```bash
sf project deploy start --source-dir force-app --target-org practice
```

### 5. Give yourself the permission sets

```bash
sf org assign permset --name Gatherly_Admin --target-org practice
```

`Gatherly_Organizer` (events, venues, demand, and full access to Leads, Contacts and Accounts for merging) and `Gatherly_Approver` (VIP approvals only) exist for the two staff roles. `scripts/apex/create-users.apex` creates a demo Organizer and Approver; **change the email addresses and usernames in it first**, it ships with the author's.

### 6. Configure the org (see the next two sections)

Settings, secrets, the sender address, the Email Service and the Razorpay webhook live in the org, not in the repo.

### 7. Load demo data and start the sweeper

```bash
sf apex run --file scripts/apex/seed-demo.apex --target-org practice
sf apex run --file scripts/apex/schedule-hold-sweeper.apex --target-org practice
```

`seed-demo.apex` adds 20 sample events with speakers and the venues they need. They are chosen so each case can be tried by hand: a 2-seat and a 5-seat event for the waitlist, VIP events, an event starting in 5 hours, one with no speakers, one with six, a very long name, an ended event and a draft (the last two must not show on the site). Run it once; set `dryRun = true` inside it to rehearse (everything rolls back).

### 8. Publish the site

```bash
sf community publish --name Gatherly --target-org practice
```

### 9. Run the checks

```bash
sf apex run test --test-level RunLocalTests --target-org practice --wait 20
node scripts/check-filter-rules.mjs
npm run lint
```

## Configuration

There is no `.env` file. Configuration is custom metadata in the org, so nothing secret is committed.

**Gatherly Setting** (`Gatherly_Settings__mdt`, record `Default`; Setup > Custom Metadata Types):

| Field | Shipped value | Description |
|-------|---------------|-------------|
| Payment Gateway Class | `GatherlyRazorpayGateway` | Class used for payments. Blank falls back to `GatherlyFakeGateway`; a name that does not exist raises an error |
| Hold Minutes | `7` | How long seats stay held while a guest pays |
| Approval Hours | `48` | Life of a VIP approval link; always capped to end at least 1 hour before the event |
| Captcha Site Key | a Turnstile site key | Public Turnstile key. Replace with your own |
| General Lead Queue | `Gatherly_General` | Queue that owns general enquiries |
| Razorpay Key Id | a `rzp_test_` key id | Public Razorpay key id. Replace with your own |

**Gatherly Secret** (`Gatherly_Secret__mdt`; create the records yourself, they are never in the repo):

| Record name | Description |
|-------------|-------------|
| `RazorpayWebhook` | Webhook secret used to verify `X-Razorpay-Signature` |
| `Captcha` | Turnstile secret key. Without it the contact form fails closed |

**Other things set in the org:**

| Item | Detail |
|------|--------|
| Sender address | The email alerts in `workflows/Opportunity.workflow-meta.xml` and `workflows/Lead.workflow-meta.xml` send from an Organization-Wide Email Address. Change it to an address you own and verify it. |
| Email Relay | Setup > Email Relays, pointing at `smtp.gmail.com` (port 587), plus a domain filter. |
| Razorpay webhook | Dashboard webhook URL `https://<site domain>/services/apexrest/gatherly/razorpay` (no `/gatherly` before `services`), events `payment.captured` and `payment.authorized`, same secret as `RazorpayWebhook`. With a live key only `payment.captured` confirms; with a `rzp_test_` key `payment.authorized` confirms too. |
| Turnstile hostname | The site's domain must be allowed on your Turnstile site. Turnstile runs in a hosted page (`GatherlyCaptcha` static resource) because the LWR sandbox blocks Cloudflare's script. |
| Email-to-Lead | Setup > Email Services > `GatherlyEmailToLead`: create an address for it. To test, email that address from a real mailbox: a Lead appears with Lead Source *Other*, the subject and message in its Description, owned by the General Enquiries queue. Auto-replies and bulk mail are ignored. |
| Try it without Razorpay | Set Payment Gateway Class to `GatherlyFakeGateway`. The site shows its own test payment screen and no money moves. |

## How to use

**As a guest (no login)**

1. Open the site and filter the events if you like.
2. Open an event and choose how many tickets (1 to 10). The steps are Tickets, Details, Review. In Details, enter yours (email and phone required) and the name, email and type of everyone else, then pay.
3. The seats are held for 7 minutes. After Razorpay's webhook confirms the payment you get an email with the QR ticket and a link to each person's ticket; every attendee also gets their own copy. The booking, with one ticket button per person, appears under **My events** on that device.
4. If the event is full, join the **waitlist**. When a seat frees up you get a pay link; the first to pay gets it.
5. If the event is full and has VIP Approvals on, request a place. After approval you get a pay link.
6. On a new device, open **My events**, type your email and use the one-time link you are emailed.

**As an Event Organizer (app: Gatherly)**

1. Create a Venue (rows x seats per row) and an Event Type, then an Event (Product) with times, venue, price and VIP Approvals switched on or off.
2. Attach the event picture (1200 x 1500 px portrait; an optional 1920 x 1080 banner) and set the status to Published. Publishing needs a picture; it also invites interested Leads of the same event type.
3. Watch bookings, leads and seat maps from the dashboard and record pages.
4. Merge duplicate Leads, Contacts or Accounts from the Potential Duplicates panel on the record. The merge handler keeps the losing record's emails and phones in the "Other" fields; keep the record whose email or phone you want as the master.

**As an Event Approver (app: Gatherly Approvals)**

1. Open the inbox and approve or reject each VIP request. Approve emails a pay link; reject keeps the person as a Lead.

## Booking rules

- Every person in a booking becomes a Lead for the event. Paid means a new Account and Contact for each person, never shared; duplicates only warn and are merged by hand by the Event Organizer (who has Modify All on Lead, Contact and Account for exactly this).
- All events are paid, so every booking needs attendee details. Seats go to the people in sorted order (person 1 gets the first seat).
- **Offer window** for waitlist offers: 24 h if the event is more than 3 days away, 6 h inside 3 days, 1 h on the last day, never past the start.
- A full event offers nothing from the waitlist. Extra seats are the Approver's to give, so the waitlist is only offered ordinary seats that free up.
- **Late payment:** a payment after the hold ended still confirms if the seats are free; otherwise the booking is flagged **Needs Refund**. Refunds are done by hand in Razorpay.
- No two events overlap at a venue, and once people have booked, the venue is frozen.
- Every booking carries three secrets: `Manage_Token__c` (My events), `Pay_Token__c` (pay link) and `Ticket_Token__c` (the booker's QR ticket, set at booking but valid only once confirmed). Every other attendee has a token of their own on `Attendee__c`.

## Project structure

```text
.
├── force-app/main/default/
│   ├── classes/              # Apex: booking rules, payments, waitlist, tickets, My events, leads, controllers, tests
│   ├── triggers/             # Opportunity, Product, Venue, Type, file link, merges; each calls a handler class
│   ├── lwc/                  # gatherlySite (public site), vessel, quip, filters, seat maps, dashboard, approval inbox, theme
│   ├── flows/                # seven record-triggered email flows
│   ├── email/ workflows/     # templates and the workflow email alerts the flows call
│   ├── objects/              # Venue, Booked Seat, Event Type, Event Speaker, settings and secrets (mdt), custom fields
│   ├── digitalExperiences/   # the Experience Cloud (LWR) site
│   ├── permissionsets/       # Gatherly_Admin, Organizer, Approver, Support_Agent, Support_Manager, Refund_Agent
│   ├── entitlementProcesses/ milestoneTypes/ escalationRules/ autoResponseRules/ serviceChannels/ skills/   # Service Cloud
│   ├── quickTexts/ reports/ dashboards/ presenceUserConfigs/ servicePresenceStatuses/
│   ├── staticresources/      # Razorpay window, Turnstile page, fonts, illustration, vessels, quips
│   ├── emailservices/        # Email-to-Lead
│   ├── duplicateRules/ matchingRules/ queues/ flexipages/ applications/ tabs/
│   └── customMetadata/       # Gatherly_Settings.Default
├── scripts/
│   ├── apex/                 # seed-demo, create-users, create-support-users, assign-support-skills, create-entitlements, schedule-hold-sweeper
│   └── check-filter-rules.mjs
├── branding/                 # logo, palette and fonts (README), illustrations, banner
├── docs/START_HERE.md        # reading order for the code
├── docs/SERVICE_CLOUD.md     # how support, routing, SLA and refunds work
├── sfdx-project.json
├── LICENSE
└── NOTICE
```

## Configuration reference

| Setting | Default | Where |
|---------|---------|-------|
| Seats per booking | 1 to 10 | `GatherlyService.MAX_SEATS` |
| Seat hold | 7 minutes | Gatherly Setting > Hold Minutes |
| VIP approval link | 48 hours (capped to 1 hour before the event) | Gatherly Setting > Approval Hours |
| Waitlist wave | 2 people per free seat | `GatherlyWaitlist.WAVE` |
| Live page refresh | every 20 s, stops after 15 min | `gatherlySite.js` (`PULSE_MS`, `PULSE_MAX_MS`) |
| My events link | valid 30 min, used once, one request per address per 10 min | `GatherlyMine` |
| Sweeper | every 15 minutes | `GatherlyHoldSweeper` (four jobs) |

## Deployment

Gatherly deploys as metadata to a Salesforce org; there is no separate server. The public site is an Experience Cloud LWR site (`digitalExperiences/site/Gatherly1`, network `Gatherly`) and goes live with `sf community publish`. Razorpay's webhook calls an Apex REST endpoint (`/services/apexrest/gatherly/razorpay`) on the site's domain.

**Before deploying Apex**, abort the four `Gatherly hold sweeper` jobs (the one-liner is at the top of `scripts/apex/schedule-hold-sweeper.apex`), deploy, then run that script again. Salesforce blocks a deploy while a scheduled job of a class in it is pending.

The project is a working Developer Edition build. It has not been load-tested and I make no production-readiness claim.

## Troubleshooting

| Problem | Fix |
|---------|-----|
| Deploy fails because a scheduled job exists | Abort the `Gatherly hold sweeper` jobs, deploy, schedule them again |
| "Variable does not exist" for a new Apex class | Every class needs its `.cls-meta.xml` file |
| "Online payment is not set up yet" | Razorpay Key Id is empty in Gatherly Setting (or switch to `GatherlyFakeGateway`) |
| Guest paid but the booking stays Pending Payment | The Razorpay webhook is missing, has a different secret, or the URL has `/gatherly` before `services` |
| Booking flagged Needs Refund | The paid amount was wrong or the seats were gone; refund in Razorpay, then clear the box |
| Contact form says the spam check is not set up | Create the `Captcha` Gatherly Secret record |
| Emails do not arrive | Check the sender address is verified, the Email Relay is active, and the guest is not an `@example.com` sample guest (the flows skip those) |
| Cannot publish an event | Attach the event picture first |
| Site changes do not show | Run `sf community publish --name Gatherly`, then wait about 30 seconds |
| `Too many SOQL queries: 101` in a test | Wrap the action in `Test.startTest()` and `Test.stopTest()` and build bookings with `newBooking` and `saveBooking` |

## What I learned from building this

**The database has to be the referee for double booking.** Checking "is this seat free" in Apex is a race. Locking the event row with `FOR UPDATE` serialises concurrent bookings, and a unique `Seat_Key__c` on `Booked_Seat__c` means that even a bug in the Apex cannot create two copies of a seat. Holds are real rows with an expiry, so the same mechanism covers the 7-minute payment window.

**Never believe the browser about money.** Salesforce never calls Razorpay (Razorpay refuses calls from this org's servers), so the payment window is only a UI. A booking is confirmed by a webhook whose HMAC signature is checked and whose paid amount must equal the booking price; a mismatch sets `Needs Refund` instead of confirming. The gateway sits behind one interface (`GatherlyPaymentGateway`), so seat holds, lead conversion and late payments are gateway independent.

**Bearer secrets can replace a login.** Each booking has its own long random token, and My events only ever lists bookings behind the secrets a device presents. Looking up by email would leak who booked, so a new device gets a one-time emailed link and the reply is neutral whether or not the address exists.

**Fairness needs a model, not a queue.** A plain first-in-first-out waitlist stalls when the first person never pays. Offering waves of about twice the free seats, shrinking the offer window as the event approaches, and returning losers to their place in line keeps seats moving without a mass email.

**Platform limits shape the design.** Apex email is capped at 15 a day, while flow email alerts have a daily allowance of 8,040 here, so Apex only stamps a field and flows send the mail. Scheduled-job deploy locks forced the four-job sweeper to be scripted. The LWR sandbox blocks Cloudflare's script, so Turnstile runs in a hosted static page. Lightning Web Security and shadow DOM change how you test the UI.

**Biggest takeaway:** the hard parts of a booking system are not screens. They are concurrency, trust and fairness. Putting each guarantee at the lowest layer that can enforce it (a unique key for seats, a signed webhook for payment, a secret token for access) made the rest of the code simple.

## License

Apache License 2.0. See [LICENSE](LICENSE) and [NOTICE](NOTICE).
