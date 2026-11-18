-- Phase 10 follow-up (18 Nov 2026): founders can create, change and delete everything from the portal (Wouter).
--
-- One new permission, `manage`, for founders only. Every function below checks it, follows the same database rules
-- as the app (the word filter, one owner per crew, 20 members, no overlapping rounds, a plan can't start in the
-- past, the username format) and writes the audit log. The audit log itself stays append-only.
--
-- Users: create (the server creates the Auth user, then admin_create_profile), edit the profile, note an email
-- change, send a message, remove a strike, remove a follow or a block, delete a rating.
-- Crews: create, edit, new invite code, remove the photo, delete; add and remove members, make someone the owner.
-- Rounds: create, edit, end now, delete. Plans: edit, cancel, delete, remove an RSVP. Duels: delete.
-- Splits: add one by hand (photo uploaded by the server), change its bar, "at the bar" or time.

-- ---------------------------------------------------------------------------
-- The permission
-- ---------------------------------------------------------------------------

create or replace function public.staff_can(uid uuid, action text)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select action = any (array['view', 'moderate', 'ban', 'bar_tips', 'edit_bars', 'remove_scan', 'merge_bars',
                             'delete_bar', 'override_score', 'delete_account', 'spend_caps', 'team', 'manage'])
     and case staff_role(uid)
           when 'founder' then true
           when 'admin' then action = any (array['view', 'moderate', 'ban', 'bar_tips', 'edit_bars', 'remove_scan'])
           when 'manager' then action = 'view'
           else false
         end;
$$;

create function public.require_reason(reason text)
returns text
language plpgsql
immutable
as $$
begin
  if char_length(btrim(coalesce(reason, ''))) < 3 then
    raise exception 'reason_required' using errcode = 'P0001';
  end if;
  return left(btrim(reason), 1000);
end;
$$;

create function public.username_of(uid uuid)
returns text
language sql
stable
security definer
set search_path = public
as $$
  select p.username from profiles p where p.id = uid;
$$;
revoke execute on function public.username_of(uuid) from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- Users
-- ---------------------------------------------------------------------------

-- The profile for an Auth user the server just created. They accept the terms in the app on first sign-in.
-- Errors: invalid_username, invalid_display_name, invalid_avatar_color, username_taken, inappropriate_text.
create function public.admin_create_profile(actor uuid, user_id uuid, username text, display_name text,
                                            avatar_color text, reason text default null)
returns void
language plpgsql
security definer
set search_path = public
as $$
#variable_conflict use_variable
declare
  clean_username text := lower(btrim(coalesce(username, '')));
  clean_name text := btrim(coalesce(display_name, ''));
begin
  perform require_staff(actor, 'manage');
  if clean_username !~ '^[a-z0-9_]{3,20}$' then
    raise exception 'invalid_username' using errcode = 'P0001';
  end if;
  if char_length(clean_name) not between 1 and 40 then
    raise exception 'invalid_display_name' using errcode = 'P0001';
  end if;
  if avatar_color is null or avatar_color !~ '^#[0-9A-F]{6}$' then
    raise exception 'invalid_avatar_color' using errcode = 'P0001';
  end if;
  if exists (select 1 from profiles p where p.username = clean_username) then
    raise exception 'username_taken' using errcode = 'P0001';
  end if;
  insert into profiles (id, username, display_name, avatar_color) values (user_id, clean_username, clean_name, avatar_color);
  perform log_admin_action(actor, 'user.create', 'user', user_id::text, clean_username, reason, '{}'::jsonb);
end;
$$;

-- fields: any of username, display_name, avatar_color, clear_avatar (true). Returns the photo to delete.
create function public.admin_update_profile(actor uuid, target uuid, fields jsonb, reason text default null)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  old profiles;
  new_username text;
  new_name text;
  new_color text;
  objects jsonb := '[]'::jsonb;
  changes jsonb := '{}'::jsonb;
