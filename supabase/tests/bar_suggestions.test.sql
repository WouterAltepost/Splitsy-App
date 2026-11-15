-- Feedback round 6: suggested bars, Claude's auto-approval, map tips and strikes, and the new badges.
begin;
create extension if not exists pgtap with schema extensions;
select plan(30);

insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-00000000000a', 'alice@test.local'),
  ('b0000000-0000-0000-0000-00000000000b', 'bob@test.local');
insert into public.profiles (id, username, display_name, avatar_color) values
  ('a0000000-0000-0000-0000-00000000000a', 'alice', 'Alice', '#B5654A'),
  ('b0000000-0000-0000-0000-00000000000b', 'bob',   'Bob',   '#C9A24B');
insert into public.bar_cells (id, min_lat, min_lng, max_lat, max_lng, status, country)
select floor(52.37 / 0.05)::bigint || ':' || floor(4.89 / 0.05)::bigint, 52.35, 4.85, 52.4, 4.9, 'done', 'NL';

set local role authenticated;
set local request.jwt.claims to '{"sub":"a0000000-0000-0000-0000-00000000000a","role":"authenticated"}';

-- Suggesting
select set_config('test.bar', (public.add_bar('The New Stag', 'Kade 1', 52.37, 4.89)).id::text, true);
select results_eq(
  $$select pending_review, status, country from public.bars where id = current_setting('test.bar')::uuid$$,
  $$values (true, 'unconfirmed'::text, 'NL'::text)$$,
  'A suggestion is pending, and gets its country from the imported cell'
);
select is((public.add_bar('the new stag', null, 52.37001, 4.89001)).id::text, current_setting('test.bar'),
          'Suggesting it again returns your own pending bar');
select is((public.add_bar('Abroad Bar', null, 53.34, -6.26, 'ie')).country, 'IE', 'Apple Maps'' country wins, upper case');

set local request.jwt.claims to '{"sub":"b0000000-0000-0000-0000-00000000000b","role":"authenticated"}';
select is((select count(*)::int from public.bars where id = current_setting('test.bar')::uuid), 0,
          'Someone else doesn''t see a pending bar');
select is((select count(*)::int from public.bars_in_bounds(52, 4, 53, 5)), 0, 'nor in the map''s bounds');
select throws_ok($$select public.report_bar(current_setting('test.bar')::uuid)$$, 'P0002', 'not_found',
                 'A pending bar can''t be reported');

-- Alice scans there while it waits (written by score-scan with at_bar false).
reset role;
insert into public.scans (client_scan_id, user_id, bar_id, photo_path, timezone, night_key, status, score, mode, direction,
                          tier, at_bar, distance_to_bar_m, created_at)
values (gen_random_uuid(), 'a0000000-0000-0000-0000-00000000000a', current_setting('test.bar')::uuid,
        'a0000000-0000-0000-0000-00000000000a/p.jpg', 'Europe/Amsterdam', '2026-03-17', 'scored', 90, 'branded', 'on',
        'excellent', false, 12, '2026-03-17 20:00+01');

select results_eq(
  $$select kind, name, country from public.claim_bar_report_check()$$,
  $$values ('suggestion'::text, 'The New Stag'::text, 'NL'::text)$$,
  'Claude gets the suggestion'
);
-- An unclear check waits for a founder.
select public.finish_bar_report_check(current_setting('test.bar')::uuid, 'done', 'unclear', 'low', null, 'No info.', 'm', 0.02);
select is((select pending_review from public.bars where id = current_setting('test.bar')::uuid), true, 'Unclear: still pending');
select is((select count(*)::int from public.open_bar_suggestions()), 2, 'The founder sees both suggestions');
-- A clear one approves it.
select public.finish_bar_report_check(current_setting('test.bar')::uuid, 'done', 'serves_stout', 'high', 'https://x.test', 'On tap.', 'm', 0.02);
select results_eq(
  $$select pending_review, status, stout_confidence from public.bars where id = current_setting('test.bar')::uuid$$,
  $$values (false, 'confirmed'::text, 'yes'::text)$$,
  'Serves stout, high confidence: approved'
);
select is((select at_bar from public.scans where bar_id = current_setting('test.bar')::uuid), true, 'The waiting split counts now');

set local role authenticated;
set local request.jwt.claims to '{"sub":"b0000000-0000-0000-0000-00000000000b","role":"authenticated"}';
select is((select count(*)::int from public.bars where id = current_setting('test.bar')::uuid), 1, 'Everyone sees it now');

set local request.jwt.claims to '{"sub":"a0000000-0000-0000-0000-00000000000a","role":"authenticated"}';
select results_eq($$select confirmed, strikes from public.map_tip_summary('a0000000-0000-0000-0000-00000000000a')$$,
                  $$values (1, 0)$$, 'One confirmed map tip');
select results_eq($$select kind, outcome from public.my_map_tip_notices()$$, $$values ('suggestion'::text, 'confirmed'::text)$$,
                  'Alice is told once');
