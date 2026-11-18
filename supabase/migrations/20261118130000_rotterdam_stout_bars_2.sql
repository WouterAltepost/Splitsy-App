-- Rotterdam, second pass (18 Nov 2026): every Rotterdam pub website in OpenStreetMap scanned for stout on its menus,
-- plus a wider web search (Murphy's, nitro stouts, taprooms, reviews). Two more, both in OpenStreetMap, confirmed now:
-- - Bierlokaal Locus Publicus: its own site says "Guinness staat altijd op de tap bij Locus".
-- - BrewDog Witte de Withstraat: Black Heart nitro stout (core range) checked in as draught on Untappd, 16 Nov 2026.
with picks (osm_ref, name, address, confidence, evidence) as (
  values
    ('node/2805486391', 'Bierlokaal Locus Publicus', 'Oostzeedijk 364, Rotterdam', 'yes',
     'https://locus-publicus.com/house-of-guinness/'),
    ('node/11259443774', 'BrewDog Witte de Withstraat', 'Witte de Withstraat 83-85, Rotterdam', 'likely',
     'https://untappd.com/v/brewdog-witte-de-withstraat/12510057')
),
added as (
  insert into public.bars (name, address, lat, lng, status, confirmed_at, source, osm_ref, stout_confidence,
                           stout_evidence_url, country, has_terrace, serves_food, has_live_music)
  select p.name, p.address, c.lat, c.lng, 'confirmed', now(), 'osm', p.osm_ref, p.confidence, p.evidence, 'NL',
         case c.tags->>'outdoor_seating' when 'yes' then true when 'no' then false end,
         public.osm_serves_food(c.tags), public.osm_has_live_music(c.tags)
  from picks p
  join public.bar_candidates c on c.osm_ref = p.osm_ref
  where not exists (select 1 from public.bars b where b.osm_ref = p.osm_ref)
  returning id, osm_ref, stout_confidence, stout_evidence_url
)
update public.bar_candidates c
set status = a.stout_confidence, bar_id = a.id, evidence_url = a.stout_evidence_url, researched_at = now()
from added a
where c.osm_ref = a.osm_ref;
