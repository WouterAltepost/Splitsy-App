-- Phase 08: bars appear by themselves wherever the map is opened in Europe.
--
-- The world is split into fixed 0.05° x 0.05° cells. When the map settles over a cell nobody has
-- imported, request_bar_cells queues it and kicks the import-bars function, which pulls the cell's
-- pubs and bars from OpenStreetMap once, gives free verdicts and stores them with store_cell_import.
-- Cells users open can then get one paid research call each, under a hard monthly cap (paid_usage).
-- The old per-pub research job is stopped.

-- ---------------------------------------------------------------------------
-- Tunables for the SQL side, in one place. The function's tunables are in
-- supabase/functions/import-bars/config.ts.
-- ---------------------------------------------------------------------------

create function public.bar_cell_settings()
returns jsonb
language sql
immutable
as $$
  select jsonb_build_object(
    'cell_size_deg',          0.05,   -- cell edge in degrees (about 5.5 x 3.5 km in Western Europe)
    'max_cells_per_request',  12,     -- a wider view doesn't import (zoom in first)
    'max_new_cells_per_user', 40,     -- new cells one user may queue per 24 hours
    'max_new_cells_per_day',  300,    -- new cells all users together may queue per 24 hours (Overpass fair use)
    'refresh_after_days',     90,     -- a done cell is imported again after this long
    'max_import_attempts',    5,      -- failed fetches before a cell rests for a day
    -- Europe only for now (Wouter, 2026-11-11). A rough box so the rest of the world never reaches
    -- Overpass; the function then checks the exact country (ALLOWED_COUNTRIES in config.ts).
    'region_min_lat', 27, 'region_max_lat', 72,
    'region_min_lng', -32, 'region_max_lng', 45
  );
$$;

-- ---------------------------------------------------------------------------
-- Tables. Internal to the pipeline: RLS on, no policies, no client grants.
-- ---------------------------------------------------------------------------

create table public.bar_cells (
  id                  text primary key check (id ~ '^-?[0-9]+:-?[0-9]+$'),
  min_lat             double precision not null,
  min_lng             double precision not null,
  max_lat             double precision not null,
  max_lng             double precision not null,
  status              text not null default 'queued'
                        check (status in ('queued', 'importing', 'done', 'failed', 'out_of_region')),
  attempts            int not null default 0,
  next_attempt_at     timestamptz not null default now(),
  claimed_at          timestamptz,
  imported_at         timestamptz,
  country             text check (char_length(country) <= 8),
  label               text check (char_length(label) <= 200),
  candidate_count     int,
  bar_count           int,
  last_error          text,
  research_status     text not null default 'none'
                        check (research_status in ('none', 'researching', 'done', 'skipped')),
  research_claimed_at timestamptz,
  research_attempts   int not null default 0,
  researched_at       timestamptz,
  research_note       text,
  created_by          uuid references public.profiles (id) on delete set null,
  created_at          timestamptz not null default now()
);

create index bar_cells_status_idx on public.bar_cells (status, next_attempt_at);
create index bar_cells_research_idx on public.bar_cells (research_status) where status = 'done';
create index bar_cells_created_idx on public.bar_cells (created_at);

-- Who asked for a cell, for the per-user limit and to research the busiest cells first.
create table public.bar_cell_requests (
  cell_id            text not null references public.bar_cells (id) on delete cascade,
  user_id            uuid not null references public.profiles (id) on delete cascade,
  first_requested_at timestamptz not null default now(),
  last_requested_at  timestamptz not null default now(),
  primary key (cell_id, user_id)
);

create index bar_cell_requests_user_idx on public.bar_cell_requests (user_id);

-- Paid API spend per month, for hard monthly caps. Rows are reserved before a call and settled after.
create table public.paid_usage (
  month    date not null,
  kind     text not null check (kind in ('cell_research')),
  calls    int not null default 0,
  cost_usd numeric(10, 4) not null default 0,
  primary key (month, kind)
);