begin
  perform require_staff(actor, 'manage');
  select * into old from profiles p where p.id = target for update;
  if not found then
    raise exception 'not_found' using errcode = 'P0002';
  end if;
  new_username := coalesce(lower(btrim(fields ->> 'username')), old.username);
  new_name := coalesce(btrim(fields ->> 'display_name'), old.display_name);
  new_color := coalesce(upper(btrim(fields ->> 'avatar_color')), old.avatar_color);
  if new_username !~ '^[a-z0-9_]{3,20}$' then
    raise exception 'invalid_username' using errcode = 'P0001';
  end if;
  if char_length(new_name) not between 1 and 40 then
    raise exception 'invalid_display_name' using errcode = 'P0001';
  end if;
  if new_color !~ '^#[0-9A-F]{6}$' then
    raise exception 'invalid_avatar_color' using errcode = 'P0001';
  end if;
  if new_username <> old.username and exists (select 1 from profiles p where p.username = new_username) then
    raise exception 'username_taken' using errcode = 'P0001';
  end if;

  if new_username <> old.username then changes := changes || jsonb_build_object('username', jsonb_build_array(old.username, new_username)); end if;
  if new_name <> old.display_name then changes := changes || jsonb_build_object('display_name', jsonb_build_array(old.display_name, new_name)); end if;
  if new_color <> old.avatar_color then changes := changes || jsonb_build_object('avatar_color', jsonb_build_array(old.avatar_color, new_color)); end if;
  if coalesce((fields ->> 'clear_avatar')::boolean, false) and old.avatar_path is not null then
    objects := jsonb_build_array(jsonb_build_object('bucket', 'avatars', 'path', old.avatar_path));
    changes := changes || jsonb_build_object('photo', 'removed');
  end if;
  if changes = '{}'::jsonb then
    return jsonb_build_object('objects', '[]'::jsonb);
  end if;

  update profiles p
  set username = new_username, display_name = new_name, avatar_color = new_color,
      avatar_path = case when jsonb_array_length(objects) > 0 then null else p.avatar_path end
  where p.id = target;
  perform log_admin_action(actor, 'user.update', 'user', target::text, new_username, reason, changes);
  return jsonb_build_object('objects', objects);
end;
$$;

-- The server changed the sign-in email in Auth; this records it.
create function public.admin_note_email_change(actor uuid, target uuid, old_email text, new_email text, reason text default null)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  perform require_staff(actor, 'manage');
  perform log_admin_action(actor, 'user.email', 'user', target::text, username_of(target), reason,
                           jsonb_build_object('from', old_email, 'to', new_email));
end;
$$;

-- A message from the founders, shown once when the app opens (the same notice as a warning).
create function public.admin_send_notice(actor uuid, target uuid, message text, reason text default null)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  perform require_staff(actor, 'manage');
  if char_length(btrim(coalesce(message, ''))) not between 3 and 500 then
    raise exception 'invalid_message' using errcode = 'P0001';
  end if;
  if not exists (select 1 from profiles p where p.id = target) then
    raise exception 'not_found' using errcode = 'P0002';
  end if;
  insert into user_notices (user_id, kind, message) values (target, 'warning', btrim(message));
  perform log_admin_action(actor, 'user.notice', 'user', target::text, username_of(target), reason,
                           jsonb_build_object('message', btrim(message)));
end;
$$;

-- Removes one map tip (a strike, or a confirmed tip toward the Scout badges).
create function public.admin_delete_map_tip(actor uuid, tip_id uuid, reason text)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  t map_tips;
begin
  perform require_staff(actor, 'manage');
  perform require_reason(reason);
  delete from map_tips x where x.id = tip_id returning * into t;
  if t.id is null then
    raise exception 'not_found' using errcode = 'P0002';
  end if;
  perform log_admin_action(actor, 'user.tip_delete', 'user', t.user_id::text, username_of(t.user_id), reason,
                           jsonb_build_object('bar', t.bar_name, 'outcome', t.outcome, 'kind', t.kind));
end;
$$;

create function public.admin_remove_follow(actor uuid, follower uuid, followee uuid, reason text default null)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  perform require_staff(actor, 'manage');
  delete from follows f where f.follower_id = follower and f.followee_id = followee;
  if not found then
    raise exception 'not_found' using errcode = 'P0002';
  end if;
  perform log_admin_action(actor, 'follow.remove', 'user', follower::text, username_of(follower), reason,
                           jsonb_build_object('followee', username_of(followee)));
end;
$$;

create function public.admin_remove_block(actor uuid, blocker uuid, blocked uuid, reason text default null)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  perform require_staff(actor, 'manage');
  delete from user_blocks b where b.blocker_id = blocker and b.blocked_id = blocked;
  if not found then
    raise exception 'not_found' using errcode = 'P0002';
  end if;
  perform log_admin_action(actor, 'block.remove', 'user', blocker::text, username_of(blocker), reason,
                           jsonb_build_object('blocked', username_of(blocked)));
end;
$$;

create function public.admin_delete_rating(actor uuid, bar_id uuid, user_id uuid, reason text default null)
returns void
language plpgsql
security definer
set search_path = public
as $$
#variable_conflict use_variable
declare
  old_rating int;
