-- Phase 09: a plan you reported is hidden for you, like a reported split (the whole plan is the poster's text).
drop policy "events_select_member" on public.events;
create policy "events_select_member" on public.events
  for select to authenticated
  using (
    public.is_group_member(group_id)
    and not exists (
      select 1 from public.user_blocks b where b.blocker_id = (select auth.uid()) and b.blocked_id = events.created_by
    )
    and not exists (
      select 1 from public.content_hides h
      where h.user_id = (select auth.uid()) and h.kind = 'plan' and h.target_id = events.id
    )
  );
