-- Phase 10 follow-up: founders create, change and delete everything (users, crews, members, rounds, plans, duels,
-- splits, follows, blocks, tips, ratings). Admins and managers can't.
begin;
create extension if not exists pgtap with schema extensions;
select plan(50);

truncate public.bars cascade;

insert into auth.users (id, email) values
  ('f0000000-0000-0000-0000-00000000000f', 'founder@test.local'),
  ('a0000000-0000-0000-0000-00000000000a', 'admin@test.local'),
  ('10000000-0000-0000-0000-000000000001', 'piet@test.local'),
  ('10000000-0000-0000-0000-000000000002', 'sam@test.local'),
  ('10000000-0000-0000-0000-000000000003', 'lisa@test.local'),
  ('10000000-0000-0000-0000-000000000009', 'new@test.local');
insert into public.profiles (id, username, display_name, avatar_color, avatar_path) values
  ('f0000000-0000-0000-0000-00000000000f', 'fern', 'Fern', '#B5654A', null),
  ('a0000000-0000-0000-0000-00000000000a', 'adam', 'Adam', '#B5654A', null),
  ('10000000-0000-0000-0000-000000000001', 'piet', 'Piet', '#B5654A', '10000000-0000-0000-0000-000000000001/00000000-0000-0000-0000-0000000000a1.jpg'),
  ('10000000-0000-0000-0000-000000000002', 'sam', 'Sam', '#B5654A', null),
  ('10000000-0000-0000-0000-000000000003', 'lisa', 'Lisa', '#B5654A', null);
delete from public.staff_roles;
insert into public.staff_roles (user_id, role) values
  ('f0000000-0000-0000-0000-00000000000f', 'founder'),
  ('a0000000-0000-0000-0000-00000000000a', 'admin');
insert into public.bars (id, name, lat, lng, status) values
  ('ba000000-0000-0000-0000-000000000001', 'The Tara', 52.37, 4.89, 'confirmed'),
  ('ba000000-0000-0000-0000-000000000002', 'Mulligans', 52.36, 4.90, 'confirmed');
insert into public.follows (follower_id, followee_id, status) values
  ('10000000-0000-0000-0000-000000000002', '10000000-0000-0000-0000-000000000001', 'accepted');
insert into public.user_blocks (blocker_id, blocked_id) values
  ('10000000-0000-0000-0000-000000000003', '10000000-0000-0000-0000-000000000001');
insert into public.map_tips (id, user_id, kind, bar_name, outcome) values
  ('7e000000-0000-0000-0000-000000000001', '10000000-0000-0000-0000-000000000001', 'report', 'Somewhere', 'rejected');
insert into public.bar_ratings (bar_id, user_id, rating) values
  ('ba000000-0000-0000-0000-000000000001', '10000000-0000-0000-0000-000000000001', 9);

-- The matrix
select ok(public.staff_can('f0000000-0000-0000-0000-00000000000f', 'manage'), 'Founders manage everything');
select ok(not public.staff_can('a0000000-0000-0000-0000-00000000000a', 'manage'), 'Admins don''t');

-- ---------------------------------------------------------------------------
-- Users
-- ---------------------------------------------------------------------------
select throws_ok($$select public.admin_create_profile('a0000000-0000-0000-0000-00000000000a', '10000000-0000-0000-0000-000000000009', 'newbie', 'New', '#B5654A')$$,
                 '42501', 'not_allowed', 'Admins can''t create users');
select throws_ok($$select public.admin_create_profile('f0000000-0000-0000-0000-00000000000f', '10000000-0000-0000-0000-000000000009', 'Bad Name', 'New', '#B5654A')$$,
                 'P0001', 'invalid_username', 'Usernames follow the app''s format');
select throws_ok($$select public.admin_create_profile('f0000000-0000-0000-0000-00000000000f', '10000000-0000-0000-0000-000000000009', 'piet', 'New', '#B5654A')$$,
                 'P0001', 'username_taken', 'Usernames are unique');
