-- Feedback round 1 (2026-11-03): gamification. Everything rewards the quality of a split, never the number of
-- pints, and everything that judges scores is computed here, not in the app. Reference: docs/API.md, SPEC 4.9.
--
-- - Skill level: a title from the average of your last 10 scored splits (at least 3), added to profile_stats.
-- - Badges: computed from scans on read (profile_badges); nothing to store or backfill.
-- - Bar crowns: the best scored split ever at a bar (at the bar) holds its crown; ties go to the earliest.
--   Names are shown only for yourself and crew mates.
-- - Duels: one crew mate challenges another; the best single split within 24 hours or 7 days of accepting wins.

-- ---------------------------------------------------------------------------
-- Skill level
-- ---------------------------------------------------------------------------

create function public.skill_level(recent_average double precision, scored_count int)
returns text
language sql
immutable
as $$
  select case
    when scored_count is null or scored_count < 3 or recent_average is null then null
    when recent_average >= 95 then 'legend'
    when recent_average >= 85 then 'master'
    when recent_average >= 75 then 'sharp_eye'
    when recent_average >= 60 then 'steady_hand'
    when recent_average >= 40 then 'regular'
    else 'rookie'
  end;
$$;

drop function public.profile_stats(uuid);

create function public.profile_stats(user_id uuid)
returns table (
  best_score      int,
  perfect_count   int,
  recent_average  double precision,
  scored_count    int,
  skill_level     text
)
language plpgsql
stable
security definer
set search_path = public
as $$
#variable_conflict use_column
declare
  uid uuid := require_uid();
  target uuid := profile_stats.user_id;
begin
  if target is distinct from uid and not shares_group(uid, target) then
    raise exception 'not_allowed' using errcode = '42501';
  end if;

  return query
  with scored as (
    select s.score, s.created_at
    from scans s
    where s.user_id = target and s.status = 'scored'
  ),
  recent as (
    select r.score from scored r order by r.created_at desc limit 10
  ),
  stats as (
    select (select max(s.score)::int from scored s) as best,
           (select count(*)::int from scored s where s.score = 100) as perfects,
           (select round(avg(r.score)::numeric, 2)::double precision from recent r) as average,
           (select count(*)::int from scored s) as total
  )
  select st.best, st.perfects, st.average, st.total, public.skill_level(st.average, st.total)
  from stats st;
end;
$$;

