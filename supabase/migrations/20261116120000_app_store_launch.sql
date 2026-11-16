-- Phase 09 (16 Nov 2026): what App Review needs for an app with user-generated content, plus the global scan cap.
--
-- 1. Reporting content (a split, a profile photo, a crew, a plan), hidden for the reporter right away.
-- 2. Blocks reach into shared crews: the blocked person's splits, plans, RSVPs and duels are hidden from the
--    blocker, leaderboards show them as "Blocked player", and neither can challenge the other.
-- 3. A Dutch and English word filter on names, crew names, prizes and plan text.
-- 4. Terms of use: accepted at sign-up, and once by existing users.
-- 5. Moderation: founders (profiles.is_admin) review reports in the app; warnings and bans. Every new report
--    emails a founder through the notify-report function.
-- 6. A global monthly cap on scan scoring (paid_usage kind 'scan', enforced by score-scan).
-- 7. Sign in with Apple refresh tokens, kept server-side so delete-account can revoke them.

-- ---------------------------------------------------------------------------
-- Profiles: admins, bans, terms
-- ---------------------------------------------------------------------------

alter table public.profiles
  add column is_admin boolean not null default false,
  add column banned_at timestamptz,
  add column terms_accepted_at timestamptz,
  add column terms_version int;
-- Clients can't write these: the column grants on profiles stay as they were (username, display_name,
-- avatar_color, avatar_path).

-- A suspended account can't do anything through the RPCs.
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
  if exists (select 1 from profiles p where p.id = uid and p.banned_at is not null) then
    raise exception 'account_suspended' using errcode = '42501';
  end if;
  return uid;
end;
$$;

