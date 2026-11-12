-- 2026-11-12: Wouter asked to confirm every bar on the map, including the ones imported since 2 Nov
-- (phase 08 cells, the Ireland/UK pub prior, and the hand-filled Barcelona and Madrid lists), so they all show
-- the confirmed pin. Data only. stout_confidence stays as researched (yes/likely), so the evidence is kept.
-- Bars added or imported after this still start unconfirmed, unless that rule is changed separately.

update public.bars
set status = 'confirmed',
    confirmed_at = coalesce(confirmed_at, now())
where status <> 'confirmed';
