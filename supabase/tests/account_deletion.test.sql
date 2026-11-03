-- Account deletion: deleting the auth user removes the profile and everything that cascades from it,
-- passes crew ownership on, and removes the user's upcoming plans but keeps past ones, and keeps the crew's rounds.
begin;
create extension if not exists pgtap with schema extensions;
select plan(10);

insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-00000000000a', 'alice@test.local'),
  ('b0000000-0000-0000-0000-00000000000b', 'bob@test.local'),
  ('c0000000-0000-0000-0000-00000000000c', 'carol@test.local');

insert into public.profiles (id, username, display_name, avatar_color) values
  ('a0000000-0000-0000-0000-00000000000a', 'alice', 'Alice', '#B5654A'),
  ('b0000000-0000-0000-0000-00000000000b', 'bob',   'Bob',   '#C9A24B'),
  ('c0000000-0000-0000-0000-00000000000c', 'carol', 'Carol', '#7FA06A');

-- Alice owns a crew with Bob (joined first) and Carol; she also has a crew of her own.
insert into public.groups (id, name, emoji, invite_code) values
  ('d1000000-0000-0000-0000-000000000001', 'Crew ABC', '🍺', 'AAAAAA'),
  ('d2000000-0000-0000-0000-000000000002', 'Solo', '🍺', 'BBBBBB');
insert into public.group_members (group_id, user_id, role, joined_at) values
  ('d1000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'owner',  now() - interval '3 days'),
  ('d1000000-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-00000000000b', 'member', now() - interval '2 days'),
  ('d1000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-00000000000c', 'member', now() - interval '1 day'),
  ('d2000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-00000000000a', 'owner',  now());

-- Inserted as the table owner, so the start-time checks on events don't apply to the past rows.
alter table public.events disable trigger events_check_starts_at;
insert into public.events (id, group_id, created_by, location_text, starts_at) values
  ('e1000000-0000-0000-0000-000000000001', 'd1000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'Upcoming', now() + interval '1 day'),
  ('e2000000-0000-0000-0000-000000000002', 'd1000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'Past', now() - interval '2 days'),
  ('e3000000-0000-0000-0000-000000000003', 'd1000000-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-00000000000b', 'Bob''s', now() + interval '2 days');
alter table public.events enable trigger events_check_starts_at;

insert into public.competitions (id, group_id, created_by, title, prize_text, starts_at, ends_at) values
  ('f1000000-0000-0000-0000-000000000001', 'd1000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a',
   'Old', 'Pride', now() - interval '20 days', now() - interval '10 days'),
  ('f2000000-0000-0000-0000-000000000002', 'd1000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a',
   'Running', 'Pride', now() - interval '1 day', now() + interval '5 days');

insert into public.bars (id, name, lat, lng) values
  ('b1000000-0000-0000-0000-000000000001', 'The Tara', 52.37, 4.89);
insert into public.bar_ratings (bar_id, user_id, rating) values
  ('b1000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 9),
  ('b1000000-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-00000000000b', 7);

insert into public.scans (client_scan_id, user_id, photo_path, timezone, night_key, status, reject_reason) values
  (gen_random_uuid(), 'a0000000-0000-0000-0000-00000000000a', 'scans/a/x.jpg', 'Europe/Amsterdam', current_date, 'rejected', 'not_a_stout');

-- What the delete-account function does after removing the photos.
select lives_ok(
  $$delete from auth.users where id = 'a0000000-0000-0000-0000-00000000000a'$$,
  'Deleting the auth user works'
);

select is((select count(*)::int from public.profiles where id = 'a0000000-0000-0000-0000-00000000000a'), 0, 'The profile is gone');
select is((select count(*)::int from public.scans where user_id = 'a0000000-0000-0000-0000-00000000000a'), 0, 'The scans are gone');
select is(
  (select user_id from public.group_members where group_id = 'd1000000-0000-0000-0000-000000000001' and role = 'owner'),
  'b0000000-0000-0000-0000-00000000000b'::uuid,
  'The longest-standing member becomes the owner'
);
select is((select count(*)::int from public.groups where id = 'd2000000-0000-0000-0000-000000000002'), 0, 'A crew left empty is deleted');
select is(
  (select array_agg(location_text order by location_text) from public.events where group_id = 'd1000000-0000-0000-0000-000000000001'),
  array['Bob''s', 'Past'],
  'Their upcoming plan is gone; their past plan and other members'' plans stay'
);
select is(
  (select created_by from public.events where id = 'e2000000-0000-0000-0000-000000000002'),
  null::uuid,
  'The past plan no longer names a creator'
);
select is(
  (select array_agg(title order by title) from public.competitions where group_id = 'd1000000-0000-0000-0000-000000000001'),
  array['Old', 'Running'],
  'Rounds belong to the crew: the running and the past one both stay'
);
select is((select count(*)::int from public.bar_ratings where user_id = 'a0000000-0000-0000-0000-00000000000a'), 0, 'Their ratings are gone');
select is(
  (select rating_count from public.bars where id = 'b1000000-0000-0000-0000-000000000001'),
  1,
  'The bar''s rating aggregate is updated'
);

select * from finish();
rollback;
