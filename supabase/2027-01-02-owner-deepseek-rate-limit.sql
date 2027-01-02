-- Owner-only DeepSeek request throttling: 10 requests per 60-second window.
create table if not exists public.liberty_ai_rate_limits (
  user_id uuid primary key references auth.users(id) on delete cascade,
  window_started_at timestamptz not null default now(),
  request_count integer not null default 0 check (request_count >= 0)
);

alter table public.liberty_ai_rate_limits enable row level security;
revoke all on table public.liberty_ai_rate_limits from public, anon, authenticated;

create or replace function public.liberty_consume_deepseek_rate_limit(p_user_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_count integer;
begin
  if auth.uid() is null or auth.uid() <> p_user_id then
    raise exception 'Authentication required';
  end if;

  if not exists (
    select 1 from public.liberty_admins
    where user_id = auth.uid() and role = 'owner'
  ) then
    raise exception 'Owner access required';
  end if;

  insert into public.liberty_ai_rate_limits(user_id, window_started_at, request_count)
  values (p_user_id, now(), 1)
  on conflict (user_id) do update
    set window_started_at = case
          when public.liberty_ai_rate_limits.window_started_at < now() - interval '1 minute'
            then now()
          else public.liberty_ai_rate_limits.window_started_at
        end,
        request_count = case
          when public.liberty_ai_rate_limits.window_started_at < now() - interval '1 minute'
            then 1
          else public.liberty_ai_rate_limits.request_count + 1
        end
  returning request_count into v_count;

  return v_count <= 10;
end
$function$;

revoke all on function public.liberty_consume_deepseek_rate_limit(uuid) from public, anon;
grant execute on function public.liberty_consume_deepseek_rate_limit(uuid) to authenticated;
