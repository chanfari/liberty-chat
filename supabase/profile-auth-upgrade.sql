-- Liberty Chat profile and avatar storage upgrade
alter table public.liberty_profiles
  add column if not exists age integer check (age is null or age between 13 and 120);

-- Public avatar bucket; uploads are restricted to a folder named with the user's auth UUID.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('avatars', 'avatars', true, 5242880, array['image/jpeg','image/png','image/webp'])
on conflict (id) do update set public = true, file_size_limit = 5242880,
  allowed_mime_types = array['image/jpeg','image/png','image/webp'];

drop policy if exists "Liberty avatar public read" on storage.objects;
create policy "Liberty avatar public read" on storage.objects
for select to public using (bucket_id = 'avatars');

drop policy if exists "Liberty avatar upload own folder" on storage.objects;
create policy "Liberty avatar upload own folder" on storage.objects
for insert to authenticated with check (
  bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text
);

drop policy if exists "Liberty avatar update own folder" on storage.objects;
create policy "Liberty avatar update own folder" on storage.objects
for update to authenticated using (
  bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text
) with check (
  bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text
);
