-- Phase 11, batch 1 (launch feedback, Wouter's decisions of 20 Nov 2026): scanning.
--
-- 1.3 Every scored split counts for crew round points, at a bar or not. Bar crowns stay at-bar only (a crown belongs
--     to a bar), and so do the bar badges (Five bars, Explorer, Abroad). Round counting is redefined everywhere it is
--     worked out: competition_standings (and group_past_competitions, which reads it), admin_round_standings (portal),
--     start_due_rounds (which periods are kept) and the Round Winner / Dynasty wins in profile_badges.
-- 1.4 A split can count for one crew only: scans.counts_for_group (null = all my crews, as before). Such a split
--     counts only for that crew, for round points and for that crew's bar crowns. The client still never writes
--     scans: set_scan_crew() changes it for your own split. Leaving a crew sets it back to all crews (trigger);
--     deleting a crew does the same (on delete set null).
-- 1.2 Where the photo came from: scans.photo_source ('camera' | 'library') and photo_taken_at (the capture date the
--     phone read from the library photo). Written by score-scan; null for older builds.

alter table public.scans
  add column counts_for_group uuid null references public.groups (id) on delete set null,
  add column photo_source text null check (photo_source in ('camera', 'library')),
  add column photo_taken_at timestamptz null;

create index scans_counts_for_group_idx on public.scans (counts_for_group) where counts_for_group is not null;

-- Whether a split with counts_for_group = scan_group counts for crew `crew`.
create function public.scan_counts_for_crew(scan_group uuid, crew uuid)
returns boolean
language sql
immutable
set search_path = public
as $$
  select scan_group is null or scan_group = crew;
$$;

-- ---------------------------------------------------------------------------
-- Round counting: every scored split (no at_bar), for this crew or all crews
-- ---------------------------------------------------------------------------

create or replace function public.competition_standings(competition_id uuid)
returns table (user_id uuid, username text, display_name text, avatar_color text, avatar_path text,
               nights_counted int, average double precision, points int, qualified boolean, perfect_count int,
               best_score int, split_count int, rank int, is_blocked boolean)
language plpgsql
stable
security definer
set search_path = public
as $$
#variable_conflict use_column
declare
  uid uuid := require_uid();
  comp competitions;
begin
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
  -- Counted scans: scored (at a bar or not, since 20 Nov 2026), meant for this crew or for all crews,
  -- inside [starts_at, ends_at).
  counted as (
    select s.user_id, s.night_key, s.score
    from scans s
    join members m on m.user_id = s.user_id
    where s.status = 'scored'
      and scan_counts_for_crew(s.counts_for_group, comp.group_id)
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
           coalesce(ss.split_count, 0) as split_count,
           exists (select 1 from user_blocks b where b.blocker_id = uid and b.blocked_id = m.user_id) as blocked
    from members m
    left join scan_stats ss on ss.user_id = m.user_id
  )
  select pm.user_id,
         case when pm.blocked then '' else p.username end,
         case when pm.blocked then 'Blocked player' else p.display_name end,
         case when pm.blocked then '#8C7B6B' else p.avatar_color end,
         case when pm.blocked then null else p.avatar_path end,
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
         ))::int,
         pm.blocked
  from per_member pm
  join profiles p on p.id = pm.user_id
  order by 13, 3, pm.user_id;
end;
$$;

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
        where s.status = 'scored' and scan_counts_for_crew(s.counts_for_group, for_group)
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

