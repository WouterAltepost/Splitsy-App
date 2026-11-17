-- Phase 10 batch 1: staff roles, the permission matrix, is_admin sync, suspensions, the audit log, Team and user search.
begin;
create extension if not exists pgtap with schema extensions;
select plan(40);

insert into auth.users (id, email, last_sign_in_at) values
  ('f0000000-0000-0000-0000-00000000000f', 'founder@test.local', now()),
  ('a0000000-0000-0000-0000-00000000000a', 'admin@test.local', now()),
  ('d0000000-0000-0000-0000-00000000000d', 'manager@test.local', null),
  ('e0000000-0000-0000-0000-00000000000e', 'player@test.local', null);

insert into public.profiles (id, username, display_name, avatar_color) values
  ('f0000000-0000-0000-0000-00000000000f', 'fern', 'Fern', '#B5654A'),
  ('a0000000-0000-0000-0000-00000000000a', 'adam', 'Adam', '#C9A24B'),
  ('d0000000-0000-0000-0000-00000000000d', 'mona', 'Mona', '#C9A24B'),
  ('e0000000-0000-0000-0000-00000000000e', 'piet', 'Piet Player', '#C9A24B');

-- The seed already turned any existing is_admin into founder; start from a clean table for this test.
delete from public.staff_roles;
insert into public.staff_roles (user_id, role) values
  ('f0000000-0000-0000-0000-00000000000f', 'founder'),
  ('a0000000-0000-0000-0000-00000000000a', 'admin'),
  ('d0000000-0000-0000-0000-00000000000d', 'manager');

-- is_admin sync
select ok((select is_admin from public.profiles where username = 'fern'), 'A founder gets profiles.is_admin');
select ok((select is_admin from public.profiles where username = 'adam'), 'An admin gets profiles.is_admin');
select ok(not (select is_admin from public.profiles where username = 'mona'), 'A manager does not (no in-app Reports)');
select ok(public.is_admin('a0000000-0000-0000-0000-00000000000a'), 'is_admin() is true for an admin');
select ok(not public.is_admin('d0000000-0000-0000-0000-00000000000d'), 'is_admin() is false for a manager');
select ok(not public.is_admin('e0000000-0000-0000-0000-00000000000e'), 'is_admin() is false for a player');

-- The matrix
select ok(public.staff_can('f0000000-0000-0000-0000-00000000000f', 'team'), 'Founders manage the team');
select ok(public.staff_can('f0000000-0000-0000-0000-00000000000f', 'override_score'), 'Founders override scores');
select ok(public.staff_can('a0000000-0000-0000-0000-00000000000a', 'moderate'), 'Admins moderate');
select ok(public.staff_can('a0000000-0000-0000-0000-00000000000a', 'remove_scan'), 'Admins remove a scan');
select ok(not public.staff_can('a0000000-0000-0000-0000-00000000000a', 'merge_bars'), 'Admins don''t merge bars');
select ok(not public.staff_can('a0000000-0000-0000-0000-00000000000a', 'spend_caps'), 'Admins don''t change caps');
select ok(not public.staff_can('a0000000-0000-0000-0000-00000000000a', 'team'), 'Admins don''t manage the team');
select ok(public.staff_can('d0000000-0000-0000-0000-00000000000d', 'view'), 'Managers see everything');
select ok(not public.staff_can('d0000000-0000-0000-0000-00000000000d', 'moderate'), 'Managers don''t moderate');
select ok(not public.staff_can('e0000000-0000-0000-0000-00000000000e', 'view'), 'Players see nothing');
select ok(not public.staff_can('f0000000-0000-0000-0000-00000000000f', 'make_coffee'), 'Unknown actions are refused, even for founders');

-- Suspension: a suspended staff member has no role; an ended suspension no longer counts.
update public.profiles set banned_at = now(), banned_until = now() + interval '1 day'
where username = 'adam';
select ok(not public.staff_can('a0000000-0000-0000-0000-00000000000a', 'view'), 'A suspended admin has no rights');
select ok(not public.is_admin('a0000000-0000-0000-0000-00000000000a'), 'nor in-app moderation');
update public.profiles set banned_until = now() - interval '1 minute' where username = 'adam';
select ok(public.staff_can('a0000000-0000-0000-0000-00000000000a', 'view'), 'An ended suspension no longer counts');
select ok(not public.is_suspended('a0000000-0000-0000-0000-00000000000a'), 'is_suspended agrees');

