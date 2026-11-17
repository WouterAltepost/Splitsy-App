-- Phase 10 batch 2: portal moderation, suspensions, unban, score override, removing a scan, look-ups.
begin;
create extension if not exists pgtap with schema extensions;
select plan(45);

insert into auth.users (id, email) values
  ('f0000000-0000-0000-0000-00000000000f', 'founder@test.local'),
  ('a0000000-0000-0000-0000-00000000000a', 'admin@test.local'),
  ('d0000000-0000-0000-0000-00000000000d', 'manager@test.local'),
  ('10000000-0000-0000-0000-000000000001', 'piet@test.local'),
  ('10000000-0000-0000-0000-000000000002', 'sam@test.local'),
  ('10000000-0000-0000-0000-000000000003', 'tom@test.local');
insert into public.profiles (id, username, display_name, avatar_color) values
  ('f0000000-0000-0000-0000-00000000000f', 'fern', 'Fern', '#B5654A'),
  ('a0000000-0000-0000-0000-00000000000a', 'adam', 'Adam', '#B5654A'),
  ('d0000000-0000-0000-0000-00000000000d', 'mona', 'Mona', '#B5654A'),
  ('10000000-0000-0000-0000-000000000001', 'piet', 'Piet', '#B5654A'),
  ('10000000-0000-0000-0000-000000000002', 'sam', 'Sam', '#B5654A'),
  ('10000000-0000-0000-0000-000000000003', 'tom', 'Tom', '#B5654A');
delete from public.staff_roles;
insert into public.staff_roles (user_id, role) values
  ('f0000000-0000-0000-0000-00000000000f', 'founder'),
  ('a0000000-0000-0000-0000-00000000000a', 'admin'),
  ('d0000000-0000-0000-0000-00000000000d', 'manager');

insert into public.groups (id, name, emoji, invite_code) values ('9a000000-0000-0000-0000-000000000001', 'Crew', '🍺', 'ABCDEF');
insert into public.group_members (group_id, user_id, role) values
  ('9a000000-0000-0000-0000-000000000001', '10000000-0000-0000-0000-000000000001', 'owner'),
  ('9a000000-0000-0000-0000-000000000001', '10000000-0000-0000-0000-000000000002', 'member'),
  ('9a000000-0000-0000-0000-000000000001', '10000000-0000-0000-0000-000000000003', 'member');
insert into public.follows (follower_id, followee_id, status) values
  ('10000000-0000-0000-0000-000000000002', '10000000-0000-0000-0000-000000000003', 'accepted');
insert into public.competitions (id, group_id, title, prize_text, starts_at, ends_at) values
  ('c0000000-0000-0000-0000-0000000000c1', '9a000000-0000-0000-0000-000000000001', 'Round 1', 'Crisps',
   now() + interval '1 minute', now() + interval '10 days');
update public.competitions set starts_at = now() - interval '5 days';
insert into public.scans (id, client_scan_id, user_id, photo_path, timezone, night_key, status, score, mode, direction,
                          tier, at_bar, reject_reason) values
  ('5c000000-0000-0000-0000-000000000001', gen_random_uuid(), '10000000-0000-0000-0000-000000000001',
   'scans/10000000-0000-0000-0000-000000000001/1.jpg', 'Europe/Amsterdam', current_date, 'scored', 70, 'branded', 'above', 'good', true, null),
  ('5c000000-0000-0000-0000-000000000002', gen_random_uuid(), '10000000-0000-0000-0000-000000000002',
   'scans/10000000-0000-0000-0000-000000000002/2.jpg', 'Europe/Amsterdam', current_date, 'scored', 80, 'branded', 'above', 'good', true, null),
  ('5c000000-0000-0000-0000-000000000003', gen_random_uuid(), '10000000-0000-0000-0000-000000000003',
   'scans/10000000-0000-0000-0000-000000000003/3.jpg', 'Europe/Amsterdam', current_date, 'rejected', null, null, null, null, false, 'not_a_stout'),
  ('5c000000-0000-0000-0000-000000000004', gen_random_uuid(), '10000000-0000-0000-0000-000000000003',
   'scans/10000000-0000-0000-0000-000000000003/4.jpg', 'Europe/Amsterdam', current_date, 'scored', 50, 'branded', 'above', 'decent', true, null);
insert into public.content_reports (id, reporter_id, kind, target_id, owner_id, reason, snapshot) values
  ('cc000000-0000-0000-0000-000000000001', '10000000-0000-0000-0000-000000000002', 'scan',
   '5c000000-0000-0000-0000-000000000004', '10000000-0000-0000-0000-000000000003', 'offensive', '{}'),
  ('cc000000-0000-0000-0000-000000000002', '10000000-0000-0000-0000-000000000001', 'scan',
   '5c000000-0000-0000-0000-000000000004', '10000000-0000-0000-0000-000000000003', 'spam', '{}');
