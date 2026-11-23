-- Phase 11 batch 1: every scored split counts for round points (at a bar or not), crowns stay at-bar, and a split
-- can count for one crew only (scans.counts_for_group, set_scan_crew, leaving a crew falls back to all crews).
begin;
create extension if not exists pgtap with schema extensions;
select plan(17);

insert into auth.users (id, email) values
  ('f0000000-0000-0000-0000-00000000000f', 'founder@test.local'),
  ('a0000000-0000-0000-0000-00000000000a', 'alice@test.local'),
  ('b0000000-0000-0000-0000-00000000000b', 'bob@test.local'),
  ('c0000000-0000-0000-0000-00000000000c', 'carol@test.local');
insert into public.profiles (id, username, display_name, avatar_color) values
  ('f0000000-0000-0000-0000-00000000000f', 'fern', 'Fern', '#B5654A'),
  ('a0000000-0000-0000-0000-00000000000a', 'alice', 'Alice', '#B5654A'),
  ('b0000000-0000-0000-0000-00000000000b', 'bob', 'Bob', '#C9A24B'),
  ('c0000000-0000-0000-0000-00000000000c', 'carol', 'Carol', '#7FA06A');
delete from public.staff_roles;
insert into public.staff_roles (user_id, role) values ('f0000000-0000-0000-0000-00000000000f', 'founder');

