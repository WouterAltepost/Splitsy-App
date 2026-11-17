-- Phase 10 batch 2 (17 Nov 2026): moderation, bans and timed suspensions, look-ups, removing a scan, score override.
--
-- * moderation_resolve (shared by the app's moderate function and the portal) now writes the audit log, and a ban
--   from a report is permanent (banned_until null).
-- * Timed suspensions of 1, 7 or 30 days lift themselves: require_uid/is_suspended stop counting them at
--   banned_until, Auth's ban_duration ends at the same time, and a cron job clears banned_at afterwards so older app
--   builds (which only look at banned_at) let the person back in too. A timed suspension keeps crews and follows;
--   a permanent ban removes them, as a ban from a report always did.
-- * Score override: points, standings, crowns, duels and badges are all computed from scans.score when read, so the
--   override changes score and tier in place and keeps the original next to it. Only the server writes these.

-- ---------------------------------------------------------------------------
-- Moderation: the audit log and permanent bans
-- ---------------------------------------------------------------------------

create or replace function public.moderation_resolve(admin uuid, report_type text, report_id uuid, action text,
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
  closed int := 0;
  n int;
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
    update profiles p set banned_at = now(), banned_until = null where p.id = r_owner;
    -- Leaving each crew passes ownership on (group_members_after_delete).
    delete from group_members m where m.user_id = r_owner;
    delete from follows f where f.follower_id = r_owner or f.followee_id = r_owner;
  end if;

  -- Close this report and every open one about the same thing.
  if action = 'ban' then
    update user_reports u set status = 'handled', resolution = 'banned', handled_at = now(), handled_by = admin
    where u.status = 'open' and u.reported_id = r_owner;
    get diagnostics n = row_count;
    closed := closed + n;
    update content_reports c set status = 'handled', resolution = 'banned', handled_at = now(), handled_by = admin
    where c.status = 'open' and c.owner_id = r_owner;
    get diagnostics n = row_count;
    closed := closed + n;
  elsif report_type = 'user' then
    update user_reports u set status = 'handled', resolution = resolution, handled_at = now(), handled_by = admin
    where u.status = 'open' and u.reported_id = r_owner;
    get diagnostics closed = row_count;
  else
    update content_reports c set status = 'handled', resolution = resolution, handled_at = now(), handled_by = admin
    where c.status = 'open' and c.kind = r_kind and c.target_id = r_target;
    get diagnostics closed = row_count;
  end if;

  -- The portal sets splitsy.audit_source/audit_reason (admin_moderate); the app's moderate function doesn't.
  perform log_admin_action(
    admin, 'report.' || action, 'user', r_owner::text, (select p.username from profiles p where p.id = r_owner),
    nullif(current_setting('splitsy.audit_reason', true), ''),
    jsonb_build_object('report_type', report_type, 'kind', r_kind, 'target_id', r_target, 'reports_closed', closed,
                       'message', message),
    coalesce(nullif(current_setting('splitsy.audit_source', true), ''), 'app'));

  return jsonb_build_object('objects', objects, 'banned_user', case when action = 'ban' then r_owner end);
end;
$$;
revoke execute on function public.moderation_resolve(uuid, text, uuid, text, text) from public, anon, authenticated;
grant execute on function public.moderation_resolve(uuid, text, uuid, text, text) to service_role;

-- The portal's decision on a report: the same as the app's, logged as a portal action with a reason.
create function public.admin_moderate(actor uuid, report_type text, report_id uuid, decision text,
                                      message text default null, reason text default null)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  result jsonb;
begin
  perform require_staff(actor, case when decision = 'ban' then 'ban' else 'moderate' end);
  perform set_config('splitsy.audit_source', 'portal', true);
  perform set_config('splitsy.audit_reason', coalesce(left(reason, 1000), ''), true);
  result := moderation_resolve(actor, report_type, report_id, decision, nullif(btrim(coalesce(message, '')), ''));
  perform set_config('splitsy.audit_source', '', true);
  perform set_config('splitsy.audit_reason', '', true);
  return result;
end;
$$;

-- ---------------------------------------------------------------------------
-- Bans and timed suspensions
-- ---------------------------------------------------------------------------

-- Suspends for 1, 7 or 30 days, or bans for good (days null). Returns Auth's ban_duration for the server to set.
-- Errors: not_allowed, not_found, invalid_days, cannot_target_self, staff_target (take the role away first),
-- reason_required.
create function public.admin_suspend(actor uuid, target uuid, days int, reason text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  label text;
  until_at timestamptz;
begin
  perform require_staff(actor, 'ban');
  if days is not null and days not in (1, 7, 30) then
    raise exception 'invalid_days' using errcode = 'P0001';
  end if;
  if char_length(btrim(coalesce(reason, ''))) < 3 then
    raise exception 'reason_required' using errcode = 'P0001';
  end if;
  if target = actor then
    raise exception 'cannot_target_self' using errcode = 'P0001';
  end if;
  select p.username into label from profiles p where p.id = target for update;
  if label is null then
    raise exception 'not_found' using errcode = 'P0002';
  end if;
  if exists (select 1 from staff_roles r where r.user_id = target) then
    raise exception 'staff_target' using errcode = 'P0001';
  end if;

  until_at := case when days is null then null else now() + make_interval(days => days) end;
  update profiles p set banned_at = now(), banned_until = until_at where p.id = target;
  if days is null then
    delete from group_members m where m.user_id = target;
    delete from follows f where f.follower_id = target or f.followee_id = target;
  end if;

  perform log_admin_action(actor, case when days is null then 'user.ban' else 'user.suspend' end, 'user',
                           target::text, label, reason, jsonb_build_object('days', days, 'until', until_at));
  return jsonb_build_object('ban_duration', case when days is null then '876000h' else (days * 24) || 'h' end,
                            'banned_until', until_at);
end;
$$;

-- Lifts a ban or suspension. Crews left by a permanent ban aren't restored.
create function public.admin_unban(actor uuid, target uuid, reason text default null)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  label text;
  was timestamptz;
begin
  perform require_staff(actor, 'ban');
  select p.username, p.banned_at into label, was from profiles p where p.id = target for update;
  if label is null then
    raise exception 'not_found' using errcode = 'P0002';
  end if;
  update profiles p set banned_at = null, banned_until = null where p.id = target;
  perform log_admin_action(actor, 'user.unban', 'user', target::text, label, reason,
                           jsonb_build_object('was_banned_at', was));
end;
$$;

-- Ended suspensions: clear banned_at so build 10 (which only checks banned_at) lets the person in again.
create function public.clear_ended_suspensions()
returns int
language sql
security definer
set search_path = public
as $$
  with cleared as (
    update profiles p set banned_at = null, banned_until = null
    where p.banned_until is not null and p.banned_until <= now()
    returning p.id
  )
  select count(*)::int from cleared;
$$;
revoke execute on function public.clear_ended_suspensions() from public, anon, authenticated;

select cron.schedule('clear-ended-suspensions', '*/10 * * * *', $job$ select public.clear_ended_suspensions(); $job$);

-- ---------------------------------------------------------------------------
-- Scans: remove one, override a score
-- ---------------------------------------------------------------------------

alter table public.scans
  add column original_score int check (original_score between 0 and 100),
  add column score_adjusted_at timestamptz,
  add column score_adjusted_by uuid references public.profiles (id) on delete set null,
  add column score_adjust_reason text check (char_length(score_adjust_reason) <= 1000);

-- The tier for a score: mirrors TIER_MIN_SCORES in supabase/functions/score-scan/config.ts.
create function public.tier_for_score(score int)
returns text
language sql
immutable
as $$
  select case when score >= 100 then 'perfect' when score >= 85 then 'excellent' when score >= 65 then 'good'
              when score >= 40 then 'decent' else 'miss' end;
$$;

-- Founders: sets a scored scan's score (and tier). The first override keeps the model's score in original_score.
-- Errors: not_allowed, not_found, not_scored, invalid_score, reason_required.
create function public.admin_override_score(actor uuid, scan_id uuid, new_score int, reason text)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  s scans;
  label text;
begin
  perform require_staff(actor, 'override_score');
  if new_score is null or new_score not between 0 and 100 then
    raise exception 'invalid_score' using errcode = 'P0001';
  end if;
  if char_length(btrim(coalesce(reason, ''))) < 3 then
    raise exception 'reason_required' using errcode = 'P0001';
  end if;
  select * into s from scans x where x.id = scan_id for update;
  if not found then
    raise exception 'not_found' using errcode = 'P0002';
  end if;
  if s.status <> 'scored' then
    raise exception 'not_scored' using errcode = 'P0001';
  end if;

  update scans x
  set original_score = coalesce(x.original_score, x.score), score = new_score, tier = tier_for_score(new_score),
      score_adjusted_at = now(), score_adjusted_by = actor, score_adjust_reason = left(btrim(reason), 1000)
  where x.id = scan_id;

  select p.username into label from profiles p where p.id = s.user_id;
  perform log_admin_action(actor, 'scan.override', 'scan', scan_id::text, coalesce('@' || label, 'scan'), reason,
                           jsonb_build_object('from', s.score, 'to', new_score,
                                              'original', coalesce(s.original_score, s.score)));
end;
$$;

-- Founders and admins: deletes one scan (any status), tells the owner, closes reports about it. Returns the storage
-- key of its photo in the scans bucket, for the server to delete.
create function public.admin_remove_scan(actor uuid, scan_id uuid, reason text)
returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  s scans;
  label text;
begin
  perform require_staff(actor, 'remove_scan');
  if char_length(btrim(coalesce(reason, ''))) < 3 then
    raise exception 'reason_required' using errcode = 'P0001';
  end if;
  delete from scans x where x.id = scan_id returning * into s;
  if s.id is null then
    raise exception 'not_found' using errcode = 'P0002';
  end if;
  insert into user_notices (user_id, kind, message)
  values (s.user_id, 'removed',
          'A split of yours broke the Splitsy terms and was removed. Keep it friendly: repeated reports can get your account suspended.');
  update content_reports c set status = 'handled', resolution = 'removed', handled_at = now(), handled_by = actor
  where c.status = 'open' and c.kind = 'scan' and c.target_id = scan_id;

  select p.username into label from profiles p where p.id = s.user_id;
  perform log_admin_action(actor, 'scan.remove', 'user', s.user_id::text, label, reason,
                           jsonb_build_object('scan_id', s.id, 'score', s.score, 'status', s.status, 'bar_id', s.bar_id,
                                              'taken_at', s.created_at));
  return regexp_replace(s.photo_path, '^scans/', '');
end;
$$;

-- ---------------------------------------------------------------------------
-- Look-ups
-- ---------------------------------------------------------------------------

-- Everything the user page shows, in one call.
create function public.admin_user_detail(actor uuid, target uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  result jsonb;
begin
  perform require_staff(actor, 'view');
  select jsonb_build_object(
    'profile', to_jsonb(p) - 'is_admin',
    'email', u.email,
    'providers', coalesce(u.raw_app_meta_data -> 'providers', '[]'::jsonb),
    'signed_up_at', u.created_at,
    'last_sign_in_at', u.last_sign_in_at,
    'last_active_at', greatest(u.last_sign_in_at,
                               (select max(se.updated_at) from auth.sessions se where se.user_id = p.id),
                               (select max(s.created_at) from scans s where s.user_id = p.id)),
    'suspended', is_suspended(p.id),
    'role', (select r.role from staff_roles r where r.user_id = p.id),
    'scans', (select jsonb_build_object(
                'scored', count(*) filter (where s.status = 'scored'),
                'rejected', count(*) filter (where s.status = 'rejected'),
                'failed', count(*) filter (where s.status = 'failed'),
                'average', round(avg(s.score) filter (where s.status = 'scored'), 1),
                'best', max(s.score),
                'adjusted', count(*) filter (where s.score_adjusted_at is not null))
              from scans s where s.user_id = p.id),
    'recent_scans', coalesce((select jsonb_agg(x order by x.created_at desc) from (
                       select s.id, s.score, s.tier, s.status, s.reject_reason, s.at_bar, s.photo_path, s.created_at,
                              s.score_adjusted_at, b.name as bar_name
                       from scans s left join bars b on b.id = s.bar_id
                       where s.user_id = p.id order by s.created_at desc limit 24) x), '[]'::jsonb),
    'crews', coalesce((select jsonb_agg(jsonb_build_object('id', g.id, 'name', g.name, 'emoji', g.emoji,
                                                           'role', m.role, 'joined_at', m.joined_at,
                                                           'members', (select count(*) from group_members m2 where m2.group_id = g.id))
                                        order by m.joined_at)
                       from group_members m join groups g on g.id = m.group_id where m.user_id = p.id), '[]'::jsonb),
    'follows', jsonb_build_object(
                 'followers', (select count(*) from follows f where f.followee_id = p.id and f.status = 'accepted'),
                 'following', (select count(*) from follows f where f.follower_id = p.id and f.status = 'accepted'),
                 'pending_in', (select count(*) from follows f where f.followee_id = p.id and f.status = 'pending'),
                 'blocked_by', (select count(*) from user_blocks b where b.blocked_id = p.id),
                 'blocks', (select count(*) from user_blocks b where b.blocker_id = p.id)),
    'reports_received', coalesce((select jsonb_agg(x order by x.created_at desc) from (
                           select 'user' as report_type, r.id, 'profile' as kind, r.reason, r.note, r.status,
                                  r.resolution, r.created_at, rp.username as reporter
                           from user_reports r left join profiles rp on rp.id = r.reporter_id where r.reported_id = p.id
                           union all
                           select 'content', c.id, c.kind, c.reason, c.note, c.status, c.resolution, c.created_at,
                                  rp.username
                           from content_reports c left join profiles rp on rp.id = c.reporter_id where c.owner_id = p.id
                           order by created_at desc limit 50) x), '[]'::jsonb),
    'reports_made', coalesce((select jsonb_agg(x order by x.created_at desc) from (
                       select 'person' as kind, r.reason, r.status, r.created_at, tp.username as about
                       from user_reports r left join profiles tp on tp.id = r.reported_id where r.reporter_id = p.id
                       union all
                       select c.kind, c.reason, c.status, c.created_at, tp.username
                       from content_reports c left join profiles tp on tp.id = c.owner_id where c.reporter_id = p.id
                       union all
                       select 'bar', 'no_stout', r.status, r.created_at, r.bar_name
                       from bar_reports r where r.reporter_id = p.id
                       order by created_at desc limit 50) x), '[]'::jsonb),
    'notices', coalesce((select jsonb_agg(jsonb_build_object('kind', n.kind, 'message', n.message,
                                                             'created_at', n.created_at, 'seen_at', n.seen_at)
                                          order by n.created_at desc)
                         from user_notices n where n.user_id = p.id), '[]'::jsonb),
    'map_tips', jsonb_build_object(
                  'confirmed', (select count(*) from map_tips t where t.user_id = p.id and t.outcome = 'confirmed'),
                  'strikes', (select count(*) from map_tips t where t.user_id = p.id and t.outcome = 'rejected'
                                and t.decided_at > now() - interval '90 days'),
                  'locked_until', map_tips_locked_until(p.id)),
    'log', coalesce((select jsonb_agg(x order by x.created_at desc) from (
              select l.action, l.actor_label, l.reason, l.created_at, l.details
              from admin_audit_log l where l.target_id = p.id::text order by l.created_at desc limit 20) x), '[]'::jsonb)
  ) into result
  from profiles p
  left join auth.users u on u.id = p.id
  where p.id = target;
  if result is null then
    raise exception 'not_found' using errcode = 'P0002';
  end if;
  return result;
end;
$$;

-- The moderation queue for the portal: moderation_queue plus each owner's suspension state.
create function public.admin_moderation_queue(actor uuid)
returns table (item jsonb)
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  perform require_staff(actor, 'view');
  return query
  select q.item || jsonb_build_object('owner_suspended', is_suspended((q.item -> 'owner' ->> 'id')::uuid),
                                      'owner_role', (select r.role from staff_roles r
                                                     where r.user_id = (q.item -> 'owner' ->> 'id')::uuid))
  from moderation_queue() q;
end;
$$;

-- Crews with search, newest first.
create function public.admin_crews(actor uuid, query text default '', max_rows int default 50, skip int default 0)
returns table (id uuid, name text, emoji text, photo_path text, invite_code text, created_at timestamptz,
               member_count int, owner_username text, round_kind text, current_round text, round_ends_at timestamptz,
               scans_30d int, total_count int)
language plpgsql
stable
security definer
set search_path = public
as $$
#variable_conflict use_column
declare
  q text := lower(btrim(coalesce(query, '')));
begin
  perform require_staff(actor, 'view');
  return query
  with base as (
    select g.*, (select count(*)::int from group_members m where m.group_id = g.id) as member_count,
           (select p.username from group_members m join profiles p on p.id = m.user_id
            where m.group_id = g.id and m.role = 'owner') as owner_username
    from groups g
    where q = '' or position(q in lower(g.name)) > 0 or lower(g.invite_code) = q
       or exists (select 1 from group_members m join profiles p on p.id = m.user_id
                  where m.group_id = g.id and lower(p.username) = regexp_replace(q, '^@', ''))
  )
  select b.id, b.name, b.emoji, b.photo_path, b.invite_code, b.created_at, b.member_count, b.owner_username,
         cur.round_kind, cur.title, cur.ends_at,
         (select count(*)::int from scans s join group_members m on m.user_id = s.user_id and m.group_id = b.id
          where s.status = 'scored' and s.created_at > now() - interval '30 days'),
         (count(*) over ())::int
  from base b
  left join lateral (
    select c.round_kind, c.title, c.ends_at from competitions c
    where c.group_id = b.id and c.starts_at <= now() and c.ends_at > now()
    order by c.starts_at desc limit 1
  ) cur on true
  order by b.created_at desc
  limit greatest(1, least(coalesce(max_rows, 50), 200)) offset greatest(0, coalesce(skip, 0));
end;
$$;

-- A round's leaderboard, the same rules as competition_standings (points = sum of counted scores; then perfects,
-- then best), without the viewer-specific parts.
create function public.admin_round_standings(actor uuid, competition_id uuid)
returns table (user_id uuid, username text, display_name text, avatar_color text, points int, perfect_count int,
               best_score int, split_count int, rank int)
language plpgsql
stable
security definer
set search_path = public
as $$
#variable_conflict use_column
declare
  comp competitions;
begin
  perform require_staff(actor, 'view');
  select * into comp from competitions c where c.id = admin_round_standings.competition_id;
  if not found then
    raise exception 'not_found' using errcode = 'P0002';
  end if;
  return query
  with stats as (
    select m.user_id, sum(s.score)::int as points, count(*) filter (where s.score = 100)::int as perfect_count,
           max(s.score)::int as best_score, count(s.id)::int as split_count
    from group_members m
    left join scans s on s.user_id = m.user_id and s.status = 'scored' and s.at_bar
                     and s.created_at >= comp.starts_at and s.created_at < comp.ends_at
    where m.group_id = comp.group_id
    group by m.user_id
  )
  select st.user_id, p.username, p.display_name, p.avatar_color, st.points, st.perfect_count, st.best_score,
         st.split_count,
         (rank() over (order by st.points desc nulls last, st.perfect_count desc, st.best_score desc nulls last))::int
  from stats st join profiles p on p.id = st.user_id
  order by 9, 3;
end;
$$;

-- Everything the crew page shows.
create function public.admin_crew_detail(actor uuid, crew_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  result jsonb;
begin
  perform require_staff(actor, 'view');
  select jsonb_build_object(
    'crew', to_jsonb(g),
    'members', coalesce((select jsonb_agg(jsonb_build_object(
                           'id', p.id, 'username', p.username, 'display_name', p.display_name,
                           'avatar_color', p.avatar_color, 'avatar_path', p.avatar_path, 'role', m.role,
                           'joined_at', m.joined_at, 'suspended', is_suspended(p.id)) order by m.role desc, m.joined_at)
                         from group_members m join profiles p on p.id = m.user_id where m.group_id = g.id), '[]'::jsonb),
    'rounds', coalesce((select jsonb_agg(jsonb_build_object(
                          'id', c.id, 'title', c.title, 'prize_text', c.prize_text, 'starts_at', c.starts_at,
                          'ends_at', c.ends_at, 'round_kind', c.round_kind, 'round_number', c.round_number,
                          'state', case when c.starts_at > now() then 'upcoming' when c.ends_at > now() then 'running'
                                        else 'finished' end)
                          order by c.starts_at desc)
                        from competitions c where c.group_id = g.id), '[]'::jsonb),
    'plans', coalesce((select jsonb_agg(jsonb_build_object(
                         'id', e.id, 'title', e.title, 'starts_at', e.starts_at, 'cancelled_at', e.cancelled_at,
                         'bar_name', b.name, 'location_text', e.location_text, 'note', e.note,
                         'created_by', cp.username,
                         'going', (select count(*) from event_rsvps r where r.event_id = e.id and r.status = 'going'),
                         'declined', (select count(*) from event_rsvps r where r.event_id = e.id and r.status = 'declined'))
                         order by e.starts_at desc)
                       from events e left join bars b on b.id = e.bar_id left join profiles cp on cp.id = e.created_by
                       where e.group_id = g.id), '[]'::jsonb),
    'duels', coalesce((select jsonb_agg(jsonb_build_object(
                         'id', d.id, 'status', d.status, 'length', d.length, 'created_at', d.created_at,
                         'starts_at', d.starts_at, 'ends_at', d.ends_at,
                         'challenger', ch.username, 'opponent', op.username,
                         'challenger_best', (select max(s.score) from scans s where s.user_id = d.challenger_id
                                               and s.status = 'scored' and s.at_bar and s.created_at >= d.starts_at
                                               and s.created_at < d.ends_at),
                         'opponent_best', (select max(s.score) from scans s where s.user_id = d.opponent_id
                                             and s.status = 'scored' and s.at_bar and s.created_at >= d.starts_at
                                             and s.created_at < d.ends_at))
                         order by d.created_at desc)
                       from duels d left join profiles ch on ch.id = d.challenger_id
                       left join profiles op on op.id = d.opponent_id
                       where d.group_id = g.id), '[]'::jsonb)
  ) into result
  from groups g where g.id = crew_id;
  if result is null then
    raise exception 'not_found' using errcode = 'P0002';
  end if;
  return result;
end;
$$;

-- Recent scans with filters. status_filter: any | scored | rejected | failed. adjusted: only overridden scores.
create function public.admin_scans(actor uuid, user_query text default '', bar_query text default '',
                                   crew_id uuid default null, from_at timestamptz default null,
                                   to_at timestamptz default null, min_score int default null,
                                   max_score int default null, status_filter text default 'any',
                                   adjusted boolean default false, max_rows int default 48, skip int default 0)
returns table (id uuid, user_id uuid, username text, display_name text, bar_id uuid, bar_name text, status text,
               reject_reason text, score int, tier text, original_score int, score_adjusted_at timestamptz,
               at_bar boolean, mode text, photo_path text, created_at timestamptz, total_count int)
language plpgsql
stable
security definer
set search_path = public
as $$
#variable_conflict use_column
declare
  uq text := lower(regexp_replace(btrim(coalesce(user_query, '')), '^@', ''));
  bq text := lower(btrim(coalesce(bar_query, '')));
begin
  perform require_staff(actor, 'view');
  if status_filter is null or status_filter not in ('any', 'scored', 'rejected', 'failed') then
    raise exception 'invalid_filter' using errcode = 'P0001';
  end if;
  return query
  select s.id, s.user_id, p.username, p.display_name, s.bar_id, b.name, s.status, s.reject_reason, s.score, s.tier,
         s.original_score, s.score_adjusted_at, s.at_bar, s.mode, s.photo_path, s.created_at,
         (count(*) over ())::int
  from scans s
  join profiles p on p.id = s.user_id
  left join bars b on b.id = s.bar_id
  where (uq = '' or lower(p.username) = uq or position(uq in lower(p.display_name)) > 0)
    and (bq = '' or position(bq in lower(coalesce(b.name, ''))) > 0)
    and (crew_id is null or exists (select 1 from group_members m where m.group_id = crew_id and m.user_id = s.user_id))
    and (from_at is null or s.created_at >= from_at)
    and (to_at is null or s.created_at < to_at)
    and (min_score is null or s.score >= min_score)
    and (max_score is null or s.score <= max_score)
    and (status_filter = 'any' or s.status = status_filter)
    and (not coalesce(adjusted, false) or s.score_adjusted_at is not null)
  order by s.created_at desc
  limit greatest(1, least(coalesce(max_rows, 48), 200)) offset greatest(0, coalesce(skip, 0));
end;
$$;

-- One scan with everything around it.
create function public.admin_scan_detail(actor uuid, scan_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  result jsonb;
begin
  perform require_staff(actor, 'view');
  select jsonb_build_object(
    'scan', to_jsonb(s),
    'user', jsonb_build_object('id', p.id, 'username', p.username, 'display_name', p.display_name,
                               'avatar_color', p.avatar_color),
    'bar', case when b.id is null then null else jsonb_build_object('id', b.id, 'name', b.name, 'address', b.address) end,
    'adjusted_by', (select ap.username from profiles ap where ap.id = s.score_adjusted_by),
    'crews', coalesce((select jsonb_agg(jsonb_build_object('id', g.id, 'name', g.name, 'emoji', g.emoji))
                       from group_members m join groups g on g.id = m.group_id where m.user_id = s.user_id), '[]'::jsonb),
    'reports', coalesce((select jsonb_agg(jsonb_build_object('reason', c.reason, 'note', c.note, 'status', c.status,
                                                             'created_at', c.created_at))
                         from content_reports c where c.kind = 'scan' and c.target_id = s.id), '[]'::jsonb)
  ) into result
  from scans s join profiles p on p.id = s.user_id left join bars b on b.id = s.bar_id
  where s.id = scan_id;
  if result is null then
    raise exception 'not_found' using errcode = 'P0002';
  end if;
  return result;
end;
$$;

do $$
declare
  f text;
begin
  foreach f in array array[
    'admin_moderate(uuid, text, uuid, text, text, text)', 'admin_suspend(uuid, uuid, int, text)',
    'admin_unban(uuid, uuid, text)', 'admin_override_score(uuid, uuid, int, text)',
    'admin_remove_scan(uuid, uuid, text)', 'admin_user_detail(uuid, uuid)', 'admin_moderation_queue(uuid)',
    'admin_crews(uuid, text, int, int)', 'admin_round_standings(uuid, uuid)', 'admin_crew_detail(uuid, uuid)',
    'admin_scans(uuid, text, text, uuid, timestamptz, timestamptz, int, int, text, boolean, int, int)',
    'admin_scan_detail(uuid, uuid)', 'tier_for_score(int)'
  ] loop
    execute format('revoke execute on function public.%s from public, anon, authenticated', f);
    execute format('grant execute on function public.%s to service_role', f);
  end loop;
end;
$$;
grant execute on function public.log_admin_action(uuid, text, text, text, text, text, jsonb, text) to service_role;
