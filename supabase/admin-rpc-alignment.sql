-- Liberty Chat compatibility + scoped admin RPC alignment
-- Apply in Supabase SQL Editor after the existing Liberty Chat schema.
-- This migration does not drop or rename existing tables.

create or replace function public.liberty_admin_can(p_permission text)
returns boolean
language sql stable security definer
set search_path = ''
as $$
  select public.liberty_has_permission(
    case p_permission
      when 'manage_gold' then 'manage_coins'
      when 'manage_room_visibility' then 'manage_rooms'
      when 'view_users' then 'manage_users'
      when 'view_rooms' then 'manage_rooms'
      else p_permission
    end
  );
$$;

create or replace function public.liberty_admin_list_admins()
returns table(user_id uuid,email text,role text,permissions jsonb,created_at timestamptz)
language plpgsql stable security definer
set search_path = ''
as $$
begin
  if not exists (
    select 1 from public.liberty_admins
    where liberty_admins.user_id = auth.uid() and role = 'owner'
  ) then raise exception 'Owner access required'; end if;

  return query
    select a.user_id, u.email::text, a.role, a.permissions, a.created_at
    from public.liberty_admins a
    left join auth.users u on u.id = a.user_id
    order by (a.role <> 'owner'), a.created_at;
end;
$$;

create or replace function public.liberty_admin_set_admin(
  p_email text, p_permissions jsonb default '{}'::jsonb
)
returns uuid
language plpgsql security definer
set search_path = ''
as $$
declare target_id uuid;
begin
  if not exists (
    select 1 from public.liberty_admins
    where user_id = auth.uid() and role = 'owner'
  ) then raise exception 'Owner access required'; end if;

  if p_email is null or length(trim(p_email)) = 0 then
    raise exception 'Email is required';
  end if;

  select id into target_id from auth.users
  where lower(email) = lower(trim(p_email))
  limit 1;

  if target_id is null then raise exception 'No registered account found for this email'; end if;
  if target_id = auth.uid() then raise exception 'Owner permissions cannot be changed here'; end if;

  insert into public.liberty_admins(user_id,role,permissions)
  values(target_id,'admin','{}'::jsonb)
  on conflict(user_id) do update set role='admin';

  perform public.liberty_set_admin_permissions(target_id, coalesce(p_permissions,'{}'::jsonb));
  return target_id;
end;
$$;

create or replace function public.liberty_admin_remove_admin(p_user_id uuid)
returns void
language plpgsql security definer
set search_path = ''
as $$
begin
  if not exists (
    select 1 from public.liberty_admins
    where user_id = auth.uid() and role = 'owner'
  ) then raise exception 'Owner access required'; end if;

  if p_user_id = auth.uid() then raise exception 'Cannot remove the owner'; end if;
  delete from public.liberty_admins where user_id = p_user_id and role = 'admin';
end;
$$;

create or replace function public.liberty_admin_set_room_visibility(
  p_room_id uuid, p_is_public boolean
)
returns void
language plpgsql security definer
set search_path = ''
as $$
begin
  if not public.liberty_has_permission('manage_rooms') then
    raise exception 'Permission denied: manage_rooms';
  end if;
  perform public.liberty_admin_set_room_status(p_room_id, p_is_public);
end;
$$;

create or replace function public.liberty_admin_send_gold(
  p_user_id uuid, p_amount bigint, p_reason text default ''
)
returns bigint
language plpgsql security definer
set search_path = ''
as $$
declare new_balance bigint;
begin
  if not public.liberty_has_permission('manage_coins') then
    raise exception 'Permission denied: manage_coins';
  end if;
  perform public.liberty_admin_grant_coins(p_user_id, p_amount, p_reason);
  select balance into new_balance
  from public.liberty_coin_wallets where user_id = p_user_id;
  return coalesce(new_balance, 0);
end;
$$;

revoke all on function public.liberty_admin_can(text) from public;
revoke all on function public.liberty_admin_list_admins() from public;
revoke all on function public.liberty_admin_set_admin(text,jsonb) from public;
revoke all on function public.liberty_admin_remove_admin(uuid) from public;
revoke all on function public.liberty_admin_set_room_visibility(uuid,boolean) from public;
revoke all on function public.liberty_admin_send_gold(uuid,bigint,text) from public;

grant execute on function public.liberty_admin_can(text) to authenticated;
grant execute on function public.liberty_admin_list_admins() to authenticated;
grant execute on function public.liberty_admin_set_admin(text,jsonb) to authenticated;
grant execute on function public.liberty_admin_remove_admin(uuid) to authenticated;
grant execute on function public.liberty_admin_set_room_visibility(uuid,boolean) to authenticated;
grant execute on function public.liberty_admin_send_gold(uuid,bigint,text) to authenticated;

-- Quick verification
select
  to_regprocedure('public.liberty_admin_can(text)') is not null as admin_can_ready,
  to_regprocedure('public.liberty_admin_list_admins()') is not null as admin_list_ready,
  to_regprocedure('public.liberty_admin_set_admin(text,jsonb)') is not null as admin_set_ready,
  to_regprocedure('public.liberty_admin_remove_admin(uuid)') is not null as admin_remove_ready,
  to_regprocedure('public.liberty_admin_send_gold(uuid,bigint,text)') is not null as gold_alias_ready,
  to_regprocedure('public.liberty_admin_set_room_visibility(uuid,boolean)') is not null as room_visibility_alias_ready;
