-- Feedback round 6 (2026-11-15):
-- 1. Adding a bar becomes a suggestion. The bar is created with pending_review = true: only the person who suggested
--    it sees it (and can scan there; those splits wait with at_bar = false). Claude checks it (the report-check queue,
--    kind 'suggestion'); a clear "serves stout" (high or medium confidence) approves it automatically, anything else
--    waits for a founder (supabase/scripts/bar_reports.ts). Approving makes the bar public and counts the waiting
--    splits; rejecting deletes the bar, and its splits become "not at a bar".
-- 2. Map tips: every decided suggestion or "doesn't serve stout" report is a map tip, confirmed or rejected.
--    Confirmed tips earn the Scout badges (1, 5, 10). Rejected ones are strikes: 3 within 90 days lock suggesting and
--    reporting for 30 days and show up for the founders. The app shows each outcome once.
-- 3. More badges, about the quality of a split or where and when, never how many pints: Abroad, St. Patrick's,
--    Sunday Session, Explorer, Clean 25/50/100, Round Winner, Dynasty, Scout/Pathfinder/Cartographer.
-- Old app builds keep working: bars.status keeps its two values (a pending bar is 'unconfirmed'), add_bar keeps its
-- four named arguments, and new badges decode as unknown (hidden) in older builds.

-- ---------------------------------------------------------------------------
-- Bars: pending review and country
-- ---------------------------------------------------------------------------

alter table public.bars
  add column pending_review boolean not null default false,
  add column country text check (country ~ '^[A-Z]{2}$');

create index bars_pending_idx on public.bars (created_by) where pending_review;

-- The country of the imported cell a point falls in (cells are 0.05 degrees, ids 'lat_index:lng_index').
create function public.country_at(lat double precision, lng double precision)
returns text
language sql
stable
security definer
set search_path = public
as $$
  select upper(c.country) from bar_cells c
  where c.id = floor(country_at.lat / 0.05)::bigint || ':' || floor(country_at.lng / 0.05)::bigint
    and c.country ~* '^[a-z]{2}$';
$$;

-- Fills a missing country from the cell, on insert and when a bar moves.
create function public.bars_fill_country()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.country is null then
    new.country := country_at(new.lat, new.lng);
  end if;
  return new;
end;
$$;

create trigger bars_fill_country
before insert or update of lat, lng, country on public.bars
for each row execute function public.bars_fill_country();

update public.bars b set country = public.country_at(b.lat, b.lng) where b.country is null;

-- Pending bars are only visible to the person who suggested them.
drop policy "bars_select_authenticated" on public.bars;
create policy "bars_select_visible" on public.bars
  for select to authenticated
  using (not pending_review or created_by = (select auth.uid()));

-- ---------------------------------------------------------------------------
-- Map tips
-- ---------------------------------------------------------------------------

create table public.map_tips (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null references public.profiles (id) on delete cascade,
  kind        text not null check (kind in ('suggestion', 'report')),
  bar_id      uuid references public.bars (id) on delete set null,
  bar_name    text not null,
  outcome     text not null check (outcome in ('confirmed', 'rejected')),
  decided_at  timestamptz not null default now(),
  seen_at     timestamptz
);
create index map_tips_user_idx on public.map_tips (user_id, outcome, decided_at);

alter table public.map_tips enable row level security;
revoke all on public.map_tips from anon, authenticated;

-- Strikes: when 3 rejected tips fall within 90 days, suggesting and reporting is locked for 30 days after the
-- third. Returns the end of the lock, or null.
create function public.map_tips_locked_until(uid uuid)
returns timestamptz
language sql
stable
security definer
set search_path = public
as $$
  select max(x.decided_at) + interval '30 days'
  from (
    select t.decided_at,
           count(*) over (order by t.decided_at range between interval '90 days' preceding and current row) as n
    from map_tips t
    where t.user_id = uid and t.outcome = 'rejected'
  ) x
  where x.n >= 3
  having max(x.decided_at) + interval '30 days' > now();
