# Splitsy backend API reference

What the iOS app can read, write and call. Written in phase 01, updated in phase 04 (score-scan), phase 05 (`group_past_competitions`, Realtime use), phase 06 (events: start check, queries, Realtime use), phase 07 (`delete-account`, account-deletion trigger) and feedback round 1 (crew rounds, 2026-11-03), and phase 11 (20 Nov 2026: every scored split counts for rounds, `counts_for_group` / `set_scan_crew`, duels archived, library photo checks). **Keep it up to date** whenever a migration changes the schema, a policy or an RPC.

- Schema and policies: `supabase/migrations/`
- Tests: `supabase/tests/` (run with `supabase test db`)

---

## 1. Conventions

**Auth.** Every table and RPC requires a signed-in user (role `authenticated`). The `anon` role has no access to anything. The `service_role` (edge functions only) bypasses RLS.

**JSON keys** are snake_case. Swift models use explicit `CodingKeys` (see CLAUDE.md).

**Timestamps** are `timestamptz`, serialized as ISO 8601 in UTC. Display them in the device time zone. `night_key` is a plain `date` (`"2026-10-22"`).

**Return shapes in supabase-swift:**
- An RPC that returns a single row type (`returns groups`, `returns bars`, `returns competitions`) decodes as **one object**.
- An RPC that `returns table (...)` or `returns setof ...` decodes as an **array**, even when it always has exactly one row (for example `profile_stats`).
- `returns text` decodes as a JSON string. `returns void` returns an empty body.

**Errors.** RPCs raise a stable snake_case `message`. PostgREST wraps it as `{ "code", "message", "details", "hint" }`. Map `message` to user-facing copy.

| `code` | HTTP | Meaning |
|---|---|---|
| `42501` | 403 | Not allowed: `not_authenticated`, `not_a_member`, `not_group_owner`, `not_allowed`. A table write that RLS rejects also gives `42501` (message `new row violates row-level security policy ...` or `permission denied for table ...`). |
| `P0001` | 400 | Business rule; see each RPC (`group_full`, `invalid_invite_code`, ...). |
| `23505` | 409 | Unique violation, for example a username that is already taken. |
| `23514` | 400 | Check constraint failed (a field is too long, has a bad format, ...). |

**Updates that RLS filters out** don't error; they affect 0 rows. If you need to know whether an update worked, use `.select()` to get the updated rows back.

---

## 2. Tables

✓ means allowed for the signed-in user; the "Who" column narrows it further via RLS.

### `profiles`

| Column | Type | Notes |
|---|---|---|
| `id` | uuid | = `auth.users.id` |
| `username` | text | unique, `^[a-z0-9_]{3,20}$` |
| `display_name` | text | 1–40 characters |
| `avatar_color` | text | uppercase hex `#RRGGBB`, one of the 8 presets in DESIGN.md |
| `avatar_path` | text, nullable | key in the `avatars` bucket, `<id>/<uuid>.jpg` (feedback round 2; must be in your own folder) |
| `age_confirmed_at` | timestamptz | defaults to `now()` on insert |
| `created_at` | timestamptz | |

| Op | Who | Columns |
|---|---|---|
| select | any signed-in user | all |
| insert | own row (`id = auth.uid()`) | `id, username, display_name, avatar_color, age_confirmed_at` |
| update | own row | `username, display_name, avatar_color, avatar_path` only |

- Create the profile with **insert**, edit it with **update**. **Don't upsert:** an upsert also tries to update `id` and `age_confirmed_at`, which the column grants refuse.
- To check username availability: `select id from profiles where username = $1`. An insert with a taken name fails with `23505`.

### `bars`

`id, name, address, lat, lng, status ('unconfirmed'|'confirmed'), confirmed_at, created_by, created_at, source ('user'|'osm'), osm_ref, stout_confidence ('yes'|'likely'|null), stout_evidence_url, rating_count, rating_avg (numeric 1 decimal, null without ratings), has_terrace, shows_football (null = unknown), features_updated_by, features_updated_at`

- **Read:** any signed-in user.
- **Write:** none for the client. Use `add_bar` and the rating RPCs. Confirmation is done by `score-scan`; imports by `import-bars`; `rating_count`/`rating_avg` by a trigger on `bar_ratings`.
- `google_place_id` (feedback round 2, migration `20261104120000_bar_photos.sql`): set by `bar-photos`; `''` means Google has no match.
- `has_terrace` / `shows_football` (feedback round 1, migration `20261103180000_bar_features.sql`): seeded from OSM `outdoor_seating` for imported bars; set by any user with `set_bar_feature`.
- `serves_food` / `has_live_music` (2026-11-12, migration `20261112120000_bar_food_and_music.sql`): seeded from OSM (`food`/`kitchen`/`cuisine`, `live_music`) by `place_candidate_bar` via `osm_serves_food` / `osm_has_live_music`; set by any user with `set_bar_feature`.
- `nearest_bars` returns only the original columns (plus `distance_m`); `bars_in_bounds`, `add_bar` and the rating RPCs return all of them.

### `bar_ratings`

`bar_id, user_id, rating (1–10), created_at, updated_at`. Primary key `(bar_id, user_id)`.

- **Read:** your own rows only. Everyone sees the aggregates on `bars`.
- **Write:** RPCs only (`rate_bar`, `clear_bar_rating`).

### `bar_candidates`, `bar_cells`, `bar_cell_requests`, `paid_usage`

Internal to the import pipeline (phase 08: OpenStreetMap places by map cell, their verdicts, who asked for which cell, and paid spend per month). No client access at all; the app only calls `request_bar_cells`.

### `bar_favorites` (feedback round 4)

`user_id (default auth.uid()), bar_id, created_at`, primary key `(user_id, bar_id)`.

- Private: select, insert and delete only your own rows (RLS). No update.
- App: `select bar_id`; add with an upsert on `(user_id, bar_id)` ignoring duplicates; remove with `delete … where bar_id = X`.

### `scans`

`id, client_scan_id, user_id, bar_id, photo_path, lat, lng, distance_to_bar_m, at_bar, timezone, night_key, status ('scored'|'rejected'|'failed'), reject_reason, mode ('branded'|'unbranded'), measurements (jsonb), offset_ratio, direction ('on'|'above'|'below'), score (0–100), tier ('perfect'|'excellent'|'good'|'decent'|'miss'), model, created_at, counts_for_group (uuid|null), photo_source ('camera'|'library'|null), photo_taken_at (timestamptz|null)`

