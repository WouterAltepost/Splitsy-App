-- Phase 07: account deletion.
-- The delete-account edge function removes the user's photos and then the auth user; everything else follows
-- by cascade. Plans and competitions the user created would otherwise stay with `created_by = null`, and
-- nobody could edit or cancel them any more. So the ones that haven't happened yet go with the account:
--   competitions that are upcoming or active (ends_at > now)
--   plans that haven't started (starts_at > now)
-- Past ones stay as crew history.

create function public.profiles_before_delete()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  delete from competitions c where c.created_by = old.id and c.ends_at > now();
  delete from events e where e.created_by = old.id and e.starts_at > now();
  return old;
end;
$$;

-- Security definer, because the auth service (not the user) deletes the row when the account goes.
revoke execute on function public.profiles_before_delete() from public, anon, authenticated;

create trigger profiles_before_delete
  before delete on public.profiles
  for each row execute function public.profiles_before_delete();
