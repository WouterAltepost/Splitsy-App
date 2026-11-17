-- Phase 10 batch 4: spend caps and the numbers dashboard.
begin;
create extension if not exists pgtap with schema extensions;
select plan(23);

truncate public.bars cascade;
delete from public.paid_usage;
delete from public.google_places_usage;

insert into auth.users (id, email) values
  ('f0000000-0000-0000-0000-00000000000f', 'founder@test.local'),
  ('a0000000-0000-0000-0000-00000000000a', 'admin@test.local'),
  ('d0000000-0000-0000-0000-00000000000d', 'manager@test.local'),
  ('10000000-0000-0000-0000-000000000001', 'old@test.local'),
  ('10000000-0000-0000-0000-000000000002', 'new@test.local');
insert into public.profiles (id, username, display_name, avatar_color, created_at) values
  ('f0000000-0000-0000-0000-00000000000f', 'fern', 'Fern', '#B5654A', now() - interval '100 days'),
  ('a0000000-0000-0000-0000-00000000000a', 'adam', 'Adam', '#B5654A', now() - interval '100 days'),
  ('d0000000-0000-0000-0000-00000000000d', 'mona', 'Mona', '#B5654A', now() - interval '100 days'),
  ('10000000-0000-0000-0000-000000000001', 'old_one', 'Old', '#B5654A', now() - interval '40 days'),
  ('10000000-0000-0000-0000-000000000002', 'new_one', 'New', '#B5654A', now() - interval '2 days');
delete from public.staff_roles;
insert into public.staff_roles (user_id, role) values
  ('f0000000-0000-0000-0000-00000000000f', 'founder'),
  ('a0000000-0000-0000-0000-00000000000a', 'admin'),
  ('d0000000-0000-0000-0000-00000000000d', 'manager');

insert into public.bars (id, name, address, lat, lng, status, country) values
  ('ba000000-0000-0000-0000-000000000001', 'The Tara', 'Rokin 85, Amsterdam', 52.37, 4.89, 'confirmed', 'NL');
-- Old joined 40 days ago, came back in week 1 (day 9) and week 4 (day 30). New scans today.
insert into public.scans (client_scan_id, user_id, bar_id, photo_path, timezone, night_key, status, score, mode, direction, tier, at_bar, reject_reason, created_at) values
  (gen_random_uuid(), '10000000-0000-0000-0000-000000000001', 'ba000000-0000-0000-0000-000000000001', 'scans/a/1.jpg', 'UTC', current_date, 'scored', 80, 'branded', 'on', 'good', true, null, now() - interval '31 days'),
  (gen_random_uuid(), '10000000-0000-0000-0000-000000000001', 'ba000000-0000-0000-0000-000000000001', 'scans/a/2.jpg', 'UTC', current_date, 'scored', 100, 'branded', 'on', 'perfect', true, null, now() - interval '10 days'),
  (gen_random_uuid(), '10000000-0000-0000-0000-000000000002', 'ba000000-0000-0000-0000-000000000001', 'scans/b/1.jpg', 'UTC', current_date, 'scored', 60, 'branded', 'on', 'decent', true, null, now() - interval '1 hour'),
  (gen_random_uuid(), '10000000-0000-0000-0000-000000000002', null, 'scans/b/2.jpg', 'UTC', current_date, 'rejected', null, null, null, null, false, 'not_a_stout', now() - interval '2 hours');
insert into public.paid_usage (month, kind, calls, cost_usd) values
  (date_trunc('month', now() at time zone 'utc')::date, 'scan', 3, 0.12);
insert into public.google_places_usage (month, kind, calls) values
  (date_trunc('month', now() at time zone 'utc')::date, 'photo', 40);

-- ---------------------------------------------------------------------------
-- Caps
-- ---------------------------------------------------------------------------
select is((select cap::numeric from public.spend_caps where kind = 'scan'), 50.00::numeric, 'The scan cap starts at the code value ($50)');
select is((select count(*)::int from public.spend_caps), 6, 'All six caps are seeded');
select throws_ok($$select public.admin_set_spend_cap('a0000000-0000-0000-0000-00000000000a', 'scan', 60)$$,
                 '42501', 'not_allowed', 'Admins can''t change caps');
