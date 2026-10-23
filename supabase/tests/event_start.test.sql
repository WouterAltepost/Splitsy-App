-- Events can't start in the past; moving an old event isn't allowed either,
-- but cancelling one still works.
begin;
create extension if not exists pgtap with schema extensions;
select plan(5);

insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-00000000000a', 'alice@test.local');
insert into public.profiles (id, username, display_name, avatar_color) values
  ('a0000000-0000-0000-0000-00000000000a', 'alice', 'Alice', '#B5654A');
insert into public.groups (id, name, emoji, invite_code) values
  ('d1000000-0000-0000-0000-000000000001', 'Crew A', '🍺', 'AAAAAA');
insert into public.group_members (group_id, user_id, role) values
  ('d1000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'owner');

-- An event that already happened (inserted before the role switch, as the owner would have yesterday).
alter table public.events disable trigger events_check_starts_at;
insert into public.events (id, group_id, created_by, starts_at) values
  ('e1000000-0000-0000-0000-000000000009', 'd1000000-0000-0000-0000-000000000001',
   'a0000000-0000-0000-0000-00000000000a', now() - interval '1 day');
alter table public.events enable trigger events_check_starts_at;

set local role authenticated;
set local request.jwt.claims to '{"sub":"a0000000-0000-0000-0000-00000000000a","role":"authenticated"}';

select throws_ok(
  $$insert into public.events (group_id, starts_at) values ('d1000000-0000-0000-0000-000000000001', now() - interval '1 hour')$$,
  'P0001', 'starts_in_past', 'A new event cannot start in the past'
);
select lives_ok(
  $$insert into public.events (id, group_id, starts_at)
    values ('e1000000-0000-0000-0000-000000000001', 'd1000000-0000-0000-0000-000000000001', now() + interval '2 hours')$$,
  'A new event in the future is fine'
);
select throws_ok(
  $$update public.events set starts_at = now() - interval '2 hours' where id = 'e1000000-0000-0000-0000-000000000001'$$,
  'P0001', 'starts_in_past', 'An edit cannot move an event into the past'
);
select lives_ok(
  $$update public.events set title = 'Late one', cancelled_at = now() where id = 'e1000000-0000-0000-0000-000000000009'$$,
  'An old event can still be edited without touching its time, and cancelled'
);
select is(
  (select title from public.events where id = 'e1000000-0000-0000-0000-000000000009'),
  'Late one', 'The edit of the old event went through'
);

select * from finish();
rollback;