begin
  perform require_staff(actor, 'manage');
  delete from bar_ratings r where r.bar_id = bar_id and r.user_id = user_id returning r.rating into old_rating;
  if old_rating is null then
    raise exception 'not_found' using errcode = 'P0002';
  end if;
  perform log_admin_action(actor, 'rating.delete', 'bar', bar_id::text, (select b.name from bars b where b.id = bar_id),
                           reason, jsonb_build_object('user', username_of(user_id), 'rating', old_rating));
end;
$$;

-- Everything around a person that a founder can change: follows both ways, blocks both ways, map tips, ratings.
create function public.admin_user_relations(actor uuid, target uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  perform require_staff(actor, 'view');
  return jsonb_build_object(
    'followers', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'username', p.username, 'status', f.status) order by f.created_at desc)
                           from follows f join profiles p on p.id = f.follower_id where f.followee_id = target), '[]'::jsonb),
    'following', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'username', p.username, 'status', f.status) order by f.created_at desc)
                           from follows f join profiles p on p.id = f.followee_id where f.follower_id = target), '[]'::jsonb),
    'blocks', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'username', p.username, 'created_at', b.created_at) order by b.created_at desc)
                        from user_blocks b join profiles p on p.id = b.blocked_id where b.blocker_id = target), '[]'::jsonb),
    'blocked_by', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'username', p.username, 'created_at', b.created_at) order by b.created_at desc)
                            from user_blocks b join profiles p on p.id = b.blocker_id where b.blocked_id = target), '[]'::jsonb),
    'tips', coalesce((select jsonb_agg(jsonb_build_object('id', t.id, 'kind', t.kind, 'bar_name', t.bar_name, 'outcome', t.outcome,
                                                          'decided_at', t.decided_at) order by t.decided_at desc)
                      from map_tips t where t.user_id = target), '[]'::jsonb),
    'ratings', coalesce((select jsonb_agg(jsonb_build_object('bar_id', b.id, 'bar_name', b.name, 'rating', r.rating,
                                                             'updated_at', r.updated_at) order by r.updated_at desc)
                         from bar_ratings r join bars b on b.id = r.bar_id where r.user_id = target), '[]'::jsonb)
  );
end;
$$;

-- ---------------------------------------------------------------------------
-- Crews and members
-- ---------------------------------------------------------------------------

-- A crew with its owner; its first round starts as the app's would (round_length week, two_weeks, month, ongoing).
create function public.admin_create_crew(actor uuid, name text, emoji text, owner_id uuid, prize_text text default null,
                                         round_length text default 'month', reason text default null)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
#variable_conflict use_variable
declare
  clean_name text := btrim(coalesce(name, ''));
  clean_emoji text := btrim(coalesce(emoji, ''));
  clean_prize text := nullif(btrim(coalesce(prize_text, '')), '');
  created uuid;
begin
  perform require_staff(actor, 'manage');
  if char_length(clean_name) not between 1 and 30 then raise exception 'invalid_group_name' using errcode = 'P0001'; end if;
  if char_length(clean_emoji) not between 1 and 16 then raise exception 'invalid_emoji' using errcode = 'P0001'; end if;
  if clean_prize is not null and char_length(clean_prize) > 140 then raise exception 'invalid_prize' using errcode = 'P0001'; end if;
  if round_length is null or round_length not in ('week', 'two_weeks', 'month', 'ongoing') then
    raise exception 'invalid_round_length' using errcode = 'P0001';
  end if;
  if not exists (select 1 from profiles p where p.id = owner_id) or is_suspended(owner_id) then
    raise exception 'not_found' using errcode = 'P0002';
  end if;
  insert into groups (name, emoji, invite_code, created_by, prize_text, round_length)
  values (clean_name, clean_emoji, generate_invite_code(), owner_id, clean_prize, round_length)
  returning id into created;
  insert into group_members (group_id, user_id, role) values (created, owner_id, 'owner');
  perform start_due_rounds(created);
  perform log_admin_action(actor, 'crew.create', 'crew', created::text, clean_name, reason,
                           jsonb_build_object('owner', username_of(owner_id), 'round_length', round_length));
  return created;
end;
$$;

-- fields: any of name, emoji, prize_text ('' clears), round_length (week, two_weeks, month, ongoing; applies to
-- rounds that start after this).
create function public.admin_update_crew(actor uuid, crew_id uuid, fields jsonb, reason text default null)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  old groups;
  new_row groups;
  changes jsonb := '{}'::jsonb;
  k text;
