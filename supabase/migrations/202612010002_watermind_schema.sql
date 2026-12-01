begin;

set local lock_timeout = '5s';

create schema if not exists watermind;
revoke all on schema watermind from public, anon;
grant usage on schema watermind to authenticated;

alter table if exists public.water_user set schema watermind;
alter table if exists public.water_drink_entry set schema watermind;
alter table if exists public.water_reminder_setting set schema watermind;
do $$
begin
  if to_regprocedure('public.watermind_set_updated_at()') is not null then
    alter function public.watermind_set_updated_at() set schema watermind;
  end if;
  if to_regprocedure('public.water_ensure_profile()') is not null then
    alter function public.water_ensure_profile() set schema watermind;
  end if;
end;
$$;

create or replace function watermind.water_ensure_profile()
returns void
language sql
security invoker
set search_path = ''
as $$
  insert into watermind.water_user (id, display_name)
  values (auth.uid(), left(coalesce(auth.jwt() -> 'user_metadata' ->> 'display_name', ''), 80))
  on conflict (id) do nothing;
$$;
revoke execute on function watermind.water_ensure_profile() from public, anon;
grant execute on function watermind.water_ensure_profile() to authenticated;

notify pgrst, 'reload schema';

commit;
