-- Feedback round 5: reporting a bar that doesn't pour stout, Claude's check queue, and a founder removing it.
begin;
create extension if not exists pgtap with schema extensions;
select plan(12);

insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-00000000000a', 'alice@test.local'),
  ('b0000000-0000-0000-0000-00000000000b', 'bob@test.local');

insert into public.profiles (id, username, display_name, avatar_color) values
  ('a0000000-0000-0000-0000-00000000000a', 'alice', 'Alice', '#B5654A'),
  ('b0000000-0000-0000-0000-00000000000b', 'bob',   'Bob',   '#C9A24B');

insert into public.bars (id, name, lat, lng, status, source, osm_ref) values
  ('ba000000-0000-0000-0000-000000000001', 'Cocktail Corner', 52.37, 4.89, 'confirmed', 'osm', 'node/123'),
  ('ba000000-0000-0000-0000-000000000002', 'The Stag', 52.38, 4.90, 'confirmed', 'user', null);

insert into public.bar_candidates (osm_ref, area, name, lat, lng, status, bar_id) values
  ('node/123', 'test', 'Cocktail Corner', 52.37, 4.89, 'likely', 'ba000000-0000-0000-0000-000000000001');

insert into public.scans (client_scan_id, user_id, bar_id, photo_path, timezone, night_key, status, score, mode, direction, tier)
values (gen_random_uuid(), 'b0000000-0000-0000-0000-00000000000b', 'ba000000-0000-0000-0000-000000000001',
        'b0000000-0000-0000-0000-00000000000b/one.jpg', 'Europe/Amsterdam', current_date, 'scored', 70, 'branded', 'on', 'good'),
       (gen_random_uuid(), 'b0000000-0000-0000-0000-00000000000b', 'ba000000-0000-0000-0000-000000000002',
        'b0000000-0000-0000-0000-00000000000b/two.jpg', 'Europe/Amsterdam', current_date, 'scored', 90, 'branded', 'on', 'excellent');

set local role authenticated;
set local request.jwt.claims to '{"sub":"a0000000-0000-0000-0000-00000000000a","role":"authenticated"}';

select lives_ok($$select public.report_bar('ba000000-0000-0000-0000-000000000001', 'Only cocktails')$$, 'Alice reports a bar');
select lives_ok($$select public.report_bar('ba000000-0000-0000-0000-000000000001', null)$$, 'Reporting twice is fine');
select throws_ok($$select * from public.bar_reports$$, '42501', null, 'Reports aren''t readable by clients');
select throws_ok($$select * from public.open_bar_reports()$$, '42501', null, 'The founder tools aren''t for clients');
select throws_ok($$select public.report_bar('ba000000-0000-0000-0000-0000000000ff')$$, 'P0002', 'not_found', 'Unknown bar');

set local request.jwt.claims to '{"sub":"b0000000-0000-0000-0000-00000000000b","role":"authenticated"}';
select lives_ok($$select public.report_bar('ba000000-0000-0000-0000-000000000001', null)$$, 'Bob reports it too');

reset role;
select results_eq(
  $$select report_count, notes, check_status, split_count from public.open_bar_reports()$$,
  $$values (2, array['Only cocktails']::text[], 'queued'::text, 1)$$,
  'One row per bar: two reports, one check queued, one split there'
);

-- The worker claims and finishes the check.
select results_eq(
  $$select name, report_count from public.claim_bar_report_check()$$,
  $$values ('Cocktail Corner'::text, 2)$$,
  'The worker claims the check'
);
select is((select count(*)::int from public.claim_bar_report_check()), 0, 'Nothing else is due');
select public.finish_bar_report_check('ba000000-0000-0000-0000-000000000001', 'done', 'no_stout', 'high',
                                      'https://example.com/menu', 'Menu lists no stout.', 'claude-haiku-5-5', 0.03);

-- The founder removes it.
select results_eq(
  $$select photo_path from public.remove_reported_bar('ba000000-0000-0000-0000-000000000001')$$,
  $$values ('b0000000-0000-0000-0000-00000000000b/one.jpg'::text)$$,
  'Removing returns the scan photos to delete'
);
select results_eq(
  $$select (select count(*)::int from public.bars where id = 'ba000000-0000-0000-0000-000000000001'),
           (select count(*)::int from public.scans where user_id = 'b0000000-0000-0000-0000-00000000000b'),
           (select status from public.bar_candidates where osm_ref = 'node/123'),
           (select count(*)::int from public.bar_reports where status = 'removed')$$,
  $$values (0, 1, 'no'::text, 2)$$,
  'The bar and its split are gone, the other split stays, the import won''t bring it back, the reports are kept'
);

-- Keeping a bar the check found stout at.
set local role authenticated;
set local request.jwt.claims to '{"sub":"a0000000-0000-0000-0000-00000000000a","role":"authenticated"}';
select public.report_bar('ba000000-0000-0000-0000-000000000002', null);
reset role;
select public.claim_bar_report_check();
select public.finish_bar_report_check('ba000000-0000-0000-0000-000000000002', 'done', 'serves_stout', 'high',
                                      'https://example.com/stag', 'Stout on tap in photos.', 'claude-haiku-5-5', 0.02);
select public.keep_reported_bar('ba000000-0000-0000-0000-000000000002');
select results_eq(
  $$select b.stout_confidence, (select status from public.bar_reports r where r.bar_id = b.id)
    from public.bars b where b.id = 'ba000000-0000-0000-0000-000000000002'$$,
  $$values ('yes'::text, 'kept'::text)$$,
  'Keeping closes the report and marks the bar as pouring stout'
);

select * from finish();
rollback;
