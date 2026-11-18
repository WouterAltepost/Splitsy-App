-- Rotterdam stout bars, added by hand on 18 Nov 2026 (Wouter: add them and confirm them right away).
-- Rotterdam had only 5 bars on the map: the paid research found little outside Ireland and the UK, and Guinness on tap
-- is rare there. Found from The Guinness Map (theguinnessmap.com, Rotterdam page) and checked against each bar's own
-- menu or press where possible. Left out: Café Steijn (Guinness from a can), Baek (its menu names no Guinness).
-- Two are in OpenStreetMap (linked by osm_ref, so a later import finds them); the rest are added like the Barcelona and
-- Madrid fill (source 'user', no creator). All confirmed now. Skips any bar that is already there.

-- In OpenStreetMap: the candidate row gives the features; the name is corrected (OSM still says "BrewDog" for Villa Kakelbont).
with picks (osm_ref, name, address, evidence) as (
  values
    ('node/11165236102', 'Café Villa Kakelbont', 'Halvemaanpassage 1, Rotterdam',
     'https://rotterdamstyle.com/cafes/villa-kakelbont-opens-vintage-living-room-cafe-behind-the-meent'),
    ('node/2098756811', 'The Fat Fox', 'Schiedamse Vest 30, Rotterdam',
     'https://www.theguinnessmap.com/guinness-reviews/the-fat-fox-30-schiedamse-vest-rotterdam')
),
added as (
  insert into public.bars (name, address, lat, lng, status, confirmed_at, source, osm_ref, stout_confidence,
                           stout_evidence_url, country, has_terrace, serves_food, has_live_music)
  select p.name, p.address, c.lat, c.lng, 'confirmed', now(), 'osm', p.osm_ref, 'yes', p.evidence, 'NL',
         case c.tags->>'outdoor_seating' when 'yes' then true when 'no' then false end,
         public.osm_serves_food(c.tags), public.osm_has_live_music(c.tags)
  from picks p
  join public.bar_candidates c on c.osm_ref = p.osm_ref
  where not exists (select 1 from public.bars b where b.osm_ref = p.osm_ref)
  returning id, osm_ref, stout_evidence_url
)
update public.bar_candidates c
set status = 'yes', bar_id = a.id, evidence_url = a.stout_evidence_url, researched_at = now()
from added a
where c.osm_ref = a.osm_ref;

-- Not in OpenStreetMap: coordinates from The Guinness Map listing (checked against the address).
insert into public.bars (name, address, lat, lng, status, confirmed_at, source, stout_confidence, stout_evidence_url, country)
select v.name, v.address, v.lat, v.lng, 'confirmed', now(), 'user', v.confidence, v.evidence, 'NL'
from (values
  ('Café Walenburg', 'Walenburgerweg 62-B, Rotterdam', 51.9290072, 4.4673152, 'yes',
   'https://cafewalenburg.nl/menu/'),
  ('De Otter', 'Spoorsingel 1A, Rotterdam', 51.9283812, 4.4665282, 'yes',
   'https://barotter.nl/wp-content/uploads/2026/06/DRANKKAART-ottertje.pdf'),
  ('Vessel 11', 'Wijnhaven 101, Rotterdam', 51.917059, 4.484611, 'yes',
   'https://www.vessel11.nl/wp-content/uploads/2025/03/V11-EVENT-BROCHURE-FULL-DUTCH-2025.pdf'),
  ('1983 Coffees & Cocktails', 'Nieuwemarkt 49, Rotterdam', 51.922323, 4.487956, 'likely',
   'https://www.theguinnessmap.com/guinness-reviews/1983-coffees-cocktails-49-nieuwemarkt-rotterdam')
) as v(name, address, lat, lng, confidence, evidence)
where not exists (
  select 1 from public.bars b
  where lower(b.name) = lower(v.name) and public.haversine_m(v.lat, v.lng, b.lat, b.lng) <= 100
);
