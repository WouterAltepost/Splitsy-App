-- Phase 05: ended competitions of a group with their winners, in one call, for
-- the "Past competitions" list. Reference: docs/API.md.
--
-- Winners are the rank-1 rows of competition_standings (ties give several), so
-- the same rules apply: only current members are ranked, and a winner needs a
-- counted night. The parameter is `for_group` because `group_id` is an output column.

create function public.group_past_competitions(for_group uuid)
returns table (
  id          uuid,
  group_id    uuid,
  title       text,
  prize_text  text,
  starts_at   timestamptz,
  ends_at     timestamptz,
  top_n       int,
  min_nights  int,
  created_by  uuid,
  created_at  timestamptz,
  winners     jsonb
)
language plpgsql
stable
security definer
set search_path = public
as $$
#variable_conflict use_column
begin
  perform require_uid();
  if not is_group_member(for_group) then
    raise exception 'not_a_member' using errcode = '42501';
  end if;

  return query
  select c.id, c.group_id, c.title, c.prize_text, c.starts_at, c.ends_at,
         c.top_n, c.min_nights, c.created_by, c.created_at,
         coalesce((
           select jsonb_agg(jsonb_build_object(
                    'user_id', s.user_id,
                    'username', s.username,
                    'display_name', s.display_name,
                    'avatar_color', s.avatar_color,
                    'average', s.average,
                    'qualified', s.qualified
                  ) order by s.display_name, s.user_id)
           from competition_standings(c.id) s
           where s.rank = 1 and s.average is not null
         ), '[]'::jsonb)
  from competitions c
  where c.group_id = for_group
    and c.ends_at <= now()
  order by c.ends_at desc
  limit 20;
end;
$$;

revoke execute on function public.group_past_competitions(uuid) from public, anon;
grant execute on function public.group_past_competitions(uuid) to authenticated;
