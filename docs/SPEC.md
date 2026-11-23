# Splitsy: Product spec (MVP)

The app is called **Splitsy** (renamed from the working title GSPOT on 2026-11-03). Code, paths, bundle IDs and the Supabase project keep the GSPOT name.

Status: v0.1, written 22 Oct 2026. Values marked **[TUNE]** are deliberate first guesses. They will be re-evaluated after real-world testing, so keep them in config, not scattered through code.

---

## 1. Product principles

1. **Friend groups first.** Private groups, not a global social network.
2. **Quality first.** Each split scores on how well you split the G. Copy never encourages drinking more, faster or more often (App Store guideline 1.4.3 on excessive alcohol). **Decision 15 Nov 2026 (Wouter):** on a crew's leaderboard every counted scan adds its score to the round's points (no cap per night), knowing this rewards more scans; the 20-minute cooldown and 30 attempts per night still apply. Re-check against 1.4.3 before App Store review.
3. **Fair enough between friends.** Anti-cheat is light: server-side scoring, live camera only, location checks, and every scan photo is visible to the group (social verification).
4. **Feels premium.** Native iOS components, a dark stout-inspired theme, smooth spring animations and haptics.

## 2. MVP scope

**In:**
- Onboarding with 18+ confirmation and email OTP login
- Map of stout bars, including an "add a bar" flow
- Scan and score: branded G glass, with automatic fallback to unbranded "No-G" scoring
- Groups with invite codes
- One active competition per group: deadline, free-text prize, live leaderboard
- Events with Going / Can't RSVP, plus local reminders
- Profile with stats, scan history and account deletion
- Group "recent splits" list

**Out (later):**
- Push notifications (Sign in with Apple was added in phase 09)
- Global leaderboards, public social feed, chat (badges, bar crowns and duels were added in feedback round 1, see 4.10; skill levels were removed again in round 4)
- Any real money handling for prizes
- On-device ML scoring
- Universal links

## 3. Navigation

Native `TabView` with four tabs:

1. **Map**
2. **Scan**: a real tab (feedback round 4, 15 Nov 2026): the tab bar's glass stays on Scan and the camera fills the tab, with the shutter above the tab bar. The camera only runs while the tab is selected; each visit starts a fresh scanner, except that a scan still being scored is kept. Opening Scan is instant (feedback round 5): one camera session lives for the app's life and is configured a second after sign-in, the scanner stays mounted (a fresh one is set up off screen just after leaving), the viewfinder shows at once and the feed fades in when it runs, and the camera keeps running for 4 seconds after leaving so a quick return needs no start-up. The tab bar hides while a photo is on screen (review, scoring, result). The scanner's X and the result's Done go back to the tab the user came from.
3. **Groups**
4. **Profile**

The app is **dark mode only** for the MVP.

---

## 4. Features

### 4.1 Onboarding and auth

**Sign in with Apple (phase 09, 16 Nov 2026):** "Continue with Apple" (the native button) sits on the sign-up email screen and on log in. It signs in through Supabase with Apple's identity token and a hashed nonce; a new Apple account then gets the age gate (if not passed on this phone) and profile setup like an email account, with the display name Apple sends prefilled. The one-time authorization code goes to the `apple-token` function, which stores Apple's refresh token server-side so deleting the account revokes it (guideline 5.1.1(v)). A private relay address is never remembered as the log in email.

**Terms of use (phase 09):** the email screen and profile setup say "By continuing you agree to the Terms of Use and Privacy Policy" with links; creating the profile records `terms_version` 1 (`accept_terms`). Accounts that haven't accepted the current version (`Legal.termsVersion`) see a one-time terms screen ("I agree" or Sign out) before the app. A suspended account (`banned_at`) sees only "Your account is suspended" with Email support and Sign out.

**Log in screen (feedback round 4):** "Welcome back" with a pint pouring in over a warm glow, the remembered email in a card ("Log in as …", "Change" swaps it for an email field), "Send my code", and "New to Splitsy? Create an account".
**Signing out:** the screen fills like a pint (a tan surge rising under its cream head), settles dark, says "Cheers. You're signed out. See you next time.", and fades to the log in screen.

**Returning users (12 Nov 2026):** the phone remembers the email of the last account that signed in on it (`LocalStore.lastSignInEmail`, set on every sign-in, kept on sign out, cleared when the account is deleted). When it's there, a signed-out app opens on **"Welcome back"**: the email prefilled, "Log in" sends a code without creating an account (a new email gets "There's no Splitsy account with this email…"), then the code screen. "New to Splitsy? Create an account" goes to the first-time flow below. The welcome screen has "I already have an account" for someone on a new phone. Log in skips the age gate; an account without a profile still gets it in profile setup.

**Flow (first time):**
1. **Welcome**: 1 to 2 short animated pages explaining the game ("Split the G with your crew").
2. **Age gate**: "Are you 18 or older?" with a date-of-birth picker.
   - Under 18: block with a friendly message. No account is created.
   - 18 or older: store only `age_confirmed_at`. **Do not store the date of birth.**
3. **Email login**: enter email, receive a 6-digit code (Supabase email OTP), enter it. Use a code, not a magic link, so no deep-link setup is needed.
4. **Profile setup**:
   - username: unique, 3 to 20 characters, `a-z 0-9 _`, checked live for availability
   - display name
   - profile photo (12 Nov 2026), asked first: "Add a photo" (photo library, square crop, uploaded once the profile exists) or "No photo, use the default" (initials on one of the 8 preset colors, picked at random). Continue needs one of the two. A failed upload doesn't block sign-up; the photo can be added later on the profile page. Edit profile keeps the color picker.
5. **Location primer**: explain why, then request **When In Use** permission. Never request Always.
6. **"Got an invite code?"** step: optional join, can be skipped.

**Other rules:**
- Session persists via the Supabase SDK.
- Returning users skip onboarding.
- The camera permission primer is shown on first scan, not during onboarding.

### 4.2 Map and bars

**Map view:**
- SwiftUI `Map` centered on the user, with a recenter button.
- **Bars load all at once (12 Nov 2026):** the map shows the copy saved on the phone (`BarCache`) the moment it opens, then fetches every bar from the `bars` table in the background (paged, about 120 KB for 1,700 bars) and saves it for the next launch. Zoomed out, every city's cluster is there at once. Until that first full load, the visible region loads through RPC `bars_in_bounds` when the camera settles (debounced; max 500 rows). Bars from newly imported cells arrive through quiet in-view refreshes. When the bar count grows far beyond ~20,000, switch to region-based syncing.
- Pin styles:
  - **Confirmed** ("Serves stout"): someone has scored a scan there, or the bar was checked by hand.
  - **Unconfirmed**: added but not yet verified.
- **Filters** (feedback round 1, reworked 2026-11-12): one labelled **Filters** button at the top of the map opens a filter sheet; the button shows how many filters are on, with a **Clear** pill next to it. Filters: **Top rated** (pin rating 8 or more, from at least 3 ratings) and the bar features **Terrace**, **Football**, **Serves food** and **Live music**. Filters combine (a bar must pass all). With a feature filter on, only bars known to have it are shown (a bar nobody has tagged yet is hidden); the open bar always stays. Changes apply to the map live; the sheet's button reads "Show N bars" (bars in view that pass). When the filters hide every bar in view, a chip offers to clear them.
- **Clustering** (phase 07): pins that would overlap on screen merge into a count bubble when zoomed out; tapping it zooms in to its bars. At street level every bar has its own pin, and the selected bar never joins a cluster. Only bars in and around the view (half a screen extra on each side) become pins, grouped on a grid in one pass (12 Nov 2026: with every bar in memory, drawing and grouping all of Europe made the map stutter).

