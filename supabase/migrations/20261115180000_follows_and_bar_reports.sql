-- Feedback round 5 (2026-11-15):
-- 1. Following people, Instagram style with requests: you ask, they accept, then you see their splits, stats and
--    charts (as crew mates already can). Anyone can be found by username. Blocking and reporting people come with
--    it (App Store guideline 1.2 for apps with user profiles).
-- 2. Reporting a bar that doesn't pour stout. Claude checks the bar on the web (import-bars, action review_reports,
--    under its own monthly cap) and a founder removes or keeps it (supabase/scripts/bar_reports.ts). Removing a bar
--    deletes it with every split scanned there.

-- ---------------------------------------------------------------------------
-- Follows and blocks
-- ---------------------------------------------------------------------------

create table public.follows (
  follower_id  uuid not null references public.profiles (id) on delete cascade,
  followee_id  uuid not null references public.profiles (id) on delete cascade,
  status       text not null default 'pending' check (status in ('pending', 'accepted')),
  created_at   timestamptz not null default now(),
  accepted_at  timestamptz,
  primary key (follower_id, followee_id),
  constraint follows_not_self check (follower_id <> followee_id)
);
create index follows_followee_idx on public.follows (followee_id, status);

create table public.user_blocks (
  blocker_id  uuid not null references public.profiles (id) on delete cascade,
  blocked_id  uuid not null references public.profiles (id) on delete cascade,
  created_at  timestamptz not null default now(),
  primary key (blocker_id, blocked_id),
  constraint user_blocks_not_self check (blocker_id <> blocked_id)
);
create index user_blocks_blocked_idx on public.user_blocks (blocked_id);

-- Reports about people, for a founder to look at (later: the founders web app). No client reads.
create table public.user_reports (
  id           uuid primary key default gen_random_uuid(),
  reporter_id  uuid references public.profiles (id) on delete set null,
  reported_id  uuid not null references public.profiles (id) on delete cascade,
  reason       text not null check (reason in ('spam', 'offensive', 'impersonation', 'other')),
  note         text check (char_length(note) <= 500),
  status       text not null default 'open' check (status in ('open', 'handled')),
  created_at   timestamptz not null default now()
);
create index user_reports_reporter_idx on public.user_reports (reporter_id, created_at);

alter table public.follows enable row level security;
alter table public.user_blocks enable row level security;
alter table public.user_reports enable row level security;

-- Writes only through the RPCs below.
create policy "follows_select_own" on public.follows
  for select to authenticated
  using (follower_id = (select auth.uid()) or followee_id = (select auth.uid()));

create policy "user_blocks_select_own" on public.user_blocks
  for select to authenticated
  using (blocker_id = (select auth.uid()));

revoke insert, update, delete on public.follows, public.user_blocks from anon, authenticated;
revoke all on public.user_reports from anon, authenticated;

-- ---------------------------------------------------------------------------
-- Who sees whose splits
-- ---------------------------------------------------------------------------

-- True if either user blocked the other.
create function public.is_blocked_between(a uuid, b uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from user_blocks
    where (blocker_id = a and blocked_id = b) or (blocker_id = b and blocked_id = a)
  );
$$;

