# Gatherly: event booking on Salesforce Experience Cloud

Guests browse events on a public site (no login), choose how many tickets they want and pay; ticket numbers are handed out for them and each paid booking gets a QR ticket. A full event has a waitlist that offers freed seats automatically, and guests can find their own bookings again under My events, still without a login.

**Public site:** https://orgfarm-f671cb47f6-dev-ed.develop.my.site.com/gatherly/
**Org:** Developer Edition, alias `practice`, API 68.
**New to the code?** Read [docs/START_HERE.md](docs/START_HERE.md) first. It gives the reading order.

## Who does what

| Role | App | Can do |
|---|---|---|
| Guest (no login) | Gatherly site | Browse, book and pay for tickets, show the QR ticket, ask for a VIP seat, join the waitlist, follow their bookings under My events, send the contact form |
| Event Organizer | **Gatherly** | Dashboard, Events (Products), Venues, Price Books, Bookings (Opportunities), Leads, Contacts, Accounts |
| Event Approver | **Gatherly Approvals** | Approve or reject VIP requests. Nothing else |

Permission sets: `Gatherly_Organizer`, `Gatherly_Approver`, `Gatherly_Admin`. Only users with the custom permission **Gatherly: Approve Requests** can decide VIP requests; the Apex checks it as well as the screen.

## Data model

- **Event = `Product2`** (`Is_Event__c` on): type, status (Draft/Published), venue, times, VIP setup, ticket and VIP price (0 = free). Each event has a Standard Price Book entry (`GatherlyPricing`). Seat counts are kept by `GatherlyRollup`.
- **Booking = `Opportunity`** (`GTH-00001`) on the event. **Stage** = Requested, Approved, Pending Payment, Confirmed, Rejected, Expired or Interested (the waitlist). It carries one Opportunity Product for its seats. Every booking has three secrets: `Manage_Token__c` (My events), `Pay_Token__c` (pay link) and, once confirmed, `Ticket_Token__c` (QR ticket).
- `Venue__c` (rows x seats per row), `Booked_Seat__c` (one per taken seat, unique `Seat_Key__c`), `Gatherly_Type__c` (event types: catchphrase and line colour), `Event_Speaker__c`.
- Config lives in custom metadata: `Gatherly_Settings__mdt` (gateway class, hold minutes, approval hours, site keys) and `Gatherly_Secret__mdt` (secret values; never in the repo).

## Rules

1. **Seats available:** the guest enters details (they become a **Lead** for that event), chooses a ticket count (1 to 10) and pays; the first free ticket numbers are assigned under the event lock. Tickets are held for 7 minutes (Seat Hold Minutes setting) as real Booked Seat rows, so nobody else can take them.
2. **Paid = confirmed:** payment converts the Lead into a **new Account and Contact** and confirms the booking, and a flow emails the guest. A failed or abandoned payment frees the seats and the guest stays a Lead. Every paid booking gets its own Account and Contact; duplicates only warn and are merged by hand.
3. **Full event:** the guest joins the **waitlist** (stage Interested, a Lead, no seat). See Waitlist below.
4. **VIP on:** the organizer sets **Extra VIP Seats**. They sit **extra, at the back**, on top of capacity, and open only when every regular seat is taken. The guest sends a request; the Approver decides each one. **Approved** emails a payment link (the Approval Hours setting, but always ending at least an hour before the event starts) and the first to pay gets the next free back seat. **Rejected** makes them a Lead.
5. **No double booking:** the event row is locked (`FOR UPDATE`) while seats are checked, and the unique `Seat_Key__c` makes the database refuse a second copy of any seat.
6. **Late payment:** a payment after the hold ended still confirms if the seats are free; otherwise the booking is flagged **Needs Refund** (refund it in Razorpay, then clear the box). Refunds are manual.
7. Publishing needs a picture (Files on the event, 1200 x 1500 px portrait; an optional 1920 x 1080 banner). `GatherlyFileLinkHandler` makes a public link and stamps it on the record. Publishing also invites interested Leads of the same event type.
8. No two events overlap at a venue. Once people have booked, the venue is frozen. A booking is 1 to 10 seats.