create function public.is_admin(uid uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select coalesce((select p.is_admin and p.banned_at is null from profiles p where p.id = uid), false);
$$;
revoke execute on function public.is_admin(uuid) from public, anon, authenticated;

-- The terms the app shows (TermsGate.currentVersion). Accepting again with a newer version updates it.
create function public.accept_terms(version int default 1)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  uid uuid := require_uid();
begin
  if version is null or version < 1 then
    raise exception 'invalid_terms_version' using errcode = 'P0001';
  end if;
  update profiles p
  set terms_accepted_at = now(), terms_version = greatest(coalesce(p.terms_version, 0), accept_terms.version)
  where p.id = uid;
  if not found then
    raise exception 'profile_required' using errcode = 'P0001';
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- Word filter
-- ---------------------------------------------------------------------------

-- 'word': matches a whole word (plus a few endings: fucks, kutje). 'part': matches anywhere inside a word, for
-- terms that never occur inside harmless words. Kept short on purpose: false positives (Scunthorpe, hoera, the
-- Dutch first name Dick) annoy more than the rare rude word that slips through, and reports catch the rest.
create table public.blocked_words (
  word  text primary key check (word ~ '^[a-z]+$'),
  match text not null check (match in ('word', 'part'))
);
alter table public.blocked_words enable row level security;
revoke all on public.blocked_words from anon, authenticated;

insert into public.blocked_words (word, match) values
  -- English
  ('fuck', 'part'), ('nigger', 'part'), ('nigga', 'part'), ('faggot', 'part'), ('hitler', 'part'),
  ('asshole', 'part'), ('cocksucker', 'part'), ('dickhead', 'part'), ('porn', 'part'),
  ('shit', 'word'), ('cunt', 'word'), ('bitch', 'word'), ('whore', 'word'), ('slut', 'word'), ('pussy', 'word'),
  ('bastard', 'word'), ('fag', 'word'), ('retard', 'word'), ('twat', 'word'), ('wanker', 'word'), ('nazi', 'word'),
  ('rape', 'word'), ('rapist', 'word'), ('kys', 'word'), ('tranny', 'word'), ('chink', 'word'), ('paki', 'word'),
  ('kike', 'word'), ('spic', 'word'), ('coon', 'word'), ('wetback', 'word'), ('dyke', 'word'), ('jizz', 'word'),
  -- Dutch
  ('kanker', 'part'), ('klootzak', 'part'), ('nikker', 'part'), ('teringlijer', 'part'), ('tyfuslijer', 'part'),
  ('kut', 'word'), ('lul', 'word'), ('hoer', 'word'), ('slet', 'word'), ('tering', 'word'), ('tyfus', 'word'),
  ('flikker', 'word'), ('neger', 'word'), ('mongool', 'word');

-- True when the text contains a blocked word. Lower case, accents folded, common look-alikes (0→o, 1→i, 3→e,
-- 4→a, 5→s, 7→t, @→a, $→s, !→i) read as letters; 'part' terms are also found with dots or underscores in between.
create function public.text_is_inappropriate(t text)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  with n as (
    select translate(lower(coalesce(t, '')),
                     'àáâäãåèéêëìíîïòóôöõùúûüñç013457@$!',
                     'aaaaaaeeeeiiiiooooouuuuncoieastasi') as s
  ),
  chunks as (
    select regexp_replace(c, '[^a-z]', '', 'g') as c from n, regexp_split_to_table(n.s, '\s+') c
  ),
  tokens as (
    select tok from n, regexp_split_to_table(n.s, '[^a-z]+') tok where tok <> ''
  )
  select exists (
           select 1 from blocked_words w join chunks on position(w.word in chunks.c) > 0 where w.match = 'part'
         )
      or exists (
           select 1 from blocked_words w
           join tokens on tokens.tok ~ ('^' || w.word || '(s|es|en|er|ers|ing|ed|y|je|jes)?$')
           where w.match = 'word'
         );
$$;
grant execute on function public.text_is_inappropriate(text) to authenticated;

-- Trigger: checks the columns named in the trigger arguments, only when they change.
create function public.check_clean_text()
returns trigger
language plpgsql
set search_path = public
as $$
declare
  col text;
  old_row jsonb := case when tg_op = 'UPDATE' then to_jsonb(old) end;
  new_row jsonb := to_jsonb(new);
begin
  foreach col in array tg_argv loop
    if (old_row is null or old_row ->> col is distinct from new_row ->> col)
       and text_is_inappropriate(new_row ->> col) then
      raise exception 'inappropriate_text' using errcode = 'P0001', detail = col;
    end if;
  end loop;
  return new;
end;
$$;

create trigger profiles_clean_text before insert or update of username, display_name on public.profiles
  for each row execute function public.check_clean_text('username', 'display_name');
create trigger groups_clean_text before insert or update of name, prize_text on public.groups
  for each row execute function public.check_clean_text('name', 'prize_text');
create trigger competitions_clean_text before insert or update of title, prize_text on public.competitions
  for each row execute function public.check_clean_text('title', 'prize_text');
create trigger events_clean_text before insert or update of title, location_text, note on public.events
  for each row execute function public.check_clean_text('title', 'location_text', 'note');

-- ---------------------------------------------------------------------------
-- Reports: people (feedback round 5) and now content
-- ---------------------------------------------------------------------------

alter table public.user_reports
  add column resolution text check (resolution in ('dismissed', 'removed', 'warned', 'banned')),
  add column handled_at timestamptz,
  add column handled_by uuid references public.profiles (id) on delete set null;

-- A split (kind 'scan', target = scan id), a profile photo ('avatar', target = the user), a crew ('crew',
-- target = group id) or a plan ('plan', target = event id). The snapshot keeps what was reported (photo path,
-- names, note), so a founder sees it even after it changed.
create table public.content_reports (
  id           uuid primary key default gen_random_uuid(),
  reporter_id  uuid references public.profiles (id) on delete set null,
  kind         text not null check (kind in ('scan', 'avatar', 'crew', 'plan')),
  target_id    uuid not null,
  owner_id     uuid references public.profiles (id) on delete cascade,
  reason       text not null check (reason in ('spam', 'offensive', 'impersonation', 'other')),
  note         text check (char_length(note) <= 500),
  snapshot     jsonb not null default '{}'::jsonb,
  status       text not null default 'open' check (status in ('open', 'handled')),
  resolution   text check (resolution in ('dismissed', 'removed', 'warned', 'banned')),
  handled_at   timestamptz,
  handled_by   uuid references public.profiles (id) on delete set null,
  created_at   timestamptz not null default now()
);
create index content_reports_reporter_idx on public.content_reports (reporter_id, created_at);
create index content_reports_open_idx on public.content_reports (status, created_at);
create index content_reports_target_idx on public.content_reports (kind, target_id);

-- What a reporter no longer sees. photo_path: for avatars and crews, the photo that was reported (a new photo
-- shows again).
create table public.content_hides (
  user_id     uuid not null references public.profiles (id) on delete cascade,
  kind        text not null check (kind in ('scan', 'avatar', 'crew', 'plan')),
  target_id   uuid not null,
  photo_path  text,
  created_at  timestamptz not null default now(),
  primary key (user_id, kind, target_id)
);

-- Messages from the founders, shown once when the app opens: a warning, or that something was removed.
create table public.user_notices (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null references public.profiles (id) on delete cascade,
  kind        text not null check (kind in ('warning', 'removed')),
  message     text not null check (char_length(message) between 1 and 500),
  created_at  timestamptz not null default now(),
  seen_at     timestamptz
);
create index user_notices_user_idx on public.user_notices (user_id, seen_at);

alter table public.content_reports enable row level security;
alter table public.content_hides enable row level security;
alter table public.user_notices enable row level security;
revoke all on public.content_reports, public.content_hides, public.user_notices from anon, authenticated;
grant select on public.content_hides, public.user_notices to authenticated;

create policy "content_hides_select_own" on public.content_hides
  for select to authenticated using (user_id = (select auth.uid()));
create policy "user_notices_select_own" on public.user_notices
  for select to authenticated using (user_id = (select auth.uid()));

-- Reports per person per day, people and content together.
create function public.reports_today(uid uuid)
returns int
language sql
stable
security definer
set search_path = public
as $$
  select (select count(*) from user_reports where reporter_id = uid and created_at > now() - interval '1 day')::int
       + (select count(*) from content_reports where reporter_id = uid and created_at > now() - interval '1 day')::int;
$$;
revoke execute on function public.reports_today(uuid) from public, anon, authenticated;

-- report_user (feedback round 5) now shares the daily limit with content reports.
create or replace function public.report_user(target uuid, reason text, note text default null)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  uid uuid := require_uid();
begin
  if target = uid or not exists (select 1 from profiles where id = target) then
    raise exception 'not_found' using errcode = 'P0002';
  end if;
  if reports_today(uid) >= 20 then
    raise exception 'rate_limited' using errcode = '54000';
  end if;
  insert into user_reports (reporter_id, reported_id, reason, note)
  values (uid, target, report_user.reason, nullif(left(btrim(coalesce(report_user.note, '')), 500), ''));
end;
$$;

-- Reports a split, a profile photo, a crew or a plan, and hides it for the reporter at once.
-- Errors: not_found (unknown, not visible to you, or your own), invalid_report, rate_limited (20 a day).
create function public.report_content(kind text, target uuid, reason text, note text default null)
returns void
language plpgsql
security definer
set search_path = public
as $$
#variable_conflict use_variable
declare
  uid uuid := require_uid();
  owner uuid;
  photo text;
  snap jsonb;
begin
  if reason is null or reason not in ('spam', 'offensive', 'impersonation', 'other') then
    raise exception 'invalid_report' using errcode = 'P0001';
  end if;

  if kind = 'scan' then
    select s.user_id, s.photo_path, jsonb_build_object('photo_path', s.photo_path, 'score', s.score, 'bar_id', s.bar_id)
      into owner, photo, snap
    from scans s where s.id = target and can_view_profile(uid, s.user_id);
  elsif kind = 'avatar' then
    select p.id, p.avatar_path, jsonb_build_object('photo_path', p.avatar_path, 'display_name', p.display_name)
      into owner, photo, snap
    from profiles p where p.id = target and p.avatar_path is not null;
  elsif kind = 'crew' then
    select (select m.user_id from group_members m where m.group_id = g.id and m.role = 'owner'), g.photo_path,
           jsonb_build_object('photo_path', g.photo_path, 'name', g.name, 'emoji', g.emoji, 'prize_text', g.prize_text)
      into owner, photo, snap
    from groups g where g.id = target and is_group_member(g.id);
  elsif kind = 'plan' then
    select e.created_by, null, jsonb_build_object('title', e.title, 'note', e.note, 'location_text', e.location_text,
                                                  'group_id', e.group_id)
      into owner, photo, snap
    from events e where e.id = target and is_group_member(e.group_id);
  else
    raise exception 'invalid_report' using errcode = 'P0001';
  end if;

  if snap is null or owner = uid then
    raise exception 'not_found' using errcode = 'P0002';
  end if;
  if reports_today(uid) >= 20 then
    raise exception 'rate_limited' using errcode = '54000';
  end if;

  insert into content_reports (reporter_id, kind, target_id, owner_id, reason, note, snapshot)
  values (uid, kind, target, owner, reason, nullif(left(btrim(coalesce(note, '')), 500), ''), snap);
  insert into content_hides (user_id, kind, target_id, photo_path)
  values (uid, kind, target, photo)
  on conflict on constraint content_hides_pkey do update set photo_path = excluded.photo_path, created_at = now();
end;
$$;

-- People you blocked, newest first, for Settings > Blocked people.
create function public.my_blocks()
returns table (id uuid, username text, display_name text, avatar_color text, avatar_path text, blocked_at timestamptz)
language sql
stable
security definer
set search_path = public
as $$
  select p.id, p.username, p.display_name, p.avatar_color, p.avatar_path, b.created_at
  from user_blocks b
  join profiles p on p.id = b.blocked_id
  where b.blocker_id = require_uid()
  order by b.created_at desc;
$$;

create function public.mark_notices_seen(ids uuid[])
returns void
language sql
security definer
set search_path = public
as $$
  update user_notices set seen_at = now()
  where user_id = require_uid() and id = any(ids) and seen_at is null;
$$;

-- ---------------------------------------------------------------------------
-- Moderation (founders). The app calls the `moderate` edge function, which checks is_admin and runs these with
-- the service role (it also deletes photos from storage and bans the auth user).
-- ---------------------------------------------------------------------------

-- The open-report badge on Settings > Reports. Admins only.
create function public.admin_open_report_count()
returns int
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  uid uuid := require_uid();
begin
  if not is_admin(uid) then
    raise exception 'not_allowed' using errcode = '42501';
  end if;
  return (select count(*) from user_reports where status = 'open')::int
       + (select count(*) from content_reports where status = 'open')::int;
end;
$$;

create function public.profile_brief(uid uuid)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select jsonb_build_object('id', p.id, 'username', p.username, 'display_name', p.display_name,
                            'avatar_color', p.avatar_color, 'avatar_path', p.avatar_path, 'banned_at', p.banned_at)
  from profiles p where p.id = uid;
$$;
revoke execute on function public.profile_brief(uuid) from public, anon, authenticated;

-- Every open report, oldest first, with who reported whom and how often that person was reported before.
create function public.moderation_queue()
returns table (item jsonb)
language sql
stable
security definer
set search_path = public
as $$
  with open_reports as (
    select 'user'::text as report_type, r.id, 'profile'::text as kind, r.reported_id as target_id,
           r.reported_id as owner_id, r.reporter_id, r.reason, r.note,
           jsonb_build_object('photo_path', p.avatar_path, 'display_name', p.display_name, 'username', p.username)
             as snapshot,
           r.created_at
    from user_reports r
    left join profiles p on p.id = r.reported_id
    where r.status = 'open'
    union all
    select 'content', c.id, c.kind, c.target_id, c.owner_id, c.reporter_id, c.reason, c.note, c.snapshot, c.created_at
    from content_reports c
    where c.status = 'open'
  )
  select jsonb_build_object(
           'report_type', o.report_type, 'id', o.id, 'kind', o.kind, 'target_id', o.target_id,
           'reason', o.reason, 'note', o.note, 'snapshot', o.snapshot, 'created_at', o.created_at,
           'reporter', profile_brief(o.reporter_id), 'owner', profile_brief(o.owner_id),
           'reports_about_owner',
             (select count(*) from user_reports u where u.reported_id = o.owner_id)
             + (select count(*) from content_reports c where c.owner_id = o.owner_id)
         )
  from open_reports o
  order by o.created_at;
$$;

-- Acts on a report: 'dismiss', 'remove' (the content; for a person: name and photo reset), 'warn' or 'ban'.
-- Closes every open report about the same thing (a ban: about that person). Returns the storage objects the
-- caller must delete ({bucket, path}) and the user to ban in Auth.
create function public.moderation_resolve(admin uuid, report_type text, report_id uuid, action text,
                                          message text default null)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
#variable_conflict use_variable
declare
  r_kind text;
  r_target uuid;
  r_owner uuid;
  r_status text;
  snap jsonb;
  objects jsonb := '[]'::jsonb;
  path text;
  resolution text;
  removed_message constant text :=
    'Something you posted broke the Splitsy terms and was removed. Keep it friendly: repeated reports can get your account suspended.';
  warning_message constant text :=
    'A founder looked at a report about your account. Keep it friendly: repeated reports can get your account suspended.';
begin
  if not is_admin(admin) then
    raise exception 'not_allowed' using errcode = '42501';
  end if;
  if action not in ('dismiss', 'remove', 'warn', 'ban') then
    raise exception 'invalid_action' using errcode = 'P0001';
  end if;

  if report_type = 'user' then
    select 'profile', r.reported_id, r.reported_id, r.status, '{}'::jsonb
      into r_kind, r_target, r_owner, r_status, snap
    from user_reports r where r.id = report_id for update;
  elsif report_type = 'content' then
    select c.kind, c.target_id, c.owner_id, c.status, c.snapshot
      into r_kind, r_target, r_owner, r_status, snap
    from content_reports c where c.id = report_id for update;
  end if;
  if r_status is null then
    raise exception 'not_found' using errcode = 'P0002';
  end if;
  if r_status <> 'open' then
    raise exception 'already_handled' using errcode = 'P0001';
  end if;

  resolution := case action when 'dismiss' then 'dismissed' when 'remove' then 'removed'
                            when 'warn' then 'warned' else 'banned' end;

  if action = 'remove' then
    if r_kind = 'profile' then
      select p.avatar_path into path from profiles p where p.id = r_owner;
      if path is not null then objects := objects || jsonb_build_object('bucket', 'avatars', 'path', path); end if;
      update profiles p
      set avatar_path = null, display_name = 'Splitsy player',
          username = 'player_' || left(replace(p.id::text, '-', ''), 8)
      where p.id = r_owner;
    elsif r_kind = 'scan' then
      delete from scans s where s.id = r_target returning s.photo_path into path;
      if path is not null then
        objects := objects || jsonb_build_object('bucket', 'scans', 'path', regexp_replace(path, '^scans/', ''));
      end if;
    elsif r_kind = 'avatar' then
      update profiles p set avatar_path = null
      where p.id = r_owner and p.avatar_path = snap ->> 'photo_path';
      if found then objects := objects || jsonb_build_object('bucket', 'avatars', 'path', snap ->> 'photo_path'); end if;
    elsif r_kind = 'crew' then
      update groups g set photo_path = null where g.id = r_target and g.photo_path = snap ->> 'photo_path';
      if found then objects := objects || jsonb_build_object('bucket', 'crew-photos', 'path', snap ->> 'photo_path'); end if;
      update groups g set name = 'Crew' where g.id = r_target and g.name = snap ->> 'name';
      update groups g set prize_text = null where g.id = r_target and g.prize_text = snap ->> 'prize_text';
    elsif r_kind = 'plan' then
      update events e set title = 'Pints', note = null, location_text = null where e.id = r_target;
    end if;
    if r_owner is not null then
      insert into user_notices (user_id, kind, message) values (r_owner, 'removed', coalesce(message, removed_message));
    end if;
  elsif action = 'warn' and r_owner is not null then
    insert into user_notices (user_id, kind, message) values (r_owner, 'warning', coalesce(message, warning_message));
  elsif action = 'ban' and r_owner is not null then
    update profiles p set banned_at = now() where p.id = r_owner;
    -- Leaving each crew passes ownership on (group_members_after_delete).
    delete from group_members m where m.user_id = r_owner;
    delete from follows f where f.follower_id = r_owner or f.followee_id = r_owner;
  end if;

  -- Close this report and every open one about the same thing.
  if action = 'ban' then
    update user_reports u set status = 'handled', resolution = 'banned', handled_at = now(), handled_by = admin
    where u.status = 'open' and u.reported_id = r_owner;
    update content_reports c set status = 'handled', resolution = 'banned', handled_at = now(), handled_by = admin
    where c.status = 'open' and c.owner_id = r_owner;
  elsif report_type = 'user' then
    update user_reports u set status = 'handled', resolution = resolution, handled_at = now(), handled_by = admin
    where u.status = 'open' and u.reported_id = r_owner;
  else
    update content_reports c set status = 'handled', resolution = resolution, handled_at = now(), handled_by = admin
    where c.status = 'open' and c.kind = r_kind and c.target_id = r_target;
  end if;

  return jsonb_build_object('objects', objects, 'banned_user', case when action = 'ban' then r_owner end);
end;
$$;

revoke execute on function public.moderation_queue() from public, anon, authenticated;
revoke execute on function public.moderation_resolve(uuid, text, uuid, text, text) from public, anon, authenticated;
grant execute on function public.moderation_queue() to service_role;
grant execute on function public.moderation_resolve(uuid, text, uuid, text, text) to service_role;

-- Every new report emails a founder (notify-report). Reporting never waits for, or fails on, the email.
-- The function URL is derived from import-bars' (Vault), and it shares the worker secret.
create function public.notify_new_report()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  begin
    perform net.http_post(
      url := replace((select decrypted_secret from vault.decrypted_secrets where name = 'import_bars_url'),
                     '/import-bars', '/notify-report'),
      headers := jsonb_build_object(
        'Content-Type', 'application/json',
        'x-worker-secret', (select decrypted_secret from vault.decrypted_secrets where name = 'import_worker_secret')
      ),
      body := jsonb_build_object('report_type', tg_argv[0], 'id', new.id),
      timeout_milliseconds := 30000
    )
    where exists (select 1 from vault.decrypted_secrets where name = 'import_bars_url');
  exception when others then
    raise warning 'notify_new_report failed: %', sqlerrm;
  end;
  return null;
end;
$$;
revoke execute on function public.notify_new_report() from public, anon, authenticated;

create trigger user_reports_notify after insert on public.user_reports
  for each row execute function public.notify_new_report('user');
create trigger content_reports_notify after insert on public.content_reports
  for each row execute function public.notify_new_report('content');

-- ---------------------------------------------------------------------------
-- Blocks reach into shared crews
-- ---------------------------------------------------------------------------

-- A block either way hides splits and their photos (crew mates included); you always see your own.
create or replace function public.can_view_profile(viewer uuid, owner uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select viewer = owner
      or (
        not is_blocked_between(viewer, owner)
        and (
          shares_group(viewer, owner)
          or exists (
            select 1 from follows f
            where f.follower_id = viewer and f.followee_id = owner and f.status = 'accepted'
          )
        )
      );
$$;

-- Splits you reported are gone for you too.
drop policy "scans_select_visible" on public.scans;
create policy "scans_select_visible" on public.scans
  for select to authenticated
  using (
    public.can_view_profile((select auth.uid()), user_id)
    and not exists (
      select 1 from public.content_hides h
      where h.user_id = (select auth.uid()) and h.kind = 'scan' and h.target_id = scans.id
    )
  );

-- Plans and RSVPs by someone you blocked.
drop policy "events_select_member" on public.events;
create policy "events_select_member" on public.events
  for select to authenticated
  using (
    public.is_group_member(group_id)
    and not exists (
      select 1 from public.user_blocks b where b.blocker_id = (select auth.uid()) and b.blocked_id = events.created_by
    )
  );

drop policy "event_rsvps_select_member" on public.event_rsvps;
create policy "event_rsvps_select_member" on public.event_rsvps
  for select to authenticated
  using (
    public.is_event_member(event_id)
    and not exists (
      select 1 from public.user_blocks b where b.blocker_id = (select auth.uid()) and b.blocked_id = event_rsvps.user_id
    )
  );

-- Duels involving someone you blocked.
drop policy "duels_select_member" on public.duels;
create policy "duels_select_member" on public.duels
  for select to authenticated
  using (
    public.is_group_member(group_id)
    and not exists (
      select 1 from public.user_blocks b
      where b.blocker_id = (select auth.uid()) and b.blocked_id in (duels.challenger_id, duels.opponent_id)
    )
  );

create or replace function public.crew_duels(for_group uuid)
returns table (id uuid, group_id uuid, challenger_id uuid, opponent_id uuid, length text, status text,
               created_at timestamptz, responded_at timestamptz, starts_at timestamptz, ends_at timestamptz,
               challenger_best int, opponent_best int, winner_id uuid)
language plpgsql
stable
security definer
set search_path = public
as $$
#variable_conflict use_column
declare
  uid uuid := require_uid();
begin
  if not is_group_member(for_group) then
    raise exception 'not_a_member' using errcode = '42501';
  end if;

  return query
  with shown as (
    select d.*
    from duels d
    where d.group_id = for_group
      and (
        (d.status = 'pending' and d.created_at > now() - interval '1 day')
        or (d.status = 'accepted' and d.ends_at > now() - interval '14 days')
      )
      and not exists (
        select 1 from user_blocks b where b.blocker_id = uid and b.blocked_id in (d.challenger_id, d.opponent_id)
      )
  ),
  scored as (
    select sh.id,
           (select max(s.score)::int from scans s
            where s.user_id = sh.challenger_id and s.status = 'scored' and s.at_bar
              and s.created_at >= sh.starts_at and s.created_at < sh.ends_at) as challenger_best,
           (select max(s.score)::int from scans s
            where s.user_id = sh.opponent_id and s.status = 'scored' and s.at_bar
              and s.created_at >= sh.starts_at and s.created_at < sh.ends_at) as opponent_best
    from shown sh
  )
  select sh.id, sh.group_id, sh.challenger_id, sh.opponent_id, sh.length, sh.status, sh.created_at,
         sh.responded_at, sh.starts_at, sh.ends_at, sc.challenger_best, sc.opponent_best,
         case
           when sh.status <> 'accepted' or sh.ends_at > now() then null
           when coalesce(sc.challenger_best, -1) > coalesce(sc.opponent_best, -1) then sh.challenger_id
           when coalesce(sc.opponent_best, -1) > coalesce(sc.challenger_best, -1) then sh.opponent_id
         end
  from shown sh
  join scored sc on sc.id = sh.id
  order by (sh.status = 'pending') desc, coalesce(sh.ends_at, sh.created_at) desc;
end;
$$;

-- Nobody can challenge someone they blocked, or who blocked them.
create or replace function public.create_duel(for_group uuid, opponent uuid, length text)
returns duels
language plpgsql
security definer
set search_path = public
as $$
declare
  uid uuid := require_profile();
  created duels;
begin
  if not is_group_member(for_group) then
    raise exception 'not_a_member' using errcode = '42501';
  end if;
  if opponent is null or opponent = uid
     or not exists (select 1 from group_members m where m.group_id = for_group and m.user_id = opponent)
     or is_blocked_between(uid, opponent) then
    raise exception 'invalid_opponent' using errcode = 'P0001';
  end if;
  if create_duel.length is null or create_duel.length not in ('day', 'week') then
    raise exception 'invalid_duel_length' using errcode = 'P0001';
  end if;

  -- Serializes duel creation per crew.
  perform 1 from groups g where g.id = for_group for update;
  if exists (
    select 1 from duels d
    where d.group_id = for_group
      and least(d.challenger_id, d.opponent_id) = least(uid, opponent)
      and greatest(d.challenger_id, d.opponent_id) = greatest(uid, opponent)
      and duel_is_open(d)
  ) then
    raise exception 'duel_already_open' using errcode = 'P0001';
  end if;

  insert into duels (group_id, challenger_id, opponent_id, length)
  values (for_group, uid, opponent, create_duel.length)
  returning * into created;
  return created;
end;
$$;

-- Leaderboards keep the blocked person's row (the ranks stay true) but show it as "Blocked player".
-- New column is_blocked, so the app can show a plain avatar and not open their splits.
drop function public.competition_standings(uuid);
create function public.competition_standings(competition_id uuid)
returns table (user_id uuid, username text, display_name text, avatar_color text, avatar_path text,
               nights_counted int, average double precision, points int, qualified boolean, perfect_count int,
               best_score int, split_count int, rank int, is_blocked boolean)
language plpgsql
stable
security definer
set search_path = public
as $$
#variable_conflict use_column
declare
  uid uuid := require_uid();
  comp competitions;
begin
  select * into comp from competitions c where c.id = competition_standings.competition_id;
  if not found or not is_group_member(comp.group_id) then
    raise exception 'not_a_member' using errcode = '42501';
  end if;

  return query
  with members as (
    select m.user_id
    from group_members m
    where m.group_id = comp.group_id
  ),
  -- Counted scans: scored, at a bar, inside [starts_at, ends_at).
  counted as (
    select s.user_id, s.night_key, s.score
    from scans s
    join members m on m.user_id = s.user_id
    where s.status = 'scored'
      and s.at_bar
      and s.created_at >= comp.starts_at
      and s.created_at < comp.ends_at
  ),
  scan_stats as (
    select c.user_id,
           count(distinct c.night_key)::int as nights,
           avg(c.score)::numeric as average,
           sum(c.score)::int as points,
           count(*) filter (where c.score = 100)::int as perfect_count,
           max(c.score)::int as best_score,
           count(*)::int as split_count
    from counted c
    group by c.user_id
  ),
  per_member as (
    select m.user_id,
           coalesce(ss.nights, 0) as nights,
           ss.average,
           ss.points,
           ss.points is not null as qualified,
           coalesce(ss.perfect_count, 0) as perfect_count,
           ss.best_score,
           coalesce(ss.split_count, 0) as split_count,
           exists (select 1 from user_blocks b where b.blocker_id = uid and b.blocked_id = m.user_id) as blocked
    from members m
    left join scan_stats ss on ss.user_id = m.user_id
  )
  select pm.user_id,
         case when pm.blocked then '' else p.username end,
         case when pm.blocked then 'Blocked player' else p.display_name end,
         case when pm.blocked then '#8C7B6B' else p.avatar_color end,
         case when pm.blocked then null else p.avatar_path end,
         pm.nights,
         round(pm.average, 2)::double precision,
         pm.points,
         pm.qualified,
         pm.perfect_count,
         pm.best_score,
         pm.split_count,
         (rank() over (
           order by pm.points desc nulls last,
                    pm.perfect_count desc,
                    pm.best_score desc nulls last
         ))::int,
         pm.blocked
  from per_member pm
  join profiles p on p.id = pm.user_id
  order by 13, 3, pm.user_id;
end;
$$;
grant execute on function public.competition_standings(uuid) to authenticated;

-- A crown held by someone you blocked is shown without their name.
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
  select h.score, h.held_since, h.user_id = uid, h.user_id,
         case when b.blocked_id is null then p.display_name else 'Blocked player' end,
         case when b.blocked_id is null then p.avatar_color else '#8C7B6B' end
  from crowns_for_viewer(uid) h
  join profiles p on p.id = h.user_id
  left join user_blocks b on b.blocker_id = uid and b.blocked_id = h.user_id
  where h.bar_id = for_bar;
end;
$$;

-- ---------------------------------------------------------------------------
-- Global monthly cap on scan scoring (score-scan reserves before each model call)
-- ---------------------------------------------------------------------------

alter table public.paid_usage drop constraint paid_usage_kind_check;
alter table public.paid_usage add constraint paid_usage_kind_check
  check (kind in ('cell_research', 'bar_report_check', 'scan'));

-- ---------------------------------------------------------------------------
-- Sign in with Apple: refresh tokens for revoking on account deletion (guideline 5.1.1(v))
-- ---------------------------------------------------------------------------

create table public.apple_tokens (
  user_id        uuid primary key references auth.users (id) on delete cascade,
  client_id      text not null,
  refresh_token  text not null,
  updated_at     timestamptz not null default now()
);
alter table public.apple_tokens enable row level security;
revoke all on public.apple_tokens from anon, authenticated;
