-- ============================================================================
-- VUKA v1.0.24 — AUTHORITATIVE DRIVER REGISTRATION, STAGE LINK + LEAD RLS
-- Run this entire migration in Supabase Dashboard > SQL Editor.
-- Uses the existing VUKA tables: vuka_profiles, vuka_stages,
-- vuka_driver_profiles, vuka_rides and vuka_savings.
-- Safe to re-run. Does not create demo drivers or fake rides.
-- ============================================================================
begin;

-- 1) Persist the driver's phone in both the account profile and driver record.
alter table public.vuka_profiles
  add column if not exists phone text;

alter table public.vuka_driver_profiles
  add column if not exists phone_number text,
  add column if not exists stage_id uuid,
  add column if not exists stage_name text not null default 'Independent Driver',
  add column if not exists verification_status text not null default 'active',
  add column if not exists updated_at timestamptz not null default now(),
  add column if not exists is_demo boolean not null default false;

create index if not exists vuka_driver_profiles_stage_id_idx
  on public.vuka_driver_profiles(stage_id);
create index if not exists vuka_driver_profiles_user_id_idx
  on public.vuka_driver_profiles(user_id);
create index if not exists vuka_rides_driver_created_at_idx
  on public.vuka_rides(driver_id, created_at desc);

-- Backfill phone values for existing linked driver accounts and remove the
-- old pending gate from already-registered accounts (unclaimed placeholders
-- and suspended accounts are deliberately left unchanged).
update public.vuka_driver_profiles d
   set phone_number = p.phone
  from public.vuka_profiles p
 where p.user_id = d.user_id
   and d.phone_number is null
   and p.phone is not null;

update public.vuka_driver_profiles
   set verification_status = 'active', updated_at = now()
 where user_id is not null
   and verification_status = 'pending';

-- 2) Allow an authenticated user to update only their own name and phone.
create or replace function public.vuka_update_own_profile(
  p_full_name text,
  p_phone_number text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, auth, pg_temp
as $$
declare
  v_uid uuid := auth.uid();
  v_name text := trim(coalesce(p_full_name, ''));
  v_phone text := nullif(trim(coalesce(p_phone_number, '')), '');
begin
  if v_uid is null then raise exception 'Authentication required'; end if;
  if length(v_name) not between 2 and 100 then raise exception 'Enter a valid full name'; end if;
  if v_phone is not null and length(regexp_replace(v_phone, '[^0-9]', '', 'g')) not between 8 and 15 then
    raise exception 'Enter a valid phone number';
  end if;

  update public.vuka_profiles
     set full_name = v_name,
         phone = v_phone
   where user_id = v_uid;
  if not found then raise exception 'VUKA profile not found'; end if;

  return jsonb_build_object('saved', true, 'full_name', v_name, 'phone', v_phone);
end;
$$;

revoke all on function public.vuka_update_own_profile(text, text) from public, anon;
grant execute on function public.vuka_update_own_profile(text, text) to authenticated;

-- 3) Replace the previous 3-argument registration RPC with one atomic RPC.
-- Name, bike, phone, invite validation, stage_id and ACTIVE status are saved
-- in one transaction. A bad invite code aborts the whole driver registration.
drop function if exists public.vuka_quick_register_driver(text, boolean, text);
drop function if exists public.vuka_quick_register_driver(text, boolean, text, text, text, text);