begin
  perform require_staff(actor, 'manage');
  select * into old from groups g where g.id = crew_id for update;
  if not found then
    raise exception 'not_found' using errcode = 'P0002';
  end if;
  new_row := old;
  if fields ? 'name' then new_row.name := btrim(coalesce(fields ->> 'name', '')); end if;
  if fields ? 'emoji' then new_row.emoji := btrim(coalesce(fields ->> 'emoji', '')); end if;
  if fields ? 'prize_text' then new_row.prize_text := nullif(btrim(coalesce(fields ->> 'prize_text', '')), ''); end if;
  if fields ? 'round_length' then new_row.round_length := fields ->> 'round_length'; end if;
  if char_length(new_row.name) not between 1 and 30 then raise exception 'invalid_group_name' using errcode = 'P0001'; end if;
  if char_length(new_row.emoji) not between 1 and 16 then raise exception 'invalid_emoji' using errcode = 'P0001'; end if;
  if char_length(coalesce(new_row.prize_text, '')) > 140 then raise exception 'invalid_prize' using errcode = 'P0001'; end if;
  if new_row.round_length not in ('week', 'two_weeks', 'month', 'custom', 'ongoing') then
    raise exception 'invalid_round_length' using errcode = 'P0001';
  end if;
  foreach k in array array['name', 'emoji', 'prize_text', 'round_length'] loop
    if to_jsonb(old) -> k is distinct from to_jsonb(new_row) -> k then
      changes := changes || jsonb_build_object(k, jsonb_build_array(to_jsonb(old) -> k, to_jsonb(new_row) -> k));
    end if;
  end loop;
  if changes = '{}'::jsonb then
    return;
  end if;
  update groups g set name = new_row.name, emoji = new_row.emoji, prize_text = new_row.prize_text,
                      round_length = new_row.round_length
  where g.id = crew_id;
  perform log_admin_action(actor, 'crew.update', 'crew', crew_id::text, new_row.name, reason, changes);
end;
$$;

create function public.admin_regenerate_invite(actor uuid, crew_id uuid, reason text default null)
returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  code text := generate_invite_code();
  label text;
begin
  perform require_staff(actor, 'manage');
  update groups g set invite_code = code where g.id = crew_id returning g.name into label;
  if label is null then
    raise exception 'not_found' using errcode = 'P0002';
  end if;
  perform log_admin_action(actor, 'crew.invite', 'crew', crew_id::text, label, reason, '{}'::jsonb);
  return code;
end;
$$;

create function public.admin_clear_crew_photo(actor uuid, crew_id uuid, reason text default null)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  old_path text;
  label text;
begin
  perform require_staff(actor, 'manage');
  select g.photo_path, g.name into old_path, label from groups g where g.id = crew_id for update;
  if label is null then
    raise exception 'not_found' using errcode = 'P0002';
  end if;
  update groups g set photo_path = null where g.id = crew_id;
  perform log_admin_action(actor, 'crew.photo_remove', 'crew', crew_id::text, label, reason, '{}'::jsonb);
  return jsonb_build_object('objects', case when old_path is null then '[]'::jsonb
                                            else jsonb_build_array(jsonb_build_object('bucket', 'crew-photos', 'path', old_path)) end);
end;
$$;

