-- RPCs called by the app. Reference: docs/API.md.
--
-- Errors are raised with a stable snake_case message the app maps to copy:
--   errcode 42501 (HTTP 403): not_authenticated, not_a_member, not_group_owner, not_allowed
--   errcode P0001 (HTTP 400): everything else (see each function)

-- ---------------------------------------------------------------------------
-- Groups
-- ---------------------------------------------------------------------------

create function public.create_group(name text, emoji text)
returns public.groups
language plpgsql
security definer
set search_path = public
as $$
declare
  uid uuid := require_profile();
  clean_name text := btrim(create_group.name);
  clean_emoji text := btrim(create_group.emoji);
  created groups;
begin
  if clean_name is null or char_length(clean_name) not between 1 and 30 then
    raise exception 'invalid_group_name' using errcode = 'P0001';
  end if;
  if clean_emoji is null or char_length(clean_emoji) not between 1 and 16 then
    raise exception 'invalid_emoji' using errcode = 'P0001';
  end if;

  insert into groups (name, emoji, invite_code, created_by)
  values (clean_name, clean_emoji, generate_invite_code(), uid)
  returning * into created;

  insert into group_members (group_id, user_id, role)
  values (created.id, uid, 'owner');

  return created;
end;
$$;

-- What the join confirmation sheet shows before joining. No rows if the code is unknown.
create function public.group_preview_by_code(code text)
returns table (id uuid, name text, emoji text, member_count int, is_member boolean)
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
  select g.id, g.name, g.emoji,
         (select count(*)::int from group_members m where m.group_id = g.id),
         exists (select 1 from group_members m where m.group_id = g.id and m.user_id = uid)
  from groups g
  where g.invite_code = upper(regexp_replace(group_preview_by_code.code, '\s', '', 'g'));
end;
$$;

-- Joins the group with this code. Idempotent: an existing member just gets the group back.
create function public.join_group_by_code(code text)
returns public.groups
language plpgsql
security definer
set search_path = public
as $$
declare
  max_members constant int := 20;
  uid uuid := require_profile();
  target groups;
  member_count int;
begin
  -- Lock the group row so concurrent joins can't overshoot the member limit.
  select * into target
  from groups g
  where g.invite_code = upper(regexp_replace(join_group_by_code.code, '\s', '', 'g'))
  for update;

  if not found then
    raise exception 'invalid_invite_code' using errcode = 'P0001';
  end if;

  if exists (select 1 from group_members m where m.group_id = target.id and m.user_id = uid) then
    return target;
  end if;

  select count(*) into member_count from group_members m where m.group_id = target.id;
  if member_count >= max_members then
    raise exception 'group_full' using errcode = 'P0001';
  end if;

  insert into group_members (group_id, user_id) values (target.id, uid);
  return target;
end;
$$;

