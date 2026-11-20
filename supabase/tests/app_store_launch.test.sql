-- Phase 09: content reports, blocks in shared crews, the word filter, terms, moderation and the scan cap.
begin;
create extension if not exists pgtap with schema extensions;
select plan(50);

insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-00000000000a', 'alice@test.local'),
  ('b0000000-0000-0000-0000-00000000000b', 'bob@test.local'),
  ('c0000000-0000-0000-0000-00000000000c', 'cara@test.local'),
  ('d0000000-0000-0000-0000-00000000000d', 'dave@test.local');

insert into public.profiles (id, username, display_name, avatar_color, avatar_path) values
  ('a0000000-0000-0000-0000-00000000000a', 'alice', 'Alice', '#B5654A', null),
  ('b0000000-0000-0000-0000-00000000000b', 'bob_b', 'Bob',   '#C9A24B', 'b0000000-0000-0000-0000-00000000000b/00000000-0000-0000-0000-0000000000f1.jpg'),
  ('c0000000-0000-0000-0000-00000000000c', 'cara',  'Cara',  '#C9A24B', null),
  ('d0000000-0000-0000-0000-00000000000d', 'dave',  'Dave',  '#C9A24B', null);
-- Phase 10: admins come from staff_roles (profiles.is_admin follows by trigger).
insert into public.staff_roles (user_id, role) values ('d0000000-0000-0000-0000-00000000000d', 'founder');

-- ---------------------------------------------------------------------------
-- Word filter
-- ---------------------------------------------------------------------------
select ok(public.text_is_inappropriate('fuck_you'), 'A username with a blocked word is caught');
select ok(public.text_is_inappropriate('F.U.C.K crew'), 'Dots in between don''t hide it');
select ok(public.text_is_inappropriate('sh1t'), 'Look-alike digits are read as letters');
select ok(public.text_is_inappropriate('Kankerlijers'), 'Dutch too');
select ok(public.text_is_inappropriate('wat een kutje'), 'Dutch endings');
select ok(not public.text_is_inappropriate('Scunthorpe Stout Club'), 'Scunthorpe passes');
select ok(not public.text_is_inappropriate('Hoera, vrijdag!'), 'Hoera passes');
select ok(not public.text_is_inappropriate('Dick''s pub'), 'The Dutch first name Dick passes');
select ok(not public.text_is_inappropriate('Kan Kerkstraat 12'), 'Words aren''t glued across spaces');
select ok(not public.text_is_inappropriate(null), 'Null is fine');

set local role authenticated;
set local request.jwt.claims to '{"sub":"a0000000-0000-0000-0000-00000000000a","role":"authenticated"}';

select throws_ok($$update public.profiles set display_name = 'Big Twat' where id = auth.uid()$$,
                 'P0001', 'inappropriate_text', 'Display names are filtered');
select throws_ok($$select public.create_group('Kanker crew', '🍺')$$, 'P0001', 'inappropriate_text',
                 'Crew names are filtered');

-- Alice's crew with Bob and Cara.
select lives_ok($$select public.create_group('Friday Club', '🍺')$$, 'A clean crew name passes');
reset role;
insert into public.group_members (group_id, user_id)
select g.id, u.id from public.groups g, (values ('b0000000-0000-0000-0000-00000000000b'::uuid),
                                               ('c0000000-0000-0000-0000-00000000000c'::uuid)) u(id)
where g.name = 'Friday Club';
insert into public.scans (id, client_scan_id, user_id, bar_id, photo_path, timezone, night_key, status, score, mode,
                          direction, tier, at_bar)
values ('5ca00000-0000-0000-0000-0000000000b1', gen_random_uuid(), 'b0000000-0000-0000-0000-00000000000b', null,
        'scans/b0000000-0000-0000-0000-00000000000b/1.jpg', 'Europe/Amsterdam', current_date, 'scored', 88,
        'branded', 'on', 'excellent', true),
       ('5ca00000-0000-0000-0000-0000000000c1', gen_random_uuid(), 'c0000000-0000-0000-0000-00000000000c', null,
        'scans/c0000000-0000-0000-0000-00000000000c/1.jpg', 'Europe/Amsterdam', current_date, 'scored', 70,
        'branded', 'on', 'good', true);
insert into public.events (id, group_id, created_by, title, starts_at, note)
select 'e0000000-0000-0000-0000-0000000000b1', g.id, 'b0000000-0000-0000-0000-00000000000b', 'Pints',
       now() + interval '1 day', 'Bring cash'
from public.groups g where g.name = 'Friday Club';
set local role authenticated;

select throws_ok($$insert into public.events (group_id, starts_at, note)
                   select id, now() + interval '1 day', 'klootzak' from public.groups where name = 'Friday Club'$$,
                 'P0001', 'inappropriate_text', 'Plan notes are filtered');

-- ---------------------------------------------------------------------------
-- Terms
-- ---------------------------------------------------------------------------
select lives_ok($$select public.accept_terms(1)$$, 'Accepting the terms');
select is((select terms_version from public.profiles where id = auth.uid()), 1, 'The version is stored');
select ok((select terms_accepted_at is not null from public.profiles where id = auth.uid()), 'With a time');
select throws_ok($$update public.profiles set terms_version = 9 where id = auth.uid()$$, '42501', null,
                 'Clients can''t write the terms columns directly');

-- ---------------------------------------------------------------------------
-- Content reports
-- ---------------------------------------------------------------------------
select is((select count(*)::int from public.scans where id = '5ca00000-0000-0000-0000-0000000000c1'), 1,
          'Alice sees Cara''s split');
select lives_ok($$select public.report_content('scan', '5ca00000-0000-0000-0000-0000000000c1', 'offensive', 'rude')$$,
                'Alice reports it');