## Waitlist

The waitlist is the Interested stage, first come first served (order of creation). `GatherlyWaitlist.offer` runs whenever seats come back (a payment fails, a hold or an approval lapses, the sweeper) and emails the next people a pay link:

- **Waves:** about twice as many people as free seats (`WAVE`), minus people who already hold a live offer. The first to pay gets the seats; the others keep their place in line.
- **Offer window:** 24 h if the event is more than 3 days away, 6 h inside 3 days, 1 h on the last day, never past the start (`GatherlyPayments.offerExpiry`). An offer that lapses expires and the next wave goes out. The expired link offers "Back on the waitlist".
- **VIP seats** open only when the event is full and are offered only to waitlisters who wanted VIP (`Wants_VIP__c`, set when someone loses the VIP race).
- A booking bigger than the free seats keeps its place and the next one that fits is offered.
- An offer is an Opportunity in **Approved** with `Waitlist_Offer__c`; the flow `Gatherly_Opp_Waitlist_Offer` emails it.

## QR ticket

Every confirmed booking gets `Ticket_Token__c`, a ticket page (`?ticket=<token>`, status valid, void or invalid) and a QR code of that link. `GatherlyQr` is a small QR encoder (byte mode, error correction M, versions 1 to 6) that draws the code as an HTML table for the email (stored in `Ticket_QR_Html__c`) and as rows for the page. The ticket page is view-only.

## My events (no login)

A booking is listed only by its own secret, never by an email address. The guest's device keeps the secrets of bookings made on it (browser storage, key `gatherly.mine`). On a new device the guest types their email and is sent a one-time link (`?mine=<token>`, valid 30 minutes, used once, at most one request per address every 10 minutes). The reply is the same whether or not the address has booked. Opening the link hands that device the secrets of every booking made with that address. See `GatherlyMine`; the flow is `Gatherly_Opp_My_Events_Link`. Each booking shows its status: confirmed (with ticket), a seat waiting, approved, payment in progress, waitlisted (place in line), waiting for approval or expired.

## Live event page

The "How full is it?" vessel updates itself: while an event page is open it asks `GatherlySiteController.pulse` every 20 seconds (not while the tab is hidden, and it stops after 15 minutes), and tapping the vessel checks at once. It shows paid seats, seats being paid for, seats offered to the waitlist, who is waiting and when a held seat may come back. Expired holds are released, and offered to the waitlist, whenever anyone looks.

## Payments (Razorpay)

Browser-only: Salesforce never calls Razorpay's API (it answers `Access Denied` to this org's US servers). Pay opens Razorpay's window in a full-screen frame (`GatherlyRazorpay` static resource) with the public Key Id and the server-computed amount. The window saying "paid" confirms nothing: the site waits for **Razorpay's signed webhook** (`GatherlyRazorpayWebhook`), which confirms only if the signature matches and the paid amount in paise and INR equals the booking price. A wrong amount sets **Needs Refund**.

Setup: Key Id in Gatherly Setting > Default > Razorpay Key Id. Webhook secret: Gatherly Secret record `RazorpayWebhook`. In the Razorpay dashboard add the webhook `https://<site domain>/services/apexrest/gatherly/razorpay` (no `/gatherly` before `services`) for `payment.captured` and `payment.authorized` with the same secret. With a test key (`rzp_test_`) `payment.authorized` also confirms; with a live key only `payment.captured` does. The default gateway is `GatherlyFakeGateway` (a test screen; no money moves). The gateway is swappable (`GatherlyPaymentGateway`): set the class name in Gatherly Setting > Payment Gateway Class.

## Leads from the contact form and from email

- **Contact form:** the Contact page. Checked by **Cloudflare Turnstile**, which runs quietly when the site opens (a small box appears only if Cloudflare is unsure). With an event chosen it is that event's lead (one per person per event); otherwise a general lead owned by the **General Enquiries** queue. The sender gets a "we got your message" email.
- **Turnstile keys:** the public site key is in Gatherly Setting > Captcha Site Key. The secret is the Gatherly Secret record named `Captcha` (Setup > Custom Metadata Types > Gatherly Secret > Manage Records). Without it the form refuses to send (fails closed). Turnstile runs in a hosted page (`GatherlyCaptcha` static resource) because the site sandbox blocks Cloudflare's script.
- **Email-to-Lead:** mail sent to the address of Email Service `GatherlyEmailToLead` (Setup > Email Services) becomes a general lead. Auto-replies and bulk mail are ignored.

