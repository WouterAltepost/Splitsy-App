-- RLS: crews can't see each other's scans or groups, nobody writes scans
-- directly, storage folders are private to the owner and their crew.
begin;
create extension if not exists pgtap with schema extensions;
select plan(19);

-- Fixtures (as postgres). Alice and Bob share a crew, Carol is in another one.
insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-00000000000a', 'alice@test.local'),
  ('b0000000-0000-0000-0000-00000000000b', 'bob@test.local'),
  ('c0000000-0000-0000-0000-00000000000c', 'carol@test.local');

insert into public.profiles (id, username, display_name, avatar_color) values
  ('a0000000-0000-0000-0000-00000000000a', 'alice', 'Alice', '#B5654A'),
  ('b0000000-0000-0000-0000-00000000000b', 'bob',   'Bob',   '#C9A24B'),
  ('c0000000-0000-0000-0000-00000000000c', 'carol', 'Carol', '#7FA06A');

insert into public.groups (id, name, emoji, invite_code, created_by) values
  ('d1000000-0000-0000-0000-000000000001', 'Crew AB', '🍺', 'AAAAAA', 'a0000000-0000-0000-0000-00000000000a'),
  ('d2000000-0000-0000-0000-000000000002', 'Crew C',  '🍻', 'CCCCCC', 'c0000000-0000-0000-0000-00000000000c');

insert into public.group_members (group_id, user_id, role) values
  ('d1000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'owner'),
  ('d1000000-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-00000000000b', 'member'),
  ('d2000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-00000000000c', 'owner');

insert into public.scans (client_scan_id, user_id, photo_path, timezone, night_key, status)
select gen_random_uuid(), u, u::text || '/scan.jpg', 'Europe/Amsterdam', '2026-10-20', 'failed'
from unnest(array[
  'a0000000-0000-0000-0000-00000000000a',
  'b0000000-0000-0000-0000-00000000000b',
  'c0000000-0000-0000-0000-00000000000c'
]::uuid[]) as u;

-- ---------------------------------------------------------------------------
-- Carol (other crew)
-- ---------------------------------------------------------------------------
set local role authenticated;
set local request.jwt.claims to '{"sub":"c0000000-0000-0000-0000-00000000000c","role":"authenticated"}';

select is((select count(*)::int from public.scans), 1, 'Carol sees only her own scan');
select is_empty(
  $$select 1 from public.scans where user_id = 'a0000000-0000-0000-0000-00000000000a'$$,
  'Carol cannot read scans of another crew'
);
select is_empty(
  $$select 1 from public.groups where id = 'd1000000-0000-0000-0000-000000000001'$$,
  'Carol cannot read a group she is not in'
);
select is_empty(
  $$select 1 from public.group_members where group_id = 'd1000000-0000-0000-0000-000000000001'$$,
  'Carol cannot read the members of a group she is not in'
);
select throws_ok(
  $$insert into public.scans (client_scan_id, user_id, photo_path, timezone, night_key, status, score, mode, direction, tier)
    values (gen_random_uuid(), 'c0000000-0000-0000-0000-00000000000c', 'c/x.jpg', 'UTC', '2026-10-20', 'scored', 100, 'branded', 'on', 'perfect')$$,
  '42501', null, 'Carol cannot insert a scan'
);
select throws_ok(
  $$update public.scans set score = 100 where user_id = 'c0000000-0000-0000-0000-00000000000c'$$,
  '42501', null, 'Carol cannot update her own scan'
);
select throws_ok(
  $$delete from public.scans where user_id = 'c0000000-0000-0000-0000-00000000000c'$$,
  '42501', null, 'Carol cannot delete scans'
);
select throws_ok(
  $$insert into public.bars (name, lat, lng) values ('Sneaky', 52.0, 4.0)$$,
  '42501', null, 'Bars cannot be inserted directly'
);
select throws_ok(
  $$insert into public.group_members (group_id, user_id) values ('d1000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-00000000000c')$$,
  '42501', null, 'Carol cannot add herself to a group directly'
);
select throws_ok(
  $$select * from public.profile_stats('a0000000-0000-0000-0000-00000000000a')$$,
  '42501', 'not_allowed', 'Carol cannot read stats of someone outside her crews'
);
-- ---------------------------------------------------------------------------
-- Alice
-- ---------------------------------------------------------------------------
set local request.jwt.claims to '{"sub":"a0000000-0000-0000-0000-00000000000a","role":"authenticated"}';

select is((select count(*)::int from public.scans), 2, 'Alice sees her own scan and her crew mate''s');
select lives_ok(
  $$select * from public.profile_stats('b0000000-0000-0000-0000-00000000000b')$$,
  'Alice can read stats of a crew mate'
);
select lives_ok(
  $$insert into storage.objects (bucket_id, name) values ('scans', 'a0000000-0000-0000-0000-00000000000a/scan.jpg')$$,
  'Alice can upload into her own folder'
);
select throws_ok(
  $$insert into storage.objects (bucket_id, name) values ('scans', 'b0000000-0000-0000-0000-00000000000b/evil.jpg')$$,
  '42501', null, 'Alice cannot upload into someone else''s folder'
);

-- Should silently affect no rows (RLS), checked below as postgres.
update public.profiles set display_name = 'Hacked' where id = 'b0000000-0000-0000-0000-00000000000b';

-- ---------------------------------------------------------------------------
-- Bob (crew mate) and Carol (outsider) look at Alice's photo
-- ---------------------------------------------------------------------------
set local request.jwt.claims to '{"sub":"b0000000-0000-0000-0000-00000000000b","role":"authenticated"}';
select isnt_empty(
  $$select 1 from storage.objects where name = 'a0000000-0000-0000-0000-00000000000a/scan.jpg'$$,
  'Bob can see a crew mate''s photo'
);

set local request.jwt.claims to '{"sub":"c0000000-0000-0000-0000-00000000000c","role":"authenticated"}';
select is_empty(
  $$select 1 from storage.objects where name = 'a0000000-0000-0000-0000-00000000000a/scan.jpg'$$,
  'Carol cannot see a photo from another crew'
);

-- ---------------------------------------------------------------------------
-- Anonymous
-- ---------------------------------------------------------------------------
reset role;
set local role anon;
select throws_ok($$select * from public.profiles$$, '42501', null, 'anon cannot read profiles');
select throws_ok($$select * from public.bars_in_bounds(0, 0, 1, 1)$$, '42501', null, 'anon cannot call RPCs');

reset role;
select is(
  (select display_name from public.profiles where id = 'b0000000-0000-0000-0000-00000000000b'),
  'Bob',
  'Alice could not rename Bob'
);

select * from finish();
rollback;
