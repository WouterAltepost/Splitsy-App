-- Phase 10 batch 3: bar reports and suggestions, the bars editor, adding by hand, merging, deleting, photos.
begin;
create extension if not exists pgtap with schema extensions;
select plan(44);

-- Leftover local data must not change the counts below.
truncate public.bars cascade;

insert into auth.users (id, email) values
  ('f0000000-0000-0000-0000-00000000000f', 'founder@test.local'),
  ('a0000000-0000-0000-0000-00000000000a', 'admin@test.local'),
  ('d0000000-0000-0000-0000-00000000000d', 'manager@test.local'),
  ('10000000-0000-0000-0000-000000000001', 'piet@test.local'),
  ('10000000-0000-0000-0000-000000000002', 'sam@test.local');
insert into public.profiles (id, username, display_name, avatar_color) values
  ('f0000000-0000-0000-0000-00000000000f', 'fern', 'Fern', '#B5654A'),
  ('a0000000-0000-0000-0000-00000000000a', 'adam', 'Adam', '#B5654A'),
  ('d0000000-0000-0000-0000-00000000000d', 'mona', 'Mona', '#B5654A'),
  ('10000000-0000-0000-0000-000000000001', 'piet', 'Piet', '#B5654A'),
  ('10000000-0000-0000-0000-000000000002', 'sam', 'Sam', '#B5654A');
delete from public.staff_roles;
insert into public.staff_roles (user_id, role) values
  ('f0000000-0000-0000-0000-00000000000f', 'founder'),
  ('a0000000-0000-0000-0000-00000000000a', 'admin'),
  ('d0000000-0000-0000-0000-00000000000d', 'manager');

insert into public.bars (id, name, address, lat, lng, status, source, osm_ref, stout_confidence, country) values
  ('ba000000-0000-0000-0000-000000000001', 'Keep Bar', 'Rokin 1', 52.3700, 4.8900, 'confirmed', 'user', null, null, 'NL'),
  ('ba000000-0000-0000-0000-000000000002', 'Keep Bar Dup', null, 52.37005, 4.89005, 'confirmed', 'osm', 'node/2', 'likely', 'NL'),
  ('ba000000-0000-0000-0000-000000000003', 'Reported Bar', null, 52.3800, 4.8800, 'confirmed', 'osm', 'node/3', 'likely', 'NL'),
  ('ba000000-0000-0000-0000-000000000004', 'Kept Bar', null, 52.3900, 4.8700, 'confirmed', 'osm', 'node/4', 'likely', 'NL');
insert into public.bars (id, name, lat, lng, created_by, pending_review) values
  ('ba000000-0000-0000-0000-000000000005', 'Suggested', 52.36, 4.86, '10000000-0000-0000-0000-000000000002', true),
  ('ba000000-0000-0000-0000-000000000006', 'Bad Suggestion', 52.35, 4.85, '10000000-0000-0000-0000-000000000002', true);
insert into public.bar_candidates (osm_ref, area, name, lat, lng, status, bar_id) values
  ('node/3', 'test', 'Reported Bar', 52.38, 4.88, 'likely', 'ba000000-0000-0000-0000-000000000003'),
  ('node/9', 'test', 'Handmade', 52.30, 4.80, 'unknown', null);
insert into public.bar_reports (bar_id, bar_name, reporter_id, note) values
  ('ba000000-0000-0000-0000-000000000003', 'Reported Bar', '10000000-0000-0000-0000-000000000001', 'Lager only'),
  ('ba000000-0000-0000-0000-000000000004', 'Kept Bar', '10000000-0000-0000-0000-000000000001', null);
insert into public.bar_report_checks (bar_id, status, verdict, confidence) values
  ('ba000000-0000-0000-0000-000000000004', 'done', 'serves_stout', 'high');
