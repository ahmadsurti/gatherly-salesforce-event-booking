# Start here: how to read the Gatherly code

A note on names: the product is called **Gatherly**, but technical names (classes, objects, fields, flows, permission sets, the site URL) still start with `Gatherly`. That is the old name, kept on purpose because renaming those would lose data or break links. Read "Gatherly" in a code name as "this app". Brand colours and fonts: `branding/README.md`.

You only need basic Sales Cloud knowledge (Leads, Contacts, Accounts, Opportunities, Products, flows, Apex triggers). Read the files in the order below. Each file also starts with a comment saying what it does.

## 1. The idea in one minute

Gatherly sells seats to events, like BookMyShow.

| Real-world thing | Salesforce record |
|---|---|
| An event | **Product2** with `Is_Event__c` ticked (it also has a Standard Price Book entry) |
| The hall | `Venue__c` (rows x seats per row = capacity) |
| A person who wants a seat | **Lead** (one per person per event, including every extra person in a group booking) |
| One person on a booking | `Attendee__c` (child of the Opportunity: name, Individual or Company, email, seat, own ticket token) |
| A booking, a VIP request, "tell me when there is space" | **Opportunity**. The **Stage** says which one: Requested, Approved, Pending Payment, Confirmed, Rejected, Expired, Interested (the waitlist) |
| One taken seat | `Booked_Seat__c` (has a unique key, so the database refuses a double booking) |
| A paid guest | a new **Account** and **Contact**, created only after payment, one pair per person and never shared |

The big rule: a person is only a Lead until they pay. Payment turns each person's Lead into their own Account and Contact and confirms the Opportunity. Five people from one company become five same-named Accounts; that is deliberate.

## 2. Read in this order

**Step 1: the data (Setup > Object Manager, or `force-app/main/default/objects`)**
`Product2` (custom fields on the standard object), `Venue__c`, `Opportunity` fields, `Attendee__c`, `Booked_Seat__c`, `Gatherly_Type__c`. Open the fields folders and read the labels. Then `customMetadata/Gatherly_Settings.Default` (hold minutes, gateway class, site keys).

**Step 2: the rules, in plain Apex (`classes/`)**
1. `GatherlyService.cls`: the heart. Seat labels, "is the event open", booking, VIP request, interest, approve and reject. Read the comment at the top about double booking first.
   `GatherlyAttendees.cls`: one row per person on a booking; on payment it gives each person their own Contact, seat and ticket.
2. `GatherlyCheckout.cls`: paid bookings. Hold seats for 7 minutes, confirm when paid, free the seats when payment fails, flag "Needs Refund".
3. `GatherlyPricing.cls`: ticket and VIP prices, and the Price Book entry for each event.
4. `GatherlyRollup.cls`: keeps the seat counts on the event up to date after any booking changes.
   `GatherlyWaitlist.cls`: when seats come back, offers them to the waitlist in waves. `GatherlyTicket.cls` + `GatherlyQr.cls`: the QR ticket. `GatherlyCalendar.cls`: add-to-calendar links and the `.ics` file. `GatherlyMine.cls`: My events without a login.
5. `GatherlyEnquiry.cls`, `GatherlyCaptcha.cls`, `GatherlyEmailLeadHandler.cls`: leads that come from the website contact form and from email.
6. `GatherlyPaymentGateway.cls` (the interface), `GatherlyFakeGateway.cls` (test payments), `GatherlyRazorpayGateway.cls`, `GatherlyRazorpayWebhook.cls` (real payments), `GatherlyPayments.cls` (shared types).

**Step 3: what fires automatically (`triggers/`)**
Triggers are only a few lines. Each one calls a handler class: events and venues go to `GatherlyEventTriggerHandler`, pictures to `GatherlyFileLinkHandler`, merges to `GatherlyMergeHandler`, types to `GatherlyTypeHandler`, bookings to `GatherlyRollup`. Background jobs: `GatherlyInviteJob` (invite interested leads when an event is published) and `GatherlyHoldSweeper` (every 15 minutes: frees lapsed holds, then offers the freed seats to the waitlist).

