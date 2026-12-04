# SPEC: "Meet Gatherly", 24 s launch film

GOAL:    A viewer who runs events sees an empty chair turn into a booked seat and a table, and wants to open Gatherly.
OUTPUT:  HyperFrames, 1920 x 1080, 30 fps, 16:9. (The 15 s cut and a 9:16 version are not built yet.)
TIME:    24 s x 30 = 720 frames. The supplied track is 133.33 BPM: 0.45 s = 13.5 frames per beat, 1.8 s per bar. Film t = 0 is track 34.685 s (a downbeat inside the quiet build before the drop). The track's drop hit lands at track 38.4 s = film 3.7 s; the visual drop is at 3.6 s on purpose (picture leads sound by about 0.1 s). Every scene slot starts on a beat: t = n x 0.45.

| Scene | Beats | Start (s) | Length (s) |
|---|---|---|---|
| s1 Empty room | b0 to b9 | 0.00 | 4.05 |
| s2 The reveal | b9 to b14 | 4.05 | 2.25 |
| s3 Browse | b14 to b22 | 6.30 | 3.60 |
| s4 Pick your seat | b22 to b32 | 9.90 | 4.50 |
| s5 Booked | b32 to b39 | 14.40 | 3.15 |
| s6 Behind the scenes | b39 to b45 | 17.55 | 2.70 |
| s7 Close | b45 to b53.3 | 20.25 | 3.75 |

