-- Phase 10 (17 Nov 2026): the founders portal, batch 1 (foundation).
--
-- 1. Staff roles: founder, admin, manager (docs/phases/10-founders-portal.md). Founders grant and revoke them on the
--    portal's Team page. profiles.is_admin (phase 09, read by the app for Settings > Reports) now follows the roles:
--    true for founders and admins, kept in sync by a trigger. is_admin() reads the roles table.
-- 2. Timed suspensions: profiles.banned_until (null = permanent). A ban counts while banned_until is null or ahead.
-- 3. The audit log: every portal change (and every moderation decision, from the app too) with who, what, to whom,
--    when and why.
-- 4. Portal look-ups that need auth.users (emails, sign-in method, last sign-in). Server only.
--
-- Every admin_* function takes the acting user as its first argument and is executable by service_role only: the
-- portal's server checks the session, then calls these with the service role. Each one checks the actor's role
-- again inside (staff_can), so a bug in the portal can't widen anyone's rights.

-- ---------------------------------------------------------------------------
-- Suspensions
-- ---------------------------------------------------------------------------

alter table public.profiles add column banned_until timestamptz;
comment on column public.profiles.banned_until is 'End of a timed suspension; null with banned_at set = permanent ban';

-- True while the account is banned or suspended.
create function public.is_suspended(uid uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from profiles p
    where p.id = uid and p.banned_at is not null and (p.banned_until is null or p.banned_until > now())
  );
$$;
revoke execute on function public.is_suspended(uuid) from public, anon, authenticated;

-- A suspended account can't do anything through the RPCs. A suspension that ended no longer counts.
create or replace function public.require_uid()
returns uuid
language plpgsql
stable
set search_path = public
as $$
declare
  uid uuid := auth.uid();
begin
  if uid is null then
    raise exception 'not_authenticated' using errcode = '42501';
  end if;
  if exists (
    select 1 from profiles p
    where p.id = uid and p.banned_at is not null and (p.banned_until is null or p.banned_until > now())
  ) then
    raise exception 'account_suspended' using errcode = '42501';
  end if;
  return uid;
end;
$$;

-- ---------------------------------------------------------------------------
-- Staff roles
-- ---------------------------------------------------------------------------

create table public.staff_roles (
  user_id     uuid primary key references public.profiles (id) on delete cascade,
  role        text not null check (role in ('founder', 'admin', 'manager')),
  granted_by  uuid references public.profiles (id) on delete set null,
  granted_at  timestamptz not null default now()
);
alter table public.staff_roles enable row level security;
revoke all on public.staff_roles from anon, authenticated;

-- Founders and admins moderate in the app too: profiles.is_admin follows the role.
create function public.staff_roles_sync_admin()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if tg_op in ('UPDATE', 'DELETE') then
    update profiles p set is_admin = false where p.id = old.user_id and p.is_admin;
  end if;
  if tg_op in ('INSERT', 'UPDATE') then
    update profiles p set is_admin = new.role in ('founder', 'admin') where p.id = new.user_id;
  end if;
  return null;
end;
$$;
revoke execute on function public.staff_roles_sync_admin() from public, anon, authenticated;

create trigger staff_roles_sync_admin
after insert or update or delete on public.staff_roles
for each row execute function public.staff_roles_sync_admin();

-- Today's admins (Wouter, set by hand in phase 09) become founders.
insert into public.staff_roles (user_id, role)
select p.id, 'founder' from public.profiles p where p.is_admin
on conflict (user_id) do nothing;

-- The role that counts right now: none while suspended.
create function public.staff_role(uid uuid)
returns text
language sql
stable
security definer
set search_path = public
as $$
  select r.role from staff_roles r where r.user_id = uid and not is_suspended(uid);
$$;
revoke execute on function public.staff_role(uuid) from public, anon, authenticated;