insert into public.scans (client_scan_id, user_id, bar_id, photo_path, timezone, night_key, status, score, mode, direction, tier, at_bar) values
  (gen_random_uuid(), '10000000-0000-0000-0000-000000000001', 'ba000000-0000-0000-0000-000000000003', 'scans/10000000-0000-0000-0000-000000000001/r.jpg', 'UTC', current_date, 'scored', 60, 'branded', 'on', 'decent', true),
  (gen_random_uuid(), '10000000-0000-0000-0000-000000000001', 'ba000000-0000-0000-0000-000000000002', 'scans/10000000-0000-0000-0000-000000000001/d.jpg', 'UTC', current_date, 'scored', 90, 'branded', 'on', 'excellent', true),
  (gen_random_uuid(), '10000000-0000-0000-0000-000000000002', 'ba000000-0000-0000-0000-000000000002', 'scans/10000000-0000-0000-0000-000000000002/d.jpg', 'UTC', current_date, 'scored', 70, 'branded', 'on', 'good', true);
insert into public.bar_ratings (bar_id, user_id, rating) values
  ('ba000000-0000-0000-0000-000000000001', '10000000-0000-0000-0000-000000000001', 9),
  ('ba000000-0000-0000-0000-000000000002', '10000000-0000-0000-0000-000000000001', 3),
  ('ba000000-0000-0000-0000-000000000002', '10000000-0000-0000-0000-000000000002', 7);
insert into public.bar_favorites (user_id, bar_id) values
  ('10000000-0000-0000-0000-000000000002', 'ba000000-0000-0000-0000-000000000002');

-- ---------------------------------------------------------------------------
-- Reports and suggestions
-- ---------------------------------------------------------------------------
select is(jsonb_array_length(public.admin_bar_tips('d0000000-0000-0000-0000-00000000000d') -> 'reports'), 2, 'Managers see the open reports');
select is(jsonb_array_length(public.admin_bar_tips('d0000000-0000-0000-0000-00000000000d') -> 'suggestions'), 2, 'and the suggestions');
select throws_ok($$select public.admin_resolve_bar_report('d0000000-0000-0000-0000-00000000000d', 'ba000000-0000-0000-0000-000000000004', 'keep')$$,
                 '42501', 'not_allowed', 'Managers can''t decide');
select lives_ok($$select public.admin_resolve_bar_report('a0000000-0000-0000-0000-00000000000a', 'ba000000-0000-0000-0000-000000000004', 'keep')$$,
                'An admin keeps a reported bar');
select is((select stout_confidence from public.bars where id = 'ba000000-0000-0000-0000-000000000004'), 'yes',
          'A "serves stout" check marks it as pouring, as the script did');
select is((select outcome from public.map_tips where user_id = '10000000-0000-0000-0000-000000000001' and kind = 'report' and bar_name = 'Kept Bar'),
          'rejected', 'The reporter gets a strike');
select throws_ok($$select public.admin_resolve_bar_report('a0000000-0000-0000-0000-00000000000a', 'ba000000-0000-0000-0000-000000000003', 'remove')$$,
                 'P0001', 'reason_required', 'Removing a reported bar needs a reason');
select is((public.admin_resolve_bar_report('a0000000-0000-0000-0000-00000000000a', 'ba000000-0000-0000-0000-000000000003', 'remove', 'Menu shows no stout')
           -> 'objects' -> 0 ->> 'path'), '10000000-0000-0000-0000-000000000001/r.jpg', 'An admin removes it; the split photo is returned for deletion');
select ok(not exists (select 1 from public.bars where id = 'ba000000-0000-0000-0000-000000000003'), 'The bar is gone');
select is((select status from public.bar_candidates where osm_ref = 'node/3'), 'no', 'Its import candidate becomes "no"');
select is((select outcome from public.map_tips where kind = 'report' and bar_name = 'Reported Bar'), 'confirmed', 'The reporter earns a tip');
select is((select string_agg(action, ',' order by id) from public.admin_audit_log where action like 'bar_report.%'),
          'bar_report.keep,bar_report.remove', 'Both decisions are logged');

