-- Gamification (feedback round 1): skill level, badges, bar crowns (per crew since 15 Nov 2026) and duels.
begin;
create extension if not exists pgtap with schema extensions;
select plan(18);

insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-00000000000a', 'alice@test.local'),
  ('b0000000-0000-0000-0000-00000000000b', 'bob@test.local'),
  ('c0000000-0000-0000-0000-00000000000c', 'carol@test.local');
insert into public.profiles (id, username, display_name, avatar_color) values
  ('a0000000-0000-0000-0000-00000000000a', 'alice', 'Alice', '#B5654A'),
  ('b0000000-0000-0000-0000-00000000000b', 'bob',   'Bob',   '#C9A24B'),
  ('c0000000-0000-0000-0000-00000000000c', 'carol', 'Carol', '#7FA06A');

-- Alice and Bob share a crew; Carol is a stranger.
insert into public.groups (id, name, emoji, invite_code) values
  ('d1000000-0000-0000-0000-000000000001', 'Crew AB', '🍺', 'AAAAAA');
insert into public.group_members (group_id, user_id, role) values
  ('d1000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'owner'),
  ('d1000000-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-00000000000b', 'member');

insert into public.bars (id, name, lat, lng) values
  ('ba000000-0000-0000-0000-00000000000a', 'Bar X', 52.37, 4.89),
  ('ba000000-0000-0000-0000-00000000000b', 'Bar Y', 52.38, 4.89),
  ('ba000000-0000-0000-0000-00000000000c', 'Bar Z', 52.39, 4.89);

-- Alice: 70 then 90, 88, 86 (three 85+ in a row). Carol beats her at X; Bob has a 100 at Y; only Alice scored at Z.
insert into public.scans (client_scan_id, user_id, bar_id, photo_path, at_bar, timezone, night_key,
                          status, mode, direction, tier, score, created_at)
select gen_random_uuid(), v.u::uuid, v.bar::uuid, 'x.jpg', true, 'Europe/Amsterdam', current_date,
       'scored', 'branded', 'on', 'good', v.score, now() - make_interval(days => v.days_ago)
from (values
  ('a0000000-0000-0000-0000-00000000000a', 'ba000000-0000-0000-0000-00000000000a', 70, 5),
  ('a0000000-0000-0000-0000-00000000000a', 'ba000000-0000-0000-0000-00000000000a', 90, 4),
  ('a0000000-0000-0000-0000-00000000000a', 'ba000000-0000-0000-0000-00000000000b', 88, 3),
  ('a0000000-0000-0000-0000-00000000000a', 'ba000000-0000-0000-0000-00000000000c', 86, 2),
  ('c0000000-0000-0000-0000-00000000000c', 'ba000000-0000-0000-0000-00000000000a', 95, 1),
  ('b0000000-0000-0000-0000-00000000000b', 'ba000000-0000-0000-0000-00000000000b', 100, 1)
) as v(u, bar, score, days_ago);

set local role authenticated;
set local request.jwt.claims to '{"sub":"a0000000-0000-0000-0000-00000000000a","role":"authenticated"}';

-- Skill level and badges
select is(
  (select skill_level from public.profile_stats('a0000000-0000-0000-0000-00000000000a')), 'sharp_eye',
  'An average of 83.5 over the last splits is a sharp eye'
);
select is(
  (select array_agg(badge order by badge) from public.profile_badges('a0000000-0000-0000-0000-00000000000a')
   where badge not in ('sunday_session', 'st_patricks')),
  array['clean_split', 'crowned', 'hat_trick'],
  'Alice has a clean split, a hat-trick and a crown, but no perfect and not five bars'
);
select is(
  (select array_agg(badge order by badge) from public.profile_badges('b0000000-0000-0000-0000-00000000000b')
   where badge not in ('sunday_session', 'st_patricks')),
  array['clean_split', 'crowned', 'perfect_split'],
  'A crew mate''s badges are visible: Bob''s perfect also took a crown'
);
select throws_ok(
  $$select * from public.profile_badges('c0000000-0000-0000-0000-00000000000c')$$,
  '42501', 'not_allowed', 'A stranger''s badges are private'
);

-- Crowns
select results_eq(
  $$select score, is_me, holder_id, display_name from public.bar_crown('ba000000-0000-0000-0000-00000000000a')$$,
  $$values (90, true, 'a0000000-0000-0000-0000-00000000000a'::uuid, 'Alice')$$,
  'Crew crowns: a stranger''s better split (Carol''s 95) doesn''t count, Alice''s 90 holds it in her crew'
);
select results_eq(
  $$select score, holder_id, display_name from public.bar_crown('ba000000-0000-0000-0000-00000000000b')$$,
  $$values (100, 'b0000000-0000-0000-0000-00000000000b'::uuid, 'Bob')$$,
  'A crew mate''s crown shows who holds it'
);
select results_eq(
  $$select bar_id, is_me from public.my_crown_pins() order by bar_id$$,
  $$values ('ba000000-0000-0000-0000-00000000000a'::uuid, true),
           ('ba000000-0000-0000-0000-00000000000b'::uuid, false),
           ('ba000000-0000-0000-0000-00000000000c'::uuid, true)$$,
  'Map pins show the crowns in my crews, held by me or a crew mate'
);

-- Carol has no crew: no crowns to see, and her 95 holds none.
set local request.jwt.claims to '{"sub":"c0000000-0000-0000-0000-00000000000c","role":"authenticated"}';
select is_empty(
  $$select * from public.bar_crown('ba000000-0000-0000-0000-00000000000a')$$,
  'Without crew mates there is no crown to play for'
);
reset role;
select is(
  (select count(*)::int from public.bar_crown_holders() where user_id = 'c0000000-0000-0000-0000-00000000000c'),
  0, 'A player without a crew holds no crowns'
);
set local role authenticated;
set local request.jwt.claims to '{"sub":"a0000000-0000-0000-0000-00000000000a","role":"authenticated"}';

-- Duels
select set_config('test.duel', (public.create_duel('d1000000-0000-0000-0000-000000000001',
  'b0000000-0000-0000-0000-00000000000b', 'day')).id::text, true);
select throws_ok(
  $$select public.create_duel('d1000000-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-00000000000b', 'week')$$,
  'P0001', 'duel_already_open', 'One open duel per pair'
);
select throws_ok(
  $$select public.create_duel('d1000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-00000000000c', 'day')$$,
  'P0001', 'invalid_opponent', 'Only crew mates can be challenged'
);
select throws_ok(
  $$select public.respond_duel(current_setting('test.duel')::uuid, true)$$,
  '42501', 'not_allowed', 'The challenger cannot accept their own challenge'
);

set local request.jwt.claims to '{"sub":"b0000000-0000-0000-0000-00000000000b","role":"authenticated"}';
select is(
  (select ends_at - starts_at from public.respond_duel(current_setting('test.duel')::uuid, true)),
  interval '1 day', 'Accepting starts a 24-hour duel'
);
select results_eq(
  $$select challenger_best, opponent_best, winner_id from public.crew_duels('d1000000-0000-0000-0000-000000000001')$$,
  $$values (null::int, null::int, null::uuid)$$,
  'Running and nobody has scored yet: no winner'
);

-- Fast-forward: the duel ran from two days ago until a second ago. Alice's 86 and Bob's 100 fall inside it.
reset role;
update public.duels set starts_at = now() - interval '2 days 1 minute', ends_at = now() - interval '1 second'
where id = current_setting('test.duel')::uuid;
set local role authenticated;
select results_eq(
  $$select challenger_best, opponent_best, winner_id from public.crew_duels('d1000000-0000-0000-0000-000000000001')$$,
  $$values (86, 100, 'b0000000-0000-0000-0000-00000000000b'::uuid)$$,
  'After the end, the best single split wins'
);

-- A new challenge can be cancelled by the challenger only.
set local request.jwt.claims to '{"sub":"a0000000-0000-0000-0000-00000000000a","role":"authenticated"}';
select set_config('test.duel2', (public.create_duel('d1000000-0000-0000-0000-000000000001',
  'b0000000-0000-0000-0000-00000000000b', 'week')).id::text, true);
set local request.jwt.claims to '{"sub":"b0000000-0000-0000-0000-00000000000b","role":"authenticated"}';
select throws_ok(
  $$select public.cancel_duel(current_setting('test.duel2')::uuid)$$,
  '42501', 'not_allowed', 'The opponent cannot cancel, only decline'
);
set local request.jwt.claims to '{"sub":"a0000000-0000-0000-0000-00000000000a","role":"authenticated"}';
select is(
  (public.cancel_duel(current_setting('test.duel2')::uuid)).status, 'cancelled',
  'The challenger takes it back'
);
select throws_ok(
  $$insert into public.duels (group_id, challenger_id, opponent_id, length)
    values ('d1000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'b0000000-0000-0000-0000-00000000000b', 'day')$$,
  '42501', null, 'Duels are only made through the RPCs'
);

select * from finish();
rollback;