-- The permission matrix of docs/phases/10-founders-portal.md, mirrored in admin/src/lib/permissions.ts.
--   view            everything read-only                     founder, admin, manager
--   moderate        the report queue                         founder, admin
--   ban             ban, unban, timed suspension             founder, admin
--   bar_tips        bar reports and suggestions              founder, admin
--   edit_bars       edit, add, photos                        founder, admin
--   remove_scan     remove a single scan                     founder, admin
--   merge_bars, delete_bar, override_score, delete_account, spend_caps, team    founder
create function public.staff_can(uid uuid, action text)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select action = any (array['view', 'moderate', 'ban', 'bar_tips', 'edit_bars', 'remove_scan', 'merge_bars',
                             'delete_bar', 'override_score', 'delete_account', 'spend_caps', 'team'])
     and case staff_role(uid)
           when 'founder' then true
           when 'admin' then action = any (array['view', 'moderate', 'ban', 'bar_tips', 'edit_bars', 'remove_scan'])
           when 'manager' then action = 'view'
           else false
         end;
$$;
revoke execute on function public.staff_can(uuid, text) from public, anon, authenticated;

-- Raises not_allowed unless the actor may do this; returns the actor's role.
create function public.require_staff(actor uuid, action text)
returns text
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  if actor is null or not staff_can(actor, action) then
    raise exception 'not_allowed' using errcode = '42501';
  end if;
  return staff_role(actor);
end;
$$;
revoke execute on function public.require_staff(uuid, text) from public, anon, authenticated;

