-- Feedback round 7 (Rens, 21 Nov 2026; Wouter's decisions of 23 Nov 2026).
--
-- 1. A round only counts splits made after the member joined the crew: someone joining mid-round no longer brings
--    the splits they made before joining. competition_standings (and group_past_competitions, which reads it),
--    admin_round_standings (portal), start_due_rounds (which periods are kept) and the Round Winner / Dynasty wins
--    in profile_badges all add `s.created_at >= m.joined_at`. Otherwise copied unchanged from 20261120120000.
-- 2. follow_requests() also returns follow_status (your own follow of each requester), so the app can show
--    "Follow back" right after Accept. Following back is still a request (Wouter).
-- 3. The global leaderboard: everyone, total points per calendar month (Amsterdam time), at a bar or not, for any
--    crew. profiles.on_global_leaderboard (default on) lets someone hide; suspended accounts are left out, and
--    blocks hide people both ways (ranks keep their gaps, so everyone sees the same numbers).

-- ---------------------------------------------------------------------------
-- 1. Rounds count splits from when you joined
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
    select m.user_id, m.joined_at
    from group_members m
    where m.group_id = comp.group_id
  ),
  -- Counted scans: scored (at a bar or not, since 20 Nov 2026), meant for this crew or for all crews,
  -- inside [starts_at, ends_at), and made after the member joined the crew (23 Nov 2026).
  counted as (
    select s.user_id, s.night_key, s.score
    from scans s
    join members m on m.user_id = s.user_id
    where s.status = 'scored'
      and scan_counts_for_crew(s.counts_for_group, comp.group_id)
      and s.created_at >= comp.starts_at
      and s.created_at < comp.ends_at
      and s.created_at >= m.joined_at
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
          and s.created_at >= m.joined_at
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
        and s.created_at >= m.joined_at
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
                     and s.created_at >= m.joined_at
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
-- 2. Follow requests know whether you follow them already
-- ---------------------------------------------------------------------------

drop function public.follow_requests();
create function public.follow_requests()
returns table (id uuid, username text, display_name text, avatar_color text, avatar_path text, requested_at timestamptz,
               follow_status text)
language sql
stable
security definer
set search_path = public
as $$
  select p.id, p.username, p.display_name, p.avatar_color, p.avatar_path, f.created_at,
         follow_status_of(f.followee_id, p.id)
  from follows f
  join profiles p on p.id = f.follower_id
  where f.followee_id = require_uid() and f.status = 'pending'
    and not is_blocked_between(f.followee_id, f.follower_id)
  order by f.created_at desc;
$$;
revoke execute on function public.follow_requests() from public, anon;
grant execute on function public.follow_requests() to authenticated;

-- ---------------------------------------------------------------------------
-- 3. Global leaderboard
-- ---------------------------------------------------------------------------

alter table public.profiles add column on_global_leaderboard boolean not null default true;
grant update (on_global_leaderboard) on public.profiles to authenticated;

-- The top 100 of a month plus your own row when you're further down. month_start = the 1st of a month (null = this
-- month, Amsterdam time), at most 24 months back. Ties: the higher best split, then who reached their total first.
create function public.global_leaderboard(month_start date default null)
returns table (rank int, user_id uuid, username text, display_name text, avatar_color text, avatar_path text,
               points int, split_count int, best_score int, is_me boolean)
language plpgsql
stable
security definer
set search_path = public
as $$
#variable_conflict use_column
declare
  uid uuid := require_uid();
  this_month date := date_trunc('month', now() at time zone 'Europe/Amsterdam')::date;
  m date := coalesce(global_leaderboard.month_start, this_month);
  lo timestamptz;
  hi timestamptz;
begin
  if m <> date_trunc('month', m)::date or m > this_month or m < (this_month - interval '24 months')::date then
    raise exception 'invalid_month' using errcode = 'P0001';
  end if;
  lo := m::timestamp at time zone 'Europe/Amsterdam';
  hi := (m + interval '1 month')::timestamp at time zone 'Europe/Amsterdam';

  return query
  with totals as (
    select s.user_id, sum(s.score)::int as points, count(*)::int as split_count, max(s.score)::int as best_score,
           max(s.created_at) as reached_at
    from scans s
    join profiles p on p.id = s.user_id
    where s.status = 'scored' and s.created_at >= lo and s.created_at < hi
      and p.on_global_leaderboard and not is_suspended(p.id)
    group by s.user_id
  ),
  ranked as (
    select t.*, (rank() over (order by t.points desc, t.best_score desc, t.reached_at))::int as rnk
    from totals t
  )
  select r.rnk, r.user_id, p.username, p.display_name, p.avatar_color, p.avatar_path, r.points, r.split_count,
         r.best_score, r.user_id = uid
  from ranked r
  join profiles p on p.id = r.user_id
  where (r.rnk <= 100 or r.user_id = uid)
    and (r.user_id = uid or not is_blocked_between(uid, r.user_id))
  order by r.rnk, p.username;
end;
$$;
revoke execute on function public.global_leaderboard(date) from public, anon;
grant execute on function public.global_leaderboard(date) to authenticated;

-- The portal's copy (Numbers page): no blocks, no "me".
create function public.admin_global_leaderboard(actor uuid, month_start date default null)
returns table (rank int, user_id uuid, username text, display_name text, points int, split_count int, best_score int)
language plpgsql
stable
security definer
set search_path = public
as $$
#variable_conflict use_column
declare
  this_month date := date_trunc('month', now() at time zone 'Europe/Amsterdam')::date;
  m date := coalesce(admin_global_leaderboard.month_start, this_month);
  lo timestamptz := m::timestamp at time zone 'Europe/Amsterdam';
  hi timestamptz := (m + interval '1 month')::timestamp at time zone 'Europe/Amsterdam';
begin
  perform require_staff(actor, 'view');
  return query
  with totals as (
    select s.user_id, sum(s.score)::int as points, count(*)::int as split_count, max(s.score)::int as best_score,
           max(s.created_at) as reached_at
    from scans s
    join profiles p on p.id = s.user_id
    where s.status = 'scored' and s.created_at >= lo and s.created_at < hi
      and p.on_global_leaderboard and not is_suspended(p.id)
    group by s.user_id
  )
  select (rank() over (order by t.points desc, t.best_score desc, t.reached_at))::int, t.user_id, p.username,
         p.display_name, t.points, t.split_count, t.best_score
  from totals t join profiles p on p.id = t.user_id
  order by 1, 3
  limit 100;
end;
$$;
revoke execute on function public.admin_global_leaderboard(uuid, date) from public, anon, authenticated;
grant execute on function public.admin_global_leaderboard(uuid, date) to service_role;
