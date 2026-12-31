-- Liberty Chat Admin Console database upgrade
-- Run once in Supabase SQL Editor after complete-setup.sql and features-upgrade.sql.
create table if not exists public.liberty_admins (
  user_id uuid primary key references auth.users(id) on delete cascade,
  role text not null default 'admin' check (role in ('owner','admin')),
  created_at timestamptz not null default now()
);
create table if not exists public.liberty_user_bans (
  user_id uuid primary key references auth.users(id) on delete cascade,
  reason text not null default '',
  banned_by uuid references auth.users(id),
  created_at timestamptz not null default now()
);
create table if not exists public.liberty_room_bans (
  room_id uuid primary key references public.liberty_rooms(id) on delete cascade,
  reason text not null default '',
  banned_by uuid references auth.users(id),
  created_at timestamptz not null default now()
);
create table if not exists public.liberty_announcements (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  body text not null,
  created_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  active boolean not null default true
);
alter table public.liberty_admins enable row level security;
alter table public.liberty_user_bans enable row level security;
alter table public.liberty_room_bans enable row level security;
alter table public.liberty_announcements enable row level security;
revoke all on public.liberty_admins,public.liberty_user_bans,public.liberty_room_bans,public.liberty_announcements from anon,authenticated;

create or replace function public.liberty_is_admin()
returns boolean language sql stable security definer set search_path=''
as 'select exists(select 1 from public.liberty_admins a where a.user_id=auth.uid())';
revoke all on function public.liberty_is_admin() from public;
grant execute on function public.liberty_is_admin() to authenticated;

create or replace function public.liberty_admin_overview()
returns jsonb language plpgsql stable security definer set search_path=''
as $$
declare result jsonb;
begin
 if not public.liberty_is_admin() then raise exception 'Admin access required'; end if;
 select jsonb_build_object(
  'users',(select count(*) from auth.users),
  'rooms',(select count(*) from public.liberty_rooms),
  'messages',(select count(*) from public.liberty_messages),
  'banned_users',(select count(*) from public.liberty_user_bans),
  'banned_rooms',(select count(*) from public.liberty_room_bans),
  'admins',(select count(*) from public.liberty_admins)
 ) into result;
 return result;
end $$;

create or replace function public.liberty_admin_list_users(p_search text default '')
returns table(user_id uuid,email text,display_name text,age integer,created_at timestamptz,vip_level integer,is_banned boolean,ban_reason text)
language plpgsql stable security definer set search_path=''
as $$
begin
 if not public.liberty_is_admin() then raise exception 'Admin access required'; end if;
 return query
 select u.id,u.email,coalesce(p.display_name,u.raw_user_meta_data->>'display_name','Member'),
        p.age,u.created_at,coalesce(v.level,0),(b.user_id is not null),coalesce(b.reason,'')
 from auth.users u
 left join public.liberty_profiles p on p.id=u.id
 left join public.liberty_user_vip v on v.user_id=u.id
 left join public.liberty_user_bans b on b.user_id=u.id
 where coalesce(p_search,'')='' or u.email ilike '%'||p_search||'%' or
       coalesce(p.display_name,'') ilike '%'||p_search||'%' or u.id::text ilike '%'||p_search||'%'
 order by u.created_at desc limit 500;
end $$;

create or replace function public.liberty_admin_list_rooms(p_search text default '')
returns table(room_id uuid,name text,description text,owner_id uuid,owner_email text,created_at timestamptz,is_public boolean,is_banned boolean,ban_reason text,member_count bigint)
language plpgsql stable security definer set search_path=''
as $$
begin
 if not public.liberty_is_admin() then raise exception 'Admin access required'; end if;
 return query
 select r.id,r.name,r.description,r.owner_id,u.email,r.created_at,r.is_public,
        (b.room_id is not null),coalesce(b.reason,''),(select count(*) from public.liberty_room_members m where m.room_id=r.id)
 from public.liberty_rooms r
 left join auth.users u on u.id=r.owner_id
 left join public.liberty_room_bans b on b.room_id=r.id
 where coalesce(p_search,'')='' or r.name ilike '%'||p_search||'%' or r.id::text ilike '%'||p_search||'%'
 order by r.created_at desc limit 500;
end $$;

