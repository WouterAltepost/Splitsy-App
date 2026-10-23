-- Phase 03b: bars imported from OpenStreetMap and researched by the import-bars function,
-- plus pour ratings (1-10, one per user per bar).

create extension if not exists pg_cron;
create extension if not exists pg_net;

-- ---------------------------------------------------------------------------
-- bars: where a bar came from, the research verdict, and rating aggregates
-- ---------------------------------------------------------------------------

alter table public.bars
  add column source             text not null default 'user' check (source in ('user', 'osm')),
  add column osm_ref            text unique check (osm_ref ~ '^(node|way|relation)/[0-9]+$'),
  add column stout_confidence   text check (stout_confidence in ('yes', 'likely')),
  add column stout_evidence_url text check (char_length(stout_evidence_url) <= 500),
  add column rating_count       int not null default 0 check (rating_count >= 0),
  add column rating_avg         numeric(3, 1) check (rating_avg between 1 and 10);

-- ---------------------------------------------------------------------------
-- bar_candidates: every OSM pub/bar of an imported area, with its research state.
-- Internal to the import pipeline: no client access at all.
-- ---------------------------------------------------------------------------

create table public.bar_candidates (
  osm_ref        text primary key check (osm_ref ~ '^(node|way|relation)/[0-9]+$'),
  area           text not null,
  name           text not null check (char_length(btrim(name)) between 1 and 120),
  address        text check (char_length(address) <= 300),
  lat            double precision not null check (lat between -90 and 90),
  lng            double precision not null check (lng between -180 and 180),
  tags           jsonb not null default '{}',
  status         text not null default 'pending'
                   check (status in ('pending', 'researching', 'yes', 'likely', 'no', 'unknown', 'error')),
  attempts       int not null default 0,
  claimed_at     timestamptz,
  researched_at  timestamptz,
  evidence_url   text,
  evidence_note  text,
  model          text,
  usage          jsonb,
  error          text,
  bar_id         uuid references public.bars (id) on delete set null,
  created_at     timestamptz not null default now()
);

create index bar_candidates_status_idx on public.bar_candidates (status);
create index bar_candidates_researched_idx on public.bar_candidates (researched_at);

alter table public.bar_candidates enable row level security;
revoke all on public.bar_candidates from anon, authenticated;

-- ---------------------------------------------------------------------------
-- bar_ratings: how good the pint is at a bar, 1-10. One row per user per bar.
-- Clients read only their own rows; everyone sees the aggregates on bars.
-- ---------------------------------------------------------------------------

create table public.bar_ratings (
  bar_id      uuid not null references public.bars (id) on delete cascade,
  user_id     uuid not null references public.profiles (id) on delete cascade,
  rating      int not null check (rating between 1 and 10),
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  primary key (bar_id, user_id)
);

create index bar_ratings_user_idx on public.bar_ratings (user_id);

alter table public.bar_ratings enable row level security;
revoke all on public.bar_ratings from anon, authenticated;
grant select on public.bar_ratings to authenticated;

create policy "bar_ratings_select_own" on public.bar_ratings
  for select to authenticated
  using (user_id = (select auth.uid()));

-- Keeps bars.rating_count and bars.rating_avg in step with bar_ratings.
create function public.refresh_bar_rating(target uuid)
returns void
language sql
security definer
set search_path = public
as $$
  update bars b
  set rating_count = s.n,
      rating_avg = s.avg
  from (
    select count(*)::int as n, round(avg(r.rating), 1) as avg
    from bar_ratings r
    where r.bar_id = target
  ) s
  where b.id = target;
$$;

create function public.bar_ratings_changed()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if tg_op in ('INSERT', 'UPDATE') then
    perform refresh_bar_rating(new.bar_id);
  end if;
  if tg_op in ('UPDATE', 'DELETE') and (tg_op = 'DELETE' or old.bar_id <> new.bar_id) then
    perform refresh_bar_rating(old.bar_id);
  end if;
  return null;
end;
$$;

create trigger bar_ratings_aggregate
  after insert or update or delete on public.bar_ratings
  for each row execute function public.bar_ratings_changed();

-- ---------------------------------------------------------------------------
-- Rating RPCs
-- ---------------------------------------------------------------------------

-- Sets (or changes) the caller's rating for a bar. Returns the bar with fresh aggregates.
create function public.rate_bar(bar_id uuid, rating int)
returns public.bars
language plpgsql
security definer
set search_path = public
as $$
declare
  uid uuid := require_profile();
  result bars;