create function public.vuka_quick_register_driver(
  p_bike_number text,
  p_is_demo boolean default false,
  p_driver_id text default null,
  p_full_name text default null,
  p_phone_number text default null,
  p_stage_invite_code text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, auth, pg_temp
as $$
declare
  v_uid uuid := auth.uid();
  v_name text := trim(coalesce(p_full_name, ''));
  v_phone text := nullif(trim(coalesce(p_phone_number, '')), '');
  v_bike text := upper(trim(coalesce(p_bike_number, '')));
  v_code text := upper(trim(coalesce(p_stage_invite_code, '')));
  v_stage_id uuid;
  v_stage_name text;
  v_existing_id text;
  v_existing_user uuid;
  v_existing_stage_id uuid;
  v_driver_id text;
  v_status text := 'active';
  v_is_demo boolean := coalesce(p_is_demo, false);
begin
  if v_uid is null then raise exception 'Authentication required'; end if;
  if length(v_name) not between 2 and 100 then raise exception 'Enter a valid full name'; end if;
  if length(v_bike) not between 3 and 30 then raise exception 'Enter a valid bike registration number'; end if;
  if v_phone is null or length(regexp_replace(v_phone, '[^0-9]', '', 'g')) not between 8 and 15 then
    raise exception 'Enter a valid phone number';
  end if;
  if not exists (
    select 1 from public.vuka_profiles
     where user_id = v_uid and role = 'driver'
  ) then raise exception 'A VUKA driver session is required'; end if;

  -- Validate the invitation before writing any driver data.
  if v_code <> '' then
    if v_code !~ '^STAGE-[A-Z0-9-]{1,32}$' then raise exception 'Invalid Stage invite code format'; end if;
    select id, stage_name into v_stage_id, v_stage_name
      from public.vuka_stages
     where upper(trim(invite_code)) = v_code
     limit 1;
    if v_stage_id is null then raise exception 'Stage invite code was not found'; end if;
  end if;

  -- Save the authoritative account details first, in the same transaction.
  update public.vuka_profiles
     set full_name = v_name, phone = v_phone
   where user_id = v_uid;

  -- Repeated registration from the same account updates the real data, not a
  -- hard-coded sample identity.
  select driver_id, stage_id into v_existing_id, v_existing_stage_id
    from public.vuka_driver_profiles
   where user_id = v_uid
   for update;

  if v_existing_id is not null then
    if v_stage_id is not null and v_existing_stage_id is not null and v_existing_stage_id <> v_stage_id then
      raise exception 'This driver is already linked to another Stage';
    end if;
    update public.vuka_driver_profiles
       set full_name = v_name,
           bike_number = v_bike,
           phone_number = v_phone,
           stage_id = coalesce(v_stage_id, stage_id),
           stage_name = coalesce(v_stage_name, stage_name, 'Independent Driver'),
           verification_status = 'active',
           updated_at = now()
     where driver_id = v_existing_id;
    insert into public.vuka_savings(user_id, goal_amount)
    values (v_uid, 150000) on conflict (user_id) do nothing;
    return jsonb_build_object(
      'driver_id', v_existing_id,
      'stage_id', coalesce(v_stage_id, v_existing_stage_id),
      'stage_name', coalesce(v_stage_name, 'Independent Driver'),
      'verification_status', 'active',
      'joined_stage', v_stage_id is not null
    );
  end if;

  -- Optional legacy placeholder claim by Driver ID + bike number.
  if nullif(trim(coalesce(p_driver_id, '')), '') is not null then
    if upper(trim(p_driver_id)) !~ '^VK-[A-Z]{3}-[0-9]{4}$' then raise exception 'Invalid VUKA Driver ID'; end if;
    select driver_id, user_id, stage_id into v_existing_id, v_existing_user, v_existing_stage_id
      from public.vuka_driver_profiles
     where driver_id = upper(trim(p_driver_id))
       and upper(bike_number) = v_bike
     for update;
  else
    select driver_id, user_id, stage_id into v_existing_id, v_existing_user, v_existing_stage_id
      from public.vuka_driver_profiles
     where upper(bike_number) = v_bike
     for update;
  end if;

  if v_existing_id is not null and v_existing_user is not null and v_existing_user <> v_uid then
    raise exception 'This bike number is already registered to another VUKA account';
  end if;
  if v_existing_id is not null and v_existing_user is null then
    if v_stage_id is not null and v_existing_stage_id is not null and v_existing_stage_id <> v_stage_id then
      raise exception 'This bike is already listed under another Stage';
    end if;
    update public.vuka_driver_profiles
       set user_id = v_uid,
           full_name = v_name,
           bike_number = v_bike,
           phone_number = v_phone,
           stage_id = coalesce(v_stage_id, stage_id),
           stage_name = coalesce(v_stage_name, stage_name, 'Independent Driver'),
           verification_status = 'active',
           updated_at = now()
     where driver_id = v_existing_id;
    v_driver_id := v_existing_id;
  else
    loop
      v_driver_id := 'VK-NBO-' || lpad((floor(random() * 9000) + 1000)::integer::text, 4, '0');
      exit when not exists (select 1 from public.vuka_driver_profiles where driver_id = v_driver_id);
    end loop;

    insert into public.vuka_driver_profiles (
      driver_id, user_id, full_name, bike_number, phone_number,
      stage_id, stage_name, incident_free_rides, verification_status, is_demo
    ) values (
      v_driver_id, v_uid, v_name, v_bike, v_phone,
      v_stage_id, coalesce(v_stage_name, 'Independent Driver'), 0, 'active', v_is_demo
    );
  end if;

  insert into public.vuka_savings(user_id, goal_amount)
  values (v_uid, 150000) on conflict (user_id) do nothing;

  return jsonb_build_object(
    'driver_id', v_driver_id,
    'stage_id', v_stage_id,
    'stage_name', coalesce(v_stage_name, 'Independent Driver'),
    'verification_status', 'active',
    'joined_stage', v_stage_id is not null,
    'full_name', v_name,
    'bike_number', v_bike,
    'phone_number', v_phone
  );
end;
$$;

revoke all on function public.vuka_quick_register_driver(text, boolean, text, text, text, text) from public, anon;
grant execute on function public.vuka_quick_register_driver(text, boolean, text, text, text, text) to authenticated;

-- 4) RLS: Lead can read only drivers in their own Stage and the rides for
-- those drivers. Driver owners can still read their own records.
alter table public.vuka_profiles enable row level security;
alter table public.vuka_stages enable row level security;
alter table public.vuka_driver_profiles enable row level security;
alter table public.vuka_rides enable row level security;

