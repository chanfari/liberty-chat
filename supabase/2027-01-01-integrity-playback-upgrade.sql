-- Liberty Chat database integrity + synchronized room playback upgrade
-- Apply AFTER complete-setup.sql, admin-console.sql, features-upgrade.sql,
-- and admin-permissions-wallet.sql. Safe to rerun.
-- This migration does not delete user data.

begin;

-- 1) Repair missing owner memberships for rooms created before the owner trigger existed.
insert into public.liberty_room_members (room_id, user_id, role)
select r.id, r.owner_id, 'owner'
from public.liberty_rooms r
on conflict (room_id, user_id) do update
set role = 'owner'
where public.liberty_room_members.role <> 'owner';

-- 2) Ensure every new room owner is added automatically.
create or replace function public.liberty_add_room_owner()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.liberty_room_members (room_id, user_id, role)
  values (new.id, new.owner_id, 'owner')
  on conflict (room_id, user_id) do update set role = 'owner';
  return new;
end;
$$;

drop trigger if exists liberty_room_owner_membership on public.liberty_rooms;
create trigger liberty_room_owner_membership
after insert on public.liberty_rooms
for each row execute function public.liberty_add_room_owner();

-- 3) Playback state shared by everyone in a room.
create table if not exists public.liberty_room_playback (
  room_id uuid primary key references public.liberty_rooms(id) on delete cascade,
  track_url text not null,
  track_title text not null default '',
  is_playing boolean not null default false,
  position_seconds double precision not null default 0
    check (position_seconds >= 0 and position_seconds <= 86400),
  changed_by uuid references auth.users(id) on delete set null,
  updated_at timestamptz not null default now()
);

create index if not exists liberty_room_playback_updated_idx
on public.liberty_room_playback(updated_at desc);

alter table public.liberty_room_playback enable row level security;
revoke all on public.liberty_room_playback from anon, authenticated;

drop policy if exists "Liberty playback visible to room members" on public.liberty_room_playback;
create policy "Liberty playback visible to room members"
on public.liberty_room_playback for select to authenticated
using (
  exists (
    select 1 from public.liberty_room_members m
    where m.room_id = liberty_room_playback.room_id
      and m.user_id = auth.uid()
  )
  and not exists (
    select 1 from public.liberty_user_bans b where b.user_id = auth.uid()
  )
  and not exists (
    select 1 from public.liberty_room_bans b where b.room_id = liberty_room_playback.room_id
  )
);

grant select on public.liberty_room_playback to authenticated;

-- 4) Only the room owner or a moderator may change shared playback.
create or replace function public.liberty_set_room_playback(
  p_room_id uuid,
  p_track_url text,
  p_track_title text,
  p_is_playing boolean,
  p_position_seconds double precision default 0
)
returns public.liberty_room_playback
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_result public.liberty_room_playback;
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;

  if exists (select 1 from public.liberty_user_bans b where b.user_id = auth.uid()) then
    raise exception 'This account is suspended';
  end if;

  if exists (select 1 from public.liberty_room_bans b where b.room_id = p_room_id) then
    raise exception 'This room is suspended';
  end if;

  if not exists (
    select 1
    from public.liberty_room_members m
    where m.room_id = p_room_id
      and m.user_id = auth.uid()
      and m.role in ('owner', 'moderator')
  ) then
    raise exception 'Only the room owner or a moderator can control room music';
  end if;

  if p_track_url is null or length(trim(p_track_url)) = 0
     or length(p_track_url) > 2048 then
    raise exception 'A valid music URL is required';
  end if;

  if p_position_seconds is null or p_position_seconds < 0
     or p_position_seconds > 86400 then
    raise exception 'Invalid playback position';
  end if;

  insert into public.liberty_room_playback
    (room_id, track_url, track_title, is_playing, position_seconds, changed_by, updated_at)
  values
    (p_room_id, p_track_url, left(coalesce(p_track_title, ''), 200),
     coalesce(p_is_playing, false), p_position_seconds, auth.uid(), now())
  on conflict (room_id) do update set
    track_url = excluded.track_url,
    track_title = excluded.track_title,
    is_playing = excluded.is_playing,
    position_seconds = excluded.position_seconds,
    changed_by = excluded.changed_by,
    updated_at = now()
  returning * into v_result;

  return v_result;
end;
$$;

revoke all on function public.liberty_set_room_playback(uuid,text,text,boolean,double precision) from public;
grant execute on function public.liberty_set_room_playback(uuid,text,text,boolean,double precision) to authenticated;

-- 5) Realtime publication for playback changes (no duplicate publication entry).
do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'liberty_room_playback'
  ) then
    alter publication supabase_realtime add table public.liberty_room_playback;
  end if;
end;
$$;


-- 6) Prevent an owner from deleting the membership that grants room-owner access.
drop policy if exists "liberty leave own membership" on public.liberty_room_members;
create policy "liberty leave own membership"
on public.liberty_room_members for delete to authenticated
using (
  user_id = auth.uid()
  and not exists (
    select 1 from public.liberty_rooms r
    where r.id = liberty_room_members.room_id
      and r.owner_id = auth.uid()
  )
);

commit;

-- After applying, verify:
-- select count(*) as rooms_without_owner_membership
-- from public.liberty_rooms r
-- where not exists (
--   select 1 from public.liberty_room_members m
--   where m.room_id = r.id and m.user_id = r.owner_id and m.role = 'owner'
-- );
-- Expected result: 0.