insert into public.user_reports (id, reporter_id, reported_id, reason) values
  ('ee000000-0000-0000-0000-000000000001', '10000000-0000-0000-0000-000000000001', '10000000-0000-0000-0000-000000000003', 'spam'),
  ('ee000000-0000-0000-0000-000000000002', '10000000-0000-0000-0000-000000000002', '10000000-0000-0000-0000-000000000003', 'other');

-- ---------------------------------------------------------------------------
-- Moderation
-- ---------------------------------------------------------------------------
select is((select count(*)::int from public.admin_moderation_queue('d0000000-0000-0000-0000-00000000000d')), 4,
          'Managers see the queue');
select throws_ok($$select public.admin_moderate('d0000000-0000-0000-0000-00000000000d', 'user', 'ee000000-0000-0000-0000-000000000001', 'dismiss')$$,
                 '42501', 'not_allowed', 'Managers can''t decide reports');
select lives_ok($$select public.admin_moderate('a0000000-0000-0000-0000-00000000000a', 'user', 'ee000000-0000-0000-0000-000000000001', 'warn', null, 'First time')$$,
                'An admin warns from the portal');
select is((select count(*)::int from public.user_reports where reported_id = '10000000-0000-0000-0000-000000000003' and status = 'open'), 0,
          'One decision closes every open report about that person');
select is((select action || '|' || source || '|' || reason || '|' || (details ->> 'reports_closed') from public.admin_audit_log order by id desc limit 1),
          'report.warn|portal|First time|2', 'It is logged as a portal action with the reason');
select lives_ok($$select public.moderation_resolve('a0000000-0000-0000-0000-00000000000a', 'content', 'cc000000-0000-0000-0000-000000000001', 'dismiss')$$,
                'The app path (moderate function) still works');
select is((select action || '|' || source from public.admin_audit_log order by id desc limit 1), 'report.dismiss|app',
          'and is logged as an app decision');
select is((select count(*)::int from public.content_reports where status = 'open'), 0, 'Both reports about the scan closed');
select is((select count(*)::int from public.user_notices where user_id = '10000000-0000-0000-0000-000000000003' and kind = 'warning'), 1,
          'The warned user has a notice');

-- ---------------------------------------------------------------------------
-- Suspensions and bans
-- ---------------------------------------------------------------------------
select throws_ok($$select public.admin_suspend('d0000000-0000-0000-0000-00000000000d', '10000000-0000-0000-0000-000000000003', 7, 'Spam')$$,
                 '42501', 'not_allowed', 'Managers can''t suspend');
select throws_ok($$select public.admin_suspend('a0000000-0000-0000-0000-00000000000a', '10000000-0000-0000-0000-000000000003', 3, 'Spam')$$,
                 'P0001', 'invalid_days', 'Only 1, 7 or 30 days');
select throws_ok($$select public.admin_suspend('a0000000-0000-0000-0000-00000000000a', '10000000-0000-0000-0000-000000000003', 7, '')$$,
                 'P0001', 'reason_required', 'A suspension needs a reason');
select throws_ok($$select public.admin_suspend('a0000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-00000000000a', 7, 'Oops')$$,
                 'P0001', 'cannot_target_self', 'Nobody suspends themselves');
select throws_ok($$select public.admin_suspend('a0000000-0000-0000-0000-00000000000a', 'd0000000-0000-0000-0000-00000000000d', 7, 'Oops')$$,
                 'P0001', 'staff_target', 'Staff lose their role before a suspension');
select is((select public.admin_suspend('a0000000-0000-0000-0000-00000000000a', '10000000-0000-0000-0000-000000000003', 7, 'Spam again') ->> 'ban_duration'),
          '168h', 'An admin suspends for 7 days; Auth gets 168h');
select ok((select banned_until between now() + interval '6 days 23 hours' and now() + interval '7 days 1 hour'
           from public.profiles where username = 'tom'), 'banned_until is a week ahead');
select ok(public.is_suspended('10000000-0000-0000-0000-000000000003'), 'Tom is suspended');
select is((select count(*)::int from public.group_members where user_id = '10000000-0000-0000-0000-000000000003'), 1,
          'A timed suspension keeps crews');
select is((select count(*)::int from public.follows where followee_id = '10000000-0000-0000-0000-000000000003'), 1,
          'and follows');
update public.profiles set banned_until = now() - interval '1 minute' where username = 'tom';
select ok(not public.is_suspended('10000000-0000-0000-0000-000000000003'), 'An ended suspension stops counting at once');
select is(public.clear_ended_suspensions(), 1, 'The cron job clears it');
select ok((select banned_at is null and banned_until is null from public.profiles where username = 'tom'),
          'so older app builds let Tom in again');

select is((select public.admin_suspend('a0000000-0000-0000-0000-00000000000a', '10000000-0000-0000-0000-000000000003', null, 'For good') ->> 'ban_duration'),
          '876000h', 'A permanent ban');
