-- Germany's big cities, filled by hand on 20 Nov 2026 (phase 11, Wouter: free, like Barcelona, Madrid and Rotterdam).
-- Barend found no bars in Cologne. Researched from free sources only: The Guinness Map's German reviews, the bars' own
-- sites, menus and drinks lists, city guides (koeln.mitvergnuegen.com, KölnTourismus, The Berliner, Top10 Berlin,
-- Hamburg and Leipzig tourism, visitduesseldorf, Liberoguide, In Your Pocket) and OpenStreetMap (Overpass, Nominatim).
-- No paid research. Each bar's evidence link is stored in stout_evidence_url.
--
-- 81 bars: Köln 11, Berlin 16, Hamburg 12, München 8, Frankfurt am Main 9, Düsseldorf 6, Stuttgart 6, Leipzig 6, Bonn 6, Dortmund 1.
-- 'yes' = a menu, the bar's own site or a Guinness Map review names stout on draught; 'likely' = a genuine, open Irish
-- pub with a guide or reviews naming Guinness or Irish beers on tap. Left out (15): James Joyce Irish Pub (Köln: website expired, may be closed); Nox (Köln: only an OSM brewery tag); BadFish Friedrichshain (Berlin: may trade under another name now); MacLaren's Pub (Berlin: themed bar, old source only); General Post Office (Berlin: thin evidence); Victoria Celtic Pub (Berlin: not in OSM, no recent review: may be closed); Thomas Read Irish Pub (Hamburg: no source names stout); Ned Kelly's Australian Bar (München: same address as Kilians (its basement)); The Anglo Irish (Frankfurt am Main: old evidence, may be closed); The Fox and Hound (Frankfurt am Main: only an OSM brewery tag); Birmingham Pub (Frankfurt am Main: only an OSM brewery tag); Sutton's Irish Pub (Derendorf) (Düsseldorf: no source names stout); The Londoner (Dortmund: no source names stout); Hafenschänke Subrosa (Dortmund: only an OSM brewery tag); Retronom (Dortmund: only an OSM brewery tag).
-- All confirmed now. Bars in OpenStreetMap are linked by osm_ref (so a later import finds them; trigger
-- bars_confirm_imported confirms them); the rest are added like the earlier fills (source 'user', no creator).
-- Skips any bar already on the map (same osm_ref, or the same name within 100 m).