**Step 4: emails (`flows/`, `email/`, `workflows/`)**
Apex never sends emails. It sets a field, and a record-triggered flow sends a workflow email alert using a template in `email/Gatherly_Emails`. Seven flows: booking confirmed (with the QR ticket and every attendee's ticket link), attendee ticket, VIP approved, waitlist offer, My events link, event invite, enquiry received.

**Step 5: the screens that call Apex (`classes/*Controller.cls`, `lwc/`)**
- `GatherlySiteController`: the only API the public site may call.
- `lwc/gatherlySite`: the whole public site (one component). Start with its header comment.
- `lwc/gatherlyVessel` (the filling vessel on the event page, refreshed every 20 s by `GatherlySiteController.pulse`) and `lwc/gatherlyQuip` (the did-you-know box).
- `lwc/gatherlyFilters` (the filter chips) + `lwc/gatherlyFilterRules` (what each filter means, plain JS, checked by `node scripts/check-filter-rules.mjs`).
- `lwc/gatherlySeatMap`, `lwc/gatherlyEventSeatMap`: seat map on record pages.
- `lwc/gatherlyOrganizerDashboard` + `GatherlyDashboardController`: organizer home.
- `lwc/gatherlyApprovalInbox` + `GatherlyApprovalController`: approver inbox.
- `lwc/gatherlyTheme` (shared CSS), `lwc/gatherlyFonts` (shared font loader), `lwc/gatherlyMark` (the logo).

**Step 5b: support (Service Cloud)**
Read [SERVICE_CLOUD.md](SERVICE_CLOUD.md), then `GatherlyCases` (case rules, entitlement choice), `GatherlyCaseTrigger`, `GatherlyOmni` (Omni-Channel routing) and `GatherlyRefunds` (refunds, console and guest) and `GatherlyHelp` (the Help page, from Knowledge). `lwc/gatherlyRefundAction` is the console button.

**Step 6: tests (`classes/*Test.cls`)**
Read `GatherlyServiceTest` after `GatherlyService`; the tests show how each rule is used.

## 3. Follow one booking from click to email

1. Guest opens an event: `gatherlySite.openEvent` > `GatherlySiteController.getEvent` (and then `pulse` every 20 s).
2. Guest chooses a ticket count, fills their own details and one block per extra person > `startCheckout` > `GatherlyCheckout.startPayment`: a **Lead** is made for each person, an `Attendee__c` is saved for each, seats are held, the Opportunity is **Pending Payment**.
3. Razorpay window opens (`GatherlyRazorpay` static resource). The browser only shows it; it confirms nothing.
4. Razorpay calls our signed webhook > `GatherlyRazorpayWebhook` > `GatherlyCheckout.confirmPaid`: the amount is checked, each Lead is converted into its own **Account + Contact** (`GatherlyAttendees.confirm`), each person gets a seat and ticket, the Opportunity becomes **Confirmed**.
5. The Opportunity trigger runs `GatherlyRollup` (seat counts), gives the booking its ticket token and QR (`GatherlyTicket`), and the flow `Gatherly_Opp_Booking_Confirmation` emails the guest with the QR. The site remembers the booking's secret on that device, so it appears under **My events**.
6. If the guest never pays, 7 minutes later the seats are freed (next time anyone opens the event, or by the sweeper) and the person stays a Lead. The freed seats are offered at once to the next people on the waitlist (`GatherlyWaitlist`).

## 4. Handy commands

```powershell
sf project deploy start --source-dir force-app --target-org practice
sf apex run test --test-level RunLocalTests --target-org practice --wait 20
sf community publish --name Gatherly --target-org practice
```

Before deploying Apex, abort the four sweeper jobs and re-schedule them afterwards (`scripts/apex/schedule-hold-sweeper.apex`, the abort line is in its header), because Salesforce blocks deploys while a scheduled job of those classes is pending.
