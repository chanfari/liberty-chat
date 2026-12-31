-- Liberty Chat feature upgrade: room media, storage, and VIP tiers
-- Run once in Supabase SQL Editor after complete-setup.sql.
alter table public.liberty_rooms
  add column if not exists cover_url text,
  add column if not exists background_url text,
  add column if not exists music_url text,
  add column if not exists music_title text;
insert into storage.buckets (id,name,public,file_size_limit,allowed_mime_types)
values ('liberty-room-assets','liberty-room-assets',true,26214400,
 array['image/jpeg','image/png','image/webp','audio/mpeg','audio/mp4','audio/aac','audio/ogg','audio/wav','audio/webm'])
on conflict (id) do update set public=excluded.public,file_size_limit=excluded.file_size_limit,allowed_mime_types=excluded.allowed_mime_types;
drop policy if exists "Liberty room assets public read" on storage.objects;
create policy "Liberty room assets public read" on storage.objects for select using (bucket_id='liberty-room-assets');
drop policy if exists "Liberty users upload room assets" on storage.objects;
create policy "Liberty users upload room assets" on storage.objects for insert to authenticated
with check (bucket_id='liberty-room-assets' and (storage.foldername(name))[1]=auth.uid()::text);
drop policy if exists "Liberty users update own room assets" on storage.objects;
create policy "Liberty users update own room assets" on storage.objects for update to authenticated
using (bucket_id='liberty-room-assets' and (storage.foldername(name))[1]=auth.uid()::text)
with check (bucket_id='liberty-room-assets' and (storage.foldername(name))[1]=auth.uid()::text);
drop policy if exists "Liberty users delete own room assets" on storage.objects;
create policy "Liberty users delete own room assets" on storage.objects for delete to authenticated
using (bucket_id='liberty-room-assets' and (storage.foldername(name))[1]=auth.uid()::text);
create table if not exists public.liberty_user_vip (
 user_id uuid primary key references auth.users(id) on delete cascade,
 level integer not null default 0 check (level between 0 and 10),
 updated_at timestamptz not null default now()
);
alter table public.liberty_user_vip enable row level security;
drop policy if exists "Liberty VIP levels readable" on public.liberty_user_vip;
create policy "Liberty VIP levels readable" on public.liberty_user_vip for select to authenticated using (true);
revoke all on public.liberty_user_vip from anon,authenticated;
grant select on public.liberty_user_vip to authenticated;
-- VIP assignment is administrator-only through Supabase dashboard.
-- insert into public.liberty_user_vip(user_id,level) values ('USER-UUID-HERE',1)
-- on conflict(user_id) do update set level=excluded.level,updated_at=now();
