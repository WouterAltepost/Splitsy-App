-- Pre-TestFlight feedback (2026-11-12): two more map filters, "Serves food" and "Live music". Same model as the
-- terrace and football (20261103180000_bar_features.sql): shared facts on the bar, null means unknown, any
-- signed-in user sets or corrects them with set_bar_feature. Imported bars are seeded from OpenStreetMap:
-- food from `food`/`kitchen` (yes/no) or any `cuisine` tag, live music from `live_music` (yes/no).
-- Existing bars are seeded from the tags their import kept, which include `cuisine` but not `food` or
-- `live_music`, so most start unknown and fill up from the app. Reference: docs/API.md.

alter table public.bars
  add column serves_food     boolean,
  add column has_live_music  boolean;

-- OSM seeds, one place for both the backfill and new imports.
create function public.osm_serves_food(tags jsonb)
returns boolean
language sql
immutable
set search_path = public
as $$
  select case
    when tags->>'food' = 'yes' or tags->>'kitchen' = 'yes' then true
    when tags->>'food' = 'no' then false
    when nullif(btrim(tags->>'cuisine'), '') is not null then true
  end;
$$;

create function public.osm_has_live_music(tags jsonb)
returns boolean
language sql
immutable
set search_path = public
as $$
  select case tags->>'live_music' when 'yes' then true when 'no' then false end;
$$;

revoke execute on function public.osm_serves_food(jsonb) from public, anon, authenticated;
revoke execute on function public.osm_has_live_music(jsonb) from public, anon, authenticated;

update public.bars b
set serves_food = osm_serves_food(c.tags),
    has_live_music = osm_has_live_music(c.tags)
from public.bar_candidates c
where c.bar_id = b.id
  and (osm_serves_food(c.tags) is not null or osm_has_live_music(c.tags) is not null);

-- Now takes 'terrace', 'football', 'food' or 'live_music'. Same signature, so old app builds keep working.
create or replace function public.set_bar_feature(bar_id uuid, feature text, value boolean)
returns public.bars
language plpgsql
security definer
set search_path = public
as $$
declare
  uid uuid := require_profile();
  updated bars;
begin
  if set_bar_feature.feature not in ('terrace', 'football', 'food', 'live_music') or set_bar_feature.feature is null then
    raise exception 'invalid_feature' using errcode = 'P0001';
  end if;

  update bars b
  set has_terrace = case when set_bar_feature.feature = 'terrace' then set_bar_feature.value else b.has_terrace end,
      shows_football = case when set_bar_feature.feature = 'football' then set_bar_feature.value else b.shows_football end,
      serves_food = case when set_bar_feature.feature = 'food' then set_bar_feature.value else b.serves_food end,
      has_live_music = case when set_bar_feature.feature = 'live_music' then set_bar_feature.value else b.has_live_music end,
      features_updated_by = uid,
      features_updated_at = now()
  where b.id = set_bar_feature.bar_id
  returning * into updated;

  if not found then
    raise exception 'bar_not_found' using errcode = 'P0001';
  end if;
  return updated;
end;
$$;

-- Same as in 20261111120000_bar_cells.sql, plus the food and live music seeds on insert.
create or replace function public.place_candidate_bar(ref text, verdict text, evidence_url text)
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
    -- Terrace, food and live music are seeded from OSM tags, as for the first imported bars.
    insert into bars (name, address, lat, lng, source, osm_ref, stout_confidence, stout_evidence_url,
                      has_terrace, serves_food, has_live_music)
    values (c.name, c.address, c.lat, c.lng, 'osm', c.osm_ref, verdict, left(place_candidate_bar.evidence_url, 500),
            case c.tags->>'outdoor_seating' when 'yes' then true when 'no' then false end,
            osm_serves_food(c.tags), osm_has_live_music(c.tags))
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
