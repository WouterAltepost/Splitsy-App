-- Phase 06: an event can't be planned in the past.
-- Same rule as create_competition's starts_in_past (5 minutes of grace for slow clocks).
-- On update it only applies when starts_at changes, so old events can still be cancelled.

create function public.check_event_starts_at()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if (tg_op = 'INSERT' or new.starts_at is distinct from old.starts_at)
     and new.starts_at < now() - interval '5 minutes' then
    raise exception 'starts_in_past' using errcode = 'P0001';
  end if;
  return new;
end;
$$;

revoke execute on function public.check_event_starts_at() from public, anon, authenticated;

create trigger events_check_starts_at
  before insert or update of starts_at on public.events
  for each row execute function public.check_event_starts_at();