$$;

-- Your map tips and strikes; the strike part only on your own row. For anyone who may see the profile.
create function public.map_tip_summary(user_id uuid)
returns table (confirmed int, strikes int, locked_until timestamptz)
language plpgsql
stable
security definer
set search_path = public
as $$
#variable_conflict use_column
declare
  uid uuid := require_uid();
  target uuid := map_tip_summary.user_id;
begin
  if target is distinct from uid and not can_view_profile(uid, target) then
    raise exception 'not_allowed' using errcode = '42501';
  end if;
  return query
  select (select count(*)::int from map_tips t where t.user_id = target and t.outcome = 'confirmed'),
         case when target = uid
              then (select count(*)::int from map_tips t
                    where t.user_id = uid and t.outcome = 'rejected' and t.decided_at > now() - interval '90 days')
              else 0 end,
         case when target = uid then map_tips_locked_until(uid) end;
end;
$$;

-- Decided tips you haven't seen yet, oldest first, with the strike count after each rejection.
create function public.my_map_tip_notices()
returns table (id uuid, kind text, bar_name text, outcome text, decided_at timestamptz, strikes int, locked_until timestamptz)
language sql
stable
security definer
set search_path = public
as $$
  select t.id, t.kind, t.bar_name, t.outcome, t.decided_at,
         (select count(*)::int from map_tips r
          where r.user_id = t.user_id and r.outcome = 'rejected'
            and r.decided_at > t.decided_at - interval '90 days' and r.decided_at <= t.decided_at),
         map_tips_locked_until(t.user_id)
  from map_tips t
  where t.user_id = require_uid() and t.seen_at is null
  order by t.decided_at
  limit 20;
$$;

create function public.mark_map_tip_notices_seen(ids uuid[])
returns void
language sql
security definer
set search_path = public
as $$
  update map_tips set seen_at = now()
  where user_id = require_uid() and id = any(mark_map_tip_notices_seen.ids) and seen_at is null;
$$;

-- ---------------------------------------------------------------------------
-- Suggesting a bar: add_bar
-- ---------------------------------------------------------------------------

alter table public.bar_report_checks
  add column kind text not null default 'report' check (kind in ('report', 'suggestion'));

drop function public.add_bar(text, text, double precision, double precision);

-- Suggests a bar. An existing bar with the same name within 30 m (public, or your own suggestion) is returned as it
-- is. Otherwise a pending bar, visible only to you, is created and queued for Claude's check. 5 suggestions a day;
-- locked while you have 3 strikes (tips_locked). The country comes from Apple Maps, else from the imported cell.
create function public.add_bar(name text, address text, lat double precision, lng double precision,
                               country text default null)
returns public.bars
language plpgsql
security definer
set search_path = public
as $$
declare
  uid uuid := require_profile();
  dedupe_radius_m constant double precision := 30;
  clean_name text := btrim(regexp_replace(coalesce(add_bar.name, ''), '\s+', ' ', 'g'));
  clean_address text := nullif(btrim(coalesce(add_bar.address, '')), '');
  clean_country text := case when upper(btrim(coalesce(add_bar.country, ''))) ~ '^[A-Z]{2}$'
                             then upper(btrim(add_bar.country)) end;
  existing bars;
  created bars;
