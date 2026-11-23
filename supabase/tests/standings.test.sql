-- competition_standings per docs/SPEC.md section 5.5: points = the sum of every counted scan (feedback round 4; at a
-- bar or not since 20 Nov 2026),
-- ranking on points, then perfect count, then best score. Average and qualified are still returned.
begin;
create extension if not exists pgtap with schema extensions;
select plan(5);

-- Five crew members (u1..u5) plus an outsider.
insert into auth.users (id, email)
select ('20000000-0000-0000-0000-' || lpad(i::text, 12, '0'))::uuid, 'u' || i || '@test.local'
from generate_series(1, 6) as i;

insert into public.profiles (id, username, display_name, avatar_color)
select ('20000000-0000-0000-0000-' || lpad(i::text, 12, '0'))::uuid, 'user_' || i, 'User ' || i, '#6C7BB5'
from generate_series(1, 6) as i;

insert into public.groups (id, name, emoji, invite_code) values
  ('d1000000-0000-0000-0000-000000000001', 'Crew', '🍺', 'AAAAAA'),
  ('d2000000-0000-0000-0000-000000000002', 'Other', '🍻', 'BBBBBB');

insert into public.group_members (group_id, user_id, role)
select 'd1000000-0000-0000-0000-000000000001',
       ('20000000-0000-0000-0000-' || lpad(i::text, 12, '0'))::uuid,
       case when i = 1 then 'owner' else 'member' end
from generate_series(1, 5) as i;
insert into public.group_members (group_id, user_id, role) values
  ('d2000000-0000-0000-0000-000000000002', '20000000-0000-0000-0000-000000000006', 'owner');

insert into public.bars (id, name, lat, lng, status) values
  ('ba000000-0000-0000-0000-000000000001', 'The Stag', 52.37, 4.89, 'confirmed');

-- Window: the last 10 days until tomorrow. top_n = 3, min_nights = 2.
insert into public.competitions (id, group_id, title, prize_text, starts_at, ends_at, top_n, min_nights) values
  ('c0000000-0000-0000-0000-000000000001', 'd1000000-0000-0000-0000-000000000001',
   'October Split-off', 'Loser buys the first round', now() - interval '10 days', now() + interval '1 day', 3, 2);

insert into public.scans (client_scan_id, user_id, bar_id, photo_path, at_bar, timezone, night_key,
                          status, mode, direction, tier, score, created_at)
select gen_random_uuid(), ('20000000-0000-0000-0000-' || lpad(v.u::text, 12, '0'))::uuid,
       'ba000000-0000-0000-0000-000000000001', 'x.jpg', v.at_bar, 'Europe/Amsterdam', v.night_key,
       'scored', 'branded', 'on', 'good', v.score, now() - make_interval(days => v.days_ago)
from (values
  -- u1: four nights (90, 80, 70, 60) plus a second scan of 75 on the first night.
  --     Every scan adds: 375 points (average 75), 4 nights, best 90.
  (1, 90, true, date '2026-10-10', 9),
  (1, 75, true, date '2026-10-10', 9),
  (1, 80, true, date '2026-10-11', 8),
  (1, 70, true, date '2026-10-12', 7),
  (1, 60, true, date '2026-10-13', 6),
  -- u2: two nights (100, 60) -> 160 points (average 80), one perfect.
  (2, 100, true, date '2026-10-14', 5),
  (2, 60, true, date '2026-10-15', 4),
  -- u3: 90, 80, 70 -> 240 points.
  (3, 90, true, date '2026-10-10', 9),
  (3, 80, true, date '2026-10-11', 8),
  (3, 70, true, date '2026-10-12', 7),
  -- u4: two counted nights (100 at the bar, 100 not at a bar: every scored split counts since 20 Nov 2026).
  --     Not counted: one before the window.
  (4, 100, true, date '2026-10-17', 3),
  (4, 100, false, date '2026-10-18', 2),
  (4, 95, true, date '2026-10-01', 20),
  -- u6 is not in the crew.
  (6, 100, true, date '2026-10-17', 3)
) as v(u, score, at_bar, night_key, days_ago);

-- u5 only has a rejected scan.
insert into public.scans (client_scan_id, user_id, photo_path, timezone, night_key, status, reject_reason)
values (gen_random_uuid(), '20000000-0000-0000-0000-000000000005', 'x.jpg', 'Europe/Amsterdam', '2026-10-16',
        'rejected', 'line_not_visible');

-- Rounds count splits made after joining (23 Nov 2026): these fixtures date splits back, so date the memberships back too.
update public.group_members set joined_at = now() - interval '400 days';
set local role authenticated;
set local request.jwt.claims to '{"sub":"20000000-0000-0000-0000-000000000001","role":"authenticated"}';

select results_eq(
  $$select user_id, rank, nights_counted, points, average, qualified, perfect_count, best_score
    from public.competition_standings('c0000000-0000-0000-0000-000000000001')
    order by rank, user_id$$,
  $$values
    ('20000000-0000-0000-0000-000000000001'::uuid, 1, 4, 375, 75::float8, true, 0, 90),
    ('20000000-0000-0000-0000-000000000003'::uuid, 2, 3, 240, 80::float8, true, 0, 90),
    ('20000000-0000-0000-0000-000000000004'::uuid, 3, 2, 200, 100::float8, true, 2, 100),
    ('20000000-0000-0000-0000-000000000002'::uuid, 4, 2, 160, 80::float8, true, 1, 100),
    ('20000000-0000-0000-0000-000000000005'::uuid, 5, 0, null::int, null::float8, false, 0, null::int)$$,
  'Ranking: points (every counted scan adds up), then perfect count, best score'
);

select is(
  (select count(*)::int from public.competition_standings('c0000000-0000-0000-0000-000000000001')),
  5, 'Every current member gets a row, outsiders none'
);

select is(
  (select display_name from public.competition_standings('c0000000-0000-0000-0000-000000000001') where rank = 4),
  'User 2', 'Rows include profile fields'
);

set local request.jwt.claims to '{"sub":"20000000-0000-0000-0000-000000000006","role":"authenticated"}';
select throws_ok(
  $$select * from public.competition_standings('c0000000-0000-0000-0000-000000000001')$$,
  '42501', 'not_a_member', 'Non-members cannot read the standings'
);

-- A member who leaves drops out of the standings.
reset role;
delete from public.group_members where user_id = '20000000-0000-0000-0000-000000000002';
set local role authenticated;
set local request.jwt.claims to '{"sub":"20000000-0000-0000-0000-000000000001","role":"authenticated"}';
select results_eq(
  $$select user_id, rank from public.competition_standings('c0000000-0000-0000-0000-000000000001') order by rank, user_id$$,
  $$values
    ('20000000-0000-0000-0000-000000000001'::uuid, 1),
    ('20000000-0000-0000-0000-000000000003'::uuid, 2),
    ('20000000-0000-0000-0000-000000000004'::uuid, 3),
    ('20000000-0000-0000-0000-000000000005'::uuid, 4)$$,
  'Former members are dropped and ranks close up'
);

select * from finish();
rollback;