-- Owner transfer and deleting an empty group happen in the group_members trigger.
create function public.leave_group(group_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  uid uuid := require_uid();
begin
  delete from group_members m
  where m.group_id = leave_group.group_id and m.user_id = uid;

  if not found then
    raise exception 'not_a_member' using errcode = '42501';
  end if;
end;
$$;

create function public.remove_member(group_id uuid, user_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  uid uuid := require_uid();
begin
  if not is_group_owner(remove_member.group_id) then
    raise exception 'not_group_owner' using errcode = '42501';
  end if;
  if remove_member.user_id = uid then
    raise exception 'cannot_remove_self' using errcode = 'P0001';
  end if;

  delete from group_members m
  where m.group_id = remove_member.group_id and m.user_id = remove_member.user_id;

  if not found then
    raise exception 'member_not_found' using errcode = 'P0001';
  end if;
end;
$$;

create function public.regenerate_invite_code(group_id uuid)
returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  new_code text;
begin
  perform require_uid();
  if not is_group_owner(regenerate_invite_code.group_id) then
    raise exception 'not_group_owner' using errcode = '42501';
  end if;

  update groups g
  set invite_code = generate_invite_code()
  where g.id = regenerate_invite_code.group_id
  returning g.invite_code into new_code;

  return new_code;
end;
$$;

-- ---------------------------------------------------------------------------
-- Bars
-- ---------------------------------------------------------------------------

create function public.bars_in_bounds(min_lat double precision, min_lng double precision,
                                      max_lat double precision, max_lng double precision)
returns setof public.bars
language sql
stable
set search_path = public
as $$
  select b.*
  from bars b
  where b.lat between bars_in_bounds.min_lat and bars_in_bounds.max_lat
    and b.lng between bars_in_bounds.min_lng and bars_in_bounds.max_lng
  order by (b.status = 'confirmed') desc, b.created_at desc
  limit 500;
$$;

create type public.nearby_bar as (
  id            uuid,
  name          text,
  address       text,
  lat           double precision,
  lng           double precision,
  status        text,
  confirmed_at  timestamptz,
  created_by    uuid,
  created_at    timestamptz,
  distance_m    double precision
);

create function public.nearest_bars(lat double precision, lng double precision,
                                    radius_m double precision default 150,
                                    max_results int default 5)
returns setof public.nearby_bar
language sql
stable
set search_path = public
as $$
  with params as (
    select least(greatest(coalesce(nearest_bars.radius_m, 150), 1), 50000) as radius,
           least(greatest(coalesce(nearest_bars.max_results, 5), 1), 50) as max_rows
  ),
  candidates as (
    select b.*, haversine_m(nearest_bars.lat, nearest_bars.lng, b.lat, b.lng) as distance_m
    from bars b, params p
    -- Cheap latitude prefilter (1 degree of latitude is about 111 km) before the exact distance.
    where b.lat between nearest_bars.lat - p.radius / 111000.0 and nearest_bars.lat + p.radius / 111000.0
  )
  select row(c.id, c.name, c.address, c.lat, c.lng, c.status, c.confirmed_at,
             c.created_by, c.created_at, c.distance_m)::nearby_bar
  from candidates c, params p
  where c.distance_m <= p.radius
  order by c.distance_m
  limit (select max_rows from params);
$$;

-- Adds an unconfirmed bar. If a bar with the same name (case-insensitive) exists
-- within 30 m, returns that bar instead of creating a duplicate.
create function public.add_bar(name text, address text, lat double precision, lng double precision)
returns public.bars
language plpgsql
security definer
set search_path = public
as $$
declare
  dedupe_radius_m constant double precision := 30;
  uid uuid := require_profile();
  clean_name text := btrim(regexp_replace(add_bar.name, '\s+', ' ', 'g'));
  clean_address text := nullif(btrim(add_bar.address), '');
  existing bars;
  created bars;
begin
  if clean_name is null or char_length(clean_name) not between 1 and 120 then
    raise exception 'invalid_bar_name' using errcode = 'P0001';
  end if;
  if add_bar.lat is null or add_bar.lng is null
     or add_bar.lat not between -90 and 90 or add_bar.lng not between -180 and 180 then
    raise exception 'invalid_coordinates' using errcode = 'P0001';
  end if;

  -- Serialize concurrent adds of the same name so dedupe can't race.
  perform pg_advisory_xact_lock(hashtext('add_bar:' || lower(clean_name)));

  select b.* into existing
  from bars b
  where lower(b.name) = lower(clean_name)
    and b.lat between add_bar.lat - 0.001 and add_bar.lat + 0.001
    and haversine_m(add_bar.lat, add_bar.lng, b.lat, b.lng) <= dedupe_radius_m
  order by haversine_m(add_bar.lat, add_bar.lng, b.lat, b.lng)
  limit 1;

  if found then
    return existing;
  end if;

  insert into bars (name, address, lat, lng, created_by)
  values (clean_name, left(clean_address, 300), add_bar.lat, add_bar.lng, uid)
  returning * into created;

  return created;
end;
$$;

-- "Your crew's best here": the best scored at-bar scan per person, for the caller
-- and everyone who shares a group with them, top 3 people. Runs as the caller,
-- so the scans RLS policy decides who counts as crew.
create function public.bar_crew_highlights(bar_id uuid)
returns table (
  scan_id       uuid,
  user_id       uuid,
  username      text,
  display_name  text,
  avatar_color  text,
  score         int,
  tier          text,
  mode          text,
  photo_path    text,
  created_at    timestamptz
)
language sql
stable
set search_path = public
as $$
  with best_per_person as (
    select distinct on (s.user_id)
           s.id, s.user_id, s.score, s.tier, s.mode, s.photo_path, s.created_at
    from scans s
    where s.bar_id = bar_crew_highlights.bar_id
      and s.status = 'scored'
      and s.at_bar
    order by s.user_id, s.score desc, s.created_at
  )
  select b.id, b.user_id, p.username, p.display_name, p.avatar_color,
         b.score, b.tier, b.mode, b.photo_path, b.created_at
  from best_per_person b
  join profiles p on p.id = b.user_id
  order by b.score desc, b.created_at
  limit 3;
$$;

-- ---------------------------------------------------------------------------
-- Competitions
-- ---------------------------------------------------------------------------

create function public.create_competition(
  group_id    uuid,
  title       text,
  prize_text  text,
  ends_at     timestamptz,
  starts_at   timestamptz default null,
  top_n       int default 5,
  min_nights  int default 3
)
returns public.competitions
language plpgsql
security definer
set search_path = public
as $$
declare
  uid uuid := require_profile();
  start_time timestamptz := coalesce(create_competition.starts_at, now());
  created competitions;
begin
  if not is_group_member(create_competition.group_id) then
    raise exception 'not_a_member' using errcode = '42501';
  end if;
  if start_time < now() - interval '5 minutes' then
    raise exception 'starts_in_past' using errcode = 'P0001';
  end if;
  if create_competition.ends_at is null or create_competition.ends_at <= start_time then
    raise exception 'ends_before_start' using errcode = 'P0001';
  end if;
  if create_competition.top_n is null or create_competition.top_n not between 1 and 10 then
    raise exception 'invalid_top_n' using errcode = 'P0001';
  end if;
  if create_competition.min_nights is null
     or create_competition.min_nights not between 1 and create_competition.top_n then
    raise exception 'invalid_min_nights' using errcode = 'P0001';
  end if;

  -- Serialize competition creation per group.
  perform 1 from groups g where g.id = create_competition.group_id for update;

  if exists (
    select 1 from competitions c
    where c.group_id = create_competition.group_id and c.ends_at > now()
  ) then
    raise exception 'competition_already_active' using errcode = 'P0001';
  end if;

  begin
    insert into competitions (group_id, title, prize_text, starts_at, ends_at, top_n, min_nights, created_by)
    values (create_competition.group_id, btrim(create_competition.title), btrim(create_competition.prize_text),
            start_time, create_competition.ends_at, create_competition.top_n,
            create_competition.min_nights, uid)
    returning * into created;
  exception
    when exclusion_violation then
      -- Only possible when starts_at reaches back into a competition that just ended.
      raise exception 'competition_already_active' using errcode = 'P0001';
    when check_violation then
      raise exception 'invalid_competition' using errcode = 'P0001';
  end;

  return created;
end;
$$;

-- Leaderboard per docs/SPEC.md section 5.5. One row per current group member.
create function public.competition_standings(competition_id uuid)
returns table (
  user_id         uuid,
  username        text,
  display_name    text,
  avatar_color    text,
  nights_counted  int,
  average         double precision,
  qualified       boolean,
  perfect_count   int,
  best_score      int,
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
    select n.user_id,
           count(*)::int as nights,
           (select avg(r.best)::numeric
            from ranked_nights r
            where r.user_id = n.user_id and r.night_rank <= comp.top_n) as average
    from nightly_best n
    group by n.user_id
  ),
  scan_stats as (
    select c.user_id,
           count(*) filter (where c.score = 100)::int as perfect_count,
           max(c.score)::int as best_score
    from counted c
    group by c.user_id
  ),
  per_member as (
    select m.user_id,
           coalesce(ns.nights, 0) as nights,
           ns.average,
           coalesce(ns.nights, 0) >= comp.min_nights as qualified,
           coalesce(ss.perfect_count, 0) as perfect_count,
           ss.best_score
    from members m
    left join night_stats ns on ns.user_id = m.user_id
    left join scan_stats ss on ss.user_id = m.user_id
  )
  select pm.user_id,
         p.username,
         p.display_name,
         p.avatar_color,
         least(pm.nights, comp.top_n)::int,
         round(pm.average, 2)::double precision,
         pm.qualified,
         pm.perfect_count,
         pm.best_score,
         (rank() over (
           order by pm.qualified desc,
                    pm.average desc nulls last,
                    pm.perfect_count desc,
                    pm.best_score desc nulls last
         ))::int
  from per_member pm
  join profiles p on p.id = pm.user_id
  order by 10, p.display_name, pm.user_id;
end;
$$;

-- ---------------------------------------------------------------------------
-- Profile
-- ---------------------------------------------------------------------------

-- Stats over all scored scans (at a bar or not). Allowed for yourself or a crew mate.
create function public.profile_stats(user_id uuid)
returns table (
  best_score      int,
  perfect_count   int,
  recent_average  double precision,
  scored_count    int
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
  )
  select (select max(s.score)::int from scored s),
         (select count(*)::int from scored s where s.score = 100),
         (select round(avg(r.score)::numeric, 2)::double precision from recent r),
         (select count(*)::int from scored s);
end;
$$;

-- ---------------------------------------------------------------------------
-- Privileges: only signed-in users may call the RPCs.
-- ---------------------------------------------------------------------------

revoke execute on all functions in schema public from public, anon;

grant execute on function public.create_group(text, text) to authenticated;
grant execute on function public.group_preview_by_code(text) to authenticated;
grant execute on function public.join_group_by_code(text) to authenticated;
grant execute on function public.leave_group(uuid) to authenticated;
grant execute on function public.remove_member(uuid, uuid) to authenticated;
grant execute on function public.regenerate_invite_code(uuid) to authenticated;
grant execute on function public.bars_in_bounds(double precision, double precision, double precision, double precision) to authenticated;
grant execute on function public.nearest_bars(double precision, double precision, double precision, int) to authenticated;
grant execute on function public.add_bar(text, text, double precision, double precision) to authenticated;
grant execute on function public.bar_crew_highlights(uuid) to authenticated;
grant execute on function public.create_competition(uuid, text, text, timestamptz, timestamptz, int, int) to authenticated;
grant execute on function public.competition_standings(uuid) to authenticated;
grant execute on function public.profile_stats(uuid) to authenticated;