begin
  if char_length(clean_name) not between 1 and 120 then
    raise exception 'invalid_bar_name';
  end if;
  if add_bar.lat is null or add_bar.lng is null or add_bar.lat not between -90 and 90 or add_bar.lng not between -180 and 180 then
    raise exception 'invalid_coordinates';
  end if;

  perform pg_advisory_xact_lock(hashtext('add_bar:' || lower(clean_name)));

  select b.* into existing
  from bars b
  where lower(b.name) = lower(clean_name)
    and b.lat between add_bar.lat - 0.001 and add_bar.lat + 0.001
    and haversine_m(add_bar.lat, add_bar.lng, b.lat, b.lng) <= dedupe_radius_m
    and (not b.pending_review or b.created_by = uid)
  order by haversine_m(add_bar.lat, add_bar.lng, b.lat, b.lng)
  limit 1;
  if found then
    return existing;
  end if;

  if map_tips_locked_until(uid) is not null then
    raise exception 'tips_locked' using errcode = '42501';
  end if;
  if (select count(*) from bars b where b.created_by = uid and b.created_at > now() - interval '1 day') >= 5 then
    raise exception 'rate_limited' using errcode = '54000';
  end if;

  insert into bars (name, address, lat, lng, created_by, pending_review, country)
  values (clean_name, left(clean_address, 300), add_bar.lat, add_bar.lng, uid, true, clean_country)
  returning * into created;

  insert into bar_report_checks (bar_id, kind) values (created.id, 'suggestion');
  perform kick_bar_import('review_reports');
  return created;
end;
$$;

