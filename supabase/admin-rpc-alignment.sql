-- Liberty Chat: compatibility alignment for granular admin permissions and RPCs.
-- Run AFTER admin-permissions-wallet.sql and room-visibility-upgrade.sql.
-- Safe to rerun. Does not drop tables or modify existing user balances.

create or replace function public.liberty_admin_can(p_permission text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
      from public.liberty_admins a
     where a.user_id = auth.uid()
       and (
         a.role = 'owner'
         or coalesce((
           a.permissions ->>
             case p_permission
               when 'manage_gold' then 'manage_coins'
               when 'manage_room_visibility' then 'manage_rooms'
               when 'view_users' then 'manage_users'
               when 'view_rooms' then 'manage_rooms'
               else p_permission
             end
         )::boolean, false)
       )
  );
$$;

-- Backward-compatible alias for clients that still call the earlier function name.
create or replace function public.liberty_has_permission(p_permission text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select public.liberty_admin_can(p_permission);
$$;

-- Keep the UI RPC name and argument names aligned with the room visibility migration.
create or replace function public.liberty_admin_set_room_visibility(
  p_room_id uuid,
  p_is_public boolean
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not public.liberty_admin_can('manage_room_visibility') then
    raise exception 'Permission denied: manage_rooms';
  end if;
  if p_room_id is null or p_is_public is null then
    raise exception 'Room and visibility are required';
  end if;
  update public.liberty_rooms
     set is_public = p_is_public
   where id = p_room_id;
  if not found then
    raise exception 'Room not found';
  end if;
end;
$$;

revoke all on function public.liberty_admin_can(text) from public;
revoke all on function public.liberty_has_permission(text) from public;
revoke all on function public.liberty_admin_set_room_visibility(uuid,boolean) from public;
grant execute on function public.liberty_admin_can(text) to authenticated;
grant execute on function public.liberty_has_permission(text) to authenticated;
grant execute on function public.liberty_admin_set_room_visibility(uuid,boolean) to authenticated;

-- Verify the RPCs used by the admin panel and the wallet/visibility migrations.
select
  to_regprocedure('public.liberty_admin_can(text)') is not null as admin_can_ready,
  to_regprocedure('public.liberty_has_permission(text)') is not null as legacy_permission_alias_ready,
  to_regprocedure('public.liberty_admin_send_gold(uuid,bigint,text)') is not null as send_gold_ready,
  to_regprocedure('public.liberty_admin_set_room_visibility(uuid,boolean)') is not null as room_visibility_ready,
  to_regprocedure('public.liberty_admin_set_vip(uuid,integer)') is not null as vip_ready,
  to_regprocedure('public.liberty_admin_set_user_ban(uuid,boolean,text)') is not null as user_ban_ready,
  to_regprocedure('public.liberty_admin_set_room_ban(uuid,boolean,text)') is not null as room_ban_ready;
