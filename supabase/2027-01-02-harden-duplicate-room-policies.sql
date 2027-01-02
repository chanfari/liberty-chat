-- Remove permissive duplicate room policies and enforce ban checks consistently.
begin;

drop policy if exists "liberty create own rooms" on public.liberty_rooms;
drop policy if exists liberty_rooms_create on public.liberty_rooms;
drop policy if exists "liberty public rooms readable" on public.liberty_rooms;
drop policy if exists liberty_rooms_read on public.liberty_rooms;
drop policy if exists "liberty owner updates room" on public.liberty_rooms;
drop policy if exists liberty_rooms_update on public.liberty_rooms;
drop policy if exists "liberty owner deletes room" on public.liberty_rooms;
drop policy if exists liberty_rooms_delete on public.liberty_rooms;

create policy liberty_rooms_insert_guarded
on public.liberty_rooms
for insert to authenticated
with check (
  owner_id = (select auth.uid())
  and not public.liberty_is_user_banned((select auth.uid()))
);

create policy liberty_rooms_read_guarded
on public.liberty_rooms
for select to authenticated
using (
  not public.liberty_is_user_banned((select auth.uid()))
  and not public.liberty_is_room_banned(id)
  and (
    is_public = true
    or owner_id = (select auth.uid())
    or exists (
      select 1
      from public.liberty_room_members m
      where m.room_id = liberty_rooms.id
        and m.user_id = (select auth.uid())
    )
    or public.liberty_admin_can('manage_rooms')
  )
);

create policy liberty_rooms_update_guarded
on public.liberty_rooms
for update to authenticated
using (
  public.liberty_admin_can('manage_rooms')
  or (
    owner_id = (select auth.uid())
    and not public.liberty_is_user_banned((select auth.uid()))
    and not public.liberty_is_room_banned(id)
  )
)
with check (
  public.liberty_admin_can('manage_rooms')
  or (
    owner_id = (select auth.uid())
    and not public.liberty_is_user_banned((select auth.uid()))
  )
);

create policy liberty_rooms_delete_guarded
on public.liberty_rooms
for delete to authenticated
using (
  public.liberty_admin_can('manage_rooms')
  or (
    owner_id = (select auth.uid())
    and not public.liberty_is_user_banned((select auth.uid()))
    and not public.liberty_is_room_banned(id)
  )
);

commit;
