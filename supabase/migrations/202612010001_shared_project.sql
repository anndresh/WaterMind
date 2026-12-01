begin;

set local lock_timeout = '5s';

-- A shared project does not provision WaterMind profiles on every Auth signup.
drop trigger if exists watermind_on_auth_user_created on auth.users;
drop function if exists public.watermind_handle_new_user();

alter table if exists public.user_watermind rename to water_user;
alter table if exists public.drink_entries_watermind rename to water_drink_entry;
alter table if exists public.reminder_settings_watermind rename to water_reminder_setting;

create or replace function public.watermind_set_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

create table if not exists public.water_user (
  id uuid primary key references auth.users (id) on delete cascade,
  display_name text not null default '' check (char_length(display_name) <= 80),
  daily_goal_ml integer not null default 2000 check (daily_goal_ml between 250 and 10000),
  preferred_unit text not null default 'ml' check (preferred_unit in ('ml', 'oz')),
  timezone text not null default 'UTC',
  theme text not null default 'light' check (theme in ('light', 'dark')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.water_drink_entry (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  drink_type text not null check (drink_type in ('water', 'sparkling', 'tea', 'coffee', 'milk', 'juice', 'sports', 'other')),
  volume_ml integer not null check (volume_ml between 1 and 5000),
  hydration_factor numeric(4, 3) not null check (hydration_factor between 0.1 and 1.2),
  hydration_estimate_ml integer not null check (hydration_estimate_ml between 0 and 6000),
  notes text check (char_length(notes) <= 180),
  consumed_at timestamptz not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint drink_hydration_estimate_matches_factor
    check (hydration_estimate_ml = round(volume_ml * hydration_factor)::integer)
);

create index if not exists watermind_entries_user_consumed_at_idx
  on public.water_drink_entry (user_id, consumed_at desc);

-- Preserve historical entries when upgrading an existing WaterMind database.
insert into public.water_user (id)
select distinct user_id from public.water_drink_entry
on conflict (id) do nothing;

do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conrelid = 'public.water_drink_entry'::regclass and conname = 'water_drink_entry_profile_fk'
  ) then
    alter table public.water_drink_entry add constraint water_drink_entry_profile_fk
      foreign key (user_id) references public.water_user (id) on delete cascade;
  end if;

  -- The reminders feature was retired. Retain its rows on older installations.
  if to_regclass('public.water_reminder_setting') is not null then
    insert into public.water_user (id)
    select user_id from public.water_reminder_setting
    on conflict (id) do nothing;

    if not exists (
      select 1 from pg_constraint
      where conrelid = 'public.water_reminder_setting'::regclass and conname = 'water_reminder_profile_fk'
    ) then
      alter table public.water_reminder_setting add constraint water_reminder_profile_fk
        foreign key (user_id) references public.water_user (id) on delete cascade;
    end if;
  end if;
end;
$$;

create or replace trigger watermind_user_updated_at
  before update on public.water_user
  for each row execute function public.watermind_set_updated_at();
create or replace trigger watermind_entries_updated_at
  before update on public.water_drink_entry
  for each row execute function public.watermind_set_updated_at();

alter table public.water_user enable row level security;
alter table public.water_drink_entry enable row level security;

revoke all on public.water_user, public.water_drink_entry from public, anon, authenticated;
grant select, delete on public.water_user to authenticated;
grant insert (id, display_name) on public.water_user to authenticated;
grant update (display_name, daily_goal_ml, preferred_unit, timezone, theme) on public.water_user to authenticated;
grant select, insert, update, delete on public.water_drink_entry to authenticated;

drop policy if exists "Users can read their own profile" on public.water_user;
create policy "Users can read their own profile"
  on public.water_user for select to authenticated
  using ((select auth.uid()) = id);
drop policy if exists "Users can create their own profile" on public.water_user;
create policy "Users can create their own profile"
  on public.water_user for insert to authenticated
  with check ((select auth.uid()) = id);
drop policy if exists "Users can update their own profile" on public.water_user;
create policy "Users can update their own profile"
  on public.water_user for update to authenticated
  using ((select auth.uid()) = id)
  with check ((select auth.uid()) = id);

drop policy if exists "Users can read their own drink entries" on public.water_drink_entry;
create policy "Users can read their own drink entries"
  on public.water_drink_entry for select to authenticated
  using ((select auth.uid()) = user_id);
drop policy if exists "Users can create their own drink entries" on public.water_drink_entry;
create policy "Users can create their own drink entries"
  on public.water_drink_entry for insert to authenticated
  with check ((select auth.uid()) = user_id);
drop policy if exists "Users can update their own drink entries" on public.water_drink_entry;
create policy "Users can update their own drink entries"
  on public.water_drink_entry for update to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);
drop policy if exists "Users can delete their own drink entries" on public.water_drink_entry;
create policy "Users can delete their own drink entries"
  on public.water_drink_entry for delete to authenticated
  using ((select auth.uid()) = user_id);

drop policy if exists "Users can delete their own profile" on public.water_user;
create policy "Users can delete their own profile"
  on public.water_user for delete to authenticated
  using ((select auth.uid()) = id);

create or replace function public.water_ensure_profile()
returns void
language sql
security invoker
set search_path = ''
as $$
  insert into public.water_user (id, display_name)
  values (auth.uid(), left(coalesce(auth.jwt() -> 'user_metadata' ->> 'display_name', ''), 80))
  on conflict (id) do nothing;
$$;
revoke execute on function public.water_ensure_profile() from public, anon;
grant execute on function public.water_ensure_profile() to authenticated;

notify pgrst, 'reload schema';

commit;
