-- Feedback round 2: profile and crew photos, split counts on the standings, all-time stats and "Your bars".
begin;
create extension if not exists pgtap with schema extensions;
select plan(16);

insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-00000000000a', 'alice@test.local'),
  ('b0000000-0000-0000-0000-00000000000b', 'bob@test.local'),
  ('c0000000-0000-0000-0000-00000000000c', 'carol@test.local');
insert into public.profiles (id, username, display_name, avatar_color) values
  ('a0000000-0000-0000-0000-00000000000a', 'alice', 'Alice', '#B5654A'),
  ('b0000000-0000-0000-0000-00000000000b', 'bob',   'Bob',   '#C9A24B'),
  ('c0000000-0000-0000-0000-00000000000c', 'carol', 'Carol', '#7FA06A');

-- Alice owns a crew with Bob; Carol is a stranger.
insert into public.groups (id, name, emoji, invite_code) values
  ('d1000000-0000-0000-0000-000000000001', 'Crew AB', '🍺', 'AAAAAA');
insert into public.group_members (group_id, user_id, role) values
  ('d1000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'owner'),
  ('d1000000-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-00000000000b', 'member');
insert into public.competitions (id, group_id, title, starts_at, ends_at, top_n, min_nights) values
  ('c0000000-0000-0000-0000-000000000001', 'd1000000-0000-0000-0000-000000000001', 'Round 1',
   now() - interval '10 days', now() + interval '10 days', 5, 1);

insert into public.bars (id, name, lat, lng) values
  ('ba000000-0000-0000-0000-00000000000a', 'Bar X', 52.37, 4.89),
  ('ba000000-0000-0000-0000-00000000000b', 'Bar Y', 52.38, 4.89);

-- Alice: three splits at X (two on one night), one at Y, one not at a bar, one from before the round.
insert into public.scans (client_scan_id, user_id, bar_id, photo_path, at_bar, timezone, night_key,
                          status, mode, direction, tier, score, created_at)
select gen_random_uuid(), 'a0000000-0000-0000-0000-00000000000a', v.bar::uuid, 'x.jpg', v.at_bar, 'Europe/Amsterdam',
       current_date - v.days_ago, 'scored', 'branded', 'on', 'good', v.score, now() - make_interval(days => v.days_ago)
from (values
  ('ba000000-0000-0000-0000-00000000000a', true, 60, 3),
  ('ba000000-0000-0000-0000-00000000000a', true, 80, 3),
  ('ba000000-0000-0000-0000-00000000000a', true, 70, 2),
  ('ba000000-0000-0000-0000-00000000000b', true, 90, 1),
  (null, false, 40, 1),
  ('ba000000-0000-0000-0000-00000000000b', true, 20, 30)
) as v(bar, at_bar, score, days_ago);

-- Rounds count splits made after joining (23 Nov 2026): these fixtures date splits back, so date the memberships back too.
update public.group_members set joined_at = now() - interval '400 days';
set local role authenticated;
set local request.jwt.claims to '{"sub":"a0000000-0000-0000-0000-00000000000a","role":"authenticated"}';

-- Standings
select is(
  (select split_count from public.competition_standings('c0000000-0000-0000-0000-000000000001')
   where user_id = 'a0000000-0000-0000-0000-00000000000a'),
  5, 'Split count: every scored split in the round, at a bar or not, not the one from before'
);
select is(
  (select split_count from public.competition_standings('c0000000-0000-0000-0000-000000000001')
   where user_id = 'b0000000-0000-0000-0000-00000000000b'),
  0, 'A member without splits counts 0'
);

-- Profile stats
select is(
  (select all_time_average from public.profile_stats('a0000000-0000-0000-0000-00000000000a')),
  60::double precision, 'All-time average over every scored split'
);
select is(
  (select bar_count from public.profile_stats('a0000000-0000-0000-0000-00000000000a')),
  2, 'Bars: distinct bars with a split at the bar'
);
select is(
  (select count(*)::int from public.profile_split_history('a0000000-0000-0000-0000-00000000000a')),
  6, 'History lists every scored split'
);
select is(
  (select score from public.profile_split_history('a0000000-0000-0000-0000-00000000000a') limit 1),
  20, 'History runs oldest first'
);
select results_eq(
  $$select name, split_count, best_score, holds_crown from public.profile_bars('a0000000-0000-0000-0000-00000000000a')$$,
  $$values ('Bar Y'::text, 2, 90, true), ('Bar X'::text, 3, 80, true)$$,
  'Your bars: best first, with the crowns you hold'
);

-- Profile photo
select lives_ok(
  $$insert into storage.objects (bucket_id, name) values ('avatars', 'a0000000-0000-0000-0000-00000000000a/f0000000-0000-0000-0000-000000000001.jpg')$$,
  'Alice can upload a profile photo into her own folder'
);
select throws_ok(
  $$insert into storage.objects (bucket_id, name) values ('avatars', 'b0000000-0000-0000-0000-00000000000b/f0000000-0000-0000-0000-000000000002.jpg')$$,
  '42501', null, 'Alice cannot upload into Bob''s folder'
);
select lives_ok(
  $$update public.profiles set avatar_path = 'a0000000-0000-0000-0000-00000000000a/f0000000-0000-0000-0000-000000000001.jpg'
    where id = 'a0000000-0000-0000-0000-00000000000a'$$,
  'Alice can set her own photo'
);
select throws_ok(
  $$update public.profiles set avatar_path = 'b0000000-0000-0000-0000-00000000000b/f0000000-0000-0000-0000-000000000002.jpg'
    where id = 'a0000000-0000-0000-0000-00000000000a'$$,
  '23514', null, 'A profile photo must be in your own folder'
);

-- Crew photo
select lives_ok(
  $$insert into storage.objects (bucket_id, name) values ('crew-photos', 'd1000000-0000-0000-0000-000000000001/f0000000-0000-0000-0000-000000000003.jpg')$$,
  'The owner can upload a crew photo'
);
select lives_ok(
  $$select public.set_crew_photo('d1000000-0000-0000-0000-000000000001', 'd1000000-0000-0000-0000-000000000001/f0000000-0000-0000-0000-000000000003.jpg')$$,
  'The owner can set it'
);
select throws_ok(
  $$select public.set_crew_photo('d1000000-0000-0000-0000-000000000001', 'd1000000-0000-0000-0000-000000000001/f0000000-0000-0000-0000-000000000009.jpg')$$,
  '22023', 'photo_missing', 'Only an uploaded photo can be set'
);

set local request.jwt.claims to '{"sub":"b0000000-0000-0000-0000-00000000000b","role":"authenticated"}';
select throws_ok(
  $$insert into storage.objects (bucket_id, name) values ('crew-photos', 'd1000000-0000-0000-0000-000000000001/f0000000-0000-0000-0000-000000000004.jpg')$$,
  '42501', null, 'A member cannot upload a crew photo'
);
select throws_ok(
  $$select public.set_crew_photo('d1000000-0000-0000-0000-000000000001', null)$$,
  '42501', 'not_owner', 'A member cannot change the crew photo'
);

select * from finish();
rollback;
