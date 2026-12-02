# Gatherly: Event Booking on Salesforce Experience Cloud

Book real seats, not just tickets. A BookMyShow-style event booking app built with Lightning Web Components, Apex and Experience Cloud. Guests browse events on a public site (no login), pick their exact seats on a seat map, and book. When an event is full they join an interested list and become Leads, so the team can win them back when a similar event comes up.

**Public site:** https://orgfarm-f671cb47f6-dev-ed.develop.my.site.com/gatherly/
**Org:** Traction Developer Edition (alias `practice`)

## Who does what

| Role | App | Can do |
|---|---|---|
| Guest (public, no login) | Gatherly site | Browse events, book seats, send a VIP request, join an interested list |
| Event Organizer | **Gatherly** | Dashboard, Events (Products), Venues, Bookings (Opportunities), Leads, Contacts, Accounts, Reports |
| Event Approver | **Gatherly Approvals** | Approve or reject VIP requests. Nothing else |

Access comes from the permission sets `Gatherly_Organizer`, `Gatherly_Approver` and `Gatherly_Admin`. Only users with the **Gatherly: Approve Requests** custom permission can decide VIP requests, and the Apex checks this as well as the UI.

## Event types
Every event has an **Event Type** (the Event Types tab in the Gatherly app, 13 are loaded: AI, Dinner, Workshop/Seminar, Conference, Hackathon, Meetup, Networking Mixer, Panel Discussion, Product Launch, Masterclass, Pitch Night, Career Fair, Gala). A type holds a three-word catchphrase and a line colour for the public card. Missing one? Use **New** in the event's type lookup. The public site builds its filter chips from the types of live events, so a new type appears as soon as an event uses it. Interested leads remember the type, so publishing a new event of that type emails them. A type in use cannot be renamed.

## Setting up an event (what the public card needs)
1. Create the event as a **Draft**: name, type, venue, times, description, tagline, optional VIP setup.
2. Upload a picture under **Files** on the event. Recommended: **1600 x 1000 px** (16:10 landscape), JPG or PNG, under 3 MB, subject in the centre (the card crops the sides). A public link is made and saved on the event automatically.
3. Add **Speakers** (name, designation, optional photo under Files). No photo gives a generated avatar; no speakers hides the section.
4. Set Status to **Published**. Publishing is blocked until the picture exists.

## Booking rules

1. **Seats available:** the guest picks seats and the booking is confirmed straight away. They become a Contact (with an Account) and get a confirmation email.
2. **Full, Special Requests off:** the guest sees that the event is full and can still go through the form. The last step is **Join the interested list**: they become a Lead tagged with the event type, get no seat and no email.
3. **Special Requests (VIP) on:** the Organizer must set **Reserved VIP Seats** (the front seats, A1, A2, ...). The public books the rest. Once public seats sell out, guests can **send a VIP request**:
   - **Approved:** the next free reserved seats are assigned and an acceptance email is sent.
   - **Rejected:** the guest becomes a Lead.
   - When the reserved seats run out, the event is truly full and further guests join the interested list.
4. **No overbooking, ever:** the venue's rows × seats is a hard capacity.
5. **No double booking:** the event row is locked (`FOR UPDATE`) while seats are checked, and `Booked_Seat__c.Seat_Key__c` (event + seat) is a **unique** field, so the database rejects a second copy of any seat.
6. **No duplicate people:** guests are matched by email. Existing Contacts are reused, an existing Lead is converted when that person books, and existing Leads are reused for interest.
7. **Event types** (AI, Dinner, Workshop/Seminar): publishing an event invites the interested Leads of that type by email.
8. Other rules: no overlapping events at a venue; the venue layout and VIP setup are frozen once people have registered; a booking or request is limited to 1–10 seats; there are no payments, refunds or cancellations (out of scope for this version).

## Data model

- `Venue__c`: City, Address, Rows, Seats per Row, Capacity (formula).
- **Event = `Product2`** (`Is_Event__c` on): Type, Status (Draft/Published), Venue, Start/End, Special Requests, Reserved VIP Seats, Ticket Price and VIP Price (0 = free), Event Owner. Each event has an entry in the **Standard Price Book**. Seat counts (booked, VIP given, pending requests, interested, total demand) are kept up to date by `GatherlyRollup`; formulas give fill rate, demand vs capacity and overflow.
- **Booking = `Opportunity`** (`GTH-00001`) on the event: **Stage** is Confirmed, Requested, Approved, Rejected or Interested. Holds the guest details, links to a Contact or Lead, a contact role, and one **Opportunity Product** for its seats (ticket or VIP price).
- `Booked_Seat__c`: one row per taken seat (links to the Opportunity and the event), with a unique Seat Key.
- Lead fields: Gatherly Interest (type), Last Invited To (the event), and invite formula fields used in the email.

## Code map