**Bar detail sheet** (detents medium and large):
- Name, address and status badge
- **Photos** (feedback rounds 1 and 2): a swipeable gallery. First Apple's street-level Look Around view of the bar's front (tap for full screen), then up to 6 **Google Places photos**, which usually show the inside too. Each Google photo is fetched only when its page comes into view and carries the credit Google requires ("Google Maps · author"). The `bar-photos` function keeps the API key server-side and caps paid calls per month (section 8), so it stays inside Google's free allowance; past a cap, or without a key, the gallery shows the street view alone. Below it, "Photos and details in Apple Maps" opens Apple Maps' place card inside the app (the bar is matched to the Apple place with the same name closest to the pin, within 120 m). Google's terms allow storing only the place ID (`bars.google_place_id`), so photos are never stored. "At least one photo inside and one outside" is likely for most bars but can't be guaranteed: Google doesn't label photos as inside or outside.
- **Bar features** (feedback round 1; food and live music added 2026-11-12): "Has a terrace?", "Shows football?", "Serves food?" and "Has live music?" with Yes / No / Not sure. Anyone can answer or correct (RPC `set_bar_feature`); last answer wins. Seeded from OpenStreetMap for imported bars: terrace from `outdoor_seating`, food from `food`/`kitchen` or any `cuisine` tag, live music from `live_music`. OSM has no football data, so that one comes from users.
- "Your crew's best here": the top 3 scans at this bar by people who share a group with you (RPC `bar_crew_highlights`), each with avatar, score and date
- **Plan here**: creates an event with the bar prefilled (pick a group if the user has several)
- **Directions**: opens Apple Maps

**Add a bar** (+ button):
- A search sheet using `MKLocalSearch` (text query plus current region), filtered to nightlife, restaurant and brewery points of interest.
- **Easier suggesting (18 Nov 2026):** the search covers at least ~15 km around the map's middle (a zoomed-in map no longer limits it to a few streets) and also includes cafés (how Apple files many Dutch brown cafés), music venues, hotels, wineries and distilleries; with no match in those it searches any place by that name. Results come in sections: **Tap to suggest** (places not on the map, with a gold +) first, then **Not in the list?** ("Suggest “name” here": the typed name at the user's location, with Apple's street address for that spot, for when you're standing in a bar Apple Maps doesn't know), then **Already on the map** (opens the bar). The empty sheet asks "Know a bar that pours stout?". Same `add_bar` RPC and checks; no backend change.
- The user picks a result and RPC `add_bar` inserts it as a **suggestion** (feedback round 6, 15 Nov 2026; the + button and sheet now say "Suggest a bar"):
  - The bar is created with `pending_review = true`. Only the suggester sees it: a dashed pin with a gold clock, and "Your suggestion · being checked" on its sheet. They can pick it in the scanner. Those splits are stored with `at_bar = false` and count (at_bar set from the stored distance) once it's approved.
  - Claude checks it through the report-check queue (kind `suggestion`, the same $3/month cap). "Serves stout" with high or medium confidence approves it at once; anything else waits for a founder or admin (the founders portal, Bar reports and tips: approve or reject).
  - Approved: public and confirmed. If someone else's suggestion of the same bar was approved first, the splits move to that bar. Rejected: the bar is deleted and its splits become "not at a bar".
  - 5 suggestions a day. Apple Maps' country code is stored on the bar (`bars.country`, else the imported cell's) for the Abroad badge.
- **Map tips** (suggestions and "doesn't serve stout" reports, decided): confirmed tips earn the Scout badges (1, 5, 10) and show as "N bar tips checked out" on the profile; rejected ones are strikes, with an in-app warning ("1 of 3 … repeated false tips can lead to your account being removed"). 3 strikes within 90 days pause suggesting and reporting for 30 days and list the person for the founders (the portal's "People with strikes"). Removing an account stays a manual founder decision. Each outcome is shown once, as an alert when the app opens.
- Dedupe: the server rejects a new bar within 30 m of an existing bar with the same case-insensitive name, and returns the existing bar instead.

**Confirmation:** a bar becomes confirmed automatically on its first scored scan with `at_bar = true`. On 2 Nov 2026 Wouter checked every bar then on the map by hand, and all of them were confirmed (migration `20261102120000_confirm_all_bars.sql`). On 12 Nov 2026 Wouter had every bar on the map confirmed again (1,632 more, migration `20261112150000_confirm_all_bars_again.sql`). Since then, imported bars (any bar with an OSM ref) are confirmed when they're inserted, by trigger `bars_confirm_imported` (migration `20261112170000_confirm_imported_bars.sql`). Bars added with "+ Add a bar" still start unconfirmed until their first scored scan at the bar.

**Where bars come from (phase 08, replacing the per-area import of phase 03b):** users aren't expected to fill the map by hand.
- **Europe only for now** (Wouter, 11 Nov 2026). Elsewhere the map shows only bars users add, and an empty view says "Europe only for now. Add a bar here". "+ Add a bar" works everywhere.
- **Switched off in the app since 12 Nov 2026** (Wouter: enough bars for now, and it added work while moving the map): `MapModel.looksUpNewAreas = false`, so the map no longer calls `request_bar_cells`. The server pipeline still works; cells can be queued by hand (`queue_bar_cells`). Set it to true to turn the lookup back on.
- **On-demand import by map cell.** The world is split into fixed 0.05° × 0.05° cells (about 5.5 × 3.5 km in Western Europe). When the map settles over at most 12 cells, the app calls `request_bar_cells`. Cells nobody has imported are queued and the `import-bars` function fetches each one once from OpenStreetMap (Overpass API): its named pubs, bars and beer gardens, plus the country and town around it. While that runs the map shows "Looking for stout bars here…" and checks again every 4 s for two minutes, then every 15 s for up to 20 minutes; new bars appear as they arrive. A whole city is a dozen or more cells and the server fetches one at a time, so it can take 15 minutes on a busy day. If the map stops checking while the server is still busy, that isn't shown as a failure: the bars are there on the next visit. The next visitor gets them instantly. Cells are imported again after 90 days. Limits: 40 new cells per user and 300 in total per day (Overpass fair use).
- The public Overpass servers are often busy. A failed fetch is retried after 1, 2, 4 and 8 minutes, then once a day. Only a cell that has given up for the day makes the map say "Couldn't look for bars here. Try again".
- **Manual city fill (12 Nov 2026):** Barcelona and Madrid were imported in full, and the stout bars from public lists (The Guinness Map, Schlouk Map, city pub guides) were added by hand with `stout_evidence_url` pointing at the source: 45 bars in Barcelona and 59 in Madrid. Bars found by address only (not in OSM) have `source = 'user'`. **Rotterdam (18 Nov 2026):** 6 more stout bars from The Guinness Map, checked against each bar's menu or press, added confirmed by migration `20261118120000_rotterdam_stout_bars.sql`, and 2 more after scanning every Rotterdam pub website in OSM (`20261118130000_rotterdam_stout_bars_2.sql`): 13 in Rotterdam in total. Draught stout is rare there; leads without evidence (Fahy's in Schiedam, Scotch Inn) need a visit.
- **Free signals first** (no AI): the stout in any OSM tag → `yes`; an Irish pub (name, `cuisine`, `theme=irish`, `pub=irish`) → `likely`; and the **country prior**: every `amenity=pub` in Ireland and the UK → `likely`, except Samuel Smith's pubs (they pour only their own beer) and micropubs (real ale only). Wouter approved the prior on 11 Nov 2026; there is no prior anywhere else.
- **Paid research per cell**, under a **hard monthly cap** (`MONTHLY_RESEARCH_CAP_USD = 10` in `import-bars/config.ts`, switch `PAID_RESEARCH_ENABLED`). Only cells users opened, busiest first, outside Ireland and the UK, with unknown pubs or bars left. One Claude Haiku 5.5 call with up to two web searches gets the area name and a numbered list of its unknown places, and reports which pour the stout on draught (`yes`/`likely` with an evidence link). Reports are matched by list number, or by name among the cell's places; bars that aren't in OpenStreetMap are dropped. About $0.02–0.04 per cell; at most 3 tries per cell. Each call reserves its worst-case cost in `paid_usage` first, so the month's total can't pass the cap.
- Only `yes` and `likely` bars go on the map, as unconfirmed bars with `source = 'osm'`. Scans confirm them as usual. An imported bar's terrace, food and live music are seeded from OSM tags (see Bar features).
- A candidate is linked to an existing bar with the same OSM ref, or a user-added bar with the same name within 30 m. Earlier research saying `no` is kept.
- The brand name appears only in the research prompt and stored evidence, never in the UI.
- Imported bars show "Bar data © OpenStreetMap contributors" (ODbL attribution).