select throws_ok($$select public.admin_set_spend_cap('f0000000-0000-0000-0000-00000000000f', 'scan', 900)$$,
                 'P0001', 'invalid_cap', 'Dollar caps stop at $500');
select throws_ok($$select public.admin_set_spend_cap('f0000000-0000-0000-0000-00000000000f', 'google_photo', 9000)$$,
                 'P0001', 'invalid_cap', 'Google caps stop at 5,000 calls');
select throws_ok($$select public.admin_set_spend_cap('f0000000-0000-0000-0000-00000000000f', 'google_photo', 10.5)$$,
                 'P0001', 'invalid_cap', 'Call caps are whole numbers');
select throws_ok($$select public.admin_set_spend_cap('f0000000-0000-0000-0000-00000000000f', 'bitcoin', 1)$$,
                 'P0002', 'not_found', 'Unknown caps are refused');
select lives_ok($$select public.admin_set_spend_cap('f0000000-0000-0000-0000-00000000000f', 'scan', 40, 'Quiet month')$$, 'A founder lowers the scan cap');
select is((select cap::numeric from public.spend_caps where kind = 'scan'), 40.00::numeric, 'The new cap is stored');
select is((select details ->> 'from' || '>' || (details ->> 'to') from public.admin_audit_log where action = 'cap.set'), '50.00>40', 'and logged');
set local role authenticated;
set local request.jwt.claims to '{"sub":"f0000000-0000-0000-0000-00000000000f","role":"authenticated"}';
select throws_ok($$select * from public.spend_caps$$, '42501', null, 'Clients can''t read the caps');
select throws_ok($$select public.admin_stats_money('f0000000-0000-0000-0000-00000000000f')$$, '42501', null, 'Clients can''t call the stats');
reset role;

-- ---------------------------------------------------------------------------
-- Numbers
-- ---------------------------------------------------------------------------
select throws_ok($$select public.admin_stats_growth('d0000000-0000-0000-0000-00000000000d', current_date, current_date - 1)$$,
                 'P0001', 'invalid_range', 'A backwards range is refused');
select throws_ok($$select public.admin_stats_growth('e0000000-0000-0000-0000-00000000000e', current_date - 1, current_date)$$,
                 '42501', 'not_allowed', 'People without a role get nothing');
select is((public.admin_stats_growth('d0000000-0000-0000-0000-00000000000d', current_date - 6, current_date) ->> 'signups')::int, 1,
          'One signup in the last week');
select is(jsonb_array_length(public.admin_stats_growth('d0000000-0000-0000-0000-00000000000d', current_date - 6, current_date) -> 'days'), 7,
          'One row per day');
select is((public.admin_stats_growth('d0000000-0000-0000-0000-00000000000d', local_day(now()) - 45, local_day(now())) -> 'retention'),
          '{"week1_back": 1, "week4_back": 1, "week1_cohort": 1, "week4_cohort": 1}'::jsonb,
          'Retention: the user who joined 40 days ago came back in week 1 and week 4');
select is((public.admin_stats_scans('d0000000-0000-0000-0000-00000000000d', local_day(now()) - 45, local_day(now())) -> 'totals' ->> 'scored')::int, 3,
          'Three scored scans');
select is((public.admin_stats_scans('d0000000-0000-0000-0000-00000000000d', local_day(now()) - 45, local_day(now())) -> 'totals' ->> 'average'), '80.0',
          'Their average');
select is((public.admin_stats_scans('d0000000-0000-0000-0000-00000000000d', local_day(now()) - 45, local_day(now())) -> 'reasons' -> 0 ->> 'reason'), 'not_a_stout',
          'Rejection reasons are counted');
select is((public.admin_stats_scans('d0000000-0000-0000-0000-00000000000d', local_day(now()) - 45, local_day(now())) -> 'cities' -> 0 ->> 'city'), 'Amsterdam',
          'The busiest city comes from the address');
select is((select count(*)::int from jsonb_array_elements(public.admin_stats_money('d0000000-0000-0000-0000-00000000000d') -> 'months')), 2,
          'Money lists paid_usage and Google calls for the month');
select is((public.admin_stats_social('d0000000-0000-0000-0000-00000000000d', local_day(now()) - 6, local_day(now())) -> 'totals' ->> 'crews_new')::int, 0,
          'Social numbers come back');

select * from finish();
rollback;
