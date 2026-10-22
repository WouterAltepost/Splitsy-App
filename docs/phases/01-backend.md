# Phase 01: Database schema, security and RPCs

## Goal

The complete Supabase backend for the MVP, except the edge functions:
- all tables
- RLS policies
- RPCs
- the storage bucket and its policies
- Realtime publication

All defined as migrations in the repo and pushed to the remote project.

## Read first

`docs/SPEC.md` sections 4 to 7. The data model in section 6 is the starting point. Improve types or indexes if needed, but document every deviation.

## Build

1. **Migrations** in `supabase/migrations/`, split logically (for example: `..._core_tables.sql`, `..._rls.sql`, `..._rpcs.sql`, `..._storage.sql`, `..._realtime.sql`).
   - All tables, checks, indexes and foreign keys from SPEC section 6.
   - Helper `shares_group(a, b)`.
   - Every RPC from SPEC section 6, with `auth.uid()` checks. Use `security definer` only where needed, always with `set search_path = public`.
   - Invite code generator using the allowed alphabet, retrying on collision.
   - `competition_standings` implementing SPEC section 5.5 exactly: night bests, top N average, qualification, ranking and tie-breaks.
   - RLS policies from SPEC section 7. Scans: **no** insert or update policy for `authenticated`.
   - Private storage bucket `scans` with the folder-based policies from SPEC section 7.
   - Realtime publication for `scans`, `events`, `event_rsvps`, `group_members`.
2. **`supabase/sql/calibrate_unbranded.sql`**: the calibration query from SPEC section 5.4 (read-only).
3. **Tests:** pgTAP tests in `supabase/tests/` (`supabase test db`) for at least:
   - A user cannot read scans or groups of a group they are not in.
   - A user cannot insert into `scans`.
   - `join_group_by_code` works, is idempotent, and respects the member limit.
   - `competition_standings` returns the correct ranking for a seeded fixture: at least 3 users with different numbers of nights and one tie.
   - `add_bar` dedupe works.

   If local testing needs Docker and it isn't available, say so and give Wouter the exact commands.
4. Push with `supabase db push`, **after asking Wouter**.
5. Generate Swift-friendly documentation: a short `docs/API.md` listing each RPC with its parameters and return shape, so the iOS phases can rely on it.

## Acceptance (Wouter tests)

- [ ] `supabase db push` succeeds, and the tables are visible in the Supabase dashboard with RLS enabled (green shield on every table).
- [ ] `supabase test db` passes, or Claude Code explains why it can't run locally and how to run it.
- [ ] The `scans` storage bucket exists and is private.
- [ ] `docs/API.md` exists.

## Out of scope

Edge functions (phase 04 for `score-scan`, phase 07 for `delete-account`). iOS code.
