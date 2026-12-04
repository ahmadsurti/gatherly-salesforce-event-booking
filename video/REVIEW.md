# Review: "Meet Gatherly" (24 s, 1920 x 1080, 30 fps)

Status: built, checked, looked at, previewed. **Not rendered.** The Studio preview is the thing to approve; render when you say so.

## Creative calls
- You supplied the storyline, so I did not write three alternatives. I built your 21 frames, merged into 7 scenes.
- Real product screens only: the four event cards (02c to 02f), the real ticket and banner (06). The seat map and the "Demand by event" rows are **rebuilt in HTML from the real values** (same fonts, colours, labels) so the cursor can tap seats and the bars can grow. Nothing on them is invented: every row name, percentage and seat count comes from your screenshots (04, 10a, 10b).
- Your concept said "demand bars grow upward". The real dashboard is horizontal, so the bars grow left to right and the orange overflow runs past the dark capacity tick. I did not invent a vertical chart.
- Your concept said four cards (AI, Dinner, Hackathon, Gala) in a row. Four 840 px cards in a 2 x 2 grid fit the 1080 frame with readable type; a row of four is too small. I used **AI, Dinner, Hackathon and TechSummit** (the event the seat map and ticket belong to, so the story stays on one event). The Gala card (02g) is not used: it still carries the "(Draft: add a picture...)" note in its description.
- Chairs are side-view stroke icons (backrest, seat, legs). A top-down theatre seat read as a jar at that size.
- Picks are Signal Lime for a moment (as in your concept), not the product's dark green.
- The track is 133 BPM, not the 112 BPM I assumed. I did **not** stretch it: the whole film is re-timed to its 0.45 s beat (see SPEC.md). Film t = 0 is track 34.685 s, so the quiet build sits under the empty room and the drop lands on the reveal.

## Measured
- `check`: 0 errors. Warnings left, kept on purpose: `first_frame_empty` (your opening is a single lime dot on black); `line_unread` x25 (the typed opening line is on screen 2.0 s against a 2.9 s floor, and the real UI sentences in the dashboard and seat map are part of screens that move on: the film's own captions are 3 to 5 words); `text_below_floor` (labels inside the real product UI, under 28 px by design).
- Music excerpt (24 s, volume 0.5): -15.7 LUFS integrated, -4.6 dBTP, LRA 2.1 LU (measured with ffmpeg on the source file, not on a render).
- Snapshots looked at: every scene at 2 to 4 moments, all six seams, the phone-width sheet.

## Not checked
- **The sound was measured, not heard.** I cannot tell you whether the cut to the drop feels right; the drop hit is at about film 3.7 s and the chairs flash at 3.6 s on purpose.
- No render has been made, so the encoded file, the audio mix inside it and playback speed are untested.
- The Studio preview was opened and is running; I have not clicked through it.

## Weakest shot and what I would change with more time
- The seat map (S4) is small until the push-in: the card sits at 0.9 scale so it fits under the caption. A tighter first framing on the grid, cutting the header, would read better on a phone.
- The caption "Pick the exact seat." holds about 1.3 s for 4 words, short of the 1.7 s guideline; S4 has the least room because the taps are one per beat.
- There are no sound effects. The tap clicks, the chime on "Booked" and a whoosh on the whip-pan would help; I only add real recorded files, and there are none yet.

## Environment notes (so the next turn does not repeat them)
- The plugin pins HyperFrames CLI 0.10.5, which is not published to npm (latest is 0.10.4). At your instruction I run the published 0.10.4 CLI directly with the launcher's own settings (skills off, update notices off, started from the home folder). Wrapper: the `hf.sh` in the session scratchpad.
- Node on this PC is 22.14.0 and the CLI needs 22.19+. I run it with a temporary Node 22.20 through `npx -p node@22.20.0` (nothing installed).
- FFmpeg 9.1 was installed with `winget install Gyan.FFmpeg` at your request (needed to read the music and to render). Its folder is `...\WinGet\Packages\Gyan.FFmpeg_...\ffmpeg-9.1-full_build\bin`; it is on your user PATH after a new terminal.
- Fonts: `Forum` and `Comfortaa` woff2 (latin) downloaded from Google Fonts into `assets/fonts/`.
