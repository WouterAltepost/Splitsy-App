-- Feedback round 7 (23 Nov 2026): rounds count from when you joined, follow_status on requests, the global
-- leaderboard.
begin;
create extension if not exists pgtap with schema extensions;
select plan(16);

insert into auth.users (id, email)
select ('70000000-0000-0000-0000-' || lpad(i::text, 12, '0'))::uuid, 'r7_' || i || '@test.local'
from generate_series(1, 5) as i;
insert into public.profiles (id, username, display_name, avatar_color)
select ('70000000-0000-0000-0000-' || lpad(i::text, 12, '0'))::uuid, 'r7_user_' || i, 'R7 ' || i, '#6C7BB5'
from generate_series(1, 5) as i;

-- u1 has been in the crew for a month; u2 joined two days ago.
insert into public.groups (id, name, emoji, invite_code) values
  ('d7000000-0000-0000-0000-000000000001', 'Crew', '🍺', 'R7R7R7');
insert into public.group_members (group_id, user_id, role, joined_at) values
  ('d7000000-0000-0000-0000-000000000001', '70000000-0000-0000-0000-000000000001', 'owner', now() - interval '30 days'),
  ('d7000000-0000-0000-0000-000000000001', '70000000-0000-0000-0000-000000000002', 'member', now() - interval '2 days');
insert into public.competitions (id, group_id, title, prize_text, starts_at, ends_at, top_n, min_nights) values
  ('c7000000-0000-0000-0000-000000000001', 'd7000000-0000-0000-0000-000000000001', 'Round', null,
   now() - interval '5 days', now() + interval '2 days', 5, 1);

-- Splits: u1 80 (4 days ago); u2 90 (4 days ago, before joining) and 70 (1 day ago).
-- This month for the global board: u3 100 + 60, u4 100 (later), u5 opts out, plus u1 and u2 above.
insert into public.scans (client_scan_id, user_id, photo_path, at_bar, timezone, night_key, status, mode, direction,
                          tier, score, created_at)
select gen_random_uuid(), ('70000000-0000-0000-0000-' || lpad(v.u::text, 12, '0'))::uuid, 'x.jpg', false, 'UTC',
       current_date, 'scored', 'branded', 'on', 'good', v.score, v.at
from (values
  (1, 80, now() - interval '4 days'),
  (2, 90, now() - interval '4 days'),
  (2, 70, now() - interval '1 day'),
  (3, 100, now() - interval '3 hours'),
  (3, 60, now() - interval '2 hours'),
  (4, 100, now() - interval '1 hour'),
  (5, 100, now() - interval '1 hour')
) as v(u, score, at)
where v.at >= date_trunc('month', now() at time zone 'Europe/Amsterdam') at time zone 'Europe/Amsterdam'
   or v.u in (1, 2);

set local role authenticated;
set local request.jwt.claims to '{"sub":"70000000-0000-0000-0000-000000000001","role":"authenticated"}';

-- 1. Rounds
select is((select points from public.competition_standings('c7000000-0000-0000-0000-000000000001')
           where user_id = '70000000-0000-0000-0000-000000000002'), 70,
          'A split from before joining the crew doesn''t count for the round');
select is((select points from public.competition_standings('c7000000-0000-0000-0000-000000000001')
           where user_id = '70000000-0000-0000-0000-000000000001'), 80,
          'Splits after joining still count');
reset role;
delete from public.staff_roles;
insert into public.staff_roles (user_id, role) values ('70000000-0000-0000-0000-000000000001', 'founder');
select is((select points from public.admin_round_standings('70000000-0000-0000-0000-000000000001',
                                                           'c7000000-0000-0000-0000-000000000001')
           where user_id = '70000000-0000-0000-0000-000000000002'), 70,
          'The portal''s standings follow the same rule');

-- 2. Follow requests: u2 asks to follow u1; u1 already follows u3, who asks too.
insert into public.follows (follower_id, followee_id, status) values
  ('70000000-0000-0000-0000-000000000002', '70000000-0000-0000-0000-000000000001', 'pending'),
  ('70000000-0000-0000-0000-000000000003', '70000000-0000-0000-0000-000000000001', 'pending'),
  ('70000000-0000-0000-0000-000000000001', '70000000-0000-0000-0000-000000000003', 'accepted');
set local role authenticated;
set local request.jwt.claims to '{"sub":"70000000-0000-0000-0000-000000000001","role":"authenticated"}';
select is((select follow_status from public.follow_requests() where id = '70000000-0000-0000-0000-000000000002'),
          'none', 'A request from someone you don''t follow says none');
select is((select follow_status from public.follow_requests() where id = '70000000-0000-0000-0000-000000000003'),
          'accepted', 'and one from someone you follow says accepted');

-- 3. Global leaderboard
reset role;
update public.profiles set on_global_leaderboard = false where id = '70000000-0000-0000-0000-000000000005';
set local role authenticated;
set local request.jwt.claims to '{"sub":"70000000-0000-0000-0000-000000000001","role":"authenticated"}';
select is((select points from public.global_leaderboard() where user_id = '70000000-0000-0000-0000-000000000003'),
          160, 'Points are the month''s total');
select is((select rank from public.global_leaderboard() where user_id = '70000000-0000-0000-0000-000000000003'),
          1, 'The highest total is first');
select ok(not exists (select 1 from public.global_leaderboard() where user_id = '70000000-0000-0000-0000-000000000005'),
          'Someone who switched it off isn''t on it');
select is((select count(*)::int from public.global_leaderboard() where is_me), 1, 'Your own row is marked');
select throws_ok($$select * from public.global_leaderboard('2026-11-15')$$, 'P0001', 'invalid_month',
                 'A month starts on the 1st');
select throws_ok($$select * from public.global_leaderboard((date_trunc('month', now()) + interval '2 months')::date)$$,
                 'P0001', 'invalid_month', 'No future months');

-- Blocks hide people both ways, ranks keep their gaps.
reset role;
insert into public.user_blocks (blocker_id, blocked_id) values
  ('70000000-0000-0000-0000-000000000004', '70000000-0000-0000-0000-000000000001');
set local role authenticated;
set local request.jwt.claims to '{"sub":"70000000-0000-0000-0000-000000000001","role":"authenticated"}';
select ok(not exists (select 1 from public.global_leaderboard() where user_id = '70000000-0000-0000-0000-000000000004'),
          'Someone who blocked you is hidden');
select is((select rank from public.global_leaderboard() where user_id = '70000000-0000-0000-0000-000000000003'),
          1, 'and the others keep their rank');

-- Suspended accounts are left out.
reset role;
update public.profiles set banned_at = now(), banned_until = now() + interval '1 day'
where id = '70000000-0000-0000-0000-000000000003';
set local role authenticated;
set local request.jwt.claims to '{"sub":"70000000-0000-0000-0000-000000000001","role":"authenticated"}';
select ok(not exists (select 1 from public.global_leaderboard() where user_id = '70000000-0000-0000-0000-000000000003'),
          'Suspended accounts are left out');

-- Your own setting can be switched by you only.
update public.profiles set on_global_leaderboard = false where id = '70000000-0000-0000-0000-000000000001';
select is((select count(*)::int from public.global_leaderboard() where is_me), 0, 'Switched off: you''re not on it');
select throws_ok($$select * from public.admin_global_leaderboard('70000000-0000-0000-0000-000000000001')$$,
                 '42501', null, 'Clients can''t call the portal''s copy');

select * from finish();
rollback;