drop policy if exists vuka_profiles_read_own on public.vuka_profiles;
create policy vuka_profiles_read_own
  on public.vuka_profiles for select to authenticated
  using (user_id = auth.uid());

drop policy if exists vuka_stages_read_chairman on public.vuka_stages;
create policy vuka_stages_read_chairman
  on public.vuka_stages for select to authenticated
  using (chairman_id = auth.uid());

drop policy if exists vuka_driver_profiles_read_owner on public.vuka_driver_profiles;
create policy vuka_driver_profiles_read_owner
  on public.vuka_driver_profiles for select to authenticated
  using (user_id = auth.uid());

drop policy if exists vuka_driver_profiles_read_chairman_stage on public.vuka_driver_profiles;
create policy vuka_driver_profiles_read_chairman_stage
  on public.vuka_driver_profiles for select to authenticated
  using (
    exists (
      select 1 from public.vuka_stages s
       where s.id = vuka_driver_profiles.stage_id
         and s.chairman_id = auth.uid()
    )
  );

drop policy if exists vuka_rides_read_participants on public.vuka_rides;
create policy vuka_rides_read_participants
  on public.vuka_rides for select to authenticated
  using (
    passenger_user_id = auth.uid()
    or exists (
      select 1 from public.vuka_driver_profiles d
       where d.driver_id = vuka_rides.driver_id
         and d.user_id = auth.uid()
    )
    or exists (
      select 1
        from public.vuka_driver_profiles d
        join public.vuka_stages s on s.id = d.stage_id
       where d.driver_id = vuka_rides.driver_id
         and s.chairman_id = auth.uid()
    )
  );

grant select on public.vuka_profiles, public.vuka_stages,
  public.vuka_driver_profiles, public.vuka_rides to authenticated;

notify pgrst, 'reload schema';
commit;

-- SECURITY NOTE:
-- A localStorage shared-db is only a same-origin, same-browser fallback.
-- It is not a substitute for Supabase or a secure cross-device database.
-- Production registration and Lead roster synchronization use the RPC/RLS
-- rules above; do not grant anon direct table writes.
