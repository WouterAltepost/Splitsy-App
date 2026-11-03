-- Feedback round 2 (2026-11-04): profile photos, crew photos, a simpler crew page and richer profile stats.
-- Reference: docs/API.md, SPEC 4.4 and 4.7.
--
-- - profiles.avatar_path / groups.photo_path: storage keys in two new private buckets. A new upload always gets a
--   new file name, so a key never changes content and the app can cache photos by key.
-- - competition_standings gains avatar_path and split_count (counted splits in the round, shown on the crew page;
--   never used for ranking).
-- - profile_stats gains all_time_average and bar_count. The skill level still uses the last 10 splits.
-- - profile_split_history and profile_bars feed the profile charts and "Your bars".

-- ---------------------------------------------------------------------------
-- Photo columns
-- ---------------------------------------------------------------------------

alter table public.profiles
  add column avatar_path text
    check (avatar_path is null
           or (split_part(avatar_path, '/', 1) = id::text and avatar_path ~ '^[0-9a-f-]{36}/[0-9a-f-]{36}\.jpg$'));

grant update (avatar_path) on public.profiles to authenticated;

alter table public.groups
  add column photo_path text
    check (photo_path is null
           or (split_part(photo_path, '/', 1) = id::text and photo_path ~ '^[0-9a-f-]{36}/[0-9a-f-]{36}\.jpg$'));

-- ---------------------------------------------------------------------------
-- Buckets
-- ---------------------------------------------------------------------------

-- Keys: "<user_id>/<uuid>.jpg". Profiles are readable by every signed-in user, so their photos are too.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('avatars', 'avatars', false, 2097152, array['image/jpeg'])
on conflict (id) do update
set public = excluded.public,
    file_size_limit = excluded.file_size_limit,
    allowed_mime_types = excluded.allowed_mime_types;

create policy "avatars_insert_own_folder" on storage.objects
  for insert to authenticated
  with check (bucket_id = 'avatars' and (storage.foldername(name))[1] = (select auth.uid())::text);

create policy "avatars_select_authenticated" on storage.objects
  for select to authenticated
  using (bucket_id = 'avatars');

create policy "avatars_delete_own_folder" on storage.objects
  for delete to authenticated
  using (bucket_id = 'avatars' and (storage.foldername(name))[1] = (select auth.uid())::text);

-- Keys: "<group_id>/<uuid>.jpg". Members see the photo; only the owner uploads or removes one.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('crew-photos', 'crew-photos', false, 2097152, array['image/jpeg'])
on conflict (id) do update
set public = excluded.public,
    file_size_limit = excluded.file_size_limit,
    allowed_mime_types = excluded.allowed_mime_types;

create policy "crew_photos_insert_owner" on storage.objects
  for insert to authenticated
  with check (bucket_id = 'crew-photos' and public.is_group_owner(public.uuid_or_null((storage.foldername(name))[1])));

create policy "crew_photos_select_member" on storage.objects
  for select to authenticated
  using (bucket_id = 'crew-photos' and public.is_group_member(public.uuid_or_null((storage.foldername(name))[1])));

create policy "crew_photos_delete_owner" on storage.objects
  for delete to authenticated
  using (bucket_id = 'crew-photos' and public.is_group_owner(public.uuid_or_null((storage.foldername(name))[1])));

-- The owner sets or clears the crew photo. The file must already be in the crew's folder.
create function public.set_crew_photo(for_group uuid, photo_path text)
returns void
language plpgsql
security definer
set search_path = public
as $$
#variable_conflict use_column
begin
  perform require_uid();
  if not is_group_owner(for_group) then
    raise exception 'not_owner' using errcode = '42501';
  end if;
  if set_crew_photo.photo_path is not null and not exists (
    select 1 from storage.objects o where o.bucket_id = 'crew-photos' and o.name = set_crew_photo.photo_path
  ) then
    raise exception 'photo_missing' using errcode = '22023';
  end if;
  update groups g set photo_path = set_crew_photo.photo_path where g.id = for_group;
end;
$$;

revoke execute on function public.set_crew_photo(uuid, text) from public, anon;
grant execute on function public.set_crew_photo(uuid, text) to authenticated;

