-- Groups: create, join by code (idempotent, member limit), owner-only actions,
-- ownership transfer and deleting empty groups.
begin;
create extension if not exists pgtap with schema extensions;
select plan(22);

-- Fixtures: Alice, Bob, Xavier (solo), Zoe (late joiner) and 18 fillers.
insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-00000000000a', 'alice@test.local'),
  ('b0000000-0000-0000-0000-00000000000b', 'bob@test.local'),
  ('e0000000-0000-0000-0000-00000000000e', 'xavier@test.local'),
  ('f0000000-0000-0000-0000-00000000000f', 'zoe@test.local');
insert into auth.users (id, email)
select ('10000000-0000-0000-0000-' || lpad(i::text, 12, '0'))::uuid, 'filler' || i || '@test.local'
from generate_series(1, 18) as i;

insert into public.profiles (id, username, display_name, avatar_color) values
  ('a0000000-0000-0000-0000-00000000000a', 'alice',  'Alice',  '#B5654A'),
  ('b0000000-0000-0000-0000-00000000000b', 'bob',    'Bob',    '#C9A24B'),
  ('e0000000-0000-0000-0000-00000000000e', 'xavier', 'Xavier', '#7FA06A'),
  ('f0000000-0000-0000-0000-00000000000f', 'zoe',    'Zoe',    '#5F8A8B');
insert into public.profiles (id, username, display_name, avatar_color)
select ('10000000-0000-0000-0000-' || lpad(i::text, 12, '0'))::uuid, 'filler_' || i, 'Filler ' || i, '#8C7B6B'
from generate_series(1, 18) as i;

-- ---------------------------------------------------------------------------
-- Alice creates a crew
-- ---------------------------------------------------------------------------
set local role authenticated;
set local request.jwt.claims to '{"sub":"a0000000-0000-0000-0000-00000000000a","role":"authenticated"}';

select lives_ok($$select public.create_group('Crew', '🍺')$$, 'Alice creates a crew');

reset role;
select set_config('test.group_id', id::text, true), set_config('test.code', invite_code, true)
from public.groups where name = 'Crew';

select is(
  (select role from public.group_members
   where group_id = current_setting('test.group_id')::uuid and user_id = 'a0000000-0000-0000-0000-00000000000a'),
  'owner', 'The creator is the owner'
);
select matches(current_setting('test.code'), '^[ABCDEFGHJKMNPQRSTUVWXYZ23456789]{6}$', 'Invite code uses the allowed alphabet');

-- ---------------------------------------------------------------------------
-- Bob joins
-- ---------------------------------------------------------------------------
set local role authenticated;
set local request.jwt.claims to '{"sub":"b0000000-0000-0000-0000-00000000000b","role":"authenticated"}';

select results_eq(
  $$select name, member_count, is_member from public.group_preview_by_code(' ' || lower(current_setting('test.code')))$$,
  $$values ('Crew'::text, 1, false)$$,
  'Preview by code works before joining (case and whitespace insensitive)'
);
select is(
  (select name from public.join_group_by_code(lower(current_setting('test.code')))),
  'Crew', 'Bob joins with a lowercase code'
);
select lives_ok(
  $$select public.join_group_by_code(current_setting('test.code'))$$,
  'Joining again is fine (idempotent)'
);
select is(
  (select count(*)::int from public.group_members where group_id = current_setting('test.group_id')::uuid),
  2, 'Joining twice did not add a second membership'
);
select throws_ok(
  $$select public.join_group_by_code('IIIIII')$$,
  'P0001', 'invalid_invite_code', 'An unknown code is rejected'
);

-- ---------------------------------------------------------------------------
-- Fill the crew to the limit (20)
-- ---------------------------------------------------------------------------
reset role;
insert into public.group_members (group_id, user_id, joined_at)
select current_setting('test.group_id')::uuid,
       ('10000000-0000-0000-0000-' || lpad(i::text, 12, '0'))::uuid,
       now() + make_interval(mins => i)
from generate_series(1, 18) as i;

set local role authenticated;
set local request.jwt.claims to '{"sub":"f0000000-0000-0000-0000-00000000000f","role":"authenticated"}';
select throws_ok(
  $$select public.join_group_by_code(current_setting('test.code'))$$,
  'P0001', 'group_full', 'Zoe cannot join a full crew'
);

set local request.jwt.claims to '{"sub":"b0000000-0000-0000-0000-00000000000b","role":"authenticated"}';
select lives_ok(
  $$select public.join_group_by_code(current_setting('test.code'))$$,
  'An existing member can still "join" a full crew (idempotent)'
);
select throws_ok(
  $$select public.remove_member(current_setting('test.group_id')::uuid, '10000000-0000-0000-0000-000000000001')$$,
  '42501', 'not_group_owner', 'A member cannot remove others'
);
select throws_ok(
  $$select public.regenerate_invite_code(current_setting('test.group_id')::uuid)$$,
  '42501', 'not_group_owner', 'A member cannot regenerate the code'
);

-- ---------------------------------------------------------------------------
-- Alice (owner) manages the crew, then leaves
-- ---------------------------------------------------------------------------
set local request.jwt.claims to '{"sub":"a0000000-0000-0000-0000-00000000000a","role":"authenticated"}';
select lives_ok(
  $$select public.remove_member(current_setting('test.group_id')::uuid, '10000000-0000-0000-0000-000000000001')$$,
  'The owner can remove a member'
);
select is(
  (select count(*)::int from public.group_members where group_id = current_setting('test.group_id')::uuid),
  19, 'The removed member is gone'
);
select isnt(
  public.regenerate_invite_code(current_setting('test.group_id')::uuid),
  current_setting('test.code'),
  'The owner can regenerate the invite code'
);
select lives_ok($$select public.leave_group(current_setting('test.group_id')::uuid)$$, 'The owner can leave');

reset role;
select is(
  (select user_id from public.group_members
   where group_id = current_setting('test.group_id')::uuid and role = 'owner'),
  'b0000000-0000-0000-0000-00000000000b'::uuid,
  'Ownership passes to the longest-standing member'
);

-- Deleting Bob's account (cascade) passes ownership on again.
delete from auth.users where id = 'b0000000-0000-0000-0000-00000000000b';
select is(
  (select user_id from public.group_members
   where group_id = current_setting('test.group_id')::uuid and role = 'owner'),
  '10000000-0000-0000-0000-000000000002'::uuid,
  'Ownership passes on when the owner''s account is deleted'
);

-- ---------------------------------------------------------------------------
-- Xavier creates a solo crew and leaves it: the crew is deleted
-- ---------------------------------------------------------------------------
set local role authenticated;
set local request.jwt.claims to '{"sub":"e0000000-0000-0000-0000-00000000000e","role":"authenticated"}';
select set_config('test.solo_id', (public.create_group('Solo', '🍻')).id::text, true);

select throws_ok(
  $$select public.remove_member(current_setting('test.solo_id')::uuid, 'e0000000-0000-0000-0000-00000000000e')$$,
  'P0001', 'cannot_remove_self', 'The owner cannot remove themselves (they leave instead)'
);
select lives_ok($$select public.leave_group(current_setting('test.solo_id')::uuid)$$, 'The last member can leave');
select throws_ok(
  $$select public.leave_group(current_setting('test.solo_id')::uuid)$$,
  '42501', 'not_a_member', 'Leaving twice is rejected'
);

reset role;
select is_empty(
  $$select 1 from public.groups where id = current_setting('test.solo_id')::uuid$$,
  'An empty crew is deleted'
);

select * from finish();
rollback;
