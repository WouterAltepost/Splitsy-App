-- 2026-11-02: Wouter checked every bar on the map and confirmed that each one serves stout.
-- Data only: every existing bar becomes confirmed with stout_confidence 'yes'. Bars added or imported
-- later still start unconfirmed and are confirmed by their first scored scan at the bar, as before.

update public.bars
set status = 'confirmed',
    confirmed_at = coalesce(confirmed_at, now()),
    stout_confidence = 'yes'
where status <> 'confirmed'
   or stout_confidence is distinct from 'yes';