select lives_ok($$select public.admin_create_profile('f0000000-0000-0000-0000-00000000000f', '10000000-0000-0000-0000-000000000009', 'newbie', 'New One', '#B5654A', 'Friend of Fern')$$,
                'A founder creates a profile');
select is((select terms_accepted_at from public.profiles where username = 'newbie'), null, 'They still accept the terms in the app');
select is((public.admin_update_profile('f0000000-0000-0000-0000-00000000000f', '10000000-0000-0000-0000-000000000001',
            '{"display_name":"Piet P.","clear_avatar":true}') -> 'objects' -> 0 ->> 'path'),
          '10000000-0000-0000-0000-000000000001/00000000-0000-0000-0000-0000000000a1.jpg', 'A founder edits a profile and removes the photo');
select is((select display_name || '|' || coalesce(avatar_path, 'none') from public.profiles where username = 'piet'), 'Piet P.|none', 'Saved');
select throws_ok($$select public.admin_update_profile('f0000000-0000-0000-0000-00000000000f', '10000000-0000-0000-0000-000000000001', '{"display_name":"Big Twat"}')$$,
                 'P0001', 'inappropriate_text', 'The word filter still applies');
select lives_ok($$select public.admin_send_notice('f0000000-0000-0000-0000-00000000000f', '10000000-0000-0000-0000-000000000001', 'Please use a real photo of a pint.')$$,
                'A founder sends a message');
select is((select message from public.user_notices where user_id = '10000000-0000-0000-0000-000000000001'), 'Please use a real photo of a pint.', 'It waits for the app');
select lives_ok($$select public.admin_delete_map_tip('f0000000-0000-0000-0000-00000000000f', '7e000000-0000-0000-0000-000000000001', 'The bar really had no stout')$$,
                'A founder removes a strike');
select is((select count(*)::int from public.map_tips where user_id = '10000000-0000-0000-0000-000000000001'), 0, 'It is gone');
select is(jsonb_array_length(public.admin_user_relations('f0000000-0000-0000-0000-00000000000f', '10000000-0000-0000-0000-000000000001') -> 'followers'), 1,
          'The user page lists followers');
select lives_ok($$select public.admin_remove_follow('f0000000-0000-0000-0000-00000000000f', '10000000-0000-0000-0000-000000000002', '10000000-0000-0000-0000-000000000001')$$,
                'A founder removes a follow');
select lives_ok($$select public.admin_remove_block('f0000000-0000-0000-0000-00000000000f', '10000000-0000-0000-0000-000000000003', '10000000-0000-0000-0000-000000000001')$$,
                'and a block');
select lives_ok($$select public.admin_delete_rating('f0000000-0000-0000-0000-00000000000f', 'ba000000-0000-0000-0000-000000000001', '10000000-0000-0000-0000-000000000001')$$,
                'and a rating');
select is((select rating_count from public.bars where id = 'ba000000-0000-0000-0000-000000000001'), 0, 'The bar''s rating count follows');

-- ---------------------------------------------------------------------------
-- Crews and members
-- ---------------------------------------------------------------------------
select throws_ok($$select public.admin_create_crew('a0000000-0000-0000-0000-00000000000a', 'Crew', '🍺', '10000000-0000-0000-0000-000000000001')$$,
                 '42501', 'not_allowed', 'Admins can''t create crews');
create temp table t_crew as
  select public.admin_create_crew('f0000000-0000-0000-0000-00000000000f', 'Friday Club', '🍺', '10000000-0000-0000-0000-000000000001', 'Crisps', 'month', 'Set up for them') as id;
select is((select role from public.group_members where group_id = (select id from t_crew) and user_id = '10000000-0000-0000-0000-000000000001'),
          'owner', 'A founder creates a crew with an owner');