-- Crew 1: Alice + Bob. Crew 2: Alice + Carol. Crew 3: Bob + Carol (Alice isn't in it).
insert into public.groups (id, name, emoji, invite_code) values
  ('91000000-0000-0000-0000-000000000001', 'Crew 1', '🍺', 'AAAAAA'),
  ('92000000-0000-0000-0000-000000000002', 'Crew 2', '🍻', 'BBBBBB'),
  ('93000000-0000-0000-0000-000000000003', 'Crew 3', '🥃', 'CCCCCC');
insert into public.group_members (group_id, user_id, role) values
  ('91000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'owner'),
  ('91000000-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-00000000000b', 'member'),
  ('92000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-00000000000a', 'owner'),
  ('92000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000c', 'member'),
  ('93000000-0000-0000-0000-000000000003', 'b0000000-0000-0000-0000-00000000000b', 'owner'),
  ('93000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-00000000000c', 'member');

-- A running round in crews 1 and 2 (last 5 days), and an ended round in crew 1 (30 to 20 days ago).
insert into public.competitions (id, group_id, title, starts_at, ends_at) values
  ('c1000000-0000-0000-0000-000000000001', '91000000-0000-0000-0000-000000000001', 'Round',
   now() + interval '1 minute', now() + interval '10 days'),
  ('c2000000-0000-0000-0000-000000000002', '92000000-0000-0000-0000-000000000002', 'Round',
   now() + interval '1 minute', now() + interval '10 days');
insert into public.competitions (id, group_id, title, starts_at, ends_at) values
  ('c3000000-0000-0000-0000-000000000003', '91000000-0000-0000-0000-000000000001', 'Round',
   now() + interval '20 days', now() + interval '21 days');
update public.competitions set starts_at = now() - interval '5 days' where id in
  ('c1000000-0000-0000-0000-000000000001', 'c2000000-0000-0000-0000-000000000002');
update public.competitions set starts_at = now() - interval '30 days', ends_at = now() - interval '20 days'
where id = 'c3000000-0000-0000-0000-000000000003';

insert into public.bars (id, name, lat, lng, status) values
  ('ba000000-0000-0000-0000-00000000000a', 'Bar X', 52.37, 4.89, 'confirmed');

insert into public.scans (id, client_scan_id, user_id, bar_id, photo_path, at_bar, counts_for_group, timezone, night_key,
                          status, mode, direction, tier, score, created_at)
select v.id::uuid, gen_random_uuid(), v.u::uuid, case when v.at_bar then 'ba000000-0000-0000-0000-00000000000a'::uuid end,
       'x.jpg', v.at_bar, v.crew::uuid, 'Europe/Amsterdam', current_date - v.days_ago, 'scored', 'branded', 'on', 'good',
       v.score, now() - make_interval(days => v.days_ago)
from (values
  -- Alice: 80 at Bar X for all crews; 90 away from a bar for crew 1 only; 95 at Bar X for crew 2 only.
  ('5a000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', true, null, 80, 3),
  ('5a000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-00000000000a', false, '91000000-0000-0000-0000-000000000001', 90, 2),
  ('5a000000-0000-0000-0000-000000000003', 'a0000000-0000-0000-0000-00000000000a', true, '92000000-0000-0000-0000-000000000002', 95, 1),
  -- Bob: 85 at Bar X, 100 away from a bar (counts for points, never for a crown), 60 away in the ended round.
  ('5b000000-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-00000000000b', true, null, 85, 2),
  ('5b000000-0000-0000-0000-000000000002', 'b0000000-0000-0000-0000-00000000000b', false, null, 100, 1),
  ('5b000000-0000-0000-0000-000000000003', 'b0000000-0000-0000-0000-00000000000b', false, null, 60, 25),
  -- Carol: 70 at Bar X.
  ('5c000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-00000000000c', true, null, 70, 2)
) as v(id, u, at_bar, crew, score, days_ago);

-- Rounds count splits made after joining (23 Nov 2026): these fixtures date splits back, so date the memberships back too.
update public.group_members set joined_at = now() - interval '400 days';
set local role authenticated;
set local request.jwt.claims to '{"sub":"a0000000-0000-0000-0000-00000000000a","role":"authenticated"}';

-- Round points
select results_eq(
  $$select user_id, points from public.competition_standings('c1000000-0000-0000-0000-000000000001') order by user_id$$,
  $$values ('a0000000-0000-0000-0000-00000000000a'::uuid, 170), ('b0000000-0000-0000-0000-00000000000b'::uuid, 185)$$,
  'Crew 1: splits away from a bar count; a split meant for crew 2 does not'
);
select results_eq(
  $$select user_id, points from public.competition_standings('c2000000-0000-0000-0000-000000000002') order by user_id$$,
  $$values ('a0000000-0000-0000-0000-00000000000a'::uuid, 175), ('c0000000-0000-0000-0000-00000000000c'::uuid, 70)$$,
  'Crew 2: the all-crews split and the crew-2 split count, the crew-1 split does not'
);
select is(
  (select jsonb_array_length(winners) from public.group_past_competitions('91000000-0000-0000-0000-000000000001')
   where id = 'c3000000-0000-0000-0000-000000000003'),
  1, 'Past rounds crown a winner whose only split was away from a bar'
);

-- Crowns: at-bar only, per crew, and the crew choice applies.
reset role;
select is(
  (select user_id from public.crew_crown_holders()
   where group_id = '91000000-0000-0000-0000-000000000001' and bar_id = 'ba000000-0000-0000-0000-00000000000a'),
  'b0000000-0000-0000-0000-00000000000b'::uuid,
  'Crew 1 crown: Bob''s 85 beats Alice''s 80; her 95 is for crew 2 only, his 100 away from a bar never counts'
);
select is(
  (select user_id from public.crew_crown_holders()
   where group_id = '92000000-0000-0000-0000-000000000002' and bar_id = 'ba000000-0000-0000-0000-00000000000a'),
  'a0000000-0000-0000-0000-00000000000a'::uuid, 'Crew 2 crown: Alice''s crew-2 split counts there'
);

-- Portal standings follow the same rule.
select is(
  (select points from public.admin_round_standings('f0000000-0000-0000-0000-00000000000f', 'c1000000-0000-0000-0000-000000000001')
   where user_id = 'b0000000-0000-0000-0000-00000000000b'),
  185, 'Portal standings count splits away from a bar too'
);

-- Round Winner badge (Bob won the ended crew-1 round with a split away from a bar).
set local role authenticated;
set local request.jwt.claims to '{"sub":"b0000000-0000-0000-0000-00000000000b","role":"authenticated"}';
select ok(
  exists (select 1 from public.profile_badges('b0000000-0000-0000-0000-00000000000b') where badge = 'round_winner'),
  'Round Winner uses the same rule'
);

-- set_scan_crew
select throws_ok(
  $$select public.set_scan_crew('5a000000-0000-0000-0000-000000000001', null)$$,
  'P0002', 'not_found', 'Only your own splits'
);
set local request.jwt.claims to '{"sub":"a0000000-0000-0000-0000-00000000000a","role":"authenticated"}';
select throws_ok(
  $$select public.set_scan_crew('5a000000-0000-0000-0000-000000000001', '93000000-0000-0000-0000-000000000003')$$,
  '42501', 'not_a_member', 'Only a crew you are in'
);
select lives_ok(
  $$select public.set_scan_crew('5a000000-0000-0000-0000-000000000001', '91000000-0000-0000-0000-000000000001')$$,
  'Alice points her all-crews split at crew 1'
);
select is(
  (select points from public.competition_standings('c2000000-0000-0000-0000-000000000002')
   where user_id = 'a0000000-0000-0000-0000-00000000000a'),
  95, 'It no longer counts for crew 2'
);
select is(
  (select points from public.competition_standings('c1000000-0000-0000-0000-000000000001')
   where user_id = 'a0000000-0000-0000-0000-00000000000a'),
  170, 'It still counts for crew 1'
);
select lives_ok(
  $$select public.set_scan_crew('5a000000-0000-0000-0000-000000000001', null)$$, 'Back to all crews'
);
select is(
  (select points from public.competition_standings('c2000000-0000-0000-0000-000000000002')
   where user_id = 'a0000000-0000-0000-0000-00000000000a'),
  175, 'All crews again'
);
select throws_ok(
  $$update public.scans set counts_for_group = null where id = '5a000000-0000-0000-0000-000000000002'$$,
  '42501', null, 'The client still cannot write scans directly'
);

-- Leaving a crew: splits meant for it count for all your crews again.
reset role;
delete from public.group_members
where group_id = '91000000-0000-0000-0000-000000000001' and user_id = 'a0000000-0000-0000-0000-00000000000a';
select is(
  (select counts_for_group from public.scans where id = '5a000000-0000-0000-0000-000000000002'),
  null, 'Leaving crew 1 sets the crew-1 split back to all crews'
);
select is(
  (select counts_for_group from public.scans where id = '5a000000-0000-0000-0000-000000000003'),
  '92000000-0000-0000-0000-000000000002'::uuid, 'Splits meant for other crews keep their choice'
);

select * from finish();
rollback;
