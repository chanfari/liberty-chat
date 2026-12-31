-- Liberty Chat: granular admin permissions + gold wallet ledger
-- Run once AFTER admin-console.sql. Safe to rerun.
alter table public.liberty_admins
  add column if not exists permissions jsonb not null default '{}'::jsonb;

create table if not exists public.liberty_wallets (
  user_id uuid primary key references auth.users(id) on delete cascade,
  gold_balance bigint not null default 0 check (gold_balance >= 0),
  updated_at timestamptz not null default now()
);
create table if not exists public.liberty_coin_transactions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  amount bigint not null check (amount <> 0),
  balance_after bigint not null check (balance_after >= 0),
  reason text not null default '',
  admin_id uuid references auth.users(id),
  created_at timestamptz not null default now()
);
create index if not exists liberty_coin_transactions_user_created_idx
  on public.liberty_coin_transactions(user_id, created_at desc);
alter table public.liberty_wallets enable row level security;
alter table public.liberty_coin_transactions enable row level security;
alter table public.liberty_admins enable row level security;
revoke all on public.liberty_wallets, public.liberty_coin_transactions from anon, authenticated;
revoke all on public.liberty_admins from anon, authenticated;

create or replace function public.liberty_admin_can(p_permission text)
returns boolean language sql stable security definer set search_path=''
as $$
  select exists (
    select 1 from public.liberty_admins a
    where a.user_id=auth.uid()
      and (a.role='owner' or coalesce((a.permissions ->> p_permission)::boolean,false))
  );
$$;
revoke all on function public.liberty_admin_can(text) from public;
grant execute on function public.liberty_admin_can(text) to authenticated;

create or replace function public.liberty_admin_list_admins()
returns table(user_id uuid,email text,role text,permissions jsonb,created_at timestamptz)
language plpgsql stable security definer set search_path=''
as $$
begin
  if not exists(select 1 from public.liberty_admins where user_id=auth.uid() and role='owner') then
    raise exception 'Owner access required';
  end if;
  return query
    select a.user_id,u.email,a.role,a.permissions,a.created_at
    from public.liberty_admins a left join auth.users u on u.id=a.user_id
    order by case when a.role='owner' then 0 else 1 end,a.created_at;
end;
$$;

create or replace function public.liberty_admin_set_admin(p_email text,p_permissions jsonb default '{}'::jsonb)
returns uuid language plpgsql security definer set search_path=''
as $$
declare target_id uuid;
begin
  if not exists(select 1 from public.liberty_admins where user_id=auth.uid() and role='owner') then
    raise exception 'Owner access required';
  end if;
  select id into target_id from auth.users where lower(email)=lower(trim(p_email)) limit 1;
  if target_id is null then raise exception 'No registered account found for this email'; end if;
  if target_id=auth.uid() then raise exception 'Owner permissions cannot be changed here'; end if;
  insert into public.liberty_admins(user_id,role,permissions)
  values(target_id,'admin',coalesce(p_permissions,'{}'::jsonb))
  on conflict(user_id) do update set role='admin',permissions=excluded.permissions;
  return target_id;
end;
$$;

create or replace function public.liberty_admin_remove_admin(p_user_id uuid)
returns void language plpgsql security definer set search_path=''
as $$
begin
  if not exists(select 1 from public.liberty_admins where user_id=auth.uid() and role='owner') then
    raise exception 'Owner access required';
  end if;
  delete from public.liberty_admins where user_id=p_user_id and role='admin';
end;
$$;

create or replace function public.liberty_admin_send_gold(p_user_id uuid,p_amount bigint,p_reason text default '')
returns bigint language plpgsql security definer set search_path=''
as $$
declare new_balance bigint;
begin
  if not public.liberty_admin_can('manage_gold') then raise exception 'Permission denied: manage_gold'; end if;
  if p_amount is null or p_amount<1 or p_amount>1000000000 then raise exception 'Gold amount must be between 1 and 1,000,000,000'; end if;
  insert into public.liberty_wallets(user_id,gold_balance)
  values(p_user_id,p_amount)
  on conflict(user_id) do update set gold_balance=public.liberty_wallets.gold_balance+excluded.gold_balance,updated_at=now()
  returning gold_balance into new_balance;
  insert into public.liberty_coin_transactions(user_id,amount,balance_after,reason,admin_id)
  values(p_user_id,p_amount,new_balance,left(coalesce(p_reason,''),500),auth.uid());
  return new_balance;
