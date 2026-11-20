# Phase 11: Launch feedback (first week on the App Store)

Written 20 Nov 2026, the day after 1.0.0 went live (43 users). The points come from the founders' WhatsApp group
(Wouter, Rens, Barend), 19–20 Nov; the decisions are Wouter's, made on 20 Nov. **Build all of it in one session, in
the batches below.** Each item says what to build, where the code is today, and what the result must be.

Read first: `CLAUDE.md`, `docs/SPEC.md` (4.3, 4.5, 4.7a, 4.10, 5.2–5.6), `docs/API.md`, `docs/DESIGN.md`, and your
memory notes on spending and Supabase access. The founders portal (`/admin`, phase 10) must keep working: some items
change it too.

## Decisions (Wouter, 20 Nov 2026)

| Topic | Decision |
|---|---|
| Points away from a bar | **Every scored split counts for crew round points, at a bar or not.** Bar crowns stay at-bar only (a crown belongs to a bar). |
| Duels | **Archive.** Gone from the app and the portal; the table and its data stay; the duel RPCs refuse new duels; old app builds keep working without errors. |
| Choosing a crew per split | **A picker after the scan:** "Counts for: All my crews" by default, or one crew. Stored on the split. |
| Photos from the library | **Keep the library, but check it:** only photos taken in the last 12 hours, and Claude rejects screenshots, photos of screens and photos of printed photos. |
| More bars (Cologne had none) | **Hand-fill Germany's big cities for free**, like the Barcelona, Madrid and Rotterdam fills. No paid research. |

## Batch 1: Scanning

### 1.1 Make "put the G in the middle" impossible to miss (Rens, Barend)
Testers scored badly because they didn't line up the glass's G; Rens: "the scanner just uses a horizontal line now".
- Today: `Features/Scan/ScanFlowView.swift`, `ScanViewfinder` (around line 206): a glass outline, gold ticks at the G's
  height, a level, and a hint ("Good. Now line up the G"). Build 5 (12 Nov) stopped drawing a G letter.
- Build: a clear **target box** where the glass's G must sit (between the gold ticks), labelled in words ("Put the G
  here"), plus a one-time tip before the first scan. When the phone is level, the box turns green.
- **Brand rule:** never draw the logo's G or anything that imitates it (CLAUDE.md). Use a neutral box or bracket and
  words, not a G glyph styled like the logo.
- Check it in the Simulator with the DEBUG launch screens (add one for the scanner guide if there isn't one) and send
  Wouter a screenshot.

### 1.2 Library photos: recent and real only (Harm used a split from the internet)
- Today: the scanner's photo-library picker is in every build since 12 Nov (CLAUDE.md, PhotosUI). `score-scan` can't
  tell a camera photo from a downloaded one.
- App: read the picked photo's capture date (EXIF `DateTimeOriginal` via ImageIO, or the asset's creation date) and
  send `source: "camera" | "library"` and, for the library, `taken_at`. Refuse on the phone already when there's no date
  or it's over 12 hours old ("Use a photo taken in the last 12 hours"), and don't upload it.
- `score-scan`: for `source = library`, reject without a model call when `taken_at` is missing or older than 12 hours
  (new reject reason `old_photo`). Note in the docs that the date comes from the phone, so this stops casual cheating,
  not a determined cheater.
- Measurement schema (SPEC 5.2, `measure.ts`): add a boolean such as `is_live_photo_of_real_glass` (false for a
  screenshot, a photo of a screen, or a photo of a printed photo). `score.ts` rejects false with a new reason
  `not_a_real_photo`, for camera and library photos alike. Keep the forced-structured-output pattern; the model never
  decides the score.
- New reasons need copy in the app (`ScanCopy` / result screen), the portal (`admin/src/lib/format.ts`,
  `REJECT_LABELS`) and the Numbers page's rejection list. Update the Deno tests in `score-scan` (`score_test.ts`,
  `measure_test.ts`).