alter table public.bar_cells enable row level security;
alter table public.bar_cell_requests enable row level security;
alter table public.paid_usage enable row level security;
revoke all on public.bar_cells, public.bar_cell_requests, public.paid_usage from anon, authenticated;

-- Candidates now belong to a cell (the old named-area rows keep area = 'amsterdam' until re-imported).
alter table public.bar_candidates add column cell text references public.bar_cells (id) on delete set null;
create index bar_candidates_cell_idx on public.bar_candidates (cell, status);

-- ---------------------------------------------------------------------------
-- Putting a candidate on the map (shared by store_cell_import and finish_bar_candidate)
-- ---------------------------------------------------------------------------

-- Links a yes/likely candidate to a bar: the bar with its OSM ref, else a user-added bar with the same
-- name within 30 m, else a new unconfirmed imported bar. An existing bar's confidence only goes up.
create function public.place_candidate_bar(ref text, verdict text, evidence_url text)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  dedupe_radius_m constant double precision := 30;
  c bar_candidates;
  target uuid;
begin
  select * into c from bar_candidates where osm_ref = ref;
  if not found or verdict not in ('yes', 'likely') then
    return null;
  end if;

  perform pg_advisory_xact_lock(hashtext('add_bar:' || lower(c.name)));

  select b.id into target from bars b where b.osm_ref = c.osm_ref;
  if target is null then
    select b.id into target
    from bars b
    where b.osm_ref is null
      and lower(b.name) = lower(c.name)
      and b.lat between c.lat - 0.001 and c.lat + 0.001
      and haversine_m(c.lat, c.lng, b.lat, b.lng) <= dedupe_radius_m
    order by haversine_m(c.lat, c.lng, b.lat, b.lng)
    limit 1;
  end if;

  if target is null then
    -- The terrace is seeded from OSM's outdoor_seating tag, as for the first imported bars.
    insert into bars (name, address, lat, lng, source, osm_ref, stout_confidence, stout_evidence_url, has_terrace)
    values (c.name, c.address, c.lat, c.lng, 'osm', c.osm_ref, verdict, left(place_candidate_bar.evidence_url, 500),
            case c.tags->>'outdoor_seating' when 'yes' then true when 'no' then false end)
    returning id into target;
  else
    update bars
    set osm_ref = c.osm_ref,
        stout_confidence = case when bars.stout_confidence = 'yes' then 'yes' else verdict end,
        stout_evidence_url = coalesce(left(place_candidate_bar.evidence_url, 500), bars.stout_evidence_url),
        address = coalesce(bars.address, c.address)
    where id = target;
  end if;

  update bar_candidates set bar_id = target where osm_ref = ref;
  return target;
end;
$$;

-- Same contract as before (phase 03b), now using place_candidate_bar.
create or replace function public.finish_bar_candidate(ref text, verdict text, evidence_url text,
                                                       evidence_note text, model text, usage jsonb,
                                                       error text default null)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  c bar_candidates;
  target uuid;
begin
  if verdict not in ('yes', 'likely', 'no', 'unknown', 'error') then
    raise exception 'invalid_verdict' using errcode = 'P0001';
  end if;
  select * into c from bar_candidates where osm_ref = ref for update;
  if not found then
    raise exception 'candidate_not_found' using errcode = 'P0001';
  end if;

  if verdict in ('yes', 'likely') then
    target := place_candidate_bar(ref, verdict, finish_bar_candidate.evidence_url);
  end if;

  update bar_candidates
  set status = case
                 -- An error is retried until the third attempt.
                 when verdict = 'error' and c.attempts < 3 then 'pending'
                 else verdict
               end,
      researched_at = now(),
      evidence_url = left(finish_bar_candidate.evidence_url, 500),
      evidence_note = left(finish_bar_candidate.evidence_note, 500),
      model = finish_bar_candidate.model,
      usage = finish_bar_candidate.usage,
      error = left(finish_bar_candidate.error, 500),
      bar_id = target
  where osm_ref = ref;

  return target;
end;
$$;

-- ---------------------------------------------------------------------------
-- Client RPC: the map asks for the cells in view
-- ---------------------------------------------------------------------------