end;
$$;

create or replace function public.liberty_admin_get_gold(p_user_id uuid)
returns bigint language plpgsql stable security definer set search_path=''
as $$
declare result bigint;
begin
  if not (public.liberty_admin_can('manage_gold') or p_user_id=auth.uid()) then raise exception 'Permission denied'; end if;
  select gold_balance into result from public.liberty_wallets where user_id=p_user_id;
  return coalesce(result,0);
end;
$$;

create or replace function public.liberty_admin_set_vip(p_user_id uuid,p_level integer)
returns void language plpgsql security definer set search_path=''
as $$
begin
  if not public.liberty_admin_can('manage_vip') then raise exception 'Permission denied: manage_vip'; end if;
  if p_level<0 or p_level>10 then raise exception 'VIP level must be between 0 and 10'; end if;
  if p_level=0 then delete from public.liberty_user_vip where user_id=p_user_id;
  else insert into public.liberty_user_vip(user_id,level) values(p_user_id,p_level)
       on conflict(user_id) do update set level=excluded.level,updated_at=now();
  end if;
end;
$$;

create or replace function public.liberty_admin_set_user_ban(p_user_id uuid,p_banned boolean,p_reason text default '')
returns void language plpgsql security definer set search_path=''
as $$
begin
  if not public.liberty_admin_can('manage_users') then raise exception 'Permission denied: manage_users'; end if;
  if p_user_id=auth.uid() then raise exception 'You cannot ban your own account'; end if;
  if p_banned then
    insert into public.liberty_user_bans(user_id,reason,banned_by)
    values(p_user_id,left(coalesce(p_reason,''),500),auth.uid())
    on conflict(user_id) do update set reason=excluded.reason,banned_by=excluded.banned_by,created_at=now();
  else delete from public.liberty_user_bans where user_id=p_user_id;
  end if;
end;
$$;

create or replace function public.liberty_admin_set_room_ban(p_room_id uuid,p_banned boolean,p_reason text default '')
returns void language plpgsql security definer set search_path=''
as $$
begin
  if not public.liberty_admin_can('manage_rooms') then raise exception 'Permission denied: manage_rooms'; end if;
  if p_banned then
    insert into public.liberty_room_bans(room_id,reason,banned_by)
    values(p_room_id,left(coalesce(p_reason,''),500),auth.uid())
    on conflict(room_id) do update set reason=excluded.reason,banned_by=excluded.banned_by,created_at=now();
  else delete from public.liberty_room_bans where room_id=p_room_id;
  end if;
end;
$$;

create or replace function public.liberty_admin_send_announcement(p_title text,p_body text)
returns uuid language plpgsql security definer set search_path=''
as $$
declare new_id uuid;
begin
  if not public.liberty_admin_can('manage_announcements') then raise exception 'Permission denied: manage_announcements'; end if;
  if length(trim(coalesce(p_title,'')))<2 or length(trim(coalesce(p_body,'')))<2 then raise exception 'Title and message are required'; end if;
  insert into public.liberty_announcements(title,body,created_by)
  values(left(trim(p_title),120),left(trim(p_body),3000),auth.uid()) returning id into new_id;
  return new_id;
end;
$$;

create or replace function public.liberty_admin_set_announcement_active(p_id uuid,p_active boolean)
returns void language plpgsql security definer set search_path=''
as $$
begin
  if not public.liberty_admin_can('manage_announcements') then raise exception 'Permission denied: manage_announcements'; end if;
  update public.liberty_announcements set active=p_active where id=p_id;
end;
$$;

