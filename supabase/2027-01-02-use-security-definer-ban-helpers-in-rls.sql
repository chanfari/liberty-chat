-- Use SECURITY DEFINER helpers so authenticated policies do not need direct
-- SELECT grants on moderation tables.
begin;

drop policy if exists "liberty join public room" on public.liberty_room_members;

drop policy if exists "liberty members send messages" on public.liberty_messages;
drop policy if exists "liberty room messages readable to members" on public.liberty_messages;

create policy liberty_messages_insert_guarded
on public.liberty_messages
for insert to authenticated
with check (
  sender_id = (select auth.uid())
  and not public.liberty_is_user_banned((select auth.uid()))
  and not public.liberty_is_room_banned(room_id)
  and public.liberty_is_room_member(room_id)
);

create policy liberty_messages_select_guarded
on public.liberty_messages
for select to authenticated
using (
  not public.liberty_is_user_banned((select auth.uid()))
  and not public.liberty_is_room_banned(room_id)
  and public.liberty_is_room_member(room_id)
);

commit;