-- Queues the cells in view that were never imported (or are due for a refresh) and returns a summary:
-- { cells, pending, done, failed, outside, limited, too_wide }.
--   pending  = queued or being imported right now ("Looking for stout bars here…")
--   outside  = outside the region (Europe only for now)
--   limited  = new cells skipped because a daily limit was reached
--   too_wide = the view spans more than max_cells_per_request cells; nothing is queued
create function public.request_bar_cells(min_lat double precision, min_lng double precision,
                                         max_lat double precision, max_lng double precision)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
#variable_conflict use_column
declare
  uid uuid := require_profile();
  s jsonb := bar_cell_settings();
  size double precision := (s->>'cell_size_deg')::double precision;
  lat0 int; lat1 int; lng0 int; lng1 int;
  n_cells int;
  i int; j int;
  cid text;
  center_lat double precision; center_lng double precision;
  row_status text;
  user_new int; all_new int;
  queued_now int := 0;
  pending int := 0; done int := 0; failed int := 0; outside int := 0; limited int := 0;
begin
  if request_bar_cells.min_lat is null or request_bar_cells.max_lat is null
     or request_bar_cells.min_lng is null or request_bar_cells.max_lng is null
     or request_bar_cells.min_lat > request_bar_cells.max_lat
     or request_bar_cells.min_lng > request_bar_cells.max_lng
     or request_bar_cells.min_lat < -90 or request_bar_cells.max_lat > 90
     or request_bar_cells.min_lng < -180 or request_bar_cells.max_lng > 180 then
    raise exception 'invalid_bounds' using errcode = 'P0001';
  end if;

  lat0 := floor(request_bar_cells.min_lat / size);
  lat1 := floor(request_bar_cells.max_lat / size);
  lng0 := floor(request_bar_cells.min_lng / size);
  lng1 := floor(request_bar_cells.max_lng / size);
  n_cells := (lat1 - lat0 + 1) * (lng1 - lng0 + 1);
  if n_cells > (s->>'max_cells_per_request')::int then
    return jsonb_build_object('cells', n_cells, 'pending', 0, 'done', 0, 'failed', 0, 'outside', 0,
                              'limited', 0, 'too_wide', true);
  end if;

  select count(*) filter (where c.created_by = uid), count(*)
  into user_new, all_new
  from bar_cells c
  where c.created_at > now() - interval '24 hours' and c.created_by is not null;

  for i in lat0..lat1 loop
    for j in lng0..lng1 loop
      cid := i || ':' || j;
      center_lat := (i + 0.5) * size;
      center_lng := (j + 0.5) * size;

      if center_lat < (s->>'region_min_lat')::double precision or center_lat > (s->>'region_max_lat')::double precision
         or center_lng < (s->>'region_min_lng')::double precision or center_lng > (s->>'region_max_lng')::double precision then
        outside := outside + 1;
        continue;
      end if;

      select c.status into row_status from bar_cells c where c.id = cid;
      if not found then
        if user_new >= (s->>'max_new_cells_per_user')::int or all_new >= (s->>'max_new_cells_per_day')::int then
          limited := limited + 1;
          continue;
        end if;
        insert into bar_cells (id, min_lat, min_lng, max_lat, max_lng, created_by)
        values (cid, round((i * size)::numeric, 6), round((j * size)::numeric, 6),
                round(((i + 1) * size)::numeric, 6), round(((j + 1) * size)::numeric, 6), uid)
        on conflict (id) do nothing;
        if found then
          user_new := user_new + 1;
          all_new := all_new + 1;
          queued_now := queued_now + 1;
        end if;
        row_status := 'queued';
      elsif row_status = 'done' then
        -- Due for a refresh: import again in the background; the bars stay on the map meanwhile.
        update bar_cells c
        set status = 'queued', attempts = 0, next_attempt_at = now()
        where c.id = cid
          and c.imported_at < now() - make_interval(days => (s->>'refresh_after_days')::int);
        if found then
          queued_now := queued_now + 1;
        end if;
      end if;

      insert into bar_cell_requests (cell_id, user_id) values (cid, uid)
      on conflict (cell_id, user_id) do update set last_requested_at = now();

      case row_status
        when 'queued', 'importing' then pending := pending + 1;
        when 'done' then done := done + 1;
        when 'failed' then failed := failed + 1;
        else outside := outside + 1; -- out_of_region
      end case;
    end loop;
  end loop;

  -- New work: wake the importer now instead of waiting for the next cron minute.
  if queued_now > 0 then
    perform kick_bar_import('import_cells');
  end if;

  return jsonb_build_object('cells', n_cells, 'pending', pending, 'done', done, 'failed', failed,
                            'outside', outside, 'limited', limited, 'too_wide', false);
