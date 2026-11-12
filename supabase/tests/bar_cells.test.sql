-- Phase 08: on-demand import by map cell, store_cell_import, and the hard monthly cap on paid research.
begin;
create extension if not exists pgtap with schema extensions;
select plan(34);

insert into auth.users (id, email) values
  ('c0000000-0000-0000-0000-00000000000a', 'cells-a@example.com'),
  ('c0000000-0000-0000-0000-00000000000b', 'cells-b@example.com');
insert into public.profiles (id, username, display_name, avatar_color) values
  ('c0000000-0000-0000-0000-00000000000a', 'cellsa', 'Cells A', '#D9A441'),
  ('c0000000-0000-0000-0000-00000000000b', 'cellsb', 'Cells B', '#D9A441');

-- ---------------------------------------------------------------------------
-- request_bar_cells, as a client
-- ---------------------------------------------------------------------------
set local role authenticated;
set local request.jwt.claims to '{"sub":"c0000000-0000-0000-0000-00000000000a","role":"authenticated"}';

-- A small view over Amsterdam: 52.36–52.41, 4.88–4.92 spans 2 x 2 cells of 0.05°.
select is(
  public.request_bar_cells(52.36, 4.88, 52.41, 4.92),
  '{"cells": 4, "pending": 4, "done": 0, "failed": 0, "outside": 0, "limited": 0, "too_wide": false}'::jsonb,
  'New cells in view are queued and reported as pending'
);
select is(
  public.request_bar_cells(52.36, 4.88, 52.41, 4.92)->>'pending', '4',
  'Asking again queues nothing new; the cells are still pending'
);
select is(
  (public.request_bar_cells(51.0, 3.0, 53.0, 6.0))->>'too_wide', 'true',
  'A wide view imports nothing'
);
select is(
  public.request_bar_cells(40.71, -74.01, 40.74, -73.97),
  '{"cells": 2, "pending": 0, "done": 0, "failed": 0, "outside": 2, "limited": 0, "too_wide": false}'::jsonb,
  'New York is outside the region: nothing queued'
);
select throws_ok(
  $$ select public.request_bar_cells(52.4, 4.9, 52.3, 4.8) $$,
  'P0001', 'invalid_bounds', 'Inverted bounds are rejected'
);
select throws_ok(
  $$ select * from public.bar_cells $$,
  '42501', null, 'Clients cannot read bar_cells'
);
select throws_ok(
  $$ select * from public.paid_usage $$,
  '42501', null, 'Clients cannot read paid_usage'
);
select throws_ok(
  $$ select public.reserve_paid_spend('cell_research', 0.01, 100) $$,
  '42501', null, 'Clients cannot reserve paid spend'
);
select throws_ok(
  $$ select public.store_cell_import('1047:97', 'NL', 'x', '[]'::jsonb) $$,
  '42501', null, 'Clients cannot store imports'
);
select throws_ok(
  $$ select public.queue_bar_cells(52.0, 4.0, 52.1, 4.1) $$,
  '42501', null, 'Clients cannot queue cells in bulk'
);