-- Deletes the crew with its members, rounds, plans and duels (splits stay with their owners).
create function public.admin_delete_crew(actor uuid, crew_id uuid, reason text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  g_row groups;
  members int;
begin
  perform require_staff(actor, 'manage');
  perform require_reason(reason);
  select * into g_row from groups g where g.id = crew_id for update;
  if not found then
    raise exception 'not_found' using errcode = 'P0002';
  end if;
  select count(*) into members from group_members m where m.group_id = crew_id;
  delete from groups g where g.id = crew_id;
  perform log_admin_action(actor, 'crew.delete', 'crew', crew_id::text, g_row.name, reason,
                           jsonb_build_object('members', members, 'invite_code', g_row.invite_code));
  return jsonb_build_object('objects', case when g_row.photo_path is null then '[]'::jsonb
                                            else jsonb_build_array(jsonb_build_object('bucket', 'crew-photos', 'path', g_row.photo_path)) end);
end;
$$;

-- Adds someone to a crew as a member. The same 20-member limit as joining. Errors: group_full, already_member,
-- not_found (unknown or suspended).
create function public.admin_add_member(actor uuid, crew_id uuid, user_id uuid, reason text default null)
returns void
language plpgsql
security definer
set search_path = public
as $$
#variable_conflict use_variable
declare
  label text;
begin
  perform require_staff(actor, 'manage');
  select g.name into label from groups g where g.id = crew_id for update;
  if label is null or not exists (select 1 from profiles p where p.id = user_id) or is_suspended(user_id) then
    raise exception 'not_found' using errcode = 'P0002';
  end if;
  if exists (select 1 from group_members m where m.group_id = crew_id and m.user_id = user_id) then
    raise exception 'already_member' using errcode = 'P0001';
  end if;
  if (select count(*) from group_members m where m.group_id = crew_id) >= 20 then
    raise exception 'group_full' using errcode = 'P0001';
  end if;
  insert into group_members (group_id, user_id, role) values (crew_id, user_id, 'member');
  perform log_admin_action(actor, 'crew.member_add', 'crew', crew_id::text, label, reason,
                           jsonb_build_object('user', username_of(user_id)));
end;
$$;

-- Removes someone from a crew. An owner's role passes to the longest-standing member; a crew left empty is deleted
-- (group_members_after_delete, as when someone leaves in the app).
create function public.admin_remove_member(actor uuid, crew_id uuid, user_id uuid, reason text default null)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
#variable_conflict use_variable
declare
  label text;
begin
  perform require_staff(actor, 'manage');
  select g.name into label from groups g where g.id = crew_id;
  delete from group_members m where m.group_id = crew_id and m.user_id = user_id;
  if not found then
    raise exception 'not_found' using errcode = 'P0002';
  end if;
  perform log_admin_action(actor, 'crew.member_remove', 'crew', crew_id::text, label, reason,
                           jsonb_build_object('user', username_of(user_id)));
  return exists (select 1 from groups g where g.id = crew_id);
end;
$$;

create function public.admin_set_crew_owner(actor uuid, crew_id uuid, user_id uuid, reason text default null)
returns void
language plpgsql
security definer
set search_path = public
as $$
#variable_conflict use_variable
declare
  label text;
  old_owner uuid;
begin
  perform require_staff(actor, 'manage');
  select g.name into label from groups g where g.id = crew_id for update;
  if label is null or not exists (select 1 from group_members m where m.group_id = crew_id and m.user_id = user_id) then
    raise exception 'not_found' using errcode = 'P0002';
  end if;
  select m.user_id into old_owner from group_members m where m.group_id = crew_id and m.role = 'owner';
  if old_owner = user_id then
    return;
  end if;
  update group_members m set role = 'member' where m.group_id = crew_id and m.role = 'owner';
  update group_members m set role = 'owner' where m.group_id = crew_id and m.user_id = user_id;
  perform log_admin_action(actor, 'crew.owner', 'crew', crew_id::text, label, reason,
                           jsonb_build_object('from', username_of(old_owner), 'to', username_of(user_id)));
end;
$$;

-- ---------------------------------------------------------------------------
-- Rounds
-- ---------------------------------------------------------------------------

-- Creates (round_id null) or changes a round. A new one is a custom round numbered after the last. Rounds of a crew
-- can't overlap. Errors: invalid_round, round_overlap, not_found, inappropriate_text.
create function public.admin_save_round(actor uuid, crew_id uuid, round_id uuid, title text, prize_text text,
                                        starts_at timestamptz, ends_at timestamptz, reason text default null)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
#variable_conflict use_variable
declare
  label text;
  clean_title text := btrim(coalesce(title, ''));
  clean_prize text := btrim(coalesce(prize_text, ''));
  saved uuid;
  old competitions;
begin
  perform require_staff(actor, 'manage');
  select g.name into label from groups g where g.id = crew_id;
  if label is null then
    raise exception 'not_found' using errcode = 'P0002';
  end if;
  if char_length(clean_title) not between 1 and 60 or char_length(clean_prize) not between 1 and 140
     or starts_at is null or ends_at is null or ends_at <= starts_at then
    raise exception 'invalid_round' using errcode = 'P0001';
  end if;
  begin
    if round_id is null then
      insert into competitions (group_id, title, prize_text, starts_at, ends_at, created_by, round_kind, round_number)
      values (crew_id, clean_title, clean_prize, starts_at, ends_at, actor, 'custom',
              coalesce((select max(c.round_number) from competitions c where c.group_id = crew_id), 0) + 1)
      returning id into saved;
    else
      select * into old from competitions c where c.id = round_id and c.group_id = crew_id for update;
      if old.id is null then
        raise exception 'not_found' using errcode = 'P0002';
      end if;
      update competitions c set title = clean_title, prize_text = clean_prize, starts_at = admin_save_round.starts_at,
                                ends_at = admin_save_round.ends_at
      where c.id = round_id
      returning id into saved;
    end if;
  exception when exclusion_violation then
    raise exception 'round_overlap' using errcode = 'P0001';
  end;
  perform log_admin_action(actor, case when round_id is null then 'round.create' else 'round.update' end, 'crew',
                           crew_id::text, label, reason,
                           jsonb_build_object('round', clean_title, 'starts_at', starts_at, 'ends_at', ends_at,
                                              'before', case when old.id is null then null
                                                             else jsonb_build_object('title', old.title, 'starts_at', old.starts_at, 'ends_at', old.ends_at) end));
  return saved;
end;
$$;

-- Ends a running round now (its leaderboard is final from here on).
create function public.admin_end_round(actor uuid, round_id uuid, reason text default null)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  c competitions;
begin
  perform require_staff(actor, 'manage');
  select * into c from competitions x where x.id = round_id for update;
  if c.id is null or not (c.starts_at <= now() and c.ends_at > now()) then
    raise exception 'not_found' using errcode = 'P0002';
  end if;
  update competitions x set ends_at = greatest(now(), x.starts_at + interval '1 second') where x.id = round_id;
  perform log_admin_action(actor, 'round.end', 'crew', c.group_id::text, (select g.name from groups g where g.id = c.group_id),
                           reason, jsonb_build_object('round', c.title, 'was_ending', c.ends_at));
end;
$$;

create function public.admin_delete_round(actor uuid, round_id uuid, reason text)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  c competitions;
begin
  perform require_staff(actor, 'manage');
  perform require_reason(reason);
  delete from competitions x where x.id = round_id returning * into c;
  if c.id is null then
    raise exception 'not_found' using errcode = 'P0002';
  end if;
  perform log_admin_action(actor, 'round.delete', 'crew', c.group_id::text, (select g.name from groups g where g.id = c.group_id),
                           reason, jsonb_build_object('round', c.title, 'starts_at', c.starts_at, 'ends_at', c.ends_at));
end;
$$;

-- ---------------------------------------------------------------------------
-- Plans, RSVPs and duels
-- ---------------------------------------------------------------------------

-- fields: any of title, note, location_text, bar_id ('' clears), starts_at, cancelled (true/false). A plan has a bar
-- or a place text, not both; it can't be moved into the past.
create function public.admin_update_plan(actor uuid, plan_id uuid, fields jsonb, reason text default null)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  old events;
  new_row events;
  changes jsonb := '{}'::jsonb;
  k text;
begin
  perform require_staff(actor, 'manage');
  select * into old from events e where e.id = plan_id for update;
  if not found then
    raise exception 'not_found' using errcode = 'P0002';
  end if;
  new_row := old;
  if fields ? 'title' then new_row.title := btrim(coalesce(fields ->> 'title', '')); end if;
  if fields ? 'note' then new_row.note := nullif(btrim(coalesce(fields ->> 'note', '')), ''); end if;
  if fields ? 'location_text' then new_row.location_text := nullif(btrim(coalesce(fields ->> 'location_text', '')), ''); end if;
  if fields ? 'bar_id' then new_row.bar_id := nullif(fields ->> 'bar_id', '')::uuid; end if;
  if fields ? 'starts_at' then new_row.starts_at := (fields ->> 'starts_at')::timestamptz; end if;
  if fields ? 'cancelled' then
    new_row.cancelled_at := case when (fields ->> 'cancelled')::boolean then coalesce(old.cancelled_at, now()) end;
  end if;
  if new_row.bar_id is not null then new_row.location_text := null; end if;
  if char_length(coalesce(new_row.title, '')) not between 1 and 60 or char_length(coalesce(new_row.note, '')) > 200
     or char_length(coalesce(new_row.location_text, '')) > 120 or new_row.starts_at is null
     or (new_row.bar_id is not null and not exists (select 1 from bars b where b.id = new_row.bar_id)) then
    raise exception 'invalid_plan' using errcode = 'P0001';
  end if;
  foreach k in array array['title', 'note', 'location_text', 'bar_id', 'starts_at', 'cancelled_at'] loop
    if to_jsonb(old) -> k is distinct from to_jsonb(new_row) -> k then
      changes := changes || jsonb_build_object(k, jsonb_build_array(to_jsonb(old) -> k, to_jsonb(new_row) -> k));
    end if;
  end loop;
  if changes = '{}'::jsonb then
    return;
  end if;
  update events e
  set title = new_row.title, note = new_row.note, location_text = new_row.location_text, bar_id = new_row.bar_id,
      starts_at = new_row.starts_at, cancelled_at = new_row.cancelled_at
  where e.id = plan_id;
  perform log_admin_action(actor, 'plan.update', 'crew', old.group_id::text, (select g.name from groups g where g.id = old.group_id),
                           reason, changes || jsonb_build_object('plan', new_row.title));
end;
$$;

create function public.admin_delete_plan(actor uuid, plan_id uuid, reason text)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  e events;
begin
  perform require_staff(actor, 'manage');
  perform require_reason(reason);
  delete from events x where x.id = plan_id returning * into e;
  if e.id is null then
    raise exception 'not_found' using errcode = 'P0002';
  end if;
  perform log_admin_action(actor, 'plan.delete', 'crew', e.group_id::text, (select g.name from groups g where g.id = e.group_id),
                           reason, jsonb_build_object('plan', e.title, 'starts_at', e.starts_at));
end;
$$;

create function public.admin_remove_rsvp(actor uuid, plan_id uuid, user_id uuid, reason text default null)
returns void
language plpgsql
security definer
set search_path = public
as $$
#variable_conflict use_variable
declare
  e events;
begin
  perform require_staff(actor, 'manage');
  select * into e from events x where x.id = plan_id;
  delete from event_rsvps r where r.event_id = plan_id and r.user_id = user_id;
  if not found then
    raise exception 'not_found' using errcode = 'P0002';
  end if;
  perform log_admin_action(actor, 'plan.rsvp_remove', 'crew', e.group_id::text, (select g.name from groups g where g.id = e.group_id),
                           reason, jsonb_build_object('plan', e.title, 'user', username_of(user_id)));
end;
$$;

create function public.admin_delete_duel(actor uuid, duel_id uuid, reason text default null)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  d duels;
begin
  perform require_staff(actor, 'manage');
  delete from duels x where x.id = duel_id returning * into d;
  if d.id is null then
    raise exception 'not_found' using errcode = 'P0002';
  end if;
  perform log_admin_action(actor, 'duel.delete', 'crew', d.group_id::text, (select g.name from groups g where g.id = d.group_id),
                           reason, jsonb_build_object('challenger', username_of(d.challenger_id), 'opponent', username_of(d.opponent_id),
                                                      'status', d.status));
end;
$$;

-- The crew page, now with each plan's RSVPs and the crew's settings.
create or replace function public.admin_crew_detail(actor uuid, crew_id uuid)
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
                         'bar_id', e.bar_id, 'bar_name', b.name, 'location_text', e.location_text, 'note', e.note,
                         'created_by', cp.username,
                         'going', (select count(*) from event_rsvps r where r.event_id = e.id and r.status = 'going'),
                         'declined', (select count(*) from event_rsvps r where r.event_id = e.id and r.status = 'declined'),
                         'rsvps', coalesce((select jsonb_agg(jsonb_build_object('user_id', rp.id, 'username', rp.username, 'status', r.status))
                                            from event_rsvps r join profiles rp on rp.id = r.user_id where r.event_id = e.id), '[]'::jsonb))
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