end;
$$;

-- Calls import-bars with an action, if the function URL and secret are in Vault. Returns the pg_net id.
create function public.kick_bar_import(action text)
returns bigint
language sql
security definer
set search_path = public
as $$
  select net.http_post(
    url := (select decrypted_secret from vault.decrypted_secrets where name = 'import_bars_url'),
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'x-worker-secret', (select decrypted_secret from vault.decrypted_secrets where name = 'import_worker_secret')
    ),
    body := jsonb_build_object('action', action),
    timeout_milliseconds := 150000
  )
  where exists (select 1 from vault.decrypted_secrets where name = 'import_bars_url');
$$;

-- ---------------------------------------------------------------------------
-- Import pipeline (service role only)
-- ---------------------------------------------------------------------------

-- Admin tool (SQL editor): queues every cell in a box, e.g. to fill a city ahead of a trip.
-- Skips cells outside the region and ones that already exist. At most 400 cells per call.
create function public.queue_bar_cells(min_lat double precision, min_lng double precision,
                                       max_lat double precision, max_lng double precision)
returns int
language plpgsql
security definer
set search_path = public
as $$
declare
  s jsonb := bar_cell_settings();
  size double precision := (s->>'cell_size_deg')::double precision;
  i int; j int;
  n int := 0;
begin
  if (floor(max_lat / size) - floor(min_lat / size) + 1) * (floor(max_lng / size) - floor(min_lng / size) + 1) > 400 then
    raise exception 'too_many_cells' using errcode = 'P0001';
  end if;
  for i in floor(min_lat / size)::int..floor(max_lat / size)::int loop
    for j in floor(min_lng / size)::int..floor(max_lng / size)::int loop
      continue when (i + 0.5) * size < (s->>'region_min_lat')::double precision
                 or (i + 0.5) * size > (s->>'region_max_lat')::double precision
                 or (j + 0.5) * size < (s->>'region_min_lng')::double precision
                 or (j + 0.5) * size > (s->>'region_max_lng')::double precision;
      insert into bar_cells (id, min_lat, min_lng, max_lat, max_lng)
      values (i || ':' || j, round((i * size)::numeric, 6), round((j * size)::numeric, 6),
              round(((i + 1) * size)::numeric, 6), round(((j + 1) * size)::numeric, 6))
      on conflict (id) do nothing;
      if found then n := n + 1; end if;
    end loop;
  end loop;
  return n;
end;
$$;

-- Hands out up to n cells to an import run: queued or failed cells whose wait is over, and cells
-- stuck in "importing" (a run that died) after 5 minutes. New cells first.
create function public.claim_bar_cells(n int)
returns setof public.bar_cells
language sql
security definer
set search_path = public
as $$
  update bar_cells c
  set status = 'importing', claimed_at = now(), attempts = c.attempts + 1
  where c.id in (
    select id from bar_cells
    where (status in ('queued', 'failed') and next_attempt_at <= now())
       or (status = 'importing' and claimed_at < now() - interval '5 minutes')
    order by (status = 'queued') desc, created_at, id
    limit greatest(least(n, 10), 0)
    for update skip locked
  )
  returning c.*;
$$;

