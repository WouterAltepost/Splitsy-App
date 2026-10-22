-- Competitions: one active or upcoming per crew, creator-only edits before the
-- start, creator-only delete.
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

insert into public.groups (id, name, emoji, invite_code) values
  ('d1000000-0000-0000-0000-000000000001', 'Crew AB', '🍺', 'AAAAAA');
insert into public.group_members (group_id, user_id, role) values
  ('d1000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'owner'),
  ('d1000000-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-00000000000b', 'member');

set local role authenticated;
set local request.jwt.claims to '{"sub":"a0000000-0000-0000-0000-00000000000a","role":"authenticated"}';

select set_config('test.comp', id::text, true)
from public.create_competition(
  group_id => 'd1000000-0000-0000-0000-000000000001',
  title => 'Next week',
  prize_text => 'Loser buys the crisps',
  starts_at => now() + interval '1 day',
  ends_at => now() + interval '8 days'
);

select results_eq(
  $$select top_n, min_nights, created_by from public.competitions where id = current_setting('test.comp')::uuid$$,
  $$values (5, 3, 'a0000000-0000-0000-0000-00000000000a'::uuid)$$,
  'create_competition applies the defaults and records the creator'
);
select throws_ok(
  $$select public.create_competition('d1000000-0000-0000-0000-000000000001', 'Again', 'x', now() + interval '20 days', now() + interval '10 days')$$,
  'P0001', 'competition_already_active', 'Only one active or upcoming competition per crew'
);
select throws_ok(
  $$select public.create_competition('d1000000-0000-0000-0000-000000000001', 'Bad', 'x', now() + interval '1 day', top_n => 3, min_nights => 4)$$,
  'P0001', 'invalid_min_nights', 'min_nights cannot exceed top_n'
);
select throws_ok(
  $$select public.create_competition('d1000000-0000-0000-0000-000000000001', 'Old', 'x', now() + interval '1 day', now() - interval '1 day')$$,
  'P0001', 'starts_in_past', 'A competition cannot be backdated'
);

update public.competitions set prize_text = 'Loser buys a round of crisps'
where id = current_setting('test.comp')::uuid;
select is(
  (select prize_text from public.competitions where id = current_setting('test.comp')::uuid),
  'Loser buys a round of crisps', 'The creator can edit before the start'
);
select throws_ok(
  $$update public.competitions set group_id = gen_random_uuid() where id = current_setting('test.comp')::uuid$$,
  '42501', null, 'The crew of a competition cannot be changed'
);

set local request.jwt.claims to '{"sub":"b0000000-0000-0000-0000-00000000000b","role":"authenticated"}';
update public.competitions set title = 'Bob''s now' where id = current_setting('test.comp')::uuid;
delete from public.competitions where id = current_setting('test.comp')::uuid;
select is(
  (select title from public.competitions where id = current_setting('test.comp')::uuid),
  'Next week', 'Another member cannot edit or delete it'
);

set local request.jwt.claims to '{"sub":"c0000000-0000-0000-0000-00000000000c","role":"authenticated"}';
select throws_ok(
  $$select public.create_competition('d1000000-0000-0000-0000-000000000001', 'Mine', 'x', now() + interval '1 day')$$,
  '42501', 'not_a_member', 'A non-member cannot start a competition'
);

-- Once started, the creator can no longer edit.
reset role;
update public.competitions set starts_at = now() - interval '1 hour' where id = current_setting('test.comp')::uuid;
set local role authenticated;
set local request.jwt.claims to '{"sub":"a0000000-0000-0000-0000-00000000000a","role":"authenticated"}';
update public.competitions set title = 'Changed' where id = current_setting('test.comp')::uuid;
select is(
  (select title from public.competitions where id = current_setting('test.comp')::uuid),
  'Next week', 'The creator cannot edit after the start'
);

delete from public.competitions where id = current_setting('test.comp')::uuid;
select is_empty(
  $$select 1 from public.competitions where id = current_setting('test.comp')::uuid$$,
  'The creator can delete it'
);

select * from finish();
rollback;
