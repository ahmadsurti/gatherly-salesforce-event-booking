# Gatherly launch video: prompt for HyperFrames

Paste everything in the "Prompt" section into HyperFrames, and attach the screenshots listed in "Screenshots to attach" (use the exact file names).

## Screenshots to attach

Take them at 2x pixel density, PNG, on the live site with the sample data. Use desktop width 1440 px and phone width 390 px. No browser frame is needed. Do not show your own email addresses: use sample guests, or blur the "To" line in the email.

| File name | What to capture |
|---|---|
| `01-hero-desktop.png` | Top of the public site: header with the G logo, the hero card with the big number, and the filter chips under it |
| `02-event-cards.png` | Three or four event cards in a row of the list, including one with a real picture (Annual Gatherly Gala) and one with the type artwork and catchphrase |
| `03-event-page.png` | An open event page: cover banner, title, date/time/venue, speakers, and the availability card |
| `04-seat-map.png` | Booking step 2 with 2 or 3 seats picked and some seats taken |
| `05-booking-form.png` | Booking step 1 (your details) with the step indicator visible |
| `06-confirmation.png` | The "Registration successful" screen with the ticket |
| `07-sold-out-tooltip.png` | A fully booked event with the mouse over "Continue anyway" so the tooltip shows |
| `08-phone-home.png` | Phone width: hero card and the first event card |
| `09-phone-event.png` | Phone width: an event card with speakers and "Gather now" |
| `10-dashboard.png` | The organizer dashboard: demand bars and the "which type to run more" cards |
| `11-approval-inbox.png` | The approver inbox with pending reserved-seat requests |
| `12-venue-seat-layout.png` | A Venue record in Salesforce with the seat layout card |
| `13-event-record.png` | An Event record showing the Files list and the Speakers list |
| `14-event-types.png` | The Event Types list showing the catalog (name, catchphrase, colour) |
| `15-confirmation-email.png` | The booking confirmation email in an inbox (blur the address) |

The logo files are already in the repo: `branding/g_mark.svg` (the G) and `branding/g_loader.svg` (the drawing animation).

## Prompt

```
Make a 45 to 60 second launch video for Gatherly, in two versions: 16:9 for the web and 9:16 for social.

WHAT GATHERLY IS
Gatherly is an event booking app built on Salesforce Experience Cloud. Guests open a public website (no login), browse events, pick their exact seat on a real seat map, and book. Organizers run everything inside Salesforce. The line we use: "Bring people together." The hero line on the site reads "Gatherly turns strangers into tablemates."

WHO THE VIDEO IS FOR
Event organizers and the Salesforce community: people who want events that feel designed, with real seats and clean data, instead of a generic ticket form.

WHAT TO SHOW (in this order, using the attached screenshots)
1. Open on the G mark drawing itself (branding/g_loader.svg), then the Gatherly wordmark.
2. The site and its hero card with the big live count of upcoming events (01-hero-desktop).
3. Browsing: the event cards, each with a three-word catchphrase and a coloured type line (02-event-cards). Point out the event types: AI, Dinner, Hackathon, Conference, and more.
4. Picking a seat: the event page, then the seat map where taken seats are filled and your seats are picked (03-event-page, 04-seat-map). Message: "Real seats. No double booking."
5. Booking: the short three-step form and the confirmation ticket (05-booking-form, 06-confirmation, 15-confirmation-email). Message: "Confirmed in seconds."
6. Sold out is not a dead end: the tooltip on "Continue anyway" (07-sold-out-tooltip). Message: "Full? Join the interested list and hear first."
7. Phones: the same experience on a small screen (08-phone-home, 09-phone-event).
8. Behind the scenes for organizers: venue seat layouts, events with speakers and pictures, the type catalog (12-venue-seat-layout, 13-event-record, 14-event-types).
9. Demand at a glance: the organizer dashboard and the approver inbox for reserved VIP seats (10-dashboard, 11-approval-inbox). Message: "Know what to run next."
10. Close on the G logo, "Gatherly. Bring people together.", and the GitHub repo name: gatherly-salesforce-event-booking.

BRAND (follow exactly)
- Colours, only these: Signal Lime #92FF55, Move Green #0F3B27, Soft White #F7F9F7, Orange #FF7036, Ice #BFF2F0, Mint #CFF1D2. Tints of these are fine. No other hues.
- Fonts: Forum for headings (one weight, do not bold it), Comfortaa for everything else. The hero card also uses Sora and Inter Tight.
- Logo: the G mark in branding/g_mark.svg. Dark green on light, lime on dark.
- Look: clean, rounded, calm. Soft green shadows, rounded corners about 28 px, lots of space.
- No emojis, no stock photos, no cartoon icons, no people footage.

MOTION
- Screens slide or fade in gently, with slight depth and shadow. Let seats and the seat map animate in one row at a time.
- Use the logo's own pen animation (the G drawing itself) as the signature moment at the start and the end.
- Short on-screen captions in Forum, 3 to 6 words, never more than one line.
- Calm pacing: one idea per scene, about 4 to 6 seconds each.

AUDIO
- Soft, modern instrumental, around 90 BPM, no vocals. A light chime on the confirmation moment. No voiceover.

RULES
- Use only the attached screenshots. Do not invent features, prices, numbers, people or logos.
- Payments are not part of this release, so do not mention payments.
- All data on screen is sample data.
- Export MP4, 1920x1080 and 1080x1920, plus a still frame of the closing logo.
```

## Prompt v2: SaaS launch-video style

Use this one when you want a punchy product-launch video (kinetic type, UI close-ups, fast cuts) instead of a calm walkthrough. Same screenshots, same file names.

\
## After the video

Save the exported MP4 to `docs/` or attach it to a GitHub Release, and link it from the top of the README next to the screenshots.
