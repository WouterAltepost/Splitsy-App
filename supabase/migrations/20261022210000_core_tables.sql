-- Core tables for GSPOT. Source of truth: docs/SPEC.md section 6.
-- Deviations from the spec are listed in docs/API.md.

create extension if not exists btree_gist with schema extensions;

-- ---------------------------------------------------------------------------
-- profiles
-- ---------------------------------------------------------------------------

create table public.profiles (
  id                uuid primary key references auth.users (id) on delete cascade,
  username          text not null unique check (username ~ '^[a-z0-9_]{3,20}$'),
  display_name      text not null check (char_length(btrim(display_name)) between 1 and 40),
  avatar_color      text not null check (avatar_color ~ '^#[0-9A-F]{6}$'),
  age_confirmed_at  timestamptz not null default now(),
  created_at        timestamptz not null default now()
);

-- ---------------------------------------------------------------------------
-- bars
-- ---------------------------------------------------------------------------

create table public.bars (
  id            uuid primary key default gen_random_uuid(),
  name          text not null check (char_length(btrim(name)) between 1 and 120),
  address       text check (char_length(address) <= 300),
  lat           double precision not null check (lat between -90 and 90),
  lng           double precision not null check (lng between -180 and 180),
  status        text not null default 'unconfirmed' check (status in ('unconfirmed', 'confirmed')),
  confirmed_at  timestamptz,
  created_by    uuid references public.profiles (id) on delete set null,
  created_at    timestamptz not null default now()
);

create index bars_lat_lng_idx on public.bars (lat, lng);

-- ---------------------------------------------------------------------------
-- scans (written only by the score-scan edge function, with the service role)
-- ---------------------------------------------------------------------------

create table public.scans (
  id                 uuid primary key default gen_random_uuid(),
  client_scan_id     uuid not null unique,
  user_id            uuid not null references public.profiles (id) on delete cascade,
  bar_id             uuid references public.bars (id) on delete set null,
  photo_path         text not null,
  lat                double precision check (lat between -90 and 90),
  lng                double precision check (lng between -180 and 180),
  distance_to_bar_m  double precision check (distance_to_bar_m >= 0),
  at_bar             boolean not null default false,
  timezone           text not null,
  night_key          date not null,
  status             text not null check (status in ('scored', 'rejected', 'failed')),
  reject_reason      text,
  mode               text check (mode in ('branded', 'unbranded')),
  measurements       jsonb,
  offset_ratio       double precision,
  direction          text check (direction in ('on', 'above', 'below')),
  score              int check (score between 0 and 100),
  tier               text check (tier in ('perfect', 'excellent', 'good', 'decent', 'miss')),
  model              text,
  created_at         timestamptz not null default now(),

  constraint scans_scored_has_result check (
    status <> 'scored'
    or (score is not null and mode is not null and direction is not null and tier is not null)
  ),
  constraint scans_rejected_has_reason check (status <> 'rejected' or reject_reason is not null)
);

create index scans_user_night_idx on public.scans (user_id, night_key);
create index scans_user_created_idx on public.scans (user_id, created_at desc);
create index scans_bar_idx on public.scans (bar_id);
create index scans_created_idx on public.scans (created_at);

-- ---------------------------------------------------------------------------
-- groups and members
-- ---------------------------------------------------------------------------

create table public.groups (
  id           uuid primary key default gen_random_uuid(),
  name         text not null check (char_length(btrim(name)) between 1 and 30),
  emoji        text not null check (char_length(emoji) between 1 and 16),
  invite_code  text not null unique check (invite_code ~ '^[ABCDEFGHJKMNPQRSTUVWXYZ23456789]{6}$'),
  created_by   uuid references public.profiles (id) on delete set null,
  created_at   timestamptz not null default now()
);

create table public.group_members (
  group_id   uuid not null references public.groups (id) on delete cascade,
  user_id    uuid not null references public.profiles (id) on delete cascade,
  role       text not null default 'member' check (role in ('owner', 'member')),
  joined_at  timestamptz not null default now(),
  primary key (group_id, user_id)
);

