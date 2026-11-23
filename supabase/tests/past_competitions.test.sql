-- group_past_competitions: ended competitions only, newest first, with their
-- rank-1 winners (ties give several, no counted night gives none).
begin;
create extension if not exists pgtap with schema extensions;
select plan(6);

-- Three crew members (u1..u3) plus an outsider (u4).
insert into auth.users (id, email)
select ('30000000-0000-0000-0000-' || lpad(i::text, 12, '0'))::uuid, 'p' || i || '@test.local'
from generate_series(1, 4) as i;

insert into public.profiles (id, username, display_name, avatar_color)
select ('30000000-0000-0000-0000-' || lpad(i::text, 12, '0'))::uuid, 'past_' || i, 'Past ' || i, '#6C7BB5'
from generate_series(1, 4) as i;

insert into public.groups (id, name, emoji, invite_code) values
  ('e1000000-0000-0000-0000-000000000001', 'Crew', '🍺', 'CCCCCC'),
  ('e2000000-0000-0000-0000-000000000002', 'Other', '🍻', 'DDDDDD');

insert into public.group_members (group_id, user_id, role)
select 'e1000000-0000-0000-0000-000000000001',
       ('30000000-0000-0000-0000-' || lpad(i::text, 12, '0'))::uuid,
       case when i = 1 then 'owner' else 'member' end
from generate_series(1, 3) as i;
insert into public.group_members (group_id, user_id, role) values
  ('e2000000-0000-0000-0000-000000000002', '30000000-0000-0000-0000-000000000004', 'owner');

insert into public.bars (id, name, lat, lng, status) values
  ('bb000000-0000-0000-0000-000000000001', 'The Hart', 52.37, 4.89, 'confirmed');

-- Oldest: a tie between u1 and u2. Middle: nobody scanned. Newest ended: u3 wins.
-- Plus an active competition and one in another group, which must not show up.
insert into public.competitions (id, group_id, title, prize_text, starts_at, ends_at, top_n, min_nights) values
  ('cc000000-0000-0000-0000-000000000001', 'e1000000-0000-0000-0000-000000000001', 'Tie', 'Shared glory',
   now() - interval '30 days', now() - interval '25 days', 3, 1),
  ('cc000000-0000-0000-0000-000000000002', 'e1000000-0000-0000-0000-000000000001', 'Quiet', 'Nothing',
   now() - interval '20 days', now() - interval '15 days', 3, 1),
  ('cc000000-0000-0000-0000-000000000003', 'e1000000-0000-0000-0000-000000000001', 'Recent', 'First round',
   now() - interval '10 days', now() - interval '5 days', 3, 1),
  ('cc000000-0000-0000-0000-000000000004', 'e1000000-0000-0000-0000-000000000001', 'Live', 'Bragging rights',
   now() - interval '1 day', now() + interval '1 day', 3, 1),
  ('cc000000-0000-0000-0000-000000000005', 'e2000000-0000-0000-0000-000000000002', 'Elsewhere', 'Nope',
   now() - interval '10 days', now() - interval '5 days', 3, 1);

insert into public.scans (client_scan_id, user_id, bar_id, photo_path, at_bar, timezone, night_key,
                          status, mode, direction, tier, score, created_at)
select gen_random_uuid(), ('30000000-0000-0000-0000-' || lpad(v.u::text, 12, '0'))::uuid,
       'bb000000-0000-0000-0000-000000000001', 'x.jpg', true, 'Europe/Amsterdam', v.night_key,
       'scored', 'branded', 'on', 'good', v.score, now() - make_interval(days => v.days_ago)
from (values
  (1, 88, date '2026-09-25', 28),
  (2, 88, date '2026-09-25', 28),
  (3, 60, date '2026-09-25', 28),
  (3, 95, date '2026-10-15', 8),
  (1, 70, date '2026-10-15', 8)
) as v(u, score, night_key, days_ago);

-- Rounds count splits made after joining (23 Nov 2026): these fixtures date splits back, so date the memberships back too.
update public.group_members set joined_at = now() - interval '400 days';
set local role authenticated;
set local request.jwt.claims to '{"sub":"30000000-0000-0000-0000-000000000002","role":"authenticated"}';

select results_eq(
  $$select title from public.group_past_competitions('e1000000-0000-0000-0000-000000000001')$$,
  $$values ('Recent'::text), ('Quiet'::text), ('Tie'::text)$$,
  'Only ended competitions of the group, newest first'
);

select is(
  (select winners -> 0 ->> 'display_name'
   from public.group_past_competitions('e1000000-0000-0000-0000-000000000001') where title = 'Recent'),
  'Past 3', 'The rank-1 member is the winner'
);

select is(
  (select jsonb_array_length(winners)
   from public.group_past_competitions('e1000000-0000-0000-0000-000000000001') where title = 'Tie'),
  2, 'An exact tie gives two winners'
);

select is(
  (select winners
   from public.group_past_competitions('e1000000-0000-0000-0000-000000000001') where title = 'Quiet'),
  '[]'::jsonb, 'No counted scans, no winner'
);

select is(
  (select (winners -> 0 ->> 'average')::float8
   from public.group_past_competitions('e1000000-0000-0000-0000-000000000001') where title = 'Recent'),
  95::float8, 'Winners carry their average'
);

set local request.jwt.claims to '{"sub":"30000000-0000-0000-0000-000000000004","role":"authenticated"}';
select throws_ok(
  $$select * from public.group_past_competitions('e1000000-0000-0000-0000-000000000001')$$,
  '42501', 'not_a_member', 'Non-members cannot list past competitions'
);

select * from finish();
rollback;