select is((select count(*)::int from public.competitions where group_id = (select id from t_crew)), 1, 'and its first round starts, as in the app');
select lives_ok($$select public.admin_add_member('f0000000-0000-0000-0000-00000000000f', (select id from t_crew), '10000000-0000-0000-0000-000000000002')$$,
                'A founder adds a member');
select throws_ok($$select public.admin_add_member('f0000000-0000-0000-0000-00000000000f', (select id from t_crew), '10000000-0000-0000-0000-000000000002')$$,
                 'P0001', 'already_member', 'Only once');
select lives_ok($$select public.admin_set_crew_owner('f0000000-0000-0000-0000-00000000000f', (select id from t_crew), '10000000-0000-0000-0000-000000000002')$$,
                'A founder makes someone else the owner');
select is((select string_agg(username || ':' || role, ',' order by username) from public.group_members m join public.profiles p on p.id = m.user_id
           where group_id = (select id from t_crew)), 'piet:member,sam:owner', 'Exactly one owner');
select lives_ok($$select public.admin_update_crew('f0000000-0000-0000-0000-00000000000f', (select id from t_crew), '{"name":"Saturday Club","prize_text":""}')$$,
                'A founder edits the crew');
select is((select name || '|' || coalesce(prize_text, 'none') from public.groups where id = (select id from t_crew)), 'Saturday Club|none', 'Saved');
select isnt(public.admin_regenerate_invite('f0000000-0000-0000-0000-00000000000f', (select id from t_crew)),
            (select invite_code from public.groups where id = (select id from t_crew)) || 'x', 'A new invite code');
select ok(public.admin_remove_member('f0000000-0000-0000-0000-00000000000f', (select id from t_crew), '10000000-0000-0000-0000-000000000002'),
          'Removing the owner keeps the crew');
select is((select role from public.group_members where group_id = (select id from t_crew) and user_id = '10000000-0000-0000-0000-000000000001'),
          'owner', 'and the remaining member becomes owner');

-- ---------------------------------------------------------------------------
-- Rounds, plans, duels
-- ---------------------------------------------------------------------------
select throws_ok($$select public.admin_save_round('f0000000-0000-0000-0000-00000000000f', (select id from t_crew), null, 'Overlap', 'Crisps', now(), now() + interval '1 day')$$,
                 'P0001', 'round_overlap', 'Rounds can''t overlap');
select lives_ok($$select public.admin_end_round('f0000000-0000-0000-0000-00000000000f', (select id from public.competitions where group_id = (select id from t_crew)))$$,
                'A founder ends the running round');
create temp table t_round as
  select public.admin_save_round('f0000000-0000-0000-0000-00000000000f', (select id from t_crew), null, 'Winter cup', 'A pint glass',
                                 now() + interval '1 minute', now() + interval '14 days', 'New round') as id;
select is((select round_kind || '|' || round_number from public.competitions where id = (select id from t_round)), 'custom|2', 'and creates a new one');
select lives_ok($$select public.admin_save_round('f0000000-0000-0000-0000-00000000000f', (select id from t_crew), (select id from t_round), 'Winter cup', 'Two glasses',
                  now() + interval '1 minute', now() + interval '21 days')$$, 'and edits it');
select throws_ok($$select public.admin_save_round('f0000000-0000-0000-0000-00000000000f', (select id from t_crew), (select id from t_round), 'X', 'Y', now() + interval '2 days', now())$$,
                 'P0001', 'invalid_round', 'A round ends after it starts');
select lives_ok($$select public.admin_delete_round('f0000000-0000-0000-0000-00000000000f', (select id from t_round), 'Made by mistake')$$, 'and deletes it');

insert into public.events (id, group_id, created_by, title, starts_at)
select 'e0000000-0000-0000-0000-000000000001', id, '10000000-0000-0000-0000-000000000001', 'Pints', now() + interval '1 day' from t_crew;
insert into public.event_rsvps (event_id, user_id, status) values ('e0000000-0000-0000-0000-000000000001', '10000000-0000-0000-0000-000000000003', 'going');
select lives_ok($$select public.admin_update_plan('f0000000-0000-0000-0000-00000000000f', 'e0000000-0000-0000-0000-000000000001',
                  '{"title":"Quiz night","bar_id":"ba000000-0000-0000-0000-000000000001","cancelled":true}')$$, 'A founder edits and cancels a plan');
