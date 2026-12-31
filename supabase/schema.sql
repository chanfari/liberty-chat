-- Liberty Chat: isolated Supabase schema
-- Safe to run in an existing Supabase project; all application tables use liberty_ prefix.
create extension if not exists pgcrypto;

create table if not exists public.liberty_profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  username text unique,
  display_name text not null default 'New member',
  avatar_url text,
  created_at timestamptz not null default now()
);

create table if not exists public.liberty_rooms (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  description text not null default '',
  category text not null default 'social',
  is_public boolean not null default true,
  owner_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now()
);

create table if not exists public.liberty_room_members (
  room_id uuid not null references public.liberty_rooms(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  role text not null default 'member' check (role in ('owner','moderator','member')),
  joined_at timestamptz not null default now(),
  primary key (room_id, user_id)
);

create table if not exists public.liberty_messages (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null references public.liberty_rooms(id) on delete cascade,
  sender_id uuid not null references auth.users(id) on delete cascade,
  body text not null check (char_length(body) between 1 and 4000),
  created_at timestamptz not null default now()
);

create index if not exists liberty_messages_room_created_idx
  on public.liberty_messages(room_id, created_at desc);
create index if not exists liberty_room_members_user_idx
  on public.liberty_room_members(user_id);

alter table public.liberty_profiles enable row level security;
alter table public.liberty_rooms enable row level security;
alter table public.liberty_room_members enable row level security;
alter table public.liberty_messages enable row level security;

drop policy if exists "liberty profiles readable" on public.liberty_profiles;
create policy "liberty profiles readable" on public.liberty_profiles
  for select to authenticated using (true);
drop policy if exists "liberty profile insert self" on public.liberty_profiles;
create policy "liberty profile insert self" on public.liberty_profiles
  for insert to authenticated with check (auth.uid() = id);
drop policy if exists "liberty profile update self" on public.liberty_profiles;
create policy "liberty profile update self" on public.liberty_profiles
  for update to authenticated using (auth.uid() = id) with check (auth.uid() = id);

drop policy if exists "liberty public rooms readable" on public.liberty_rooms;
create policy "liberty public rooms readable" on public.liberty_rooms
  for select to authenticated using (is_public or owner_id = auth.uid());
drop policy if exists "liberty create own rooms" on public.liberty_rooms;
create policy "liberty create own rooms" on public.liberty_rooms
  for insert to authenticated with check (owner_id = auth.uid());
drop policy if exists "liberty owner updates room" on public.liberty_rooms;
create policy "liberty owner updates room" on public.liberty_rooms
  for update to authenticated using (owner_id = auth.uid()) with check (owner_id = auth.uid());
drop policy if exists "liberty owner deletes room" on public.liberty_rooms;
create policy "liberty owner deletes room" on public.liberty_rooms
  for delete to authenticated using (owner_id = auth.uid());

drop policy if exists "liberty members read own rooms" on public.liberty_room_members;
create policy "liberty members read own rooms" on public.liberty_room_members
  for select to authenticated using (
    user_id = auth.uid() or exists (
      select 1 from public.liberty_rooms r
      where r.id = room_id and r.owner_id = auth.uid()
    )
  );
drop policy if exists "liberty join public room" on public.liberty_room_members;
create policy "liberty join public room" on public.liberty_room_members
  for insert to authenticated with check (
    user_id = auth.uid()
    and role = 'member'
    and exists (
      select 1 from public.liberty_rooms r where r.id = room_id and r.is_public = true
    )
  );
drop policy if exists "liberty leave own membership" on public.liberty_room_members;
create policy "liberty leave own membership" on public.liberty_room_members
  for delete to authenticated using (user_id = auth.uid());

drop policy if exists "liberty room messages readable to members" on public.liberty_messages;
create policy "liberty room messages readable to members" on public.liberty_messages
  for select to authenticated using (
    exists (
      select 1 from public.liberty_room_members m
      where m.room_id = liberty_messages.room_id and m.user_id = auth.uid()
    )
  );
drop policy if exists "liberty members send messages" on public.liberty_messages;
create policy "liberty members send messages" on public.liberty_messages
  for insert to authenticated with check (
    sender_id = auth.uid() and exists (
      select 1 from public.liberty_room_members m
      where m.room_id = liberty_messages.room_id and m.user_id = auth.uid()
    )
  );

-- Create a profile automatically after a new signup.
create or replace function public.liberty_handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.liberty_profiles (id, display_name)
  values (new.id, coalesce(new.raw_user_meta_data ->> 'display_name', 'New member'))
  on conflict (id) do nothing;
  return new;
end;
$$;

drop trigger if exists liberty_on_auth_user_created on auth.users;
create trigger liberty_on_auth_user_created
  after insert on auth.users
  for each row execute procedure public.liberty_handle_new_user();

-- Realtime: enable message changes for live chat (run only if not already present).
do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'liberty_messages'
  ) then
    alter publication supabase_realtime add table public.liberty_messages;
  end if;
end $$;

-- Add the room owner as its first member so owner permissions and message policies work.
create or replace function public.liberty_add_room_owner()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.liberty_room_members (room_id, user_id, role)
  values (new.id, new.owner_id, 'owner')
  on conflict (room_id, user_id) do nothing;
  return new;
end;
$$;

drop trigger if exists liberty_room_owner_membership on public.liberty_rooms;
create trigger liberty_room_owner_membership
  after insert on public.liberty_rooms
  for each row execute procedure public.liberty_add_room_owner();

-- Only the room owner can promote a participant to moderator.
-- The target is added to the room automatically if not already a member.
create or replace function public.liberty_add_room_moderator(
  p_room_id uuid,
  p_user_id uuid
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_owner_id uuid;
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;

  select r.owner_id into v_owner_id
  from public.liberty_rooms r
  where r.id = p_room_id;

  if v_owner_id is null then
    raise exception 'Room not found';
  end if;

  if v_owner_id <> auth.uid() then
    raise exception 'Only the room owner can appoint moderators';
  end if;

  if p_user_id is null or p_user_id = v_owner_id then
    raise exception 'Invalid moderator account';
  end if;

  insert into public.liberty_room_members (room_id, user_id, role)
  values (p_room_id, p_user_id, 'moderator')
  on conflict (room_id, user_id)
  do update set role = 'moderator';
end;
$$;

revoke all on function public.liberty_add_room_moderator(uuid, uuid) from public;
grant execute on function public.liberty_add_room_moderator(uuid, uuid) to authenticated;
