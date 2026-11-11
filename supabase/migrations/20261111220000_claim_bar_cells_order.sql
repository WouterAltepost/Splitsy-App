-- Phase 08 fix: claim cells with the fewest tries first. Before, queued cells always went first, so a
-- cell left in "importing" by a run that died waited behind cells that kept failing and retrying.
-- Now: new cells (0 tries) first, so the person looking at the map waits least; then the rest by tries.
create or replace function public.claim_bar_cells(n int)
returns setof public.bar_cells
language sql
security definer
set search_path = public
as $$
  update bar_cells c
  set status = 'importing', claimed_at = now(), attempts = c.attempts + 1
  where c.id in (
    select id from bar_cells
    where (status in ('queued', 'failed') and next_attempt_at <= now())
       or (status = 'importing' and claimed_at < now() - interval '5 minutes')
    order by attempts, created_at, id
    limit greatest(least(n, 10), 0)
    for update skip locked
  )
  returning c.*;
$$;

revoke execute on function public.claim_bar_cells(int) from public, anon, authenticated;
grant execute on function public.claim_bar_cells(int) to service_role;