revoke execute on function public.profile_stats(uuid) from public, anon;
grant execute on function public.profile_stats(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- Bar crowns
-- ---------------------------------------------------------------------------

create index scans_bar_crown_idx on public.scans (bar_id, score desc, created_at)
  where status = 'scored' and at_bar and bar_id is not null;

-- Internal: the holder of every bar's crown.
create function public.bar_crown_holders()
returns table (bar_id uuid, user_id uuid, score int, scan_id uuid, held_since timestamptz)
language sql
stable
security definer
set search_path = public
as $$
  select distinct on (s.bar_id) s.bar_id, s.user_id, s.score, s.id, s.created_at
  from scans s
  where s.status = 'scored' and s.at_bar and s.bar_id is not null
  order by s.bar_id, s.score desc, s.created_at;
$$;

revoke execute on function public.bar_crown_holders() from public, anon, authenticated;

-- Crowns held by you or a crew mate, for the map pins.
create function public.my_crown_pins()
returns table (bar_id uuid, holder_id uuid, is_me boolean, avatar_color text, score int)
language plpgsql
stable
security definer
set search_path = public
as $$
#variable_conflict use_column
declare
  uid uuid := require_uid();
begin
  return query
  select h.bar_id, h.user_id, h.user_id = uid, p.avatar_color, h.score
  from bar_crown_holders() h
  join profiles p on p.id = h.user_id
  where h.user_id = uid or shares_group(uid, h.user_id);
end;
$$;

-- One bar's crown for the bar sheet. No row when nobody has scored there. The holder's name and colour are
-- only filled in for yourself and crew mates; otherwise just the score to beat.
create function public.bar_crown(for_bar uuid)
returns table (score int, held_since timestamptz, is_me boolean, holder_id uuid, display_name text, avatar_color text)
language plpgsql
stable
security definer
set search_path = public
as $$
#variable_conflict use_column
declare
  uid uuid := require_uid();
begin
  return query
  with holder as (
    select s.user_id, s.score, s.created_at
    from scans s
    where s.bar_id = for_bar and s.status = 'scored' and s.at_bar
    order by s.score desc, s.created_at
    limit 1
  )
  select h.score, h.created_at, h.user_id = uid,
         case when h.user_id = uid or shares_group(uid, h.user_id) then h.user_id end,
         case when h.user_id = uid or shares_group(uid, h.user_id) then p.display_name end,
         case when h.user_id = uid or shares_group(uid, h.user_id) then p.avatar_color end
  from holder h
  join profiles p on p.id = h.user_id;
end;
$$;

revoke execute on function public.my_crown_pins() from public, anon;
grant execute on function public.my_crown_pins() to authenticated;
revoke execute on function public.bar_crown(uuid) from public, anon;
grant execute on function public.bar_crown(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- Badges
-- ---------------------------------------------------------------------------

-- The badges a player has earned, with when. For yourself or a crew mate.
--   clean_split    a split of 85 or more
--   perfect_split  a perfect 100
--   hat_trick      three splits of 85 or more in a row
--   five_bars      a split of 65 or more at five different bars
--   crowned        holds at least one bar crown right now (can be lost again)
create function public.profile_badges(user_id uuid)
returns table (badge text, earned_at timestamptz)
language plpgsql
stable
security definer
set search_path = public
as $$
#variable_conflict use_column
declare
  uid uuid := require_uid();
  target uuid := profile_badges.user_id;
begin
  if target is distinct from uid and not shares_group(uid, target) then
    raise exception 'not_allowed' using errcode = '42501';
  end if;

  return query
  with scored as (
    select s.score, s.created_at, s.bar_id, s.at_bar,
           lag(s.score, 1) over (order by s.created_at) as prev1,
           lag(s.score, 2) over (order by s.created_at) as prev2
    from scans s
    where s.user_id = target and s.status = 'scored'
  ),
  good_bars as (
    select min(sc.created_at) as first_good
    from scored sc
    where sc.score >= 65 and sc.at_bar and sc.bar_id is not null
    group by sc.bar_id
  ),
  earned as (
    select 'clean_split'::text as badge, (select min(sc.created_at) from scored sc where sc.score >= 85) as at
    union all
    select 'perfect_split', (select min(sc.created_at) from scored sc where sc.score = 100)
    union all
    select 'hat_trick', (select min(sc.created_at) from scored sc where sc.score >= 85 and sc.prev1 >= 85 and sc.prev2 >= 85)
    union all
    select 'five_bars', (select gb.first_good from good_bars gb order by gb.first_good offset 4 limit 1)
    union all
    select 'crowned', (select min(h.held_since) from bar_crown_holders() h where h.user_id = target)
  )
  select e.badge, e.at from earned e where e.at is not null order by e.at;
end;
$$;

revoke execute on function public.profile_badges(uuid) from public, anon;
grant execute on function public.profile_badges(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- Duels
-- ---------------------------------------------------------------------------

create table public.duels (
  id             uuid primary key default gen_random_uuid(),
  group_id       uuid not null references public.groups (id) on delete cascade,
  challenger_id  uuid not null references public.profiles (id) on delete cascade,
  opponent_id    uuid not null references public.profiles (id) on delete cascade,
  length         text not null check (length in ('day', 'week')),
  status         text not null default 'pending' check (status in ('pending', 'accepted', 'declined', 'cancelled')),
  created_at     timestamptz not null default now(),
  responded_at   timestamptz,
  starts_at      timestamptz,
  ends_at        timestamptz,

  constraint duels_two_players check (challenger_id <> opponent_id),
  constraint duels_window check ((status = 'accepted') = (starts_at is not null and ends_at is not null))
);

create index duels_group_idx on public.duels (group_id, created_at desc);

alter table public.duels enable row level security;
grant select on public.duels to authenticated;  -- writes via RPCs

create policy "duels_select_member" on public.duels
  for select to authenticated
  using (public.is_group_member(group_id));

-- A challenge nobody answered within a day lapses.
create function public.duel_is_open(d public.duels)
returns boolean
language sql
stable
as $$
  select (d.status = 'pending' and d.created_at > now() - interval '1 day')
      or (d.status = 'accepted' and d.ends_at > now());
$$;

create function public.create_duel(for_group uuid, opponent uuid, length text)
returns public.duels
language plpgsql
security definer
set search_path = public
as $$
declare
  uid uuid := require_profile();
  created duels;
begin
  if not is_group_member(for_group) then
    raise exception 'not_a_member' using errcode = '42501';
  end if;
  if opponent is null or opponent = uid
     or not exists (select 1 from group_members m where m.group_id = for_group and m.user_id = opponent) then
    raise exception 'invalid_opponent' using errcode = 'P0001';
  end if;
  if create_duel.length is null or create_duel.length not in ('day', 'week') then
    raise exception 'invalid_duel_length' using errcode = 'P0001';
  end if;

  -- Serializes duel creation per crew.
  perform 1 from groups g where g.id = for_group for update;
  if exists (
    select 1 from duels d
    where d.group_id = for_group
      and least(d.challenger_id, d.opponent_id) = least(uid, opponent)
      and greatest(d.challenger_id, d.opponent_id) = greatest(uid, opponent)
      and duel_is_open(d)
  ) then
    raise exception 'duel_already_open' using errcode = 'P0001';
  end if;

  insert into duels (group_id, challenger_id, opponent_id, length)
  values (for_group, uid, opponent, create_duel.length)
  returning * into created;
  return created;
end;
$$;

-- The opponent accepts (the clock starts now) or declines.
create function public.respond_duel(duel_id uuid, accept boolean)
returns public.duels
language plpgsql
security definer
set search_path = public
as $$
declare
  uid uuid := require_profile();
  duel duels;
begin
  select * into duel from duels d where d.id = respond_duel.duel_id for update;
  if not found or not is_group_member(duel.group_id) then
    raise exception 'duel_not_found' using errcode = 'P0001';
  end if;
  if duel.opponent_id <> uid then
    raise exception 'not_allowed' using errcode = '42501';
  end if;
  if duel.status <> 'pending' or duel.created_at <= now() - interval '1 day' then
    raise exception 'duel_not_pending' using errcode = 'P0001';
  end if;

  if accept then
    update duels d
    set status = 'accepted', responded_at = now(), starts_at = now(),
        ends_at = now() + case duel.length when 'day' then interval '1 day' else interval '7 days' end
    where d.id = duel.id
    returning * into duel;
  else
    update duels d set status = 'declined', responded_at = now()
    where d.id = duel.id
    returning * into duel;
  end if;
  return duel;
end;
$$;

-- The challenger takes back a challenge nobody answered yet.
create function public.cancel_duel(duel_id uuid)
returns public.duels
language plpgsql
security definer
set search_path = public
as $$
declare
  uid uuid := require_profile();
  duel duels;
begin
  select * into duel from duels d where d.id = cancel_duel.duel_id for update;
  if not found or not is_group_member(duel.group_id) then
    raise exception 'duel_not_found' using errcode = 'P0001';
  end if;
  if duel.challenger_id <> uid then
    raise exception 'not_allowed' using errcode = '42501';
  end if;
  if duel.status <> 'pending' then
    raise exception 'duel_not_pending' using errcode = 'P0001';
  end if;
  update duels d set status = 'cancelled', responded_at = now()
  where d.id = duel.id
  returning * into duel;
  return duel;
end;
$$;

-- A crew's duels worth showing: open challenges, running duels and those decided in the last 14 days, each with
-- both players' best split in the window (scored, at a bar) and the winner once it has ended. A tie, or nobody
-- scoring, has no winner.
create function public.crew_duels(for_group uuid)
returns table (
  id               uuid,
  group_id         uuid,
  challenger_id    uuid,
  opponent_id      uuid,
  length           text,
  status           text,
  created_at       timestamptz,
  responded_at     timestamptz,
  starts_at        timestamptz,
  ends_at          timestamptz,
  challenger_best  int,
  opponent_best    int,
  winner_id        uuid
)
language plpgsql
stable
security definer
set search_path = public
as $$
#variable_conflict use_column
begin
  perform require_uid();
  if not is_group_member(for_group) then
    raise exception 'not_a_member' using errcode = '42501';
  end if;

  return query
  with shown as (
    select d.*
    from duels d
    where d.group_id = for_group
      and (
        (d.status = 'pending' and d.created_at > now() - interval '1 day')
        or (d.status = 'accepted' and d.ends_at > now() - interval '14 days')
      )
  ),
  scored as (
    select sh.id,
           (select max(s.score)::int from scans s
            where s.user_id = sh.challenger_id and s.status = 'scored' and s.at_bar
              and s.created_at >= sh.starts_at and s.created_at < sh.ends_at) as challenger_best,
           (select max(s.score)::int from scans s
            where s.user_id = sh.opponent_id and s.status = 'scored' and s.at_bar
              and s.created_at >= sh.starts_at and s.created_at < sh.ends_at) as opponent_best
    from shown sh
  )
  select sh.id, sh.group_id, sh.challenger_id, sh.opponent_id, sh.length, sh.status, sh.created_at,
         sh.responded_at, sh.starts_at, sh.ends_at, sc.challenger_best, sc.opponent_best,
         case
           when sh.status <> 'accepted' or sh.ends_at > now() then null
           when coalesce(sc.challenger_best, -1) > coalesce(sc.opponent_best, -1) then sh.challenger_id
           when coalesce(sc.opponent_best, -1) > coalesce(sc.challenger_best, -1) then sh.opponent_id
         end
  from shown sh
  join scored sc on sc.id = sh.id
  order by (sh.status = 'pending') desc, coalesce(sh.ends_at, sh.created_at) desc;
end;
$$;

revoke execute on function public.create_duel(uuid, uuid, text) from public, anon;
grant execute on function public.create_duel(uuid, uuid, text) to authenticated;
revoke execute on function public.respond_duel(uuid, boolean) from public, anon;
grant execute on function public.respond_duel(uuid, boolean) to authenticated;
revoke execute on function public.cancel_duel(uuid) from public, anon;
grant execute on function public.cancel_duel(uuid) to authenticated;
revoke execute on function public.crew_duels(uuid) from public, anon;
grant execute on function public.crew_duels(uuid) to authenticated;