-- Approves a suggested bar: public and confirmed, the suggester's waiting splits count (within 150 m, the scorer's
-- BAR_RADIUS_M), and the suggester earns a map tip.
create function public.approve_suggested_bar(bar_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  target bars;
  evidence text;
  twin uuid;
begin
  select * into target from bars b where b.id = approve_suggested_bar.bar_id and b.pending_review;
  if not found then
    raise exception 'not_found' using errcode = 'P0002';
  end if;
  select c.evidence_url into evidence from bar_report_checks c where c.bar_id = target.id;

  if target.created_by is not null then
    insert into map_tips (user_id, kind, bar_id, bar_name, outcome) values (target.created_by, 'suggestion', target.id, target.name, 'confirmed');
  end if;

  -- Two people suggested the same bar: the one approved first stays, this one's splits move over to it.
  select b.id into twin
  from bars b
  where b.id <> target.id and not b.pending_review and lower(b.name) = lower(target.name)
    and b.lat between target.lat - 0.001 and target.lat + 0.001
    and haversine_m(target.lat, target.lng, b.lat, b.lng) <= 30
  order by haversine_m(target.lat, target.lng, b.lat, b.lng)
  limit 1;
  if twin is not null then
    update scans s
    set bar_id = twin,
        at_bar = s.status = 'scored' and s.distance_to_bar_m is not null and s.distance_to_bar_m <= 150
    where s.bar_id = target.id;
    update map_tips t set bar_id = twin where t.bar_id = target.id;
    delete from bars b where b.id = target.id;
    return;
  end if;

  update bars b
  set pending_review = false, status = 'confirmed', confirmed_at = coalesce(b.confirmed_at, now()),
      stout_confidence = 'yes', stout_evidence_url = coalesce(left(evidence, 500), b.stout_evidence_url)
  where b.id = target.id;

  update scans s set at_bar = true
  where s.bar_id = target.id and s.status = 'scored' and s.distance_to_bar_m is not null and s.distance_to_bar_m <= 150;
end;
$$;

-- Rejects a suggested bar: a strike for the suggester, and the bar is deleted (its splits become "not at a bar").
create function public.reject_suggested_bar(bar_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  target bars;
begin
  select * into target from bars b where b.id = reject_suggested_bar.bar_id and b.pending_review;
  if not found then
    raise exception 'not_found' using errcode = 'P0002';
  end if;
  if target.created_by is not null then
    insert into map_tips (user_id, kind, bar_name, outcome) values (target.created_by, 'suggestion', target.name, 'rejected');
  end if;
  delete from bars b where b.id = target.id;
end;
$$;

-- Founder: suggestions waiting for a decision, with Claude's verdict.
create function public.open_bar_suggestions()
returns table (bar_id uuid, bar_name text, address text, country text, suggested_by text, suggested_at timestamptz,
               check_status text, verdict text, confidence text, evidence_url text, check_note text, split_count int,
               strikes int)
language sql
stable
security definer
set search_path = public
as $$
  select b.id, b.name, b.address, b.country, p.username, b.created_at,
         c.status, c.verdict, c.confidence, c.evidence_url, c.note,
         (select count(*)::int from scans s where s.bar_id = b.id),
         (select count(*)::int from map_tips t where t.user_id = b.created_by and t.outcome = 'rejected'
            and t.decided_at > now() - interval '90 days')
  from bars b
  left join profiles p on p.id = b.created_by
  left join bar_report_checks c on c.bar_id = b.id
  where b.pending_review
  order by b.created_at;
$$;

-- Founder: people with strikes in the last 90 days.
create function public.map_tip_offenders()
returns table (user_id uuid, username text, strikes int, confirmed int, locked_until timestamptz)
language sql
stable
security definer
set search_path = public
as $$
  select p.id, p.username,
         count(*) filter (where t.outcome = 'rejected' and t.decided_at > now() - interval '90 days')::int,
         count(*) filter (where t.outcome = 'confirmed')::int,
         map_tips_locked_until(p.id)
  from map_tips t
  join profiles p on p.id = t.user_id
  group by p.id, p.username
  having count(*) filter (where t.outcome = 'rejected' and t.decided_at > now() - interval '90 days') > 0
  order by 3 desc;
$$;

-- ---------------------------------------------------------------------------
-- The check queue learns suggestions
-- ---------------------------------------------------------------------------

drop function public.claim_bar_report_check();

create function public.claim_bar_report_check()
returns table (bar_id uuid, kind text, name text, address text, lat double precision, lng double precision,
               source text, osm_ref text, stout_confidence text, stout_evidence_url text, report_count int,
               notes text[], country text, city text)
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
  select b.id, c.kind, b.name, b.address, b.lat, b.lng, b.source, b.osm_ref, b.stout_confidence, b.stout_evidence_url,
         (select count(*)::int from bar_reports r where r.bar_id = b.id and r.status = 'open'),
         coalesce((select array_agg(r.note) from bar_reports r where r.bar_id = b.id and r.status = 'open' and r.note is not null), '{}'),
         coalesce(b.country, cell.country), nullif(split_part(cell.label, ',', 1), '')
  from bars b
  join bar_report_checks c on c.bar_id = b.id
  left join bar_candidates bc on bc.osm_ref = b.osm_ref
  left join bar_cells cell on cell.id = coalesce(bc.cell, floor(b.lat / 0.05)::bigint || ':' || floor(b.lng / 0.05)::bigint)
  where b.id = target;
end;
$$;

-- Same as before, and a suggestion Claude clearly confirms is approved straight away.
create or replace function public.finish_bar_report_check(bar_id uuid, status text, verdict text, confidence text,
                                                          evidence_url text, note text, model text, cost_usd numeric)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  check_kind text;
begin
  update bar_report_checks c
  set status = finish_bar_report_check.status,
      verdict = finish_bar_report_check.verdict,
      confidence = finish_bar_report_check.confidence,
      evidence_url = left(finish_bar_report_check.evidence_url, 500),
      note = left(finish_bar_report_check.note, 1000),
      model = finish_bar_report_check.model,
      cost_usd = c.cost_usd + coalesce(finish_bar_report_check.cost_usd, 0),
      checked_at = now()
  where c.bar_id = finish_bar_report_check.bar_id
  returning c.kind into check_kind;

  if check_kind = 'suggestion' and finish_bar_report_check.status = 'done'
     and finish_bar_report_check.verdict = 'serves_stout' and finish_bar_report_check.confidence in ('high', 'medium')
     and exists (select 1 from bars b where b.id = finish_bar_report_check.bar_id and b.pending_review) then
    perform approve_suggested_bar(finish_bar_report_check.bar_id);
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- Reports become map tips too
-- ---------------------------------------------------------------------------

-- report_bar: as before, plus the strike lock. Not for bars still waiting for review.
create or replace function public.report_bar(bar_id uuid, note text default null)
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
  if not exists (select 1 from bars b where b.id = report_bar.bar_id and not b.pending_review) then
    raise exception 'not_found' using errcode = 'P0002';
  end if;
  if map_tips_locked_until(uid) is not null then
    raise exception 'tips_locked' using errcode = '42501';
  end if;
  if (select count(*) from bar_reports r where r.reporter_id = uid and r.created_at > now() - interval '1 day') >= 10 then
    raise exception 'rate_limited' using errcode = '54000';
  end if;

  insert into bar_reports (bar_id, bar_name, reporter_id, note)
  select b.id, b.name, uid, nullif(left(btrim(coalesce(report_bar.note, '')), 300), '')
  from bars b where b.id = report_bar.bar_id
  on conflict (bar_id, reporter_id) where status = 'open' do nothing;

  insert into bar_report_checks as c (bar_id, kind) values (report_bar.bar_id, 'report')
  on conflict (bar_id) do update
  set status = 'queued', kind = 'report', attempts = 0, claimed_at = null, verdict = null, confidence = null,
      evidence_url = null, note = null, created_at = now()
  where c.status in ('done', 'failed') and coalesce(c.checked_at, c.created_at) < now() - interval '90 days';
  get diagnostics queued = row_count;

  if queued > 0 then
    perform kick_bar_import('review_reports');
  end if;
end;
$$;

-- remove_reported_bar: as before; every open reporter earns a confirmed map tip.
create or replace function public.remove_reported_bar(bar_id uuid)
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

  insert into map_tips (user_id, kind, bar_id, bar_name, outcome)
  select distinct r.reporter_id, 'report', null::uuid, r.bar_name, 'confirmed'
  from bar_reports r where r.bar_id = target and r.status = 'open' and r.reporter_id is not null;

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

-- keep_reported_bar: as before; every open reporter gets a strike.
create or replace function public.keep_reported_bar(bar_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  target uuid := keep_reported_bar.bar_id;
  check_row bar_report_checks;
begin
  insert into map_tips (user_id, kind, bar_id, bar_name, outcome)
  select distinct r.reporter_id, 'report', target, r.bar_name, 'rejected'
  from bar_reports r where r.bar_id = target and r.status = 'open' and r.reporter_id is not null;

  update bar_reports r set status = 'kept', resolved_at = now() where r.bar_id = target and r.status = 'open';
  select * into check_row from bar_report_checks c where c.bar_id = target;
  if check_row.verdict = 'serves_stout' then
    update bars b
    set stout_confidence = 'yes', stout_evidence_url = coalesce(left(check_row.evidence_url, 500), b.stout_evidence_url)
    where b.id = target;
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- Badges
-- ---------------------------------------------------------------------------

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
      where s.status = 'scored' and s.at_bar and s.created_at >= c.starts_at and s.created_at < c.ends_at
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

-- ---------------------------------------------------------------------------
-- Grants
-- ---------------------------------------------------------------------------

revoke execute on function public.country_at(double precision, double precision) from public, anon, authenticated;
revoke execute on function public.bars_fill_country() from public, anon, authenticated;
revoke execute on function public.map_tips_locked_until(uuid) from public, anon, authenticated;
revoke execute on function public.approve_suggested_bar(uuid) from public, anon, authenticated;
revoke execute on function public.reject_suggested_bar(uuid) from public, anon, authenticated;
revoke execute on function public.open_bar_suggestions() from public, anon, authenticated;
revoke execute on function public.map_tip_offenders() from public, anon, authenticated;
revoke execute on function public.claim_bar_report_check() from public, anon, authenticated;

revoke execute on function public.add_bar(text, text, double precision, double precision, text) from public, anon;
revoke execute on function public.map_tip_summary(uuid) from public, anon;
revoke execute on function public.my_map_tip_notices() from public, anon;
revoke execute on function public.mark_map_tip_notices_seen(uuid[]) from public, anon;
grant execute on function public.add_bar(text, text, double precision, double precision, text) to authenticated;
grant execute on function public.map_tip_summary(uuid) to authenticated;
grant execute on function public.my_map_tip_notices() to authenticated;
grant execute on function public.mark_map_tip_notices_seen(uuid[]) to authenticated;