create or replace function public.profile_badges(user_id uuid)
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
  if target is distinct from uid and not can_view_profile(uid, target) then
    raise exception 'not_allowed' using errcode = '42501';
  end if;

  return query
  with scored as (
    select s.score, s.created_at, s.bar_id, s.at_bar,
           (s.created_at at time zone s.timezone) as local_at,
           lag(s.score, 1) over (order by s.created_at) as prev1,
           lag(s.score, 2) over (order by s.created_at) as prev2
    from scans s where s.user_id = target and s.status = 'scored'
  ),
  good_bars as (
    select min(sc.created_at) as first_good from scored sc
    where sc.score >= 65 and sc.at_bar and sc.bar_id is not null group by sc.bar_id
  ),
  any_bars as (
    select min(sc.created_at) as first_at from scored sc
    where sc.at_bar and sc.bar_id is not null group by sc.bar_id
  ),
  countries as (
    select min(sc.created_at) as first_at from scored sc join bars b on b.id = sc.bar_id
    where sc.at_bar and b.country is not null group by b.country
  ),
  clean as (
    select sc.created_at, row_number() over (order by sc.created_at) as n from scored sc where sc.score >= 85
  ),
  -- Ended rounds (not the open-ended leaderboard) where target scored the most points among the crew's members.
  wins as (
    select c.ends_at, row_number() over (order by c.ends_at) as n
    from competitions c
    join group_members gm on gm.group_id = c.group_id and gm.user_id = target
    cross join lateral (
      select s.user_id, sum(s.score) as points
      from scans s join group_members m on m.group_id = c.group_id and m.user_id = s.user_id
      where s.status = 'scored' and scan_counts_for_crew(s.counts_for_group, c.group_id)
        and s.created_at >= c.starts_at and s.created_at < c.ends_at
      group by s.user_id
    ) totals
    where c.ends_at <= now() and coalesce(c.round_kind, 'timed') <> 'ongoing'
    group by c.id, c.ends_at
    having max(totals.points) filter (where totals.user_id = target) is not null
       and max(totals.points) filter (where totals.user_id = target) = max(totals.points)
  ),
  tips as (
    select t.decided_at, row_number() over (order by t.decided_at) as n
    from map_tips t where t.user_id = target and t.outcome = 'confirmed'
  ),
  earned as (
    select 'clean_split'::text as badge, (select min(sc.created_at) from scored sc where sc.score >= 85) as at
    union all select 'perfect_split', (select min(sc.created_at) from scored sc where sc.score = 100)
    union all select 'hat_trick', (select min(sc.created_at) from scored sc where sc.score >= 85 and sc.prev1 >= 85 and sc.prev2 >= 85)
    union all select 'five_bars', (select gb.first_good from good_bars gb order by gb.first_good offset 4 limit 1)
    union all select 'crowned', (select min(h.held_since) from bar_crown_holders() h where h.user_id = target)
    -- Feedback round 6
    union all select 'abroad', (select c.first_at from countries c order by c.first_at offset 1 limit 1)
    union all select 'st_patricks', (select min(sc.created_at) from scored sc
                                     where extract(month from sc.local_at) = 3 and extract(day from sc.local_at) = 17)
    union all select 'sunday_session', (select min(sc.created_at) from scored sc where extract(isodow from sc.local_at) = 7)
    union all select 'explorer', (select ab.first_at from any_bars ab order by ab.first_at offset 9 limit 1)
    union all select 'clean_25', (select cl.created_at from clean cl where cl.n = 25)
    union all select 'clean_50', (select cl.created_at from clean cl where cl.n = 50)
    union all select 'clean_100', (select cl.created_at from clean cl where cl.n = 100)
    union all select 'round_winner', (select w.ends_at from wins w where w.n = 1)
    union all select 'dynasty', (select w.ends_at from wins w where w.n = 3)
    union all select 'scout', (select t.decided_at from tips t where t.n = 1)
    union all select 'pathfinder', (select t.decided_at from tips t where t.n = 5)
    union all select 'cartographer', (select t.decided_at from tips t where t.n = 10)
  )
  select e.badge, e.at from earned e where e.at is not null order by e.at;
end;
$$;

create or replace function public.admin_round_standings(actor uuid, competition_id uuid)
returns table (user_id uuid, username text, display_name text, avatar_color text, points int, perfect_count int,
               best_score int, split_count int, rank int)
language plpgsql
stable
security definer
set search_path = public
as $$
#variable_conflict use_column
declare
  comp competitions;
begin
  perform require_staff(actor, 'view');
  select * into comp from competitions c where c.id = admin_round_standings.competition_id;
  if not found then
    raise exception 'not_found' using errcode = 'P0002';
  end if;
  return query
  with stats as (
    select m.user_id, sum(s.score)::int as points, count(*) filter (where s.score = 100)::int as perfect_count,
           max(s.score)::int as best_score, count(s.id)::int as split_count
    from group_members m
    left join scans s on s.user_id = m.user_id and s.status = 'scored'
                     and scan_counts_for_crew(s.counts_for_group, comp.group_id)
                     and s.created_at >= comp.starts_at and s.created_at < comp.ends_at
    where m.group_id = comp.group_id
    group by m.user_id
  )
  select st.user_id, p.username, p.display_name, p.avatar_color, st.points, st.perfect_count, st.best_score,
         st.split_count,
         (rank() over (order by st.points desc nulls last, st.perfect_count desc, st.best_score desc nulls last))::int
  from stats st join profiles p on p.id = st.user_id
  order by 9, 3;
end;
$$;

-- ---------------------------------------------------------------------------
-- Crowns: still at-bar only, and a split meant for one crew only counts in that crew
-- ---------------------------------------------------------------------------

create or replace function public.crew_crown_holders()
returns table (group_id uuid, bar_id uuid, user_id uuid, score int, scan_id uuid, held_since timestamptz)
language sql
stable
security definer
set search_path = public
as $$
  select distinct on (gm.group_id, s.bar_id) gm.group_id, s.bar_id, s.user_id, s.score, s.id, s.created_at
  from group_members gm
  join scans s on s.user_id = gm.user_id
  where s.status = 'scored' and s.at_bar and s.bar_id is not null
    and scan_counts_for_crew(s.counts_for_group, gm.group_id)
    and (select count(*) from group_members c where c.group_id = gm.group_id) >= 2
  order by gm.group_id, s.bar_id, s.score desc, s.created_at, s.id;
$$;

-- ---------------------------------------------------------------------------
-- Choosing the crew a split counts for
-- ---------------------------------------------------------------------------