select lives_ok($$select public.admin_decide_suggestion('a0000000-0000-0000-0000-00000000000a', 'ba000000-0000-0000-0000-000000000005', 'approve')$$,
                'An admin approves a suggestion');
select ok((select not pending_review and status = 'confirmed' from public.bars where id = 'ba000000-0000-0000-0000-000000000005'), 'It is public and confirmed');
select lives_ok($$select public.admin_decide_suggestion('a0000000-0000-0000-0000-00000000000a', 'ba000000-0000-0000-0000-000000000006', 'reject', 'Not a pub')$$,
                'An admin rejects one');
select ok(not exists (select 1 from public.bars where id = 'ba000000-0000-0000-0000-000000000006'), 'The rejected bar is deleted');
select is((select count(*)::int from public.map_tips where user_id = '10000000-0000-0000-0000-000000000002' and kind = 'suggestion'), 2,
          'The suggester has a confirmed tip and a strike');
select throws_ok($$select public.admin_decide_suggestion('a0000000-0000-0000-0000-00000000000a', 'ba000000-0000-0000-0000-000000000001', 'approve')$$,
                 'P0002', 'not_found', 'Only waiting suggestions can be decided');

-- ---------------------------------------------------------------------------
-- Editor
-- ---------------------------------------------------------------------------
select throws_ok($$select public.admin_update_bar('d0000000-0000-0000-0000-00000000000d', 'ba000000-0000-0000-0000-000000000001', '{"name":"X"}')$$,
                 '42501', 'not_allowed', 'Managers can''t edit');
select lives_ok($$select public.admin_update_bar('a0000000-0000-0000-0000-00000000000a', 'ba000000-0000-0000-0000-000000000001',
                  '{"name":"Keep  Bar ","opening_hours":"Mo-Su 12:00-01:00","serves_food":true,"stout":"yes"}', 'Checked the menu')$$,
                'An admin edits a bar');
select is((select name || '|' || opening_hours || '|' || serves_food || '|' || stout_confidence from public.bars where id = 'ba000000-0000-0000-0000-000000000001'),
          'Keep Bar|Mo-Su 12:00-01:00|true|yes', 'Name tidied, hours, food and "pours stout" saved');
select ok((select (details ? 'opening_hours') and not (details ? 'name') from public.admin_audit_log where action = 'bar.update'),
          'The log lists what changed (the tidied name didn''t)');
select throws_ok($$select public.admin_update_bar('a0000000-0000-0000-0000-00000000000a', 'ba000000-0000-0000-0000-000000000001', '{"lat":123}')$$,
                 'P0001', 'invalid_bar', 'A pin off the globe is refused');
select throws_ok($$select public.admin_update_bar('a0000000-0000-0000-0000-00000000000a', 'ba000000-0000-0000-0000-000000000001', '{"stout":"maybe"}')$$,
                 'P0001', 'invalid_bar', 'Unknown stout values are refused');

-- ---------------------------------------------------------------------------
-- Adding by hand
-- ---------------------------------------------------------------------------
select is((public.admin_add_bar('a0000000-0000-0000-0000-00000000000a', 'Handmade', 'Dam 1', 52.30, 4.80, 'nl', 'node/9', 'Mo-Fr 16:00-01:00') ->> 'duplicate'),
          'false', 'An admin adds a bar from OpenStreetMap');
select is((select status || '|' || source || '|' || stout_confidence || '|' || country from public.bars where osm_ref = 'node/9'),
          'confirmed|osm|yes|NL', 'It is confirmed, linked to OSM and pours stout');
select is((select c.status from public.bar_candidates c where c.osm_ref = 'node/9'), 'yes', 'The import candidate points at it');
select is((public.admin_add_bar('a0000000-0000-0000-0000-00000000000a', 'handmade', null, 52.30001, 4.80001) ->> 'duplicate'),
          'true', 'The same name within 30 m returns the existing bar');
