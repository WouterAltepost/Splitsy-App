-- Events and RSVPs: members only, creator auto-going, own RSVP only,
-- no RSVPs on cancelled events, only the creator edits.
begin;
create extension if not exists pgtap with schema extensions;
select plan(9);

insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-00000000000a', 'alice@test.local'),
  ('b0000000-0000-0000-0000-00000000000b', 'bob@test.local'),
  ('c0000000-0000-0000-0000-00000000000c', 'carol@test.local');

insert into public.profiles (id, username, display_name, avatar_color) values
  ('a0000000-0000-0000-0000-00000000000a', 'alice', 'Alice', '#B5654A'),
  ('b0000000-0000-0000-0000-00000000000b', 'bob',   'Bob',   '#C9A24B'),
  ('c0000000-0000-0000-0000-00000000000c', 'carol', 'Carol', '#7FA06A');

insert into public.groups (id, name, emoji, invite_code) values
  ('d1000000-0000-0000-0000-000000000001', 'Crew AB', '🍺', 'AAAAAA');
insert into public.group_members (group_id, user_id, role) values
  ('d1000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'owner'),
  ('d1000000-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-00000000000b', 'member');

set local role authenticated;
set local request.jwt.claims to '{"sub":"a0000000-0000-0000-0000-00000000000a","role":"authenticated"}';

select lives_ok(
  $$insert into public.events (id, group_id, location_text, starts_at)
    values ('e1000000-0000-0000-0000-000000000001', 'd1000000-0000-0000-0000-000000000001', 'Somewhere', now() + interval '1 day')$$,
  'A member creates an event (created_by defaults to the caller)'
);
select is(
  (select status from public.event_rsvps
   where event_id = 'e1000000-0000-0000-0000-000000000001' and user_id = 'a0000000-0000-0000-0000-00000000000a'),
  'going', 'The creator is automatically going'
);

set local request.jwt.claims to '{"sub":"c0000000-0000-0000-0000-00000000000c","role":"authenticated"}';
select throws_ok(
  $$insert into public.events (group_id, starts_at) values ('d1000000-0000-0000-0000-000000000001', now() + interval '1 day')$$,
  '42501', null, 'A non-member cannot create an event in the crew'
);
select is_empty($$select 1 from public.events$$, 'A non-member cannot see the crew''s events');

set local request.jwt.claims to '{"sub":"b0000000-0000-0000-0000-00000000000b","role":"authenticated"}';
select lives_ok(
  $$insert into public.event_rsvps (event_id, user_id, status)
    values ('e1000000-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-00000000000b', 'going')$$,
  'A member can RSVP'
);
select lives_ok(
  $$insert into public.event_rsvps (event_id, user_id, status)
    values ('e1000000-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-00000000000b', 'declined')
    on conflict (event_id, user_id) do update set status = excluded.status$$,
  'A member can change their RSVP with an upsert'
);
-- Should silently affect no rows; checked below.
update public.events set title = 'Hijacked' where id = 'e1000000-0000-0000-0000-000000000001';

set local request.jwt.claims to '{"sub":"a0000000-0000-0000-0000-00000000000a","role":"authenticated"}';
update public.events set cancelled_at = now() where id = 'e1000000-0000-0000-0000-000000000001';

set local request.jwt.claims to '{"sub":"b0000000-0000-0000-0000-00000000000b","role":"authenticated"}';
select throws_ok(
  $$update public.event_rsvps set status = 'going'
    where event_id = 'e1000000-0000-0000-0000-000000000001' and user_id = 'b0000000-0000-0000-0000-00000000000b'$$,
  '42501', null, 'No RSVP changes on a cancelled event'
);

reset role;
select is(
  (select title from public.events where id = 'e1000000-0000-0000-0000-000000000001'),
  'Pints', 'Only the creator can edit an event'
);
select isnt(
  (select cancelled_at from public.events where id = 'e1000000-0000-0000-0000-000000000001'),
  null, 'The creator can cancel an event'
);

select * from finish();
rollback;
