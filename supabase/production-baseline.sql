-- Liberty Chat production baseline migration
-- Safe to run repeatedly in Supabase SQL Editor.

alter table public.liberty_profiles
  add column if not exists age integer;

do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conname = 'liberty_profiles_age_range'
      and conrelid = 'public.liberty_profiles'::regclass
  ) then
    alter table public.liberty_profiles
      add constraint liberty_profiles_age_range
      check (age is null or age between 13 and 120);
  end if;
end $$;

-- Avatar storage bucket used by the profile editor.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('avatars', 'avatars', true, 5242880, array['image/jpeg','image/png','image/webp'])
on conflict (id) do update set
  public = excluded.public,
  file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "Liberty avatars public read" on storage.objects;
create policy "Liberty avatars public read"
on storage.objects for select
using (bucket_id = 'avatars');

drop policy if exists "Liberty users upload own avatar" on storage.objects;
create policy "Liberty users upload own avatar"
on storage.objects for insert to authenticated
with check (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text);

drop policy if exists "Liberty users update own avatar" on storage.objects;
create policy "Liberty users update own avatar"
on storage.objects for update to authenticated
using (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text)
with check (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text);

drop policy if exists "Liberty users delete own avatar" on storage.objects;
create policy "Liberty users delete own avatar"
on storage.objects for delete to authenticated
using (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text);
