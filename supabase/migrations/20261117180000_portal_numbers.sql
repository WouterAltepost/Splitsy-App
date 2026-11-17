-- Phase 10 batch 4 (17 Nov 2026): the numbers dashboard and editable spend caps.
--
-- * spend_caps: the monthly caps the edge functions enforce, editable by founders in the portal. Seeded with the
--   values in the code today (score-scan $50, cell research $10, report checks $3; Google: 900 photos, 900 details,
--   500 searches). The functions read this table and fall back to their config.ts value when a row is missing.
-- * Numbers, computed in SQL: growth (signups, daily and weekly active, simple retention), scans (per day,
--   rejections and reasons, average score, busiest bars and cities), money (spend per month per kind against its
--   cap) and social (crews, rounds, plans, follows, reports). Days are counted in Amsterdam time.
--   "Active" = signed in or refreshed a session, or did something (a scan, a rating, a follow, an RSVP, a plan,
--   joining a crew, a report) that day. The app has no "opened the app" event, so a session refresh stands in.

create table public.spend_caps (
  kind        text primary key check (kind in ('scan', 'cell_research', 'bar_report_check', 'google_photo',
                                               'google_details', 'google_search')),
  cap         numeric(10, 2) not null check (cap >= 0),
  unit        text not null check (unit in ('usd', 'calls')),
  updated_by  uuid references public.profiles (id) on delete set null,
  updated_at  timestamptz not null default now()
);
alter table public.spend_caps enable row level security;
revoke all on public.spend_caps from anon, authenticated;

insert into public.spend_caps (kind, cap, unit) values
  ('scan', 50, 'usd'), ('cell_research', 10, 'usd'), ('bar_report_check', 3, 'usd'),
  ('google_photo', 900, 'calls'), ('google_details', 900, 'calls'), ('google_search', 500, 'calls');

-- Founders: a new cap. Hard limits keep a typo from opening the tap: $500 a month, or 5,000 Google calls (Google's
-- free monthly allowance is lower than that, so a Google cap above it can start costing money).
create function public.admin_set_spend_cap(actor uuid, kind text, cap numeric, reason text default null)
returns void
language plpgsql
security definer
set search_path = public
as $$
#variable_conflict use_variable
declare
  row_unit text;
  old_cap numeric;
begin
  perform require_staff(actor, 'spend_caps');
  select c.unit, c.cap into row_unit, old_cap from spend_caps c where c.kind = admin_set_spend_cap.kind for update;
  if row_unit is null then
    raise exception 'not_found' using errcode = 'P0002';
  end if;
  if cap is null or cap < 0 or (row_unit = 'usd' and cap > 500) or (row_unit = 'calls' and (cap > 5000 or cap <> trunc(cap))) then
    raise exception 'invalid_cap' using errcode = 'P0001';
  end if;
  update spend_caps c set cap = admin_set_spend_cap.cap, updated_by = actor, updated_at = now()
  where c.kind = admin_set_spend_cap.kind;
  perform log_admin_action(actor, 'cap.set', 'cap', kind, kind, reason,
                           jsonb_build_object('from', old_cap, 'to', cap, 'unit', row_unit));
end;
$$;

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------

create function public.local_day(t timestamptz)
returns date
language sql
immutable
as $$
  select (t at time zone 'Europe/Amsterdam')::date;
$$;

-- Who was active on which day (Amsterdam time), between two days inclusive.
create function public.activity_days(from_day date, to_day date)
returns table (user_id uuid, day date)
language sql
stable
security definer
set search_path = public
as $$
  with bounds as (
    select (from_day::timestamp at time zone 'Europe/Amsterdam') as lo,
           ((to_day + 1)::timestamp at time zone 'Europe/Amsterdam') as hi
  ),
  events_all as (
    select s.user_id, s.created_at as at from scans s, bounds b where s.created_at >= b.lo and s.created_at < b.hi
    union all select r.user_id, r.updated_at from bar_ratings r, bounds b where r.updated_at >= b.lo and r.updated_at < b.hi
    union all select f.follower_id, f.created_at from follows f, bounds b where f.created_at >= b.lo and f.created_at < b.hi
    union all select v.user_id, v.updated_at from event_rsvps v, bounds b where v.updated_at >= b.lo and v.updated_at < b.hi
    union all select e.created_by, e.created_at from events e, bounds b where e.created_at >= b.lo and e.created_at < b.hi
    union all select m.user_id, m.joined_at from group_members m, bounds b where m.joined_at >= b.lo and m.joined_at < b.hi
    union all select x.reporter_id, x.created_at from user_reports x, bounds b where x.created_at >= b.lo and x.created_at < b.hi
    union all select x.reporter_id, x.created_at from content_reports x, bounds b where x.created_at >= b.lo and x.created_at < b.hi
    union all select x.reporter_id, x.created_at from bar_reports x, bounds b where x.created_at >= b.lo and x.created_at < b.hi
    union all select se.user_id, se.updated_at from auth.sessions se, bounds b where se.updated_at >= b.lo and se.updated_at < b.hi
    union all select se.user_id, se.created_at from auth.sessions se, bounds b where se.created_at >= b.lo and se.created_at < b.hi
    union all select rt.user_id::uuid, rt.created_at from auth.refresh_tokens rt, bounds b
      where rt.created_at >= b.lo and rt.created_at < b.hi and rt.user_id ~ '^[0-9a-f-]{36}$'
    union all select u.id, u.last_sign_in_at from auth.users u, bounds b where u.last_sign_in_at >= b.lo and u.last_sign_in_at < b.hi
  )
  select distinct ea.user_id, local_day(ea.at)
  from events_all ea
  join profiles p on p.id = ea.user_id;
