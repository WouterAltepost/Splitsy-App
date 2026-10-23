# Phase 03b: Bar data and pour ratings

Added on 23 Oct 2026, between phases 04 and 05: the map should be filled for users, not by them, and users want to know where the pint is good.

## Goal

The map shows the bars that pour the stout, starting with Amsterdam, and users rate how good the pint is at each bar.

## Read first

- `docs/SPEC.md` sections 4.2 ("Where bars come from") and 4.9.
- `docs/API.md` (bars, `bar_ratings`, `import-bars`).

## Build

1. **Migration:**
   - `bars` gets `source`, `osm_ref`, `stout_confidence`, `stout_evidence_url`, `rating_count` and `rating_avg`.
   - New tables: `bar_candidates` (internal) and `bar_ratings`, with RLS.
   - RPCs: `rate_bar`, `clear_bar_rating`, `my_bar_rating`, `best_bars_nearby`, plus the worker RPCs `claim_bar_candidates` and `finish_bar_candidate`.
   - `pg_cron` + `pg_net` run the research worker every minute while there's work.
2. **Edge function `import-bars`:**
   - **import:** an OpenStreetMap area becomes candidates. Several Overpass servers, with retries.
   - **research:** free OSM verdicts first; then Claude Haiku 5.5 with one web search per pub (budget mode, hard $16 cap) reports `yes`, `likely`, `no` or `unknown` with an evidence link. `yes` and `likely` go on the map.
   - Shared-secret auth, a daily cap, and usage and cost recorded per candidate.
3. **iOS:**
   - **Bar sheet:** the pour rating (average, count, your own rating) and a 1–10 picker.
   - **Map:** a rating badge on pins with 3 or more ratings, and a **Best pours nearby** list.
   - **Attribution:** imported bars show "Bar data © OpenStreetMap contributors".
4. **Tests:** pgTAP for ratings and the pipeline; Deno tests for the import parsing and verdict checks.

## Acceptance (Wouter tests)

- [ ] Over Amsterdam, the map shows the imported bars without anyone adding them.
- [ ] Open an imported bar: the attribution line shows. Rate it, change the rating, remove it. The average and count follow.
- [ ] With 3 ratings (three test accounts), the pin shows the badge.
- [ ] Best pours nearby lists rated bars, best first. Tapping one shows it on the map.
- [ ] "+ Add a bar" still works for a bar the import missed.

## Out of scope

- Importing the area the user is in automatically. The pipeline supports it; the trigger from the app comes later.
- Rating moderation.
- Showing the research evidence in the app.