**Favourites (feedback round 4):** the heart on a bar's sheet saves it to your favourites (table `bar_favorites`, private, follows the account). On the map, a heart button under the star opens "Your favourites" (nearest to the middle of the map first; tap shows the bar, swipe removes it) **and turns the Favourites filter on** (feedback round 5; the heart turns ruby). Tapping it again turns the filter off. With no favourites yet it only opens the list. The filter sheet also has a "Favourites" filter under "Top rated".

### 4.3 Scan and score

**Before capture:**
- The scanner gets the current location and calls RPC `nearest_bars(lat, lng, 150, 5)`.
- A top chip shows **"At: <nearest bar>"**. Tapping it opens a picker with:
  - nearby known bars
  - nearby MapKit nightlife places (choosing one adds it as a bar)
  - "Not at a bar"

**Camera:**
- Back camera, full screen.
- Overlay (alignment guide, reworked 2026-11-12 and 2026-11-20), so every photo is taken the same way: a dashed tulip-glass outline to fill (sets the distance); a **target box** (four gold corner brackets, labelled "Put the G here") where the glass's G must sit, about 40% down from the rim (sets the camera height; phase 11 replaced the two gold ticks, which testers missed, and they scored badly because the G wasn't lined up); and a bubble level in the hint pill, from the motion sensor (CoreMotion device motion, no permission prompt). Within about 4° of upright the level, the outline and the box turn green, a light haptic plays and the hint changes from "Hold your phone upright" to "Good. Put the G in the box". The shutter always works; the level only guides. No letter is drawn: never the brand's logo artwork or anything that imitates it, only neutral brackets and words. Without a motion sensor (Simulator) the level is hidden.
- **One-time tip** (phase 11): before the first scan on a device, a card "Line up your pint" with a small outline-and-box drawing and three steps (fill the outline; put the G printed on your glass in the box; hold the phone upright, the box turns green). "Got it" closes it for good.
- Shutter button, then a preview with **Use** / **Retake**.

**Glass type:** detected automatically by the server.
- If a G is visible, the scan is scored in **branded** mode.
- If no G is visible but the whole glass is, it is scored in **unbranded** mode and shown with a **"No-G"** badge.
- No manual toggle.