$$;
revoke execute on function public.activity_days(date, date) from public, anon, authenticated;

-- A bar's city: the first part of its import cell's label, else the last part of its address.
create function public.bar_city(b public.bars)
returns text
language sql
stable
security definer
set search_path = public
as $$
  select coalesce(
    (select nullif(btrim(split_part(cell.label, ',', 1)), '')
     from bar_candidates bc join bar_cells cell on cell.id = bc.cell where bc.osm_ref = b.osm_ref limit 1),
    case when b.address like '%,%' then nullif(btrim(regexp_replace(b.address, '^.*,', '')), '') end,
    'Unknown'
  );
$$;
revoke execute on function public.bar_city(public.bars) from public, anon, authenticated;

create function public.check_stats_range(from_day date, to_day date)
returns void
language plpgsql
immutable
as $$
begin
  if from_day is null or to_day is null or to_day < from_day or to_day - from_day > 400 then
    raise exception 'invalid_range' using errcode = 'P0001';
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- The dashboard
-- ---------------------------------------------------------------------------

create function public.admin_stats_growth(actor uuid, from_day date, to_day date)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  result jsonb;
begin
  perform require_staff(actor, 'view');
  perform check_stats_range(from_day, to_day);
  with days as (select d::date as day from generate_series(from_day, to_day, interval '1 day') d),
  act as (select * from activity_days(from_day - 6, to_day)),
  signups as (select local_day(p.created_at) as day, count(*) as n from profiles p
              where local_day(p.created_at) between from_day and to_day group by 1),
  per_day as (
    select d.day,
           coalesce((select s.n from signups s where s.day = d.day), 0) as signups,
           (select count(distinct a.user_id) from act a where a.day = d.day) as dau,
           (select count(distinct a.user_id) from act a where a.day between d.day - 6 and d.day) as wau
    from days d
  ),
  cohort as (
    select p.id, local_day(p.created_at) as joined from profiles p
    where local_day(p.created_at) between from_day and to_day
  ),
  later as (select * from activity_days(from_day + 7, least(to_day + 34, local_day(now()))))
  select jsonb_build_object(
    'days', coalesce((select jsonb_agg(jsonb_build_object('day', day, 'signups', signups, 'dau', dau, 'wau', wau) order by day) from per_day), '[]'::jsonb),
    'total_users', (select count(*) from profiles),
    'signups', (select coalesce(sum(signups), 0) from per_day),
    'active', (select count(distinct a.user_id) from act a where a.day between from_day and to_day),
    'retention', jsonb_build_object(
      'week1_cohort', (select count(*) from cohort c where c.joined <= local_day(now()) - 14),
      'week1_back', (select count(*) from cohort c where c.joined <= local_day(now()) - 14
                       and exists (select 1 from later l where l.user_id = c.id and l.day between c.joined + 7 and c.joined + 13)),
      'week4_cohort', (select count(*) from cohort c where c.joined <= local_day(now()) - 35),
      'week4_back', (select count(*) from cohort c where c.joined <= local_day(now()) - 35
                       and exists (select 1 from later l where l.user_id = c.id and l.day between c.joined + 28 and c.joined + 34))
    )
  ) into result;
  return result;
end;
$$;