select throws_ok($$select public.admin_add_bar('a0000000-0000-0000-0000-00000000000a', 'Other', null, 52.1, 4.1, null, 'node/9')$$,
                 'P0001', 'osm_ref_taken', 'An OSM place can be one bar only');

-- ---------------------------------------------------------------------------
-- Merge
-- ---------------------------------------------------------------------------
select is((public.admin_merge_preview('d0000000-0000-0000-0000-00000000000d', 'ba000000-0000-0000-0000-000000000001', 'ba000000-0000-0000-0000-000000000002') -> 'moves' ->> 'scans'),
          '2', 'The preview counts the splits that move');
select is((public.admin_merge_preview('d0000000-0000-0000-0000-00000000000d', 'ba000000-0000-0000-0000-000000000001', 'ba000000-0000-0000-0000-000000000002') -> 'moves' ->> 'ratings_dropped'),
          '1', 'and the ratings that clash');
select throws_ok($$select public.admin_merge_bars('a0000000-0000-0000-0000-00000000000a', 'ba000000-0000-0000-0000-000000000001', 'ba000000-0000-0000-0000-000000000002', 'Duplicate')$$,
                 '42501', 'not_allowed', 'Admins can''t merge');
select throws_ok($$select public.admin_merge_bars('f0000000-0000-0000-0000-00000000000f', 'ba000000-0000-0000-0000-000000000001', 'ba000000-0000-0000-0000-000000000001', 'Duplicate')$$,
                 'P0001', 'same_bar', 'A bar can''t merge into itself');
select lives_ok($$select public.admin_merge_bars('f0000000-0000-0000-0000-00000000000f', 'ba000000-0000-0000-0000-000000000001', 'ba000000-0000-0000-0000-000000000002', 'Duplicate')$$,
                'A founder merges');
select is((select count(*)::int from public.scans where bar_id = 'ba000000-0000-0000-0000-000000000001'), 2, 'The splits moved');
select is((select rating from public.bar_ratings where bar_id = 'ba000000-0000-0000-0000-000000000001' and user_id = '10000000-0000-0000-0000-000000000001'),
          9, 'A clashing rating keeps the one at the kept bar');
select is((select rating_count || '|' || rating_avg from public.bars where id = 'ba000000-0000-0000-0000-000000000001'), '2|8.0',
          'The rating aggregates are refreshed');
select is((select count(*)::int from public.bar_favorites where bar_id = 'ba000000-0000-0000-0000-000000000001'), 1, 'Favourites moved');
select is((select osm_ref from public.bars where id = 'ba000000-0000-0000-0000-000000000001'), 'node/2', 'The kept bar inherits the OSM link');
select ok(not exists (select 1 from public.bars where id = 'ba000000-0000-0000-0000-000000000002'), 'The duplicate is gone');

-- ---------------------------------------------------------------------------
-- Delete and photos
-- ---------------------------------------------------------------------------
select throws_ok($$select public.admin_delete_bar('a0000000-0000-0000-0000-00000000000a', 'ba000000-0000-0000-0000-000000000001', 'Closed')$$,
                 '42501', 'not_allowed', 'Admins can''t delete a bar');
select lives_ok($$select public.admin_add_bar_upload('a0000000-0000-0000-0000-00000000000a', 'ba000000-0000-0000-0000-000000000001',
                  'ba000000-0000-0000-0000-000000000001/00000000-0000-0000-0000-000000000abc.jpg', 1200, 800)$$,
                'An admin adds a photo');
select is((jsonb_array_length(public.admin_delete_bar('f0000000-0000-0000-0000-00000000000f', 'ba000000-0000-0000-0000-000000000001', 'Closed down') -> 'objects')),
          3, 'A founder deletes the bar; its photo and both split photos are returned for deletion');
select is((select status from public.bar_candidates where osm_ref = 'node/2'), null, 'No candidate for node/2 existed, nothing else changed');

select * from finish();
rollback;
