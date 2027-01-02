-- Owner-only capability check for the admin dashboard.
create or replace function public.liberty_is_owner()
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select exists (
    select 1 from public.liberty_admins
    where user_id = auth.uid() and role = 'owner'
  );
$function$;

revoke all on function public.liberty_is_owner() from public, anon;
grant execute on function public.liberty_is_owner() to authenticated;