select lives_ok($$select public.mark_map_tip_notices_seen(array(select id from public.my_map_tip_notices()))$$, 'Seen');
select is((select count(*)::int from public.my_map_tip_notices()), 0, 'Not told twice');

-- Badges from that one split: Scout, St. Patrick's (17 March, local), Clean split.
select ok((select array_agg(badge) from public.profile_badges('a0000000-0000-0000-0000-00000000000a'))
          @> array['scout', 'st_patricks', 'clean_split'], 'Scout, St. Patrick''s and Clean split');
select ok(not ((select array_agg(badge) from public.profile_badges('a0000000-0000-0000-0000-00000000000a')) && array['abroad', 'sunday_session']),
          'No Abroad (one country) or Sunday Session (a Tuesday)');

-- A second country, on a Sunday: Abroad and Sunday Session.
reset role;
insert into public.bars (id, name, lat, lng, status, country) values
  ('ba000000-0000-0000-0000-0000000000d1', 'Dublin Bar', 53.34, -6.26, 'confirmed', 'IE');
insert into public.scans (client_scan_id, user_id, bar_id, photo_path, timezone, night_key, status, score, mode, direction,
                          tier, at_bar, distance_to_bar_m, created_at)
values (gen_random_uuid(), 'a0000000-0000-0000-0000-00000000000a', 'ba000000-0000-0000-0000-0000000000d1',
        'a0000000-0000-0000-0000-00000000000a/d.jpg', 'Europe/Dublin', '2026-11-15', 'scored', 70, 'branded', 'on',
        'good', true, 5, '2026-11-15 14:00+00');
set local role authenticated;
select ok((select array_agg(badge) from public.profile_badges('a0000000-0000-0000-0000-00000000000a'))
          @> array['abroad', 'sunday_session'], 'Abroad and Sunday Session');

-- Rejections: strikes, and the lock after three.
reset role;
select public.reject_suggested_bar((select id from public.bars where name = 'Abroad Bar'));
select is((select count(*)::int from public.bars where name = 'Abroad Bar'), 0, 'A rejected suggestion is deleted');
insert into public.map_tips (user_id, kind, bar_name, outcome, decided_at) values
  ('a0000000-0000-0000-0000-00000000000a', 'report', 'X', 'rejected', now() - interval '10 days'),
  ('a0000000-0000-0000-0000-00000000000a', 'report', 'Y', 'rejected', now() - interval '200 days');
set local role authenticated;
select is((select strikes from public.map_tip_summary('a0000000-0000-0000-0000-00000000000a')), 2, 'Two strikes in 90 days');
select lives_ok($$select public.add_bar('Fine Bar', null, 52.0, 4.0)$$, 'Still allowed with two');
reset role;
insert into public.map_tips (user_id, kind, bar_name, outcome) values
  ('a0000000-0000-0000-0000-00000000000a', 'suggestion', 'Z', 'rejected');
set local role authenticated;
select throws_ok($$select public.add_bar('Locked Bar', null, 52.1, 4.1)$$, '42501', 'tips_locked', 'Three strikes lock suggesting');
select throws_ok($$select public.report_bar('ba000000-0000-0000-0000-0000000000d1')$$, '42501', 'tips_locked', 'and reporting');
select ok((select locked_until > now() + interval '29 days' from public.map_tip_summary('a0000000-0000-0000-0000-00000000000a')),
          'Locked for 30 days');
select is((select strikes from public.my_map_tip_notices() order by decided_at desc limit 1), 3,
          'The notice says which strike it was');
reset role;
select is((select strikes from public.map_tip_offenders() where username = 'alice'), 3, 'The founders see the offender');

-- Two suggestions of the same bar: the second is merged into the first on approval.
set local role authenticated;
set local request.jwt.claims to '{"sub":"b0000000-0000-0000-0000-00000000000b","role":"authenticated"}';
select set_config('test.twin', (public.add_bar('The New Stag', null, 52.37002, 4.89002)).id::text, true);
select is((select pending_review from public.bars where id = current_setting('test.twin')::uuid), false,
          'Suggesting a bar that''s already public returns it');
reset role;
insert into public.bars (id, name, lat, lng, created_by, pending_review) values
  ('ba000000-0000-0000-0000-0000000000e1', 'Twin Pub', 52.36, 4.88, 'a0000000-0000-0000-0000-00000000000a', true),
  ('ba000000-0000-0000-0000-0000000000e2', 'Twin Pub', 52.36001, 4.88001, 'b0000000-0000-0000-0000-00000000000b', true);
select public.approve_suggested_bar('ba000000-0000-0000-0000-0000000000e1');
select public.approve_suggested_bar('ba000000-0000-0000-0000-0000000000e2');
select is((select count(*)::int from public.bars where name = 'Twin Pub'), 1, 'Only one Twin Pub on the map');
select is((select count(*)::int from public.map_tips where bar_name = 'Twin Pub' and outcome = 'confirmed'), 2,
          'Both finders earn the tip');

select * from finish();
rollback;