-- A fetch failed: try again after 1, 2, 4, 8 minutes; after max_import_attempts the cell rests a day.
create function public.fail_bar_cell(cell_id text, error text)
returns void
language sql
security definer
set search_path = public
as $$
  update bar_cells c
  set status = case when c.attempts >= (bar_cell_settings()->>'max_import_attempts')::int then 'failed' else 'queued' end,
      next_attempt_at = case
                          when c.attempts >= (bar_cell_settings()->>'max_import_attempts')::int then now() + interval '1 day'
                          else now() + make_interval(mins => power(2, greatest(c.attempts - 1, 0))::int)
                        end,
      attempts = case when c.attempts >= (bar_cell_settings()->>'max_import_attempts')::int then 0 else c.attempts end,
      last_error = left(fail_bar_cell.error, 500)
  where c.id = fail_bar_cell.cell_id;
$$;

-- Stores one imported cell. candidates is a JSON array of
--   { osm_ref, name, address, lat, lng, tags, verdict ('yes' | 'likely' | 'unknown'), note }
-- with the free verdict already worked out by the function. Known candidates keep their research,
-- but a free yes/likely upgrades an unknown one. yes/likely candidates without a bar go on the map.
-- in_region = false marks the cell out_of_region and stores nothing. wants_research = false skips
-- the paid research for this cell (e.g. where the country prior already covers the pubs).
-- Returns { candidates, bars }.
create function public.store_cell_import(cell_id text, country text, label text, candidates jsonb,
                                         in_region boolean default true, wants_research boolean default true)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  ref text;
  placed int := 0;
  total int := 0;
begin
  perform 1 from bar_cells c where c.id = store_cell_import.cell_id for update;
  if not found then
    raise exception 'cell_not_found' using errcode = 'P0001';
  end if;

  if not in_region then
    update bar_cells c
    set status = 'out_of_region', country = left(store_cell_import.country, 8), label = left(store_cell_import.label, 200),
        imported_at = now(), attempts = 0, last_error = null, candidate_count = 0, bar_count = 0,
        research_status = 'skipped'
    where c.id = store_cell_import.cell_id;
    return jsonb_build_object('candidates', 0, 'bars', 0);
  end if;

  insert into bar_candidates as bc (osm_ref, area, cell, name, address, lat, lng, tags, status,
                                    researched_at, evidence_note, model, usage)
  select distinct on (x.osm_ref) x.osm_ref, 'cell:' || store_cell_import.cell_id, store_cell_import.cell_id, x.name, left(x.address, 300),
         x.lat, x.lng, coalesce(x.tags, '{}'), x.verdict,
         now(), left(x.note, 500), 'osm', '{"cost_usd": 0}'::jsonb
  from jsonb_to_recordset(coalesce(candidates, '[]')) as x(osm_ref text, name text, address text, lat double precision,
                                                           lng double precision, tags jsonb, verdict text, note text)
  where x.verdict in ('yes', 'likely', 'unknown')
  on conflict (osm_ref) do update
  set cell = excluded.cell,
      name = excluded.name,
      address = coalesce(excluded.address, bc.address),
      lat = excluded.lat,
      lng = excluded.lng,
      tags = excluded.tags,
      status = case when bc.status in ('unknown', 'pending', 'error') and excluded.status in ('yes', 'likely')
                    then excluded.status else bc.status end,
      evidence_note = case when bc.status in ('unknown', 'pending', 'error') and excluded.status in ('yes', 'likely')
                           then excluded.evidence_note else bc.evidence_note end,
      model = case when bc.status in ('unknown', 'pending', 'error') and excluded.status in ('yes', 'likely')
                   then 'osm' else bc.model end,
      researched_at = coalesce(bc.researched_at, excluded.researched_at);

  get diagnostics total = row_count;

  for ref in
    select c.osm_ref from bar_candidates c
    where c.cell = store_cell_import.cell_id and c.status in ('yes', 'likely') and c.bar_id is null
    order by c.osm_ref
  loop
    perform place_candidate_bar(ref, (select status from bar_candidates where osm_ref = ref),
                                (select evidence_url from bar_candidates where osm_ref = ref));
    placed := placed + 1;
  end loop;

  update bar_cells c
  set status = 'done', country = left(store_cell_import.country, 8), label = left(store_cell_import.label, 200),
      imported_at = now(), attempts = 0, last_error = null,
      candidate_count = (select count(*) from bar_candidates bc where bc.cell = c.id),
      bar_count = (select count(*) from bar_candidates bc where bc.cell = c.id and bc.bar_id is not null),
      research_status = case
                          when c.research_status = 'done' then 'done'
                          when not wants_research then 'skipped'
                          else 'none'
                        end
  where c.id = store_cell_import.cell_id;

  return jsonb_build_object('candidates', total, 'bars', placed);
