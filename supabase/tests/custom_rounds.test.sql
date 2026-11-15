-- Feedback round 4: custom and ongoing round lengths, the owner's "what next" question after a custom round,
-- and private bar favourites.
begin;
create extension if not exists pgtap with schema extensions;
select plan(20);

insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-00000000000a', 'alice@test.local'),
  ('b0000000-0000-0000-0000-00000000000b', 'bob@test.local');

insert into public.profiles (id, username, display_name, avatar_color) values
  ('a0000000-0000-0000-0000-00000000000a', 'alice', 'Alice', '#B5654A'),
  ('b0000000-0000-0000-0000-00000000000b', 'bob',   'Bob',   '#C9A24B');

insert into public.bars (id, name, lat, lng, status) values
  ('ba000000-0000-0000-0000-000000000001', 'The Stag', 52.37, 4.89, 'confirmed');

set local role authenticated;
set local request.jwt.claims to '{"sub":"a0000000-0000-0000-0000-00000000000a","role":"authenticated"}';

-- Custom: chosen start already passed today, so the round starts now and ends on the chosen end.
select set_config('test.crew', (public.create_group(
  'Crew', '🍺', null, 'custom', now() - interval '3 hours', now() + interval '3 days'
)).id::text, true);

select results_eq(
  $$select round_kind, starts_at <= now() and starts_at > now() - interval '1 minute',
           ends_at > now() + interval '71 hours'
    from public.competitions where group_id = current_setting('test.crew')::uuid$$,
  $$values ('custom', true, true)$$,
  'A custom crew starts its round now and ends it on the chosen date'
);

select throws_ok(
  $$select public.create_group('Bad', '🍺', null, 'custom', now(), now() + interval '10 minutes')$$,
  'P0001', 'invalid_round_dates', 'A custom round needs at least an hour'
);
select throws_ok(
  $$select public.create_group('Bad', '🍺', null, 'custom', null, null)$$,
  'P0001', 'invalid_round_dates', 'A custom round needs both dates'
);
select throws_ok(
  $$select public.create_group('Bad', '🍺', null, 'custom', now(), now() + interval '400 days')$$,
  'P0001', 'invalid_round_dates', 'A custom round lasts at most a year'
);

-- Moving the end of the running custom round keeps the round.
select set_config('test.round', (select id::text from public.competitions where group_id = current_setting('test.crew')::uuid), true);
select lives_ok(
  $$select public.update_crew_settings(current_setting('test.crew')::uuid, '', 'custom', now(), now() + interval '5 days')$$,
  'The owner moves the end date'
);
select results_eq(
  $$select id::text, ends_at > now() + interval '119 hours'
    from public.competitions where group_id = current_setting('test.crew')::uuid$$,
  $$values (current_setting('test.round'), true)$$,
  'The same round runs on with the new end date'
);

-- The custom round ends: winner crowned from history, the crew goes on as ongoing, the owner is asked.
reset role;
insert into public.group_members (group_id, user_id, role)
values (current_setting('test.crew')::uuid, 'b0000000-0000-0000-0000-00000000000b', 'member');
update public.competitions
set starts_at = now() - interval '6 days', ends_at = now() - interval '1 day'
where group_id = current_setting('test.crew')::uuid;
set local role authenticated;
set local request.jwt.claims to '{"sub":"b0000000-0000-0000-0000-00000000000b","role":"authenticated"}';

select is(
  (public.ensure_current_round(current_setting('test.crew')::uuid)).round_kind, 'ongoing',
  'After a custom round, an ongoing leaderboard starts'
);
select results_eq(
  $$select c.starts_at = now() - interval '1 day', c.ends_at = public.ongoing_round_end(), g.round_length, g.round_choice_pending
    from public.competitions c join public.groups g on g.id = c.group_id
    where c.group_id = current_setting('test.crew')::uuid and c.round_kind = 'ongoing'$$,
  $$values (true, true, 'ongoing', true)$$,
  'It starts where the custom round stopped; the crew is ongoing and the owner gets the question'
);
select throws_ok(
  $$select public.dismiss_round_choice(current_setting('test.crew')::uuid)$$,
  '42501', 'not_group_owner', 'Only the owner answers the question'
);

set local request.jwt.claims to '{"sub":"a0000000-0000-0000-0000-00000000000a","role":"authenticated"}';
select lives_ok($$select public.dismiss_round_choice(current_setting('test.crew')::uuid)$$, 'Keep it ongoing');
select is(
  (select round_choice_pending from public.groups where id = current_setting('test.crew')::uuid), false,
  'The question is answered'
);

-- Ongoing -> custom in the future: the ongoing leaderboard runs until the custom round starts.
select lives_ok(
  $$select public.update_crew_settings(current_setting('test.crew')::uuid, '', 'custom',
                                        now() + interval '2 days', now() + interval '9 days')$$,
  'The owner picks new dates that start later'
);
select results_eq(
  $$select round_kind, ends_at = now() + interval '2 days'
    from public.competitions where group_id = current_setting('test.crew')::uuid and starts_at <= now() and ends_at > now()$$,
  $$values ('ongoing', true)$$,
  'The ongoing leaderboard stops where the custom round starts'
);
select is(
  (public.ensure_current_round(current_setting('test.crew')::uuid)).round_kind, 'ongoing',
  'Until then the ongoing leaderboard is the current round'
);

-- Back to weekly: the waiting custom round is dropped and a week starts now.
select lives_ok(
  $$select public.update_crew_settings(current_setting('test.crew')::uuid, '', 'week')$$,
  'The owner switches to weekly rounds'
);
select results_eq(
  $$select round_kind, ends_at - starts_at
    from public.competitions where group_id = current_setting('test.crew')::uuid and ends_at > now()$$,
  $$values ('timed', interval '7 days')$$,
  'Only a running week is left'
);

-- An ongoing crew from the start.
select set_config('test.forever', (public.create_group('Forever', '🍻', null, 'ongoing')).id::text, true);
select is(
  (select c.ends_at from public.competitions c where c.group_id = current_setting('test.forever')::uuid),
  public.ongoing_round_end(),
  'An ongoing crew gets one open-ended round'
);

-- Favourites are private.
select lives_ok(
  $$insert into public.bar_favorites (bar_id) values ('ba000000-0000-0000-0000-000000000001')$$,
  'You add a favourite'
);
set local request.jwt.claims to '{"sub":"b0000000-0000-0000-0000-00000000000b","role":"authenticated"}';
select is((select count(*)::int from public.bar_favorites), 0, 'Others cannot see your favourites');
select throws_ok(
  $$insert into public.bar_favorites (user_id, bar_id)
    values ('a0000000-0000-0000-0000-00000000000a', 'ba000000-0000-0000-0000-000000000001')$$,
  '42501', null, 'Nobody adds favourites for someone else'
);

select * from finish();
rollback;
