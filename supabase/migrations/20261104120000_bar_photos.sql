-- Feedback round 2 (2026-11-04): bar photos from Google Places, inside and out, through the bar-photos function.
--
-- Google's terms allow storing a place ID, not the photos, so only the ID is kept; photos load live.
-- Every paid call is counted per month and stopped at a hard cap (supabase/functions/bar-photos/config.ts), so the
-- free monthly allowance is never passed. Only the function (service role) touches either.

alter table public.bars add column google_place_id text check (char_length(google_place_id) <= 300);

-- '' means "searched, Google has no match", so the search isn't repeated.
comment on column public.bars.google_place_id is 'Google Places ID for photos; empty string: no match found';

create table public.google_places_usage (
  month    date   not null,
  kind     text   not null check (kind in ('search', 'details', 'photo')),
  calls    int    not null default 0,
  primary key (month, kind)
);

alter table public.google_places_usage enable row level security;
-- No policies: clients can't read or write it.

-- Counts one call of `kind` this month if that stays within `cap`. True: go ahead; false: the cap is reached.
create function public.claim_google_call(kind text, cap int)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
#variable_conflict use_column
declare
  this_month date := date_trunc('month', now() at time zone 'utc')::date;
  claimed int;
begin
  insert into google_places_usage as u (month, kind, calls)
  values (this_month, claim_google_call.kind, 1)
  on conflict (month, kind) do update
    set calls = u.calls + 1
    where u.calls < claim_google_call.cap
  returning u.calls into claimed;
  return claimed is not null and claimed <= claim_google_call.cap;
end;
$$;

revoke execute on function public.claim_google_call(text, int) from public, anon, authenticated;
grant execute on function public.claim_google_call(text, int) to service_role;
