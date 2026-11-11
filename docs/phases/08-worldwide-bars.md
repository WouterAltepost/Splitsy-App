# Phase 08: Stout bars everywhere

Added on 11 Nov 2026. A brief, not a finished plan: research first, then propose a plan in plan mode.

## Goal

Wherever a user opens the map, anywhere in the world, the bars that pour stout show up, without anyone adding them by hand. Bars found once are saved in the database, so the next user in that area gets them instantly and nothing is fetched again on every app launch.

## Wouter's decisions (11 Nov 2026)

1. **Coverage:** anywhere in the world, automatically, from TestFlight on.
2. **Only likely and confirmed bars on the map**, as today. No "maybe" pins for pubs nobody has checked yet.
3. **Budget:**
   - Ideally free.
   - At most **€10–15 a month** for paid lookups (AI research or a paid places API).
   - A hard monthly cap in config enforces it, like `bar-photos/config.ts`.
   - Default to the lower end. Follow the spending rule: state the absolute total and get a yes before anything paid runs.
4. Wouter asked whether there's a registered source of stout bars instead of AI search. See "What exists" below; check it again and widen the search.

## What exists today (read the code, don't trust this blindly)

- **`import-bars` edge function** (`supabase/functions/import-bars/`):
  - `{action: "import", area}` pulls every `pub`, `bar` and `biergarten` in a named OSM area from Overpass into `bar_candidates`.
  - `{action: "research"}` is called every minute by `pg_cron`. It gives free OSM verdicts first, then Claude Haiku 5.5 with one web search per **pub** gives `yes`, `likely`, `no` or `unknown`.
  - `yes` and `likely` become `bars` with `source = 'osm'`, unconfirmed.
  - Areas are a hard-coded list in `config.ts`; only `amsterdam` exists.
  - `RESEARCH_BUDGET_USD = 16` is a **lifetime** total, not monthly. $10.11 of it is spent.
- **Amsterdam results, live:**
  - 603 candidates: 373 pubs, 228 bars, 2 beer gardens.
  - Verdicts: yes 33, likely 23, no 35, unknown 512.
  - The research cost about $10, and most pubs still came back "unknown". Per-pub AI research doesn't scale worldwide.
- **Bars in the live database:** 60 in total, 53 from OSM and 7 added by hand. On 2 Nov Wouter checked them by hand and all are confirmed (migration `20261102120000_confirm_all_bars.sql`).
- **App:**
  - The map loads bars for the visible region with RPC `bars_in_bounds`, debounced when the camera settles.
  - "+ Add a bar" (MKLocalSearch → `add_bar`) is the fallback.
  - Scans at a bar confirm it.
  - Imported bars show the ODbL credit "Bar data © OpenStreetMap contributors".
- **Specs:** SPEC 4.2, "Where bars come from", already says "Automatic import of the area the user is in is planned, not built." The 03b phase doc lists it as out of scope.

## What exists outside (quick check on 11 Nov; verify and dig deeper)

- **No public dataset or API of "pubs that serve stout"** was found.
  - The brand's pub finders, and the UK operator Great Local Pubs' finder, have no public data. Scraping them raises terms issues, and the brand rules forbid using the brand in the app.
- **Untappd:** venue tap lists are not in the public API. They're only in Untappd for Business, and only with the venue's own key.
- **OpenStreetMap:** `drink:*` tags exist, but specific beers are rarely tagged and there's no standard key for stout. It's free and global: every pub and bar is there, just not what it pours.
- **Worth checking:**
  - Google Places (New): `servesBeer` is generic, the terms allow storing only the place ID, and pricing and free tiers differ per SKU. Could a Text Search for the stout near a point serve as a signal?
  - Foursquare Places (tips and tastes, free tier?).
  - Overture Maps (free places data; categories only?).
  - Anything else that lists draught beers per venue.

## Directions to evaluate (ideas, not decisions)

1. **On-demand import by map cell**, the core of this phase:
   - Split the world into cells, for example by geohash or a fixed grid.
   - When the map settles over a cell nobody has imported, the server imports it once from Overpass by bounding box. Track a status and `imported_at` per cell, and refresh after a long interval.
   - Rate limits per user and in total. Respect Overpass fair use.
   - The app shows a calm "Looking for stout bars here…" state, then the bars appear.
   - The existing candidate, verdict and bar pipeline is reused, keyed by cell instead of a named area.
2. **Free signals that make a bar "likely":**
   - The existing OSM tags and Irish-pub detection.
   - A **country prior**: in Ireland and the UK almost every pub pours stout. Check whether `amenity=pub` there can be `likely` for free, and in which other countries a prior holds.
   - Anything else in OSM tags or names.
