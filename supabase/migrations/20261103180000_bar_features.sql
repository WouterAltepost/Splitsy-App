-- Feedback round 1 (2026-11-03): map filters for bars with a terrace and bars that show football.
-- Bars are shared by everyone, so the two facts are too: null means unknown, and any signed-in user can set or
-- correct them on the bar sheet (set_bar_feature). Terraces are seeded from OpenStreetMap's outdoor_seating tag
-- for the imported bars (fetched 2026-11-03, 22 yes, 3 no); OSM has no football data for them,
-- so that one starts empty and fills up from the app. Reference: docs/API.md.

alter table public.bars
  add column has_terrace          boolean,
  add column shows_football       boolean,
  add column features_updated_by  uuid references public.profiles (id) on delete set null,
  add column features_updated_at  timestamptz;

update public.bars set has_terrace = true where osm_ref in (
  'node/251168506', 'node/251168509', 'node/251528275', 'node/251528291',
  'node/527528305', 'node/558302964', 'node/567951945', 'node/1083668069',
  'node/1310911715', 'node/1310974799', 'node/1427417012', 'node/1688841879',
  'node/1984268515', 'node/2234326677', 'node/2285522454', 'node/2506017794',
  'node/2506658548', 'node/2721521364', 'node/2722208470', 'node/2725877856',
  'node/4648726258', 'node/4866559395'
);

update public.bars set has_terrace = false where osm_ref in (
  'node/2721521735', 'node/2724317793', 'node/2725877904'
);

-- Sets one feature of a bar: 'terrace' or 'football'; value null means "not sure". Any signed-in user with a profile.
create function public.set_bar_feature(bar_id uuid, feature text, value boolean)
returns public.bars
language plpgsql
security definer
set search_path = public
as $$
declare
  uid uuid := require_profile();
  updated bars;
begin
  if set_bar_feature.feature not in ('terrace', 'football') or set_bar_feature.feature is null then
    raise exception 'invalid_feature' using errcode = 'P0001';
  end if;

  update bars b
  set has_terrace = case when set_bar_feature.feature = 'terrace' then set_bar_feature.value else b.has_terrace end,
      shows_football = case when set_bar_feature.feature = 'football' then set_bar_feature.value else b.shows_football end,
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

revoke execute on function public.set_bar_feature(uuid, text, boolean) from public, anon;
grant execute on function public.set_bar_feature(uuid, text, boolean) to authenticated;
