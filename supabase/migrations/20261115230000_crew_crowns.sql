-- Crew crowns (Wouter, 15 Nov 2026, option A): a bar's crown is no longer the best split ever by anyone.
-- Each crew has its own crowns: within a crew, a bar's crown goes to the best scored at-bar split by a current
-- member (ties: the earliest). Everyone else's splits don't count, so a crown is always winnable by your crew,
-- and with many users it never gets stuck with a stranger's 100.
--
-- - A crew needs at least two members to play for crowns; a crew of one holds none.
-- - You can be in several crews, so the same bar can have a different holder per crew. The map pin and the bar
--   sheet show one: your own crown if you hold it in any of your crews, otherwise the best crew mate's.
-- - The "Crowned" badge and "Your bars" mean: holds the crown at that bar in at least one of their crews.
-- - Leaving a crew drops you from its crowns straight away (current members only).
--
-- bar_crown_holders() (used by profile_badges and profile_bars) now returns every (bar, user) crown held in any
-- crew, so those functions pick up the new rule without being rewritten.

-- Internal: per crew, per bar, the holder among the crew's current members.
create function public.crew_crown_holders()
returns table (group_id uuid, bar_id uuid, user_id uuid, score int, scan_id uuid, held_since timestamptz)
language sql
stable
security definer
set search_path = public
as $$
  select distinct on (gm.group_id, s.bar_id) gm.group_id, s.bar_id, s.user_id, s.score, s.id, s.created_at
  from group_members gm
  join scans s on s.user_id = gm.user_id
  where s.status = 'scored' and s.at_bar and s.bar_id is not null
    and (select count(*) from group_members c where c.group_id = gm.group_id) >= 2
  order by gm.group_id, s.bar_id, s.score desc, s.created_at, s.id;
$$;

revoke execute on function public.crew_crown_holders() from public, anon, authenticated;

-- Internal: every crown a user holds in at least one crew, one row per (bar, user). Same columns as before.
create or replace function public.bar_crown_holders()
returns table (bar_id uuid, user_id uuid, score int, scan_id uuid, held_since timestamptz)
language sql
stable
security definer
set search_path = public
as $$
  select distinct on (h.bar_id, h.user_id) h.bar_id, h.user_id, h.score, h.scan_id, h.held_since
  from crew_crown_holders() h
  order by h.bar_id, h.user_id, h.held_since;
$$;

revoke execute on function public.bar_crown_holders() from public, anon, authenticated;

-- Internal: per bar, the crown to show to `viewer`: theirs if they hold it in any of their crews, otherwise the
-- best holder among their crews (score, then the earliest).
create function public.crowns_for_viewer(viewer uuid)
returns table (bar_id uuid, user_id uuid, score int, held_since timestamptz)
language sql
stable
security definer
set search_path = public
as $$
  select distinct on (h.bar_id) h.bar_id, h.user_id, h.score, h.held_since
  from crew_crown_holders() h
  where h.group_id in (select m.group_id from group_members m where m.user_id = viewer)
  order by h.bar_id, (h.user_id = viewer) desc, h.score desc, h.held_since, h.user_id;
$$;

revoke execute on function public.crowns_for_viewer(uuid) from public, anon, authenticated;

-- Crowns for the map pins: held by you or a crew mate, in your crews. Same columns as before.
create or replace function public.my_crown_pins()
returns table (bar_id uuid, holder_id uuid, is_me boolean, avatar_color text, score int)
language plpgsql
stable
security definer
set search_path = public
as $$
#variable_conflict use_column
declare
  uid uuid := require_uid();
begin
  return query
  select h.bar_id, h.user_id, h.user_id = uid, p.avatar_color, h.score
  from crowns_for_viewer(uid) h
  join profiles p on p.id = h.user_id;
end;
$$;

-- One bar's crown for the bar sheet, within your crews. No row when nobody in your crews has scored there
-- (or you have no crew mates). The holder is always you or a crew mate, so always named. Same columns.
create or replace function public.bar_crown(for_bar uuid)
returns table (score int, held_since timestamptz, is_me boolean, holder_id uuid, display_name text, avatar_color text)
language plpgsql
stable
security definer
set search_path = public
as $$
#variable_conflict use_column
declare
  uid uuid := require_uid();
begin
  return query
  select h.score, h.held_since, h.user_id = uid, h.user_id, p.display_name, p.avatar_color
  from crowns_for_viewer(uid) h
  join profiles p on p.id = h.user_id
  where h.bar_id = for_bar;
end;
$$;