-- ---------------------------------------------------------------------------
-- Standings: avatar and split count
-- ---------------------------------------------------------------------------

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
           max(c.score)::int as best_score,
           count(*)::int as split_count
    from counted c
    group by c.user_id
  ),
  per_member as (
    select m.user_id,
           coalesce(ns.nights, 0) as nights,
           ns.average,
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
         pm.qualified,
         pm.perfect_count,
         pm.best_score,
         pm.split_count,
         (rank() over (
           order by pm.qualified desc,
                    pm.average desc nulls last,
                    pm.perfect_count desc,
                    pm.best_score desc nulls last
         ))::int
  from per_member pm
  join profiles p on p.id = pm.user_id
  order by 12, p.display_name, pm.user_id;
end;
$$;

revoke execute on function public.competition_standings(uuid) from public, anon;
grant execute on function public.competition_standings(uuid) to authenticated;

-- Past winners carry their photo too. Same columns as before, so a plain replace.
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
                    'qualified', s.qualified
                  ) order by s.display_name, s.user_id)
           from competition_standings(c.id) s
           where s.rank = 1 and s.average is not null
         ), '[]'::jsonb)
  from competitions c
  where c.group_id = for_group
    and c.ends_at <= now()
  order by c.ends_at desc
  limit 20;
end;
$$;

-- ---------------------------------------------------------------------------
-- Profile stats: all-time average and bars
-- ---------------------------------------------------------------------------

drop function public.profile_stats(uuid);

create function public.profile_stats(user_id uuid)
returns table (
  best_score        int,
  perfect_count     int,
  recent_average    double precision,
  all_time_average  double precision,
  scored_count      int,
  bar_count         int,
  skill_level       text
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
    select s.score, s.created_at, s.bar_id, s.at_bar
    from scans s
    where s.user_id = target and s.status = 'scored'
  ),
  recent as (
    select r.score from scored r order by r.created_at desc limit 10
  ),
  stats as (
    select (select max(s.score)::int from scored s) as best,
           (select count(*)::int from scored s where s.score = 100) as perfects,
           (select round(avg(r.score)::numeric, 2)::double precision from recent r) as recent_avg,
           (select round(avg(s.score)::numeric, 2)::double precision from scored s) as all_avg,
           (select count(*)::int from scored s) as total,
           (select count(distinct s.bar_id)::int from scored s where s.at_bar and s.bar_id is not null) as bars
  )
  select st.best, st.perfects, st.recent_avg, st.all_avg, st.total, st.bars,
         public.skill_level(st.recent_avg, st.total)
  from stats st;
end;
$$;

revoke execute on function public.profile_stats(uuid) from public, anon;
grant execute on function public.profile_stats(uuid) to authenticated;

-- Every scored split, oldest first, for the profile charts. For yourself or a crew mate.
create function public.profile_split_history(user_id uuid)
returns table (scan_id uuid, created_at timestamptz, score int, tier text, at_bar boolean)
language plpgsql
stable
security definer
set search_path = public
as $$
#variable_conflict use_column
declare
  uid uuid := require_uid();
  target uuid := profile_split_history.user_id;
begin
  if target is distinct from uid and not shares_group(uid, target) then
    raise exception 'not_allowed' using errcode = '42501';
  end if;

  return query
  select s.id, s.created_at, s.score, s.tier, s.at_bar
  from (
    select * from scans x
    where x.user_id = target and x.status = 'scored'
    order by x.created_at desc
    limit 1000
  ) s
  order by s.created_at;
end;
$$;

revoke execute on function public.profile_split_history(uuid) from public, anon;
grant execute on function public.profile_split_history(uuid) to authenticated;

-- Every bar where the user scored a split at the bar: their best there and whether they hold its crown.
create function public.profile_bars(user_id uuid)
returns table (
  bar_id         uuid,
  name           text,
  address        text,
  lat            double precision,
  lng            double precision,
  split_count    int,
  best_score     int,
  last_split_at  timestamptz,
  holds_crown    boolean
)
language plpgsql
stable
security definer
set search_path = public
as $$
#variable_conflict use_column
declare
  uid uuid := require_uid();
  target uuid := profile_bars.user_id;
begin
  if target is distinct from uid and not shares_group(uid, target) then
    raise exception 'not_allowed' using errcode = '42501';
  end if;

  return query
  with mine as (
    select s.bar_id, count(*)::int as splits, max(s.score)::int as best, max(s.created_at) as last_at
    from scans s
    where s.user_id = target and s.status = 'scored' and s.at_bar and s.bar_id is not null
    group by s.bar_id
  ),
  crowns as (
    select h.bar_id from bar_crown_holders() h where h.user_id = target
  )
  select b.id, b.name, b.address, b.lat, b.lng, m.splits, m.best, m.last_at, c.bar_id is not null
  from mine m
  join bars b on b.id = m.bar_id
  left join crowns c on c.bar_id = b.id
  order by m.best desc, m.last_at desc;
end;
$$;

revoke execute on function public.profile_bars(uuid) from public, anon;
grant execute on function public.profile_bars(uuid) to authenticated;
