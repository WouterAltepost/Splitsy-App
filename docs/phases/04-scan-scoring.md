# Phase 04: Scan and scoring

This is the core of the app. Take the time to get it right.

## Goal

Photograph a pint at a bar and get a fair, explainable score with a satisfying reveal. Plus debug tooling to judge measurement accuracy on real photos.

## Read first

- `docs/SPEC.md` sections 4.3, 4.8 and **all of section 5**.
- `docs/DESIGN.md` key moments (scan reveal).
- `docs/API.md`.

## Build: backend

1. **Edge function `supabase/functions/score-scan/`:**
   - `config.ts`: every **[TUNE]** constant from SPEC section 5 in one place, exported.
   - `measure.ts`: the Anthropic call.
     - Messages API with a base64 image content block.
     - The `report_measurements` tool with the exact schema from SPEC section 5.2, forced through `tool_choice`.
     - A precise system prompt.
     - Model from `SCORING_MODEL`. 30 s timeout. One retry on 5xx or timeout.
   - `score.ts`: **pure functions** for validation, mode selection, the `r` calculation, score, direction, tier and display message. No I/O.
   - `index.ts`: the request flow from SPEC section 8. That includes:
     - idempotency
     - rate limits returning 429
     - the `at_bar` distance check
     - night key from the time zone
     - inserting the scan row with the service role
     - confirming the bar
     - the response shape
2. **Unit tests** for `score.ts`: Deno tests covering perfect, both directions, clamping at 0, unbranded math, every rejection rule and the tier boundaries.
3. Deploy with `supabase functions deploy score-scan`, **after asking Wouter**.

## Build: iOS

1. **`ScanService`:**
   - prepare the image (resize so the long edge is at most 1568 px, JPEG 0.8, upright)
   - upload to `scans/{uid}/{client_scan_id}.jpg`
   - invoke `score-scan`
   - map responses, including 429 (cooldown) and 502 (retry)
   - fetch own scans and fetch one scan
   - signed URLs with an in-memory cache
2. **Camera:**
   - AVFoundation capture session in a `UIViewRepresentable`
   - the guide overlay
   - shutter with haptic
   - preview with Use / Retake
   - camera permission primer and a denied state
3. **Bar chip and picker:** nearest bar via `nearest_bars`. The picker lists:
   - nearby known bars
   - nearby MapKit nightlife places (adds the place as a bar)
   - "Not at a bar", with a warning that the scan won't count for competitions
4. **Scan state machine:** `idle → capturing → preview → uploading → analysing → result | rejected | failed`. Exactly one view per state, and the transitions animate as DESIGN.md describes.
5. **Result screen:**
   - the reveal sequence from DESIGN.md (`ScanPhotoOverlay`, score count-up, tier badge, haptics, perfect shimmer)
   - the direction message
   - the No-G badge
   - the "didn't count" note when `at_bar` is false
6. **Rejected screen:** a friendly reason and Retake. **Failed screen:** Retry, reusing the same `client_scan_id`.
7. **Cooldown:** the shutter shows the countdown, and the camera is still usable for framing.
8. **Scan detail view**, shared, per SPEC section 4.8.
9. **Profile tab:** scan history grid (newest first, score badges). Tapping one opens the scan detail with the zoom transition.
10. **DEBUG only:**
    - "Pick from library" in the scanner, so the Simulator can score photos
    - a "Show measurements" toggle that draws every coordinate (G top and bottom, rim, base, boundary, target) and shows the raw JSON

## Acceptance (Wouter tests)

- [ ] Deno tests for `score.ts` pass.
- [ ] Simulator (DEBUG): pick 5 or more pint photos from the library. Each gets a score, or a sensible rejection. A random non-beer photo is rejected as not a stout.
- [ ] iPhone, at a bar: scan a real pint with a G glass. Watch the reveal; the lines sit visibly in the right places on the debug overlay.
- [ ] Scan an unbranded glass: it gets a No-G result.
- [ ] A second scan within 20 minutes is blocked with a countdown.
- [ ] A scan with "Not at a bar" is saved with the note and doesn't count.
- [ ] The bar becomes confirmed after the first scan there; its pin changes on the map.
- [ ] Turn on airplane mode mid-upload: you get a clear error and Retry works.
- [ ] **Accuracy check:** collect 15 to 20 real photos and judge the debug overlay. Claude Code writes a short `docs/SCORING_NOTES.md` explaining how to tune constants and what to look for. Wouter reports how accurate the lines are before moving on.

## Out of scope

Groups and competitions (phase 05). On-device ML.
