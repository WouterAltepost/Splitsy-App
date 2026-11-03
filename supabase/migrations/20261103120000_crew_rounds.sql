-- Feedback round 1 (2026-11-03): a crew *is* the competition. Nobody starts a competition any more; every
-- crew always has one live leaderboard, played in back-to-back rounds. When a round ends its winner is
-- crowned and the next round starts right where it left off. Reference: docs/API.md, docs/SPEC.md 4.5.
--
-- - groups get two settings, changed only by the owner: an optional prize and the round length
--   (1 week, 2 weeks or 1 month; a new length applies from the next round, a new prize also to the running one).
-- - competitions rows are the rounds, numbered per crew. Members can't insert, edit or delete them.
-- - Rounds are started on demand, without a scheduled job: ensure_current_round / ensure_my_rounds start any
--   round that is due. Periods in which no member made a counted scan are skipped, so a quiet crew doesn't
--   collect empty rounds.
-- - The nights a member needs to qualify scale with the round, so a short round never asks anyone to go out
--   more often: week 3 best nights / at least 1, two weeks 4 / 2, month 5 / 3.

-- ---------------------------------------------------------------------------
-- Schema
-- ---------------------------------------------------------------------------

alter table public.groups
  add column prize_text text check (prize_text is null or char_length(btrim(prize_text)) between 1 and 140),
  add column round_length text not null default 'month' check (round_length in ('week', 'two_weeks', 'month'));

alter table public.competitions
  alter column prize_text drop not null,
  add column round_number int check (round_number >= 1);

update public.competitions c
set round_number = n.number
from (
  select id, row_number() over (partition by group_id order by starts_at, created_at) as number
  from public.competitions
) n
where n.id = c.id;

alter table public.competitions alter column round_number set not null;
create unique index competitions_group_round_idx on public.competitions (group_id, round_number);

-- Rows inserted without a number get the next one of their crew.
create function public.competitions_number_round()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if new.round_number is null then
    select coalesce(max(c.round_number), 0) + 1 into new.round_number
    from competitions c where c.group_id = new.group_id;
  end if;
  return new;
end;
$$;

create trigger competitions_number_round
  before insert on public.competitions
  for each row execute function public.competitions_number_round();

-- ---------------------------------------------------------------------------
-- Rules per round length
-- ---------------------------------------------------------------------------

create function public.round_interval(round_length text)
returns interval
language sql
immutable
as $$
  select case round_length
    when 'week' then interval '7 days'
    when 'two_weeks' then interval '14 days'
    else interval '1 month'
  end;
$$;

create function public.round_top_n(round_length text)
returns int
language sql
immutable
as $$
  select case round_length when 'week' then 3 when 'two_weeks' then 4 else 5 end;
$$;

create function public.round_min_nights(round_length text)
returns int
language sql
immutable
as $$
  select case round_length when 'week' then 1 when 'two_weeks' then 2 else 3 end;
$$;

-- ---------------------------------------------------------------------------
-- Starting rounds
-- ---------------------------------------------------------------------------

-- Internal: starts every round of `for_group` that is due and returns the running (or, for old data, upcoming)
-- one. No auth checks; only the RPCs below and create_group call it.
create function public.start_due_rounds(for_group uuid)
returns public.competitions
language plpgsql
security definer
set search_path = public
as $$
declare
  crew groups;
  latest competitions;
  period_start timestamptz;
  period_end timestamptz;
  steps int := 0;
  created competitions;