-- ---------------------------------------------------------------------------
-- Splits
-- ---------------------------------------------------------------------------

-- fields: any of bar_id ('' clears), at_bar (true/false), created_at (the night is worked out again in the split's
-- time zone; nights start at 06:00 as in score-scan).
create function public.admin_update_scan(actor uuid, scan_id uuid, fields jsonb, reason text)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  old scans;
  new_row scans;
  b bars;
  changes jsonb := '{}'::jsonb;
  k text;
begin
  perform require_staff(actor, 'manage');
  perform require_reason(reason);
  select * into old from scans s where s.id = scan_id for update;
  if not found then
    raise exception 'not_found' using errcode = 'P0002';
  end if;
  new_row := old;
  if fields ? 'bar_id' then
    new_row.bar_id := nullif(fields ->> 'bar_id', '')::uuid;
    if new_row.bar_id is null then
      new_row.distance_to_bar_m := null;
      new_row.at_bar := false;
    else
      select * into b from bars x where x.id = new_row.bar_id;
      if b.id is null then
        raise exception 'not_found' using errcode = 'P0002';
      end if;
      new_row.distance_to_bar_m := case when old.lat is not null then haversine_m(old.lat, old.lng, b.lat, b.lng) end;
    end if;
  end if;
  if fields ? 'at_bar' then new_row.at_bar := (fields ->> 'at_bar')::boolean and new_row.bar_id is not null; end if;
  if new_row.status <> 'scored' then new_row.at_bar := false; end if;
  if fields ? 'created_at' then
    new_row.created_at := (fields ->> 'created_at')::timestamptz;
    if new_row.created_at > now() + interval '5 minutes' then
      raise exception 'invalid_scan' using errcode = 'P0001';
    end if;
    new_row.night_key := ((new_row.created_at at time zone new_row.timezone) - interval '6 hours')::date;
  end if;
  foreach k in array array['bar_id', 'at_bar', 'created_at', 'night_key'] loop
    if to_jsonb(old) -> k is distinct from to_jsonb(new_row) -> k then
      changes := changes || jsonb_build_object(k, jsonb_build_array(to_jsonb(old) -> k, to_jsonb(new_row) -> k));
    end if;
  end loop;
  if changes = '{}'::jsonb then
    return;
  end if;
  update scans s
  set bar_id = new_row.bar_id, at_bar = new_row.at_bar, distance_to_bar_m = new_row.distance_to_bar_m,
      created_at = new_row.created_at, night_key = new_row.night_key
  where s.id = scan_id;
  perform log_admin_action(actor, 'scan.update', 'scan', scan_id::text, coalesce('@' || username_of(old.user_id), 'scan'),
                           reason, changes);