- **`counts_for_group`** (phase 11): the one crew this split counts for (round points and that crew's bar crowns); null = all your crews (the default). Changed only with `set_scan_crew`. Leaving the crew sets it back to null (trigger `group_members_after_delete_scan_crew`); deleting the crew too (`on delete set null`).
- **`photo_source` / `photo_taken_at`** (phase 11): written by `score-scan`; null for builds before 1.1.0.

- **Read:** your own scans, plus scans of anyone you share a group with. This includes their rejected and failed scans, so filter `status = 'scored'` for lists.
- **Write:** none for the client. Only the `score-scan` edge function writes, with the service role.
- **Invariants:**
  - A `scored` row always has `score`, `mode`, `direction` and `tier`.
  - A `rejected` row always has `reject_reason`.

### `groups`

`id, name (1–30), emoji, invite_code (6 chars), created_by, created_at, prize_text (null or 1–140), round_length ('week'|'two_weeks'|'month'|'custom'|'ongoing', default 'month'), round_choice_pending (bool, feedback round 4: a custom round ended and the owner hasn't chosen what's next)`

- **Read:** members only.
- **Write:** RPCs only (`update_crew_settings` for the prize and round length, owner only).

### `group_members`

`group_id, user_id, role ('owner'|'member'), joined_at`

- Primary key is `(group_id, user_id)`. Exactly one owner per group.
- **Read:** members of that group.
- **Write:** RPCs only.

### `competitions`

`id, group_id, title (1–60), prize_text (null or 1–140), starts_at, ends_at, top_n (1–10), min_nights (1..top_n), created_by, created_at, round_number, round_kind ('timed'|'custom'|'ongoing', feedback round 4)`

Feedback round 4 (migration `20261115120000_feedback_round_4.sql`): `round_kind` says how a round was made. `custom` rounds have owner-picked dates; `ongoing` rounds end at `ongoing_round_end()` (2999-12-31), so they never end unless the owner picks a timed length or custom dates. `top_n` and `min_nights` no longer affect anything. A crew can have a running round **and** a custom round waiting to start.

Since feedback round 1 (migration `20261103120000_crew_rounds.sql`) every row is a **round** of its crew. A crew always has one running round; the server starts rounds back to back (`ensure_current_round`, `ensure_my_rounds`, `create_group`) and names them "Round N" (`round_number` is unique per crew; older rows keep their own title and `created_by`; new rounds have `created_by = null`). Rules per crew `round_length`: week = 7 days, best 3 nights, 1 to qualify; two_weeks = 14 days, 4 / 2; month = 1 calendar month, 5 / 3. A period in which no current member made a counted scan is skipped, not stored.

| Op | Who | Columns |
|---|---|---|
| select | group members | all |
| insert, update, delete | — (rounds are the server's) | — |

- **Status is computed from time** (there is no status column):
  - upcoming: `now < starts_at`
  - active: `starts_at <= now < ends_at`
  - ended: `now >= ends_at`
- **Running** round for a group: `starts_at <= now() < ends_at`; a custom round can wait after it (`starts_at > now()`). Call `ensure_current_round` to get the running one (else the waiting one), so a due round is started first.
- **Past:** `ends_at <= now()`, ordered by `ends_at desc`.

### `events`

`id, group_id, created_by, title (default 'Pints', 1–60), bar_id, location_text (≤120), starts_at, note (≤200), cancelled_at, created_at`

| Op | Who | Columns |
|---|---|---|
| select | group members | all |
| insert | group members | `id` (optional), `group_id, title, bar_id, location_text, starts_at, note`. `created_by` defaults to the caller and must equal it. |
| update | creator | `title, bar_id, location_text, starts_at, note, cancelled_at` |
| delete | creator | — |

- `bar_id` and `location_text` can't both be set. Both null is allowed.
- **`starts_at` can't be in the past** (5 minutes of grace) on insert, or on an update that changes it: `P0001 starts_in_past` (trigger `events_check_starts_at`, phase 06). Updates that leave `starts_at` alone (cancel, a new note) work on old events too.
- **Cancel:** `update events set cancelled_at = now()`.
- **On insert, a trigger RSVPs the creator as `going`.** The app doesn't need to do this itself. Because it's an after-insert trigger, an `insert ... returning` with an `event_rsvps` embed doesn't see it yet: the app inserts with its own `id` and then selects the row.
- **Upcoming vs past** is the app's choice: an event stays under Upcoming until 3 hours after `starts_at` (`CrewEvent.upcomingGrace`).

### `event_rsvps`

`event_id, user_id, status ('going'|'declined'), created_at, updated_at`

- **Read:** members of the event's group.
- **Insert, update and delete:** your own row only, only as a member, and not on a cancelled event.
- **Upsert** with `onConflict: "event_id,user_id"`. `updated_at` is set by a trigger.
- **"No reply"** = group members without a row.

### Useful direct queries (PostgREST)

- **My groups with members and the running round** (call `ensure_my_rounds` first):
  `groups?select=*,group_members(user_id,role,joined_at,profiles(*)),competitions(*)`, filtering `competitions.ends_at > now` client-side or with `competitions.ends_at=gt.<iso>`. RLS returns only your groups.
- **Recent splits for a group:**
  - `scans?select=*,profiles(*),bars(name)&status=eq.scored&user_id=in.(<member ids>)&order=created_at.desc&limit=30`
  - A scan that counted in a competition: `status = scored`, `at_bar = true`, `created_at` in `[starts_at, ends_at)`, `user_id` = that member.
- **Profile history:** `scans?user_id=eq.<me>&status=eq.scored&order=created_at.desc`.
- **A crew's upcoming plans** (`LiveEventService.upcoming`):
  `events?select=*,bars(*),event_rsvps(user_id,status,updated_at)&group_id=eq.<id>&starts_at=gt.<now − 3 h>&order=starts_at`. Past plans: `starts_at=lte.<now − 3 h>&order=starts_at.desc&limit=20`.
- **The events I'm going to, for reminders** (`LiveEventService.myGoingEvents`):
  `event_rsvps?select=events!inner(*,bars(*),groups(name,emoji))&user_id=eq.<me>&status=eq.going&events.starts_at=gt.<now>&events.cancelled_at=is.null`.

---

## 3. RPCs

Call as `client.rpc("<name>", params: [...])`. The parameter names below are the JSON keys.

### Groups

#### `create_group(name text, emoji text, prize_text text = null, round_length text = 'month', custom_starts_at timestamptz = null, custom_ends_at timestamptz = null) → groups` (one object)

- Creates the group with a fresh invite code and starts its first round (custom: schedules it for the given dates; ongoing: one open-ended round). The caller becomes the owner. An empty prize is stored as null. Older builds call it with the first four arguments.
- Errors: `profile_required`, `invalid_group_name` (1–30 after trimming), `invalid_emoji`, `invalid_prize` (over 140), `invalid_round_length`, `invalid_round_dates`.

#### `update_crew_settings(for_group uuid, prize_text text, round_length text, custom_starts_at timestamptz = null, custom_ends_at timestamptz = null) → groups` (one object)

- Owner only. An empty prize clears it; the prize also changes on the running round. Clears `round_choice_pending`.
- week / two_weeks / month: from the next round; a running ongoing round ends now and the new round starts straight away.
- ongoing: when the running round ends.
- custom: the round runs from `greatest(custom_starts_at, now())` to `custom_ends_at`. A running custom round only moves its end; any other running round ends where the custom one starts; a round that hadn't started is replaced.
- Errors: `profile_required`, `not_a_member`, `not_group_owner`, `invalid_prize`, `invalid_round_length`, `invalid_round_dates` (missing dates, start more than 2 days ago, end within an hour of the start, or longer than 366 days).

#### `dismiss_round_choice(for_group uuid) → void` (feedback round 4)

- Owner only: "keep it ongoing" after a custom round ended. Clears `round_choice_pending`.
- Errors: `not_group_owner`.

#### `group_preview_by_code(code text) → [{ id, name, emoji, member_count, is_member }]`

- For the join confirmation sheet ("Join 🍺 Crew? 5 members").
- Returns 0 rows when the code is unknown.
- The code is case- and whitespace-insensitive.

#### `join_group_by_code(code text) → groups` (one object)

- Case- and whitespace-insensitive.
- **Idempotent:** an existing member just gets the group back, even when the group is full.
- Errors: `profile_required`, `invalid_invite_code`, `group_full` (20 members).

#### `leave_group(group_id uuid) → void`

- If the owner leaves, the longest-standing member becomes owner.
- If nobody is left, the group (with its competitions and events) is deleted.
- The same happens when a member's account is deleted.
- The parameter is `for_group` (not `group_id`, which is an output column).
- Errors: `not_a_member`.

#### `remove_member(group_id uuid, user_id uuid) → void`

- Owner only.
- Errors: `not_group_owner`, `cannot_remove_self` (use `leave_group`), `member_not_found`.

#### `regenerate_invite_code(group_id uuid) → text` (the new code)

- Owner only.
- Errors: `not_group_owner`.

**Invite codes** are 6 characters from `ABCDEFGHJKMNPQRSTUVWXYZ23456789`.

### Bars

#### `bars_in_bounds(min_lat, min_lng, max_lat, max_lng) → [bars]`

- Bars inside the visible region.
- Confirmed bars come first, then newest. Capped at 500.
- No anti-meridian handling (not needed for the MVP).

#### `request_bar_cells(min_lat, min_lng, max_lat, max_lng) → { cells, pending, done, failed, outside, limited, too_wide }` (phase 08)

- Call when the map settles. Queues the 0.05° cells in view that nobody has imported (or that are due for a 90-day refresh) and wakes `import-bars` right away. Safe to call again: the app polls it every 4 s while `pending > 0`, then reloads `bars_in_bounds`.
- `too_wide = true` when the view spans more than 12 cells: nothing is queued.
- `outside`: cells outside the region (Europe for now: a rough box here, the exact country list in `import-bars/config.ts`). `limited`: new cells skipped by the daily limits (40 per user, 300 in total).
- Tunables are in `bar_cell_settings()` in migration `20261111120000_bar_cells.sql`.
- Errors: `profile_required`, `invalid_bounds`.

#### `nearest_bars(lat, lng, radius_m = 150, max_results = 5) → [bar columns + distance_m]`

- Haversine distance in metres, nearest first.
- `radius_m` is clamped to 1–50000 and `max_results` to 1–50.

#### `add_bar(name text, address text|null, lat, lng, country text default null) → bars` (one object)

- Feedback round 6: inserts a **suggestion** (`pending_review = true`, status `unconfirmed`), visible only to its creator (bars select policy), queues Claude's check (`bar_report_checks.kind = 'suggestion'`) and wakes `import-bars`. `country` (ISO 3166-1 alpha-2, from Apple Maps) is optional; trigger `bars_fill_country` falls back to the imported cell's. Also errors `tips_locked` (3 strikes) and `rate_limited` (5 a day). Dedupe also matches your own pending suggestion, never someone else's.
- Old 4-argument calls still work.
- **Dedupe:** if a bar with the same name (case-insensitive, whitespace collapsed) exists within **30 m**, that bar is returned instead and nothing is inserted.
- The response doesn't say whether it was a duplicate. The app calls `nearest_bars(lat, lng, 30, 50)` first: if the returned bar was already in that list, it shows "Already on the map" (`LiveBarService.addBar`).
- Errors: `profile_required`, `invalid_bar_name` (1–120), `invalid_coordinates`.

#### `bar_crew_highlights(bar_id uuid) → [{ scan_id, user_id, username, display_name, avatar_color, score, tier, mode, photo_path, created_at }]`

- "Your crew's best here": up to 3 rows, highest score first.
- **One row per person:** that person's best scored scan with `at_bar = true` at this bar (the earliest wins on equal scores).
- "Crew" = the caller plus everyone who shares a group with them. Without a group, only the caller's own scan appears.

#### `rate_bar(bar_id uuid, rating int) → bars` (one object)

- Sets or changes the caller's pour rating. Returns the bar with fresh `rating_count`/`rating_avg`.
- Errors: `profile_required`, `invalid_rating` (not 1–10), `bar_not_found`.

#### `clear_bar_rating(bar_id uuid) → bars` (one object)

- Removes the caller's rating, if any. Errors: `bar_not_found`.

#### `my_bar_rating(bar_id uuid) → int | null`

#### `set_bar_feature(bar_id uuid, feature text, value boolean) → bars` (one object)

- `feature` is `'terrace'`, `'football'`, `'food'` or `'live_music'` (the last two since 2026-11-12); `value` null means "not sure". Any signed-in user with a profile; records `features_updated_by/at`.
- Errors: `profile_required`, `invalid_feature`, `bar_not_found`.

#### `best_bars_nearby(lat, lng, radius_m = 3000, max_results = 20) → [bars columns + distance_m, weighted_rating]`

- Rated bars within `radius_m`, best first, by `(v/(v+3))·R + (3/(v+3))·6`: every bar starts as if it had three ratings of 6.
- `radius_m` is clamped to 1–50000, `max_results` to 1–50.

### Competitions

`create_competition` was removed in feedback round 1: crews no longer start competitions by hand.

#### `ensure_current_round(for_group uuid) → competitions` (one object)

- Any member. Returns the crew's running round (else a custom round waiting to start), after starting every round that was due (back to back from the last one, skipping periods without counted scans). Without a scheduled job, this is how rounds roll over. When a **custom** round has ended, the crew switches to `ongoing`, gets `round_choice_pending = true`, and an ongoing round starts where the custom one stopped.
- Errors: `not_a_member`.

#### `ensure_my_rounds() → void`

- Does the same for all of the caller's crews. The app calls it before loading the crew list.

#### `competition_standings(competition_id uuid) → [row]`

Since 23 Nov 2026 (migration `20261123120000`) only splits made after the member joined the crew count; the same
rule applies in `admin_round_standings`, `start_due_rounds` and the Round Winner / Dynasty badges.

One row per **current** group member, including members without counted scans. Ordered by `rank`, then display name. Feedback round 4 (15 Nov 2026): **every counted scan adds its score**; same columns as before.

| Field | Type | Meaning |
|---|---|---|
| `user_id`, `username`, `display_name`, `avatar_color`, `avatar_path` | | profile |
| `nights_counted` | int | nights with at least one counted scan (uncapped since round 4; not shown) |
| `average` | double, nullable | average of all counted scores, 2 decimals. Kept for older builds; not shown. |
| `points` | int, nullable | **the round score**: the sum of every counted scan's score. Null without counted scans. |
| `qualified` | bool | has a counted scan. Kept for older builds; not ranked on. |
| `perfect_count` | int | counted scans with score 100 |
| `best_score` | int, nullable | highest counted score |
| `split_count` | int | counted scans in the round (feedback round 2). Shown on the crew page, never used for ranking. |
| `rank` | int | shared on an exact tie, standard competition ranking (1, 2, 2, 4) |

- **Counted scan** (since 20 Nov 2026, phase 11): `status = 'scored'` (at a bar or not), `counts_for_group` null or this crew, `created_at` in `[starts_at, ends_at)`. Before: also `at_bar = true`. The same rule is used by `group_past_competitions` (winners), `start_due_rounds` (which periods are kept), the Round Winner / Dynasty badges and the portal's `admin_round_standings`. The app's member-scans list queries `scans` with the same filter.
- **Ranking:** `points` desc (nulls last) → `perfect_count` desc → `best_score` desc.
- **Display:** "N splits · best X" from `split_count` and `best_score`.
- Errors: `not_a_member` (also when the competition doesn't exist).

#### `group_past_competitions(for_group uuid) → [competitions columns + winners]`

- The group's **ended** rounds (`ends_at <= now()`), newest first, at most 20, each with its `round_number`. For the "Past rounds" list.
- `winners` is a JSON array of the rank-1 rows of `competition_standings`: `[{ user_id, username, display_name, avatar_color, avatar_path, average, points, qualified }]`. An exact tie gives several; nobody with a counted night gives `[]`.
- Same rules as the standings, so only **current** members can be winners: if a winner leaves the crew, the best remaining member shows instead.
- The parameter is `for_group` (not `group_id`, which is an output column).
- Errors: `not_a_member`.

### Profile

#### `profile_stats(user_id uuid) → [{ best_score, perfect_count, recent_average, all_time_average, scored_count, bar_count, skill_level }]` (always one row)

- Covers **all** scored scans, at a bar or not.
- `recent_average` = the average of the last 10 scored scans, 2 decimals. Only the skill level uses it.
- `all_time_average` (feedback round 2) = the average of every scored scan, 2 decimals; the profile's "Average".
- `bar_count` (feedback round 2) = distinct bars with a scored scan at the bar.
- `skill_level` (feedback round 1): `rookie` < 40 ≤ `regular` < 60 ≤ `steady_hand` < 75 ≤ `sharp_eye` < 85 ≤ `master` < 95 ≤ `legend`, from `recent_average`; null before 3 scored scans (`skill_level()`).

#### `profile_split_history(user_id uuid) → [{ scan_id, created_at, score, tier, at_bar }]` (feedback round 2)

- Every scored scan (the latest 1000), oldest first, for the profile charts. Yourself or a crew mate; otherwise `not_allowed`.

#### `profile_bars(user_id uuid) → [{ bar_id, name, address, lat, lng, split_count, best_score, last_split_at, holds_crown }]` (feedback round 2)

- Every bar with a scored scan at the bar, best score first. Yourself or a crew mate; otherwise `not_allowed`.

#### `profile_badges(user_id uuid) → [{ badge, earned_at }]`

- Earned badges, oldest first, computed from scans: `clean_split` (85+), `perfect_split` (100), `hat_trick` (three 85+ in a row), `five_bars` (65+ at five bars, at the bar), `crowned` (holds a bar crown now).
- Yourself or someone you share a crew with; otherwise `not_allowed`.

#### `set_scan_crew(scan_id uuid, group_id uuid|null) → void` (phase 11)

- Which crew one of your own scored splits counts for; null = all your crews. Security definer: the client still never writes `scans`.
- Errors: `not_found` (not your scored split), `not_a_member` (not a crew you're in).

### Crowns and duels (feedback round 1, migration `20261103200000_gamification.sql`; duels archived 20 Nov 2026)

#### `my_crown_pins() → [{ bar_id, holder_id, is_me, avatar_color, score }]`

- Crew crowns (15 Nov 2026, migration `20261115230000_crew_crowns.sql`): within each crew of 2+ members, a bar's crown is the best scored at-bar split by a current member (ties: earliest). Crowns stay at-bar only; since phase 11 a split with `counts_for_group` set counts only for that crew's crowns. One row per bar across your crews: yours if you hold it in any crew, otherwise the best crew mate's (score, then earliest).

#### `bar_crown(for_bar uuid) → [{ score, held_since, is_me, holder_id, display_name, avatar_color }]` (0 or 1 row)

- Same crown as `my_crown_pins` for one bar, so the holder is always you or a crew mate and always named. No row when nobody in your crews has scored there, or you have no crew mates. (Before 15 Nov 2026 the crown was global and a stranger's showed only the score.)
- Internal helpers (not callable by clients): `crew_crown_holders()` per crew and bar, `crowns_for_viewer(uuid)`, and `bar_crown_holders()`, which now returns every (bar, user) crown held in any crew and feeds the `crowned` badge and `profile_bars.holds_crown`.

#### `duels` table (archived 20 Nov 2026)

**Archived** (phase 11, migration `20261120130000_archive_duels.sql`): gone from the app (1.1.0) and the portal; the table and its rows stay. `create_duel` raises `duels_retired`; `crew_duels` returns no rows (builds 1.0.0 and older show no duels instead of an error); `respond_duel` and `cancel_duel` still work on existing rows. The descriptions below are how they worked before.


`id, group_id, challenger_id, opponent_id, length ('day'|'week'), status ('pending'|'accepted'|'declined'|'cancelled'), created_at, responded_at, starts_at, ends_at` — members read; writes only through the RPCs below. A pending duel older than a day has lapsed.

#### `create_duel(for_group uuid, opponent uuid, length text) → duels` (one object)

- Errors: `not_a_member`, `invalid_opponent` (yourself or not in the crew), `invalid_duel_length`, `duel_already_open` (a pending or running duel between the two in this crew).

#### `respond_duel(duel_id uuid, accept boolean) → duels` · `cancel_duel(duel_id uuid) → duels`

- Respond: the opponent only, while pending; accepting sets `starts_at = now()` and `ends_at` 1 or 7 days later. Cancel: the challenger only, while pending.
- Errors: `duel_not_found`, `not_allowed`, `duel_not_pending`.

#### `crew_duels(for_group uuid) → [duel columns + challenger_best, opponent_best, winner_id]`

- Open challenges, running duels and duels decided in the last 14 days. Bests are the highest scored at-bar split inside `[starts_at, ends_at)`; `winner_id` is set once ended (null on a tie or with no splits).
- `best_score` and `recent_average` are null when the user has no scans.
- Allowed for yourself or someone you share a group with. Errors: `not_allowed`.

### Following, blocking and reports (feedback round 5)

Who sees whose splits is one helper, `can_view_profile(viewer, owner)`: yourself, a crew mate (`shares_group`) or an **accepted** follower. It's used by the `scans` select policy, the `scans` storage policy and `profile_stats`, `profile_badges`, `profile_split_history`, `profile_bars` (all raise `not_allowed` otherwise). Tables `follows (follower_id, followee_id, status 'pending'|'accepted')`, `user_blocks`, `user_reports`: clients read their own follows and blocks; every write goes through these RPCs.

#### `search_profiles(query text) → [{ id, username, display_name, avatar_color, avatar_path, follow_status }]`
- Username prefix or name substring, lower case, a leading `@` ignored, at least 2 characters (otherwise empty), 25 at most, exact username first. Leaves out you and anyone blocked either way. `follow_status` is your follow: `none`, `pending`, `accepted`.

#### `social_profile(user_id uuid) → [{ profile_id, followers_count, following_count, follow_status, follows_me, can_view, is_blocked, pending_requests }]` (one row)
- Counts are accepted follows. `follow_status` / `follows_me` are `self` on your own row. `pending_requests` only on your own row. Errors: `not_found`.

#### `follow_user(target uuid) → text` (the follow's status, `pending` until accepted)
- Idempotent. Errors: `cannot_follow_self`, `not_found` (unknown, or blocked either way), `rate_limited` (100 new follows a day).

#### `unfollow_user(target uuid)` · `remove_follower(follower uuid)` · `respond_follow_request(follower uuid, accept boolean)`
- Unfollow also takes back a request. Declining deletes the request. `respond_follow_request` raises `not_found` when there's no pending request.

#### `follow_requests() → [{ id, username, display_name, avatar_color, avatar_path, requested_at, follow_status }]`

`follow_status` (feedback round 7): your own follow of the requester (`none | pending | accepted`), for "Follow back"
right after Accept. Following back is still a request.
#### `follow_list(user_id uuid, kind text) → [{ id, username, display_name, avatar_color, avatar_path, follow_status }]`
- `kind`: `followers` or `following`, accepted only, newest first. Only for people who may see that profile (`not_allowed`); `follow_status` is your follow of each row (`self` for you).

#### `block_user(target uuid)` · `unblock_user(target uuid)` · `report_user(target uuid, reason text, note text default null)`
- Blocking deletes the follows both ways. Crew membership is untouched. `reason`: `spam`, `offensive`, `impersonation`, `other`; 20 reports a day (`rate_limited`).

#### `report_bar(bar_id uuid, note text default null)`
- One open report per person per bar (a repeat is ignored), 10 a day (`rate_limited`), `not_found` for an unknown bar. Queues Claude's check (`bar_report_checks`, one per bar; a done check is reused for 90 days) and wakes `import-bars` with `review_reports`.

**Map tips (feedback round 6).** `map_tips(user_id, kind 'suggestion'|'report', bar_id, bar_name, outcome 'confirmed'|'rejected', decided_at, seen_at)`, no client access.
- `my_map_tip_notices() → [{ id, kind, bar_name, outcome, decided_at, strikes, locked_until }]`: unseen outcomes, oldest first, 20 at most. `mark_map_tip_notices_seen(ids uuid[])`.
- `map_tip_summary(user_id) → [{ confirmed, strikes, locked_until }]` (one row): strikes and lock only on your own row; `not_allowed` for profiles you may not see.
- Service role only: `approve_suggested_bar(bar_id)` (public + confirmed, waiting splits within 150 m get `at_bar`, a confirmed tip; merges into an already approved twin within 30 m), `reject_suggested_bar(bar_id)` (a strike, bar deleted), `open_bar_suggestions()`, `map_tip_offenders()`. `finish_bar_report_check` approves a suggestion itself on `serves_stout` with high or medium confidence. `remove_reported_bar` gives open reporters a confirmed tip, `keep_reported_bar` a strike. `report_bar` refuses pending bars and raises `tips_locked`.
- `profile_badges` adds `abroad`, `st_patricks`, `sunday_session`, `explorer`, `clean_25`, `clean_50`, `clean_100`, `round_winner`, `dynasty`, `scout`, `pathfinder`, `cartographer`.
- `score-scan`: a pending bar is `unknown_bar` for anyone but its suggester, and the suggester's split there gets `at_bar = false` until approval.

Service role only: `claim_bar_report_check`, `finish_bar_report_check`, `open_bar_reports` (one row per reported bar with the verdict and its split count), `remove_reported_bar(bar_id) → [photo_path]` (deletes the bar and its scans, marks the candidate `no`, closes the reports; the caller deletes the returned photos from storage), `keep_reported_bar(bar_id)`. Decided in the founders portal since phase 10 (`admin_resolve_bar_report`, `admin_decide_suggestion`, section 3b); `supabase/scripts/bar_reports.ts` was removed.

### App Store launch (phase 09, migrations `20261116120000_app_store_launch.sql` and `20261116130000_hide_reported_plans.sql`)

**Profiles.** New columns `is_admin` (founder; since phase 10 kept in sync with `staff_roles`: true for founders and admins), `banned_at` (suspended), `terms_accepted_at`, `terms_version`. Clients can't write them (the column grants are unchanged). `require_uid()` now raises `account_suspended` (42501) for a banned account, so every RPC refuses it.

#### `accept_terms(version int = 1) → void`
- Records that the caller accepted the terms of use; the app calls it after creating a profile and from the terms screen. Errors: `invalid_terms_version`, `profile_required`.

#### `report_content(kind text, target uuid, reason text, note text = null) → void`
- `kind`: `scan` (target = scan id, must be visible to you), `avatar` (target = user id, must have a photo), `crew` (group id, you must be a member), `plan` (event id, you must be a member). `reason`: `spam`, `offensive`, `impersonation`, `other`. Your own content is `not_found`.
- Stores a snapshot (photo path, names, text) in `content_reports` and hides it for you in `content_hides` (select your own rows; `photo_path` is the reported photo). Reported scans and plans disappear from your selects (RLS).
- 20 reports a day, `report_user` included (`rate_limited`). Errors: `not_found` (P0002), `invalid_report`.

#### `my_blocks() → [{ id, username, display_name, avatar_color, avatar_path, blocked_at }]` · `mark_notices_seen(ids uuid[])`
- `user_notices` (select your own rows where `seen_at is null`): `kind` `warning` or `removed`, `message`.

#### `admin_open_report_count() → int`
- Founders only (`not_allowed` otherwise): open user and content reports.

**Blocks in shared crews.** `can_view_profile` is false when either person blocked the other (crew mates included), so splits and their photos are hidden both ways. For the blocker: `events` and `event_rsvps` by the blocked person are hidden, `duels` and `crew_duels` leave out duels involving them, `competition_standings` returns their row as `display_name = 'Blocked player'`, `username = ''`, `avatar_path = null` with the new column `is_blocked = true` (rank and points stay), and `bar_crown` names them "Blocked player". `create_duel` raises `invalid_opponent` when either blocked the other. The app also shows blocked crew mates as "Blocked player" (`LiveGroupService` reads `user_blocks`).

**Word filter.** Triggers on `profiles` (username, display_name), `groups` (name, prize_text), `competitions` (title, prize_text) and `events` (title, location_text, note) raise `inappropriate_text` (P0001) when a changed value contains a word from `blocked_words` (`text_is_inappropriate(text)`, callable by clients).

**Moderation (service role).** `moderation_queue()` (one JSON item per open report, oldest first) and `moderation_resolve(admin, report_type, report_id, action, message)` with `dismiss`, `remove`, `warn`, `ban`; returns the storage objects to delete and the user to ban in Auth. Errors: `not_allowed`, `not_found`, `already_handled`, `invalid_action`. Used by the `moderate` function. Trigger `notify_new_report` posts each new `user_reports` / `content_reports` row to `notify-report` through `pg_net` (URL derived from Vault's `import_bars_url`, worker secret `import_worker_secret`); a failure never blocks the report.

**Scan cap.** `paid_usage.kind` adds `scan`; `score-scan` uses `reserve_paid_spend` / `settle_paid_spend` (section 5).

**Sign in with Apple.** `apple_tokens (user_id, client_id, refresh_token, updated_at)`, no client access.

---

### Founders portal (phase 10, migrations `20261117120000_founders_portal.sql` … `20261117180000_portal_numbers.sql`)

The portal (`/admin`, Next.js on Railway) reads and writes only through these. **Every `admin_*` function takes the
acting user as its first argument (`actor`), is executable by `service_role` only, checks the actor's role itself
(`staff_can`) and writes `admin_audit_log`.** The portal's server checks the session first and calls them with the
service role. Clients can't call any of them, nor read `staff_roles`, `admin_audit_log`, `spend_caps` or `bar_uploads`.

**Roles.** `staff_roles (user_id pk, role 'founder'|'admin'|'manager', granted_by, granted_at)`. A trigger keeps
`profiles.is_admin = role in (founder, admin)`. Helpers (service role): `staff_role(uid) → text|null` (null while
suspended), `staff_can(uid, action) → boolean` (the matrix: `view` for all three; `moderate`, `ban`, `bar_tips`,
`edit_bars`, `remove_scan` for founders and admins; `merge_bars`, `delete_bar`, `override_score`, `delete_account`,
`spend_caps`, `team`, `manage` for founders), `require_staff(actor, action)` (raises `not_allowed`), `is_admin(uid)` (founder or
admin, not suspended), `is_suspended(uid)`, `staff_login_allowed(email)`.

**Suspensions.** `profiles.banned_until` (null with `banned_at` set = permanent). `require_uid()` and
`is_suspended()` stop counting a suspension at `banned_until`; cron `clear-ended-suspensions` (every 10 minutes,
`clear_ended_suspensions()`) then clears `banned_at` too, for app builds that only read `banned_at`.

**Audit log.** `admin_audit_log (id, actor_id, actor_label, actor_role, action 'group.verb', target_type, target_id,
target_label, reason, details jsonb, source 'portal'|'app', created_at)`. `moderation_resolve` logs every decision,
from the app (`source = 'app'`) and the portal. `log_admin_action(...)` writes a row.

| RPC | Who | What |
|---|---|---|
| `admin_overview(actor) → jsonb` | all | Open reports (and the oldest), open bar reports, waiting suggestions, suspended users, users, signups and scans in 7 days |
| `admin_set_role(actor, target, new_role\|null, reason)` | founder | Give, change or take a role. Errors `invalid_role`, `not_found`, `target_suspended`, `last_founder` |
| `admin_staff_list(actor)` | all | Everyone with a role, with email |
| `admin_search_users(actor, query, filter 'all'\|'banned'\|'reported'\|'strikes'\|'staff', max_rows, skip)` | all | Username, name or email; with `total_count` |
| `admin_user_detail(actor, target) → jsonb` | all | Profile, email, providers, sign-in and activity, scans, crews, follows, reports both ways, notices, map tips, log |
| `admin_moderation_queue(actor)` | all | `moderation_queue()` plus `owner_suspended`, `owner_role` |
| `admin_moderate(actor, report_type, report_id, decision, message, reason) → jsonb` | founder, admin (`ban`: ban) | `moderation_resolve` with the reason logged; returns `{ objects, banned_user }` for the server to delete and ban in Auth |
| `admin_suspend(actor, target, days 1\|7\|30\|null, reason) → { ban_duration, banned_until }` | founder, admin | Timed suspension (keeps crews and follows) or permanent ban (removes them). Errors `invalid_days`, `reason_required`, `cannot_target_self`, `staff_target` |
| `admin_unban(actor, target, reason)` | founder, admin | Clears the ban; the server sets Auth `ban_duration = 'none'` |
| `admin_override_score(actor, scan_id, new_score, reason)` | founder | New `score` and `tier` (`tier_for_score`); `original_score` keeps the model's. Errors `invalid_score`, `not_scored`, `reason_required` |
| `admin_remove_scan(actor, scan_id, reason) → text` | founder, admin | Deletes the scan, notices the owner, closes its reports; returns the photo key in `scans` |
| `admin_crews(actor, query, max_rows, skip)`, `admin_crew_detail(actor, crew_id)`, `admin_round_standings(actor, competition_id)` | all | Crews, members, rounds, plans, duels; a round's points as `competition_standings` counts them |
| `admin_scans(actor, user_query, bar_query, crew_id, from_at, to_at, min_score, max_score, status_filter, adjusted, max_rows, skip)`, `admin_scan_detail(actor, scan_id)` | all | Scan look-ups |
| `admin_bar_tips(actor) → { reports, suggestions, offenders }` | all | The open bar reports with Claude's check, waiting suggestions, people with strikes |
| `admin_resolve_bar_report(actor, bar_id, 'keep'\|'remove', reason) → { objects }` | founder, admin | `keep_reported_bar` / `remove_reported_bar` (remove needs a reason) |
| `admin_decide_suggestion(actor, bar_id, 'approve'\|'reject', reason) → { objects }` | founder, admin | `approve_suggested_bar` / `reject_suggested_bar` |
| `admin_bars(actor, query, country_filter, stout_filter, reported_only, pending_only, max_rows, skip)`, `admin_bar_detail(actor, bar_id)` | all | Bar look-ups |
| `admin_update_bar(actor, bar_id, fields jsonb, reason)` | founder, admin | Any of `name, address, lat, lng, country, opening_hours, serves_food, has_live_music, has_terrace, shows_football, stout ('yes'\|'likely'\|null)`; `invalid_bar` |
| `admin_add_bar(actor, name, address, lat, lng, country, osm_ref, opening_hours, serves_food, has_live_music, pours_stout, reason) → { bar_id, duplicate }` | founder, admin | Public and confirmed; links the OSM candidate. Errors `invalid_bar`, `osm_ref_taken` |
| `admin_merge_preview(actor, keep_id, drop_id)`, `admin_merge_bars(actor, keep_id, drop_id, reason)` | all / founder | Moves scans, ratings and favourites (keep's win on a clash), plans, reports, checks, tips, uploads and the candidate, then deletes drop. Errors `same_bar`, `pending_bar` |
| `admin_delete_bar(actor, bar_id, reason) → { objects }` | founder | Deletes the bar and its scans; candidate becomes `no` |
| `admin_add_bar_upload(actor, bar_id, path, width, height)`, `admin_set_bar_upload_hidden(actor, upload_id, hide, reason)`, `admin_set_google_photos(actor, bar_id, hidden int[], cover, reason)` | founder, admin | Bar photos |
| `admin_set_spend_cap(actor, kind, cap, reason)` | founder | `spend_caps` (`usd` up to 500, `calls` up to 5,000, whole). `invalid_cap` |
| `admin_set_min_app_version(actor, version, reason)` | founder (`manage`) | Forced updates (migration `20261121120000`): the oldest iOS version allowed to run (`app_versions`, one row). `'1.2'` or `'1.2.3'`, else `invalid_version`; `'1.0.0'` blocks nobody. The portal also refuses a value above the version live on the App Store (`version_not_live`). Logged as `app.min_version` |
| `admin_stats_growth/scans/social(actor, from_day, to_day) → jsonb`, `admin_stats_money(actor, months)` | all | The Numbers page (days in Amsterdam time, at most 400 days; `invalid_range`) |

**Founders manage everything** (migration `20261118140000_portal_founder_crud.sql`, permission `manage`, founders only). Each follows the app's own rules (word filter, one owner per crew, 20 members, no overlapping rounds, a plan can't move into the past, the username format) and writes the log.

| RPC | What |
|---|---|
| `admin_create_profile(actor, user_id, username, display_name, avatar_color, reason)` | The profile for an Auth user the server just created (email confirmed, no password). Errors `invalid_username`, `username_taken`, `invalid_display_name`, `invalid_avatar_color` |
| `admin_update_profile(actor, target, fields {username, display_name, avatar_color, clear_avatar}, reason) → { objects }` | Edit a profile; removing the photo returns it for deletion |
| `admin_note_email_change(actor, target, old_email, new_email, reason)` | Logs an email change the server made in Auth |
| `admin_send_notice(actor, target, message, reason)` | A `warning` notice, shown once in the app |
| `admin_delete_map_tip`, `admin_remove_follow`, `admin_remove_block`, `admin_delete_rating`, `admin_user_relations` | Strikes and tips, follows, blocks, ratings |
| `admin_create_crew(actor, name, emoji, owner_id, prize_text, round_length, reason) → uuid` | A crew with its owner; its first round starts as in the app |
| `admin_update_crew`, `admin_regenerate_invite`, `admin_clear_crew_photo`, `admin_delete_crew` | Edit, new code, remove the photo, delete (with members, rounds, plans, duels) |
| `admin_add_member`, `admin_remove_member → boolean (crew still exists)`, `admin_set_crew_owner` | Members (`group_full`, `already_member`) |
| `admin_save_round(actor, crew_id, round_id\|null, title, prize_text, starts_at, ends_at, reason)`, `admin_end_round`, `admin_delete_round` | Rounds (`invalid_round`, `round_overlap`) |
| `admin_update_plan(actor, plan_id, fields {title, note, location_text, bar_id, starts_at, cancelled}, reason)`, `admin_delete_plan`, `admin_remove_rsvp`, `admin_delete_duel` | Plans, RSVPs, duels (`invalid_plan`, `starts_in_past`). `admin_delete_duel` stays but the portal no longer shows duels (archived 20 Nov 2026). |
| `admin_create_scan(actor, user_id, client_scan_id, bar_id, score, taken_at, timezone, at_bar, reason) → uuid` | A split added by hand (photo uploaded first to `scans/<user>/<client_scan_id>.jpg`; model `manual (founder)`; night worked out as score-scan does) |
| `admin_update_scan(actor, scan_id, fields {bar_id, at_bar, counts_for_group, created_at}, reason)` | Move a split to another bar, change "at the bar", which crew it counts for (`''` = all their crews; phase 11) or its time (the night follows) |

**Spend caps.** `spend_caps (kind pk 'scan'|'cell_research'|'bar_report_check'|'google_photo'|'google_details'|'google_search', cap, unit 'usd'|'calls', updated_by, updated_at)`, seeded with the `config.ts` values. `score-scan`, `import-bars` and `bar-photos` read it with `_shared/caps.ts` (`spendCap`), falling back to `config.ts` if the row is missing or unreadable.

**Bars.** New columns `opening_hours` (≤300, OSM syntax; seeded from `bar_candidates.tags`), `google_photos_hidden int[]`, `google_photo_cover int`. The app (build 11) selects `opening_hours`.

## 4. Storage

- **Buckets `avatars` and `crew-photos`** (feedback round 2, migration `20261104100000_photos_and_stats.sql`): private, JPEG, 2 MB. Keys `<user_id>/<uuid>.jpg` and `<group_id>/<uuid>.jpg`; a new photo always gets a new name, so the app caches by key. Avatars: upload and delete in your own folder, readable by any signed-in user. Crew photos: the owner uploads and deletes, members read. Set them with an update of `profiles.avatar_path` (null clears) and `set_crew_photo(for_group uuid, photo_path text|null)` (owner only; errors `not_owner`, `photo_missing`).
- **Bucket:** `scans`, private. JPEG only, 5 MB max.
- **Object key (inside the bucket):** `<user_id>/<client_scan_id>.jpg`, with the user id lowercased as Postgres prints it (`auth.uid()::text`). Use `userId.uuidString.lowercased()`.
- **Upload:** only into your own folder.
  - Use `upsert: false`. Clients can't update or delete objects.
  - If a retry returns "already exists", treat it as uploaded.
- **Read:** your own photos, or photos of anyone you share a group with. Show them through **signed URLs** (`createSignedURL`) and cache them.
- **`scans.photo_path`** is stored as `scans/<uid>/<client_scan_id>.jpg` (SPEC section 8), lowercase. Strip the `scans/` bucket prefix before calling the Storage API, which takes the key relative to the bucket (`Scan.storageKey` in the app).

## 4y. Splitsy leaderboard (23 Nov 2026)

`global_leaderboard(month_start date default null)` (authenticated) → `[{ rank, user_id, username, display_name,
avatar_color, avatar_path, points, split_count, best_score, is_me }]`: the top 100 of a calendar month (Amsterdam
time) plus your own row. `month_start` is the 1st of a month, at most 24 months back, never ahead (`invalid_month`);
null = this month. Points = the sum of all scored splits' scores. Leaves out suspended accounts and
`profiles.on_global_leaderboard = false` (each user may update that column on their own row); hides blocked people
both ways. `admin_global_leaderboard(actor, month_start)` (service role, any staff) is the portal's copy.

## 4z. Forced updates (21 Nov 2026)

`min_app_version() → text` (anon and authenticated, security definer): the oldest iOS version still allowed to run,
e.g. `'1.0.0'`. Builds from 1.2.0 (12) call it at launch and whenever they return to the foreground (at most once a
minute), keep the last value on the phone (`LocalStore.minimumAppVersion`) and cover the whole app with
`UpdateRequiredView` (only an "Update Splitsy" button to the App Store) when their own `CFBundleShortVersionString` is
older. A failed call changes nothing. Founders set it on the portal's Numbers page (`admin_set_min_app_version`).

1.0.0 (build 10) and 1.1.0 (build 11) have no update screen. Since 24 Nov 2026 `score-scan` stops them instead: it
reads the build from iOS's default User-Agent (`GSPOT/11 CFNetwork/… Darwin/…`; the app sets none of its own) and,
when that build's version is below the minimum, answers `426 update_required` (section 5), which those builds show on
their "scan failed" screen. Everything else in them keeps working. Mapping in `score-scan/app_version.ts`.

## 5. Edge function `score-scan`

`POST /functions/v1/score-scan`, with the user's JWT as `Authorization: Bearer …`. The function checks the JWT itself (`verify_jwt = false` in `config.toml`, so both legacy and new signing keys work) and writes `scans` with the service role. Code: `supabase/functions/score-scan/`; every tunable value is in `config.ts`.

### Preflight

`{ "preflight": true, "timezone": "Europe/Amsterdam" }` → `200 { "cooldown_until": iso|null, "attempts_left": int, "scoring_paused_until": iso|null }` (the last since phase 09: the monthly cap is reached). Nothing is scored or stored. The scanner calls it when it opens.

### Score

Request:

```json
{ "client_scan_id": "uuid", "photo_path": "scans/<uid>/<client_scan_id>.jpg",
  "bar_id": "uuid|null", "lat": 52.37, "lng": 4.89, "timezone": "Europe/Amsterdam",
  "source": "camera|library", "taken_at": "iso, library photos only" }
```

`lat`/`lng` are both set or both null. Upload the photo first. `source` and `taken_at` arrived in 1.1.0 (phase 11); without `source` the photo counts as a camera photo (older builds).

**Library photos** (phase 11): with `source = "library"`, a missing or unreadable `taken_at`, one older than `MAX_LIBRARY_PHOTO_AGE_HOURS = 12`, or one more than 10 minutes in the future is stored as `rejected` with `reject_reason = 'old_photo'`, without a model call (it costs nothing). The date comes from the phone (the photo's EXIF), so this stops casual cheating, not a determined cheater. The app refuses such photos before uploading.

**Reject reasons:** `not_a_real_photo` (phase 11: the model says it's a screenshot, a photo of a screen or of a printed photo; any source), `not_a_stout`, `low_confidence`, `line_not_visible`, `g_not_found`, `bad_measurements`, `old_photo` (phase 11, above).

| Status | Body | Meaning |
|---|---|---|
| 200 | `{ scan, display, cooldown_until }` | `scan.status` is `scored` (with `display`) or `rejected` (`display` null, `scan.reject_reason` set). |
| 503 | `{ error: "scoring_paused", message, resumes_at }` | Phase 09: the global monthly cap is reached (`spend_caps` kind `scan`, editable in the portal since phase 10; `MONTHLY_SCAN_CAP_USD = 50` in `config.ts` is the fallback). No model call, nothing stored, the attempt doesn't count. Each scan reserves `SCAN_RESERVE_USD` in `paid_usage` (kind `scan`) first and settles to the real cost from the response's token usage (`MODEL_PRICES`). |
| 429 | `{ retry_after_seconds, reason }` | `reason` is `cooldown` (20 min after the last scored scan) or `nightly_limit` (30 attempts per night, rejected and failed included). |
| 502 | `{ error: "scoring_unavailable", message, scan }` | The model call failed (timeout, API error, refusal, bad output). A `failed` row is stored. |
| 400 | `{ error, message }` | `invalid_request`, `invalid_timezone`, `unknown_bar`, `profile_required` |
| 426 | `{ error: "update_required", message }` | 24 Nov 2026: a 1.0.0 or 1.1.0 build (User-Agent build 10 or 11) whose version is below `min_app_version()` (section 4z). Checked after the idempotency lookup, so an already stored scan is still returned. Nothing stored or counted; a fresh photo is removed. The message tells them to update in the App Store. |
| 401 / 403 / 404 / 409 | `{ error, message }` | `unauthorized` / `photo_not_owned` (path isn't `scans/<you>/<client_scan_id>.jpg`) / `photo_not_found` / `client_scan_id_taken` (someone else's id) |

`display` = `{ tier_label, message, offset_percent }`, for example `{ "Solid", "Overshot: the line is 18% of a G below the split", 18 }`. The app's `ScanCopy` builds the same message from a row for history.

**Idempotency and retry:** sending the same `client_scan_id` again returns the stored `scored` or `rejected` row unchanged. A `failed` row is **scored again in place** (same id, `created_at` reset), so Retry reuses the id and doesn't need a new upload.

**`measurements`** holds the model's raw output (SPEC 5.2 fields, plus `is_live_photo_of_real_glass` since phase 11). Scored rows also get `measurements.derived = { target_y, g_h }`, so the app draws the target line without repeating the scoring math.

**Other behaviour:** `night_key` is computed from the request time in `timezone` (nights start at 06:00). `at_bar` = distance to `bar_id` ≤ 150 m (false without a location). The first scored scan with `at_bar = true` confirms an unconfirmed bar.

**Model call:** structured outputs (`output_config.format` with the SPEC 5.2 schema), not forced tool use, because the default model `claude-sonnet-5-5` rejects forced `tool_choice`. Secrets: `ANTHROPIC_API_KEY` (required), `SCORING_MODEL` (default `claude-sonnet-5-5`), `SCORING_EFFORT` (default `medium`), and for testing only `RATE_LIMIT_EXEMPT_USER_IDS` (comma-separated user ids that skip the cooldown and nightly limit; removed from gspot before launch). 30 s timeout, one retry, and Anthropic's server-side refusal fallback (`fallbacks: "default"`).

## 5a. Edge function `delete-account`

`POST /functions/v1/delete-account`, with the user's JWT as `Authorization: Bearer …`, no body. Like score-scan, the function checks the JWT itself (`verify_jwt = false`). Code: `supabase/functions/delete-account/`.

1. Removes every object under `<user_id>/` in the `scans` and `avatars` buckets (the auth user can't be deleted while it owns objects).
2. Deletes the auth user (`auth.admin.deleteUser`). Everything else follows by cascade:
   - `profiles` → `scans`, `group_members` (owner transfer and empty-crew deletion by `group_members_after_delete`), `event_rsvps`, `bar_ratings` (bar aggregates updated by trigger);
   - trigger `profiles_before_delete` first deletes the user's events with `starts_at > now()`; older ones keep `created_by = null`. (Until feedback round 1 it also deleted their unfinished competitions; rounds now belong to the crew and stay.)
   - `bars.created_by` becomes null.

| Status | Body | Meaning |
|---|---|---|
| 200 | `{ deleted: true }` | Done. Also returned when the auth user was already gone. |
| 401 | `{ error: "unauthorized", message }` | No or invalid JWT. |
| 500 | `{ error: "storage_failed" \| "delete_failed" \| "internal_error", message }` | Nothing was signed out; safe to call again. |

The app calls it from Settings > Delete account (typed `DELETE` confirmation), then clears the local session, the cached profile, reminders and cached photos, and shows onboarding.

## 5d. Edge functions `apple-token`, `moderate`, `notify-report` (phase 09)

All three check the caller themselves (`verify_jwt = false`).

- **`delete-account`, founders' path** (phase 10): `{ user_id, reason }` with a founder's JWT deletes that account (same clean-up), after `staff_can(caller, 'delete_account')`; `400 cannot_target_self`, `409 staff_target`, `404 not_found`, `400 reason_required`. Logged as `user.delete`.
- **`apple-token`** (user JWT): `{ authorization_code, client_id }` (`client_id` is the app's bundle ID, `com.altepost.GSPOT` or `.dev`) → `{ stored: true }`; `502 apple_failed` when Apple refuses the code. Signs an ES256 client secret with the Sign in with Apple key (secrets `APPLE_TEAM_ID`, `APPLE_SIWA_KEY_ID`, `APPLE_SIWA_PRIVATE_KEY`; code in `functions/_shared/apple.ts`) and stores the refresh token in `apple_tokens`. `delete-account` revokes it at `https://appleid.apple.com/auth/revoke` before deleting the user (a failed revoke is logged; the account is still deleted).
- **`moderate`** (user JWT, founders and admins (`is_admin()`, from `staff_roles` since phase 10), else `403 not_allowed`): `{ action: "list" }` → `{ reports: [...] }` (each `moderation_queue` item plus `photo_url`, a 10-minute signed link); `{ action: "resolve", report_type, report_id, decision, message? }` → `{ resolved: true }`, `404 not_found`, `409 already_handled`.
- **`notify-report`** (`x-worker-secret`): `{ report_type, id }` emails `REPORT_NOTIFY_EMAIL` (with an "Open in portal" link to `PORTAL_URL/moderation?report=<id>` since phase 10) through Gmail SMTP on port 465 (Supabase blocks 25 and 587) with `REPORT_SMTP_USER` / `REPORT_SMTP_PASS`. `{ "test": true }` sends a test email and returns the SMTP error if it fails.

## 5c. Edge function `bar-photos`

`POST /functions/v1/bar-photos` with the user's JWT (`verify_jwt = false`, checked in the function). Code: `supabase/functions/bar-photos/`, caps in `spend_caps` (phase 10; `config.ts` values are the fallback).

Phase 10 additions:
- Every list leaves out the Google photos a founder or admin hid (`bars.google_photos_hidden`, positions in Google's list) and puts `bars.google_photo_cover` first.
- `"include_uploads": true` (build 11 and later) puts Splitsy's own photos (`bar_uploads`, private bucket `bar-photos`) first: `{ name: "splitsy/<upload id>", width, height, author: "Splitsy", author_uri: null }`, and `source` is `splitsy` when only those exist. `{ "photo_name": "splitsy/<id>" }` returns a one-hour signed link. Older builds never get uploads.
- `"manage": true` (staff only, `403 not_allowed` otherwise): `{ google: [{ index, name, width, height, author, author_uri }], uploads: [{ id, path, width, height, hidden }], source, hidden, cover }`, every photo including hidden ones; `{ photo_name, manage: true }` also signs hidden uploads.

- `{ "bar_id": "<uuid>" }` → `{ photos: [{ name, width, height, author, author_uri }], source }`, `source` one of `google`, `no_match`, `cap_reached`, `unavailable`, `not_configured` (no `GOOGLE_PLACES_API_KEY` secret). Photos is empty unless `google`.
- `{ "photo_name": "places/…/photos/…" }` → `{ uri }`, a short-lived Google image URL without the key. `429 cap_reached` past the monthly photo cap.
- Each Google call is counted in `google_places_usage` via `claim_google_call(kind, cap)` (service role only), so the monthly total never passes the cap.
- Show Google's credit on every photo ("Google Maps · author", linking to `author_uri`). Don't store photos or photo names.

## 5b. Edge function `import-bars` (not for clients)

Puts the bars that pour the stout on the map, cell by cell (SPEC 4.2, phase 08). Every request needs the `x-worker-secret` header, which equals the `IMPORT_WORKER_SECRET` function secret; Vault holds the same value (`import_worker_secret`) plus the function URL (`import_bars_url`) for `pg_cron` and `kick_bar_import`.

- `{ "action": "import_cells" }` → `{ imported: [{ cell, status, country, candidates, bars }] }`. Claims one cell (`claim_bar_cells`: fewest tries first, so new cells beat cells that keep failing, and a cell left `importing` by a dead run is picked up again after 5 minutes; runs can overlap), fetches it from Overpass (one try per server, up to 55 s each), works out the free verdicts and stores them with `store_cell_import`. A failed fetch goes back to the queue (`fail_bar_cell`: 1, 2, 4, 8 minutes, then a day). Cells whose country isn't in `ALLOWED_COUNTRIES` become `out_of_region`.
- `{ "action": "research_cells" }` → `{ cell, outcome, found, matched, cost_usd }` or `{ skipped: "disabled" | "no_work" | "budget_cap" }`. Claims the busiest unresearched cell (`claim_research_cell`), reserves `RESEARCH_RESERVE_USD` with `reserve_paid_spend('cell_research', amount, MONTHLY_RESEARCH_CAP_USD)`, calls Claude Haiku 5.5 (up to 2 web searches), settles the real cost (`settle_paid_spend`) and stores `yes`/`likely` matches through `finish_bar_candidate`. Ends with `finish_cell_research`. Off while `PAID_RESEARCH_ENABLED = false`.
- `{ "action": "review_reports" }` (feedback round 5) → `{ bar, outcome, verdict, cost_usd }` or `{ skipped: "disabled" | "no_work" | "budget_cap" }`. Claims one reported bar (`claim_bar_report_check`), reserves `REPORT_CHECK_RESERVE_USD` under `reserve_paid_spend('bar_report_check', amount, MONTHLY_REPORT_CHECK_CAP_USD = 3)`, asks Claude Haiku 5.5 (up to 3 web searches, the `report_check` tool) and stores the verdict with `finish_bar_report_check`. A failure or the cap counts as a try (3 tries, an hour apart). Cron `review-bar-reports` every 5 minutes while one is due; `report_bar` also wakes it. Off while `REPORT_CHECKS_ENABLED = false`.
- Cron jobs, every minute while there's work: `import-bars-cells` and `import-bars-cell-research`. Pause one with `select cron.alter_job((select jobid from cron.job where jobname = 'import-bars-cells'), active := false);`. The phase 03b job `import-bars-research` and `request_bar_import(area)` were removed.
- Fill an area ahead of time from the SQL editor: `select public.queue_bar_cells(min_lat, min_lng, max_lat, max_lng);` (at most 400 cells, region only).
- Spend this month: `select * from paid_usage order by month desc;`. Per cell: `bar_cells.research_note`.
- Service-role-only RPCs: `claim_bar_cells`, `fail_bar_cell`, `store_cell_import`, `claim_research_cell`, `finish_cell_research`, `reserve_paid_spend`, `settle_paid_spend`, `queue_bar_cells`, `finish_bar_candidate` (and the internal `place_candidate_bar`, `kick_bar_import`, `bar_cell_settings`).
- Secrets: `ANTHROPIC_API_KEY` (shared with `score-scan`), `IMPORT_WORKER_SECRET`.

## 6. Realtime

These tables are in the `supabase_realtime` publication: `scans`, `events`, `event_rsvps`, `group_members`.

- RLS applies, so you only receive rows you could select.
- **Filters:**
  - `events`: `group_id=eq.<id>`
  - `group_members`: `group_id=eq.<id>`
  - `scans`: `user_id=in.(...)`
  - `event_rsvps` has no `group_id`. Subscribe without a filter (RLS already limits it to your groups) and ignore events you don't show.
- **Deletes** only carry the primary key (`old_record`) and can't be filtered. Refetch on any delete.

**How the app uses it (phase 05).** While a crew screen or leaderboard is visible, `GroupService.liveUpdates` opens one channel with:
- `scans` inserts **and updates** for `user_id=in.(<members>)` (a retried `failed` scan is scored in place, which is an update), then refetches standings and recent splits, debounced by 400 ms;
- `group_members` changes for `group_id=eq.<id>`, plus unfiltered deletes checked against `old_record.group_id`, then refetches the crew (a removed member sees "You're no longer in this crew").

The channel is removed when the screen disappears.

**Phase 06.** While a crew screen or a plan's detail screen is visible, `EventService.liveUpdates` opens a second channel with:
- `events` changes for `group_id=eq.<id>`, plus unfiltered `events` deletes → refetch the plans (debounced by 400 ms);
- unfiltered `event_rsvps` changes (RLS limits them to your crews) → refetch only when `event_id` is one of the plans on screen.

After every refetch the app re-syncs the local reminders (`EventReminders.sync`), which is how a time edited by the creator moves the reminder on other phones. Without push notifications, a phone that doesn't open the app keeps the old reminder until it does.

`competitions` isn't in the publication: the app refetches at `starts_at` and `ends_at` instead, which is also when the winner celebration appears.

---

## 7. Deviations from SPEC section 6 (and why)

| Change | Why |
|---|---|
| `profiles.display_name` 1–40, `avatar_color` must be `#RRGGBB` uppercase, `age_confirmed_at default now()` | Basic validation. The default saves the client a step. |
| `bars.name` 1–120, `address` ≤300, lat/lng range checks | Basic validation. |
| `scans`: tier checked against the 5 tier keys; a scored row must have score/mode/direction/tier; a rejected row must have reject_reason | Keeps rows written by the edge function consistent. |
| `groups.emoji` 1–16 characters, `invite_code` format check | Validation. Emoji ZWJ sequences can be several code points. |
| Unique index: one `owner` per group | Invariant for ownership transfer. |
| `competitions.title` 1–60, `prize_text` must be non-empty, exclusion constraint against overlapping windows (`btree_gist`) | Validation; protection against overlap through edits. |
| `create_competition` rejects `starts_at` more than 5 minutes in the past | Prevents backdating a competition to count earlier scans. |
| `events.title` 1–60, `location_text` ≤120, `bar_id` and `location_text` not both set; `created_by default auth.uid()` | The spec says bar **or** free text. The default simplifies inserts. |
| `event_rsvps.created_at` added | Spec: every table has `created_at`. |
| Extra RPC `group_preview_by_code` | The phase 05 join sheet needs name and member count before the user is a member, and RLS hides the group until then. |
| `competition_standings` also returns `username` | Handy for the UI. |
| Member limit (20) and bar dedupe radius (30 m) are constants inside `join_group_by_code` and `add_bar` | Database rules, not used by the edge function. `config.ts` stays for scoring and rate limits. |
| Extra indexes: `bars(lat,lng)`, `scans(user_id, created_at desc)`, `group_members(user_id)`, `competitions(group_id, ends_at desc)`, `events(group_id, starts_at)`, `event_rsvps(user_id)` | Query paths used by the RPCs and the app. |

### Phase 04 deviations

| Change | Why |
|---|---|
| Structured outputs instead of forced `tool_choice` | `claude-sonnet-5-5` returns a 400 on forced tool use. Same schema, same guarantee of valid JSON. |
| Retrying a `failed` scan re-scores the same row | Otherwise Retry with the same `client_scan_id` would only get the failed row back. |
| `measurements.derived` | The app needs `target_y` to draw the overlay, and scoring math stays server-side. |
| Preflight request | The shutter can show the cooldown before a photo is taken and uploaded. |

### Phase 05 deviations

| Change | Why |
|---|---|
| Extra RPC `group_past_competitions` | Past competitions with their winners in one call, instead of one `competition_standings` call per competition. |
| Competitions can start later (optional start time in the create sheet) | Editing is only allowed before `starts_at`; with "start now" only, nobody could ever edit. |

### Phase 08 deviations

| Change | Why |
|---|---|
| Europe only, not worldwide | Wouter's call on 11 Nov 2026 ("we are Europe based for now"). |
| Per-pub research replaced by one research call per cell | Per-pub research cost about $10 for Amsterdam and left most pubs unknown. |
| `{action: "import", area}`, `{action: "research"}`, `request_bar_import(area)` and the `AREAS` list removed | Replaced by cells; `queue_bar_cells` covers the admin case. |
| `finish_bar_candidate` now uses `place_candidate_bar`, which never lowers an existing bar's `stout_confidence` | A later `likely` shouldn't downgrade a bar checked by hand. |

### Phase 07 deviations

| Change | Why |
|---|---|
| Trigger `profiles_before_delete`: an account's not-yet-started plans are deleted with it | With `created_by = null` nobody could edit, cancel or delete them (Wouter's call, phase 07). Unfinished competitions were deleted too until feedback round 1; rounds now belong to the crew. |

### Phase 06 deviations

| Change | Why |
|---|---|
| Trigger `events_check_starts_at` (`starts_in_past`) | The spec only asks for the check in the create sheet; the server now enforces it too, like `create_competition`. |
| Events stay "upcoming" until 3 hours after the start | Tonight's plan shouldn't drop into Past at 20:01. |
| No reminder for a plan less than an hour away | It would fire immediately. |
| A plan can be deleted only after it's cancelled (app rule; RLS allows the creator to delete any time) | Cancel is the normal way to call a plan off, and it keeps the history visible for the crew. |

## 8. Adding migrations later

- Never edit an applied migration; add a new file.
- New functions in `public` are **not** executable by `anon` or `PUBLIC`, but **are** executable by `authenticated` by default. Internal helpers should `revoke execute ... from authenticated`.
- New tables are not readable by `anon`, but `authenticated` gets full privileges by default. Revoke and grant explicitly, enable RLS, and add tests.
- Add any new realtime table to the publication explicitly.