begin
  if rate_bar.rating is null or rate_bar.rating not between 1 and 10 then
    raise exception 'invalid_rating' using errcode = 'P0001';
  end if;
  if not exists (select 1 from bars b where b.id = rate_bar.bar_id) then
    raise exception 'bar_not_found' using errcode = 'P0001';
  end if;

  insert into bar_ratings (bar_id, user_id, rating)
  values (rate_bar.bar_id, uid, rate_bar.rating)
  on conflict on constraint bar_ratings_pkey
  do update set rating = excluded.rating, updated_at = now();

  select b.* into result from bars b where b.id = rate_bar.bar_id;
  return result;
end;
$$;

-- Removes the caller's rating for a bar. Returns the bar with fresh aggregates.
create function public.clear_bar_rating(bar_id uuid)
returns public.bars
language plpgsql
security definer
set search_path = public
as $$
declare
  uid uuid := require_uid();
  result bars;
begin
  delete from bar_ratings r where r.bar_id = clear_bar_rating.bar_id and r.user_id = uid;
  select b.* into result from bars b where b.id = clear_bar_rating.bar_id;
  if not found then
    raise exception 'bar_not_found' using errcode = 'P0001';
  end if;
  return result;
end;
$$;

-- The caller's rating for a bar, or null.
create function public.my_bar_rating(bar_id uuid)
returns int
language sql
stable
set search_path = public
as $$
  select r.rating from bar_ratings r
  where r.bar_id = my_bar_rating.bar_id and r.user_id = auth.uid();
$$;

-- A bar plus its distance and weighted rating, for best_bars_nearby. A composite type
-- (like nearby_bar) because RETURNS TABLE columns would clash with the lat/lng parameters.
create type public.rated_bar as (
  id                 uuid,
  name               text,
  address            text,
  lat                double precision,
  lng                double precision,
  status             text,
  confirmed_at       timestamptz,
  created_by         uuid,
  created_at         timestamptz,
  source             text,
  osm_ref            text,
  stout_confidence   text,
  stout_evidence_url text,
  rating_count       int,
  rating_avg         numeric,
  distance_m         double precision,
  weighted_rating    double precision
);

-- "Best pours nearby": rated bars within radius_m, ranked by an IMDb-style weighted rating
-- (v / (v + m)) * R + (m / (v + m)) * C, with m = 3 and a fixed prior C = 6: every bar starts as if
-- it had three middling ratings. (IMDb uses the global mean for C, but with few ratings that mean
-- is itself skewed, and a lone 10 would win.) One 10 can't outrank three 9s.
create function public.best_bars_nearby(lat double precision, lng double precision,
                                        radius_m double precision default 3000,
                                        max_results int default 20)
returns setof public.rated_bar
language sql
stable
set search_path = public
as $$
  with params as (
    select least(greatest(coalesce(best_bars_nearby.radius_m, 3000), 1), 50000) as radius,
           least(greatest(coalesce(best_bars_nearby.max_results, 20), 1), 50) as max_rows,
           3.0::double precision as min_votes,
           6.0::double precision as prior_rating
  ),
  nearby as (
    select b.*, haversine_m(best_bars_nearby.lat, best_bars_nearby.lng, b.lat, b.lng) as distance_m
    from bars b, params p
    where b.rating_count > 0
      and b.lat between best_bars_nearby.lat - p.radius / 111000.0 and best_bars_nearby.lat + p.radius / 111000.0
  ),
  ranked as (
    select n.*,
           (n.rating_count / (n.rating_count + p.min_votes)) * n.rating_avg::double precision
             + (p.min_votes / (n.rating_count + p.min_votes)) * p.prior_rating as weighted_rating
    from nearby n, params p
    where n.distance_m <= p.radius
  )
  select row(r.id, r.name, r.address, r.lat, r.lng, r.status, r.confirmed_at, r.created_by, r.created_at,
             r.source, r.osm_ref, r.stout_confidence, r.stout_evidence_url, r.rating_count, r.rating_avg,
             r.distance_m, r.weighted_rating)::rated_bar
  from ranked r
  order by r.weighted_rating desc, r.rating_count desc, r.distance_m
  limit (select max_rows from params);
$$;

-- ---------------------------------------------------------------------------
-- Import pipeline (service role and cron only)
-- ---------------------------------------------------------------------------

