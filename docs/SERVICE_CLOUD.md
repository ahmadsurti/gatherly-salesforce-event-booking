# Gatherly Service Cloud: how support works

This is the support side of Gatherly. It sits on top of the booking app and uses standard Service Cloud features: Cases, queues, assignment rules, Email-to-Case, Omni-Channel, entitlements and milestones, escalation rules, the console, quick text, reports and a dashboard. A guest can also refund their own tickets.

## 1. The picture in one minute

```text
 Web form  ─┐
 Email     ─┼─>  Case  ─>  Assignment rule ─> queue (Payments / Registration / Technical)
 System    ─┘      │                              │
 (refund,          │                              └─> Omni-Channel picks the best free agent
  money problem)   └─> Entitlement + business hours ─> milestones (first response, resolution)
                                                        └─> warning, then "Escalated", then the Escalations queue
```

## 2. Teams and queues

| Queue | Handles | Skill used by Omni-Channel |
|---|---|---|
| Gatherly Payments | money, charges, refunds | `Topic_Payments` |
| Gatherly Registration | bookings, tickets, seats, waitlist | `Topic_Registration` |
| Gatherly Technical | everything else (the catch-all) and web/email cases with no topic | `Topic_Technical` |
| Gatherly Escalations | cases that missed their time; watched by supervisors | none (manual pick-up) |

Routing is the active assignment rule **Gatherly Case Routing** (first matching entry wins, the catch-all is last). Apex that creates cases asks for the rule with `DMLOptions` (`GatherlyCases`).

Region: a case has `Region__c` (India or United States) taken from the event's venue country. The whole world is covered; an unknown country falls back to India's hours.

## 3. Where cases come from

| Origin | How |
|---|---|
| Web | The site's contact form has "What do you need?". "Help with a booking" makes a Case (`GatherlySiteController.submitHelp` > `GatherlyCases.createFromWeb`). The Turnstile check and a honeypot field apply. A booking is linked only if the reference's booker email matches what the guest typed; otherwise the case says so in a note and links nothing, so nobody can read someone else's booking by guessing a reference. |
| Email | Email-to-Case routing address `ahmadgit69@gmail.com`, owner queue Technical. |
| System | A failed payment that needs a refund, a wrong amount paid, or a guest's refund request opens a Payments case by itself (`GatherlyCases.openRefundCase` / `openMoneyCase`), one open case per booking. |

The guest gets an automatic "we got your case" email (auto-response rule **Gatherly Case Received**).

## 4. Omni-Channel

`GatherlyOmni.route` runs after a case is inserted. It creates a `PendingServiceRouting` (skills-based, most available agent, priority 1 for High cases else 2) with a **required** topic skill and a **preferred** region skill. Agents must be set to the presence status **Gatherly Available** (capacity 6 cases each). Skills are given to agents by `scripts/apex/assign-support-skills.apex`.

## 5. Time limits (SLA)

| | First response | Resolution |
|---|---|---|
| Standard Support | 4 hours | 24 hours |
| VIP Support | 1 hour | 8 hours |

VIP applies to a VIP booking or to an event that starts within 24 hours (`GatherlyCases.setSupportLevel`). Times count only inside business hours: **Gatherly India** (Mon-Sat 09:00-21:00 Kolkata) or **Gatherly US East** (Mon-Fri 09:00-21:00 New York). A warning email goes out before a miss. A missed first response marks the case **Escalated** and emails the manager. The escalation rule also moves cases nobody has touched (2 hours for High, 8 hours for the rest) to the Escalations queue.

## 6. Refunds

Rules agreed with the founder: a full refund, per person, at any time **before the event starts**. A refund frees the seat, voids that person's ticket, and offers the seat to the waitlist.

Important: this org cannot call Razorpay's API (Razorpay refuses its servers), so **Salesforce records the refund but cannot send the money back**. A person is marked **Money to return** until someone returns the money in the Razorpay dashboard and sets **Money returned**. The refund also leaves a private case comment with the Razorpay payment id.