select ok((select banned_at is not null and banned_until is null from public.profiles where username = 'tom'), 'has no end');
select is((select count(*)::int from public.group_members where user_id = '10000000-0000-0000-0000-000000000003'), 0,
          'and removes crews, as a ban from a report does');
select is(public.clear_ended_suspensions(), 0, 'The cron job leaves permanent bans alone');
select throws_ok($$select public.admin_unban('d0000000-0000-0000-0000-00000000000d', '10000000-0000-0000-0000-000000000003')$$,
                 '42501', 'not_allowed', 'Managers can''t unban');
select lives_ok($$select public.admin_unban('a0000000-0000-0000-0000-00000000000a', '10000000-0000-0000-0000-000000000003', 'Appeal accepted')$$,
                'An admin lifts the ban');
select ok(not public.is_suspended('10000000-0000-0000-0000-000000000003'), 'Tom is back');
select is((select string_agg(action, ',' order by id) from public.admin_audit_log where action like 'user.%'),
          'user.suspend,user.ban,user.unban', 'Suspend, ban and unban are logged');

-- ---------------------------------------------------------------------------
-- Score override and standings
-- ---------------------------------------------------------------------------
select is((select points from public.admin_round_standings('d0000000-0000-0000-0000-00000000000d', 'c0000000-0000-0000-0000-0000000000c1')
           where username = 'piet'), 70, 'Piet has 70 points');
select throws_ok($$select public.admin_override_score('a0000000-0000-0000-0000-00000000000a', '5c000000-0000-0000-0000-000000000001', 95, 'Clear photo')$$,
                 '42501', 'not_allowed', 'Admins can''t override a score');
select throws_ok($$select public.admin_override_score('f0000000-0000-0000-0000-00000000000f', '5c000000-0000-0000-0000-000000000001', 101, 'Clear photo')$$,
                 'P0001', 'invalid_score', 'Scores stay within 0 to 100');
select throws_ok($$select public.admin_override_score('f0000000-0000-0000-0000-00000000000f', '5c000000-0000-0000-0000-000000000003', 80, 'Clear photo')$$,
                 'P0001', 'not_scored', 'A rejected scan has no score to change');
select throws_ok($$select public.admin_override_score('f0000000-0000-0000-0000-00000000000f', '5c000000-0000-0000-0000-000000000001', 95, ' ')$$,
                 'P0001', 'reason_required', 'An override needs a reason');
select lives_ok($$select public.admin_override_score('f0000000-0000-0000-0000-00000000000f', '5c000000-0000-0000-0000-000000000001', 100, 'Line is dead centre')$$,
                'A founder overrides');
select is((select score || '|' || tier || '|' || original_score from public.scans where id = '5c000000-0000-0000-0000-000000000001'),
          '100|perfect|70', 'Score and tier change; the original is kept');
select lives_ok($$select public.admin_override_score('f0000000-0000-0000-0000-00000000000f', '5c000000-0000-0000-0000-000000000001', 90, 'Second look')$$,
                'A second override');
select is((select original_score from public.scans where id = '5c000000-0000-0000-0000-000000000001'), 70,
          'still keeps the model''s score as the original');
select is((select points || '|' || rank from public.admin_round_standings('d0000000-0000-0000-0000-00000000000d', 'c0000000-0000-0000-0000-0000000000c1')
           where username = 'piet'), '90|1', 'Points and the leaderboard follow');

-- ---------------------------------------------------------------------------
-- Removing a scan
-- ---------------------------------------------------------------------------
select throws_ok($$select public.admin_remove_scan('d0000000-0000-0000-0000-00000000000d', '5c000000-0000-0000-0000-000000000002', 'Not a pint')$$,
                 '42501', 'not_allowed', 'Managers can''t remove a scan');
select is(public.admin_remove_scan('a0000000-0000-0000-0000-00000000000a', '5c000000-0000-0000-0000-000000000002', 'Not a pint'),
          '10000000-0000-0000-0000-000000000002/2.jpg', 'An admin removes it and gets the photo to delete');
select is((select count(*)::int from public.user_notices where user_id = '10000000-0000-0000-0000-000000000002' and kind = 'removed'), 1,
          'The owner gets a notice');

-- ---------------------------------------------------------------------------
-- Look-ups
-- ---------------------------------------------------------------------------
select is((public.admin_user_detail('d0000000-0000-0000-0000-00000000000d', '10000000-0000-0000-0000-000000000003') ->> 'email'),
          'tom@test.local', 'Managers see the email on the user page');
select is((select count(*)::int from public.admin_scans('d0000000-0000-0000-0000-00000000000d', 'tom', '', null, null, null, null, null, 'rejected')), 1,
          'Scan filters work (user and status)');

select * from finish();
rollback;
