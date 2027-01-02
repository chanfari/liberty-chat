-- Granular moderation authorization hardening for Liberty Chat.
-- Keep SECURITY DEFINER for controlled administrative writes, but enforce
-- the exact permission at the function and RLS policy boundary.

create or replace function public.liberty_admin_set_user_ban(p_user_id uuid, p_banned boolean, p_reason text default '')
returns void
language plpgsql
security definer
set search_path to ''
as $function$
begin
 if not public.liberty_admin_can('manage_users') then
   raise exception 'Permission denied: manage_users';
 end if;
 if p_user_id is null or p_banned is null then
   raise exception 'User and ban state are required';
 end if;
 if p_user_id = auth.uid() then
   raise exception 'You cannot ban your own account';
 end if;
 if not exists (select 1 from public.liberty_profiles where id = p_user_id) then
   raise exception 'User not found';
 end if;
 if p_banned then
   insert into public.liberty_user_bans(user_id,reason,banned_by)
   values(p_user_id,left(coalesce(p_reason,''),500),auth.uid())
   on conflict(user_id) do update
     set reason=excluded.reason,banned_by=excluded.banned_by,created_at=now();
 else
   delete from public.liberty_user_bans where user_id=p_user_id;
 end if;
end
$function$;

create or replace function public.liberty_admin_set_room_ban(p_room_id uuid, p_banned boolean, p_reason text default '')
returns void
language plpgsql
security definer
set search_path to ''
as $function$
begin
 if not public.liberty_admin_can('manage_rooms') then
   raise exception 'Permission denied: manage_rooms';
 end if;
 if p_room_id is null or p_banned is null then
   raise exception 'Room and ban state are required';
 end if;
 if not exists (select 1 from public.liberty_rooms where id=p_room_id) then
   raise exception 'Room not found';
 end if;
 if p_banned then
  insert into public.liberty_room_bans(room_id,reason,banned_by)
  values(p_room_id,left(coalesce(p_reason,''),500),auth.uid())
  on conflict(room_id) do update
    set reason=excluded.reason,banned_by=excluded.banned_by,created_at=now();
 else
  delete from public.liberty_room_bans where room_id=p_room_id;
 end if;
end
$function$;

drop policy if exists liberty_members_manage on public.liberty_room_members;
create policy liberty_members_manage on public.liberty_room_members
for all to authenticated
using (
  public.liberty_admin_can('manage_room_members')
  or exists (
    select 1 from public.liberty_rooms r
    where r.id = liberty_room_members.room_id
      and r.owner_id = (select auth.uid())
  )
)
with check (
  public.liberty_admin_can('manage_room_members')
  or exists (
    select 1 from public.liberty_rooms r
    where r.id = liberty_room_members.room_id
      and r.owner_id = (select auth.uid())
  )
);

drop policy if exists liberty_members_join on public.liberty_room_members;
create policy liberty_members_join on public.liberty_room_members
for insert to authenticated
with check (
  user_id = (select auth.uid())
  and role = 'member'
  and not public.liberty_is_user_banned((select auth.uid()))
  and exists (
    select 1 from public.liberty_rooms r
    where r.id = liberty_room_members.room_id
      and r.is_public = true
  )
  and not public.liberty_is_room_banned(room_id)
);

drop policy if exists liberty_members_read on public.liberty_room_members;
create policy liberty_members_read on public.liberty_room_members
for select to authenticated
using (
  user_id = (select auth.uid())
  or exists (
    select 1 from public.liberty_rooms r
    where r.id = liberty_room_members.room_id
      and (r.is_public = true or r.owner_id = (select auth.uid()))
  )
  or public.liberty_admin_can('manage_room_members')
);

drop policy if exists liberty_rooms_update on public.liberty_rooms;
create policy liberty_rooms_update on public.liberty_rooms
for update to authenticated
using (
  (owner_id = (select auth.uid()))
  or public.liberty_admin_can('manage_rooms')
)
with check (
  (owner_id = (select auth.uid()))
  or public.liberty_admin_can('manage_rooms')
);

drop policy if exists liberty_rooms_delete on public.liberty_rooms;
create policy liberty_rooms_delete on public.liberty_rooms
for delete to authenticated
using (
  (owner_id = (select auth.uid()))
  or public.liberty_admin_can('manage_rooms')
);

drop policy if exists liberty_rooms_read on public.liberty_rooms;
create policy liberty_rooms_read on public.liberty_rooms
for select to authenticated
using (
  is_public = true
  or owner_id = (select auth.uid())
  or exists (
    select 1 from public.liberty_room_members m
    where m.room_id = liberty_rooms.id
      and m.user_id = (select auth.uid())
  )
  or public.liberty_admin_can('manage_rooms')
);
