-- Forced updates: the minimum iOS version (21 Nov 2026).
begin;
create extension if not exists pgtap with schema extensions;
select plan(10);

insert into auth.users (id, email) values
  ('f0000000-0000-0000-0000-00000000000f', 'founder@test.local'),
  ('a0000000-0000-0000-0000-00000000000a', 'admin@test.local');
insert into public.profiles (id, username, display_name, avatar_color) values
  ('f0000000-0000-0000-0000-00000000000f', 'fern', 'Fern', '#B5654A'),
  ('a0000000-0000-0000-0000-00000000000a', 'adam', 'Adam', '#B5654A');
delete from public.staff_roles;
insert into public.staff_roles (user_id, role) values
  ('f0000000-0000-0000-0000-00000000000f', 'founder'),
  ('a0000000-0000-0000-0000-00000000000a', 'admin');

select is(public.min_app_version(), '1.0.0', 'The minimum starts at 1.0.0 (no build is stopped)');
select throws_ok($$select public.admin_set_min_app_version('a0000000-0000-0000-0000-00000000000a', '1.2.0')$$,
                 '42501', 'not_allowed', 'Admins can''t change the minimum');
select throws_ok($$select public.admin_set_min_app_version('f0000000-0000-0000-0000-00000000000f', 'v2')$$,
                 'P0001', 'invalid_version', 'A version looks like 1.2 or 1.2.3');
select throws_ok($$select public.admin_set_min_app_version('f0000000-0000-0000-0000-00000000000f', '1.2.3.4')$$,
                 'P0001', 'invalid_version', 'At most three parts');
select lives_ok($$select public.admin_set_min_app_version('f0000000-0000-0000-0000-00000000000f', '1.1.1', 'Old builds miss the new rules')$$,
                'A founder raises the minimum');
select is(public.min_app_version(), '1.1.1', 'The new minimum is served');
select is((select details ->> 'from' || '>' || (details ->> 'to') from public.admin_audit_log where action = 'app.min_version'),
          '1.0.0>1.1.1', 'and logged');

set local role anon;
select is(public.min_app_version(), '1.1.1', 'Signed-out apps can read the minimum');
select throws_ok($$select * from public.app_versions$$, '42501', null, 'but not the table');
select throws_ok($$select public.admin_set_min_app_version('f0000000-0000-0000-0000-00000000000f', '1.0.0')$$,
                 '42501', null, 'and can''t change it');

select * from finish();
rollback;