-- for_group null = all my crews. Own scored splits only. Errors: not_found, not_a_member.
create function public.set_scan_crew(scan_id uuid, group_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  uid uuid := require_uid();
  target scans;
begin
  select * into target from scans s where s.id = set_scan_crew.scan_id and s.user_id = uid for update;
  if not found or target.status <> 'scored' then
    raise exception 'not_found' using errcode = 'P0002';
  end if;
  if set_scan_crew.group_id is not null and not exists (
    select 1 from group_members m where m.group_id = set_scan_crew.group_id and m.user_id = uid
  ) then
    raise exception 'not_a_member' using errcode = '42501';
  end if;
  update scans s set counts_for_group = set_scan_crew.group_id where s.id = target.id;
end;
$$;

revoke execute on function public.set_scan_crew(uuid, uuid) from public, anon;
grant execute on function public.set_scan_crew(uuid, uuid) to authenticated;

-- Leaving a crew (or being removed): your splits meant for it count for all your crews again.
create function public.group_members_after_delete_scan_crew()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  update scans s set counts_for_group = null
  where s.user_id = old.user_id and s.counts_for_group = old.group_id;
  return null;
end;
$$;

revoke execute on function public.group_members_after_delete_scan_crew() from public, anon, authenticated;

create trigger group_members_after_delete_scan_crew
after delete on public.group_members
for each row execute function public.group_members_after_delete_scan_crew();

-- ---------------------------------------------------------------------------
-- Portal: founders change "Counts for" in the split's Edit dialog
-- ---------------------------------------------------------------------------

-- fields gains counts_for_group ('' = all crews; must be a crew the person is in, else not_a_member).
create or replace function public.admin_update_scan(actor uuid, scan_id uuid, fields jsonb, reason text)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  old scans;
  new_row scans;
  b bars;
  changes jsonb := '{}'::jsonb;
  k text;
begin
  perform require_staff(actor, 'manage');
  perform require_reason(reason);
  select * into old from scans s where s.id = scan_id for update;
  if not found then
    raise exception 'not_found' using errcode = 'P0002';
  end if;
  new_row := old;
  if fields ? 'bar_id' then
    new_row.bar_id := nullif(fields ->> 'bar_id', '')::uuid;
    if new_row.bar_id is null then
      new_row.distance_to_bar_m := null;
      new_row.at_bar := false;
    else
      select * into b from bars x where x.id = new_row.bar_id;
      if b.id is null then
        raise exception 'not_found' using errcode = 'P0002';
      end if;
      new_row.distance_to_bar_m := case when old.lat is not null then haversine_m(old.lat, old.lng, b.lat, b.lng) end;
    end if;
  end if;
  if fields ? 'at_bar' then new_row.at_bar := (fields ->> 'at_bar')::boolean and new_row.bar_id is not null; end if;
  if new_row.status <> 'scored' then new_row.at_bar := false; end if;
  if fields ? 'counts_for_group' then
    new_row.counts_for_group := nullif(fields ->> 'counts_for_group', '')::uuid;
    if new_row.counts_for_group is not null and not exists (
      select 1 from group_members m where m.group_id = new_row.counts_for_group and m.user_id = old.user_id
    ) then
      raise exception 'not_a_member' using errcode = '42501';
    end if;
  end if;
  if fields ? 'created_at' then
    new_row.created_at := (fields ->> 'created_at')::timestamptz;
    if new_row.created_at > now() + interval '5 minutes' then
      raise exception 'invalid_scan' using errcode = 'P0001';
    end if;
    new_row.night_key := ((new_row.created_at at time zone new_row.timezone) - interval '6 hours')::date;
  end if;
  foreach k in array array['bar_id', 'at_bar', 'counts_for_group', 'created_at', 'night_key'] loop
    if to_jsonb(old) -> k is distinct from to_jsonb(new_row) -> k then
      changes := changes || jsonb_build_object(k, jsonb_build_array(to_jsonb(old) -> k, to_jsonb(new_row) -> k));
    end if;
  end loop;
  if changes = '{}'::jsonb then
    return;
  end if;
  update scans s
  set bar_id = new_row.bar_id, at_bar = new_row.at_bar, distance_to_bar_m = new_row.distance_to_bar_m,
      created_at = new_row.created_at, night_key = new_row.night_key, counts_for_group = new_row.counts_for_group
  where s.id = scan_id;
  perform log_admin_action(actor, 'scan.update', 'scan', scan_id::text, coalesce('@' || username_of(old.user_id), 'scan'),
                           reason, changes);
end;
$$;

revoke execute on function public.admin_update_scan(uuid, uuid, jsonb, text) from public, anon, authenticated;
grant execute on function public.admin_update_scan(uuid, uuid, jsonb, text) to service_role;
revoke execute on function public.crew_crown_holders() from public, anon, authenticated;
revoke execute on function public.start_due_rounds(uuid) from public, anon, authenticated;
revoke execute on function public.admin_round_standings(uuid, uuid) from public, anon, authenticated;
grant execute on function public.admin_round_standings(uuid, uuid) to service_role;
