-- Pour ratings and the bar import pipeline (phase 03b).
begin;
create extension if not exists pgtap with schema extensions;
select plan(24);

insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-00000000000a', 'alice@test.local'),
  ('b0000000-0000-0000-0000-00000000000b', 'bob@test.local'),
  ('c0000000-0000-0000-0000-00000000000c', 'carol@test.local');

insert into public.profiles (id, username, display_name, avatar_color) values
  ('a0000000-0000-0000-0000-00000000000a', 'alice', 'Alice', '#B5654A'),
  ('b0000000-0000-0000-0000-00000000000b', 'bob',   'Bob',   '#C9A24B'),
  ('c0000000-0000-0000-0000-00000000000c', 'carol', 'Carol', '#7FA06A');

insert into public.bars (id, name, lat, lng) values
  ('e1000000-0000-0000-0000-000000000001', 'The Stag',   52.3700, 4.8900),
  ('e1000000-0000-0000-0000-000000000002', 'Three Nines', 52.3710, 4.8910),
  ('e1000000-0000-0000-0000-000000000003', 'Lone Ten',    52.3720, 4.8920);

-- ---------------------------------------------------------------------------
-- Rating as Alice
-- ---------------------------------------------------------------------------
set local role authenticated;
set local request.jwt.claims to '{"sub":"a0000000-0000-0000-0000-00000000000a","role":"authenticated"}';

select is(
  (select rating_count from public.rate_bar('e1000000-0000-0000-0000-000000000001', 9)),
  1, 'Rating a bar counts one rating'
);
select is(
  (select rating_avg from public.bars where id = 'e1000000-0000-0000-0000-000000000001'),
  9.0::numeric, 'The average follows the rating'
);
select is(
  (select rating_avg from public.rate_bar('e1000000-0000-0000-0000-000000000001', 7)),
  7.0::numeric, 'Rating again changes the rating instead of adding one'
);
select is(
  (select rating_count from public.bars where id = 'e1000000-0000-0000-0000-000000000001'),
  1, 'Still one rating after changing it'
);
select throws_ok(
  $$ select public.rate_bar('e1000000-0000-0000-0000-000000000001', 11) $$,
  'P0001', 'invalid_rating', 'Ratings above 10 are refused'
);
select throws_ok(
  $$ select public.rate_bar('e1000000-0000-0000-0000-000000000001', 0) $$,
  'P0001', 'invalid_rating', 'Ratings below 1 are refused'
);
select throws_ok(
  $$ select public.rate_bar('e1000000-0000-0000-0000-0000000000ff', 8) $$,
  'P0001', 'bar_not_found', 'Rating an unknown bar fails'
);
select throws_ok(
  $$ insert into public.bar_ratings (bar_id, user_id, rating)
     values ('e1000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-00000000000a', 9) $$,
  '42501', null, 'Clients cannot write bar_ratings directly'
);
select is(public.my_bar_rating('e1000000-0000-0000-0000-000000000001'), 7, 'my_bar_rating returns your rating');
select is(public.my_bar_rating('e1000000-0000-0000-0000-000000000002'), null, 'my_bar_rating is null when you have not rated');

-- ---------------------------------------------------------------------------
-- Bob and Carol
-- ---------------------------------------------------------------------------
set local request.jwt.claims to '{"sub":"b0000000-0000-0000-0000-00000000000b","role":"authenticated"}';
select public.rate_bar('e1000000-0000-0000-0000-000000000001', 10);
select is(
  (select rating_avg from public.bars where id = 'e1000000-0000-0000-0000-000000000001'),
  8.5::numeric, 'Two ratings average out'
);
select is(
  (select count(*)::int from public.bar_ratings), 1, 'You only see your own ratings'
);

select public.rate_bar('e1000000-0000-0000-0000-000000000002', 9);
set local request.jwt.claims to '{"sub":"c0000000-0000-0000-0000-00000000000c","role":"authenticated"}';
select public.rate_bar('e1000000-0000-0000-0000-000000000002', 9);
select public.rate_bar('e1000000-0000-0000-0000-000000000003', 10);
set local request.jwt.claims to '{"sub":"a0000000-0000-0000-0000-00000000000a","role":"authenticated"}';
select public.rate_bar('e1000000-0000-0000-0000-000000000002', 9);

select is(
  (select name from public.best_bars_nearby(52.371, 4.891, 3000, 10) limit 1),
  'Three Nines', 'Three 9s outrank a single 10'
);
select is(
  (select count(*)::int from public.best_bars_nearby(52.371, 4.891, 3000, 10)),
  3, 'Best pours lists every rated bar in range'
);
select is(
  (select count(*)::int from public.best_bars_nearby(40.0, -3.7, 3000, 10)),
  0, 'Best pours is empty far away'
);

select is(
  (select rating_count from public.clear_bar_rating('e1000000-0000-0000-0000-000000000001')),
  1, 'Clearing your rating removes it'
);
select is(
  (select rating_avg from public.bars where id = 'e1000000-0000-0000-0000-000000000001'),
  10.0::numeric, 'The average updates after clearing'
);

-- The pipeline is off limits for clients.
select throws_ok(
  $$ select * from public.bar_candidates $$,
  '42501', null, 'Clients cannot read bar_candidates'
);
select throws_ok(
  $$ select public.finish_bar_candidate('node/1', 'yes', null, null, null, null) $$,
  '42501', null, 'Clients cannot finish candidates'
);

-- ---------------------------------------------------------------------------
-- Import pipeline, as the database owner (what the function's service role does)
-- ---------------------------------------------------------------------------
reset role;

insert into public.bar_candidates (osm_ref, area, name, address, lat, lng) values
  ('node/101', 'test', 'Imported Pub', 'Kade 1, Amsterdam', 52.3800, 4.9000),
  ('node/102', 'test', 'the stag',     null,                52.3701, 4.8901),
  ('node/103', 'test', 'Cocktail Spot', null,               52.3900, 4.9100),
  ('node/104', 'test', 'Flaky Bar',     null,               52.3950, 4.9150);

select is(
  (select count(*)::int from public.claim_bar_candidates(10)),
  4, 'Pending candidates can be claimed'
);

select isnt(
  public.finish_bar_candidate('node/101', 'yes', 'https://example.com/taps', 'On tap per menu', 'test-model', '{}'),
  null, 'A yes verdict puts the bar on the map'
);
select is(
  (select source || '/' || stout_confidence from public.bars where osm_ref = 'node/101'),
  'osm/yes', 'The new bar is marked as imported, with its confidence'
);

select is(
  public.finish_bar_candidate('node/102', 'likely', null, 'Irish pub', 'test-model', '{}'),
  'e1000000-0000-0000-0000-000000000001'::uuid,
  'A likely verdict links to the user-added bar with the same name nearby'
);

select public.finish_bar_candidate('node/103', 'no', null, 'Cocktails only', 'test-model', '{}');
select public.finish_bar_candidate('node/104', 'error', null, null, 'test-model', null, 'timeout');
select is(
  (select string_agg(osm_ref || '=' || status, ',' order by osm_ref) from public.bar_candidates
   where osm_ref in ('node/103', 'node/104')),
  'node/103=no,node/104=pending', 'A no stays off the map; an error goes back to pending for a retry'
);

select * from finish();
rollback;
