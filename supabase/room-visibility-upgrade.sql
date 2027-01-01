-- Liberty Chat: room visibility controls for admins
-- Run after admin-permissions-wallet.sql. Safe to rerun.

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
    raise exception 'Permission denied: manage_room_visibility';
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

create or replace function public.liberty_admin_list_rooms(p_search text default '')
returns table(
  room_id uuid,
  name text,
  description text,
  owner_id uuid,
  owner_email text,
  created_at timestamptz,
  is_public boolean,
  is_banned boolean,
  ban_reason text,
  member_count bigint
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not (
    public.liberty_admin_can('view_rooms')
    or public.liberty_admin_can('manage_rooms')
    or public.liberty_admin_can('manage_room_visibility')
  ) then
    raise exception 'Permission denied: view_rooms';
  end if;

  return query
    select r.id, r.name, r.description, r.owner_id, u.email, r.created_at,
           r.is_public, (b.room_id is not null), coalesce(b.reason, ''),
           (select count(*) from public.liberty_room_members m where m.room_id = r.id)
      from public.liberty_rooms r
      left join auth.users u on u.id = r.owner_id
      left join public.liberty_room_bans b on b.room_id = r.id
     where coalesce(p_search, '') = ''
        or r.name ilike '%' || p_search || '%'
        or r.id::text ilike '%' || p_search || '%'
     order by r.created_at desc
     limit 500;
end;
$$;

revoke all on function public.liberty_admin_set_room_visibility(uuid, boolean) from public;
grant execute on function public.liberty_admin_set_room_visibility(uuid, boolean) to authenticated;
revoke all on function public.liberty_admin_list_rooms(text) from public;
grant execute on function public.liberty_admin_list_rooms(text) to authenticated;

-- Users list is also required for narrowly scoped VIP and wallet operators.
create or replace function public.liberty_admin_list_users(p_search text default '')
returns table(
  user_id uuid,
  email text,
  display_name text,
  age integer,
  created_at timestamptz,
  vip_level integer,
  is_banned boolean,
  ban_reason text
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not (
    public.liberty_admin_can('view_users')
    or public.liberty_admin_can('manage_users')
    or public.liberty_admin_can('manage_vip')
    or public.liberty_admin_can('manage_gold')
  ) then
    raise exception 'Permission denied: view_users';
  end if;

  return query
    select u.id,
           u.email,
           coalesce(p.display_name, u.raw_user_meta_data->>'display_name', 'Member'),
           p.age,
           u.created_at,
           coalesce(v.level, 0),
           (b.user_id is not null),
           coalesce(b.reason, '')
      from auth.users u
      left join public.liberty_profiles p on p.id = u.id
      left join public.liberty_user_vip v on v.user_id = u.id
      left join public.liberty_user_bans b on b.user_id = u.id
     where coalesce(p_search, '') = ''
        or u.email ilike '%' || p_search || '%'
        or coalesce(p.display_name, '') ilike '%' || p_search || '%'
        or u.id::text ilike '%' || p_search || '%'
     order by u.created_at desc
     limit 500;
end;
$$;

revoke all on function public.liberty_admin_list_users(text) from public;
grant execute on function public.liberty_admin_list_users(text) to authenticated;
