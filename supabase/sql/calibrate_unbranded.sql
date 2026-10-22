-- Calibrate the unbranded ("No-G") scoring constants from branded scans.
-- docs/SPEC.md section 5.4. Read-only: run it in the SQL editor or with psql.
--
-- For every scored branded scan where the model also returned the glass rim and
-- base, this computes where the target line and the G sit relative to the
-- glass, then takes the medians. Once n >= 20, copy the medians into
-- supabase/functions/score-scan/config.ts:
--   median_target_from_rim -> UNBRANDED_TARGET_FROM_RIM
--   median_virtual_g_ratio -> UNBRANDED_VIRTUAL_G_RATIO
--
-- target_within_g must match TARGET_WITHIN_G in config.ts.

with params as (
  select 0.5::double precision as target_within_g
),
branded as (
  select (s.measurements ->> 'g_top_y')::double precision      as g_top_y,
         (s.measurements ->> 'g_bottom_y')::double precision   as g_bottom_y,
         (s.measurements ->> 'glass_rim_y')::double precision  as glass_rim_y,
         (s.measurements ->> 'glass_base_y')::double precision as glass_base_y
  from public.scans s
  where s.status = 'scored'
    and s.mode = 'branded'
    and jsonb_typeof(s.measurements -> 'g_top_y') = 'number'
    and jsonb_typeof(s.measurements -> 'g_bottom_y') = 'number'
    and jsonb_typeof(s.measurements -> 'glass_rim_y') = 'number'
    and jsonb_typeof(s.measurements -> 'glass_base_y') = 'number'
),
ratios as (
  select ((b.g_top_y + p.target_within_g * (b.g_bottom_y - b.g_top_y)) - b.glass_rim_y)
           / (b.glass_base_y - b.glass_rim_y)                         as target_from_rim,
         (b.g_bottom_y - b.g_top_y) / (b.glass_base_y - b.glass_rim_y) as virtual_g_ratio
  from branded b, params p
  where b.glass_base_y > b.glass_rim_y
    and b.g_bottom_y > b.g_top_y
)
select count(*)                                                         as n,
       count(*) >= 20                                                   as enough_data,
       round(percentile_cont(0.5) within group (order by target_from_rim)::numeric, 3) as median_target_from_rim,
       round(percentile_cont(0.5) within group (order by virtual_g_ratio)::numeric, 3) as median_virtual_g_ratio,
       round(min(target_from_rim)::numeric, 3)                           as min_target_from_rim,
       round(max(target_from_rim)::numeric, 3)                           as max_target_from_rim
from ratios;