## Duplicates and merging

Matching rules `Gatherly_Lead_Match`, `Gatherly_Contact_Match`, `Gatherly_Account_Match` feed duplicate rules that only **warn** (Allow, Alert, Report); they never block a booking. Record pages show the **Potential Duplicates** card and Salesforce's merge screen. When two records merge, the loser's email, phone (Account: name, phone) are kept in **Other Emails / Phones / Names** on the winner (`GatherlyMergeHandler`). Pick the master carefully: a value chosen over the master's main value is not kept.

## Emails

Apex stamps a field and a record-triggered flow sends a workflow email alert from the org-wide address: booking confirmed (with the QR ticket), VIP approved, waitlist offer, My events link, event invite, enquiry received (templates in `email/Gatherly_Emails`). If an email fails, the flow skips it and the booking still saves. Gmail rejects Gmail-From mail sent by Salesforce (DKIM), so outbound mail goes through the **Gmail Email Relay** (Setup > Email Relays). Flow email alerts count against the org's daily workflow-email allowance (8,040 on this org; check `sf limits api display`, `DailyWorkflowEmails`). The 15-a-day `SingleEmail` limit applies only to emails sent from Apex, which this project never does.

## Code map

| Area | Files |
|---|---|
| Booking rules | `GatherlyService`, `GatherlyCheckout`, `GatherlyPricing`, `GatherlyRollup`, `GatherlyWaitlist` |
| Tickets and My events | `GatherlyTicket`, `GatherlyQr`, `GatherlyMine` |
| Payments | `GatherlyPaymentGateway`, `GatherlyFakeGateway`, `GatherlyRazorpayGateway`, `GatherlyRazorpayWebhook`, `GatherlyPayments` |
| Leads | `GatherlyEnquiry`, `GatherlyCaptcha`, `GatherlyEmailLeadHandler`, `GatherlyMergeHandler` |
| Screens' APIs | `GatherlySiteController`, `GatherlyApprovalController`, `GatherlyDashboardController`, `GatherlySeatMapController`, `GatherlyCardData`, `GatherlyEventView` |
| Automatic rules | `triggers/`, `GatherlyEventTriggerHandler`, `GatherlyTypeHandler`, `GatherlyFileLinkHandler`, `GatherlyInviteJob`, `GatherlyHoldSweeper` (every 15 minutes) |
| UI | `lwc/gatherlySite` (public site), `gatherlySeatMap`, `gatherlyEventSeatMap`, `gatherlyOrganizerDashboard`, `gatherlyApprovalInbox`, shared `gatherlyTheme`, `gatherlyFonts`, `gatherlyMark`, home filters `gatherlyFilters` + `gatherlyFilterRules`, event page `gatherlyVessel` (the filling vessel) and `gatherlyQuip` (did-you-know box) |
| Site | `digitalExperiences/site/Gatherly1`, `networks/Gatherly`, `profiles/Gatherly Profile` |

## Commands

```powershell
sf project deploy start --source-dir force-app --target-org practice
sf apex run test --test-level RunLocalTests --target-org practice --wait 20
sf community publish --name Gatherly --target-org practice
```

**Before deploying Apex**, abort the four `Gatherly hold sweeper` jobs (the abort one-liner is at the top of `scripts/apex/schedule-hold-sweeper.apex`), deploy, then run that script. Salesforce blocks deploys while a scheduled job of those classes is pending. Held seats are also released (and offered to the waitlist) whenever someone opens an event.

Scripts in `scripts/apex/`: `create-users.apex` (demo users), `schedule-hold-sweeper.apex` (the four sweeper jobs), `seed-demo.apex` (10 published sample events with their venues; `dryRun` rolls back).