-- True if viewer may see owner's splits, stats, charts and badges: themselves, a crew mate, or an accepted follower.
create function public.can_view_profile(viewer uuid, owner uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select viewer = owner
      or shares_group(viewer, owner)
      or exists (
        select 1 from follows f
        where f.follower_id = viewer and f.followee_id = owner and f.status = 'accepted'
      );
$$;

grant execute on function public.can_view_profile(uuid, uuid) to authenticated;

drop policy "scans_select_own_or_crew" on public.scans;
create policy "scans_select_visible" on public.scans
  for select to authenticated
  using (public.can_view_profile((select auth.uid()), user_id));

drop policy "scans_bucket_select_own_or_crew" on storage.objects;
create policy "scans_bucket_select_visible" on storage.objects
  for select to authenticated
  using (
    bucket_id = 'scans'
    and public.can_view_profile((select auth.uid()), public.uuid_or_null((storage.foldername(name))[1]))
  );

-- The profile RPCs: same bodies as before, with followers let in.
CREATE OR REPLACE FUNCTION public.profile_stats(user_id uuid)
 RETURNS TABLE(best_score integer, perfect_count integer, recent_average double precision, all_time_average double precision, scored_count integer, bar_count integer, skill_level text)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
#variable_conflict use_column
declare
  uid uuid := require_uid();
  target uuid := profile_stats.user_id;
begin
  if target is distinct from uid and not can_view_profile(uid, target) then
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
$function$;

CREATE OR REPLACE FUNCTION public.profile_badges(user_id uuid)
 RETURNS TABLE(badge text, earned_at timestamp with time zone)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
$function$;

CREATE OR REPLACE FUNCTION public.profile_split_history(user_id uuid)
 RETURNS TABLE(scan_id uuid, created_at timestamp with time zone, score integer, tier text, at_bar boolean)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
#variable_conflict use_column
declare
  uid uuid := require_uid();
  target uuid := profile_split_history.user_id;
begin
  if target is distinct from uid and not can_view_profile(uid, target) then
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
$function$;

CREATE OR REPLACE FUNCTION public.profile_bars(user_id uuid)
 RETURNS TABLE(bar_id uuid, name text, address text, lat double precision, lng double precision, split_count integer, best_score integer, last_split_at timestamp with time zone, holds_crown boolean)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
#variable_conflict use_column
declare
  uid uuid := require_uid();
  target uuid := profile_bars.user_id;
begin
  if target is distinct from uid and not can_view_profile(uid, target) then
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
$function$;

-- ---------------------------------------------------------------------------
-- Following: RPCs
-- ---------------------------------------------------------------------------

-- Your follow of target: 'none', 'pending' or 'accepted'.
create function public.follow_status_of(follower uuid, followee uuid)
returns text
language sql
stable
security definer
set search_path = public
as $$
  select coalesce((select f.status from follows f where f.follower_id = follower and f.followee_id = followee), 'none');
$$;

-- Asks to follow target. Returns the follow's status ('pending' until they accept). Blocked either way: not_found.
create function public.follow_user(target uuid)
returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  uid uuid := require_uid();
  daily_limit constant int := 100;
begin
  if target = uid then
    raise exception 'cannot_follow_self' using errcode = '22023';
  end if;
  if not exists (select 1 from profiles where id = target) or is_blocked_between(uid, target) then
    raise exception 'not_found' using errcode = 'P0002';
  end if;
  if not exists (select 1 from follows where follower_id = uid and followee_id = target)
     and (select count(*) from follows where follower_id = uid and created_at > now() - interval '1 day') >= daily_limit then
    raise exception 'rate_limited' using errcode = '54000';
  end if;

  insert into follows (follower_id, followee_id) values (uid, target)
  on conflict (follower_id, followee_id) do nothing;
  return follow_status_of(uid, target);
end;
$$;

-- Unfollows target, or takes back a request.
create function public.unfollow_user(target uuid)
returns void
language sql
security definer
set search_path = public
as $$
  delete from follows where follower_id = require_uid() and followee_id = target;
$$;

-- Accepts or declines someone's request to follow you.
create function public.respond_follow_request(follower uuid, accept boolean)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  uid uuid := require_uid();
begin
  if accept then
    update follows set status = 'accepted', accepted_at = now()
    where follower_id = respond_follow_request.follower and followee_id = uid and status = 'pending';
  else
    delete from follows
    where follower_id = respond_follow_request.follower and followee_id = uid and status = 'pending';
  end if;
  if not found then
    raise exception 'not_found' using errcode = 'P0002';
  end if;
end;
$$;

-- Stops someone following you (they aren't told).
create function public.remove_follower(follower uuid)
returns void
language sql
security definer
set search_path = public
as $$
  delete from follows where follower_id = remove_follower.follower and followee_id = require_uid();
$$;

-- Blocks target: follows both ways end, they can't find or follow you, and you don't see them in search.
-- Crews you share are unchanged (leave or remove them there).
create function public.block_user(target uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  uid uuid := require_uid();
begin
  if target = uid or not exists (select 1 from profiles where id = target) then
    raise exception 'not_found' using errcode = 'P0002';
  end if;
  insert into user_blocks (blocker_id, blocked_id) values (uid, target) on conflict do nothing;
  delete from follows
  where (follower_id = uid and followee_id = target) or (follower_id = target and followee_id = uid);
end;
$$;

create function public.unblock_user(target uuid)
returns void
language sql
security definer
set search_path = public
as $$
  delete from user_blocks where blocker_id = require_uid() and blocked_id = target;
$$;

-- Reports someone to the founders. At most 20 reports a day.
create function public.report_user(target uuid, reason text, note text default null)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  uid uuid := require_uid();
begin
  if target = uid or not exists (select 1 from profiles where id = target) then
    raise exception 'not_found' using errcode = 'P0002';
  end if;
  if (select count(*) from user_reports where reporter_id = uid and created_at > now() - interval '1 day') >= 20 then
    raise exception 'rate_limited' using errcode = '54000';
  end if;
  insert into user_reports (reporter_id, reported_id, reason, note)
  values (uid, target, report_user.reason, nullif(left(btrim(coalesce(report_user.note, '')), 500), ''));
end;
$$;

-- The follow side of a profile page: counts (accepted only), your follow, theirs, whether you see their splits,
-- whether you blocked them, and (on your own page) your open requests.
create function public.social_profile(user_id uuid)
returns table (profile_id uuid, followers_count int, following_count int, follow_status text, follows_me text,
               can_view boolean, is_blocked boolean, pending_requests int)
language plpgsql
stable
security definer
set search_path = public
as $$
#variable_conflict use_column
declare
  uid uuid := require_uid();
  target uuid := social_profile.user_id;
begin
  if not exists (select 1 from profiles p where p.id = target) then
    raise exception 'not_found' using errcode = 'P0002';
  end if;
  return query
  select target,
         (select count(*)::int from follows f where f.followee_id = target and f.status = 'accepted'),
         (select count(*)::int from follows f where f.follower_id = target and f.status = 'accepted'),
         case when target = uid then 'self' else follow_status_of(uid, target) end,
         case when target = uid then 'self' else follow_status_of(target, uid) end,
         can_view_profile(uid, target),
         exists (select 1 from user_blocks b where b.blocker_id = uid and b.blocked_id = target),
         case when target = uid
              then (select count(*)::int from follows f
                    where f.followee_id = uid and f.status = 'pending' and not is_blocked_between(uid, f.follower_id))
              else 0 end;
end;
$$;

-- Finds people by username (prefix) or name (anywhere), at least 2 characters, 25 at most. Skips you and anyone
-- blocked either way.
create function public.search_profiles(query text)
returns table (id uuid, username text, display_name text, avatar_color text, avatar_path text, follow_status text)
language plpgsql
stable
security definer
set search_path = public
as $$
#variable_conflict use_column
declare
  uid uuid := require_uid();
  q text := lower(btrim(coalesce(query, '')));
  pattern text;
begin
  if char_length(q) < 2 then
    return;
  end if;
  q := left(ltrim(q, '@'), 40);
  pattern := replace(replace(replace(q, '\', '\\'), '%', '\%'), '_', '\_');
  return query
  select p.id, p.username, p.display_name, p.avatar_color, p.avatar_path, follow_status_of(uid, p.id)
  from profiles p
  where p.id <> uid
    and (p.username like pattern || '%' or lower(p.display_name) like '%' || pattern || '%')
    and not is_blocked_between(uid, p.id)
  order by (p.username = q) desc, (p.username like pattern || '%') desc, p.username
  limit 25;
end;
$$;

-- People asking to follow you, newest first.
create function public.follow_requests()
returns table (id uuid, username text, display_name text, avatar_color text, avatar_path text, requested_at timestamptz)
language sql
stable
security definer
set search_path = public
as $$
  select p.id, p.username, p.display_name, p.avatar_color, p.avatar_path, f.created_at
  from follows f
  join profiles p on p.id = f.follower_id
  where f.followee_id = require_uid() and f.status = 'pending'
    and not is_blocked_between(f.followee_id, f.follower_id)
  order by f.created_at desc;
$$;

-- Someone's followers or the people they follow (accepted only), for anyone who may see their profile.
-- follow_status is your own follow of each person ('self' for you).
create function public.follow_list(user_id uuid, kind text)
returns table (id uuid, username text, display_name text, avatar_color text, avatar_path text, follow_status text)
language plpgsql
stable
security definer
set search_path = public
as $$
#variable_conflict use_column
declare
  uid uuid := require_uid();
  target uuid := follow_list.user_id;
begin
  if kind not in ('followers', 'following') then
    raise exception 'invalid_kind' using errcode = '22023';
  end if;
  if not can_view_profile(uid, target) then
    raise exception 'not_allowed' using errcode = '42501';
  end if;
  return query
  select p.id, p.username, p.display_name, p.avatar_color, p.avatar_path,
         case when p.id = uid then 'self' else follow_status_of(uid, p.id) end
  from follows f
  join profiles p on p.id = case when kind = 'followers' then f.follower_id else f.followee_id end
  where f.status = 'accepted'
    and (case when kind = 'followers' then f.followee_id else f.follower_id end) = target
    and not is_blocked_between(uid, p.id)
  order by f.accepted_at desc nulls last;
end;
$$;

-- ---------------------------------------------------------------------------
-- Bar reports
-- ---------------------------------------------------------------------------

-- One row per report. Kept after the bar is removed (bar_id then null) as the record of why.
create table public.bar_reports (
  id           uuid primary key default gen_random_uuid(),
  bar_id       uuid references public.bars (id) on delete set null,
  bar_name     text not null,
  reporter_id  uuid references public.profiles (id) on delete set null,
  note         text check (char_length(note) <= 300),
  status       text not null default 'open' check (status in ('open', 'removed', 'kept')),
  created_at   timestamptz not null default now(),
  resolved_at  timestamptz
);
create unique index bar_reports_one_open_per_user on public.bar_reports (bar_id, reporter_id) where status = 'open';
create index bar_reports_reporter_idx on public.bar_reports (reporter_id, created_at);

-- Report checks have their own monthly cap in paid_usage.
alter table public.paid_usage drop constraint paid_usage_kind_check;
alter table public.paid_usage add constraint paid_usage_kind_check check (kind in ('cell_research', 'bar_report_check'));

-- Claude's web check of a reported bar: one per bar, shared by all its reports.
create table public.bar_report_checks (
  bar_id        uuid primary key references public.bars (id) on delete cascade,
  status        text not null default 'queued' check (status in ('queued', 'checking', 'done', 'failed')),
  verdict       text check (verdict in ('serves_stout', 'no_stout', 'unclear')),
  confidence    text check (confidence in ('high', 'medium', 'low')),
  evidence_url  text check (char_length(evidence_url) <= 500),
  note          text check (char_length(note) <= 1000),
  model         text,
  cost_usd      numeric(10, 4) not null default 0,
  attempts      int not null default 0,
  claimed_at    timestamptz,
  checked_at    timestamptz,
  created_at    timestamptz not null default now()
);

alter table public.bar_reports enable row level security;
alter table public.bar_report_checks enable row level security;
revoke all on public.bar_reports, public.bar_report_checks from anon, authenticated;

-- "This bar doesn't serve stout." Once per bar per person while open; 10 reports a day. Queues Claude's check
-- (again only if the last one is over 90 days old) and wakes the worker.
create function public.report_bar(bar_id uuid, note text default null)
returns void
language plpgsql
security definer
set search_path = public
as $$
#variable_conflict use_column
declare
  uid uuid := require_uid();
  queued int;
begin
  if not exists (select 1 from bars b where b.id = report_bar.bar_id) then
    raise exception 'not_found' using errcode = 'P0002';
  end if;
  if (select count(*) from bar_reports r where r.reporter_id = uid and r.created_at > now() - interval '1 day') >= 10 then
    raise exception 'rate_limited' using errcode = '54000';
  end if;

  insert into bar_reports (bar_id, bar_name, reporter_id, note)
  select b.id, b.name, uid, nullif(left(btrim(coalesce(report_bar.note, '')), 300), '')
  from bars b where b.id = report_bar.bar_id
  on conflict (bar_id, reporter_id) where status = 'open' do nothing;

  insert into bar_report_checks as c (bar_id) values (report_bar.bar_id)
  on conflict (bar_id) do update
  set status = 'queued', attempts = 0, claimed_at = null, verdict = null, confidence = null,
      evidence_url = null, note = null, created_at = now()
  where c.status in ('done', 'failed') and coalesce(c.checked_at, c.created_at) < now() - interval '90 days';
  get diagnostics queued = row_count;

  if queued > 0 then
    perform kick_bar_import('review_reports');
  end if;
end;
$$;

-- Worker: takes the oldest check that's due (queued, stuck for 10 minutes, or failed under 3 tries an hour ago).
create function public.claim_bar_report_check()
returns table (bar_id uuid, name text, address text, lat double precision, lng double precision, source text,
               osm_ref text, stout_confidence text, stout_evidence_url text, report_count int, notes text[],
               country text, city text)
language plpgsql
security definer
set search_path = public
as $$
#variable_conflict use_column
declare
  target uuid;
begin
  select c.bar_id into target
  from bar_report_checks c
  where c.status = 'queued'
     or (c.status = 'checking' and c.claimed_at < now() - interval '10 minutes')
     or (c.status = 'failed' and c.attempts < 3 and c.claimed_at < now() - interval '1 hour')
  order by c.created_at
  limit 1
  for update skip locked;
  if target is null then
    return;
  end if;

  update bar_report_checks c set status = 'checking', attempts = c.attempts + 1, claimed_at = now()
  where c.bar_id = target;

  return query
  select b.id, b.name, b.address, b.lat, b.lng, b.source, b.osm_ref, b.stout_confidence, b.stout_evidence_url,
         (select count(*)::int from bar_reports r where r.bar_id = b.id and r.status = 'open'),
         coalesce((select array_agg(r.note) from bar_reports r where r.bar_id = b.id and r.status = 'open' and r.note is not null), '{}'),
         cell.country, nullif(split_part(cell.label, ',', 1), '')
  from bars b
  left join bar_candidates bc on bc.osm_ref = b.osm_ref
  left join bar_cells cell on cell.id = bc.cell
  where b.id = target;
end;
$$;

create function public.finish_bar_report_check(bar_id uuid, status text, verdict text, confidence text,
                                               evidence_url text, note text, model text, cost_usd numeric)
returns void
language sql
security definer
set search_path = public
as $$
  update bar_report_checks c
  set status = finish_bar_report_check.status,
      verdict = finish_bar_report_check.verdict,
      confidence = finish_bar_report_check.confidence,
      evidence_url = left(finish_bar_report_check.evidence_url, 500),
      note = left(finish_bar_report_check.note, 1000),
      model = finish_bar_report_check.model,
      cost_usd = c.cost_usd + coalesce(finish_bar_report_check.cost_usd, 0),
      checked_at = now()
  where c.bar_id = finish_bar_report_check.bar_id;
$$;

-- Founder: the open reports, one row per bar, with Claude's verdict.
create function public.open_bar_reports()
returns table (bar_id uuid, bar_name text, address text, report_count int, first_reported_at timestamptz,
               notes text[], check_status text, verdict text, confidence text, evidence_url text, check_note text,
               split_count int)
language sql
stable
security definer
set search_path = public
as $$
  select b.id, b.name, b.address, count(r.id)::int, min(r.created_at),
         coalesce(array_agg(r.note) filter (where r.note is not null), '{}'),
         c.status, c.verdict, c.confidence, c.evidence_url, c.note,
         (select count(*)::int from scans s where s.bar_id = b.id)
  from bar_reports r
  join bars b on b.id = r.bar_id
  left join bar_report_checks c on c.bar_id = b.id
  where r.status = 'open'
  group by b.id, c.bar_id
  order by min(r.created_at);
$$;

-- Founder: removes a reported bar with every split scanned there. Returns the scan photos to delete from storage
-- (storage objects can't be deleted from SQL). The import never brings it back: its OSM candidate becomes 'no'.
create function public.remove_reported_bar(bar_id uuid)
returns table (photo_path text)
language plpgsql
security definer
set search_path = public
as $$
#variable_conflict use_column
declare
  target uuid := remove_reported_bar.bar_id;
  paths text[];
begin
  if not exists (select 1 from bars b where b.id = target) then
    raise exception 'not_found' using errcode = 'P0002';
  end if;

  select coalesce(array_agg(s.photo_path), '{}') into paths from scans s where s.bar_id = target;
  delete from scans s where s.bar_id = target;

  update bar_candidates bc
  set status = 'no', evidence_note = left('Removed after a report (' || to_char(now(), 'YYYY-MM-DD') || ')', 500)
  where bc.osm_ref = (select b.osm_ref from bars b where b.id = target);

  update bar_reports r set status = 'removed', resolved_at = now() where r.bar_id = target and r.status = 'open';
  delete from bars b where b.id = target;

  return query select unnest(paths);
end;
$$;

-- Founder: keeps a reported bar and closes its open reports. A check that found stout makes the bar 'yes'.
create function public.keep_reported_bar(bar_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  target uuid := keep_reported_bar.bar_id;
  check_row bar_report_checks;
begin
  update bar_reports r set status = 'kept', resolved_at = now() where r.bar_id = target and r.status = 'open';
  select * into check_row from bar_report_checks c where c.bar_id = target;
  if check_row.verdict = 'serves_stout' then
    update bars b
    set stout_confidence = 'yes', stout_evidence_url = coalesce(left(check_row.evidence_url, 500), b.stout_evidence_url)
    where b.id = target;
  end if;
end;
$$;

-- Wakes the worker every 5 minutes while a check is due (report_bar also wakes it straight away).
select cron.schedule(
  'review-bar-reports',
  '*/5 * * * *',
  $job$
    select public.kick_bar_import('review_reports')
    where exists (
      select 1 from public.bar_report_checks c
      where c.status = 'queued'
         or (c.status = 'checking' and c.claimed_at < now() - interval '10 minutes')
         or (c.status = 'failed' and c.attempts < 3 and c.claimed_at < now() - interval '1 hour')
    );
  $job$
);

-- ---------------------------------------------------------------------------
-- Grants. New functions are executable by authenticated by default; lock the internal ones down.
-- ---------------------------------------------------------------------------

revoke execute on function public.is_blocked_between(uuid, uuid) from public, anon, authenticated;
revoke execute on function public.follow_status_of(uuid, uuid) from public, anon, authenticated;
revoke execute on function public.claim_bar_report_check() from public, anon, authenticated;
revoke execute on function public.finish_bar_report_check(uuid, text, text, text, text, text, text, numeric) from public, anon, authenticated;
revoke execute on function public.open_bar_reports() from public, anon, authenticated;
revoke execute on function public.remove_reported_bar(uuid) from public, anon, authenticated;
revoke execute on function public.keep_reported_bar(uuid) from public, anon, authenticated;

revoke execute on function public.follow_user(uuid) from public, anon;
revoke execute on function public.unfollow_user(uuid) from public, anon;
revoke execute on function public.respond_follow_request(uuid, boolean) from public, anon;
revoke execute on function public.remove_follower(uuid) from public, anon;
revoke execute on function public.block_user(uuid) from public, anon;
revoke execute on function public.unblock_user(uuid) from public, anon;
revoke execute on function public.report_user(uuid, text, text) from public, anon;
revoke execute on function public.social_profile(uuid) from public, anon;
revoke execute on function public.search_profiles(text) from public, anon;
revoke execute on function public.follow_requests() from public, anon;
revoke execute on function public.follow_list(uuid, text) from public, anon;
revoke execute on function public.report_bar(uuid, text) from public, anon;
revoke execute on function public.can_view_profile(uuid, uuid) from public, anon;

grant execute on function public.follow_user(uuid) to authenticated;
grant execute on function public.unfollow_user(uuid) to authenticated;
grant execute on function public.respond_follow_request(uuid, boolean) to authenticated;
grant execute on function public.remove_follower(uuid) to authenticated;
grant execute on function public.block_user(uuid) to authenticated;
grant execute on function public.unblock_user(uuid) to authenticated;
grant execute on function public.report_user(uuid, text, text) to authenticated;
grant execute on function public.social_profile(uuid) to authenticated;
grant execute on function public.search_profiles(text) to authenticated;
grant execute on function public.follow_requests() to authenticated;
grant execute on function public.follow_list(uuid, text) to authenticated;
grant execute on function public.report_bar(uuid, text) to authenticated;
