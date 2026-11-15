-- Feedback round 4 (2026-11-15).
--
-- 1. Points: every counted scan adds its score to the round total (Wouter's decision: 45 + 92 = 137).
--    No more "best of each night" or "best N nights". Ranking stays points, then perfect count, then best score.
-- 2. Round lengths gain 'custom' (an owner-picked start and end date) and 'ongoing' (no end, one long
--    leaderboard). When a custom round ends its winner is crowned as usual, the crew carries on as 'ongoing',
--    and groups.round_choice_pending asks the owner (in the app) whether to set new dates or keep it ongoing.
--    Doing nothing keeps it ongoing.
-- 3. Bar favourites: private per user, synced with the account.
--
-- Reference: docs/API.md, docs/SPEC.md 4.5 and 5.5.

-- ---------------------------------------------------------------------------
-- Schema
-- ---------------------------------------------------------------------------

alter table public.groups drop constraint if exists groups_round_length_check;
alter table public.groups
  add constraint groups_round_length_check
    check (round_length in ('week', 'two_weeks', 'month', 'custom', 'ongoing')),
  add column round_choice_pending boolean not null default false;

-- 'timed' rounds follow the crew's week / two weeks / month; 'custom' has owner-picked dates; 'ongoing' never
-- ends (ends_at is far in the future, so older app builds still decode it) unless the owner picks a length.
alter table public.competitions
  add column round_kind text not null default 'timed' check (round_kind in ('timed', 'custom', 'ongoing'));

-- The end date of an ongoing leaderboard.
create function public.ongoing_round_end()
returns timestamptz
language sql
immutable
as $$
  select timestamptz '2999-12-31 00:00:00+00';
$$;

-- ---------------------------------------------------------------------------
-- 1. Points: every counted scan adds up
-- ---------------------------------------------------------------------------

-- Same columns as before, so older builds keep decoding. nights_counted is now every night with a counted
-- scan (uncapped), average the mean of all counted scores, qualified simply "has a counted scan".
create or replace function public.competition_standings(competition_id uuid)
returns table (
  user_id         uuid,
  username        text,
  display_name    text,
  avatar_color    text,
  avatar_path     text,
  nights_counted  int,
  average         double precision,
  points          int,
  qualified       boolean,
  perfect_count   int,
  best_score      int,
  split_count     int,
  rank            int
)
language plpgsql
stable
security definer
set search_path = public
as $$
#variable_conflict use_column
declare
  comp competitions;
begin
  perform require_uid();

  select * into comp from competitions c where c.id = competition_standings.competition_id;
  if not found or not is_group_member(comp.group_id) then
    raise exception 'not_a_member' using errcode = '42501';
  end if;

  return query
  with members as (
    select m.user_id
    from group_members m
    where m.group_id = comp.group_id
  ),
  -- Counted scans: scored, at a bar, inside [starts_at, ends_at).
  counted as (
    select s.user_id, s.night_key, s.score
    from scans s
    join members m on m.user_id = s.user_id
    where s.status = 'scored'
      and s.at_bar
      and s.created_at >= comp.starts_at
      and s.created_at < comp.ends_at
  ),
  scan_stats as (
    select c.user_id,
           count(distinct c.night_key)::int as nights,
           avg(c.score)::numeric as average,
           sum(c.score)::int as points,
           count(*) filter (where c.score = 100)::int as perfect_count,
           max(c.score)::int as best_score,
           count(*)::int as split_count
    from counted c
    group by c.user_id
  ),
  per_member as (
    select m.user_id,
           coalesce(ss.nights, 0) as nights,
           ss.average,
           ss.points,
           ss.points is not null as qualified,
           coalesce(ss.perfect_count, 0) as perfect_count,
           ss.best_score,
           coalesce(ss.split_count, 0) as split_count
    from members m
    left join scan_stats ss on ss.user_id = m.user_id
  )
  select pm.user_id,
         p.username,
         p.display_name,
         p.avatar_color,
         p.avatar_path,
         pm.nights,
         round(pm.average, 2)::double precision,
         pm.points,
         pm.qualified,
         pm.perfect_count,
         pm.best_score,
         pm.split_count,
         (rank() over (
           order by pm.points desc nulls last,
                    pm.perfect_count desc,
                    pm.best_score desc nulls last
         ))::int
  from per_member pm
  join profiles p on p.id = pm.user_id
  order by 13, p.display_name, pm.user_id;
end;
$$;

-- ---------------------------------------------------------------------------
-- 2. Rounds: custom dates and ongoing leaderboards
-- ---------------------------------------------------------------------------

-- Internal: the running round of `for_group`, else the next one that hasn't started, else (all rounds over)
-- starts what is due:
--   - week / two weeks / month: back-to-back rounds as before, skipping periods without counted scans;
--   - ongoing: one open-ended round from where the last one stopped;
--   - custom whose round is over: the crew switches to ongoing and the owner is asked what next.
-- No auth checks; only the RPCs below call it.
create or replace function public.start_due_rounds(for_group uuid)
returns public.competitions
language plpgsql
security definer
set search_path = public
as $$
declare
  crew groups;
  found_round competitions;
  latest competitions;
  period_start timestamptz;
  period_end timestamptz;
  steps int := 0;
  created competitions;
begin
  -- Serializes round starts per crew.
  select * into crew from groups g where g.id = for_group for update;
  if not found then
    return null;
  end if;

  select * into found_round from competitions c
  where c.group_id = for_group and c.starts_at <= now() and c.ends_at > now()
  order by c.starts_at desc limit 1;
  if found then
    return found_round;
  end if;

  select * into found_round from competitions c
  where c.group_id = for_group and c.starts_at > now()
  order by c.starts_at limit 1;
  if found then
    return found_round;
  end if;

  select * into latest from competitions c where c.group_id = for_group order by c.ends_at desc limit 1;

  -- A custom round has ended (its winner is crowned from the history): carry on as an ongoing leaderboard and
  -- let the owner choose what's next. Doing nothing keeps it ongoing.
  if crew.round_length = 'custom' then
    update groups g set round_length = 'ongoing', round_choice_pending = true
    where g.id = for_group
    returning * into crew;
  end if;

  if crew.round_length = 'ongoing' then
    insert into competitions (group_id, title, prize_text, starts_at, ends_at, top_n, min_nights, round_kind)
    values (for_group, 'Round', crew.prize_text, coalesce(latest.ends_at, now()), ongoing_round_end(), 5, 1, 'ongoing')
    returning * into created;
    return created;
  end if;

  if latest.id is null then
    period_start := now();
  else
    -- Walk forward from the last round, one period at a time. Keep a period that has counted scans of
    -- current members (so nobody's splits get lost), skip one that doesn't.
    period_start := latest.ends_at;
    loop
      period_end := period_start + round_interval(crew.round_length);
      exit when period_end > now();
      if exists (
        select 1
        from scans s
        join group_members m on m.user_id = s.user_id and m.group_id = for_group
        where s.status = 'scored' and s.at_bar
          and s.created_at >= period_start and s.created_at < period_end
      ) then
        insert into competitions (group_id, title, prize_text, starts_at, ends_at, top_n, min_nights)
        values (for_group, 'Round', crew.prize_text, period_start, period_end,
                round_top_n(crew.round_length), round_min_nights(crew.round_length));
      end if;
      period_start := period_end;
      steps := steps + 1;
      -- A crew that has been quiet for years: just start fresh.
      if steps >= 200 then
        period_start := now();
        exit;
      end if;
    end loop;
  end if;

  insert into competitions (group_id, title, prize_text, starts_at, ends_at, top_n, min_nights)
  values (for_group, 'Round', crew.prize_text, period_start, period_start + round_interval(crew.round_length),
          round_top_n(crew.round_length), round_min_nights(crew.round_length))
  returning * into created;
  return created;
end;
$$;

revoke execute on function public.start_due_rounds(uuid) from public, anon, authenticated;

-- Internal: ends the crew's running round at `at` (deleting it when it hadn't really started yet).
create function public.end_running_round(for_group uuid, at timestamptz)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  delete from competitions c
  where c.group_id = for_group and c.starts_at <= now() and c.ends_at > at and c.starts_at >= at;
  update competitions c set ends_at = at
  where c.group_id = for_group and c.starts_at <= now() and c.ends_at > at;
end;
$$;

revoke execute on function public.end_running_round(uuid, timestamptz) from public, anon, authenticated;

-- Internal: validates custom dates and schedules (or moves) the crew's custom round.
--   - starts at the chosen start, or now if that has passed; ends at the chosen end;
--   - a custom round that is already running keeps its start and only moves its end;
--   - any other running round stops where the custom one starts (its winner is crowned as usual);
--   - a round that hadn't started yet is replaced.
create function public.schedule_custom_round(for_group uuid, from_at timestamptz, to_at timestamptz)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  crew groups;
  running competitions;
  start_at timestamptz := greatest(from_at, now());
begin
  if from_at is null or to_at is null
     or from_at < now() - interval '2 days'
     or to_at <= start_at + interval '1 hour'
     or to_at > start_at + interval '366 days' then
    raise exception 'invalid_round_dates' using errcode = 'P0001';
  end if;

  select * into crew from groups g where g.id = for_group;

  delete from competitions c where c.group_id = for_group and c.starts_at > now();

  select * into running from competitions c
  where c.group_id = for_group and c.starts_at <= now() and c.ends_at > now()
  order by c.starts_at desc limit 1;

  if found and running.round_kind = 'custom' then
    update competitions c set ends_at = to_at where c.id = running.id;
    return;
  end if;

  perform end_running_round(for_group, start_at);

  insert into competitions (group_id, title, prize_text, starts_at, ends_at, top_n, min_nights, round_kind)
  values (for_group, 'Round', crew.prize_text, start_at, to_at, 5, 1, 'custom');
end;
$$;

revoke execute on function public.schedule_custom_round(uuid, timestamptz, timestamptz) from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- Crew settings
-- ---------------------------------------------------------------------------

drop function public.update_crew_settings(uuid, text, text);

-- Owner only. An empty prize clears it; a new prize also shows on the running round.
--   - week / two weeks / month: applies from the next round; a running ongoing leaderboard stops now so the
--     new rounds start straight away;
--   - ongoing: applies when the running round ends (straight away after a custom round, without asking);
--   - custom: see schedule_custom_round.
-- Saving answers the "custom round ended" question (round_choice_pending).
create function public.update_crew_settings(
  for_group uuid,
  prize_text text,
  round_length text,
  custom_starts_at timestamptz default null,
  custom_ends_at timestamptz default null
)
returns public.groups
language plpgsql
security definer
set search_path = public
as $$
declare
  clean_prize text := nullif(btrim(update_crew_settings.prize_text), '');
  new_length text := update_crew_settings.round_length;
  updated groups;
begin
  perform require_profile();
  if not is_group_member(for_group) then
    raise exception 'not_a_member' using errcode = '42501';
  end if;
  if not is_group_owner(for_group) then
    raise exception 'not_group_owner' using errcode = '42501';
  end if;
  if clean_prize is not null and char_length(clean_prize) > 140 then
    raise exception 'invalid_prize' using errcode = 'P0001';
  end if;
  if new_length is null or new_length not in ('week', 'two_weeks', 'month', 'custom', 'ongoing') then
    raise exception 'invalid_round_length' using errcode = 'P0001';
  end if;

  -- Serializes with start_due_rounds.
  perform 1 from groups g where g.id = for_group for update;

  update groups g
  set prize_text = clean_prize, round_length = new_length, round_choice_pending = false
  where g.id = for_group;

  update competitions c set prize_text = clean_prize
  where c.group_id = for_group and c.ends_at > now();

  if new_length = 'custom' then
    perform schedule_custom_round(for_group, custom_starts_at, custom_ends_at);
  else
    -- A custom round that hadn't started yet no longer applies.
    delete from competitions c where c.group_id = for_group and c.starts_at > now();
    if new_length <> 'ongoing' then
      update competitions c set ends_at = now()
      where c.group_id = for_group and c.round_kind = 'ongoing' and c.starts_at < now() and c.ends_at > now();
      delete from competitions c
      where c.group_id = for_group and c.round_kind = 'ongoing' and c.starts_at >= now() and c.ends_at > now();
    end if;
  end if;

  perform start_due_rounds(for_group);

  select * into updated from groups g where g.id = for_group;
  return updated;
end;
$$;

revoke execute on function public.update_crew_settings(uuid, text, text, timestamptz, timestamptz) from public, anon;
grant execute on function public.update_crew_settings(uuid, text, text, timestamptz, timestamptz) to authenticated;

-- Owner only: "keep it ongoing" after a custom round ended.
create function public.dismiss_round_choice(for_group uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  perform require_uid();
  if not is_group_owner(for_group) then
    raise exception 'not_group_owner' using errcode = '42501';
  end if;
  update groups g set round_choice_pending = false where g.id = for_group;
end;
$$;

revoke execute on function public.dismiss_round_choice(uuid) from public, anon;
grant execute on function public.dismiss_round_choice(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- Creating a crew
-- ---------------------------------------------------------------------------

drop function public.create_group(text, text, text, text);

create function public.create_group(
  name text,
  emoji text,
  prize_text text default null,
  round_length text default 'month',
  custom_starts_at timestamptz default null,
  custom_ends_at timestamptz default null
)
returns public.groups
language plpgsql
security definer
set search_path = public
as $$
declare
  uid uuid := require_profile();
  clean_name text := btrim(create_group.name);
  clean_emoji text := btrim(create_group.emoji);
  clean_prize text := nullif(btrim(create_group.prize_text), '');
  created groups;
begin
  if clean_name is null or char_length(clean_name) not between 1 and 30 then
    raise exception 'invalid_group_name' using errcode = 'P0001';
  end if;
  if clean_emoji is null or char_length(clean_emoji) not between 1 and 16 then
    raise exception 'invalid_emoji' using errcode = 'P0001';
  end if;
  if clean_prize is not null and char_length(clean_prize) > 140 then
    raise exception 'invalid_prize' using errcode = 'P0001';
  end if;
  if create_group.round_length is null
     or create_group.round_length not in ('week', 'two_weeks', 'month', 'custom', 'ongoing') then
    raise exception 'invalid_round_length' using errcode = 'P0001';
  end if;

  insert into groups (name, emoji, invite_code, created_by, prize_text, round_length)
  values (clean_name, clean_emoji, generate_invite_code(), uid, clean_prize, create_group.round_length)
  returning * into created;

  insert into group_members (group_id, user_id, role)
  values (created.id, uid, 'owner');

  if create_group.round_length = 'custom' then
    perform schedule_custom_round(created.id, custom_starts_at, custom_ends_at);
  else
    perform start_due_rounds(created.id);
  end if;
  return created;
end;
$$;

revoke execute on function public.create_group(text, text, text, text, timestamptz, timestamptz) from public, anon;
grant execute on function public.create_group(text, text, text, text, timestamptz, timestamptz) to authenticated;

-- ---------------------------------------------------------------------------
-- 3. Bar favourites
-- ---------------------------------------------------------------------------

create table public.bar_favorites (
  user_id    uuid not null default auth.uid() references public.profiles (id) on delete cascade,
  bar_id     uuid not null references public.bars (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (user_id, bar_id)
);

create index bar_favorites_bar_idx on public.bar_favorites (bar_id);

alter table public.bar_favorites enable row level security;

-- Private: you only ever see and change your own.
create policy "bar_favorites_select_own" on public.bar_favorites
  for select to authenticated using (user_id = auth.uid());
create policy "bar_favorites_insert_own" on public.bar_favorites
  for insert to authenticated with check (user_id = auth.uid());
create policy "bar_favorites_delete_own" on public.bar_favorites
  for delete to authenticated using (user_id = auth.uid());

revoke all on public.bar_favorites from anon;
grant select, insert, delete on public.bar_favorites to authenticated;