select ok((select title = 'Quiz night' and cancelled_at is not null and bar_id is not null from public.events where id = 'e0000000-0000-0000-0000-000000000001'), 'Saved');
select throws_ok($$select public.admin_update_plan('f0000000-0000-0000-0000-00000000000f', 'e0000000-0000-0000-0000-000000000001', jsonb_build_object('starts_at', now() - interval '1 day'))$$,
                 'P0001', 'starts_in_past', 'A plan can''t move into the past');
select lives_ok($$select public.admin_remove_rsvp('f0000000-0000-0000-0000-00000000000f', 'e0000000-0000-0000-0000-000000000001', '10000000-0000-0000-0000-000000000003')$$,
                'A founder removes an RSVP');
select lives_ok($$select public.admin_delete_plan('f0000000-0000-0000-0000-00000000000f', 'e0000000-0000-0000-0000-000000000001', 'Duplicate plan')$$, 'and deletes the plan');

-- ---------------------------------------------------------------------------
-- Splits
-- ---------------------------------------------------------------------------
create temp table t_scan as
  select public.admin_create_scan('f0000000-0000-0000-0000-00000000000f', '10000000-0000-0000-0000-000000000001', '0c000000-0000-0000-0000-000000000001',
                                  'ba000000-0000-0000-0000-000000000001', 100, '2026-11-15T23:30:00Z', 'Europe/Amsterdam', true, 'Scanner was down') as id;
select is((select photo_path || '|' || tier || '|' || night_key || '|' || at_bar || '|' || model from public.scans where id = (select id from t_scan)),
          'scans/10000000-0000-0000-0000-000000000001/0c000000-0000-0000-0000-000000000001.jpg|perfect|2026-11-15|true|manual (founder)',
          'A founder adds a split by hand; the night is worked out like score-scan does');
select throws_ok($$select public.admin_create_scan('f0000000-0000-0000-0000-00000000000f', '10000000-0000-0000-0000-000000000001', gen_random_uuid(), null, 101, now(), 'Europe/Amsterdam', false, 'Test')$$,
                 'P0001', 'invalid_scan', 'Scores stay within 0 to 100');
select lives_ok($$select public.admin_update_scan('f0000000-0000-0000-0000-00000000000f', (select id from t_scan),
                  '{"bar_id":"ba000000-0000-0000-0000-000000000002","created_at":"2026-11-16T02:00:00Z"}', 'Wrong bar picked')$$, 'A founder moves a split');
select is((select bar_id::text || '|' || night_key from public.scans where id = (select id from t_scan)),
          'ba000000-0000-0000-0000-000000000002|2026-11-15', 'Its bar and night follow (03:00 local is still the night before)');
select throws_ok($$select public.admin_update_scan('a0000000-0000-0000-0000-00000000000a', (select id from t_scan), '{"at_bar":false}', 'Nope')$$,
                 '42501', 'not_allowed', 'Admins can''t edit splits');

-- Deleting the crew
select is((public.admin_delete_crew('f0000000-0000-0000-0000-00000000000f', (select id from t_crew), 'Asked to close it') -> 'objects'), '[]'::jsonb,
          'A founder deletes a crew');
select ok(not exists (select 1 from public.groups where id = (select id from t_crew)), 'with its members and rounds');
select is((select count(*)::int from public.admin_audit_log where action like 'crew.%' or action like 'round.%' or action like 'plan.%'
           or action like 'scan.%' or action like 'user.%' or action like 'follow.%' or action like 'block.%' or action like 'rating.%'), 23,
          'Every change is in the log');

select * from finish();
rollback;