create function public.admin_stats_scans(actor uuid, from_day date, to_day date)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  result jsonb;
begin
  perform require_staff(actor, 'view');
  perform check_stats_range(from_day, to_day);
  with s as (
    select x.*, local_day(x.created_at) as day from scans x
    where x.created_at >= (from_day::timestamp at time zone 'Europe/Amsterdam')
      and x.created_at < ((to_day + 1)::timestamp at time zone 'Europe/Amsterdam')
  ),
  days as (select d::date as day from generate_series(from_day, to_day, interval '1 day') d)
  select jsonb_build_object(
    'days', coalesce((select jsonb_agg(jsonb_build_object(
               'day', d.day,
               'scored', (select count(*) from s where s.day = d.day and s.status = 'scored'),
               'rejected', (select count(*) from s where s.day = d.day and s.status = 'rejected'),
               'failed', (select count(*) from s where s.day = d.day and s.status = 'failed'),
               'average', (select round(avg(s.score), 1) from s where s.day = d.day and s.status = 'scored'))
             order by d.day) from days d), '[]'::jsonb),
    'totals', (select jsonb_build_object(
                 'all', count(*), 'scored', count(*) filter (where status = 'scored'),
                 'rejected', count(*) filter (where status = 'rejected'), 'failed', count(*) filter (where status = 'failed'),
                 'average', round(avg(score) filter (where status = 'scored'), 1),
                 'perfect', count(*) filter (where score = 100),
                 'at_bar', count(*) filter (where status = 'scored' and at_bar),
                 'people', count(distinct user_id), 'adjusted', count(*) filter (where score_adjusted_at is not null))
               from s),
    'reasons', coalesce((select jsonb_agg(jsonb_build_object('reason', reject_reason, 'count', n) order by n desc)
                         from (select reject_reason, count(*) as n from s where status = 'rejected' group by 1) r), '[]'::jsonb),
    'bars', coalesce((select jsonb_agg(x order by x.scans desc, x.name) from (
                select b.id, b.name, b.country, count(*) as scans, round(avg(s.score), 1) as average
                from s join bars b on b.id = s.bar_id where s.status = 'scored'
                group by b.id order by count(*) desc, b.name limit 10) x), '[]'::jsonb),
    'cities', coalesce((select jsonb_agg(x order by x.scans desc, x.city) from (
                  select bar_city(b) as city, b.country, count(*) as scans, count(distinct b.id) as bars
                  from s join bars b on b.id = s.bar_id where s.status = 'scored'
                  group by 1, 2 order by count(*) desc limit 10) x), '[]'::jsonb)
  ) into result;
  return result;
end;
$$;

create function public.admin_stats_social(actor uuid, from_day date, to_day date)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  result jsonb;
  lo timestamptz := from_day::timestamp at time zone 'Europe/Amsterdam';
  hi timestamptz := (to_day + 1)::timestamp at time zone 'Europe/Amsterdam';
begin
  perform require_staff(actor, 'view');
  perform check_stats_range(from_day, to_day);
  with days as (select d::date as day from generate_series(from_day, to_day, interval '1 day') d),
  reports as (
    select created_at from user_reports where created_at >= lo and created_at < hi
    union all select created_at from content_reports where created_at >= lo and created_at < hi
    union all select created_at from bar_reports where created_at >= lo and created_at < hi
  )
  select jsonb_build_object(
    'days', coalesce((select jsonb_agg(jsonb_build_object(
               'day', d.day,
               'crews', (select count(*) from groups g where local_day(g.created_at) = d.day),
               'follows', (select count(*) from follows f where local_day(f.created_at) = d.day),
               'plans', (select count(*) from events e where local_day(e.created_at) = d.day),
               'reports', (select count(*) from reports r where local_day(r.created_at) = d.day))
             order by d.day) from days d), '[]'::jsonb),
    'totals', jsonb_build_object(
      'crews', (select count(*) from groups),
      'crews_new', (select count(*) from groups g where g.created_at >= lo and g.created_at < hi),
      'active_rounds', (select count(*) from competitions c where c.starts_at <= now() and c.ends_at > now()),
      'plans_new', (select count(*) from events e where e.created_at >= lo and e.created_at < hi),
      'follows_new', (select count(*) from follows f where f.created_at >= lo and f.created_at < hi and f.status = 'accepted'),
      'follow_requests_new', (select count(*) from follows f where f.created_at >= lo and f.created_at < hi),
      'duels_new', (select count(*) from duels d where d.created_at >= lo and d.created_at < hi),
      'reports_new', (select count(*) from reports)
    )
  ) into result;
  return result;
end;
$$;

-- Spend per month per kind against today's caps, for the last `months` months (this one included).
create function public.admin_stats_money(actor uuid, months int default 6)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  first_month date := (date_trunc('month', now() at time zone 'utc') - make_interval(months => greatest(1, least(coalesce(months, 6), 24)) - 1))::date;
begin
  perform require_staff(actor, 'view');
  return jsonb_build_object(
    'caps', coalesce((select jsonb_agg(jsonb_build_object('kind', c.kind, 'cap', c.cap, 'unit', c.unit,
                                                          'updated_at', c.updated_at,
                                                          'updated_by', (select p.username from profiles p where p.id = c.updated_by))
                                       order by c.kind) from spend_caps c), '[]'::jsonb),
    'months', coalesce((select jsonb_agg(x order by x.month desc, x.kind) from (
                 select u.month, u.kind, u.calls, u.cost_usd::numeric as cost_usd from paid_usage u where u.month >= first_month
                 union all
                 select g.month, 'google_' || g.kind, g.calls, null::numeric from google_places_usage g where g.month >= first_month
               ) x), '[]'::jsonb)
  );
end;
$$;

do $$
declare
  f text;
begin
  foreach f in array array[
    'admin_set_spend_cap(uuid, text, numeric, text)', 'admin_stats_growth(uuid, date, date)',
    'admin_stats_scans(uuid, date, date)', 'admin_stats_social(uuid, date, date)', 'admin_stats_money(uuid, int)'
  ] loop
    execute format('revoke execute on function public.%s from public, anon, authenticated', f);
    execute format('grant execute on function public.%s to service_role', f);
  end loop;
end;
$$;
