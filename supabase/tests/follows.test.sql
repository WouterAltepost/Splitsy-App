-- Feedback round 5: following with requests, who sees whose splits, search, blocking and reporting people.
begin;
create extension if not exists pgtap with schema extensions;
select plan(27);

insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-00000000000a', 'alice@test.local'),
  ('b0000000-0000-0000-0000-00000000000b', 'bob@test.local'),
  ('c0000000-0000-0000-0000-00000000000c', 'cara@test.local');

insert into public.profiles (id, username, display_name, avatar_color) values
  ('a0000000-0000-0000-0000-00000000000a', 'alice', 'Alice', '#B5654A'),
  ('b0000000-0000-0000-0000-00000000000b', 'bob_b', 'Bob',   '#C9A24B'),
  ('c0000000-0000-0000-0000-00000000000c', 'cara',  'Cara',  '#C9A24B');

-- Bob has one scored split; nobody shares a crew.
insert into public.scans (client_scan_id, user_id, photo_path, timezone, night_key, status, score, mode, direction, tier)
values (gen_random_uuid(), 'b0000000-0000-0000-0000-00000000000b', 'b0000000-0000-0000-0000-00000000000b/x.jpg',
        'Europe/Amsterdam', current_date, 'scored', 88, 'branded', 'on', 'excellent');

set local role authenticated;
set local request.jwt.claims to '{"sub":"a0000000-0000-0000-0000-00000000000a","role":"authenticated"}';

-- Search
select results_eq(
  $$select username, follow_status from public.search_profiles('bo')$$,
  $$values ('bob_b'::text, 'none'::text)$$,
  'Search finds people by username prefix'
);
select is((select count(*)::int from public.search_profiles('b')), 0, 'Search needs two characters');
select is((select count(*)::int from public.search_profiles('a_')), 0, 'An underscore is matched literally, not as a wildcard');
select results_eq($$select username from public.search_profiles('car')$$, $$values ('cara'::text)$$, 'Search by name too');
select is((select count(*)::int from public.search_profiles('alice')), 0, 'Search leaves you out');

-- Before following: Bob's splits are hidden from Alice
select is((select count(*)::int from public.scans where user_id = 'b0000000-0000-0000-0000-00000000000b'), 0,
          'A stranger''s scans are hidden');
select throws_ok($$select * from public.profile_stats('b0000000-0000-0000-0000-00000000000b')$$, '42501', 'not_allowed',
                 'A stranger''s stats are hidden');

-- Request
select is(public.follow_user('b0000000-0000-0000-0000-00000000000b'), 'pending', 'Following asks first');
select is(public.follow_user('b0000000-0000-0000-0000-00000000000b'), 'pending', 'Asking twice changes nothing');
select throws_ok($$select public.follow_user('a0000000-0000-0000-0000-00000000000a')$$, '22023', 'cannot_follow_self',
                 'You can''t follow yourself');
select is((select count(*)::int from public.scans where user_id = 'b0000000-0000-0000-0000-00000000000b'), 0,
          'A pending request shows nothing yet');
select results_eq(
  $$select follow_status, follows_me, can_view from public.social_profile('b0000000-0000-0000-0000-00000000000b')$$,
  $$values ('pending'::text, 'none'::text, false)$$,
  'Alice sees her request as pending'
);

-- Bob accepts
set local request.jwt.claims to '{"sub":"b0000000-0000-0000-0000-00000000000b","role":"authenticated"}';
select results_eq($$select username from public.follow_requests()$$, $$values ('alice'::text)$$, 'Bob sees the request');
select is((select pending_requests from public.social_profile('b0000000-0000-0000-0000-00000000000b')), 1,
          'Bob''s own page counts it');
select lives_ok($$select public.respond_follow_request('a0000000-0000-0000-0000-00000000000a', true)$$, 'Bob accepts');
select throws_ok($$select public.respond_follow_request('a0000000-0000-0000-0000-00000000000a', true)$$, 'P0002', 'not_found',
                 'There''s nothing left to accept');

set local request.jwt.claims to '{"sub":"a0000000-0000-0000-0000-00000000000a","role":"authenticated"}';
select is((select count(*)::int from public.scans where user_id = 'b0000000-0000-0000-0000-00000000000b'), 1,
          'An accepted follower sees the scans');
select is((select best_score from public.profile_stats('b0000000-0000-0000-0000-00000000000b')), 88,
          'and the stats');
select results_eq(
  $$select followers_count, following_count, follow_status, can_view from public.social_profile('b0000000-0000-0000-0000-00000000000b')$$,
  $$values (1, 0, 'accepted'::text, true)$$,
  'Counts include the accepted follow'
);
select results_eq(
  $$select username, follow_status from public.follow_list('b0000000-0000-0000-0000-00000000000b', 'followers')$$,
  $$values ('alice'::text, 'self'::text)$$,
  'Bob''s followers list'
);

-- Cara can't read Bob's lists
set local request.jwt.claims to '{"sub":"c0000000-0000-0000-0000-00000000000c","role":"authenticated"}';
select throws_ok($$select * from public.follow_list('b0000000-0000-0000-0000-00000000000b', 'followers')$$, '42501', 'not_allowed',
                 'Lists are for people who can see the profile');
select throws_ok($$insert into public.follows (follower_id, followee_id, status) values
  ('c0000000-0000-0000-0000-00000000000c', 'b0000000-0000-0000-0000-00000000000b', 'accepted')$$, '42501', null,
  'No direct writes to follows');

-- Blocking
set local request.jwt.claims to '{"sub":"b0000000-0000-0000-0000-00000000000b","role":"authenticated"}';
select lives_ok($$select public.block_user('a0000000-0000-0000-0000-00000000000a')$$, 'Bob blocks Alice');
set local request.jwt.claims to '{"sub":"a0000000-0000-0000-0000-00000000000a","role":"authenticated"}';
select is((select count(*)::int from public.scans where user_id = 'b0000000-0000-0000-0000-00000000000b'), 0,
          'Blocking ends the follow');
select is((select count(*)::int from public.search_profiles('bob')), 0, 'A blocker is gone from search');
select throws_ok($$select public.follow_user('b0000000-0000-0000-0000-00000000000b')$$, 'P0002', 'not_found',
                 'and can''t be followed');

-- Reporting
select lives_ok($$select public.report_user('c0000000-0000-0000-0000-00000000000c', 'spam', 'Ads in the name')$$,
                'People can be reported');

select * from finish();
rollback;