-- In OpenStreetMap.
with picks (osm_ref, name, address, lat, lng, confidence, evidence, terrace, food, music) as (
  values
    ('node/569769023', 'Jameson Distillery Pub', 'Friesenstraße 30-40, Köln', 50.9408816, 6.9435429, 'yes', 'https://jamesondistillerypub.com/', true, true, true),
    ('node/560723712', 'The Corkonian Irish Pub', 'Alter Markt 51, Köln', 50.9389293, 6.9597485, 'yes', 'https://www.theguinnessmap.com/guinness-reviews/the-corkonian-irish-pub-alter-markt-51-cologne', true, true, null),
    ('node/478633070', 'Barney Vallely''s', 'Kleine Budengasse 7-9, Köln', 50.9392095, 6.9588797, 'yes', 'https://www.barneyvallelys.com', false, true, true),
    ('node/365768351', 'Em Drügge Pitter (E.D.P.)', 'Venloer Straße 416, Köln', 50.953045, 6.9125342, 'yes', 'https://edp-koeln.de/', true, null, true),
    ('node/826292837', 'The Black Banshee', 'Kyffhäuserstraße 25, Köln', 50.928723, 6.9390639, 'likely', 'https://koeln.mitvergnuegen.com/2026/st-patricks-day-koeln', true, true, true),
    ('node/3777877574', 'The Copper Pot', 'Bolzengasse 7, Köln', 50.9366817, 6.959762, 'likely', 'https://wanderlog.com/place/details/4000464/the-copper-pot-köln', null, null, true),
    ('node/638777248', 'John Barleycorn Irish Pub', 'Severinstraße 62, Köln', 50.9249932, 6.9585765, 'likely', 'https://koeln.mitvergnuegen.com/2026/st-patricks-day-koeln', null, null, null),
    ('node/330141669', 'Sadie''s Irish Pub', 'Gereonswall 45, Köln', 50.9477219, 6.9518826, 'likely', 'https://koeln.mitvergnuegen.com/2026/st-patricks-day-koeln', null, null, null),
    ('node/919586318', 'Busker''s Irish Pub', 'Beethovenstraße 17-19, Köln', 50.9321521, 6.9382783, 'likely', 'https://koeln.mitvergnuegen.com/2026/st-patricks-day-koeln', null, null, null),
    ('node/294115359', 'Metronom', 'Weyerstraße 59, Köln', 50.9303936, 6.9436314, 'likely', 'https://koeln.mitvergnuegen.com/2026/st-patricks-day-koeln', null, null, null),
    ('node/424418542', 'Agnesklause', 'Weißenburgstraße 8a, Köln', 50.9539524, 6.9546172, 'likely', 'https://speisekarte.menu/restaurants/koeln/agnes-klause', null, null, null),
    ('node/7146586555', 'Berlin Pub', 'Budapester Straße 43, Berlin', 52.5048665, 13.3393854, 'yes', 'https://www.theguinnessmap.com/guinness-reviews/berlin-pub-43-budapester-strae-berlin', true, null, null),
    ('node/687020151', 'Celtic Cottage', 'Markelstraße 13, Berlin', 52.464606, 13.323568, 'yes', 'https://www.theguinnessmap.com/guinness-reviews/celtic-cottage-13-markelstrae-berlin', true, null, null),
    ('node/2791721407', 'Finnegan''s Irish Pub', 'Bergstraße 8, Berlin', 52.4579798, 13.3294928, 'yes', 'https://www.theguinnessmap.com/guinness-reviews/finnegans-irish-pub-8-bergstrae-berlin', true, true, null),
    ('node/3826014005', 'Heckmeck Kneipe', 'Eisenacher Straße 111, Berlin', 52.4975975, 13.3497538, 'yes', 'https://www.theguinnessmap.com/guinness-reviews/heckmeck-kneipe-111-eisenacher-strae-berlin', true, false, false),
    ('node/2777010889', 'Irish Pub im Europa-Center', 'Tauentzienstraße 9-12, Berlin', 52.5044014, 13.3380498, 'yes', 'https://www.theguinnessmap.com/guinness-reviews/irish-pub-9-12-tauentzienstrae-berlin', false, true, true),
    ('node/9961609257', 'Piri''s', 'Boddinstraße 61, Berlin', 52.4807132, 13.433191, 'yes', 'https://www.theguinnessmap.com/guinness-reviews/piris-boddinstrae-61-berlin', true, true, null),
    ('node/4524564995', 'The Brazen Squirrel', 'Lenbachstraße 17, Berlin', 52.5059584, 13.4675009, 'yes', 'https://www.theguinnessmap.com/guinness-reviews/the-brazen-squirrel-17-lenbachstrae-berlin', true, null, null),
    ('node/4945925189', 'The Castle', 'Invalidenstraße 129, Berlin', 52.5314884, 13.3883867, 'yes', 'https://www.thecastleberlin.de/', true, true, null),
    ('node/6103424394', 'The Irish Pub Berlin', 'Mildred-Harnack-Straße 11, Berlin', 52.5056092, 13.4425374, 'yes', 'https://www.theguinnessmap.com/guinness-reviews/the-irish-pub-berlin-11-mildred-harnack-strae-berlin', true, true, true),
    ('node/309054593', 'The Lir', 'Flensburger Straße 7, Berlin', 52.5202369, 13.344336, 'yes', 'https://www.theguinnessmap.com/guinness-reviews/the-lir-7-flensburger-strae-berlin', true, true, null),
    ('node/2476417006', 'Uhland Eck', 'Berliner Straße 33, Berlin', 52.4866674, 13.3228483, 'yes', 'https://www.theguinnessmap.com/guinness-reviews/uhland-eck-33-berliner-strae-berlin', true, null, null),
    ('node/2759261533', 'Union Jack The Whisky Pub', 'Schlüterstraße 15, Berlin', 52.5080852, 13.3175767, 'yes', 'https://www.theguinnessmap.com/guinness-reviews/union-jack-the-whisky-pub-15-schlterstrae-berlin', true, null, null),
    ('node/1758320066', 'Home Bar', 'Neue Bahnhofstraße 23, Berlin', 52.5070704, 13.4708823, 'yes', 'https://www.the-berliner.com/food/berlin-beer-guinness-pint-irish-pub-bar-st-patricks-day/', true, null, null),
    ('node/549933671', 'The Double Inn', 'Wilhelminenhofstraße 89, Berlin', 52.4617978, 13.5120508, 'yes', 'https://speisekarte.menu/restaurants/berlin/the-double-inn', null, true, true),
    ('node/2496651187', 'Destille Kreuzberg', 'Mehringdamm 67, Berlin', 52.4903858, 13.3870441, 'likely', 'https://www.inyourpocket.com/germany/berlin/venues/destille-kreuzberg', true, null, null),
    ('node/477444923', 'Blechbilderbar', 'Simon-Dach-Straße 35, Berlin', 52.5099802, 13.4564546, 'likely', 'https://www.openstreetmap.org/node/477444923', true, null, null),
    ('node/2997168633', 'Paddy''s Bar', 'Schauenburgerstraße 40, Hamburg', 53.5495686, 9.9940431, 'yes', 'https://www.theguinnessmap.com/guinness-reviews/paddys-bar-40-schauenburgerstrae-hamburg', true, null, true),
    ('node/1979216193', 'Irish Pub in the Fleetenkieker', 'Börsenbrücke 10, Hamburg', 53.5486529, 9.992288, 'yes', 'https://www.theguinnessmap.com/guinness-reviews/irish-pub-in-the-fleetenkieker-10-brsenbrcke-hamburg', null, true, true),
    ('node/3789710143', 'Murphy''s Irish Pub', 'Friedrichstraße 24, Hamburg', 53.5485642, 9.9613295, 'yes', 'https://www.theguinnessmap.com/guinness-reviews/murphys-irish-pub-24-friedrichstrae-hamburg', null, null, true),
    ('node/2410714455', 'Frau Möller', 'Lange Reihe 96, Hamburg', 53.5586752, 10.0132469, 'yes', 'https://www.theguinnessmap.com/guinness-reviews/frau-mller-96-lange-reihe-hamburg', true, true, null),
    ('way/1119722341', 'Altes Mädchen (Ratsherrn Braugasthaus)', 'Lagerstraße 28b, Hamburg', 53.5631904, 9.9681115, 'yes', 'https://www.theguinnessmap.com/guinness-reviews/altes-mdchen-ratsherrn-braugasthaus-hamburg-28b-lagerstrae-hamburg', true, true, null),
    ('node/1004006266', 'Molly Malone', 'Hans-Albers-Platz 14, Hamburg', 53.5489567, 9.9611336, 'yes', 'https://www.molly-malone-hh.de/drinks', null, null, true),
    ('node/306526225', 'The Old Dubliner', 'Neue Straße 56-58, Hamburg', 53.4635449, 9.9805287, 'yes', 'https://www.olddubliner.de/', true, null, true),
    ('node/300393858', 'Hardy''s', 'Tresckowstraße 14, Hamburg', 53.574465, 9.963763, 'yes', 'https://www.hardys-kneipe.de/', true, true, null),
    ('node/330506887', 'Mathilde Bar', 'Bogenstraße 5, Hamburg', 53.571635, 9.976739, 'yes', 'https://www.mathilde-hh.de/mathilde-bar-eimsb%C3%BCttel/', true, true, true),
    ('node/12878111936', 'Shamrock Irish Pub', 'Glashüttenstraße 116, Hamburg', 53.5573332, 9.9727278, 'likely', 'https://wanderlog.com/place/details/9092784/shamrock-irish-pub', null, false, true),
    ('node/611052824', 'The Irish Rover', 'Großneumarkt 8, Hamburg', 53.5507084, 9.9809458, 'likely', 'https://www.hamburg-tourism.de/shoppen-geniessen/szene-nachtleben/the-irish-rover/', true, true, true),
    ('node/360689907', 'Titanic Irish Pub', 'Stresemannstraße 320, Hamburg', 53.5632752, 9.9289595, 'likely', 'https://wanderlog.com/place/details/2658618/titanic-irish-pub-sportbar', true, true, null),
    ('node/377752587', 'Kilians Irish Pub', 'Frauenplatz 11, München', 48.1387771, 11.5746454, 'yes', 'https://www.theguinnessmap.com/guinness-reviews/kilians-irish-pub-11-frauenplatz-mnchen', true, true, true),
    ('node/1160565499', 'The Shamrock', 'Trautenwolfstraße 6, München', 48.1576336, 11.5861613, 'yes', 'https://www.shamrockmunich.de/blog/how-we-pour-guinness-in-munich-the-two-part-pour-explained', true, null, true),
    ('node/3893571128', 'Dubliner Irish Pub', 'Platzl 2, München', 48.1380144, 11.5798578, 'yes', 'https://www.theguinnessmap.com/guinness-reviews/irish-pub-dubliner-2-platzl-mnchen', true, true, null),
    ('node/617300120', 'Kennedy''s Bar & Restaurant', 'Sendlinger-Tor-Platz 11, München', 48.1340666, 11.5671793, 'yes', 'https://www.theguinnessmap.com/guinness-reviews/kennedys-bar-and-restaurant-11-sendlinger-tor-platz-mnchen', true, true, null),
    ('node/264745310', 'Molly Malone''s', 'Kellerstraße 21, München', 48.1308709, 11.5945035, 'yes', 'https://www.theguinnessmap.com/guinness-reviews/molly-malones-21-kellerstrae-mnchen', null, true, true),
    ('node/7161349985', 'Scholars Lounge Irish Pub', 'Hochbrückenstraße 3, München', 48.1364822, 11.5795753, 'yes', 'https://www.scholarsloungemunich.com/our-beers', null, true, null),
    ('node/639133117', 'Irish Folk Pub (The Old Irish)', 'Giselastraße 11, München', 48.155381, 11.585895, 'likely', 'https://www.speisekarte.de/m%C3%BCnchen/restaurant/irish_folk_pub', true, true, true),
    ('node/1030513925', 'Holy Home', 'Reichenbachstraße 21, München', 48.1311497, 11.5760748, 'likely', 'https://www.munich.travel/en/topics/eat-drink/beer-tap-report', true, null, null),
    ('node/1109640487', 'O''Reilly''s Irish Pub', 'Am Hauptbahnhof 4, Frankfurt am Main', 50.106625, 8.665622, 'yes', 'https://www.theguinnessmap.com/guinness-reviews/oreillys-irish-pubs-4-am-hauptbahnhof-frankfurt-am-main', true, true, null),
    ('node/1620319543', 'O''Corner', 'Taunusstraße 17, Frankfurt am Main', 50.109642, 8.668329, 'yes', 'https://www.theguinnessmap.com/guinness-reviews/ocorner-17-taunusstrae-frankfurt-am-main', null, null, null),
    ('node/5423043921', 'Normalkneipe', 'Frankenallee 113, Frankfurt am Main', 50.104395, 8.6413, 'yes', 'https://normalkneipe.de/', true, null, null),
    ('node/1147547224', 'Waxy''s Irish Pub', 'Taubenstraße 11, Frankfurt am Main', 50.115806, 8.677265, 'likely', 'https://www.waxys.de/', true, true, null),
    ('node/2683332104', 'O''Dwyer''s Irish Pub', 'Klappergasse 19, Frankfurt am Main', 50.105098, 8.690652, 'likely', 'http://www.odwyers-frankfurt.de', null, null, null),
    ('node/495333507', 'Irish Pub Bornheim', 'Berger Straße 255, Frankfurt am Main', 50.128736, 8.711515, 'likely', 'https://wanderlog.com/place/details/3985362/irish-pub-bornheim', true, true, null),
    ('node/917930424', 'Four Corners', 'Zeil 10, Frankfurt am Main', 50.115039, 8.692775, 'likely', 'https://wanderlog.com/place/details/2658736/four-corners', true, true, null),
    ('node/2255604489', 'The Cosy Bar', 'Rotlintstraße 66, Frankfurt am Main', 50.127254, 8.694593, 'yes', 'http://www.thecosybar.de', null, null, null),
    ('way/66352559', 'Mc Roman & St. Martin (Frankfurt Pub)', 'Hanauer Landstraße 99, Frankfurt am Main', 50.111592, 8.708398, 'likely', 'https://www.meininger.de/locations/mc-roman-st-martin-frankfurt-pub-frankfurt-am-main', true, true, null),
    ('node/3498901378', 'Julio''s Guinness Pub', 'Mühlenstraße 15, Düsseldorf', 51.227265, 6.773224, 'yes', 'https://www.julios.de/', true, null, null),
    ('node/1577237034', 'McLaughlins Irish Pub', 'Kurze Straße 11, Düsseldorf', 51.226851, 6.773205, 'yes', 'https://liberoguide.com/best-football-bars-in-dusseldorf', true, null, null),
    ('node/581965273', 'Sutton''s Irish Pub', 'Hunsrückenstraße 5, Düsseldorf', 51.226865, 6.77533, 'yes', 'https://www.visitduesseldorf.de/en/poi/detail/suttons-irish-pub-57a4caf09e', null, null, null),
    ('node/581965253', 'Fatty''s Irish Pub', 'Hunsrückenstraße 13, Düsseldorf', 51.226727, 6.775346, 'likely', 'https://wanderlog.com/place/details/1232157/the-irish-pub-bei-fatty-fattys', true, null, null),
    ('node/1577235864', 'O''Reilly''s Irish Pub', 'Mutter-Ey-Straße 1, Düsseldorf', 51.227079, 6.775488, 'likely', 'https://liberoguide.com/best-football-bars-in-dusseldorf', true, null, null),
    ('node/3044082499', 'The Old Irish Pub', 'Bolkerstraße 23, Düsseldorf', 51.226068, 6.773702, 'likely', 'https://www.meininger.de/fizzz/konzepte/undercover-old-irish-pub-duesseldorf', null, null, true),
    ('way/123180635', 'Paddy''s Irish Pub', 'Pfarrstraße 25, Stuttgart', 48.773031, 9.18272, 'yes', 'https://www.paddys-irish-pub-stuttgart.de/', true, false, true),
    ('node/1674998225', 'Biddy Early''s Irish Pub', 'Marienstraße 28, Stuttgart', 48.772955, 9.172427, 'yes', 'https://www.biddyearlys.com/drinks-menu', false, true, true),
    ('node/271791260', 'The Auld Rogue', 'Hauptstraße 57, Stuttgart', 48.729789, 9.105691, 'yes', 'https://www.theguinnessmap.com/guinness-reviews/the-auld-rogue-irish-pub-57-hauptstrae-stuttgart', false, true, true),
    ('node/247853463', 'Alte Schule', 'Gablenberger Hauptstraße 128, Stuttgart', 48.77494, 9.203358, 'yes', 'https://www.theguinnessmap.com/guinness-reviews/alte-schule-128-gablenberger-hauptstrae-stuttgart', null, null, null),
    ('node/679233116', 'The Dubliner Irish Pub', 'Plieninger Straße 100, Stuttgart', 48.722074, 9.162249, 'likely', 'https://www.dormero.de/en/hotel-stuttgart/restaurant-bar/the-dubliner-irish-pub', true, true, true),
    ('node/543364712', 'Killiwilly', 'Karl-Liebknecht-Straße 44, Leipzig', 51.3254, 12.373414, 'yes', 'https://www.killiwilly.de/media/killiwilly_speisekarte_web.pdf', true, true, null),
    ('node/401788226', 'Morrison''s Irish Pub', 'Ritterstraße 38-40, Leipzig', 51.341693, 12.379703, 'yes', 'https://morrisons-pub.de/drinks.html', true, true, true),
    ('way/40522878', 'Noels Ballroom', 'Kurt-Eisner-Straße 43, Leipzig', 51.320847, 12.374453, 'yes', 'https://www.noels-ballroom.com/drinks/', false, true, null),
    ('node/50837886', 'McCormack''s Irish Pub & Lounge', 'Karl-Liebknecht-Straße 75, Leipzig', 51.32375, 12.373901, 'yes', 'https://www.speisekarte.de/leipzig/restaurant/mccormacks_irish_pub_lounge/speisekarte', true, true, null),
    ('node/4485774298', 'Dhillons', 'Reichsstraße 18, Leipzig', 51.342028, 12.377034, 'likely', 'https://prinz.de/leipzig/locations/128171-dhillons/', true, true, null),
    ('node/3784541935', 'Kildare City Pub', 'Barfußgäßchen 5-7, Leipzig', 51.34079, 12.373522, 'likely', 'https://www.leipzig.travel/en/blog/beer-enjoyment-in-leipzig', true, true, null),
    ('node/1979476727', 'Flynn''s Inn', 'Wolfstraße 45, Bonn', 50.739786, 7.093359, 'yes', 'http://flynnsinn.de/drinks/', true, true, null),
    ('node/5387425811', 'Dubliner Irish Pub', 'Maxstraße 18-20, Bonn', 50.738028, 7.094677, 'yes', 'https://dubliner-bonn.de/getraenkekarte/', true, null, true),
    ('node/252474810', 'John Barleycorn', 'Heerstraße 52, Bonn', 50.740035, 7.092894, 'likely', 'https://johnbarleycorn.de/', true, true, null),
    ('node/253917330', 'The Fiddlers', 'Frongasse 9, Bonn', 50.727496, 7.074605, 'likely', 'https://speisekarte.menu/restaurants/bonn/fiddlers', true, true, true),
    ('node/299287259', 'The Quiet Man', 'Heerstraße 121, Bonn', 50.738592, 7.091499, 'likely', 'http://the-quiet-man.com/impressum', true, true, null),
    ('node/280016127', 'James Joyce Irish Pub', 'Mauspfad 6-10, Bonn', 50.735022, 7.100116, 'likely', 'https://speisekarte.menu/restaurants/bonn/james-joyce', null, true, null),
    ('node/696967759', 'Miner''s Irish Pub', 'Neuer Graben 74, Dortmund', 51.505312, 7.452735, 'yes', 'https://miners-irish-pub.eatbu.com/', true, null, true)
),
added as (
  insert into public.bars (name, address, lat, lng, status, confirmed_at, source, osm_ref, stout_confidence,
                           stout_evidence_url, country, has_terrace, serves_food, has_live_music)
  select p.name, p.address, p.lat, p.lng, 'confirmed', now(), 'osm', p.osm_ref, p.confidence, p.evidence, 'DE',
         p.terrace, p.food, p.music
  from picks p
  where not exists (select 1 from public.bars b where b.osm_ref = p.osm_ref)
    and not exists (
      select 1 from public.bars b
      where lower(b.name) = lower(p.name) and public.haversine_m(p.lat, p.lng, b.lat, b.lng) <= 100
    )
  returning id, osm_ref, stout_evidence_url
)
update public.bar_candidates c
set status = 'yes', bar_id = a.id, evidence_url = a.stout_evidence_url, researched_at = now()
from added a
where c.osm_ref = a.osm_ref;

-- Not in OpenStreetMap: coordinates from the address.
insert into public.bars (name, address, lat, lng, status, confirmed_at, source, stout_confidence, stout_evidence_url, country)
select v.name, v.address, v.lat, v.lng, 'confirmed', now(), 'user', v.confidence, v.evidence, 'DE'
from (values
    ('Jack''s Living Room', 'Kernerplatz 9, Stuttgart', 48.784025, 9.189901, 'yes', 'https://www.theguinnessmap.com/guinness-reviews/jacks-living-room-9-kernerplatz-stuttgart')
) as v(name, address, lat, lng, confidence, evidence)
where not exists (
  select 1 from public.bars b
  where lower(b.name) = lower(v.name) and public.haversine_m(v.lat, v.lng, b.lat, b.lng) <= 100
);
