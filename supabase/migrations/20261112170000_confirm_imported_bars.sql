-- 2026-11-12: Wouter wants imported bars to show the confirmed pin from the start, like the ones confirmed by
-- hand today (20261112150000_confirm_all_bars_again.sql). A bar with an OpenStreetMap ref (phase 08 cell import,
-- the Ireland/UK prior, research verdicts, hand-filled city lists) is confirmed when it's inserted, or when the
-- import links an existing user-added bar to OSM. Bars added with "+ Add a bar" still start unconfirmed and are
-- confirmed by their first scored scan at the bar.

create function public.confirm_imported_bar()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if new.osm_ref is not null and new.status <> 'confirmed' then
    new.status := 'confirmed';
    new.confirmed_at := coalesce(new.confirmed_at, now());
  end if;
  return new;
end;
$$;

create trigger bars_confirm_imported
before insert or update of osm_ref on public.bars
for each row execute function public.confirm_imported_bar();

-- The bars imported since this morning's confirmation.
update public.bars
set status = 'confirmed',
    confirmed_at = coalesce(confirmed_at, now())
where osm_ref is not null
  and status <> 'confirmed';