LOOK:
- Ground: Move Green #0F3B27 for dark scenes, Soft White #F7F9F7 for the seat scene (9.82 to 12.6 s), a near-black shade of Move Green #071F15 for the empty room. Ink on dark: Soft White; ink on light: Move Green. One accent: Signal Lime #92FF55 (dots, picks, tick, the pen). Ice #BFF2F0, Mint #CFF1D2 and Orange #FF7036 are accents only (avatars, confetti, the overflow bar). No other hues; tints of these are allowed.
- Mesh (the person asked for it): 4 radial blobs (lime, ice, mint, a mid green tint), 1100 to 1500 px, drifting 200 to 300 px over the full 24 s on `sine.inOut`. Opacity: 0 in the empty room, 1.0 at the reveal flood, 0.5 in dark scenes, 0.22 on Soft White, 0.9 plus a lime blob at the close.
- Type: Forum 400 for headlines (captions 84 px, wordmark 150 px, hero 170/300 px, tracking -1%). Comfortaa 400/500 for UI and small text (26 to 48 px, tracking 0). Both shipped as woff2 in `assets/fonts/` (Google Fonts, OFL).
- Medium: the real product screens. Real files used as they are: event cards (02c AI, 02d Dinner, 02e Hackathon, 02f TechSummit), ticket and banner (06). Rebuilt from real values because the beat needs them to move: the seat map (TechSummit 2026, rows A to L x 20, rows A to D and E1 to E4 taken, picks G5 to G7) and the "Demand by event" rows (AI Product Teardown Night 160%, Founders' Dinner 100%, Design Leaders Panel 142%, GenAI Builders Meetup 42%, values from 10a/10b).
- Product UI sits in a 24 to 44 px rounded frame with a soft shadow (0 30px 80px, rgba(4,20,12,.45) on dark, rgba(15,59,39,.14) on light). Cards fly in tilted (rotateY 10 to 40 deg) and land flat; nothing at rest is tilted.
- Cursor: 64 px (6% of frame height), Soft White arrow with a Move Green outline, enters from off-screen, its click causes the next thing on the same frame. Click ring: Lime, 0.35 s.
- Grain 0, vignette 0. Depth comes from the shadows only.

OBJECTS: chair (side view: backrest, seat, two legs, stroked), the G (the real `g_mark.svg` path, drawn with the real pen mask from `g_loader.svg`), faceless avatar (circle head + shoulders on an Ice/Mint/Orange disc), ticket and banner (real crops), dot (Lime).

MOTION:
- Enter: `expo.out` / `power4.out` 0.4 to 0.6 s. Camera and colour floods: `power2.inOut` 0.4 to 0.6 s. Exits and zoom-through: `power3.in`, 40 to 50% shorter than the entrance.
- Springs: ticket bounce `back.out(2.2)` on the last landing (damping about 0.5), letters `back.out(1.2)`. Opacity and colour never bounce.
- Staggers: chairs 12 ms, rows 60 ms, words 80 ms, letters 50 ms, seats 6 ms.
- Transitions, one cause each: S1 to S2 the chairs collapse into a dot and the mesh floods; S2 to S3 whip-pan left (0.25 s, 20 px blur); S3 to S4 the clicked card grows into the screen; S4 to S5 the picked seats become avatars and the ground floods green; S5 to S6 the ticket shrinks into a dot and iris-opens into the dashboard; S6 to S7 the dashboard folds into the G.

SHOTS (local scene time):
- S1 0.00 a 56 px dot is on screen from frame 0 and pulses once -> b1 0.45 it stretches into a 1100 x 4 line -> b2 0.90 the line splits into 6 row lines, 10 chairs per row land row by row (60 chairs, an aisle between rows 3 and 4) -> b3 1.35 "Every great night starts with an empty chair." types in the aisle (Comfortaa 46 px) -> b8 3.60 chairs flash lime and collapse into the centre, mesh floods.
- S2 0.15 the G draws with the pen mask (stem 0.6 s, then the two arms) -> 0.75 one lime bloom, once -> 0.85 G slides left and shrinks to 300 px -> 0.95 "Meet" (mint, 170 px) -> 1.10 "Gatherly" (soft white, 300 px), 8 letters settle 50 ms apart -> 1.98 whip left.
- S3 0.00 four cards whip in from both sides in a fanned stack -> 0.54 snap into a 2x2 grid (840 x 378 each) -> 1.00 type labels pop (AI, Dinner, Hackathon, Conference) -> 1.35 caption "Every event, designed." -> 1.55 cursor sweeps -> 2.90 click on the TechSummit card, it grows into the full screen.
- S4 0.15 rows ripple on -> 0.50 taken seats go grey -> 0.70 push-in on G5 to G7 -> taps at 1.35, 1.80, 2.25 (b3, b4, b5), each seat Lime with a ring -> 2.70 (b6) seats lift off and become three avatars (Ice, Mint, Orange), ground floods green, card steps back -> 3.15 caption "Pick the exact seat."
- S5 0.00 ticket rises, avatars drop in one by one with a bounce -> 0.90 (b2) banner + lime tick draws, confetti of 28 dots and chairs -> 1.00 caption "Booked in seconds." -> 2.50 ticket and banner shrink to a dot.
- S6 0.00 dot grid ripples out -> 0.45 dot iris-opens into the dashboard -> 0.85 bars grow and numbers count up, the AI row overflows past the capacity tick and flashes twice -> 1.05 caption "Know what to run next." -> 2.30 the dashboard folds into a point.
- S7 0.00 G springs out of the fold (Soft White) -> about half a second still -> 0.90 "Gatherly" 150 px, 1.10 "Bring people together." 48 px, blur in -> 1.20 the round table, 1.30 12 dots return and form it -> 2.5 freeze, hold 1.25 s.

SOUND: the person's track (`docs/music/lnplusmusic-product-product-launch-611921.mp3`, copied to `assets/audio/launch-bed.mp3`), as supplied, no edit. Film t = 0 is track 34.685 s, 24 s, fade-in 0.3 s, fade-out 1.0 s, volume 0.5 (the file is -10 LUFS with a +1.4 dBTP peak and clipping, so it is brought down 6 dB; the 24 s excerpt measures -15.7 LUFS integrated, -4.6 dBTP). The quiet build under the empty room rises into the drop at the reveal; the 0.5 s of stillness in S7 is picture, the track plays through. No sound effects yet: only supplied real sounds are added, no synthesised chimes or clicks.

BANNED (default list, plus this film): small elements floating in a dark void (the chair grid and the dot are the only exceptions, by the concept); neon outlines; glass cards; everything centred; everything fading up; titles that keep moving after they land; tilted UI at rest; HUD labels; the logo docked in a corner; an invented dashboard (the dashboard is rebuilt from real values only); a made-up event card.

QA frames: 0.0 (dot visible), 1.9 (chairs + typed line), 3.7 (collapse), 5.0 (G + Meet), 5.9 (Gatherly seated), 7.6 (cards snapped), 9.5 (growing card), 12.2 (picks lime, push-in), 13.2 (avatars on green), 16.1 (banner + tick + confetti), 18.7 (dashboard + orange overflow), 21.4 (G alone), 23.9 (table frozen).