create or replace function public.liberty_admin_set_user_ban(p_user_id uuid,p_banned boolean,p_reason text default '')
returns void language plpgsql security definer set search_path=''
as $$
begin
 if not public.liberty_is_admin() then raise exception 'Admin access required'; end if;
 if p_user_id=auth.uid() then raise exception 'You cannot ban your own account'; end if;
 if p_banned then
  insert into public.liberty_user_bans(user_id,reason,banned_by)
  values(p_user_id,left(coalesce(p_reason,''),500),auth.uid())
  on conflict(user_id) do update set reason=excluded.reason,banned_by=excluded.banned_by,created_at=now();
 else
  delete from public.liberty_user_bans where user_id=p_user_id;
 end if;
end $$;

create or replace function public.liberty_admin_set_room_ban(p_room_id uuid,p_banned boolean,p_reason text default '')
returns void language plpgsql security definer set search_path=''
as $$
begin
 if not public.liberty_is_admin() then raise exception 'Admin access required'; end if;
 if p_banned then
  insert into public.liberty_room_bans(room_id,reason,banned_by)
  values(p_room_id,left(coalesce(p_reason,''),500),auth.uid())
  on conflict(room_id) do update set reason=excluded.reason,banned_by=excluded.banned_by,created_at=now();
 else
  delete from public.liberty_room_bans where room_id=p_room_id;
 end if;
end $$;

create or replace function public.liberty_admin_set_vip(p_user_id uuid,p_level integer)
returns void language plpgsql security definer set search_path=''
as $$
begin
 if not public.liberty_is_admin() then raise exception 'Admin access required'; end if;
 if p_level<0 or p_level>10 then raise exception 'VIP level must be between 0 and 10'; end if;
 if p_level=0 then delete from public.liberty_user_vip where user_id=p_user_id;
 else insert into public.liberty_user_vip(user_id,level) values(p_user_id,p_level)
      on conflict(user_id) do update set level=excluded.level,updated_at=now();
 end if;
end $$;

create or replace function public.liberty_admin_send_announcement(p_title text,p_body text)
returns uuid language plpgsql security definer set search_path=''
as $$
declare new_id uuid;
begin
 if not public.liberty_is_admin() then raise exception 'Admin access required'; end if;
 if length(trim(coalesce(p_title,'')))<2 or length(trim(coalesce(p_body,'')))<2 then raise exception 'Title and message are required'; end if;
 insert into public.liberty_announcements(title,body,created_by)
 values(left(trim(p_title),120),left(trim(p_body),3000),auth.uid()) returning id into new_id;
 return new_id;
end $$;

create or replace function public.liberty_admin_list_announcements()
returns table(id uuid,title text,body text,created_at timestamptz,active boolean)
language plpgsql stable security definer set search_path=''
as $$
begin
 if not public.liberty_is_admin() then raise exception 'Admin access required'; end if;
 return query select a.id,a.title,a.body,a.created_at,a.active from public.liberty_announcements a order by a.created_at desc limit 100;
end $$;

create or replace function public.liberty_user_access_status()
returns jsonb language sql stable security definer set search_path=''
as $$
 select jsonb_build_object(
  'banned',exists(select 1 from public.liberty_user_bans b where b.user_id=auth.uid()),
  'reason',coalesce((select b.reason from public.liberty_user_bans b where b.user_id=auth.uid()),'')
 )
$$;

create or replace function public.liberty_user_latest_announcement()
returns table(id uuid,title text,body text,created_at timestamptz)
language sql stable security definer set search_path=''
as $$
 select a.id,a.title,a.body,a.created_at from public.liberty_announcements a
 where a.active=true order by a.created_at desc limit 1
$$;

create or replace function public.liberty_admin_set_announcement_active(p_id uuid,p_active boolean)
returns void language plpgsql security definer set search_path=''
as $$
begin
 if not public.liberty_is_admin() then raise exception 'Admin access required'; end if;
 update public.liberty_announcements set active=p_active where id=p_id;
end $$;

