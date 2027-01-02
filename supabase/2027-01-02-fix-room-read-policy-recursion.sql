-- Avoid recursive RLS evaluation between rooms and room members.
drop policy if exists liberty_rooms_read_guarded on public.liberty_rooms;
create policy liberty_rooms_read_guarded
on public.liberty_rooms
for select to authenticated
using (
  not public.liberty_is_user_banned((select auth.uid()))
  and not public.liberty_is_room_banned(id)
  and (
    is_public = true
    or owner_id = (select auth.uid())
    or public.liberty_is_room_member(id)
    or public.liberty_admin_can('manage_rooms')
  )
);
