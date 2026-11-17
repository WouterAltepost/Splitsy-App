-- Phase 10 batch 3 (17 Nov 2026): bars in the founders portal.
--
-- * Bar reports and suggestions are decided in the portal (replacing supabase/scripts/bar_reports.ts). The admin_*
--   wrappers call the same functions the script did (keep_reported_bar, remove_reported_bar, approve_suggested_bar,
--   reject_suggested_bar), so strikes, Scout tips, the notices in the app and the import candidate's "no" stay
--   exactly as they were.
-- * The bars editor: name, address, pin, opening hours (new column, seeded from OpenStreetMap), food, music,
--   terrace, football and "confirmed pours stout" (stout_confidence 'yes').
-- * Adding a bar by hand (OpenStreetMap search or a pin), merging duplicates and deleting a bar.
-- * Photos: our own uploads (private bucket bar-photos, shown first by bar-photos in build 11 and later), and
--   hiding or putting first one of Google's photos. Google's terms don't allow storing photo names, so those two
--   choices are stored as positions in Google's list (google_photos_hidden, google_photo_cover).

alter table public.bars
  add column opening_hours text check (char_length(opening_hours) <= 300),
  add column google_photos_hidden int[] not null default '{}',
  add column google_photo_cover int check (google_photo_cover between 0 and 20);

update public.bars b
set opening_hours = left(c.tags ->> 'opening_hours', 300)
from public.bar_candidates c
where c.osm_ref = b.osm_ref and b.opening_hours is null and nullif(c.tags ->> 'opening_hours', '') is not null;

-- ---------------------------------------------------------------------------
-- Our own bar photos
-- ---------------------------------------------------------------------------

create table public.bar_uploads (
  id          uuid primary key default gen_random_uuid(),
  bar_id      uuid not null references public.bars (id) on delete cascade,
  path        text not null unique check (char_length(path) <= 300),
  width       int check (width between 1 and 20000),
  height      int check (height between 1 and 20000),
  hidden      boolean not null default false,
  created_by  uuid references public.profiles (id) on delete set null,
  created_at  timestamptz not null default now()
);
create index bar_uploads_bar_idx on public.bar_uploads (bar_id, created_at);
alter table public.bar_uploads enable row level security;
revoke all on public.bar_uploads from anon, authenticated;

