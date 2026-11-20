-- Phase 11, batch 2 (Wouter, 20 Nov 2026): duels are archived.
-- Gone from the app (1.1.0) and the portal. The duels table and its rows stay. For builds that still show duels
-- (1.0.0 and earlier):
--   - create_duel refuses new ones with duels_retired (the challenge sheet shows the error; nothing is stored);
--   - crew_duels keeps its columns and membership check but returns no rows, so the crew page shows no duels and no
--     challenge banner instead of an error;
--   - respond_duel and cancel_duel are left as they are: they only act on existing rows, which crew_duels no longer
--     shows, so they can't be reached from the app and can't fail on it.

create or replace function public.create_duel(for_group uuid, opponent uuid, length text)
returns duels
language plpgsql
security definer
set search_path = public
as $$
begin
  perform require_uid();
  raise exception 'duels_retired' using errcode = 'P0001', hint = 'Duels were retired on 20 Nov 2026.';
end;
$$;

create or replace function public.crew_duels(for_group uuid)
returns table (id uuid, group_id uuid, challenger_id uuid, opponent_id uuid, length text, status text,
               created_at timestamptz, responded_at timestamptz, starts_at timestamptz, ends_at timestamptz,
               challenger_best int, opponent_best int, winner_id uuid)
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  perform require_uid();
  if not is_group_member(for_group) then
    raise exception 'not_a_member' using errcode = '42501';
  end if;
  -- Archived: no rows.
  return;
end;
$$;