create index group_members_user_idx on public.group_members (user_id);
-- Exactly one owner per group (ownership moves via the trigger below).
create unique index group_members_one_owner_idx on public.group_members (group_id) where role = 'owner';

-- ---------------------------------------------------------------------------
-- competitions
-- ---------------------------------------------------------------------------

create table public.competitions (
  id          uuid primary key default gen_random_uuid(),
  group_id    uuid not null references public.groups (id) on delete cascade,
  title       text not null check (char_length(btrim(title)) between 1 and 60),
  prize_text  text not null check (char_length(btrim(prize_text)) between 1 and 140),
  starts_at   timestamptz not null default now(),
  ends_at     timestamptz not null,
  top_n       int not null default 5 check (top_n between 1 and 10),
  min_nights  int not null default 3,
  created_by  uuid references public.profiles (id) on delete set null,
  created_at  timestamptz not null default now(),

  constraint competitions_window check (ends_at > starts_at),
  constraint competitions_min_nights check (min_nights between 1 and top_n),
  -- Safety net for edits. create_competition enforces the stricter
  -- "no other active or upcoming competition" rule.
  constraint competitions_no_overlap exclude using gist (
    group_id with =,
    tstzrange(starts_at, ends_at) with &&
  )
);

create index competitions_group_ends_idx on public.competitions (group_id, ends_at desc);

-- ---------------------------------------------------------------------------
-- events and RSVPs
-- ---------------------------------------------------------------------------

create table public.events (
  id             uuid primary key default gen_random_uuid(),
  group_id       uuid not null references public.groups (id) on delete cascade,
  created_by     uuid default auth.uid() references public.profiles (id) on delete set null,
  title          text not null default 'Pints' check (char_length(btrim(title)) between 1 and 60),
  bar_id         uuid references public.bars (id) on delete set null,
  location_text  text check (char_length(location_text) <= 120),
  starts_at      timestamptz not null,
  note           text check (char_length(note) <= 200),
  cancelled_at   timestamptz,
  created_at     timestamptz not null default now(),

  -- A known bar or a free-text place, not both.
  constraint events_one_place check (bar_id is null or location_text is null)
);

create index events_group_starts_idx on public.events (group_id, starts_at);

create table public.event_rsvps (
  event_id    uuid not null references public.events (id) on delete cascade,
  user_id     uuid not null references public.profiles (id) on delete cascade,
  status      text not null check (status in ('going', 'declined')),
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  primary key (event_id, user_id)
);

create index event_rsvps_user_idx on public.event_rsvps (user_id);

-- ---------------------------------------------------------------------------
-- Triggers
-- ---------------------------------------------------------------------------

create function public.touch_updated_at()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

create trigger event_rsvps_touch_updated_at
  before update on public.event_rsvps
  for each row execute function public.touch_updated_at();

-- The creator of an event is automatically going.
create function public.handle_event_created()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.created_by is not null then
    insert into event_rsvps (event_id, user_id, status)
    values (new.id, new.created_by, 'going')
    on conflict (event_id, user_id) do nothing;
  end if;
  return null;
end;
$$;

create trigger events_creator_going
  after insert on public.events
  for each row execute function public.handle_event_created();

-- When a member disappears (leave_group, remove_member, or an account deletion
-- cascade): delete the group if it is now empty, otherwise make sure it still
-- has an owner by promoting the longest-standing member.
create function public.handle_group_member_removed()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  next_owner uuid;
begin
  -- The whole group is being deleted; nothing to do.
  if not exists (select 1 from groups g where g.id = old.group_id) then
    return null;
  end if;

  if not exists (select 1 from group_members m where m.group_id = old.group_id) then
    delete from groups g where g.id = old.group_id;
    return null;
  end if;

  if old.role = 'owner'
     and not exists (select 1 from group_members m where m.group_id = old.group_id and m.role = 'owner') then
    select m.user_id into next_owner
    from group_members m
    where m.group_id = old.group_id
    order by m.joined_at, m.user_id
    limit 1;

    update group_members m
    set role = 'owner'
    where m.group_id = old.group_id and m.user_id = next_owner;
  end if;

  return null;
end;
$$;

create trigger group_members_after_delete
  after delete on public.group_members
  for each row execute function public.handle_group_member_removed();