| Piece | Files |
|---|---|
| Booking rules | `classes/GatherlyService.cls` |
| Public site API | `classes/GatherlySiteController.cls` |
| Approver inbox | `classes/GatherlyApprovalController.cls` |
| Organizer dashboard | `classes/GatherlyDashboardController.cls` |
| Event/venue rules, invite job | `classes/GatherlyEventTriggerHandler.cls`, `classes/GatherlyInviteJob.cls`, `triggers/` |
| Tests (16, includes double-booking) | `classes/GatherlyServiceTest.cls` |
| UI | `lwc/gatherlySite`, `lwc/gatherlySeatMap`, `lwc/gatherlyEventSeatMap`, `lwc/gatherlyOrganizerDashboard`, `lwc/gatherlyApprovalInbox` |
| Emails | `email/Gatherly_Emails/*`, `workflows/*` (email alerts), `flows/Gatherly_*` |
| Site | `digitalExperiences/site/Gatherly1`, `networks/Gatherly`, `profiles/Gatherly Profile` |

## Emails

Emails are sent by three record-triggered flows (booking confirmed, VIP approved, event invite) using branded templates. If an email can't be sent, the flow's fault path skips it and **the booking still saves**. Sample-data guests (`@example.com`) are never emailed.

> **Developer Edition limit:** this org can send only **15 emails per day**, which resets every 24 hours. A production org allows thousands. Test emails with your own address and only a few at a time.

## Common commands

```powershell
sf project deploy start --source-dir force-app --target-org practice
```

```powershell
sf apex run test --class-names GatherlyServiceTest --code-coverage --target-org practice --wait 10
```

```powershell
sf community publish --name Gatherly --target-org practice
```

Sample data (written for the old Event / Registration objects, not updated for Product / Opportunity): `scripts/apex/seed-1-venues-events.apex`, then `scripts/apex/seed-2-bookings.apex` (edit the settings at the top for each event). Users: `scripts/apex/create-users.apex` (already run).

## Moving from Event / Registration to Product / Opportunity

`scripts/apex/migrate-1-events-to-products.apex` copied every old Event to a Product (with a price book entry), every Registration to an Opportunity with its Opportunity Product and contact role, and re-pointed seats, speakers, lead links and pictures. It has been run, and the old `Gatherly_Event__c` and `Registration__c` objects, their flows and fields are deleted from the org. The seed scripts in `scripts/apex/` (`seed-1` to `seed-5`) were written for those old objects and no longer run. Opportunities kept today's created date, not the original.

## Paying for a seat (lead first, convert on payment)

- **Lead first:** a guest becomes a lead for the event as soon as they finish the details step, paying or not.
- **Pending Payment:** when they tap Pay, their seats are held (real Booked Seat rows, so nobody else can take them) for 15 minutes. The booking is a Pending Payment Opportunity and they are still only a lead.
- **Confirmed = paid:** only when the payment arrives is the lead converted into a contact and account, and the confirmation email sent. A failed or abandoned payment frees the seats and the guest stays a lead.
- **VIP requests:** the Approver can approve any number. Approving emails a payment link (valid 48 hours) and gives no seat. Each tap on the link holds a VIP seat if one is free; the first to pay gets it. If they are all gone the guest is added to the interested list and is not charged. An expired approval can be requested again.
- **Late payments:** a payment that arrives after its hold ended still confirms if the seats are still free. Only if they are gone is the booking flagged **Needs Refund** (refund it in the payment gateway, then clear the box).
- **Swappable gateway:** payments go through `GatherlyPaymentGateway`. `GatherlyFakeGateway` (a test payment screen, no money moves) is the default. To plug in Cashfree, Razorpay or any other: write a class that implements the interface, call `GatherlyCheckout.confirm(ref)` / `fail(ref)` from its webhook, and put the class name in Custom Metadata > Gatherly Setting > Default. Hold minutes and approval hours are in the same record.
- Held seats are released whenever someone looks at an event, plus an hourly sweeper (`GatherlyHoldSweeper`). `scripts/apex/migrate-2-payment-stages.apex` brings older data in line.

## Leads from the website form and from email

- **Contact form (Web-to-Lead):** the Contact tab on the public site. Guests give their details, optionally pick an upcoming event, and tick Google reCAPTCHA. Choosing an event makes it that event's lead (one per person per event); without one it is a general lead owned by the **General Enquiries** queue. The same person is reused, never duplicated, and every message is added to the lead's Description. A hidden field catches simple bots.
- **Captcha keys:** the public **site key** is in Custom Metadata > Gatherly Setting > Default. The **secret key** is never in the repo: in Setup, open Custom Metadata Types > Gatherly Secret > Manage Records > New, with label `Captcha` (name `Captcha`) and the secret in Secret Value. Until it is set, the form refuses to send (it fails closed). reCAPTCHA is shown in a small hosted page (`GatherlyCaptcha` static resource) because Google's script cannot run inside the site's component sandbox.
- **Email-to-Lead:** email sent to the address of Email Service `GatherlyEmailToLead` (Setup > Email Services) becomes a general lead with the subject and body saved on it. Out-of-office replies and bulk mail are ignored.
- **Deploying Apex:** abort the hourly hold sweeper first and schedule it again after (`scripts/apex/schedule-hold-sweeper.apex`), because Salesforce blocks Apex deploys while a scheduled job of one of the classes is pending.