revoke all on function public.liberty_admin_list_admins() from public;
revoke all on function public.liberty_admin_set_admin(text,jsonb) from public;
revoke all on function public.liberty_admin_remove_admin(uuid) from public;
revoke all on function public.liberty_admin_send_gold(uuid,bigint,text) from public;
revoke all on function public.liberty_admin_get_gold(uuid) from public;
revoke all on function public.liberty_admin_set_vip(uuid,integer) from public;
revoke all on function public.liberty_admin_set_user_ban(uuid,boolean,text) from public;
revoke all on function public.liberty_admin_set_room_ban(uuid,boolean,text) from public;
revoke all on function public.liberty_admin_send_announcement(text,text) from public;
revoke all on function public.liberty_admin_set_announcement_active(uuid,boolean) from public;
grant execute on function public.liberty_admin_list_admins() to authenticated;
grant execute on function public.liberty_admin_set_admin(text,jsonb) to authenticated;
grant execute on function public.liberty_admin_remove_admin(uuid) to authenticated;
grant execute on function public.liberty_admin_send_gold(uuid,bigint,text) to authenticated;
grant execute on function public.liberty_admin_get_gold(uuid) to authenticated;
grant execute on function public.liberty_admin_set_vip(uuid,integer) to authenticated;
grant execute on function public.liberty_admin_set_user_ban(uuid,boolean,text) to authenticated;
grant execute on function public.liberty_admin_set_room_ban(uuid,boolean,text) to authenticated;
grant execute on function public.liberty_admin_send_announcement(text,text) to authenticated;
grant execute on function public.liberty_admin_set_announcement_active(uuid,boolean) to authenticated;


-- Protect read access to management lists with explicit capabilities.
create or replace function public.liberty_admin_list_users(p_search text default '')
returns table(user_id uuid,email text,display_name text,age integer,created_at timestamptz,vip_level integer,is_banned boolean,ban_reason text)
language plpgsql stable security definer set search_path=''
as $$
begin
  if not (public.liberty_admin_can('view_users') or public.liberty_admin_can('manage_users')) then
    raise exception 'Permission denied: view_users';
  end if;
  return query
    select u.id,u.email,coalesce(p.display_name,u.raw_user_meta_data->>'display_name','Member'),
           p.age, u.created_at,coalesce(v.level,0),(b.user_id is not null),coalesce(b.reason,'')
    from auth.users u
    left join public.liberty_profiles p on p.id=u.id
    left join public.liberty_user_vip v on v.user_id=u.id
    left join public.liberty_user_bans b on b.user_id=u.id
    where coalesce(p_search,'')='' or u.email ilike '%'||p_search||'%' or
          coalesce(p.display_name,'') ilike '%'||p_search||'%' or u.id::text ilike '%'||p_search||'%'
    order by u.created_at desc limit 500;
end;
$$;

create or replace function public.liberty_admin_list_rooms(p_search text default '')
returns table(room_id uuid,name text,description text,owner_id uuid,owner_email text,created_at timestamptz,is_public boolean,is_banned boolean,ban_reason text,member_count bigint)
language plpgsql stable security definer set search_path=''
as $$
begin
  if not (public.liberty_admin_can('view_rooms') or public.liberty_admin_can('manage_rooms')) then
    raise exception 'Permission denied: view_rooms';
  end if;
  return query
    select r.id,r.name,r.description,r.owner_id,u.email,r.created_at,r.is_public,
           (b.room_id is not null),coalesce(b.reason,''),(select count(*) from public.liberty_room_members m where m.room_id=r.id)
    from public.liberty_rooms r
    left join auth.users u on u.id=r.owner_id
    left join public.liberty_room_bans b on b.room_id=r.id
    where coalesce(p_search,'')='' or r.name ilike '%'||p_search||'%' or r.id::text ilike '%'||p_search||'%'
    order by r.created_at desc limit 500;
end;
$$;
revoke all on function public.liberty_admin_list_users(text) from public;
revoke all on function public.liberty_admin_list_rooms(text) from public;
grant execute on function public.liberty_admin_list_users(text) to authenticated;
grant execute on function public.liberty_admin_list_rooms(text) to authenticated;

create or replace function public.liberty_admin_list_announcements()
returns table(id uuid,title text,body text,created_at timestamptz,active boolean)
language plpgsql stable security definer set search_path=''
as $$
begin
  if not public.liberty_admin_can('manage_announcements') then
    raise exception 'Permission denied: manage_announcements';
  end if;
  return query select a.id,a.title,a.body,a.created_at,a.active
    from public.liberty_announcements a order by a.created_at desc limit 100;
end;
$$;
create or replace function public.liberty_user_gold_balance()
returns bigint language sql stable security definer set search_path=''
as $$
  select coalesce((select w.gold_balance from public.liberty_wallets w where w.user_id=auth.uid()),0);
$$;
revoke all on function public.liberty_admin_list_announcements() from public;
grant execute on function public.liberty_admin_list_announcements() to authenticated;
revoke all on function public.liberty_user_gold_balance() from public;
grant execute on function public.liberty_user_gold_balance() to authenticated;
