-- Helper functions used by RLS policies, storage policies and RPCs.

-- True if users a and b are both members of at least one common group.
create function public.shares_group(a uuid, b uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
    from group_members m1
    join group_members m2 on m2.group_id = m1.group_id
    where m1.user_id = a and m2.user_id = b
  );
$$;

-- True if the caller is a member of the group. Security definer so that the
-- group_members policies can use it without recursing into themselves.
create function public.is_group_member(group_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from group_members m
    where m.group_id = is_group_member.group_id and m.user_id = auth.uid()
  );
$$;

create function public.is_group_owner(group_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from group_members m
    where m.group_id = is_group_owner.group_id and m.user_id = auth.uid() and m.role = 'owner'
  );
$$;

-- True if the caller is a member of the event's group.
create function public.is_event_member(event_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
    from events e
    join group_members m on m.group_id = e.group_id
    where e.id = is_event_member.event_id and m.user_id = auth.uid()
  );
$$;

-- Casts text to uuid, or returns null if it isn't one. Used by storage policies,
-- where the first path segment comes from the client.
create function public.uuid_or_null(value text)
returns uuid
language sql
immutable
set search_path = public
as $$
  select case
    when value ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then value::uuid
  end;
$$;

-- Great-circle distance in metres (haversine, mean Earth radius).
create function public.haversine_m(lat1 double precision, lng1 double precision,
                                   lat2 double precision, lng2 double precision)
returns double precision
language sql
immutable
set search_path = public
as $$
  select 2 * 6371008.8 * asin(least(1, sqrt(
    power(sin(radians(lat2 - lat1) / 2), 2)
    + cos(radians(lat1)) * cos(radians(lat2)) * power(sin(radians(lng2 - lng1) / 2), 2)
  )));
$$;

-- Returns the caller's id, or raises when there is no session.
create function public.require_uid()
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
  return uid;
end;
$$;

-- Returns the caller's id, or raises when there is no session or no profile yet.
create function public.require_profile()
returns uuid
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  uid uuid := require_uid();
begin
  if not exists (select 1 from profiles p where p.id = uid) then
    raise exception 'profile_required' using errcode = 'P0001';
  end if;
  return uid;
end;
$$;

-- A fresh, unused invite code: 6 characters from an alphabet without
-- look-alikes (no I, L, O, 0, 1).
create function public.generate_invite_code()
returns text
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  alphabet constant text := 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
  bytes bytea;
  code text;
begin
  loop
    bytes := extensions.gen_random_bytes(6);
    code := '';
    for i in 0..5 loop
      code := code || substr(alphabet, (get_byte(bytes, i) % length(alphabet)) + 1, 1);
    end loop;
    exit when not exists (select 1 from groups g where g.invite_code = code);
  end loop;
  return code;
end;
$$;