**Upload:**
- Resize so the long edge is at most 2576 px and the photo at most 3.6 megapixels (the most the scoring model reads at full detail; changed from 1568 px in feedback round 1, because the G is often only a few percent of the photo's height).
- JPEG quality 0.8, upright orientation.
- Upload to Storage at `scans/{user_id}/{client_scan_id}.jpg`.
- Then call the `score-scan` edge function.

**Analysing state:**
- The photo dims.
- A border frames the pint (found on-device, purely cosmetic), and a horizontal scan line sweeps up and down inside it.
- Rotating copy: "Letting it settle…", "Finding the G…", "Measuring the line…"

**Result reveal** (details in DESIGN.md):
1. Lines draw onto the photo: the target split line (gold, dashed) and the measured line (cream).
2. The score counts up.
3. The tier badge springs in, with a haptic.
4. A message explains the result, for example:
   - "Overshot: the line is 18% of a G below the split"
   - "Not there yet: the line sits above the split"

**Rejections** show a friendly reason with **Retake**. Possible reasons:
- a screenshot, a photo of a screen or of a printed photo ("That's a photo of a photo", phase 11)
- a library photo taken more than 12 hours ago, or without a date ("That photo is too old", phase 11)
- not a stout
- G not found and glass not fully in frame
- line not visible
- too blurry or dark
- low confidence

**Cooldown:** shown as a countdown on the shutter button ("Next scan in 12:40").

**Not at a bar:** the scan is still scored and saved, with `at_bar = false`. Since 20 Nov 2026 (phase 11, Wouter) it **counts for crew round points** like any scored split, but not for bar crowns or the bar badges (a crown belongs to a bar). The UI says so before upload: "Not at a bar: this split counts for rounds, not for bar crowns".

**Counts for** (phase 11, Barend): on the result screen, when the person is in two or more crews, a compact "Counts for: All my crews ▾" menu lists their crews. Picking one stores it on the split (`scans.counts_for_group`, via `set_scan_crew`): the split then counts only for that crew, for round points and that crew's bar crowns. "All my crews" (the default) counts for every crew, as before. It can be changed later from the scan detail's ⋯ menu. Leaving that crew (or the crew being deleted) sets the split back to all crews. Founders can change it in the portal (split → Edit).

**Photo library:** A library button next to the shutter (every build since 12 Nov 2026, Wouter's call): pick a photo of your pint instead of taking one. It's scored like a camera photo; a poor photo simply scores lower, and the at-the-bar check uses the phone's location at upload, as for camera scans. **Since phase 11** (Harm used a split from the internet): only a photo taken in the last 12 hours. The app reads the capture date from the photo file (EXIF `DateTimeOriginal`, with its time-zone offset when present) and refuses a photo without a date or older than 12 hours on the phone ("Use a photo taken in the last 12 hours"), without uploading it; it sends `source: "library"` and `taken_at` with the scan, and `score-scan` checks the same rule again (reject reason `old_photo`, no model call). The date comes from the phone, so this stops casual cheating, not a determined cheater. For camera and library photos alike, the model reports whether the photo is a live photo of a real glass; a screenshot, a photo of a screen or of a printed photo is rejected as `not_a_real_photo`.

**DEBUG builds only:**
- A "Show measurements" toggle that draws every returned coordinate on the photo and shows the raw JSON.

### 4.4 Groups

**Basics:**
- Create a group: name (max 30 characters) and an emoji. The owner can add a **crew photo** later (feedback round 2; photo library, any build).
- The creator becomes the owner.
- The invite code is 6 characters, uppercase, from `ABCDEFGHJKMNPQRSTUVWXYZ23456789`. Confusing characters are excluded.
- Join by code: RPC `join_group_by_code`.
- Max 20 members per group in the MVP.

**Invite:**
- The share sheet shares the text "Join my crew on Splitsy: https://wouteraltepost.github.io/splitsy/join/?code=XK7P2Q (code XK7P2Q)" (phase 11, Barend: the old `splitsy://` link wasn't tappable in WhatsApp and did nothing without the app). The join page (public site repo `WouterAltepost/splitsy`, `join/index.html`) shows the code with a copy button, tries `splitsy://join/XK7P2Q` once on an iPhone, and has **Open in Splitsy** and **Get Splitsy on the App Store** buttons plus "Crews → Join with code" steps. Universal links aren't possible on a github.io project site (the association file must sit at the domain root); a custom domain later would let the link open the app directly. `splitsy://join/...` and old `gspot://join/...` links keep working.
- The custom URL scheme is handled with `onOpenURL`, which opens a join confirmation sheet. If the user isn't logged in yet, finish onboarding first, then show the join sheet.

**Permissions:**
- Members can leave.
- The owner can remove members and regenerate the invite code.
- If the owner leaves, ownership passes to the longest-standing member. If nobody is left, the group is deleted.

**Group detail screen** (simplified in feedback round 2), top to bottom:
1. The crew photo across the top, fading into the page, with the crew name and member avatars on it. Without a photo, the emoji on a soft glow; the owner sees "Add a crew photo".
2. (Until 20 Nov 2026: a duel challenge banner. Duels are archived, see 4.10.)
3. **Leaderboard** of the running round: rank, avatar, name and "N splits · best X" on the left, points (the round score, section 5.5) on the right. The header shows the time left (or "Ongoing, no end date") and the prize, and opens the full leaderboard with podium and rules.

For the owner, after a custom round ended, a card above the leaderboard: "Your custom round is over … Set new dates, or keep it going" with **Set new dates** (opens the settings on Custom) and **Keep ongoing**.
4. Splits this round (feedback round 7, 23 Nov 2026; "Recent splits" before): up to 30 scored splits that count for this crew in the running round, newest first, only those made after each member joined. Each has a photo thumbnail, avatar, score, bar and relative time. Tapping one opens the scan detail with overlay.

In the top bar: a calendar button opens the crew's **plans** (upcoming, past, "Plan a night"), and an **i** button opens the **crew info** sheet: invite code (copy, share link, new code), prize and rounds (owner edits), crew photo (owner), members (owner can remove), past rounds with their winners, and Leave crew.

**Groups tab:** a list of your groups with their running round and its countdown. Plus buttons for "Create group" and "Join with code".

**New crew** (feedback round 4): crew photo first (shown as it will sit on the crew page; uploaded right after the crew is created, and a failed upload doesn't undo the crew), then name, emoji, prize and round length.

### 4.5 Crew rounds and leaderboard

Changed in feedback round 1 (2026-11-03): **a crew is the competition.** Nobody starts a competition; every crew always has one live leaderboard, played in back-to-back rounds.

**Rules:**
- Creating a crew starts round 1 straight away.
- When a round ends, its winner is crowned and the next round starts where it ended. The server starts due rounds on demand (when anyone opens the crew list or the crew), so no scheduled job is needed. A period in which nobody in the crew made a counted scan is skipped.
- Crew settings, **changed only by the owner**: the prize (optional, max 140 characters; without one the card says "Bragging rights") and the round length: 1 week, 2 weeks, 1 month (default), **Custom** or **Ongoing** (feedback round 4). A new prize also shows on the running round.
  - **1 week / 2 weeks / 1 month:** back-to-back rounds; a new length applies from the next round. Switching from Ongoing ends the ongoing leaderboard now (its leader is crowned) and starts the first round straight away.
  - **Custom:** the owner picks a first and last day (whole days in the phone's time zone, at most 366 days, the end in the future). The round starts on the first day, or now if that has passed; a running round of another kind stops where the custom round starts, and its leader is crowned. Moving the dates of a running custom round only moves its end. When a custom round ends, its winner is crowned, the crew switches to Ongoing, and the owner is asked (in-app card plus a local notification at the end time on the owner's phone) to set new dates or keep it ongoing. Doing nothing keeps it ongoing.
  - **Ongoing:** one leaderboard without an end (`ends_at` far in the future, `round_kind = 'ongoing'`), nobody crowned until the owner picks a timed length or dates. Switching to Ongoing applies when the running round ends.
- Rounds can't be edited or deleted by anyone. Deleting an account doesn't remove the running round.

**Leaderboard scoring** (see section 5.5; since 15 Nov 2026): each member's **points** are the sum of the scores of every counted scan in the round. Since 20 Nov 2026 every scored split counts, at a bar or not, unless it was set to count for another crew. Rows show the points and "N splits · best X". `top_n` and `min_nights` are still filled for older builds but no longer used.

**UI:**
- Podium for the top 3 (animated in), then a list.
- Your own row is highlighted.
- A countdown to `ends_at`.
- The prize is shown on the card.
- Live updates through Realtime on scans by group members: refetch standings, and animate rank changes.
- Tapping a member shows the scans that counted for them in this round.

**End:**
- After `ends_at`, the round is "ended" (computed from time; no cron needed) and the next one starts.
- The first time each user opens it after the end, show a winner celebration (crown, confetti-style foam burst, haptic). Remember "seen" locally.
- Ended rounds appear under Past rounds with the winner and the prize.

### 4.6 Events

**Create (inside a group):**
- title (optional, default "Pints")
- bar (optional, picked from known bars) **or** free-text location
- date and time
- note (optional, max 200 characters)

**RSVP:**
- Going / Can't.
- The creator is automatically Going.
- The card shows "4 going · 1 can't · 3 no reply" with avatars.

**Lists:**
- Upcoming events, sorted by time, appear on the group screen.
- Past events are collapsed.

**Editing:** the creator can edit or cancel. Cancelled events show as cancelled and do not trigger reminders.

**Reminders:** when the user taps Going, schedule a **local notification** 1 hour before start. Remove it on Can't, cancel or delete.

**Live:** RSVP changes update live via Realtime while the group screen is open.

### 4.7 Profile

**Header:** avatar, display name and @username. Tap the avatar to add, change or remove a **profile photo** (feedback round 2; photo library, cropped square). Avatars show the photo everywhere, with initials as the fallback. Under the name: **Followers** and **Following** counts (feedback round 5), which open the lists, and a gold "N follow requests" chip when people are waiting. The Profile tab shows the same number as a badge. A person-plus button (top left) opens **Find people**.

**Following (feedback round 5, 15 Nov 2026):** Instagram-style with requests.
- **Find people** searches every Splitsy user by username (prefix) or name (anywhere), from 2 characters, 25 results. People you blocked, or who blocked you, never show up.
- **Follow** sends a request; their profile shows "Requested" until they accept. Tapping Requested takes it back; tapping Following unfollows (with a confirmation).
- **Requests** (from the profile chip): Accept or decline. Accepting lets them see your splits, stats, charts, bars and badges; it doesn't make you follow them (their page offers "Follow back").
- **Someone's profile** (from search, a list, or a crew member's page → Profile): avatar, name, "Follows you", counts, the follow button, and once you may see it (you follow them and they accepted, or you share a crew) the same stats, charts, bars, badges and split grid as your own profile, worded for them ("Sam's last 20 splits"). Otherwise a locked card. Lists of someone's followers and following are only for people who may see their profile.
- The ⋯ menu: **Remove follower**, **Report** (spam, offensive, impersonation, something else; stored for the founders) and **Block** (both follows end, they can't find or follow you, they aren't told). Since phase 09 a block also reaches into crews you share: neither of you sees the other's splits or photos, you don't see their plans, RSVPs or duels, they show as "Blocked player" without a photo (leaderboard rows keep their rank but can't be opened), and neither can challenge the other to a duel. You can still leave the crew.
- No push notifications yet: requests show as the chip and the tab badge.

**Stats** (feedback round 2; since round 6 the "Bars split at" tile opens a panel with a pan-and-zoom map of those bars, fitted to all of them, and the list):
- average over **all** scored splits
- personal best
- number of perfect splits
- number of bars split at

**Charts**: a line chart of your splits (feedback round 4, replacing "Your last 10 splits"): scores 0–100 split by split, oldest left, your average dashed, dots while 20 or fewer are shown (gold for a perfect split). Up to 20 splits it shows them all; past 20 a toggle picks Last 10 / Last 20 (default) / Last 50 (past 50 splits) / All. One sentence compares the average of your last 5 with the 5 before ("Getting better: up N", "Steady" within 3 points, "A bit off: down N"), shown from 6 splits. And "How your splits land" (share per tier).

**Your bars:** every bar where you split a G at the bar, on a small map and as a list with your best score there, the number of splits and whether you hold the crown.

Do not show or celebrate pint counts beyond "splits scored"; nothing ranks or rewards the number of splits.

**History:** a grid of your scans with score badges. Tapping one opens the scan detail.

**Settings:**
- Edit profile
- Sign out
- **Delete account**: required for the App Store. It calls the `delete-account` function, with a confirmation step.
- About and "Enjoy responsibly" text
- **Blocked people** (phase 09): everyone you blocked, with Unblock
- **Help and legal**: Help and support, Privacy Policy, Terms of Use (the public pages, `Legal`)
- **Reports** (founders and admins, `profiles.is_admin`, which follows the portal's roles since phase 10): the moderation queue (4.7b)
- DEBUG section

### 4.7b Reporting content and moderation (phase 09, guideline 1.2)

- **Report** a split (scan detail ⋯), a profile photo (profile ⋯), a crew (crew info, not for its owner) or a plan (plan ⋯, not for its creator): a reason (spam, offensive, impersonation for people and photos, something else) and an optional note. The item is hidden for the reporter at once: reported splits and plans by the server, reported profile and crew photos on the phone (the initials or emoji show instead; a new photo shows again). People are still reported from their profile (`report_user`). 20 reports a day, people and content together.
- **Word filter:** usernames, display names, crew names, prizes and plan text are checked against a short Dutch and English list (`blocked_words`, `text_is_inappropriate`): "Let's keep it friendly. Try other words."
- **Founders and admins** (`profiles.is_admin`; since phase 10 given on the portal's Team page) see Settings > Reports, and the same queue in the founders portal (section 11): each open report with who reported whom, the reason and note, the reported photo or text, and how often that person was reported. **Dismiss**, **Remove** (deletes the split and its photo, clears the photo, renames the crew to "Crew" and clears its prize, or clears the plan's text; for a person: name "Splitsy player", a neutral username, no photo), **Warn**, or **Ban** (asks first; the account leaves its crews, loses its follows, is banned in Auth and sees the suspended screen). One decision closes every open report about the same thing. Since phase 10 the portal can also suspend for 1, 7 or 30 days: the screen then says "Suspended until …" (build 11), the account keeps its crews and follows, and the suspension lifts itself.
- The owner of removed content gets a notice ("Something you posted was removed…"), a warned user a warning; each shows once when the app opens.
- **Every new report emails a founder** (`notify-report`, Gmail SMTP); Apple expects action within 24 hours.

### 4.7a Reporting a bar (feedback round 5)

Two ways in on the bar sheet (made easier to find on 18 Nov 2026, so users weed out wrong pins and founders only confirm or deny): a **"No stout?"** pill next to the status badge, visible as soon as the sheet opens, and a **"No stout on tap here?"** card at the end of the sheet with a "Report no stout" button. After reporting, both show "Reported" / "Thanks, we'll check it". Either asks for confirmation with an optional note ("What did you see?") and says what follows: only report what you've seen yourself; the bar is checked, and if it doesn't pour stout it comes off the map along with the splits scanned there; tips that check out count toward the Scout badge. One open report per person per bar, 10 reports a day.

Behind it: Claude (Haiku 5.5, up to 3 web searches, its own hard cap of **$3 a month**) checks each reported bar once and stores a verdict (serves stout / no stout / unclear, confidence, evidence link, note). A founder or admin then decides in the founders portal (Bar reports and tips: keep or remove; since phase 10, replacing `supabase/scripts/bar_reports.ts`). Nothing is removed automatically. Removing deletes the bar, every scan at it (rows and photos), its ratings and favourites; plans keep their time and lose the bar; the bar's import candidate becomes "no", so a later import doesn't bring it back. Keeping closes the reports, and a "serves stout" check marks the bar as confirmed pouring.

### 4.8 Scan detail (shared component)

- Photo with overlay lines
- Score, tier and direction message
- Bar and time
- "No-G" badge where it applies
- "Not at a bar: counts for rounds, not for bar crowns" note where it applies (phase 11; before: "Didn't count for competitions")
- For your own scored split: "Counts for: <crew>" (with 2+ crews or a crew chosen) and the ⋯ menu's **Counts for** picker (phase 11)

### 4.9 Pour ratings (phase 03b)

Users rate how good the pint is at a bar, IMDb-style. This is about the quality of the pour, never about drinking more.
- Any signed-in user can rate any bar from 1 to 10. One rating per person per bar; it can be changed or removed.
- The bar sheet shows the average (one decimal) and the number of ratings, plus your own rating and a picker ("How's the pint here?").
- Map pins show the average once a bar has at least 3 ratings.
- **Best pours nearby** (a map control) lists rated bars within 3 km of the map centre, ranked by a weighted rating `(v / (v + m)) · R + (m / (v + m)) · C` with `m = 3` and a fixed prior `C = 6`, so one 10 can't outrank three 9s.

---

### 4.5a Splitsy leaderboard (feedback round 7, 23 Nov 2026)

One leaderboard for everyone on Splitsy, on top of the Crews tab ("Splitsy leaderboard · November · You're #12"),
opening a podium and list (This month / Last month). **Points** (Wouter's choice): the sum of the scores of every
scored split in the calendar month (Amsterdam time), at a bar or not, for any crew. Ties: the higher best split, then
who reached their total first. Shows the top 100 plus your own row. Left out: suspended accounts and people who
switched "Show me on the Splitsy leaderboard" off in Settings (on by default, `profiles.on_global_leaderboard`);
blocks hide people both ways, and ranks keep their gaps. Tapping someone opens their profile (the usual privacy
rules). Copy talks about the quality of a split, never about scanning more. The portal's Numbers page shows the same
top 100.

### 4.10 Game: skill levels, badges, bar crowns, duels (feedback round 1; duels archived 20 Nov 2026)

Everything rewards the **quality** of a split, never the number of pints, and the server decides every level, badge, crown and winner (`docs/API.md`).

**Skill level:** removed from the app in feedback round 4 (15 Nov 2026). `profile_stats.skill_level` is still returned for older builds.

**Badges** (profile), computed from scans on read:

| Badge | Earned by |
|---|---|
| Clean split | a split of 85 or more |
| Perfect split | a perfect 100 |
| Hat-trick | three splits of 85 or more in a row |
| Five bars | a split of 65 or more at five different bars |
| Crowned | holding at least one bar crown in one of your crews right now (can be lost) |
| Abroad | a split at a bar in a second country (feedback round 6) |
| St. Patrick's | a split on 17 March, local time |
| Sunday Session | a split on a Sunday, local time, any hour |
| Explorer | splits at 10 different bars |
| Clean 25 / 50 / 100 | 25, 50 and 100 splits of 85 or more |
| Round Winner / Dynasty | win 1 and 3 crew rounds (most points among the crew's members, by the round rules of 5.5; not the open-ended leaderboard) |
| Scout / Pathfinder / Cartographer | 1, 5 and 10 bar tips (suggestions or reports) that checked out |

Feedback round 6 dropped badges that reward drinking more (several bars in one evening, Sunday 9–12, plain pint counts, points totals in a round): Wouter chose the quality-safe set, for the house rule and App Store guideline 1.4.3.

A newly earned badge gets an unlock sheet (medal, foam burst, success haptic) once per device.

**Bar crowns (per crew since 15 Nov 2026):** each crew has its own crowns. Within a crew, a bar's crown goes to the best scored split at that bar (at the bar; splits away from a bar never count for crowns, also after phase 11) by a current member, among splits that count for that crew (`counts_for_group` null or that crew); on a tie the earliest keeps it. Splits by people outside the crew don't count, so a crown stays winnable however many users the app has. A crew needs at least two members to play for crowns. In several crews, the same bar can have a different holder per crew: the map pin and the bar sheet show your own crown if you hold it in any of your crews, otherwise the best crew mate's (pin in their colour, sheet by name). Without one: "No crown in your crews yet". "Crowned" and "Your bars" mean holding the crown in at least one of your crews. Leaving a crew drops you from its crowns.

**Duels: Archived 20 Nov 2026** (phase 11, Wouter). Gone from the app (1.1.0) and the portal; the `duels` table and its data stay. `create_duel` refuses new duels (`duels_retired`) and `crew_duels` returns no rows, so builds 1.0.0 and older show an empty list instead of an error. How they worked: (crew page) any member challenges another for 24 hours or 7 days. The opponent accepts (the clock starts then) or declines; an unanswered challenge lapses after a day, and the challenger can take it back. One open duel per pair per crew. The best single scored split at a bar inside the window wins; a tie, or nobody scoring, is a draw. The crew page lists open, running and recent (14 days) duels with both best scores.

## 5. Scoring

### 5.1 The definition being scored

**Target line:** the vertical middle of the G on the glass.
`TARGET_WITHIN_G = 0.5` **[TUNE]**: 0.5 means exactly the middle. 0 would be the top of the G, 1 the bottom.

**Measured line:** the boundary where the dark stout meets the cream head.

### 5.2 Measurement (Claude vision)

The edge function sends the image and forces the model to call one tool. The tool description should say **"measure only, do not judge"**. All coordinates are normalized `0..1` from the **top** of the image.

```json
{
  "name": "report_measurements",
  "input_schema": {
    "type": "object",
    "properties": {
      "is_live_photo_of_real_glass": { "type": "boolean", "description": "False for a screenshot, a photo of a screen or of a printed photo (phase 11)" },
      "is_stout_pint":       { "type": "boolean" },
      "glass_fully_visible": { "type": "boolean" },
      "g_logo_visible":      { "type": "boolean" },
      "g_top_y":             { "type": ["number", "null"], "description": "Top edge of the G letter" },
      "g_bottom_y":          { "type": ["number", "null"], "description": "Bottom edge of the G letter" },
      "glass_rim_y":         { "type": ["number", "null"], "description": "Top rim of the glass" },
      "glass_base_y":        { "type": ["number", "null"], "description": "Bottom of the liquid / inside base of the glass" },
      "boundary_y":          { "type": ["number", "null"], "description": "Line where dark stout meets the cream head, measured where that line crosses the G (or the glass's vertical midline without a G)" },
      "confidence":          { "type": "number", "minimum": 0, "maximum": 1 },
      "issues": {
        "type": "array",
        "items": { "enum": ["blurry", "too_dark", "glass_cut_off", "multiple_glasses", "not_stout", "boundary_unclear", "extreme_angle"] }
      }
    },
    "required": ["is_live_photo_of_real_glass", "is_stout_pint", "glass_fully_visible", "g_logo_visible", "g_top_y", "g_bottom_y",
                 "glass_rim_y", "glass_base_y", "boundary_y", "confidence", "issues"]
  }
}
```

**API call:**
- Use `tool_choice: { "type": "tool", "name": "report_measurements" }`.
- The model comes from env var `SCORING_MODEL`, default `claude-sonnet-5-5`.
- `ANTHROPIC_API_KEY` is set as a Supabase secret.

**System prompt:** write a precise one. It should explain what each line is, and that the photo is of a pint glass of stout, possibly with a large letter G printed on it. Ask for `null` rather than guessing. **Feedback round 1 (2026-11-03):** the model reports pixel rows (`*_px`, with the image size in the user message), which the function converts to the 0..1 `*_y` fractions above, and the stout/cream line is measured **where it crosses the G** (at the G's horizontal middle), because seen from slightly above the line curves and players judge the split at the G. Without a G, at the glass's vertical midline.

### 5.3 Validation and rejection

Reject the scan (status `rejected`, with a reason) when any of these holds:

| Reason | Condition |
|---|---|
| `old_photo` | phase 11, checked before the model call: a library photo (`source = library`) without `taken_at`, taken more than 12 hours ago, or more than 10 minutes in the future (`MAX_LIBRARY_PHOTO_AGE_HOURS`) |
| `not_a_real_photo` | phase 11: `is_live_photo_of_real_glass` is false (camera and library photos alike) |
| `not_a_stout` | `is_stout_pint` is false |
| `low_confidence` | `confidence < MIN_CONFIDENCE` (0.5 **[TUNE]**) |
| `line_not_visible` | `boundary_y` is null |
| `g_not_found` | no usable G (`g_logo_visible` false, or G values null), and also `glass_fully_visible` false or rim/base null |
| `bad_measurements` | sanity checks fail: values outside 0..1, `g_top_y >= g_bottom_y`, or `glass_rim_y >= glass_base_y` |

**Mode:**
- `branded` if a usable G exists.
- Otherwise `unbranded`.

### 5.4 Score formula

**Branded:**
```
g_h      = g_bottom_y - g_top_y
target_y = g_top_y + TARGET_WITHIN_G * g_h
r        = (boundary_y - target_y) / g_h      // > 0: line below target (overshot); < 0: above (not there yet)
```

**Unbranded** (a virtual G placed at the typical position on a branded glass):
```
glass_h  = glass_base_y - glass_rim_y
target_y = glass_rim_y + UNBRANDED_TARGET_FROM_RIM * glass_h   // 0.40 [TUNE]
g_h      = UNBRANDED_VIRTUAL_G_RATIO * glass_h                 // 0.15 [TUNE]
r        = (boundary_y - target_y) / g_h
```

**Score:**
```
PERFECT_TOL = 0.06   [TUNE]
ZERO_AT     = 1.5    [TUNE]   (was 0.75; raised 2026-10-23 after the first real photos)
a = |r|
if a <= PERFECT_TOL:  score = 100
else:                 score = clamp(round(99 * (1 - (a - PERFECT_TOL) / (ZERO_AT - PERFECT_TOL))), 0, 99)
direction = a <= PERFECT_TOL ? "on" : (r < 0 ? "above" : "below")
```

**Tiers [TUNE]:**

| Score | Tier | Label |
|---|---|---|
| 100 | `perfect` | "Perfect split" |
| 85 to 99 | `excellent` | "So close" |
| 65 to 84 | `good` | "Solid" |
| 40 to 64 | `decent` | "Not bad" |
| 0 to 39 | `miss` | "Missed the G" |

**User-facing offset:** shown as a percentage of a G's height. Example: `r = 0.18` gives "18% of a G below the split".

**Calibrating the unbranded constants:** for branded scans the model also returns rim and base. After 20 or more branded scans, compute the medians of these two values and update the config:
- `(target_y - glass_rim_y) / glass_h`
- `g_h / glass_h`

Add this query as `supabase/sql/calibrate_unbranded.sql`.

**Known risk:** a vision model's localization is approximate, not pixel-exact. Phase 04 includes the debug overlay so accuracy can be judged on real photos. If measurements turn out noisy, the fallback plan, in order:
1. A two-pass approach: locate the glass, crop it, then measure on the crop.
2. A different model.
3. Later: an on-device model trained on the stored scans and measurements.

### 5.5 What counts for competitions

**Counted scans:** `status = 'scored'`, `counts_for_group` is null or this crew (phase 11), and made after the member joined the crew (`created_at >= group_members.joined_at`, feedback round 7, 23 Nov 2026: someone joining mid-round doesn't bring earlier splits). Since 20 Nov 2026 (Wouter) a split away from a bar counts too; until then also `at_bar = true`. Bar crowns and the bar badges (Five bars, Explorer, Abroad) still need `at_bar = true`.

**Night key:** a "night" runs from 06:00 to 05:59 the next day, in the user's device time zone. The app sends its IANA time zone with each scan, and the server computes `night_key = date(local_time - 6h)`.

**Nightly best:** for each user and night, the highest counted score.

**Standing**, for a competition window `[starts_at, ends_at)`:
- `nights_counted`: number of nights with at least one counted scan (not shown since 15 Nov 2026)
- `points` (15 Nov 2026, Wouter's decision): the sum of the scores of **every** counted scan in the window. Two scans of 45 and 92 give 137. (12–15 Nov 2026 it was the sum of the top `top_n` nightly bests.)
- `average`: the average of all counted scores (kept for older builds, not shown)
- `qualified`: has at least one counted scan (kept for older builds, not ranked on)
- `perfect_count`: counted scans with a score of 100 in the window
- `best_score`

**Ranking order:**
1. `points` descending (members without a counted night last)
2. `perfect_count` descending
3. `best_score` descending
4. Equal on everything: shared rank

**Known trade-off:** more scans mean more points. Bounded only by the 20-minute cooldown and 30 attempts per night (section 5.6). Flagged as an App Store 1.4.3 risk; re-check before review.

### 5.5a Global monthly scan cap (phase 09)

Scoring costs about $0.03–0.05 per scan. A monthly cap of $50 (Wouter, 16 Nov 2026) caps the month's total for all users together. Since phase 10 it lives in `spend_caps` (kind `scan`) and founders change it in the portal; `MONTHLY_SCAN_CAP_USD` in `score-scan/config.ts` is the fallback: each scan reserves `SCAN_RESERVE_USD` in `paid_usage` (kind `scan`) before the model call and settles to the real cost from the API's token usage afterwards (list prices in `MODEL_PRICES`). At the cap no model call is made and nothing is stored, so the attempt doesn't count; the scanner swaps the shutter for "Scoring is paused · Back on 1 December. Splits made before then still count." (preflight `scoring_paused_until`, or a 503 `scoring_paused`).

### 5.6 Rate limits and anti-cheat [TUNE]

| Rule | Value |
|---|---|
| Cooldown between **scored** scans per user (rejected and failed scans don't trigger it) | 20 minutes |
| Max scan attempts per user per night, including rejected | 30 (caps API cost too) |
| `at_bar` true when the device is within this distance of the chosen bar | 150 m (GPS indoors is inaccurate) |

Other measures:
- Live camera only in release builds.
- All counted scan photos are visible to the user's groups.
- Group rule, stated in onboarding (the last step, "House rules") and in About: **"One scan per pint."**

---

## 6. Data model

Postgres in Supabase. Claude Code writes these as migrations; the definitions below are guidance. Every table has `created_at timestamptz default now()` unless noted.

```
profiles
  id                uuid pk references auth.users on delete cascade
  username          text unique not null  (check: ^[a-z0-9_]{3,20}$)
  display_name      text not null
  avatar_color      text not null
  age_confirmed_at  timestamptz not null

bars
  id            uuid pk default gen_random_uuid()
  name          text not null
  address       text
  lat           double precision not null
  lng           double precision not null
  status        text not null default 'unconfirmed'  (check in 'unconfirmed','confirmed')
  confirmed_at  timestamptz
  created_by    uuid references profiles on delete set null
  source              text not null default 'user'  (check in 'user','osm')       -- phase 03b
  osm_ref             text unique                    (e.g. 'node/123')
  stout_confidence    text  (check in 'yes','likely')
  stout_evidence_url  text
  rating_count        int not null default 0
  rating_avg          numeric(3,1)

bar_candidates   (phase 03b; internal, no client access)
  osm_ref pk, area, cell (phase 08), name, address, lat, lng, tags jsonb,
  status (pending|researching|yes|likely|no|unknown|error), attempts, claimed_at, researched_at,
  evidence_url, evidence_note, model, usage jsonb, error, bar_id

bar_cells   (phase 08; internal, no client access)
  id pk ("<lat_index>:<lng_index>" of a 0.05° grid), min_lat, min_lng, max_lat, max_lng,
  status (queued|importing|done|failed|out_of_region), attempts, next_attempt_at, imported_at,
  country, label, candidate_count, bar_count, last_error,
  research_status (none|researching|done|skipped), research_attempts, researched_at, research_note, created_by

bar_cell_requests   (phase 08; internal)  cell_id, user_id, first_requested_at, last_requested_at
paid_usage          (phase 08; internal)  month, kind ('cell_research'), calls, cost_usd: hard monthly caps

bar_ratings   (phase 03b)
  bar_id   uuid references bars on delete cascade
  user_id  uuid references profiles on delete cascade
  rating   int not null  (check 1..10)
  updated_at timestamptz default now()
  primary key (bar_id, user_id)

scans
  id                 uuid pk
  client_scan_id     uuid unique not null      (idempotency)
  user_id            uuid not null references profiles on delete cascade
  bar_id             uuid references bars on delete set null
  photo_path         text not null
  lat, lng           double precision
  distance_to_bar_m  double precision
  at_bar             boolean not null default false
  timezone           text not null
  night_key          date not null
  status             text not null  (check in 'scored','rejected','failed')
  reject_reason      text
  mode               text  (check in 'branded','unbranded')
  measurements       jsonb             (raw tool output)
  offset_ratio       double precision  (r)
  direction          text  (check in 'on','above','below')
  score              int   (check 0..100)
  tier               text
  model              text
  index on (user_id, night_key), (bar_id), (created_at)

groups
  id           uuid pk
  name         text not null
  emoji        text not null
  invite_code  text unique not null
  created_by   uuid references profiles on delete set null

group_members
  group_id   uuid references groups on delete cascade
  user_id    uuid references profiles on delete cascade
  role       text not null default 'member'  (check in 'owner','member')
  joined_at  timestamptz default now()
  primary key (group_id, user_id)

competitions
  id          uuid pk
  group_id    uuid not null references groups on delete cascade
  title       text not null
  prize_text  text not null  (max 140)
  starts_at   timestamptz not null
  ends_at     timestamptz not null  (check ends_at > starts_at)
  top_n       int not null default 5   (check 1..10)
  min_nights  int not null default 3   (check 1..top_n)
  created_by  uuid references profiles on delete set null
  -- no overlapping competitions per group: enforce in create_competition RPC
  -- (or an exclusion constraint with btree_gist)

events
  id             uuid pk
  group_id       uuid not null references groups on delete cascade
  created_by     uuid references profiles on delete set null
  title          text not null default 'Pints'
  bar_id         uuid references bars on delete set null
  location_text  text
  starts_at      timestamptz not null
  note           text  (max 200)
  cancelled_at   timestamptz

event_rsvps
  event_id    uuid references events on delete cascade
  user_id     uuid references profiles on delete cascade
  status      text not null  (check in 'going','declined')
  updated_at  timestamptz default now()
  primary key (event_id, user_id)
```

**Phase 10 additions** (migrations `20261117120000_founders_portal.sql` to `20261117180000_portal_numbers.sql`): `staff_roles`, `admin_audit_log`, `spend_caps`, `bar_uploads`; `profiles.banned_until`; `scans.original_score/score_adjusted_at/score_adjusted_by/score_adjust_reason`; `bars.opening_hours/google_photos_hidden/google_photo_cover`. Details in `docs/API.md`, "Founders portal".

**Phase 11 additions** (migrations `20261120120000_launch_feedback_scanning.sql`, `20261120130000_archive_duels.sql`): `scans.counts_for_group` (uuid, null = all my crews; `set_scan_crew`), `scans.photo_source` ('camera'|'library') and `scans.photo_taken_at`; round counting without `at_bar`; duels archived. Details in `docs/API.md`.

**Phase 09 additions** (migrations `20261116120000_app_store_launch.sql`, `20261116130000_hide_reported_plans.sql`): `profiles.is_admin`, `banned_at`, `terms_accepted_at`, `terms_version`; `content_reports`, `content_hides`, `user_notices`, `blocked_words`, `apple_tokens`; `user_reports.resolution/handled_at/handled_by`; `paid_usage.kind` adds `scan`. Details in `docs/API.md` section 3a.

**Helper function:** `shares_group(a uuid, b uuid) returns boolean`, security definer. True if users `a` and `b` are both members of at least one common group.

**RPCs** (SQL functions, `security definer` where needed, always checking `auth.uid()`):

| RPC | Purpose |
|---|---|
| `create_group(name, emoji)` | Inserts the group with a generated unique code, plus owner membership |
| `join_group_by_code(code)` | Validates code and member limit; idempotent if already a member |
| `leave_group(group_id)` | Handles owner transfer and deletes the group when empty |
| `remove_member(group_id, user_id)` | Owner only |
| `regenerate_invite_code(group_id)` | Owner only |
| `bars_in_bounds(min_lat, min_lng, max_lat, max_lng)` | Bars for the visible map region |
| `nearest_bars(lat, lng, radius_m, max_results)` | Haversine distance; returns bars with distance |
| `add_bar(name, address, lat, lng)` | Includes dedupe (section 4.2) |
| `bar_crew_highlights(bar_id)` | Top scans at the bar by people who share a group with the caller |
| `create_competition(...)` | Enforces one active or upcoming competition per group |
| `competition_standings(competition_id)` | Returns rows per member: user_id, display_name, avatar_color, nights_counted, points, average, qualified, perfect_count, best_score, rank |
| `profile_stats(user_id)` | Self, or someone who shares a group |

---

## 7. Security (RLS)

Enable RLS on every table.

| Table | Read | Write |
|---|---|---|
| `profiles` | Any authenticated user (needed for usernames and avatars) | Update own row only; insert own row only |
| `bars` | Any authenticated user | Insert only via `add_bar`; no client updates or deletes. Imports and rating aggregates are written server-side. |
| `bar_ratings` | Own rows only | Through `rate_bar` / `clear_bar_rating` |
| `bar_candidates`, `bar_cells`, `bar_cell_requests`, `paid_usage` | No client access | Service role and the import worker only (cells are queued through `request_bar_cells`) |
| `scans` | Own scans, plus scans of users you `shares_group` with | **No client inserts or updates.** Only the edge function with the service role writes. |
| `groups`, `group_members`, `competitions`, `events` | Members of the group only | Through RPCs, or member-checked policies |
| `event_rsvps` | Members of the event's group | Own row only, and only if a member of the event's group |

**Storage:** private bucket `scans`.
- Upload allowed only to the user's own folder: `(storage.foldername(name))[1] = auth.uid()::text`.
- Read allowed for the owner, or when `shares_group(auth.uid(), owner)`.
- The app shows photos via signed URLs, cached.

**Realtime:** add `scans`, `event_rsvps`, `events` and `group_members` to the `supabase_realtime` publication. RLS applies to Realtime.

## 8. Edge functions

### `score-scan` (POST, authenticated)

**Request:**
```json
{
  "client_scan_id": "uuid",
  "photo_path": "scans/<uid>/<client_scan_id>.jpg",
  "bar_id": "uuid|null",
  "lat": 52.37,
  "lng": 4.89,
  "timezone": "Europe/Amsterdam"
}
```

**Steps:**
1. Verify the JWT and get the user.
2. Idempotency: if `client_scan_id` already exists, return that scan.
3. Validate that `photo_path` is in the user's folder and the file exists.
4. Rate limits (section 5.6). Return `429` with `{ "retry_after_seconds": n, "reason": "cooldown" | "nightly_limit" }`.
5. If a `bar_id` was given: load the bar, compute the distance, and set `at_bar = distance <= BAR_RADIUS_M`.
6. Download the photo with the service role, base64-encode it, and call Anthropic (section 5.2). Timeout 30 s.
7. Validate, score and insert the scan row (sections 5.3 and 5.4).
8. If scored and `at_bar`, and the bar is unconfirmed: confirm it.
9. Return the scan row plus:
   ```json
   { "display": { "tier_label": "...", "message": "...", "offset_percent": 18 },
     "cooldown_until": "..." }
   ```

**Errors:**
- An Anthropic error or timeout inserts a scan with status `failed` and returns `502`. A failed scan counts toward neither the cooldown nor the competition.
- A rejected scan returns `200` with `status = rejected` and `reject_reason`, so the UI can handle it as a normal outcome.

### `bar-photos` (POST, authenticated; feedback round 2)

- `{ "bar_id": uuid }` returns up to 6 Google Places photos `{ name, width, height, author, author_uri }`. The first time, it finds the bar's place ID with an IDs-only Text Search near the bar (within 150 m) and stores it on `bars.google_place_id` (`''`: no match). Then one Place Details call for the photo names.
- `{ "photo_name": "places/…/photos/…" }` returns `{ uri }`, a short-lived image URL without the key.
- Every Google call is counted per month in `google_places_usage` (`claim_google_call`), with hard caps (900 photos, 900 details, 500 searches; in `spend_caps` since phase 10, `bar-photos/config.ts` as the fallback). Since phase 10 it also serves Splitsy's own photos first to build 11 and later, and leaves out Google photos a founder hid. Past a cap, or without the `GOOGLE_PLACES_API_KEY` secret, it returns no photos.

### `import-bars` (POST, worker secret; phase 08)

Not for clients. Called by `pg_cron` every minute while there's work, and right away when `request_bar_cells` queues a new cell.
- `{ "action": "import_cells" }`: imports one queued cell from Overpass (section 4.2) and stores them with `store_cell_import`.
- `{ "action": "research_cells" }`: researches one cell with Claude Haiku 5.5 under the monthly cap (section 4.2). Does nothing while `PAID_RESEARCH_ENABLED` is off.

### `delete-account` (POST, authenticated)

Deletes the user's storage folders (scans and profile photo), then the auth user. Rows are removed by cascade.
- Crews: the user leaves every crew; ownership passes to the longest-standing member, and a crew left empty is deleted.
- Plans the user created that haven't started are deleted with the account (decided in phase 07, so nothing is left that nobody can edit or cancel). Past ones stay as crew history without a creator. Crew rounds belong to the crew and always stay (feedback round 1).
- Bars the user added stay, with `created_by = null`.

### `apple-token`, `moderate`, `notify-report` (phase 09)

- `apple-token` (POST, authenticated): `{ authorization_code, client_id }` → exchanges the code with Apple and stores the refresh token in `apple_tokens` (no client access). `delete-account` revokes it before deleting the user.
- `moderate` (POST, authenticated, founders and admins): `list` (open reports with short-lived photo links) and `resolve` (dismiss, remove, warn, ban; deletes removed photos and bans in Auth).
- `notify-report` (worker secret, from the `notify_new_report` trigger): emails `REPORT_NOTIFY_EMAIL` about each new report.

## 9. Notifications

- **MVP:** local notifications only, for event reminders.
- **Later**, with the paid developer account: APNs push for new events, RSVPs, competition starts and ends, and being overtaken on the leaderboard.

## 10. Open questions (decide after testing)

1. Are the scoring constants right? Calibrate with real pints.
2. Should unbranded "No-G" scans count fully, get a multiplier, or be a group setting? Watch whether people turn the glass to avoid the G.
3. ~~Is "average of top N nightly bests" fun, or should it be a sum with a cap?~~ Decided 12 Nov 2026: a sum with a cap (points).
4. Is 20 minutes the right cooldown?
5. A "call BS" button so group members can challenge a scan?
6. ~~The app name~~ Decided 2026-11-03: Splitsy.

## 11. The founders portal (phase 10, built 17 Nov 2026)

A web app for founders, admins and managers, in `/admin` (Next.js, on Railway: https://portal-production-c1d55154.up.railway.app). It uses the same Supabase project and the same backend rules as the app. Brief and decisions: `docs/phases/10-founders-portal.md`; how to run, deploy and give roles: `admin/README.md`.

**Login:** the Splitsy account's 6-digit email code, the same as the app. Only people with a role get a code; there are no portal passwords. Sessions are httpOnly cookies.

**Roles** (`staff_roles`, given on the Team page by founders; the last founder can't be removed):

| | Founder | Admin | Manager |
|---|---|---|---|
| See everything (users with email, crews, rounds, scans, photos, bars, reports, numbers, money, log) | yes | yes | yes |
| Moderation queue; ban, unban, suspend 1/7/30 days | yes | yes | no |
| Bar reports and suggestions; edit, add and photograph bars; remove a scan | yes | yes | no |
| Merge or delete bars, override a score, delete an account, change spend caps, the Team page | yes | no | no |
| Create, change and delete everything else: users (create, profile, email, messages), crews (create, edit, invite code, photo, delete), members (add, remove, make owner), rounds, plans and RSVPs, duels, splits (add by hand, move, retime), follows, blocks, strikes and ratings (18 Nov 2026) | yes | no | no |

Founders and admins also keep Settings > Reports in the app (`profiles.is_admin` follows the role). Every rule is checked on the server: every page, every server action, and again inside every `admin_*` RPC.

**Pages:**
- **Overview:** what's waiting (open reports and how old the oldest is, bar reports and suggestions), users, splits this week, suspended accounts.
- **Moderation:** the app's queue (same data and decisions; a decision closes it in both places), with the photo or text, who reported whom, the reason and note, and how often that person was reported. Dismiss, remove, warn (with an optional message), ban. Works on a phone. Report emails link straight to the report.
- **Users:** search by username, name or email; filters banned, reported, has strikes, portal roles. The user page shows the profile, email, sign-in method, joined, last sign-in and last active, splits, crews, follows and blocks, reports made and received, warnings and notices, bar-tip strikes and the log, with suspend (1, 7 or 30 days, or for good), lift ban, and delete account (founders). Staff accounts can't be suspended or deleted until their role is taken away.
- **Crews and rounds:** search by name, invite code or a member; the crew page shows members, the round leaderboard (any round), rounds, plans and duels.
- **Scans:** recent scans with photo, score, bar and user; filters for user, bar, dates, score range, status and adjusted. The scan page shows the photo with the target and measured lines, the measurements, crews and reports; remove (founders and admins) and change the score (founders: the model's score is kept as `original_score`, a reason is required, and points, leaderboards, crowns and badges follow because they're computed from `scans.score`).
- **Bars:** search and filter (country, stout status, reported, suggestions). Edit name, address, pin, opening hours, food, music, terrace, football and "confirmed pours stout". Add a bar from an OpenStreetMap (Nominatim) search or a dropped pin. Merge duplicates with a preview (founders). Delete a bar with its splits (founders). Photos: upload Splitsy's own (shown first in build 11 and later, credited "Splitsy"), hide one, and hide or put first one of Google's photos (loading them uses the Google caps).
- **Bar reports and tips:** "doesn't serve stout" reports and waiting suggestions with Claude's verdict; keep or remove, approve or reject, with the same strikes, Scout tips and notices as before; the people with strikes.
- **Numbers:** a period picker (7, 30, 90 or 365 days, or dates). Growth (signups per day, daily and weekly active, who came back after 1 and 4 weeks), scans (per day, rejection reasons, average score, busiest bars and cities), money (this month's spend per kind against its cap; founders change caps, bounded at $500 or 5,000 Google calls) and social (crews, rounds running, plans, follow requests, reports). "Active" means a session refresh or any action that day; the app has no "opened" event.
- **Team** (founders) and **Log** (every portal change and every report decision in the app, filterable by person, action and date).

**In the app (build 11):** the suspended screen says "Suspended until …" for a timed suspension and lets the person back in once it ends; the bar sheet shows opening hours; Splitsy's own bar photos come first.
