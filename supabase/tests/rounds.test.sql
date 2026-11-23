-- Crew rounds (feedback round 1): every crew has one running round, started on demand, back to back,
-- skipping empty periods. Only the owner changes the prize and the round length. Nobody edits rounds by hand.
begin;
create extension if not exists pgtap with schema extensions;
select plan(17);

insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-00000000000a', 'alice@test.local'),
  ('b0000000-0000-0000-0000-00000000000b', 'bob@test.local'),
  ('c0000000-0000-0000-0000-00000000000c', 'carol@test.local');

insert into public.profiles (id, username, display_name, avatar_color) values
  ('a0000000-0000-0000-0000-00000000000a', 'alice', 'Alice', '#B5654A'),
  ('b0000000-0000-0000-0000-00000000000b', 'bob',   'Bob',   '#C9A24B'),
  ('c0000000-0000-0000-0000-00000000000c', 'carol', 'Carol', '#7FA06A');

select hasnt_function('public', 'create_competition', 'Competitions can no longer be started by hand');

set local role authenticated;
set local request.jwt.claims to '{"sub":"a0000000-0000-0000-0000-00000000000a","role":"authenticated"}';

select set_config('test.crew', (public.create_group('Crew', '🍺', '  Loser buys the crisps ', 'week')).id::text, true);

select results_eq(
  $$select round_number, title, prize_text, top_n, min_nights, ends_at - starts_at
    from public.competitions where group_id = current_setting('test.crew')::uuid$$,
  $$values (1, 'Round 1', 'Loser buys the crisps', 3, 1, interval '7 days')$$,
  'Creating a crew starts round 1 with the crew''s prize and week rules'
);
select is(
  (public.ensure_current_round(current_setting('test.crew')::uuid)).round_number, 1,
  'While a round runs, ensure_current_round returns it'
);
select is(
  (select count(*)::int from public.competitions where group_id = current_setting('test.crew')::uuid), 1,
  'and starts nothing new'
);

-- Settings: owner only, validated, prize also on the running round, length from the next round.
reset role;
insert into public.group_members (group_id, user_id, role)
values (current_setting('test.crew')::uuid, 'b0000000-0000-0000-0000-00000000000b', 'member');
-- Rounds count splits made after joining (23 Nov 2026): these fixtures date splits back, so date the memberships back too.
update public.group_members set joined_at = now() - interval '400 days';
set local role authenticated;

select lives_ok(
  $$select public.update_crew_settings(current_setting('test.crew')::uuid, 'Winner picks the bar', 'two_weeks')$$,
  'The owner changes the prize and the length'
);
select results_eq(
  $$select c.prize_text, c.top_n, g.round_length
    from public.competitions c join public.groups g on g.id = c.group_id
    where c.group_id = current_setting('test.crew')::uuid$$,
  $$values ('Winner picks the bar', 3, 'two_weeks')$$,
  'The running round gets the new prize but keeps its rules'
);
select throws_ok(
  $$select public.update_crew_settings(current_setting('test.crew')::uuid, 'x', 'year')$$,
  'P0001', 'invalid_round_length', 'Only week, two_weeks or month'
);

set local request.jwt.claims to '{"sub":"b0000000-0000-0000-0000-00000000000b","role":"authenticated"}';
select throws_ok(
  $$select public.update_crew_settings(current_setting('test.crew')::uuid, 'Mine', 'month')$$,
  '42501', 'not_group_owner', 'A member cannot change the settings'
);
select throws_ok(
  $$update public.competitions set prize_text = 'Mine' where group_id = current_setting('test.crew')::uuid$$,
  '42501', null, 'A member cannot edit a round'
);
select throws_ok(
  $$delete from public.competitions where group_id = current_setting('test.crew')::uuid$$,
  '42501', null, 'A member cannot delete a round'
);

set local request.jwt.claims to '{"sub":"c0000000-0000-0000-0000-00000000000c","role":"authenticated"}';
select throws_ok(
  $$select public.ensure_current_round(current_setting('test.crew')::uuid)$$,
  '42501', 'not_a_member', 'A non-member cannot see or start rounds'
);

-- Time passes: round 1 ended 15 days ago. Bob made a counted scan 10 days ago, nothing since.
-- With two-week rounds: [-15d, -1d) has a scan and is kept as round 2; the current round 3 starts at -1d.
reset role;
update public.competitions
set starts_at = now() - interval '22 days', ends_at = now() - interval '15 days'
where group_id = current_setting('test.crew')::uuid;
insert into public.scans (client_scan_id, user_id, photo_path, at_bar, timezone, night_key,
                          status, mode, direction, tier, score, created_at)
values (gen_random_uuid(), 'b0000000-0000-0000-0000-00000000000b', 'x.jpg', true, 'Europe/Amsterdam',
        current_date - 10, 'scored', 'branded', 'on', 'good', 80, now() - interval '10 days');
set local role authenticated;
set local request.jwt.claims to '{"sub":"b0000000-0000-0000-0000-00000000000b","role":"authenticated"}';

select is(
  (public.ensure_current_round(current_setting('test.crew')::uuid)).round_number, 3,
  'The next due rounds start on demand'
);
select results_eq(
  $$select round_number, title, starts_at = lag(ends_at) over (order by round_number), top_n, min_nights
    from public.competitions where group_id = current_setting('test.crew')::uuid order by round_number$$,
  $$values (1, 'Round 1', null::boolean, 3, 1), (2, 'Round 2', true, 4, 2), (3, 'Round 3', true, 4, 2)$$,
  'Rounds follow each other without a gap, with the new length''s rules'
);
select ok(
  (select starts_at <= now() and ends_at > now() from public.competitions
   where group_id = current_setting('test.crew')::uuid and round_number = 3),
  'Round 3 is running now'
);

-- Another quiet period: round 3 ended 40 days ago and nobody scanned since. Empty periods are skipped.
reset role;
update public.competitions
set starts_at = now() - interval '54 days', ends_at = now() - interval '40 days'
where group_id = current_setting('test.crew')::uuid and round_number = 3;
update public.competitions
set starts_at = now() - interval '70 days', ends_at = now() - interval '54 days'
where group_id = current_setting('test.crew')::uuid and round_number = 2;
update public.competitions
set starts_at = now() - interval '77 days', ends_at = now() - interval '70 days'
where group_id = current_setting('test.crew')::uuid and round_number = 1;
delete from public.scans where user_id = 'b0000000-0000-0000-0000-00000000000b';
set local role authenticated;

select lives_ok($$select public.ensure_my_rounds()$$, 'ensure_my_rounds starts due rounds in all my crews');
select results_eq(
  $$select round_number, starts_at <= now() and ends_at > now()
    from public.competitions where group_id = current_setting('test.crew')::uuid and round_number > 3$$,
  $$values (4, true)$$,
  'Two empty periods are skipped; only the running round 4 is added'
);

-- Past rounds come with their number.
select results_eq(
  $$select round_number from public.group_past_competitions(current_setting('test.crew')::uuid)$$,
  $$values (3), (2), (1)$$,
  'group_past_competitions lists ended rounds, newest first, with their numbers'
);

select * from finish();
rollback;
