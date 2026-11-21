-- Forced updates (21 Nov 2026, Wouter): the oldest iOS version still allowed to run. Builds from 1.1.1 on ask for
-- it when they open and when they come back to the foreground, and cover everything with an "Update Splitsy"
-- screen (no way to dismiss it) when they're older. Founders change it on the portal's Numbers page; the portal
-- refuses a minimum above the version that is live on the App Store, so nobody is locked out with nothing to
-- update to. Builds before 1.1.1 don't know about it.

create table public.app_versions (
  id               boolean primary key default true check (id),
  min_ios_version  text not null default '1.0.0' check (min_ios_version ~ '^[0-9]{1,3}(\.[0-9]{1,3}){1,2}$'),
  updated_by       uuid references public.profiles (id) on delete set null,
  updated_at       timestamptz not null default now()
);
alter table public.app_versions enable row level security;
revoke all on public.app_versions from anon, authenticated;
insert into public.app_versions (id) values (true);

-- Anyone, signed in or not: the update screen must also stop old builds on the welcome screen.
create function public.min_app_version()
returns text
language sql
stable
security definer
set search_path = public
as $$
  select v.min_ios_version from app_versions v where v.id;
$$;
revoke execute on function public.min_app_version() from public;
grant execute on function public.min_app_version() to anon, authenticated, service_role;

-- Founders. '1.0.0' switches the screen off for every build.
create function public.admin_set_min_app_version(actor uuid, version text, reason text default null)
returns void
language plpgsql
security definer
set search_path = public
as $$
#variable_conflict use_variable
declare
  old_version text;
begin
  perform require_staff(actor, 'manage');
  if version is null or version !~ '^[0-9]{1,3}(\.[0-9]{1,3}){1,2}$' then
    raise exception 'invalid_version' using errcode = 'P0001';
  end if;
  select v.min_ios_version into old_version from app_versions v where v.id for update;
  update app_versions v set min_ios_version = version, updated_by = actor, updated_at = now() where v.id;
  perform log_admin_action(actor, 'app.min_version', 'app', 'ios', 'iOS app', reason,
                           jsonb_build_object('from', old_version, 'to', version));
end;
$$;
revoke execute on function public.admin_set_min_app_version(uuid, text, text) from public, anon, authenticated;
grant execute on function public.admin_set_min_app_version(uuid, text, text) to service_role;