select is((select count(*)::int from public.scans where id = '5ca00000-0000-0000-0000-0000000000c1'), 0,
          'And no longer sees it');
select is((select count(*)::int from public.content_hides where kind = 'scan'), 1, 'The hide is hers to read');
select lives_ok($$select public.report_content('avatar', 'b0000000-0000-0000-0000-00000000000b', 'offensive')$$,
                'A profile photo');
select is((select photo_path from public.content_hides where kind = 'avatar'),
          'b0000000-0000-0000-0000-00000000000b/00000000-0000-0000-0000-0000000000f1.jpg', 'The reported photo is remembered');
select throws_ok($$select public.report_content('avatar', 'c0000000-0000-0000-0000-00000000000c', 'offensive')$$,
                 'P0002', 'not_found', 'No photo, nothing to report');
select throws_ok($$select public.report_content('scan', gen_random_uuid(), 'spam')$$, 'P0002', 'not_found',
                 'An unknown split');
select throws_ok($$select public.report_content('plan', 'e0000000-0000-0000-0000-0000000000b1', 'rude')$$,
                 'P0001', 'invalid_report', 'An unknown reason');
select lives_ok($$select public.report_content('plan', 'e0000000-0000-0000-0000-0000000000b1', 'spam')$$, 'A plan');
select is((select count(*)::int from public.events where id = 'e0000000-0000-0000-0000-0000000000b1'), 0,
          'A reported plan is hidden for the reporter');
select throws_ok($$select * from public.content_reports$$, '42501', null, 'Reports are not readable by users');
select throws_ok($$select public.admin_open_report_count()$$, '42501', 'not_allowed', 'Only founders count reports');

-- ---------------------------------------------------------------------------
-- Blocks in a shared crew
-- ---------------------------------------------------------------------------
select is((select count(*)::int from public.events where id = 'e0000000-0000-0000-0000-0000000000b1'), 0,
          'Before blocking, the reported plan is already hidden');
select lives_ok($$select public.block_user('b0000000-0000-0000-0000-00000000000b')$$, 'Alice blocks Bob');
select is((select count(*)::int from public.scans where user_id = 'b0000000-0000-0000-0000-00000000000b'), 0,
          'His splits are hidden, crew or not');
select is((select count(*)::int from public.events where id = 'e0000000-0000-0000-0000-0000000000b1'), 0,
          'And his plans');
select results_eq(
  $$select display_name, is_blocked from public.competition_standings(
      (select id from public.competitions where group_id = (select id from public.groups where name = 'Friday Club')))
    where user_id = 'b0000000-0000-0000-0000-00000000000b'$$,
  $$values ('Blocked player'::text, true)$$,
  'The leaderboard keeps his row as Blocked player'
);
select throws_ok(
  $$select public.create_duel((select id from public.groups where name = 'Friday Club'),
                              'b0000000-0000-0000-0000-00000000000b', 'day')$$,
  'P0001', 'duels_retired', 'No duels with someone you blocked (none at all since 20 Nov 2026)');
select results_eq($$select username from public.my_blocks()$$, $$values ('bob_b'::text)$$, 'Settings lists him');

set local request.jwt.claims to '{"sub":"b0000000-0000-0000-0000-00000000000b","role":"authenticated"}';
select is((select count(*)::int from public.scans where user_id = 'a0000000-0000-0000-0000-00000000000a'), 0,
          'The blocked side doesn''t see the blocker''s splits either');
select throws_ok(
  $$select public.create_duel((select id from public.groups where name = 'Friday Club'),
                              'a0000000-0000-0000-0000-00000000000a', 'day')$$,
  'P0001', 'duels_retired', 'Nor challenge them');

-- ---------------------------------------------------------------------------
-- Moderation
-- ---------------------------------------------------------------------------
set local request.jwt.claims to '{"sub":"d0000000-0000-0000-0000-00000000000d","role":"authenticated"}';
select is(public.admin_open_report_count(), 3, 'A founder sees three open reports');

reset role;
select is((select count(*)::int from public.moderation_queue()), 3, 'The queue lists them');
select is(
  public.moderation_resolve('d0000000-0000-0000-0000-00000000000d', 'content',
    (select id from public.content_reports where kind = 'scan'), 'remove') -> 'objects',
  '[{"bucket": "scans", "path": "c0000000-0000-0000-0000-00000000000c/1.jpg"}]'::jsonb,
  'Removing a split deletes it and hands back its photo');
select is((select count(*)::int from public.user_notices where user_id = 'c0000000-0000-0000-0000-00000000000c'), 1,
          'Cara is told');
select is(
  public.moderation_resolve('d0000000-0000-0000-0000-00000000000d', 'content',
    (select id from public.content_reports where kind = 'avatar'), 'ban') ->> 'banned_user',
  'b0000000-0000-0000-0000-00000000000b', 'A ban names the user');
select is((select count(*)::int from public.group_members where user_id = 'b0000000-0000-0000-0000-00000000000b'), 0,
          'A banned account leaves its crews');
select is((select count(*)::int from public.content_reports where status = 'open'), 0,
          'Every open report about him is closed');

set local role authenticated;
set local request.jwt.claims to '{"sub":"b0000000-0000-0000-0000-00000000000b","role":"authenticated"}';
select throws_ok($$select public.follow_user('c0000000-0000-0000-0000-00000000000c')$$, '42501', 'account_suspended',
                 'A banned account can''t use the RPCs');
reset role;

-- ---------------------------------------------------------------------------
-- Scan cap
-- ---------------------------------------------------------------------------
select isnt(public.reserve_paid_spend('scan', 0.5, 1), null, 'A scan reserves under the cap');
select is(public.reserve_paid_spend('scan', 0.6, 1), null, 'Past the cap the scan is refused');

select * from finish();
rollback;