| Who | How |
|---|---|
| Payments agent | On the case, the **Refund Tickets** button (needs the custom permission *Gatherly: Issue Refunds*, in the permission set `Gatherly_Refund_Agent`). Pick the people, confirm. |
| Guest | My events > a booking > **Refund tickets**. A one-time link (30 minutes) is emailed to the booker; opening it shows what will be refunded and a confirm button. Nothing is refunded by just typing an email. |

Code: `GatherlyRefunds` (the rules, in one place), `GatherlyRefundsTest`, the `gatherlyRefundAction` LWC (console), the refund panel in `gatherlySite`. Emails: `Gatherly_Refund_Processed`, `Gatherly_Refund_Confirm` (flows `Gatherly_Opp_Refund_Email`, `Gatherly_Opp_Refund_Confirm_Email`).

## 7. People and permissions

| Permission set | For |
|---|---|
| `Gatherly_Support_Agent` | agents: cases, console, presence |
| `Gatherly_Support_Manager` | supervisors: everything above plus refunds, reports |
| `Gatherly_Refund_Agent` | adds the refund button to an agent |

Demo users come from `scripts/apex/create-support-users.apex`. The developer org has only two Service Cloud seats, held by the two demo agents. Switching a user on needs the **Service Cloud User** licence.

## 8. Knowledge and the Help page

Staff write articles in Knowledge (console app: Knowledge tab). Each article has a **Topic** (Registration, Payments or Technical), a **Summary** and an **Answer** (rich text), and a **Show On Website** tick. Publish it and, with the tick on, it appears on the site under **Help**, grouped by topic, with a search box and a "Contact support" button that opens the contact form on "Help with a booking". An article without the tick is internal: agents find it in the console and attach it to cases, guests never see it. Archiving or unticking takes it off the site.

Code: `GatherlyHelp` reads Knowledge for guests with `WITH SYSTEM_MODE` (a guest otherwise sees no article); `GatherlySiteController.helpArticles` and `helpArticle` hand it to the site; the Help view lives in `gatherlySite`. `scripts/apex/seed-help-articles.apex` publishes ten starter articles (nine public, one internal for agents). The site also opens an article by link: `?help=<article url name>`.

## 9. Agent tools

Console app **Gatherly Support**, seven quick texts (greeting, where is my ticket, seat hold, waitlist, refund policy, refund done, closing), three reports and the **Support Overview** dashboard in the folder *Gatherly Support*.

## 10. Things only a person can do (not in the repo)

1. Click the verification link Salesforce emailed to the support inbox (Email-to-Case routing address), then in Gmail forward that inbox to the Salesforce-generated address shown on the routing address.
2. Add the Omni-Channel utility to the console once: Setup > App Manager > Gatherly Support > Edit > Utility Items > Add Utility Item > Omni-Channel > Save. (Deploying it from the repo was tried and refused: the deploy could not load the Omni-Channel component's design information, probably because the admin no longer holds a Service Cloud licence.) Then agents set **Gatherly Available** there to receive work.
3. Return refunded money in the Razorpay dashboard and mark it returned.
4. **Knowledge User** (a tick on the user record) is needed to write or read articles in the console. A Developer Edition has one seat, held by the admin, so the two demo agents cannot open Knowledge in the console (the website Help page does not need it). A production org needs a Knowledge licence per agent. Enabling Lightning Knowledge in Setup was done once and cannot be undone.

## 11. Reading order

`GatherlyCases` > `GatherlyCaseTrigger` > `GatherlyOmni` > `GatherlyRefunds` > `GatherlyHelp`, each with its test. Settings (assignment rule, escalation rule, entitlements, business hours, Email-to-Case) are metadata: `assignmentRules`, `escalationRules`, `entitlementProcesses`, `settings/`.