end;
$$;

-- ---------------------------------------------------------------------------
-- Paid research per cell (service role only)
-- ---------------------------------------------------------------------------

-- Hands out the cell most worth researching: imported, not researched yet, with unknown candidates,
-- asked for by the most people in the last 30 days. Stuck claims free up after 10 minutes. A cell
-- gets at most 3 paid tries, so one that keeps failing can't eat the monthly budget.
create function public.claim_research_cell()
returns setof public.bar_cells
language sql
security definer
set search_path = public
as $$
  update bar_cells c
  set research_status = 'researching', research_claimed_at = now(), research_attempts = c.research_attempts + 1
  where c.id = (
    select bc.id from bar_cells bc
    where bc.status = 'done'
      and bc.research_attempts < 3
      and (bc.research_status = 'none'
           or (bc.research_status = 'researching' and bc.research_claimed_at < now() - interval '10 minutes'))
      and exists (select 1 from bar_candidates x where x.cell = bc.id and x.status = 'unknown')
    order by (select count(*) from bar_cell_requests r
              where r.cell_id = bc.id and r.last_requested_at > now() - interval '30 days') desc,
             bc.imported_at, bc.id
    limit 1
    for update skip locked
  )
  returning c.*;
$$;

-- Ends a research claim. outcome: 'done' (researched), 'skipped' (nothing to research),
-- 'none' (given back unused, e.g. no budget left: the try doesn't count), or 'retry' (the paid call
-- failed: the try counts; after the third the cell is skipped).
create function public.finish_cell_research(cell_id text, outcome text, note text default null)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if outcome not in ('done', 'none', 'skipped', 'retry') then
    raise exception 'invalid_outcome' using errcode = 'P0001';
  end if;
  update bar_cells c
  set research_status = case
                          when outcome = 'retry' and c.research_attempts >= 3 then 'skipped'
                          when outcome = 'retry' then 'none'
                          else outcome
                        end,
      research_attempts = case when outcome = 'none' then greatest(c.research_attempts - 1, 0) else c.research_attempts end,
      researched_at = case when outcome = 'done' then now() else c.researched_at end,
      research_note = left(finish_cell_research.note, 500),
      bar_count = (select count(*) from bar_candidates bc where bc.cell = c.id and bc.bar_id is not null)
  where c.id = finish_cell_research.cell_id;
end;
$$;

-- Hard monthly cap. Reserves amount_usd for one paid call of this kind in the current UTC month,
-- only if the month's total stays within cap_usd. Returns the month on success, null when refused
-- (a refused call is not counted). Settle the real cost afterwards with settle_paid_spend.
create function public.reserve_paid_spend(kind text, amount_usd numeric, cap_usd numeric)
returns date
language plpgsql
security definer
set search_path = public
as $$
#variable_conflict use_column
declare
  this_month date := date_trunc('month', now() at time zone 'utc')::date;
  total numeric;
begin
  if amount_usd is null or amount_usd < 0 or cap_usd is null or amount_usd > cap_usd then
    return null;
  end if;
  insert into paid_usage as u (month, kind, calls, cost_usd)
  values (this_month, reserve_paid_spend.kind, 1, amount_usd)
  on conflict (month, kind) do update
    set calls = u.calls + 1, cost_usd = u.cost_usd + excluded.cost_usd
    where u.cost_usd + excluded.cost_usd <= cap_usd
  returning u.cost_usd into total;
  return case when total is not null then this_month end;
