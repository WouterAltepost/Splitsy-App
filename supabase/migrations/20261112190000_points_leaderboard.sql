-- Feedback 2026-11-12: a crew's leaderboard ranks on a points total, not an average.
--
-- points = the sum of a member's best `top_n` nightly bests in the round (the best split of each night,
-- at most top_n nights: week 3, two weeks 4, month 5). Each night counts once and the number of nights is
-- capped, so more pints in a night or more nights out never add points beyond that: the total rewards the
-- quality of the splits, not the quantity.
--
-- Ranking: points desc, then perfect_count desc, then best_score desc. `qualified` (nights >= min_nights) is
-- still returned for older app builds but no longer ranks: fewer nights already means fewer points.
-- `average` stays too, for older app builds. group_past_competitions' winners gain `points`.

drop function public.competition_standings(uuid);

create function public.competition_standings(competition_id uuid)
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
  nightly_best as (
    select c.user_id, c.night_key, max(c.score) as best
    from counted c
    group by c.user_id, c.night_key
  ),
  ranked_nights as (
    select n.user_id, n.best,
           row_number() over (partition by n.user_id order by n.best desc, n.night_key) as night_rank
    from nightly_best n
  ),
  night_stats as (
    select r.user_id,
           count(*)::int as nights,
           avg(r.best) filter (where r.night_rank <= comp.top_n)::numeric as average,
           (sum(r.best) filter (where r.night_rank <= comp.top_n))::int as points
    from ranked_nights r
    group by r.user_id
  ),
  scan_stats as (
    select c.user_id,
           count(*) filter (where c.score = 100)::int as perfect_count,
           max(c.score)::int as best_score,
           count(*)::int as split_count
    from counted c
    group by c.user_id
  ),
  per_member as (
    select m.user_id,
           coalesce(ns.nights, 0) as nights,
           ns.average,
           ns.points,
           coalesce(ns.nights, 0) >= comp.min_nights as qualified,
           coalesce(ss.perfect_count, 0) as perfect_count,
           ss.best_score,
           coalesce(ss.split_count, 0) as split_count
    from members m
    left join night_stats ns on ns.user_id = m.user_id
    left join scan_stats ss on ss.user_id = m.user_id
  )
  select pm.user_id,
         p.username,
         p.display_name,
         p.avatar_color,
         p.avatar_path,
         least(pm.nights, comp.top_n)::int,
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

revoke execute on function public.competition_standings(uuid) from public, anon;
grant execute on function public.competition_standings(uuid) to authenticated;

-- Winners carry their points. Same columns as before, so a plain replace.
create or replace function public.group_past_competitions(for_group uuid)
returns table (
  id            uuid,
  group_id      uuid,
  title         text,
  prize_text    text,
  starts_at     timestamptz,
  ends_at       timestamptz,
  top_n         int,
  min_nights    int,
  created_by    uuid,
  created_at    timestamptz,
  round_number  int,
  winners       jsonb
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
  select c.id, c.group_id, c.title, c.prize_text, c.starts_at, c.ends_at,
         c.top_n, c.min_nights, c.created_by, c.created_at, c.round_number,
         coalesce((
           select jsonb_agg(jsonb_build_object(
                    'user_id', s.user_id,
                    'username', s.username,
                    'display_name', s.display_name,
                    'avatar_color', s.avatar_color,
                    'avatar_path', s.avatar_path,
                    'average', s.average,
                    'points', s.points,
                    'qualified', s.qualified
                  ) order by s.display_name, s.user_id)
           from competition_standings(c.id) s
           where s.rank = 1 and s.points is not null
         ), '[]'::jsonb)
  from competitions c
  where c.group_id = for_group
    and c.ends_at <= now()
  order by c.ends_at desc
  limit 20;
end;
$$;
