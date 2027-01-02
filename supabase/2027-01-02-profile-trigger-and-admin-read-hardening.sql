-- Liberty Chat: profile trigger deduplication and granular admin read permissions.
-- Applied to Supabase project fjnvqvrsproerlywghge.
-- Safe to rerun; does not delete user data, wallets, rooms, or messages.

begin;

create or replace function public.liberty_create_profile()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  insert into public.liberty_profiles (id, username, display_name, avatar_url, created_at)
  values (
    new.id,
    null,
    coalesce(
      nullif(new.raw_user_meta_data ->> 'display_name', ''),
      nullif(new.raw_user_meta_data ->> 'full_name', ''),
      ''
    ),
    new.raw_user_meta_data ->> 'avatar_url',
    now()
  )
  on conflict (id) do nothing;
  return new;
end;
$$;

drop trigger if exists liberty_on_auth_user_created on auth.users;

create or replace function public.liberty_admin_list_users(p_search text default '')
returns table(user_id uuid,email text,display_name text,age integer,created_at timestamptz,vip_level integer,is_banned boolean,ban_reason text)
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not (
    public.liberty_admin_can('manage_users')
    or public.liberty_admin_can('manage_vip')
    or public.liberty_admin_can('manage_coins')
  ) then raise exception 'Permission denied: user listing'; end if;

  return query
    select u.id,u.email::text,
           coalesce(p.display_name,u.raw_user_meta_data ->> 'display_name','Member'),
           p.age,u.created_at,coalesce(v.level,0),
           (b.user_id is not null),coalesce(b.reason,'')
    from auth.users u
    left join public.liberty_profiles p on p.id=u.id
    left join public.liberty_user_vip v on v.user_id=u.id
    left join public.liberty_user_bans b on b.user_id=u.id
    where coalesce(p_search,'')=''
       or u.email ilike '%'||p_search||'%'
       or coalesce(p.display_name,'') ilike '%'||p_search||'%'
       or u.id::text ilike '%'||p_search||'%'
    order by u.created_at desc limit 500;
end;
$$;

create or replace function public.liberty_admin_list_rooms(p_search text default '')
returns table(room_id uuid,name text,description text,owner_id uuid,owner_email text,created_at timestamptz,is_public boolean,is_banned boolean,ban_reason text,member_count bigint)
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not (
    public.liberty_admin_can('manage_rooms')
    or public.liberty_admin_can('manage_room_members')
  ) then raise exception 'Permission denied: room listing'; end if;

  return query
    select r.id,r.name,r.description,r.owner_id,u.email::text,r.created_at,
           r.is_public,(b.room_id is not null),coalesce(b.reason,''),
           (select count(*) from public.liberty_room_members m where m.room_id=r.id)
    from public.liberty_rooms r
    left join auth.users u on u.id=r.owner_id
    left join public.liberty_room_bans b on b.room_id=r.id
    where coalesce(p_search,'')=''
       or r.name ilike '%'||p_search||'%'
       or r.id::text ilike '%'||p_search||'%'
    order by r.created_at desc limit 500;
end;
$$;

create or replace function public.liberty_admin_list_announcements()
returns table(id uuid,title text,body text,created_at timestamptz,active boolean)
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not public.liberty_admin_can('manage_announcements') then
    raise exception 'Permission denied: manage_announcements';
  end if;
  return query
    select a.id,a.title,a.body,a.created_at,a.active
    from public.liberty_announcements a
    order by a.created_at desc limit 100;
end;
$$;

revoke all on function public.liberty_create_profile() from public,anon,authenticated;
revoke all on function public.liberty_admin_list_users(text) from public,anon;
revoke all on function public.liberty_admin_list_rooms(text) from public,anon;
revoke all on function public.liberty_admin_list_announcements() from public,anon;
grant execute on function public.liberty_admin_list_users(text) to authenticated;
grant execute on function public.liberty_admin_list_rooms(text) to authenticated;
grant execute on function public.liberty_admin_list_announcements() to authenticated;

commit;