### 1.3 Every scored split counts for round points (Rens)
- Today: counted = `status = 'scored' and at_bar` in `competition_standings` (latest version in
  `20261116120000_app_store_launch.sql`) and `admin_round_standings` (portal, `20261117140000_portal_moderation.sql`).
  Also check everything that works out round winners itself: `group_past_competitions` (winners, latest in
  `20261112190000_points_leaderboard.sql` or later) and the Round Winner / Dynasty badges in `profile_badges`
  (`20261115220000_bar_suggestions_and_badges.sql`): they must use the same rule. Crowns (`crew_crown_holders`,
  `crowns_for_viewer`) and the bar badges (Five bars, Explorer, Abroad) stay at-bar.
- Build: drop `at_bar` from round counting (new migration redefining those functions), and the portal's leaderboard copy
  ("Points are the sum of every split at a bar in the round").
- App copy: the scan detail note "Didn't count for competitions (not at a bar)" becomes "Not at a bar: counts for
  rounds, not for bar crowns". Find every other place that says splits must be at a bar to count (onboarding, house
  rules, About, crew round explainer) and fix it.

### 1.4 Choose which crew a split counts for (Barend)
- Data: `scans.counts_for_group uuid null references groups on delete set null` (null = all my crews). The client still
  never writes `scans`: add `set_scan_crew(scan_id uuid, group_id uuid|null)` (security definer, own scans only, the
  person must be a member of that crew, `not_found`/`not_a_member`).
- Rule: a split with `counts_for_group` set counts only for that crew, both for round points and for that crew's bar
  crowns. Null counts for every crew, as today.
- App: on the result screen, a compact "Counts for: All my crews ▾" control (only when the person is in 2+ crews),
  listing their crews. Also changeable later from the scan detail's ⋯ menu. Default stays "All my crews".
- Portal: show "Counts for" on the scan page; founders can change it in the scan's Edit dialog (`admin_update_scan`).
- pgTAP: standings and crowns respect the choice; leaving the crew falls back to all crews (on delete set null is for a
  deleted crew; decide and test what happens when the person leaves it: treat it as null).

## Batch 2: Crews