set local role authenticated;
set local request.jwt.claims to '{"sub":"a0000000-0000-0000-0000-00000000000a","role":"authenticated"}';
select lives_ok($$select * from public.my_blocks()$$, 'require_uid lets an ended suspension through');
reset role;
update public.profiles set banned_until = now() + interval '1 hour' where username = 'adam';
set local role authenticated;
set local request.jwt.claims to '{"sub":"a0000000-0000-0000-0000-00000000000a","role":"authenticated"}';
select throws_ok($$select * from public.my_blocks()$$, '42501', 'account_suspended', 'require_uid refuses a running suspension');

-- Clients can't touch the new tables or functions.
select throws_ok($$select * from public.staff_roles$$, '42501', null, 'Clients can''t read staff_roles');
select throws_ok($$select * from public.admin_audit_log$$, '42501', null, 'Clients can''t read the audit log');
select throws_ok($$select public.admin_set_role('a0000000-0000-0000-0000-00000000000a', 'a0000000-0000-0000-0000-00000000000a', 'founder')$$,
                 '42501', null, 'Clients can''t call admin_set_role');
reset role;
update public.profiles set banned_at = null, banned_until = null where username = 'adam';

-- Team
select throws_ok($$select public.admin_set_role('a0000000-0000-0000-0000-00000000000a', 'e0000000-0000-0000-0000-00000000000e', 'admin')$$,
                 '42501', 'not_allowed', 'An admin can''t give roles');
select throws_ok($$select public.admin_set_role('f0000000-0000-0000-0000-00000000000f', 'e0000000-0000-0000-0000-00000000000e', 'boss')$$,
                 'P0001', 'invalid_role', 'Unknown roles are refused');
select lives_ok($$select public.admin_set_role('f0000000-0000-0000-0000-00000000000f', 'e0000000-0000-0000-0000-00000000000e', 'admin', 'Helps with reports')$$,
                'A founder gives a role');
select ok((select is_admin from public.profiles where username = 'piet'), 'and the app''s is_admin follows');
select is((select action || ':' || target_label || ':' || reason from public.admin_audit_log order by id desc limit 1),
          'role.grant:piet:Helps with reports', 'The grant is in the audit log, with the reason');
select lives_ok($$select public.admin_set_role('f0000000-0000-0000-0000-00000000000f', 'e0000000-0000-0000-0000-00000000000e', 'manager')$$,
                'A founder changes a role');
select ok(not (select is_admin from public.profiles where username = 'piet'), 'A manager loses is_admin');
select lives_ok($$select public.admin_set_role('f0000000-0000-0000-0000-00000000000f', 'e0000000-0000-0000-0000-00000000000e', null)$$,
                'A founder takes a role away');
select is((select count(*)::int from public.staff_roles where user_id = 'e0000000-0000-0000-0000-00000000000e'), 0, 'It is gone');
select throws_ok($$select public.admin_set_role('f0000000-0000-0000-0000-00000000000f', 'f0000000-0000-0000-0000-00000000000f', 'admin')$$,
                 'P0001', 'last_founder', 'The last founder can''t step down');
select lives_ok($$select public.admin_set_role('f0000000-0000-0000-0000-00000000000f', 'a0000000-0000-0000-0000-00000000000a', 'founder')$$,
                'A second founder');
select lives_ok($$select public.admin_set_role('a0000000-0000-0000-0000-00000000000a', 'f0000000-0000-0000-0000-00000000000f', null)$$,
                'With two founders, one can remove the other');

-- User search
select is((select username from public.admin_search_users('d0000000-0000-0000-0000-00000000000d', 'player@test') limit 1),
          'piet', 'Managers search by email');
select is((select count(*)::int from public.admin_search_users('d0000000-0000-0000-0000-00000000000d', '', 'staff')),
          2, 'The staff filter lists people with a role');

select * from finish();
rollback;
