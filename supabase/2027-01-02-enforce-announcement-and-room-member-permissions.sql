-- Enforce the matching granular permission for announcements and room bans.

create or replace function public.liberty_admin_send_announcement(p_title text, p_body text)
returns uuid
language plpgsql
security definer
set search_path to ''
as $function$
declare new_id uuid;
begin
 if not public.liberty_admin_can('manage_announcements') then
   raise exception 'Permission denied: manage_announcements';
 end if;
 if length(trim(coalesce(p_title,''))) < 2
    or length(trim(coalesce(p_body,''))) < 2 then
   raise exception 'Title and message are required';
 end if;
 insert into public.liberty_announcements(title,body,created_by)
 values(left(trim(p_title),120),left(trim(p_body),3000),auth.uid())
 returning id into new_id;
 return new_id;
end
$function$;

create or replace function public.liberty_admin_set_announcement_active(p_id uuid, p_active boolean)
returns void
language plpgsql
security definer
set search_path to ''
as $function$
begin
 if not public.liberty_admin_can('manage_announcements') then
   raise exception 'Permission denied: manage_announcements';
 end if;
 if p_id is null or p_active is null then
   raise exception 'Announcement and active state are required';
 end if;
 update public.liberty_announcements
    set active=p_active
  where id=p_id;
 if not found then
   raise exception 'Announcement not found';
 end if;
end
$function$;

create or replace function public.liberty_admin_ban_from_room(p_room_id uuid, p_user_id uuid, p_reason text)
returns boolean
language plpgsql
security definer
set search_path to ''
as $function$
declare v_owner uuid;
begin
 if not public.liberty_admin_can('manage_room_members') then
   raise exception 'Permission denied: manage_room_members';
 end if;
 if p_room_id is null or p_user_id is null then
   raise exception 'Room and user are required';
 end if;
 select owner_id into v_owner from public.liberty_rooms where id=p_room_id;
 if not found then
   raise exception 'Room not found';
 end if;
 if p_user_id = v_owner then
   raise exception 'Room owner cannot be banned';
 end if;
 if not exists (select 1 from public.liberty_profiles where id=p_user_id) then
   raise exception 'User not found';
 end if;
 delete from public.liberty_room_bans where room_id=p_room_id and user_id=p_user_id;
 insert into public.liberty_room_bans(room_id,user_id,reason,banned_by)
 values(p_room_id,p_user_id,left(coalesce(p_reason,''),500),auth.uid());
 delete from public.liberty_room_members where room_id=p_room_id and user_id=p_user_id;
 return true;
end
$function$;