-- ---------------------------------------------------------------------------
-- As the database owner (what the function's service role does)
-- ---------------------------------------------------------------------------
reset role;

select is(
  (select string_agg(id, ',' order by id) from public.bar_cells),
  '1047:97,1047:98,1048:97,1048:98', 'Four cells exist, ids are lat_index:lng_index'
);
select is(
  (select min_lat || ',' || min_lng || ',' || max_lat || ',' || max_lng from public.bar_cells where id = '1047:97'),
  '52.35,4.85,52.4,4.9', 'A cell knows its bounds'
);
select is(
  (select count(*)::int from public.bar_cell_requests where user_id = 'c0000000-0000-0000-0000-00000000000a'),
  4, 'The requests are recorded for demand'
);

-- The per-user daily limit: pretend user A already queued 40 cells today.
insert into public.bar_cells (id, min_lat, min_lng, max_lat, max_lng, created_by)
select '900:' || g, 45, 0, 45.05, 0.05, 'c0000000-0000-0000-0000-00000000000a' from generate_series(1, 36) g;
set local role authenticated;
set local request.jwt.claims to '{"sub":"c0000000-0000-0000-0000-00000000000a","role":"authenticated"}';
select is(
  public.request_bar_cells(48.86, 2.31, 48.88, 2.34)->>'limited', '1',
  'Past 40 new cells a day, a user queues no more'
);
set local request.jwt.claims to '{"sub":"c0000000-0000-0000-0000-00000000000b","role":"authenticated"}';
select is(
  public.request_bar_cells(48.86, 2.31, 48.88, 2.34)->>'pending', '1',
  'Another user can still queue that cell'
);
reset role;
delete from public.bar_cells where id like '900:%';

-- Claiming and failing.
select is(
  (select count(*)::int from public.claim_bar_cells(2)), 2, 'An import run claims cells'
);
select is(
  (select count(*)::int from public.bar_cells where status = 'importing'), 2, 'Claimed cells are importing'
);
select public.fail_bar_cell(id, 'overpass busy') from public.bar_cells where status = 'importing' and id <> '1047:97';
select is(
  (select status from public.bar_cells where last_error = 'overpass busy' limit 1), 'queued',
  'A failed fetch goes back to the queue'
);
select ok(
  (select next_attempt_at > now() from public.bar_cells where last_error = 'overpass busy' limit 1),
  'and waits before the next try'
);

-- store_cell_import, with a user-added bar that the import should link to.
insert into public.bars (id, name, lat, lng, created_by)
values ('c1000000-0000-0000-0000-000000000001', 'The Tara', 52.37001, 4.89001, 'c0000000-0000-0000-0000-00000000000a');
insert into public.bar_candidates (osm_ref, area, name, lat, lng, status, model)
values ('node/203', 'amsterdam', 'Old Researched Bar', 52.371, 4.871, 'no', 'claude-haiku-5-5');

select is(
  public.store_cell_import('1047:97', 'NL', 'Amsterdam, Netherlands', '[
    {"osm_ref": "node/201", "name": "The Tara", "address": "Rusland 2", "lat": 52.37, "lng": 4.89,
     "tags": {"amenity": "pub"}, "verdict": "yes", "note": "OSM lists the stout"},
    {"osm_ref": "node/202", "name": "Molly Malone''s", "address": null, "lat": 52.36, "lng": 4.86,
     "tags": {"amenity": "pub", "outdoor_seating": "yes"}, "verdict": "likely", "note": "Irish pub"},
    {"osm_ref": "node/203", "name": "Old Researched Bar", "address": null, "lat": 52.371, "lng": 4.871,
     "tags": {"amenity": "pub", "theme": "irish"}, "verdict": "likely", "note": "Irish pub"},
    {"osm_ref": "node/204", "name": "Cocktail Corner", "address": null, "lat": 52.38, "lng": 4.88,
     "tags": {"amenity": "bar"}, "verdict": "unknown", "note": "No free signal."}
  ]'::jsonb),
  '{"bars": 2, "candidates": 4}'::jsonb,
  'An import stores the candidates and puts the yes/likely ones on the map'
);
select is(
  (select bar_id from public.bar_candidates where osm_ref = 'node/201'),
  'c1000000-0000-0000-0000-000000000001'::uuid,
  'A free yes links to the user-added bar with the same name nearby'
);
select is(
  (select source || '/' || stout_confidence || '/' || status || '/' || coalesce(has_terrace::text, 'null')
   from public.bars where osm_ref = 'node/202'),
  'osm/likely/confirmed/true', 'A new imported bar is confirmed (since 12 Nov 2026), likely, with its terrace from OSM'
);
select is(
  (select status from public.bar_candidates where osm_ref = 'node/203'),
  'no', 'Earlier research saying no is kept'
);
select is(
  (select status || '/' || research_status || '/' || country || '/' || bar_count from public.bar_cells where id = '1047:97'),
  'done/none/NL/2', 'The cell is done and waits for research'
);

-- Re-importing is idempotent.
select is(
  public.store_cell_import('1047:97', 'NL', 'Amsterdam, Netherlands', '[
    {"osm_ref": "node/202", "name": "Molly Malone''s", "address": null, "lat": 52.36, "lng": 4.86,
     "tags": {"amenity": "pub"}, "verdict": "likely", "note": "Irish pub"}
  ]'::jsonb)->>'bars',
  '0', 'A second import adds no bars twice'
);
select is(
  (select count(*)::int from public.bars where osm_ref = 'node/202'), 1, 'Still one bar'
);

-- Out of region: nothing stored.
select is(
  public.store_cell_import('1048:97', 'MA', 'Somewhere, Morocco', '[]'::jsonb, false),
  '{"bars": 0, "candidates": 0}'::jsonb, 'An out-of-region cell stores nothing'
);
select is(
  (select status from public.bar_cells where id = '1048:97'), 'out_of_region', 'and is marked out of region'
);

-- Research claim order and attempts.
select is(
  (select id from public.claim_research_cell()), '1047:97', 'The imported cell with unknown candidates is claimed for research'
);
select public.finish_cell_research('1047:97', 'none');
select is(
  (select research_status || '/' || research_attempts from public.bar_cells where id = '1047:97'),
  'none/0', 'Giving a cell back unused does not count as a try'
);

-- ---------------------------------------------------------------------------
-- The hard monthly cap
-- ---------------------------------------------------------------------------
select is(
  (select count(*)::int from generate_series(1, 4) g
   where public.reserve_paid_spend('cell_research', 0.12, 0.40) is not null),
  3, 'At a $0.40 cap, only three $0.12 reservations fit; the fourth is refused'
);
select public.settle_paid_spend('cell_research', date_trunc('month', now() at time zone 'utc')::date, 0.12, 0.03);
select is(
  (select cost_usd::text || '/' || calls from public.paid_usage where kind = 'cell_research'),
  '0.2700/3', 'Settling replaces the reservation with the real cost; refused calls are not counted'
);

-- ---------------------------------------------------------------------------
-- Claim order: a cell left "importing" by a dead run doesn't wait behind cells that keep failing
-- ---------------------------------------------------------------------------
update public.bar_cells set status = 'done' where status in ('queued', 'importing', 'failed');
insert into public.bar_cells (id, min_lat, min_lng, max_lat, max_lng, status, attempts, claimed_at, next_attempt_at) values
  ('901:1', 45, 0, 45.05, 0.05, 'queued', 3, now() - interval '1 minute', now() - interval '1 minute'),
  ('901:2', 45, 0, 45.05, 0.05, 'importing', 1, now() - interval '10 minutes', now() - interval '1 hour');
select is(
  (select id from public.claim_bar_cells(1)), '901:2', 'A stuck cell with fewer tries goes before a cell that keeps failing'
);
select is(
  (select id from public.claim_bar_cells(1)), '901:1', 'and the failing cell comes next'
);

select * from finish();
rollback;
