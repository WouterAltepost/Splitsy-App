-- Row level security and table privileges. Source of truth: docs/SPEC.md section 7.
--
-- Two layers: table/column GRANTs decide which statements a role may run at all,
-- RLS policies decide which rows. The app always signs in, so `anon` gets nothing.
-- The service role (edge functions) bypasses RLS.

alter table public.profiles      enable row level security;
alter table public.bars          enable row level security;
alter table public.scans         enable row level security;
alter table public.groups        enable row level security;
alter table public.group_members enable row level security;
alter table public.competitions  enable row level security;
alter table public.events        enable row level security;
alter table public.event_rsvps   enable row level security;

-- ---------------------------------------------------------------------------
-- Privileges
-- ---------------------------------------------------------------------------

revoke all on all tables in schema public from anon, authenticated;
revoke execute on all functions in schema public from public, anon, authenticated;

-- Objects created by later migrations don't get anon access by default either.
alter default privileges for role postgres in schema public revoke all on tables from anon;
alter default privileges for role postgres in schema public revoke execute on functions from anon;
-- PUBLIC's execute default is global; it can't be revoked per schema.
alter default privileges for role postgres revoke execute on functions from public;

grant select on public.profiles to authenticated;
grant insert (id, username, display_name, avatar_color, age_confirmed_at) on public.profiles to authenticated;
grant update (username, display_name, avatar_color) on public.profiles to authenticated;

grant select on public.bars to authenticated;          -- inserts via add_bar
grant select on public.scans to authenticated;         -- writes only by the score-scan function
grant select on public.groups to authenticated;        -- writes via RPCs
grant select on public.group_members to authenticated; -- writes via RPCs

grant select, delete on public.competitions to authenticated;  -- inserts via create_competition
grant update (title, prize_text, starts_at, ends_at, top_n, min_nights) on public.competitions to authenticated;

grant select, delete on public.events to authenticated;
grant insert (id, group_id, created_by, title, bar_id, location_text, starts_at, note) on public.events to authenticated;
grant update (title, bar_id, location_text, starts_at, note, cancelled_at) on public.events to authenticated;

-- Full table update so PostgREST upserts (on conflict do update) work.
grant select, insert, update, delete on public.event_rsvps to authenticated;

-- Helpers that RLS and storage policies call as the signed-in user.
grant execute on function public.shares_group(uuid, uuid) to authenticated;
grant execute on function public.is_group_member(uuid) to authenticated;
grant execute on function public.is_group_owner(uuid) to authenticated;
grant execute on function public.is_event_member(uuid) to authenticated;
grant execute on function public.uuid_or_null(text) to authenticated;
grant execute on function public.haversine_m(double precision, double precision, double precision, double precision) to authenticated;

-- ---------------------------------------------------------------------------
-- profiles: readable by any signed-in user, writable only by its owner
-- ---------------------------------------------------------------------------

create policy "profiles_select_authenticated" on public.profiles
  for select to authenticated
  using (true);

create policy "profiles_insert_own" on public.profiles
  for insert to authenticated
  with check (id = (select auth.uid()));

create policy "profiles_update_own" on public.profiles
  for update to authenticated
  using (id = (select auth.uid()))
  with check (id = (select auth.uid()));

-- ---------------------------------------------------------------------------
-- bars: readable by any signed-in user; no client writes
-- ---------------------------------------------------------------------------

create policy "bars_select_authenticated" on public.bars
  for select to authenticated
  using (true);

-- ---------------------------------------------------------------------------
-- scans: own scans plus scans of crew mates. No insert/update/delete policy.
-- ---------------------------------------------------------------------------

create policy "scans_select_own_or_crew" on public.scans
  for select to authenticated
  using (
    user_id = (select auth.uid())
    or public.shares_group((select auth.uid()), user_id)
  );

-- ---------------------------------------------------------------------------
-- groups and members: members only; writes via RPCs
-- ---------------------------------------------------------------------------

create policy "groups_select_member" on public.groups
  for select to authenticated
  using (public.is_group_member(id));

create policy "group_members_select_member" on public.group_members
  for select to authenticated
  using (public.is_group_member(group_id));

-- ---------------------------------------------------------------------------
-- competitions: members read; creator edits before the start, creator deletes
-- ---------------------------------------------------------------------------

create policy "competitions_select_member" on public.competitions
  for select to authenticated
  using (public.is_group_member(group_id));

create policy "competitions_update_creator_before_start" on public.competitions
  for update to authenticated
  using (
    created_by = (select auth.uid())
    and starts_at > now()
    and public.is_group_member(group_id)
  )
  with check (
    created_by = (select auth.uid())
    and starts_at > now()
    and public.is_group_member(group_id)
  );

create policy "competitions_delete_creator" on public.competitions
  for delete to authenticated
  using (
    created_by = (select auth.uid())
    and public.is_group_member(group_id)
  );

-- ---------------------------------------------------------------------------
-- events: members read and create; creator edits, cancels and deletes
-- ---------------------------------------------------------------------------

create policy "events_select_member" on public.events
  for select to authenticated
  using (public.is_group_member(group_id));

create policy "events_insert_member" on public.events
  for insert to authenticated
  with check (
    created_by = (select auth.uid())
    and public.is_group_member(group_id)
  );

create policy "events_update_creator" on public.events
  for update to authenticated
  using (
    created_by = (select auth.uid())
    and public.is_group_member(group_id)
  )
  with check (
    created_by = (select auth.uid())
    and public.is_group_member(group_id)
  );

create policy "events_delete_creator" on public.events
  for delete to authenticated
  using (
    created_by = (select auth.uid())
    and public.is_group_member(group_id)
  );

-- ---------------------------------------------------------------------------
-- event_rsvps: members of the event's group read; own row only for writes,
-- and not on cancelled events
-- ---------------------------------------------------------------------------

create policy "event_rsvps_select_member" on public.event_rsvps
  for select to authenticated
  using (public.is_event_member(event_id));

create policy "event_rsvps_insert_own" on public.event_rsvps
  for insert to authenticated
  with check (
    user_id = (select auth.uid())
    and public.is_event_member(event_id)
    and exists (select 1 from public.events e where e.id = event_id and e.cancelled_at is null)
  );

create policy "event_rsvps_update_own" on public.event_rsvps
  for update to authenticated
  using (user_id = (select auth.uid()))
  with check (
    user_id = (select auth.uid())
    and public.is_event_member(event_id)
    and exists (select 1 from public.events e where e.id = event_id and e.cancelled_at is null)
  );

create policy "event_rsvps_delete_own" on public.event_rsvps
  for delete to authenticated
  using (user_id = (select auth.uid()));