-- Hands out up to n pending candidates to a research run. Stuck "researching" rows
-- (a run that died) become claimable again after 10 minutes.
create function public.claim_bar_candidates(n int)
returns setof public.bar_candidates
language sql
security definer
set search_path = public
as $$
  update bar_candidates c
  set status = 'researching', claimed_at = now(), attempts = c.attempts + 1
  where c.osm_ref in (
    select osm_ref from bar_candidates
    where status = 'pending'
       or (status = 'researching' and claimed_at < now() - interval '10 minutes')
    order by created_at, osm_ref
    limit greatest(least(n, 20), 0)
    for update skip locked
  )
  returning c.*;
$$;

-- Stores a research verdict. For "yes" and "likely" the bar is put on the map: linked to a bar
-- that already has this OSM ref, or to a user-added bar with the same name within 30 m,
-- or inserted as a new imported bar. Returns the bar id (null for other verdicts).
create function public.finish_bar_candidate(ref text, verdict text, evidence_url text,
                                            evidence_note text, model text, usage jsonb,
                                            error text default null)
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
  if verdict not in ('yes', 'likely', 'no', 'unknown', 'error') then
    raise exception 'invalid_verdict' using errcode = 'P0001';
  end if;
  select * into c from bar_candidates where osm_ref = ref for update;
  if not found then
    raise exception 'candidate_not_found' using errcode = 'P0001';
  end if;

  if verdict in ('yes', 'likely') then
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
      insert into bars (name, address, lat, lng, source, osm_ref, stout_confidence, stout_evidence_url)
      values (c.name, c.address, c.lat, c.lng, 'osm', c.osm_ref, verdict, left(finish_bar_candidate.evidence_url, 500))
      returning id into target;
    else
      update bars
      set osm_ref = c.osm_ref,
          stout_confidence = verdict,
          stout_evidence_url = left(finish_bar_candidate.evidence_url, 500),
          address = coalesce(bars.address, c.address)
      where id = target;
    end if;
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

-- Asks import-bars to import an area ("amsterdam"). Run from the SQL editor or the CLI.
-- The function URL and the shared secret live in Vault (see docs/API.md).
create function public.request_bar_import(area text)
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
    body := jsonb_build_object('action', 'import', 'area', area),
    timeout_milliseconds := 120000
  );
$$;

-- Every minute, while there's research to do, start a research run.
select cron.schedule(
  'import-bars-research',
  '* * * * *',
  $job$
    select net.http_post(
      url := (select decrypted_secret from vault.decrypted_secrets where name = 'import_bars_url'),
      headers := jsonb_build_object(
        'Content-Type', 'application/json',
        'x-worker-secret', (select decrypted_secret from vault.decrypted_secrets where name = 'import_worker_secret')
      ),
      body := '{"action":"research"}'::jsonb,
      timeout_milliseconds := 150000
    )
    where exists (
      select 1 from public.bar_candidates
      where status = 'pending'
         or (status = 'researching' and claimed_at < now() - interval '10 minutes')
    )
    and exists (select 1 from vault.decrypted_secrets where name = 'import_bars_url');
  $job$
);

-- ---------------------------------------------------------------------------
-- Grants. New functions are executable by authenticated by default; lock the internal ones down.
-- ---------------------------------------------------------------------------

revoke execute on function public.refresh_bar_rating(uuid) from public, anon, authenticated;
revoke execute on function public.bar_ratings_changed() from public, anon, authenticated;
revoke execute on function public.claim_bar_candidates(int) from public, anon, authenticated;
revoke execute on function public.finish_bar_candidate(text, text, text, text, text, jsonb, text) from public, anon, authenticated;
revoke execute on function public.request_bar_import(text) from public, anon, authenticated;

revoke execute on function public.rate_bar(uuid, int) from public, anon;
revoke execute on function public.clear_bar_rating(uuid) from public, anon;
revoke execute on function public.my_bar_rating(uuid) from public, anon;
revoke execute on function public.best_bars_nearby(double precision, double precision, double precision, int) from public, anon;
grant execute on function public.rate_bar(uuid, int) to authenticated;
grant execute on function public.clear_bar_rating(uuid) to authenticated;
grant execute on function public.my_bar_rating(uuid) to authenticated;
grant execute on function public.best_bars_nearby(double precision, double precision, double precision, int) to authenticated;

grant execute on function public.claim_bar_candidates(int) to service_role;
grant execute on function public.finish_bar_candidate(text, text, text, text, text, jsonb, text) to service_role;