### 2.1 Archive duels (Wouter)
- App: remove the duel UI (crew page section, "Challenge", duel sheets, the duel-related models' screens). Keep the code
  compiling cleanly; delete what's dead.
- Backend migration: `create_duel` raises `duels_retired`; `crew_duels` returns no rows (old builds then show an empty
  list instead of an error); `respond_duel` / `cancel_duel` keep working on existing rows or raise `duels_retired`
  (pick the option that can't crash build 10). Keep the `duels` table and data.
- Portal: remove the Duels card from the crew page and `admin_delete_duel` from the UI (the RPC may stay). Leave old
  `duel.delete` log rows readable.
- Docs: SPEC 4.10 (duels marked "Archived 20 Nov 2026"), API.md.

### 2.2 A crew invite that works for people without the app (Barend)
- Today: `Core/Models/Crew.swift` shares "Join my crew on Splitsy: code X" plus `splitsy://join/X`, a custom scheme
  that WhatsApp doesn't make tappable and that does nothing without the app.
- Build: one https link that works for everyone. Add a join page to the public website repo `WouterAltepost/splitsy`
  (GitHub Pages, local copy `~/Desktop/Projects/splitsy-site`), e.g.
  `https://wouteraltepost.github.io/splitsy/join/?code=ABC123`. The page shows the code, tries to open
  `splitsy://join/ABC123`, and shows an App Store button. Get the App Store link from App Store Connect
  (`ios/scripts/asc.ts` has the API access; the app's Apple ID gives `https://apps.apple.com/app/id<ID>`).
- The share text becomes: "Join my crew on Splitsy: <join page link> (code ABC123)".
- Universal links aren't possible on a github.io project site (the association file must sit at the domain root); note
  that a custom domain later enables them.

## Batch 3: Map and bars

### 3.1 Heart and star on pins (Barend)
- Barend: when you like a bar, show a heart on its pint pin so you see it straight away; "the same with the star".
- Build: a small heart badge on pins of your favourite bars, and a small star on bars you've rated (your rating is
  known locally after `rate_bar`; check how ratings are loaded). Keep the existing average-rating badge rules (3+
  ratings). Respect the map's performance work (`BarClusterer`, only bars in view). Barend had a mock-up screenshot that
  isn't in this brief: ask Wouter if the result should match it.

### 3.2 Suggested bars that stay "requested" (Rens)
- Rens: after a suggestion is turned down, the bar stays on the map as "requested".
- Likely causes, check both:
  1. Claude's check found no stout, which doesn't reject automatically: the suggestion **waits for a founder**
     (feedback round 6), and the suggester keeps seeing their dashed pending pin meanwhile. Then it isn't rejected yet.
  2. The map keeps its bar set for the whole session (`MapScreen.loadAllBars`, `hasAllBars`), so a decision only shows
     after the next launch.
- Fix: reload the bars when the app comes back to the foreground (and after showing a map-tip notice), and label a
  pending pin's sheet clearly ("Waiting for a check by the Splitsy team"). Report which cause it was. Don't change the
  strike rules or auto-reject without asking Wouter.

### 3.3 Fill Germany's big cities, for free (Barend: Cologne had nothing)
- Like `20261118120000_rotterdam_stout_bars.sql` (and the Barcelona/Madrid fill): research stout bars yourself from free
  sources (The Guinness Map's city pages, Irish-pub listings, the bars' own menus or sites, OpenStreetMap), check each
  one, and add them by migration, confirmed, linked by `osm_ref` where the bar is in OpenStreetMap (so the import finds
  it). Skip bars already on the map.
- Cities: Cologne first, then Berlin, Hamburg, Munich, Frankfurt, Düsseldorf, Stuttgart; then Leipzig, Dortmund, Bonn if
  time allows. Aim for the places that really pour stout on tap; leave out "Guinness from a can" places, as Rotterdam did.
- **No paid spend:** no Claude API research runs, no Google Places calls. Migration comments may name sources; app copy
  never says "Guinness".

## Batch 4: Release prep and housekeeping
- **Version:** 1.0.0 is live, so the next App Store version needs a higher version number: set
  `MARKETING_VERSION = 1.1.0`. Build 11 was built but never uploaded (check App Store Connect); use 11 if unused,
  otherwise 12.
- Build 1.1.0 with zero new warnings, test the changed screens in the Simulator, and archive and upload to TestFlight
  as in `docs/TESTFLIGHT.md` if the Mac allows it (keychain prompts may need Wouter). **Don't submit for App Store review:**
  Wouter decides.
- `supabase/tests/bars.test.sql` fails since the Rotterdam migrations insert bars into every fresh database (expects 3
  bars, finds 7). Make it independent of seeded bars (truncate in its transaction, as `portal_bars.test.sql` does).
- Docs: SPEC (4.3, 4.5, 4.10, 5.2, 5.3, 5.5), API.md, this file marked done with decisions and known issues.

## Rules for this session
- Start in plan mode: propose the migrations, the files you'll change and the order, then build.
- **Another Claude session may be working in the repo** (it did on 18 Nov). Run `git status` before each commit and
  stage only your own files; check `supabase migration list` before pushing (new migration timestamps must sort after
  the newest live one).
- The repo has a private GitHub remote since 20 Nov (`origin`, `WouterAltepost/Splitsy-App`): **push after each commit.**
  Barend (`barendtxt`) has write access and may open pull requests; don't merge them without Wouter.
- Database changes only through new migrations; you may push them and deploy functions (`score-scan`, `import-bars`,
  any others you change) without asking again in this session. The portal deploys with `cd admin && railway up -s portal`
  (project `splitsy-portal`; never the `trading-agent` project).
- No new dependencies without asking. No new paid spend: scoring keeps running under its existing cap; the measurement
  schema change adds a few output tokens per scan, which is fine.
- After each batch: the affected tests pass (pgTAP with `supabase db reset --local` first, Deno, portal `npm run lint`
  / `npm test` / `next build` with zero warnings, iOS build with zero new warnings), check changed screens (Simulator
  for the app, Chrome for the portal), commit, push.

## Out of scope (from the same chat)
- Hosting on Cloudflare: discussed 20 Nov; the backend stays on Supabase. Not part of this round.
- Barend's pentest: he does it himself.
- "This needs to be cleaner" (Barend, 19 Nov 22:59): the screenshot isn't available; ask Barend which screen.
- The promo video (after the scanner improvements).
- Rens said he has more feedback points that aren't in the chat yet; if Wouter pastes them at the start, plan them in.

## Wouter needs to do (expected)
- Look at the scanner guide screenshot and the heart/star pins before the TestFlight upload.
- Unlock the keychain or approve prompts if the archive and upload need it.
- Submit 1.1.0 for review in App Store Connect when happy (or ask the session to, in a later message).

## Status: done (20 Nov 2026)

Built in one session; commits `1d27569` (batch 1), `c0b5735` (batch 2), `7fa5d35` + `5512791` (batch 3), `fb5bb80`
(batch 4). Migrations `20261120120000_launch_feedback_scanning.sql`, `20261120130000_archive_duels.sql` and
`20261120140000_germany_stout_bars.sql` are live; `score-scan` deployed (v15); portal deployed to Railway; join page
live on the public site (`WouterAltepost/splitsy`, `join/index.html`). **1.1.0 (11) uploaded to TestFlight**, not
submitted for review.

Decisions taken in the session:
- 3.1: Wouter chose "design it yourself" (no mock-up): small ruby heart bottom-left for favourites, small gold star
  bottom-right for bars you rated (the pending clock wins that corner); the rating and crown badges are unchanged.
- 3.2: the cause was **the stale map set** (cause 2). No suggestion was pending on live; both rejected suggestions
  (18 and 19 Nov) had their outcome notice seen within seconds, while the pin stayed until the next launch. The map
  now reloads every bar on returning to the foreground (at most once a minute) and right after a map-tip notice.
- 1.4: leaving a crew sets that person's splits meant for it back to all crews (trigger); deleting a crew does the
  same (`on delete set null`). `set_scan_crew` accepts only your own scored splits.
- 2.1: `respond_duel` / `cancel_duel` were left unchanged (they only act on existing rows, which `crew_duels` no longer
  returns, so build 10 can't reach them and can't crash).
- 3.3: 81 bars (53 "yes", 28 "likely"); 15 weak candidates left out (listed in the migration header). Research done
  with web search and fetches only, no paid APIs.

Known issues:
- The library photo date comes from the phone (EXIF): it stops casual cheating, not a determined cheater. Builds before
  1.1.0 send no `source` and count as camera photos.
- `is_live_photo_of_real_glass` may wrongly reject a real photo; watch "Screenshot or photo of a screen" on the
  portal's Numbers page.
- Builds before 1.1.0: their member-scans list still filters at-bar splits (points can include more splits than the list
  shows), and their "Challenge" button shows an error (`duels_retired`) if anyone still taps it.
- The join page tries `splitsy://` once on an iPhone; without the app Safari may show a short "can't open" notice
  before the page stays. Universal links need a custom domain.
- Worth a look in Germany (kept as "likely"): Busker's (Köln) pours Murphy's, not Guinness; Sadie's and John
  Barleycorn (Köln) have no source naming Guinness; O'Reilly's Düsseldorf's guide quote may be about McLaughlins.
  Live data: two "The Harp" pins at Oranienplatz 15, Berlin, look like duplicates (merge in the portal).