end;
$$;

-- A split added by hand, with a photo the server already uploaded to scans/<user>/<client_scan_id>.jpg. It counts
-- like any scored split (at a bar, if at_bar). Errors: invalid_scan, not_found, reason_required.
create function public.admin_create_scan(actor uuid, user_id uuid, client_scan_id uuid, bar_id uuid, score int,
                                         taken_at timestamptz, timezone text, at_bar boolean, reason text)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
#variable_conflict use_variable
declare
  created uuid;
  tz text := coalesce(nullif(btrim(timezone), ''), 'Europe/Amsterdam');
  at_time timestamptz := coalesce(taken_at, now());
begin
  perform require_staff(actor, 'manage');
  perform require_reason(reason);
  if not exists (select 1 from profiles p where p.id = user_id) or (bar_id is not null and not exists (select 1 from bars b where b.id = bar_id)) then
    raise exception 'not_found' using errcode = 'P0002';
  end if;
  if score is null or score not between 0 and 100 or at_time > now() + interval '5 minutes'
     or not exists (select 1 from pg_timezone_names z where z.name = tz) then
    raise exception 'invalid_scan' using errcode = 'P0001';
  end if;
  insert into scans (client_scan_id, user_id, bar_id, photo_path, timezone, night_key, status, score, mode, direction,
                     tier, at_bar, model, measurements, created_at)
  values (client_scan_id, user_id, bar_id, 'scans/' || user_id::text || '/' || client_scan_id::text || '.jpg', tz,
          ((at_time at time zone tz) - interval '6 hours')::date, 'scored', score, 'branded', 'on', tier_for_score(score),
          coalesce(at_bar, false) and bar_id is not null, 'manual (founder)',
          jsonb_build_object('manual', true, 'added_by', actor), at_time)
  returning id into created;
  perform log_admin_action(actor, 'scan.create', 'scan', created::text, coalesce('@' || username_of(user_id), 'scan'), reason,
                           jsonb_build_object('score', score, 'bar_id', bar_id, 'at_bar', at_bar, 'taken_at', at_time));
  return created;
