-- Bars: add_bar dedupe, nearest_bars, bars_in_bounds, bar_crew_highlights.
begin;
create extension if not exists pgtap with schema extensions;
select plan(13);

-- Independent of the bars that migrations add to every fresh database (the Rotterdam and Germany fills).
truncate public.bars cascade;

insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-00000000000a', 'alice@test.local'),
  ('b0000000-0000-0000-0000-00000000000b', 'bob@test.local'),
  ('c0000000-0000-0000-0000-00000000000c', 'carol@test.local');

insert into public.profiles (id, username, display_name, avatar_color) values
  ('a0000000-0000-0000-0000-00000000000a', 'alice', 'Alice', '#B5654A'),
  ('b0000000-0000-0000-0000-00000000000b', 'bob',   'Bob',   '#C9A24B'),
  ('c0000000-0000-0000-0000-00000000000c', 'carol', 'Carol', '#7FA06A');

insert into public.groups (id, name, emoji, invite_code) values
  ('d1000000-0000-0000-0000-000000000001', 'Crew AB', '🍺', 'AAAAAA');
insert into public.group_members (group_id, user_id, role) values
  ('d1000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'owner'),
  ('d1000000-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-00000000000b', 'member');

set local role authenticated;
set local request.jwt.claims to '{"sub":"a0000000-0000-0000-0000-00000000000a","role":"authenticated"}';

select set_config('test.stag', id::text, true)
from public.add_bar('The Stag', '1 Main St', 52.37, 4.89);

select is(
  (select status from public.bars where id = current_setting('test.stag')::uuid),
  'unconfirmed', 'A new bar starts unconfirmed'
);
select is(
  (select id from public.add_bar('  the   STAG ', null, 52.3701, 4.8901)),
  current_setting('test.stag')::uuid,
  'Same name (case and whitespace insensitive) about 13 m away returns the existing bar'
);
select isnt(
  (select id from public.add_bar('The Stag', null, 52.3705, 4.89)),
  current_setting('test.stag')::uuid,
  'Same name about 55 m away is a different bar'
);
select isnt(
  (select id from public.add_bar('The Fox', null, 52.37, 4.89)),
  current_setting('test.stag')::uuid,
  'A different name at the same spot is a different bar'
);
select is((select count(*)::int from public.bars), 3, 'Three bars exist');
select throws_ok(
  $$select public.add_bar('   ', null, 52.37, 4.89)$$,
  'P0001', 'invalid_bar_name', 'A blank name is rejected'
);

select is(
  (select count(*)::int from public.nearest_bars(52.37, 4.89, 40, 5)),
  2, 'nearest_bars respects the radius'
);
select is(
  (select count(*)::int from public.nearest_bars(52.37, 4.89, 150, 1)),
  1, 'nearest_bars respects max_results'
);
select ok(
  (select bool_and(distance_m between 0 and 150) and max(distance_m) > 50
   from public.nearest_bars(52.37, 4.89, 150, 5)),
  'nearest_bars returns distances in metres'
);
select is(
  (select count(*)::int from public.bars_in_bounds(52.36, 4.88, 52.38, 4.90)),
  3, 'bars_in_bounds returns bars inside the region'
);
select is(
  (select count(*)::int from public.bars_in_bounds(51.0, 3.0, 51.1, 3.1)),
  0, 'bars_in_bounds ignores bars outside the region'
);

-- Scans at The Stag. Bob: 95 and 80 (best counts once). Alice: 70. Carol (not crew): 100.
-- Not counted: Bob 99 not at the bar, Alice rejected.
reset role;
insert into public.scans (client_scan_id, user_id, bar_id, photo_path, at_bar, timezone, night_key,
                          status, reject_reason, mode, direction, tier, score)
select gen_random_uuid(), v.u, current_setting('test.stag')::uuid, 'x.jpg', v.at_bar, 'UTC', '2026-10-20',
       v.status, case when v.status = 'rejected' then 'line_not_visible' end,
       case when v.status = 'scored' then 'branded' end,
       case when v.status = 'scored' then 'below' end,
       case when v.status = 'scored' then 'good' end,
       v.score
from (values
  ('b0000000-0000-0000-0000-00000000000b'::uuid, 95, true, 'scored'),
  ('b0000000-0000-0000-0000-00000000000b'::uuid, 80, true, 'scored'),
  ('b0000000-0000-0000-0000-00000000000b'::uuid, 99, false, 'scored'),
  ('a0000000-0000-0000-0000-00000000000a'::uuid, 70, true, 'scored'),
  ('a0000000-0000-0000-0000-00000000000a'::uuid, null, true, 'rejected'),
  ('c0000000-0000-0000-0000-00000000000c'::uuid, 100, true, 'scored')
) as v(u, score, at_bar, status);

set local role authenticated;
set local request.jwt.claims to '{"sub":"a0000000-0000-0000-0000-00000000000a","role":"authenticated"}';
select results_eq(
  $$select user_id, score from public.bar_crew_highlights(current_setting('test.stag')::uuid)$$,
  $$values ('b0000000-0000-0000-0000-00000000000b'::uuid, 95), ('a0000000-0000-0000-0000-00000000000a'::uuid, 70)$$,
  'Crew highlights: best at-bar scan per person, crew only, highest first'
);

set local request.jwt.claims to '{"sub":"c0000000-0000-0000-0000-00000000000c","role":"authenticated"}';
select results_eq(
  $$select user_id, score from public.bar_crew_highlights(current_setting('test.stag')::uuid)$$,
  $$values ('c0000000-0000-0000-0000-00000000000c'::uuid, 100)$$,
  'Someone without a crew only sees their own best'
);

select * from finish();
rollback;
