-- Private bucket for scan photos. Object keys are "<user_id>/<client_scan_id>.jpg".
-- Clients may upload only into their own folder and read their own photos or
-- those of crew mates (via signed URLs). No client updates or deletes; the
-- delete-account function removes a user's folder with the service role.

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('scans', 'scans', false, 5242880, array['image/jpeg'])
on conflict (id) do update
set public = excluded.public,
    file_size_limit = excluded.file_size_limit,
    allowed_mime_types = excluded.allowed_mime_types;

create policy "scans_bucket_insert_own_folder" on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'scans'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );

create policy "scans_bucket_select_own_or_crew" on storage.objects
  for select to authenticated
  using (
    bucket_id = 'scans'
    and (
      (storage.foldername(name))[1] = (select auth.uid())::text
      or public.shares_group((select auth.uid()), public.uuid_or_null((storage.foldername(name))[1]))
    )
  );