3. **Cheaper paid research:**
   - Instead of one search per pub, run one search per city or cell ("best pint of stout in <city>"). Match the bars named in the results to OSM candidates.
   - Research where users actually are first, for example cells people open or bars near scans.
   - Everything stays under a hard monthly cap.
4. **Users fill the gaps:**
   - Hidden "unknown" pubs can't be voted on from the map, so think about how a user marks one as serving stout. Today that's "+ Add a bar" plus scans. A "Serves stout here?" step in Add a bar might work.
5. **Measure before building:**
   - Do a free dry run (Overpass only, no AI) for a few test cities, for example Amsterdam, Dublin, Berlin, Barcelona and New York.
   - Count how many bars each free signal would put on the map. Show Wouter the numbers so he can judge whether "only likely and confirmed" leaves the map too empty outside Ireland and the UK.

## Constraints

- Everything in `CLAUDE.md` applies:
  - Migrations only as new files.
  - Ask before the first remote push or deploy.
  - No secrets in git.
  - No new third-party dependencies without asking.
- Brand rules: the brand name may appear only in research prompts and stored evidence, never in the UI.
- Keep the ODbL attribution for OSM data. Check the terms of any other source before storing its data; Google allows only place IDs.
- Copy never encourages drinking more.
- **A parallel session handles TestFlight and the App Store** (signing team, `project.pbxproj` signing settings, removing the demo data, `docs/TESTFLIGHT.md`).
  - Don't touch signing or the demo data script.
  - Pull or check `git status` before committing, to avoid conflicts.

## Done when (draft; finalize in the plan)

- Opening the map in a city nobody has imported yet fills it with likely stout bars within about a minute, and instantly on the next visit.
- Paid spend is capped per month in one config file, and the cap is proven to stop calls (pgTAP or Deno test).
- SPEC 4.2, API.md and this file are updated to what was built.

## What was built (11 Nov 2026)

Plan approved by Wouter on 11 Nov 2026, with these decisions:
- **Europe only for now.** The US and the rest of the world are out.
- **Country prior for Ireland and the UK.**
- **Paid research capped at $10 a month**. Switched on the same day, after Wouter's explicit yes at deploy time.

Full description: SPEC 4.2 "Where bars come from" and API.md §5b.

**Free dry run.** Overpass only, $0, city-sized boxes. "Free pins" is what the free signals and the prior would put on the map.

| City | Venues | Free pins |
|---|---|---|
| Amsterdam | 595 | 12 |
| Dublin | 585 | 458 |
| London | 3,461 | 2,332 |
| Berlin | 1,891 | 19 |
| Munich | 593 | 7 |
| Barcelona | 1,596 | 16 |
| Paris | 2,166 | 59 |
| New York | 1,710 | 68 (now out of scope) |

Outside Ireland and the UK the map needs the paid research per cell.

**Data sources checked:**
- No open "pubs that pour stout" dataset exists.
- Google Places terms forbid building our own data from its results.
- Foursquare: tips are Premium. Overture: bulk files only, no Irish pub category. ohsome: blocks extraction. Untappd: business key only.
- OSM `theme=irish` is a useful extra free tag.

**Built:**
- Migration `20261111120000_bar_cells.sql`:
  - tables `bar_cells`, `bar_cell_requests` and `paid_usage`, plus a new `bar_candidates.cell` column;
  - client RPC `request_bar_cells`;
  - service-role RPCs, two cron jobs, and the old per-pub job removed.
- `import-bars` actions:
  - `import_cells` (Overpass by cell, with `is_in` for the country and town);
  - `research_cells` (Claude Haiku 5.5, one call per cell, hard monthly cap).
- App:
  - the map calls `request_bar_cells` when the camera settles;
  - "Looking for stout bars here…" while a cell is imported, with bars appearing as they arrive;
  - "Couldn't look for bars here. Try again" on failure;
  - "Europe only for now. Add a bar here" outside the region.
- Debug screens `mapImporting` and `mapOutside`.

**Done when (final):**
- Opening the map over a new European area queues its cells and wakes the importer.
  - When Overpass has room, the bars appear within about a minute; the next visit is instant.
  - On busy days the cell retries in the background: 1, 2, 4 and 8 minutes, then daily.
- Paid spend is capped per month in `import-bars/config.ts`. The cap is proven by:
  - pgTAP: `reserve_paid_spend` refuses past the cap;
  - Deno: no Claude call without a reservation.
- SPEC 4.2, API.md and this file describe what was built.

Pushed and deployed to gspot on 11 Nov 2026: migration `20261111120000_bar_cells.sql` and `import-bars`.