-- Moderating in the app (Settings > Reports, the moderate function) follows the roles: founders and admins.
create or replace function public.is_admin(uid uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select coalesce(staff_role(uid) in ('founder', 'admin'), false);
$$;
revoke execute on function public.is_admin(uuid) from public, anon, authenticated;
grant execute on function public.is_admin(uuid) to service_role;

-- ---------------------------------------------------------------------------
-- Audit log
-- ---------------------------------------------------------------------------

create table public.admin_audit_log (
  id            bigint generated always as identity primary key,
  actor_id      uuid references public.profiles (id) on delete set null,
  actor_label   text,
  actor_role    text,
  action        text not null check (action ~ '^[a-z_]+\.[a-z_]+$'),
  target_type   text,
  target_id     text,
  target_label  text,
  reason        text check (char_length(reason) <= 1000),
  details       jsonb not null default '{}'::jsonb,
  source        text not null default 'portal' check (source in ('portal', 'app')),
  created_at    timestamptz not null default now()
);
create index admin_audit_log_created_idx on public.admin_audit_log (created_at desc);
create index admin_audit_log_actor_idx on public.admin_audit_log (actor_id, created_at desc);
create index admin_audit_log_action_idx on public.admin_audit_log (action, created_at desc);
create index admin_audit_log_target_idx on public.admin_audit_log (target_id, created_at desc);
alter table public.admin_audit_log enable row level security;
revoke all on public.admin_audit_log from anon, authenticated;

create function public.log_admin_action(actor uuid, action text, target_type text, target_id text,
                                        target_label text, reason text, details jsonb default '{}'::jsonb,
                                        source text default 'portal')
returns void
language sql
security definer
set search_path = public
as $$
  insert into admin_audit_log (actor_id, actor_label, actor_role, action, target_type, target_id, target_label,
                               reason, details, source)
  select log_admin_action.actor, (select p.username from profiles p where p.id = log_admin_action.actor),
         (select r.role from staff_roles r where r.user_id = log_admin_action.actor),
         log_admin_action.action, log_admin_action.target_type, log_admin_action.target_id,
         left(log_admin_action.target_label, 200), nullif(left(btrim(coalesce(log_admin_action.reason, '')), 1000), ''),
         coalesce(log_admin_action.details, '{}'::jsonb), log_admin_action.source;
$$;
revoke execute on function public.log_admin_action(uuid, text, text, text, text, text, jsonb, text)
  from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- Team (founders)
-- ---------------------------------------------------------------------------

-- Gives, changes or takes away a role (new_role null). The last founder can't be removed or demoted.
-- Errors: not_allowed, not_found, invalid_role, last_founder, target_suspended.
create function public.admin_set_role(actor uuid, target uuid, new_role text, reason text default null)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  old_role text;
  label text;
begin
  perform require_staff(actor, 'team');
  if new_role is not null and new_role not in ('founder', 'admin', 'manager') then
    raise exception 'invalid_role' using errcode = 'P0001';
  end if;
  select p.username into label from profiles p where p.id = target;
  if label is null then
    raise exception 'not_found' using errcode = 'P0002';
  end if;
  if new_role is not null and is_suspended(target) then
    raise exception 'target_suspended' using errcode = 'P0001';
  end if;

  -- Serializes role changes, so two founders can't remove each other at the same time.
  perform 1 from staff_roles r where r.role = 'founder' for update;
  select r.role into old_role from staff_roles r where r.user_id = target;
  if old_role is not distinct from new_role then
    return;
  end if;
  if old_role = 'founder' and (select count(*) from staff_roles r where r.role = 'founder') <= 1 then
    raise exception 'last_founder' using errcode = 'P0001';
  end if;

  if new_role is null then
    delete from staff_roles r where r.user_id = target;
  else
    insert into staff_roles (user_id, role, granted_by, granted_at) values (target, new_role, actor, now())
    on conflict (user_id) do update set role = excluded.role, granted_by = excluded.granted_by, granted_at = now();
  end if;

  perform log_admin_action(actor,
                           case when old_role is null then 'role.grant' when new_role is null then 'role.revoke'
                                else 'role.change' end,
                           'user', target::text, label, reason,
                           jsonb_build_object('from', old_role, 'to', new_role));
end;
$$;

-- Everyone with a role, with their email.
create function public.admin_staff_list(actor uuid)
returns table (user_id uuid, username text, display_name text, avatar_color text, avatar_path text, email text,
               role text, granted_by text, granted_at timestamptz, suspended boolean)
language plpgsql
stable
security definer
set search_path = public
as $$
#variable_conflict use_column
begin
  perform require_staff(actor, 'view');
  return query
  select r.user_id, p.username, p.display_name, p.avatar_color, p.avatar_path, u.email::text, r.role,
         g.username, r.granted_at, is_suspended(r.user_id)
  from staff_roles r
  join profiles p on p.id = r.user_id
  left join auth.users u on u.id = r.user_id
  left join profiles g on g.id = r.granted_by
  order by array_position(array['founder', 'admin', 'manager'], r.role), p.username;
end;
$$;

-- ---------------------------------------------------------------------------
-- Users: search (Team page, Users page)
-- ---------------------------------------------------------------------------

-- Username, display name or email, anywhere in the text, newest first. filter: all | banned | reported | strikes |
-- staff. total_count is the number of matches (for paging).
create function public.admin_search_users(actor uuid, query text default '', filter text default 'all',
                                          max_rows int default 50, skip int default 0)
returns table (id uuid, username text, display_name text, avatar_color text, avatar_path text, email text,
               created_at timestamptz, last_sign_in_at timestamptz, banned_at timestamptz, banned_until timestamptz,
               suspended boolean, role text, reports_received int, open_reports int, strikes int, scan_count int,
               total_count int)
language plpgsql
stable
security definer
set search_path = public
as $$
#variable_conflict use_column
declare
  q text := lower(btrim(regexp_replace(coalesce(query, ''), '^@', '')));
begin
  perform require_staff(actor, 'view');
  if filter is null or filter not in ('all', 'banned', 'reported', 'strikes', 'staff') then
    raise exception 'invalid_filter' using errcode = 'P0001';
  end if;

  return query
  with base as (
    select p.*, u.email::text as email, u.last_sign_in_at,
           (select count(*)::int from user_reports ur where ur.reported_id = p.id)
             + (select count(*)::int from content_reports cr where cr.owner_id = p.id) as reports_received,
           (select count(*)::int from user_reports ur where ur.reported_id = p.id and ur.status = 'open')
             + (select count(*)::int from content_reports cr where cr.owner_id = p.id and cr.status = 'open') as open_reports,
           (select count(*)::int from map_tips t where t.user_id = p.id and t.outcome = 'rejected'
              and t.decided_at > now() - interval '90 days') as strikes,
           r.role
    from profiles p
    left join auth.users u on u.id = p.id
    left join staff_roles r on r.user_id = p.id
    where q = ''
       or position(q in lower(p.username)) > 0
       or position(q in lower(p.display_name)) > 0
       or position(q in lower(coalesce(u.email, ''))) > 0
  ),
  filtered as (
    select b.* from base b
    where case filter
            when 'banned' then b.banned_at is not null
            when 'reported' then b.reports_received > 0
            when 'strikes' then b.strikes > 0
            when 'staff' then b.role is not null
            else true
          end
  )
  select f.id, f.username, f.display_name, f.avatar_color, f.avatar_path, f.email, f.created_at, f.last_sign_in_at,
         f.banned_at, f.banned_until, is_suspended(f.id), f.role, f.reports_received, f.open_reports, f.strikes,
         (select count(*)::int from scans s where s.user_id = f.id and s.status = 'scored'),
         (count(*) over ())::int
  from filtered f
  order by (lower(f.username) = q) desc, f.created_at desc
  limit greatest(1, least(coalesce(max_rows, 50), 200)) offset greatest(0, coalesce(skip, 0));
end;
$$;

revoke execute on function public.admin_set_role(uuid, uuid, text, text) from public, anon, authenticated;
revoke execute on function public.admin_staff_list(uuid) from public, anon, authenticated;
revoke execute on function public.admin_search_users(uuid, text, text, int, int) from public, anon, authenticated;
grant execute on function public.admin_set_role(uuid, uuid, text, text) to service_role;
grant execute on function public.admin_staff_list(uuid) to service_role;
grant execute on function public.admin_search_users(uuid, text, text, int, int) to service_role;
grant execute on function public.staff_role(uuid) to service_role;
grant execute on function public.staff_can(uuid, text) to service_role;

-- The portal's login: only email a code to someone with a role (the answer the person sees is the same either way).
create function public.staff_login_allowed(email text)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from auth.users u
    join staff_roles r on r.user_id = u.id
    where lower(u.email) = lower(btrim(staff_login_allowed.email)) and not is_suspended(u.id)
  );
