-- Realtime change feeds. RLS applies, so clients only receive rows they can select.
alter publication supabase_realtime
  add table public.scans, public.events, public.event_rsvps, public.group_members;