begin
  -- Serializes round starts per crew.
  select * into crew from groups g where g.id = for_group for update;
  if not found then
    return null;
  end if;

  select * into latest from competitions c where c.group_id = for_group order by c.ends_at desc limit 1;
  if found and latest.ends_at > now() then
    return latest;
  end if;

  if latest.id is null then
    period_start := now();
  else
    -- Walk forward from the last round, one period at a time. Keep a period that has counted scans of
    -- current members (so nobody's splits get lost), skip one that doesn't.
    period_start := latest.ends_at;
    loop
      period_end := period_start + round_interval(crew.round_length);
      exit when period_end > now();
      if exists (
        select 1
        from scans s
        join group_members m on m.user_id = s.user_id and m.group_id = for_group
        where s.status = 'scored' and s.at_bar
          and s.created_at >= period_start and s.created_at < period_end
      ) then
        insert into competitions (group_id, title, prize_text, starts_at, ends_at, top_n, min_nights)
        values (for_group, 'Round', crew.prize_text, period_start, period_end,
                round_top_n(crew.round_length), round_min_nights(crew.round_length));
      end if;
      period_start := period_end;
      steps := steps + 1;
      -- A crew that has been quiet for years: just start fresh.
      if steps >= 200 then
        period_start := now();
        exit;
      end if;
    end loop;
  end if;

  insert into competitions (group_id, title, prize_text, starts_at, ends_at, top_n, min_nights)
  values (for_group, 'Round', crew.prize_text, period_start, period_start + round_interval(crew.round_length),
          round_top_n(crew.round_length), round_min_nights(crew.round_length))
  returning * into created;
  return created;
end;
$$;

revoke execute on function public.start_due_rounds(uuid) from public, anon, authenticated;

-- Titles follow the number, so "Round 3" is always right even for rows numbered by the trigger.
create function public.competitions_round_title()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if new.title = 'Round' then
    new.title := 'Round ' || new.round_number;
  end if;
  return new;
end;
$$;

-- Runs after competitions_number_round (triggers fire in name order).
create trigger competitions_round_title
  before insert on public.competitions
  for each row execute function public.competitions_round_title();

-- The crew's running round, started first if one was due. Any member.
create function public.ensure_current_round(for_group uuid)
returns public.competitions
language plpgsql
security definer
set search_path = public
as $$
begin
  perform require_uid();
  if not is_group_member(for_group) then
    raise exception 'not_a_member' using errcode = '42501';
  end if;
  return start_due_rounds(for_group);
end;
$$;

-- Starts every due round in all of the caller's crews, for the crew list.
create function public.ensure_my_rounds()
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  uid uuid := require_uid();
  crew_id uuid;
begin
  for crew_id in select m.group_id from group_members m where m.user_id = uid order by m.group_id loop
    perform start_due_rounds(crew_id);
  end loop;
end;
$$;

revoke execute on function public.ensure_current_round(uuid) from public, anon;
grant execute on function public.ensure_current_round(uuid) to authenticated;
revoke execute on function public.ensure_my_rounds() from public, anon;
grant execute on function public.ensure_my_rounds() to authenticated;

-- ---------------------------------------------------------------------------
-- Crew settings
-- ---------------------------------------------------------------------------

-- Owner only. An empty prize clears it. The prize also changes on the running round; the length applies
-- from the next round.
create function public.update_crew_settings(for_group uuid, prize_text text, round_length text)
returns public.groups
language plpgsql
security definer
set search_path = public
as $$
declare
  clean_prize text := nullif(btrim(update_crew_settings.prize_text), '');
  updated groups;
begin
  perform require_profile();
  if not is_group_member(for_group) then
    raise exception 'not_a_member' using errcode = '42501';
  end if;
  if not is_group_owner(for_group) then
    raise exception 'not_group_owner' using errcode = '42501';
  end if;
  if clean_prize is not null and char_length(clean_prize) > 140 then
    raise exception 'invalid_prize' using errcode = 'P0001';
  end if;
  if update_crew_settings.round_length is null
     or update_crew_settings.round_length not in ('week', 'two_weeks', 'month') then
    raise exception 'invalid_round_length' using errcode = 'P0001';
  end if;

  update groups g
  set prize_text = clean_prize, round_length = update_crew_settings.round_length
  where g.id = for_group
  returning * into updated;

  update competitions c set prize_text = clean_prize
  where c.group_id = for_group and c.ends_at > now();

  return updated;
end;
$$;

revoke execute on function public.update_crew_settings(uuid, text, text) from public, anon;
grant execute on function public.update_crew_settings(uuid, text, text) to authenticated;

-- ---------------------------------------------------------------------------
-- Creating a crew starts its first round
-- ---------------------------------------------------------------------------

drop function public.create_group(text, text);

create function public.create_group(name text, emoji text, prize_text text default null, round_length text default 'month')
returns public.groups
language plpgsql
security definer
set search_path = public
as $$
declare
  uid uuid := require_profile();
  clean_name text := btrim(create_group.name);
  clean_emoji text := btrim(create_group.emoji);
  clean_prize text := nullif(btrim(create_group.prize_text), '');
  created groups;
begin
  if clean_name is null or char_length(clean_name) not between 1 and 30 then
    raise exception 'invalid_group_name' using errcode = 'P0001';
  end if;
  if clean_emoji is null or char_length(clean_emoji) not between 1 and 16 then
    raise exception 'invalid_emoji' using errcode = 'P0001';
  end if;
  if clean_prize is not null and char_length(clean_prize) > 140 then
    raise exception 'invalid_prize' using errcode = 'P0001';
  end if;
  if create_group.round_length is null or create_group.round_length not in ('week', 'two_weeks', 'month') then
    raise exception 'invalid_round_length' using errcode = 'P0001';
  end if;

  insert into groups (name, emoji, invite_code, created_by, prize_text, round_length)
  values (clean_name, clean_emoji, generate_invite_code(), uid, clean_prize, create_group.round_length)
  returning * into created;

  insert into group_members (group_id, user_id, role)
  values (created.id, uid, 'owner');

  perform start_due_rounds(created.id);
  return created;
end;
$$;

revoke execute on function public.create_group(text, text, text, text) from public, anon;
grant execute on function public.create_group(text, text, text, text) to authenticated;

-- ---------------------------------------------------------------------------
-- No more hand-made competitions
-- ---------------------------------------------------------------------------

drop function public.create_competition(uuid, text, text, timestamptz, timestamptz, int, int);
drop policy "competitions_update_creator_before_start" on public.competitions;
drop policy "competitions_delete_creator" on public.competitions;
revoke insert, update, delete on public.competitions from authenticated;

-- Rounds belong to the crew now, so deleting an account no longer takes the running round with it.
create or replace function public.profiles_before_delete()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  delete from events e where e.created_by = old.id and e.starts_at > now();
  return old;
end;
$$;

-- ---------------------------------------------------------------------------
-- Past rounds carry their number
-- ---------------------------------------------------------------------------

drop function public.group_past_competitions(uuid);

create function public.group_past_competitions(for_group uuid)
returns table (
  id            uuid,
  group_id      uuid,
  title         text,
  prize_text    text,
  starts_at     timestamptz,
  ends_at       timestamptz,
  top_n         int,
  min_nights    int,
  created_by    uuid,
  created_at    timestamptz,
  round_number  int,
  winners       jsonb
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
         c.top_n, c.min_nights, c.created_by, c.created_at, c.round_number,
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

-- ---------------------------------------------------------------------------
-- Every existing crew gets a running round
-- ---------------------------------------------------------------------------

do $$
declare
  crew_id uuid;
begin
  for crew_id in select g.id from public.groups g order by g.id loop
    perform public.start_due_rounds(crew_id);
  end loop;
end;
$$;