revoke all on function public.liberty_admin_overview() from public;
revoke all on function public.liberty_admin_list_users(text) from public;
revoke all on function public.liberty_admin_list_rooms(text) from public;
revoke all on function public.liberty_admin_set_user_ban(uuid,boolean,text) from public;
revoke all on function public.liberty_admin_set_room_ban(uuid,boolean,text) from public;
revoke all on function public.liberty_admin_set_vip(uuid,integer) from public;
revoke all on function public.liberty_admin_send_announcement(text,text) from public;
revoke all on function public.liberty_admin_list_announcements() from public;
revoke all on function public.liberty_admin_set_announcement_active(uuid,boolean) from public;
grant execute on function public.liberty_admin_overview() to authenticated;
grant execute on function public.liberty_admin_list_users(text) to authenticated;
grant execute on function public.liberty_admin_list_rooms(text) to authenticated;
grant execute on function public.liberty_admin_set_user_ban(uuid,boolean,text) to authenticated;
grant execute on function public.liberty_admin_set_room_ban(uuid,boolean,text) to authenticated;
grant execute on function public.liberty_admin_set_vip(uuid,integer) to authenticated;
grant execute on function public.liberty_admin_send_announcement(text,text) to authenticated;
grant execute on function public.liberty_admin_list_announcements() to authenticated;
grant execute on function public.liberty_admin_set_announcement_active(uuid,boolean) to authenticated;
grant execute on function public.liberty_user_access_status() to authenticated;
grant execute on function public.liberty_user_latest_announcement() to authenticated;

-- IMPORTANT: Bootstrap the first owner manually after running this script.
-- In Supabase Authentication > Users, copy the owner's UUID, then run:
-- insert into public.liberty_admins(user_id,role) values ('OWNER-UUID-HERE','owner');


create or replace function public.liberty_is_user_banned(p_user_id uuid)
returns boolean language sql stable security definer set search_path=''
as 'select exists(select 1 from public.liberty_user_bans b where b.user_id=p_user_id)';
create or replace function public.liberty_is_room_banned(p_room_id uuid)
returns boolean language sql stable security definer set search_path=''
as 'select exists(select 1 from public.liberty_room_bans b where b.room_id=p_room_id)';
revoke all on function public.liberty_is_user_banned(uuid) from public;
revoke all on function public.liberty_is_room_banned(uuid) from public;
grant execute on function public.liberty_is_user_banned(uuid) to authenticated;
grant execute on function public.liberty_is_room_banned(uuid) to authenticated;

-- Moderation enforcement at database level: banned users cannot use core room features,
-- and banned rooms disappear from room listings and cannot receive messages.
drop policy if exists "liberty public rooms readable" on public.liberty_rooms;
create policy "liberty public rooms readable" on public.liberty_rooms
 for select to authenticated using (
  (is_public or owner_id=auth.uid())
  and not public.liberty_is_room_banned(liberty_rooms.id)
 );
drop policy if exists "liberty create own rooms" on public.liberty_rooms;
create policy "liberty create own rooms" on public.liberty_rooms
 for insert to authenticated with check (
  owner_id=auth.uid() and not public.liberty_is_user_banned(auth.uid())
 );
drop policy if exists "liberty owner updates room" on public.liberty_rooms;
create policy "liberty owner updates room" on public.liberty_rooms
 for update to authenticated using (
  owner_id=auth.uid() and not exists(select 1 from public.liberty_user_bans b where b.user_id=auth.uid())
  and not exists(select 1 from public.liberty_room_bans b where b.room_id=liberty_rooms.id)
 ) with check (owner_id=auth.uid());
drop policy if exists "liberty join public room" on public.liberty_room_members;
create policy "liberty join public room" on public.liberty_room_members
 for insert to authenticated with check (
  user_id=auth.uid() and role='member'
  and not exists(select 1 from public.liberty_user_bans b where b.user_id=auth.uid())
  and exists(select 1 from public.liberty_rooms r where r.id=room_id and r.is_public=true)
  and not public.liberty_is_room_banned(room_id)
 );
drop policy if exists "liberty room messages readable to members" on public.liberty_messages;
create policy "liberty room messages readable to members" on public.liberty_messages
 for select to authenticated using (
  not exists(select 1 from public.liberty_user_bans b where b.user_id=auth.uid())
  and not public.liberty_is_room_banned(liberty_messages.room_id)
  and exists(select 1 from public.liberty_room_members m where m.room_id=liberty_messages.room_id and m.user_id=auth.uid())
 );
drop policy if exists "liberty members send messages" on public.liberty_messages;
create policy "liberty members send messages" on public.liberty_messages
 for insert to authenticated with check (
  sender_id=auth.uid()
  and not exists(select 1 from public.liberty_user_bans b where b.user_id=auth.uid())
  and not exists(select 1 from public.liberty_room_bans rb where rb.room_id=liberty_messages.room_id)
  and exists(select 1 from public.liberty_room_members m where m.room_id=liberty_messages.room_id and m.user_id=auth.uid())
 );