end;
$$;

-- Replaces a reservation with the real cost (never below zero).
create function public.settle_paid_spend(kind text, month date, reserved_usd numeric, actual_usd numeric)
returns void
language sql
security definer
set search_path = public
as $$
  update paid_usage u
  set cost_usd = greatest(u.cost_usd - coalesce(reserved_usd, 0) + coalesce(actual_usd, 0), 0)
  where u.month = settle_paid_spend.month and u.kind = settle_paid_spend.kind;
$$;

-- ---------------------------------------------------------------------------
-- Cron: the old per-pub research job stops; two new jobs keep imports and cell research moving.
-- ---------------------------------------------------------------------------

select cron.unschedule('import-bars-research')
where exists (select 1 from cron.job where jobname = 'import-bars-research');

drop function public.request_bar_import(text);

select cron.schedule(
  'import-bars-cells',
  '* * * * *',
  $job$
    select public.kick_bar_import('import_cells')
    where exists (
      select 1 from public.bar_cells
      where (status in ('queued', 'failed') and next_attempt_at <= now())
         or (status = 'importing' and claimed_at < now() - interval '5 minutes')
    );
  $job$
);

select cron.schedule(
  'import-bars-cell-research',
  '* * * * *',
  $job$
    select public.kick_bar_import('research_cells')
    where exists (
      select 1 from public.bar_cells c
      where c.status = 'done'
        and c.research_attempts < 3
        and (c.research_status = 'none'
             or (c.research_status = 'researching' and c.research_claimed_at < now() - interval '10 minutes'))
        and exists (select 1 from public.bar_candidates x where x.cell = c.id and x.status = 'unknown')
    );
  $job$
);

-- ---------------------------------------------------------------------------
-- Grants. New functions are executable by authenticated by default; lock the internal ones down.
-- ---------------------------------------------------------------------------

revoke execute on function public.bar_cell_settings() from public, anon, authenticated;
revoke execute on function public.place_candidate_bar(text, text, text) from public, anon, authenticated;
revoke execute on function public.finish_bar_candidate(text, text, text, text, text, jsonb, text) from public, anon, authenticated;
revoke execute on function public.kick_bar_import(text) from public, anon, authenticated;
revoke execute on function public.queue_bar_cells(double precision, double precision, double precision, double precision) from public, anon, authenticated;
revoke execute on function public.claim_bar_cells(int) from public, anon, authenticated;
revoke execute on function public.fail_bar_cell(text, text) from public, anon, authenticated;
revoke execute on function public.store_cell_import(text, text, text, jsonb, boolean, boolean) from public, anon, authenticated;
revoke execute on function public.claim_research_cell() from public, anon, authenticated;
revoke execute on function public.finish_cell_research(text, text, text) from public, anon, authenticated;
revoke execute on function public.reserve_paid_spend(text, numeric, numeric) from public, anon, authenticated;
revoke execute on function public.settle_paid_spend(text, date, numeric, numeric) from public, anon, authenticated;

revoke execute on function public.request_bar_cells(double precision, double precision, double precision, double precision) from public, anon;
grant execute on function public.request_bar_cells(double precision, double precision, double precision, double precision) to authenticated;

grant execute on function public.finish_bar_candidate(text, text, text, text, text, jsonb, text) to service_role;
grant execute on function public.claim_bar_cells(int) to service_role;
grant execute on function public.fail_bar_cell(text, text) to service_role;
grant execute on function public.store_cell_import(text, text, text, jsonb, boolean, boolean) to service_role;
grant execute on function public.claim_research_cell() to service_role;
grant execute on function public.finish_cell_research(text, text, text) to service_role;
grant execute on function public.reserve_paid_spend(text, numeric, numeric) to service_role;
grant execute on function public.settle_paid_spend(text, date, numeric, numeric) to service_role;
grant execute on function public.queue_bar_cells(double precision, double precision, double precision, double precision) to service_role;