$$;
revoke execute on function public.staff_login_allowed(text) from public, anon, authenticated;
grant execute on function public.staff_login_allowed(text) to service_role;

-- The overview page: what's waiting.
create function public.admin_overview(actor uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  perform require_staff(actor, 'view');
  return jsonb_build_object(
    'open_reports', (select count(*) from user_reports where status = 'open')
                    + (select count(*) from content_reports where status = 'open'),
    'oldest_report_at', least((select min(created_at) from user_reports where status = 'open'),
                              (select min(created_at) from content_reports where status = 'open')),
    'oldest_report_hours', extract(epoch from now() - least((select min(created_at) from user_reports where status = 'open'),
                                                             (select min(created_at) from content_reports where status = 'open'))) / 3600,
    'open_bar_reports', (select count(distinct bar_id) from bar_reports where status = 'open' and bar_id is not null),
    'pending_suggestions', (select count(*) from bars where pending_review),
    'suspended_users', (select count(*) from profiles p where is_suspended(p.id)),
    'users', (select count(*) from profiles),
    'signups_7d', (select count(*) from profiles where created_at > now() - interval '7 days'),
    'scans_7d', (select count(*) from scans where status = 'scored' and created_at > now() - interval '7 days')
  );
end;
$$;
revoke execute on function public.admin_overview(uuid) from public, anon, authenticated;
grant execute on function public.admin_overview(uuid) to service_role;