end;
$$;

do $$
declare
  f text;
begin
  foreach f in array array[
    'admin_create_profile(uuid, uuid, text, text, text, text)', 'admin_update_profile(uuid, uuid, jsonb, text)',
    'admin_note_email_change(uuid, uuid, text, text, text)', 'admin_send_notice(uuid, uuid, text, text)',
    'admin_delete_map_tip(uuid, uuid, text)', 'admin_remove_follow(uuid, uuid, uuid, text)',
    'admin_remove_block(uuid, uuid, uuid, text)', 'admin_delete_rating(uuid, uuid, uuid, text)',
    'admin_user_relations(uuid, uuid)',
    'admin_create_crew(uuid, text, text, uuid, text, text, text)', 'admin_update_crew(uuid, uuid, jsonb, text)',
    'admin_regenerate_invite(uuid, uuid, text)', 'admin_clear_crew_photo(uuid, uuid, text)',
    'admin_delete_crew(uuid, uuid, text)', 'admin_add_member(uuid, uuid, uuid, text)',
    'admin_remove_member(uuid, uuid, uuid, text)', 'admin_set_crew_owner(uuid, uuid, uuid, text)',
    'admin_save_round(uuid, uuid, uuid, text, text, timestamptz, timestamptz, text)', 'admin_end_round(uuid, uuid, text)',
    'admin_delete_round(uuid, uuid, text)', 'admin_update_plan(uuid, uuid, jsonb, text)',
    'admin_delete_plan(uuid, uuid, text)', 'admin_remove_rsvp(uuid, uuid, uuid, text)', 'admin_delete_duel(uuid, uuid, text)',
    'admin_update_scan(uuid, uuid, jsonb, text)',
    'admin_create_scan(uuid, uuid, uuid, uuid, int, timestamptz, text, boolean, text)'
  ] loop
    execute format('revoke execute on function public.%s from public, anon, authenticated', f);
    execute format('grant execute on function public.%s to service_role', f);
  end loop;
end;
$$;