-- Private: only the server (portal and bar-photos) reads and writes it, through signed URLs.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('bar-photos', 'bar-photos', false, 5242880, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do nothing;

-- The storage objects that go with a bar (uploads), for the server to delete after the rows.
create function public.bar_upload_objects(target uuid)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select coalesce(jsonb_agg(jsonb_build_object('bucket', 'bar-photos', 'path', u.path)), '[]'::jsonb)
  from bar_uploads u where u.bar_id = target;
$$;
revoke execute on function public.bar_upload_objects(uuid) from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- Bar reports and suggestions
-- ---------------------------------------------------------------------------

-- Open reports, waiting suggestions and the offenders list, in one call.
create function public.admin_bar_tips(actor uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  perform require_staff(actor, 'view');
  return jsonb_build_object(
    'reports', coalesce((select jsonb_agg(to_jsonb(r) || jsonb_build_object(
                           'lat', b.lat, 'lng', b.lng, 'country', b.country, 'stout_confidence', b.stout_confidence,
                           'check_model', c.model, 'checked_at', c.checked_at,
                           'reporters', (select coalesce(jsonb_agg(p.username), '[]'::jsonb)
                                         from bar_reports x join profiles p on p.id = x.reporter_id
                                         where x.bar_id = r.bar_id and x.status = 'open')))
                         from open_bar_reports() r
                         join bars b on b.id = r.bar_id
                         left join bar_report_checks c on c.bar_id = r.bar_id), '[]'::jsonb),
    'suggestions', coalesce((select jsonb_agg(to_jsonb(s) || jsonb_build_object(
                               'lat', b.lat, 'lng', b.lng, 'suggested_by_id', b.created_by))
                             from open_bar_suggestions() s join bars b on b.id = s.bar_id), '[]'::jsonb),
    'offenders', coalesce((select jsonb_agg(to_jsonb(o)) from map_tip_offenders() o), '[]'::jsonb)
  );
end;
$$;

-- keep: the bar stays (reporters get a strike; a "serves stout" check marks it as pouring). remove: the bar goes
-- with every split there (reporters get a confirmed tip; the import candidate becomes "no"). Returns the storage
-- objects to delete. Founders and admins.
create function public.admin_resolve_bar_report(actor uuid, bar_id uuid, decision text, reason text default null)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
#variable_conflict use_variable
declare
  label text;
  open_count int;
  objects jsonb := '[]'::jsonb;
begin
  perform require_staff(actor, 'bar_tips');
  if decision is null or decision not in ('keep', 'remove') then
    raise exception 'invalid_action' using errcode = 'P0001';
  end if;
  select b.name into label from bars b where b.id = admin_resolve_bar_report.bar_id;
  select count(*) into open_count from bar_reports r where r.bar_id = admin_resolve_bar_report.bar_id and r.status = 'open';
  if label is null or open_count = 0 then
    raise exception 'not_found' using errcode = 'P0002';
  end if;

  if decision = 'keep' then
    perform keep_reported_bar(admin_resolve_bar_report.bar_id);
  else
    if char_length(btrim(coalesce(reason, ''))) < 3 then
      raise exception 'reason_required' using errcode = 'P0001';
    end if;
    objects := bar_upload_objects(admin_resolve_bar_report.bar_id);
    select objects || coalesce(jsonb_agg(jsonb_build_object('bucket', 'scans', 'path', regexp_replace(x.photo_path, '^scans/', ''))), '[]'::jsonb)
      into objects
    from remove_reported_bar(admin_resolve_bar_report.bar_id) x;
  end if;

  perform log_admin_action(actor, 'bar_report.' || decision, 'bar', admin_resolve_bar_report.bar_id::text, label,
                           reason, jsonb_build_object('reports', open_count,
                                                      'objects_deleted', jsonb_array_length(objects)));
  return jsonb_build_object('objects', objects);
end;
$$;

-- approve: the bar goes public and confirmed, the suggester's waiting splits count, a confirmed tip. reject: the
-- bar is deleted (its splits become "not at a bar"), a strike for the suggester. Founders and admins.
create function public.admin_decide_suggestion(actor uuid, bar_id uuid, decision text, reason text default null)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
#variable_conflict use_variable
declare
  label text;
  suggester text;
  objects jsonb := '[]'::jsonb;
begin
  perform require_staff(actor, 'bar_tips');
  if decision is null or decision not in ('approve', 'reject') then
    raise exception 'invalid_action' using errcode = 'P0001';
  end if;
  select b.name, p.username into label, suggester
  from bars b left join profiles p on p.id = b.created_by
  where b.id = admin_decide_suggestion.bar_id and b.pending_review;
  if label is null then
    raise exception 'not_found' using errcode = 'P0002';
  end if;
  if decision = 'approve' then
    perform approve_suggested_bar(admin_decide_suggestion.bar_id);
  else
    objects := bar_upload_objects(admin_decide_suggestion.bar_id);
    perform reject_suggested_bar(admin_decide_suggestion.bar_id);
  end if;
  perform log_admin_action(actor, 'suggestion.' || decision, 'bar', admin_decide_suggestion.bar_id::text, label,
                           reason, jsonb_build_object('suggested_by', suggester));
  return jsonb_build_object('objects', objects);
end;
$$;

-- ---------------------------------------------------------------------------
-- The bars editor
-- ---------------------------------------------------------------------------

-- Search and filters. stout: any | yes | likely | unknown. reported: only bars with open reports. pending: only
-- suggestions waiting for a decision.
create function public.admin_bars(actor uuid, query text default '', country_filter text default '', stout_filter text default 'any',
                                  reported_only boolean default false, pending_only boolean default false,
                                  max_rows int default 50, skip int default 0)
returns table (id uuid, name text, address text, lat double precision, lng double precision, country text,
               status text, stout_confidence text, source text, osm_ref text, pending_review boolean,
               rating_avg numeric, rating_count int, scan_count int, open_reports int, created_at timestamptz,
               total_count int)
language plpgsql
stable
security definer
set search_path = public
as $$
#variable_conflict use_column
declare
  q text := lower(btrim(coalesce(query, '')));
  cc text := upper(btrim(coalesce(country_filter, '')));
begin
  perform require_staff(actor, 'view');
  if stout_filter is null or stout_filter not in ('any', 'yes', 'likely', 'unknown') then
    raise exception 'invalid_filter' using errcode = 'P0001';
  end if;
  return query
  select b.id, b.name, b.address, b.lat, b.lng, b.country, b.status, b.stout_confidence, b.source, b.osm_ref,
         b.pending_review, b.rating_avg, b.rating_count,
         (select count(*)::int from scans s where s.bar_id = b.id),
         (select count(*)::int from bar_reports r where r.bar_id = b.id and r.status = 'open'),
         b.created_at,
         (count(*) over ())::int
  from bars b
  where (q = '' or position(q in lower(b.name)) > 0 or position(q in lower(coalesce(b.address, ''))) > 0
         or b.id::text = q or b.osm_ref = q)
    and (cc = '' or b.country = cc)
    and (stout_filter = 'any'
         or (stout_filter = 'unknown' and b.stout_confidence is null)
         or b.stout_confidence = stout_filter)
    and (not coalesce(reported_only, false) or exists (select 1 from bar_reports r where r.bar_id = b.id and r.status = 'open'))
    and (not coalesce(pending_only, false) or b.pending_review)
  order by (lower(b.name) = q) desc, b.name, b.id
  limit greatest(1, least(coalesce(max_rows, 50), 200)) offset greatest(0, coalesce(skip, 0));
end;
$$;

create function public.admin_bar_detail(actor uuid, bar_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
#variable_conflict use_variable
declare
  result jsonb;
begin
  perform require_staff(actor, 'view');
  select jsonb_build_object(
    'bar', to_jsonb(b),
    'created_by', (select jsonb_build_object('id', p.id, 'username', p.username) from profiles p where p.id = b.created_by),
    'scans', (select jsonb_build_object('total', count(*), 'scored', count(*) filter (where s.status = 'scored'),
                                        'at_bar', count(*) filter (where s.at_bar), 'best', max(s.score),
                                        'average', round(avg(s.score), 1), 'last_at', max(s.created_at),
                                        'people', count(distinct s.user_id))
              from scans s where s.bar_id = b.id),
    'recent_scans', coalesce((select jsonb_agg(x order by x.created_at desc) from (
                       select s.id, s.score, s.tier, s.status, s.photo_path, s.created_at, p.username
                       from scans s join profiles p on p.id = s.user_id
                       where s.bar_id = b.id order by s.created_at desc limit 12) x), '[]'::jsonb),
    'favourites', (select count(*) from bar_favorites f where f.bar_id = b.id),
    'plans', (select count(*) from events e where e.bar_id = b.id),
    'reports', coalesce((select jsonb_agg(jsonb_build_object('status', r.status, 'note', r.note,
                                                             'created_at', r.created_at, 'reporter', p.username)
                                          order by r.created_at desc)
                         from bar_reports r left join profiles p on p.id = r.reporter_id
                         where r.bar_id = b.id), '[]'::jsonb),
    'check', (select to_jsonb(c) - 'claimed_at' from bar_report_checks c where c.bar_id = b.id),
    'uploads', coalesce((select jsonb_agg(jsonb_build_object('id', u.id, 'path', u.path, 'hidden', u.hidden,
                                                             'created_at', u.created_at, 'width', u.width,
                                                             'height', u.height) order by u.created_at)
                         from bar_uploads u where u.bar_id = b.id), '[]'::jsonb),
    'candidate', (select jsonb_build_object('status', c.status, 'evidence_url', c.evidence_url,
                                            'evidence_note', c.evidence_note, 'tags', c.tags)
                  from bar_candidates c where c.osm_ref = b.osm_ref),
    'log', coalesce((select jsonb_agg(x order by x.created_at desc) from (
              select l.action, l.actor_label, l.reason, l.created_at, l.details
              from admin_audit_log l where l.target_id = b.id::text order by l.created_at desc limit 20) x), '[]'::jsonb)
  ) into result
  from bars b where b.id = admin_bar_detail.bar_id;
  if result is null then
    raise exception 'not_found' using errcode = 'P0002';
  end if;
  return result;
end;
$$;

-- Edits a bar. fields: any of name, address, lat, lng, country, opening_hours, serves_food, has_live_music,
-- has_terrace, shows_football (true/false/null) and stout ('yes' = confirmed pours stout, 'likely', null).
-- Only keys present change. Errors: invalid_bar, not_found.
create function public.admin_update_bar(actor uuid, bar_id uuid, fields jsonb, reason text default null)
returns void
language plpgsql
security definer
set search_path = public
as $$
#variable_conflict use_variable
declare
  old bars;
  new_row bars;
  changes jsonb := '{}'::jsonb;
  k text;
begin
  perform require_staff(actor, 'edit_bars');
  select * into old from bars b where b.id = admin_update_bar.bar_id for update;
  if not found then
    raise exception 'not_found' using errcode = 'P0002';
  end if;
  new_row := old;
  if fields ? 'name' then new_row.name := btrim(regexp_replace(coalesce(fields ->> 'name', ''), '\s+', ' ', 'g')); end if;
  if fields ? 'address' then new_row.address := nullif(btrim(coalesce(fields ->> 'address', '')), ''); end if;
  if fields ? 'lat' then new_row.lat := (fields ->> 'lat')::double precision; end if;
  if fields ? 'lng' then new_row.lng := (fields ->> 'lng')::double precision; end if;
  if fields ? 'country' then new_row.country := nullif(upper(btrim(coalesce(fields ->> 'country', ''))), ''); end if;
  if fields ? 'opening_hours' then new_row.opening_hours := nullif(btrim(coalesce(fields ->> 'opening_hours', '')), ''); end if;
  if fields ? 'serves_food' then new_row.serves_food := (fields ->> 'serves_food')::boolean; end if;
  if fields ? 'has_live_music' then new_row.has_live_music := (fields ->> 'has_live_music')::boolean; end if;
  if fields ? 'has_terrace' then new_row.has_terrace := (fields ->> 'has_terrace')::boolean; end if;
  if fields ? 'shows_football' then new_row.shows_football := (fields ->> 'shows_football')::boolean; end if;
  if fields ? 'stout' then new_row.stout_confidence := nullif(fields ->> 'stout', ''); end if;

  if char_length(coalesce(new_row.name, '')) not between 1 and 120
     or char_length(coalesce(new_row.address, '')) > 300
     or char_length(coalesce(new_row.opening_hours, '')) > 300
     or new_row.lat is null or new_row.lat not between -90 and 90
     or new_row.lng is null or new_row.lng not between -180 and 180
     or (new_row.country is not null and new_row.country !~ '^[A-Z]{2}$')
     or (new_row.stout_confidence is not null and new_row.stout_confidence not in ('yes', 'likely')) then
    raise exception 'invalid_bar' using errcode = 'P0001';
  end if;

  foreach k in array array['name', 'address', 'lat', 'lng', 'country', 'opening_hours', 'serves_food', 'has_live_music',
                           'has_terrace', 'shows_football', 'stout_confidence'] loop
    if to_jsonb(old) -> k is distinct from to_jsonb(new_row) -> k then
      changes := changes || jsonb_build_object(k, jsonb_build_array(to_jsonb(old) -> k, to_jsonb(new_row) -> k));
    end if;
  end loop;
  if changes = '{}'::jsonb then
    return;
  end if;

  update bars b
  set name = new_row.name, address = new_row.address, lat = new_row.lat, lng = new_row.lng, country = new_row.country,
      opening_hours = new_row.opening_hours, serves_food = new_row.serves_food, has_live_music = new_row.has_live_music,
      has_terrace = new_row.has_terrace, shows_football = new_row.shows_football,
      stout_confidence = new_row.stout_confidence,
      status = case when new_row.stout_confidence = 'yes' then 'confirmed' else b.status end,
      confirmed_at = case when new_row.stout_confidence = 'yes' then coalesce(b.confirmed_at, now()) else b.confirmed_at end,
      features_updated_by = case when changes ?| array['serves_food', 'has_live_music', 'has_terrace', 'shows_football']
                                 then actor else b.features_updated_by end,
      features_updated_at = case when changes ?| array['serves_food', 'has_live_music', 'has_terrace', 'shows_football']
                                 then now() else b.features_updated_at end
  where b.id = admin_update_bar.bar_id;

  perform log_admin_action(actor, 'bar.update', 'bar', admin_update_bar.bar_id::text, new_row.name, reason, changes);
end;
$$;

-- Adds a bar by hand: public and confirmed straight away. osm_ref ('node/123', from the OpenStreetMap search) links
-- it to the import, so a later import doesn't add it twice. Returns the bar id; an existing bar with the same name
-- within 30 m is returned instead (duplicate = true). Errors: invalid_bar, osm_ref_taken.
create function public.admin_add_bar(actor uuid, name text, address text, lat double precision, lng double precision,
                                     country text default null, osm_ref text default null,
                                     opening_hours text default null, serves_food boolean default null,
                                     has_live_music boolean default null, pours_stout boolean default true,
                                     reason text default null)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
#variable_conflict use_variable
declare
  clean_name text := btrim(regexp_replace(coalesce(name, ''), '\s+', ' ', 'g'));
  clean_ref text := nullif(btrim(coalesce(osm_ref, '')), '');
  clean_country text := nullif(upper(btrim(coalesce(country, ''))), '');
  existing uuid;
  created uuid;
begin
  perform require_staff(actor, 'edit_bars');
  if char_length(clean_name) not between 1 and 120 or char_length(coalesce(address, '')) > 300
     or char_length(coalesce(opening_hours, '')) > 300
     or lat is null or lng is null or lat not between -90 and 90 or lng not between -180 and 180
     or (clean_country is not null and clean_country !~ '^[A-Z]{2}$')
     or (clean_ref is not null and clean_ref !~ '^(node|way|relation)/[0-9]+$') then
    raise exception 'invalid_bar' using errcode = 'P0001';
  end if;
  if clean_ref is not null and exists (select 1 from bars b where b.osm_ref = clean_ref) then
    raise exception 'osm_ref_taken' using errcode = 'P0001';
  end if;

  perform pg_advisory_xact_lock(hashtext('add_bar:' || lower(clean_name)));
  select b.id into existing from bars b
  where lower(b.name) = lower(clean_name) and not b.pending_review
    and b.lat between lat - 0.001 and lat + 0.001 and haversine_m(lat, lng, b.lat, b.lng) <= 30
  limit 1;
  if existing is not null then
    return jsonb_build_object('bar_id', existing, 'duplicate', true);
  end if;

  insert into bars (name, address, lat, lng, status, confirmed_at, created_by, source, osm_ref, stout_confidence, country,
                    opening_hours, serves_food, has_live_music)
  values (clean_name, nullif(btrim(coalesce(address, '')), ''), lat, lng, 'confirmed', now(), actor,
          case when clean_ref is null then 'user' else 'osm' end, clean_ref,
          case when coalesce(pours_stout, true) then 'yes' else 'likely' end, clean_country,
          nullif(btrim(coalesce(opening_hours, '')), ''), serves_food, has_live_music)
  returning id into created;

  if clean_ref is not null then
    update bar_candidates c set status = 'yes', bar_id = created where c.osm_ref = clean_ref;
  end if;

  perform log_admin_action(actor, 'bar.add', 'bar', created::text, clean_name, reason,
                           jsonb_build_object('osm_ref', clean_ref, 'lat', lat, 'lng', lng));
  return jsonb_build_object('bar_id', created, 'duplicate', false);
end;
$$;

-- What a merge would move: drop's scans, ratings, favourites, plans, reports, tips and photos go to keep.
create function public.admin_merge_preview(actor uuid, keep_id uuid, drop_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  k bars;
  d bars;
begin
  perform require_staff(actor, 'view');
  select * into k from bars b where b.id = keep_id;
  select * into d from bars b where b.id = drop_id;
  if k.id is null or d.id is null then
    raise exception 'not_found' using errcode = 'P0002';
  end if;
  if k.id = d.id then
    raise exception 'same_bar' using errcode = 'P0001';
  end if;
  return jsonb_build_object(
    'keep', jsonb_build_object('id', k.id, 'name', k.name, 'address', k.address, 'osm_ref', k.osm_ref,
                               'scans', (select count(*) from scans s where s.bar_id = k.id), 'pending', k.pending_review),
    'drop', jsonb_build_object('id', d.id, 'name', d.name, 'address', d.address, 'osm_ref', d.osm_ref,
                               'scans', (select count(*) from scans s where s.bar_id = d.id), 'pending', d.pending_review),
    'distance_m', round(haversine_m(k.lat, k.lng, d.lat, d.lng)::numeric, 0),
    'moves', jsonb_build_object(
      'scans', (select count(*) from scans s where s.bar_id = d.id),
      'ratings', (select count(*) from bar_ratings r where r.bar_id = d.id
                    and not exists (select 1 from bar_ratings x where x.bar_id = k.id and x.user_id = r.user_id)),
      'ratings_dropped', (select count(*) from bar_ratings r where r.bar_id = d.id
                            and exists (select 1 from bar_ratings x where x.bar_id = k.id and x.user_id = r.user_id)),
      'favourites', (select count(*) from bar_favorites f where f.bar_id = d.id
                       and not exists (select 1 from bar_favorites x where x.bar_id = k.id and x.user_id = f.user_id)),
      'plans', (select count(*) from events e where e.bar_id = d.id),
      'reports', (select count(*) from bar_reports r where r.bar_id = d.id),
      'tips', (select count(*) from map_tips t where t.bar_id = d.id),
      'photos', (select count(*) from bar_uploads u where u.bar_id = d.id)
    )
  );
end;
$$;

-- Founders: merges drop into keep. Crowns and leaderboards follow from the scans. Ratings and favourites that a
-- person has for both bars keep the one at keep. keep inherits drop's OpenStreetMap link, Google place, opening
-- hours and features where it has none.
create function public.admin_merge_bars(actor uuid, keep_id uuid, drop_id uuid, reason text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  k bars;
  d bars;
  preview jsonb;
begin
  perform require_staff(actor, 'merge_bars');
  if char_length(btrim(coalesce(reason, ''))) < 3 then
    raise exception 'reason_required' using errcode = 'P0001';
  end if;
  preview := admin_merge_preview(actor, keep_id, drop_id);
  select * into k from bars b where b.id = keep_id for update;
  select * into d from bars b where b.id = drop_id for update;
  if k.pending_review then
    raise exception 'pending_bar' using errcode = 'P0001';
  end if;

  update scans s set bar_id = k.id where s.bar_id = d.id;
  delete from bar_ratings r where r.bar_id = d.id and exists (select 1 from bar_ratings x where x.bar_id = k.id and x.user_id = r.user_id);
  update bar_ratings r set bar_id = k.id where r.bar_id = d.id;
  delete from bar_favorites f where f.bar_id = d.id and exists (select 1 from bar_favorites x where x.bar_id = k.id and x.user_id = f.user_id);
  update bar_favorites f set bar_id = k.id where f.bar_id = d.id;
  update events e set bar_id = k.id where e.bar_id = d.id;
  update bar_reports r set bar_id = k.id, bar_name = k.name where r.bar_id = d.id;
  if exists (select 1 from bar_report_checks c where c.bar_id = k.id) then
    delete from bar_report_checks c where c.bar_id = d.id;
  else
    update bar_report_checks c set bar_id = k.id where c.bar_id = d.id;
  end if;
  update map_tips t set bar_id = k.id where t.bar_id = d.id;
  update bar_uploads u set bar_id = k.id where u.bar_id = d.id;
  update bar_candidates c set bar_id = k.id where c.bar_id = d.id;

  delete from bars b where b.id = d.id;
  update bars b
  set osm_ref = coalesce(b.osm_ref, d.osm_ref),
      source = case when b.osm_ref is null and d.osm_ref is not null then 'osm' else b.source end,
      google_place_id = coalesce(nullif(b.google_place_id, ''), d.google_place_id),
      opening_hours = coalesce(b.opening_hours, d.opening_hours),
      address = coalesce(b.address, d.address),
      country = coalesce(b.country, d.country),
      serves_food = coalesce(b.serves_food, d.serves_food),
      has_live_music = coalesce(b.has_live_music, d.has_live_music),
      has_terrace = coalesce(b.has_terrace, d.has_terrace),
      shows_football = coalesce(b.shows_football, d.shows_football),
      stout_confidence = case when 'yes' in (b.stout_confidence, d.stout_confidence) then 'yes'
                              else coalesce(b.stout_confidence, d.stout_confidence) end
  where b.id = k.id;
  perform refresh_bar_rating(k.id);

  perform log_admin_action(actor, 'bar.merge', 'bar', k.id::text, k.name, reason,
                           jsonb_build_object('merged', d.name, 'merged_id', d.id) || (preview -> 'moves'));
  return preview -> 'moves';
end;
$$;

-- Founders: deletes a bar with every split there, like removing a reported bar. The import candidate becomes "no"
-- so it doesn't come back. Returns the storage objects to delete.
create function public.admin_delete_bar(actor uuid, bar_id uuid, reason text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
#variable_conflict use_variable
declare
  b_row bars;
  objects jsonb;
  scan_count int;
begin
  perform require_staff(actor, 'delete_bar');
  if char_length(btrim(coalesce(reason, ''))) < 3 then
    raise exception 'reason_required' using errcode = 'P0001';
  end if;
  select * into b_row from bars b where b.id = admin_delete_bar.bar_id for update;
  if not found then
    raise exception 'not_found' using errcode = 'P0002';
  end if;
  objects := bar_upload_objects(b_row.id)
             || coalesce((select jsonb_agg(jsonb_build_object('bucket', 'scans', 'path', regexp_replace(s.photo_path, '^scans/', '')))
                          from scans s where s.bar_id = b_row.id), '[]'::jsonb);
  delete from scans s where s.bar_id = b_row.id;
  get diagnostics scan_count = row_count;
  update bar_candidates c
  set status = 'no', evidence_note = left('Deleted in the founders portal (' || to_char(now(), 'YYYY-MM-DD') || ')', 500)
  where c.osm_ref = b_row.osm_ref;
  update bar_reports r set status = 'removed', resolved_at = now() where r.bar_id = b_row.id and r.status = 'open';
  delete from bars b where b.id = b_row.id;

  perform log_admin_action(actor, 'bar.delete', 'bar', b_row.id::text, b_row.name, reason,
                           jsonb_build_object('scans_deleted', scan_count, 'osm_ref', b_row.osm_ref));
  return jsonb_build_object('objects', objects);
end;
$$;

-- ---------------------------------------------------------------------------
-- Photos
-- ---------------------------------------------------------------------------

-- Records a photo the server just uploaded to the bar-photos bucket.
create function public.admin_add_bar_upload(actor uuid, bar_id uuid, path text, width int default null,
                                            height int default null)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
#variable_conflict use_variable
declare
  label text;
  created uuid;
begin
  perform require_staff(actor, 'edit_bars');
  select b.name into label from bars b where b.id = admin_add_bar_upload.bar_id;
  if label is null then
    raise exception 'not_found' using errcode = 'P0002';
  end if;
  if path is null or path !~ ('^' || admin_add_bar_upload.bar_id::text || '/[0-9a-f-]{36}\.(jpg|png|webp)$') then
    raise exception 'invalid_request' using errcode = 'P0001';
  end if;
  insert into bar_uploads (bar_id, path, width, height, created_by)
  values (admin_add_bar_upload.bar_id, path, width, height, actor)
  returning id into created;
  perform log_admin_action(actor, 'bar.photo_upload', 'bar', admin_add_bar_upload.bar_id::text, label, null,
                           jsonb_build_object('upload_id', created));
  return created;
end;
$$;

create function public.admin_set_bar_upload_hidden(actor uuid, upload_id uuid, hide boolean, reason text default null)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  u bar_uploads;
  label text;
begin
  perform require_staff(actor, 'edit_bars');
  update bar_uploads x set hidden = coalesce(hide, true) where x.id = upload_id returning * into u;
  if u.id is null then
    raise exception 'not_found' using errcode = 'P0002';
  end if;
  select b.name into label from bars b where b.id = u.bar_id;
  perform log_admin_action(actor, case when u.hidden then 'bar.photo_hide' else 'bar.photo_show' end, 'bar',
                           u.bar_id::text, label, reason, jsonb_build_object('upload_id', u.id));
end;
$$;

-- Which of Google's photos (by position in Google's list, 0 = first) are hidden, and which goes first.
create function public.admin_set_google_photos(actor uuid, bar_id uuid, hidden int[], cover int, reason text default null)
returns void
language plpgsql
security definer
set search_path = public
as $$
#variable_conflict use_variable
declare
  label text;
begin
  perform require_staff(actor, 'edit_bars');
  if exists (select 1 from unnest(coalesce(hidden, '{}')) h where h not between 0 and 20) or cover not between 0 and 20 then
    raise exception 'invalid_request' using errcode = 'P0001';
  end if;
  update bars b
  set google_photos_hidden = coalesce((select array_agg(distinct h order by h) from unnest(hidden) h), '{}'),
      google_photo_cover = cover
  where b.id = admin_set_google_photos.bar_id
  returning b.name into label;
  if label is null then
    raise exception 'not_found' using errcode = 'P0002';
  end if;
  perform log_admin_action(actor, 'bar.google_photos', 'bar', admin_set_google_photos.bar_id::text, label, reason,
                           jsonb_build_object('hidden', hidden, 'cover', cover));
end;
$$;

do $$
declare
  f text;
begin
  foreach f in array array[
    'admin_bar_tips(uuid)', 'admin_resolve_bar_report(uuid, uuid, text, text)',
    'admin_decide_suggestion(uuid, uuid, text, text)',
    'admin_bars(uuid, text, text, text, boolean, boolean, int, int)', 'admin_bar_detail(uuid, uuid)',
    'admin_update_bar(uuid, uuid, jsonb, text)',
    'admin_add_bar(uuid, text, text, double precision, double precision, text, text, text, boolean, boolean, boolean, text)',
    'admin_merge_preview(uuid, uuid, uuid)', 'admin_merge_bars(uuid, uuid, uuid, text)',
    'admin_delete_bar(uuid, uuid, text)', 'admin_add_bar_upload(uuid, uuid, text, int, int)',
    'admin_set_bar_upload_hidden(uuid, uuid, boolean, text)', 'admin_set_google_photos(uuid, uuid, int[], int, text)'
  ] loop
    execute format('revoke execute on function public.%s from public, anon, authenticated', f);
    execute format('grant execute on function public.%s to service_role', f);
  end loop;
end;
$$;
