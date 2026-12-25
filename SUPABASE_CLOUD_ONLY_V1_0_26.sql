-- ============================================================================
-- VUKA v1.0.26 — CLOUD-ONLY DATA + ID/PIN AUTH MIGRATION
-- Canonical business tables: stages, drivers, rides, ledger_entries.
-- Supabase Auth tokens remain in browser IndexedDB; business data never does.
-- Run once in Supabase Dashboard > SQL Editor. Safe to re-run.
-- This migration keeps existing vuka_profiles and vuka_savings as account
-- preference tables; legacy vuka_* operational tables are no longer used.
-- ============================================================================
begin;

-- gen_random_uuid() is built into supported Supabase PostgreSQL versions.

-- 1. Account profile remains cloud-side and provides role/language/contact.
create table if not exists public.vuka_profiles (
  user_id uuid primary key references auth.users(id) on delete cascade,
  email text not null default '',
  full_name text not null default 'VUKA User',
  phone text,
  role text not null default 'passenger' check (role in ('passenger','driver','chairman')),
  language text not null default 'en' check (language in ('en','sw')),
  eco_mode boolean not null default false,
  emergency_whatsapp text,
  created_at timestamptz not null default now()
);
alter table public.vuka_profiles add column if not exists email text not null default '';
alter table public.vuka_profiles add column if not exists full_name text not null default 'VUKA User';
alter table public.vuka_profiles add column if not exists phone text;
alter table public.vuka_profiles add column if not exists role text not null default 'passenger';
alter table public.vuka_profiles add column if not exists created_at timestamptz not null default now();
alter table public.vuka_profiles add column if not exists emergency_whatsapp text;
alter table public.vuka_profiles add column if not exists language text not null default 'en';
alter table public.vuka_profiles add column if not exists eco_mode boolean not null default false;

-- Passenger guest sessions use anonymous Supabase sign-ups. Driver and Lead
-- registrations use VUKA ID + PIN through the Edge Function. No SMS or email is sent.
-- The browser keeps Auth refresh/access tokens only in IndexedDB; no business data is stored there. The
-- protected profile row is the database authorization source; RLS scopes auth.uid().
create or replace function public.vuka_handle_new_auth_user()
returns trigger
language plpgsql
security definer
set search_path = public, auth, pg_temp
as $$
declare v_role text;
begin
  v_role := lower(coalesce(new.raw_user_meta_data ->> 'role', 'passenger'));
  if v_role not in ('passenger','driver','chairman') then v_role := 'passenger'; end if;
  insert into public.vuka_profiles(user_id,email,full_name,phone,role)
  values (
    new.id,
    coalesce(new.email,''),
    coalesce(nullif(trim(new.raw_user_meta_data ->> 'full_name'),''),'VUKA User'),
    nullif(trim(new.raw_user_meta_data ->> 'phone'),''),
    v_role
  )
  on conflict(user_id) do update set
    email=excluded.email,
    full_name=excluded.full_name,
    phone=coalesce(excluded.phone,public.vuka_profiles.phone),
    role=excluded.role;
  return new;
end;
$$;
drop trigger if exists vuka_auth_user_created on auth.users;
create trigger vuka_auth_user_created after insert on auth.users
for each row execute function public.vuka_handle_new_auth_user();

-- 2. Canonical Stage, Driver, Ride and Driver Ledger records.
create table if not exists public.stages (
  id uuid primary key default gen_random_uuid(),
  invite_code text not null unique,
  lead_code text unique,
  stage_name text not null,
  chairman_name text not null,
  phone text,
  chairman_user_id uuid not null unique references auth.users(id) on delete cascade,
  created_at timestamptz not null default now()
);
create unique index if not exists stages_invite_code_upper_uq
  on public.stages(upper(trim(invite_code)));
create index if not exists stages_chairman_user_idx on public.stages(chairman_user_id);
alter table public.stages alter column phone drop not null;
alter table public.stages add column if not exists lead_code text;
-- Assign each existing Stage a separate, private Lead ID. This is deliberately
-- different from invite_code, which is shared with drivers.
do $vuka_assign_lead_codes$
declare v_row record; v_code text;
begin
  for v_row in select id from public.stages where lead_code is null loop
    loop
      v_code:='VL-NBO-'||upper(substr(replace(gen_random_uuid()::text,'-',''),1,6));
      exit when not exists(select 1 from public.stages where upper(lead_code)=v_code);
    end loop;
    update public.stages set lead_code=v_code where id=v_row.id;
  end loop;
end;
$vuka_assign_lead_codes$;
create unique index if not exists stages_lead_code_upper_uq on public.stages(upper(trim(lead_code)));

create table if not exists public.drivers (
  id uuid primary key default gen_random_uuid(),
  driver_code text not null unique,
  user_id uuid unique references auth.users(id) on delete set null,
  full_name text not null,
  bike_number text not null,
  phone text,
  stage_id uuid references public.stages(id) on delete set null,
  stage_name text not null default 'Independent Driver',
  status text not null default 'ACTIVE' check (status in ('ACTIVE','VERIFIED','PENDING','SUSPENDED')),
  incident_free_rides integer not null default 0 check (incident_free_rides >= 0),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create unique index if not exists drivers_bike_number_upper_uq
  on public.drivers(upper(trim(bike_number)));
create index if not exists drivers_stage_created_idx on public.drivers(stage_id,created_at);
create index if not exists drivers_user_idx on public.drivers(user_id);

create table if not exists public.rides (
  id uuid primary key default gen_random_uuid(),
  driver_id uuid not null references public.drivers(id) on delete restrict,
  stage_id uuid references public.stages(id) on delete set null,
  fare numeric(12,2) not null default 0 check (fare >= 0),
  payment_method text check (payment_method in ('Cash','M-Pesa')),
  status text not null default 'in_progress' check (status in ('in_progress','completed','cancelled')),
  passenger_user_id uuid references auth.users(id) on delete set null,
  pickup_name text not null default 'Local pickup',
  destination_name text not null default 'Local destination',
  pickup_lat double precision,
  pickup_lon double precision,
  destination_lat double precision,
  destination_lon double precision,
  distance_km numeric(10,3) not null default 0 check (distance_km >= 0),
  passenger_rating text check (passenger_rating in ('Good','Bad')),
  payment_confirmed boolean not null default false,
  smart_meter boolean not null default false,
  completed_at timestamptz,
  created_at timestamptz not null default now()
);
create index if not exists rides_driver_created_idx on public.rides(driver_id,created_at desc);
create index if not exists rides_stage_created_idx on public.rides(stage_id,created_at desc);
create index if not exists rides_passenger_created_idx on public.rides(passenger_user_id,created_at desc);

create table if not exists public.ledger_entries (
  id uuid primary key default gen_random_uuid(),
  driver_id uuid not null references public.drivers(id) on delete cascade,
  type text not null check (type in ('INCOME','EXPENSE','SAVING')),
  category text not null,
  amount numeric(12,2) not null check (amount > 0),
  note text not null default '',
  ride_id uuid unique references public.rides(id) on delete set null,
  created_at timestamptz not null default now()
);
create index if not exists ledger_driver_created_idx on public.ledger_entries(driver_id,created_at desc);

-- Keep the existing savings goal/balance in Supabase (never on this device).
create table if not exists public.vuka_savings (
  user_id uuid primary key references auth.users(id) on delete cascade,
  goal_amount numeric(12,2) not null default 150000 check (goal_amount > 0),
  balance numeric(12,2) not null default 0 check (balance >= 0),
  updated_at timestamptz not null default now()
);
alter table public.vuka_savings add column if not exists goal_amount numeric(12,2) not null default 150000;
alter table public.vuka_savings add column if not exists balance numeric(12,2) not null default 0;
alter table public.vuka_savings add column if not exists updated_at timestamptz not null default now();

-- 2B. One-time, idempotent migration of existing CLOUD records from vuka_*.
-- Browser-only data is intentionally not read or copied here.
-- Legacy tables remain for audit/rollback; demo driver rows are excluded.
do $vuka_cloud_legacy_copy$
begin
  if to_regclass('public.vuka_stages') is not null then
    execute $copy_stages$
      insert into public.stages(
        id,invite_code,stage_name,chairman_name,phone,chairman_user_id,created_at
      )
      select
        os.id,trim(os.invite_code),trim(os.stage_name),
        coalesce(nullif(trim(p.full_name),''),'VUKA Lead'),
        coalesce(p.phone,''),os.chairman_id,coalesce(os.created_at,now())
      from public.vuka_stages os
      left join public.vuka_profiles p on p.user_id=os.chairman_id
      where os.chairman_id is not null
        and nullif(trim(os.invite_code),'') is not null
        and length(trim(coalesce(os.stage_name,''))) between 3 and 100
        and exists(select 1 from auth.users au where au.id=os.chairman_id)
      on conflict do nothing
    $copy_stages$;
  end if;

  if to_regclass('public.vuka_driver_profiles') is not null then
    execute $copy_drivers$
      insert into public.drivers(
        driver_code,user_id,full_name,bike_number,phone,stage_id,stage_name,
        status,incident_free_rides,created_at,updated_at
      )
      select
        d.driver_id,
        case when au.id is not null then d.user_id else null end,
        coalesce(nullif(trim(d.full_name),''),'VUKA Driver'),
        upper(trim(d.bike_number)),
        coalesce(nullif(to_jsonb(d)->>'phone_number',''),p.phone),
        s.id,
        coalesce(nullif(trim(d.stage_name),''),s.stage_name,'Independent Driver'),
        case lower(coalesce(to_jsonb(d)->>'verification_status','active'))
          when 'suspended' then 'SUSPENDED'
          when 'pending' then 'PENDING'
          else case when s.id is not null then 'VERIFIED' else 'ACTIVE' end
        end,
        greatest(coalesce(d.incident_free_rides,0),0),coalesce(d.created_at,now()),
        coalesce(nullif(to_jsonb(d)->>'updated_at','')::timestamptz,d.created_at,now())
      from public.vuka_driver_profiles d
      left join auth.users au on au.id=d.user_id
      left join public.vuka_profiles p on p.user_id=d.user_id
      left join public.stages s on s.id=d.stage_id
      where coalesce(lower(to_jsonb(d)->>'is_demo'),'false') not in ('true','1','yes')
        and d.driver_id ~ '^VK-[A-Z]{3}-[0-9]{4}$'
        and length(trim(coalesce(d.bike_number,''))) between 3 and 30
      on conflict do nothing
    $copy_drivers$;
  end if;

  if to_regclass('public.vuka_rides') is not null then
    execute $copy_rides$
      insert into public.rides(
        id,driver_id,stage_id,passenger_user_id,pickup_name,destination_name,
        pickup_lat,pickup_lon,destination_lat,destination_lon,distance_km,fare,
        status,payment_method,payment_confirmed,passenger_rating,smart_meter,
        completed_at,created_at
      )
      select
        r.id,d.id,d.stage_id,
        case when au.id is not null then r.passenger_user_id else null end,
        coalesce(nullif(r.pickup_name,''),'Local pickup'),coalesce(nullif(r.destination_name,''),'Local destination'),
        nullif(to_jsonb(r)->>'pickup_lat','')::double precision,
        nullif(to_jsonb(r)->>'pickup_lon','')::double precision,
        nullif(to_jsonb(r)->>'destination_lat','')::double precision,
        nullif(to_jsonb(r)->>'destination_lon','')::double precision,
        greatest(coalesce(r.distance_km,0),0),greatest(coalesce(r.fare_kes,0),0),
        case when lower(coalesce(r.status,'completed')) in ('in_progress','completed','cancelled')
          then lower(coalesce(r.status,'completed')) else 'completed' end,
        case when r.payment_method in ('Cash','M-Pesa') then r.payment_method else null end,
        coalesce(r.payment_confirmed,false),
        case when to_jsonb(r)->>'passenger_rating' in ('Good','Bad') then to_jsonb(r)->>'passenger_rating' else null end,
        coalesce(nullif(to_jsonb(r)->>'smart_meter','')::boolean,false),
        r.completed_at,coalesce(r.created_at,now())
      from public.vuka_rides r
      join public.drivers d on d.driver_code=r.driver_id
      left join auth.users au on au.id=r.passenger_user_id
      on conflict do nothing
    $copy_rides$;
  end if;

  if to_regclass('public.vuka_ledger_entries') is not null then
    execute $copy_ledger$
      insert into public.ledger_entries(
        id,driver_id,type,category,amount,note,ride_id,created_at
      )
      select
        e.id,d.id,upper(e.entry_type),
        coalesce(nullif(trim(e.category),''),'other'),e.amount,coalesce(e.note,''),
        case when cr.id is not null then e.ride_id else null end,coalesce(e.created_at,now())
      from public.vuka_ledger_entries e
      join public.drivers d on d.user_id=e.user_id
      left join public.rides cr on cr.id=e.ride_id
      where lower(e.entry_type) in ('income','expense','saving')
        and e.amount>0
      on conflict do nothing
    $copy_ledger$;
  end if;
end;
$vuka_cloud_legacy_copy$;

-- Clear all earlier policies on these managed tables before applying this
-- version's least-privilege policies. PostgreSQL combines permissive policies
-- with OR, so leaving an old broad policy would silently weaken the new rules.
do $vuka_clear_managed_policies$
declare pol record;
begin
  for pol in
    select schemaname,tablename,policyname
      from pg_policies
     where schemaname='public'
       and tablename in ('stages','drivers','rides','ledger_entries','vuka_profiles','vuka_savings')
  loop
    execute format('drop policy if exists %I on %I.%I',pol.policyname,pol.schemaname,pol.tablename);
  end loop;
end;
$vuka_clear_managed_policies$;

-- 3. Row Level Security: a Driver sees their own records; a Lead sees only
-- their own Stage's drivers and rides; personal ledger entries stay private.
alter table public.stages enable row level security;
alter table public.drivers enable row level security;
alter table public.rides enable row level security;
alter table public.ledger_entries enable row level security;
alter table public.vuka_profiles enable row level security;
alter table public.vuka_savings enable row level security;

drop policy if exists stages_owner_select_v1025 on public.stages;
create policy stages_owner_select_v1025 on public.stages for select to authenticated
  using (chairman_user_id=auth.uid());
drop policy if exists drivers_self_or_lead_select_v1025 on public.drivers;
create policy drivers_self_or_lead_select_v1025 on public.drivers for select to authenticated
  using (
    user_id=auth.uid() or exists(
      select 1 from public.stages s where s.id=drivers.stage_id and s.chairman_user_id=auth.uid()
    )
  );
drop policy if exists rides_participant_select_v1025 on public.rides;
create policy rides_participant_select_v1025 on public.rides for select to authenticated
  using (
    passenger_user_id=auth.uid() or exists(
      select 1 from public.drivers d where d.id=rides.driver_id and d.user_id=auth.uid()
    ) or exists(
      select 1 from public.stages s where s.id=rides.stage_id and s.chairman_user_id=auth.uid()
    )
  );
drop policy if exists ledger_driver_select_v1025 on public.ledger_entries;
create policy ledger_driver_select_v1025 on public.ledger_entries for select to authenticated
  using (exists(select 1 from public.drivers d where d.id=ledger_entries.driver_id and d.user_id=auth.uid()));
drop policy if exists profiles_owner_select_v1025 on public.vuka_profiles;
create policy profiles_owner_select_v1025 on public.vuka_profiles for select to authenticated using(user_id=auth.uid());
drop policy if exists savings_owner_select_v1025 on public.vuka_savings;
create policy savings_owner_select_v1025 on public.vuka_savings for select to authenticated using(user_id=auth.uid());

-- Authenticated-only minimal QR registry. It intentionally contains no phone or auth UUID.
create or replace view public.vuka_cloud_public_driver_registry
with (security_barrier=true) as
select driver_code as driver_id,full_name,bike_number,stage_name,incident_free_rides,
       case when status in ('ACTIVE','VERIFIED') then 'active' else lower(status) end as verification_status,
       id as driver_uuid
from public.drivers where status in ('ACTIVE','VERIFIED');

-- 4. Automatic ride income: each completed trip creates one cloud ledger entry.
create or replace function public.vuka_cloud_ride_completed_trigger()
returns trigger language plpgsql security definer
set search_path=public,pg_temp as $$
declare v_process boolean := false;
begin
  if tg_op='INSERT' then
    v_process := (new.status='completed');
  elsif tg_op='UPDATE' then
    v_process := (new.status='completed' and old.status is distinct from 'completed');
  end if;
  if v_process then
    insert into public.ledger_entries(driver_id,type,category,amount,note,ride_id,created_at)
    values(new.driver_id,'INCOME','ride_income',greatest(new.fare,1),'Ride fare',new.id,new.created_at)
    on conflict(ride_id) do nothing;
    update public.drivers
       set incident_free_rides=incident_free_rides + case when new.passenger_rating='Bad' then 0 else 1 end,
           updated_at=now()
     where id=new.driver_id;
  end if;
  return new;
end; $$;
drop trigger if exists vuka_cloud_ride_completed on public.rides;
create trigger vuka_cloud_ride_completed after insert or update of status on public.rides
for each row execute function public.vuka_cloud_ride_completed_trigger();

-- 4B. Legacy anonymous accounts can be upgraded in-place by the VUKA Edge
-- Function after validating the current access token. The function never asks
-- for an SMS code or sends an email; see supabase/functions/vuka-auth.

-- 5. Account/profile RPCs.
create or replace function public.vuka_cloud_update_own_profile(p_full_name text,p_phone_number text default null)
returns jsonb language plpgsql security definer set search_path=public,auth,pg_temp as $$
declare v_name text:=trim(coalesce(p_full_name,'')); v_phone text:=nullif(trim(coalesce(p_phone_number,'')),'');
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if length(v_name) not between 2 and 100 then raise exception 'Enter a valid full name'; end if;
  if v_phone is not null and length(regexp_replace(v_phone,'[^0-9]','','g')) not between 8 and 15 then raise exception 'Enter a valid phone number'; end if;
  update public.vuka_profiles set full_name=v_name,phone=v_phone where user_id=auth.uid();
  if not found then raise exception 'VUKA profile not found'; end if;
  return jsonb_build_object('saved',true,'full_name',v_name,'phone',v_phone);
end; $$;

create or replace function public.vuka_cloud_update_settings(p_language text,p_eco_mode boolean)
returns void language plpgsql security definer set search_path=public,auth,pg_temp as $$
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if p_language not in ('en','sw') then raise exception 'Invalid language'; end if;
  update public.vuka_profiles set language=p_language,eco_mode=coalesce(p_eco_mode,false) where user_id=auth.uid();
  if not found then raise exception 'VUKA profile not found'; end if;
end; $$;

create or replace function public.vuka_cloud_update_passenger_emergency_contact(p_emergency_whatsapp text)
returns void language plpgsql security definer set search_path=public,auth,pg_temp as $$
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  update public.vuka_profiles set emergency_whatsapp=nullif(trim(p_emergency_whatsapp),'') where user_id=auth.uid() and role='passenger';
  if not found then raise exception 'Passenger profile not found'; end if;
end; $$;

-- 6. Lead Stage creation. The invite lookup and insert happen only in Postgres.
create or replace function public.vuka_cloud_create_stage(p_stage_name text,p_chairman_name text,p_phone text default null,p_invite_code text default null)
returns jsonb language plpgsql security definer set search_path=public,auth,pg_temp as $$
declare v_uid uuid:=auth.uid(); v_stage public.stages; v_code text; v_lead_code text;
begin
  if v_uid is null then raise exception 'Authentication required'; end if;
  if not exists(select 1 from public.vuka_profiles where user_id=v_uid and role='chairman') then raise exception 'Lead role is required'; end if;
  if length(trim(coalesce(p_stage_name,''))) not between 3 and 100 then raise exception 'Enter a valid Stage name'; end if;
  if length(trim(coalesce(p_chairman_name,''))) not between 2 and 100 then raise exception 'Enter the Lead name'; end if;
  if nullif(trim(coalesce(p_phone,'')),'') is not null and length(regexp_replace(p_phone,'[^0-9]','','g')) not between 8 and 15 then raise exception 'Enter a valid contact number'; end if;
  select * into v_stage from public.stages where chairman_user_id=v_uid for update;
  if found then
    if nullif(v_stage.lead_code,'') is null then
      loop
        v_lead_code:='VL-NBO-'||upper(substr(replace(gen_random_uuid()::text,'-',''),1,6));
        exit when not exists(select 1 from public.stages where upper(lead_code)=v_lead_code);
      end loop;
    else v_lead_code:=v_stage.lead_code; end if;
    update public.stages set stage_name=trim(p_stage_name),chairman_name=trim(p_chairman_name),
      phone=nullif(trim(coalesce(p_phone,'')),''),lead_code=v_lead_code
     where id=v_stage.id returning * into v_stage;
  else
    loop
      v_code:='STAGE-'||upper(substr(replace(gen_random_uuid()::text,'-',''),1,6));
      exit when not exists(select 1 from public.stages where upper(trim(invite_code))=v_code);
    end loop;
    loop
      v_lead_code:='VL-NBO-'||upper(substr(replace(gen_random_uuid()::text,'-',''),1,6));
      exit when not exists(select 1 from public.stages where upper(lead_code)=v_lead_code);
    end loop;
    insert into public.stages(chairman_user_id,invite_code,lead_code,stage_name,chairman_name,phone)
    values(v_uid,v_code,v_lead_code,trim(p_stage_name),trim(p_chairman_name),nullif(trim(coalesce(p_phone,'')),'')) returning * into v_stage;
  end if;
  update public.vuka_profiles set full_name=trim(p_chairman_name),phone=nullif(trim(coalesce(p_phone,'')),'') where user_id=v_uid;
  return to_jsonb(v_stage);
end; $$;

-- 7. Driver registration. A valid uppercase/trimmed Stage code is looked up
-- in this transaction. No browser cache or device-local Stage lookup exists.
create or replace function public.vuka_cloud_register_driver(
  p_full_name text,p_bike_number text,p_phone text,p_invite_code text default null,p_driver_id text default null
)
returns jsonb language plpgsql security definer set search_path=public,auth,pg_temp as $$
declare
  v_uid uuid:=auth.uid(); v_name text:=trim(coalesce(p_full_name,''));
  v_bike text:=upper(trim(coalesce(p_bike_number,''))); v_phone text:=nullif(trim(coalesce(p_phone,'')), '');
  v_invite text:=nullif(upper(trim(coalesce(p_invite_code,''))), '');
  v_stage public.stages; v_driver public.drivers; v_code text; v_existing public.drivers; v_old_uid uuid;
begin
  if v_uid is null then raise exception 'Authentication required'; end if;
  if not exists(select 1 from public.vuka_profiles where user_id=v_uid and role='driver') then raise exception 'A VUKA Driver account is required'; end if;
  if length(v_name) not between 2 and 100 then raise exception 'Enter your full name'; end if;
  if length(v_bike) not between 3 and 30 then raise exception 'Enter a valid bike registration number'; end if;
  if v_phone is not null and length(regexp_replace(v_phone,'[^0-9]','','g')) not between 8 and 15 then raise exception 'Enter a valid phone number'; end if;
  if v_invite is not null then
    select * into v_stage from public.stages where upper(trim(invite_code))=v_invite limit 1;
    if not found then raise exception 'Stage invite code was not found in Supabase Cloud'; end if;
  end if;
  select * into v_existing from public.drivers where user_id=v_uid for update;
  if not found and nullif(trim(coalesce(p_driver_id,'')),'') is not null then
    select * into v_existing from public.drivers
      where upper(driver_code)=upper(trim(p_driver_id)) and upper(trim(bike_number))=v_bike
        and (user_id is null or exists(select 1 from auth.users au where au.id=drivers.user_id and coalesce(au.is_anonymous,false)=true))
      for update;
    if not found then raise exception 'Driver ID and bike number do not match the Cloud registry'; end if;
  elsif not found and v_stage.id is not null then
    select * into v_existing from public.drivers
      where stage_id=v_stage.id and upper(trim(bike_number))=v_bike and user_id is null and status='PENDING'
      order by created_at asc limit 1 for update;
  elsif not found and v_invite is null then
    select * into v_existing from public.drivers
      where upper(trim(bike_number))=v_bike and user_id is null and status='PENDING'
      order by created_at asc limit 1 for update;
    if found then
      raise exception 'This bike is already listed under a Stage. Enter the Stage invite code to join it';
    end if;
  end if;
  if v_existing.id is not null then
    if v_stage.id is not null and v_existing.stage_id is not null and v_existing.stage_id<>v_stage.id then raise exception 'This driver is already linked to another Stage'; end if;
    v_old_uid:=v_existing.user_id;
    update public.drivers set user_id=v_uid,full_name=v_name,bike_number=v_bike,phone=coalesce(v_phone,phone),
      stage_id=coalesce(v_stage.id,stage_id),stage_name=case when v_stage.id is not null then v_stage.stage_name else stage_name end,
      status=case when coalesce(v_stage.id,v_existing.stage_id) is not null then 'VERIFIED' else 'ACTIVE' end,updated_at=now()
      where id=v_existing.id returning * into v_driver;
  else
    loop
      v_code:='VK-NBO-'||lpad((floor(random()*9000)+1000)::int::text,4,'0');
      exit when not exists(select 1 from public.drivers where driver_code=v_code);
    end loop;
    insert into public.drivers(user_id,driver_code,full_name,bike_number,phone,stage_id,stage_name,status)
    values(v_uid,v_code,v_name,v_bike,v_phone,v_stage.id,coalesce(v_stage.stage_name,'Independent Driver'),case when v_stage.id is null then 'ACTIVE' else 'VERIFIED' end)
    returning * into v_driver;
  end if;
  update public.vuka_profiles set full_name=v_name,phone=coalesce(v_phone,phone) where user_id=v_uid;
  if v_old_uid is not null and v_old_uid<>v_uid and exists(select 1 from auth.users where id=v_old_uid and coalesce(is_anonymous,false)=true) then
    if exists(select 1 from public.vuka_savings where user_id=v_old_uid) then
      insert into public.vuka_savings(user_id,goal_amount,balance,updated_at)
      select v_uid,goal_amount,balance,now() from public.vuka_savings where user_id=v_old_uid
      on conflict(user_id) do update set goal_amount=excluded.goal_amount,balance=public.vuka_savings.balance+excluded.balance,updated_at=now();
      delete from public.vuka_savings where user_id=v_old_uid;
    end if;
  end if;
  insert into public.vuka_savings(user_id) values(v_uid) on conflict(user_id) do nothing;
  return to_jsonb(v_driver);
end; $$;

-- 8. Lead roster functions. Added members begin as PENDING until the driver
-- registers and joins with their own account/Stage invite code.
create or replace function public.vuka_cloud_add_stage_member(p_full_name text,p_bike_number text)
returns jsonb language plpgsql security definer set search_path=public,auth,pg_temp as $$
declare v_uid uuid:=auth.uid(); v_stage public.stages; v_driver public.drivers; v_code text;
begin
  if v_uid is null or not exists(select 1 from public.vuka_profiles where user_id=v_uid and role='chairman') then
    raise exception 'Chairman role is required';
  end if;
  select * into v_stage from public.stages where chairman_user_id=v_uid;
  if not found then raise exception 'Chairman Stage not found'; end if;
  if length(trim(coalesce(p_full_name,''))) not between 2 and 100 then raise exception 'Enter a valid member name'; end if;
  if length(trim(coalesce(p_bike_number,''))) not between 3 and 30 then raise exception 'Enter a valid bike number'; end if;
  loop
    v_code:='VK-NBO-'||lpad((floor(random()*9000)+1000)::int::text,4,'0');
    exit when not exists(select 1 from public.drivers where driver_code=v_code);
  end loop;
  insert into public.drivers(driver_code,full_name,bike_number,stage_id,stage_name,status)
  values(v_code,trim(p_full_name),upper(trim(p_bike_number)),v_stage.id,v_stage.stage_name,'PENDING') returning * into v_driver;
  return to_jsonb(v_driver);
end; $$;

create or replace function public.vuka_cloud_update_member_status(p_driver_id text,p_status text)
returns void language plpgsql security definer set search_path=public,auth,pg_temp as $$
declare v_status text:=upper(trim(coalesce(p_status,'')));
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if v_status not in ('ACTIVE','PENDING','SUSPENDED','VERIFIED') then raise exception 'Invalid member status'; end if;
  update public.drivers d set status=v_status,updated_at=now()
   where d.driver_code=upper(trim(p_driver_id))
     and exists(select 1 from public.stages s where s.id=d.stage_id and s.chairman_user_id=auth.uid());
  if not found then raise exception 'Member not found in your Stage'; end if;
end; $$;

-- 9. Driver rides and ledger. Ride income is added by the completion trigger.
create or replace function public.vuka_cloud_record_driver_ride(p_fare numeric,p_payment_method text)
returns uuid language plpgsql security definer set search_path=public,auth,pg_temp as $$
declare v_driver public.drivers; v_ride public.rides; v_method text:=case when lower(trim(coalesce(p_payment_method,''))) in ('m-pesa','mpesa') then 'M-Pesa' else 'Cash' end;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into v_driver from public.drivers where user_id=auth.uid() for update;
  if not found then raise exception 'Driver profile not found'; end if;
  if v_driver.status='SUSPENDED' or v_driver.status='PENDING' then raise exception 'Driver account is not active'; end if;
  if coalesce(p_fare,0)<=0 then raise exception 'Ride fare must be greater than zero'; end if;
  insert into public.rides(driver_id,stage_id,fare,payment_method,status,payment_confirmed,pickup_name,destination_name,completed_at)
  values(v_driver.id,v_driver.stage_id,p_fare,v_method,'completed',true,'Driver ledger','Recorded ride',now()) returning * into v_ride;
  return v_ride.id;
end; $$;

create or replace function public.vuka_cloud_record_ledger_entry(p_type text,p_category text,p_amount numeric,p_note text default null)
returns uuid language plpgsql security definer set search_path=public,auth,pg_temp as $$
declare v_driver public.drivers; v_type text:=upper(trim(coalesce(p_type,''))); v_id uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into v_driver from public.drivers where user_id=auth.uid();
  if not found then raise exception 'Driver profile not found'; end if;
  if v_type not in ('INCOME','EXPENSE') then raise exception 'Invalid ledger entry type'; end if;
  if coalesce(p_amount,0)<=0 then raise exception 'Amount must be greater than zero'; end if;
  insert into public.ledger_entries(driver_id,type,category,amount,note)
  values(v_driver.id,v_type,coalesce(nullif(trim(p_category),''),'other'),p_amount,coalesce(p_note,'')) returning id into v_id;
  return v_id;
end; $$;

create or replace function public.vuka_cloud_update_savings_goal(p_goal_amount numeric)
returns void language plpgsql security definer set search_path=public,auth,pg_temp as $$
begin
  if auth.uid() is null or not exists(select 1 from public.vuka_profiles where user_id=auth.uid() and role='driver') then raise exception 'Driver role is required'; end if;
  if coalesce(p_goal_amount,0)<=0 then raise exception 'Savings goal must be greater than zero'; end if;
  insert into public.vuka_savings(user_id,goal_amount) values(auth.uid(),p_goal_amount)
  on conflict(user_id) do update set goal_amount=excluded.goal_amount,updated_at=now();
end; $$;

create or replace function public.vuka_cloud_transfer_to_savings(p_amount numeric)
returns jsonb language plpgsql security definer set search_path=public,auth,pg_temp as $$
declare v_driver public.drivers; v_today timestamptz; v_available numeric; v_amount numeric:=coalesce(p_amount,0); v_balance numeric;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if v_amount<=0 then raise exception 'Savings transfer must be greater than zero'; end if;
  select * into v_driver from public.drivers where user_id=auth.uid();
  if not found then raise exception 'Driver profile not found'; end if;
  v_today:=date_trunc('day',now() at time zone 'Africa/Nairobi') at time zone 'Africa/Nairobi';
  select coalesce(sum(case type when 'INCOME' then amount when 'EXPENSE' then -amount when 'SAVING' then -amount else 0 end),0)
    into v_available from public.ledger_entries where driver_id=v_driver.id and created_at>=v_today;
  if v_amount>greatest(v_available,0) then raise exception 'Savings transfer exceeds today’s available net profit'; end if;
  insert into public.ledger_entries(driver_id,type,category,amount,note) values(v_driver.id,'SAVING','bike_savings',v_amount,'Bike savings transfer');
  insert into public.vuka_savings(user_id,balance) values(auth.uid(),v_amount)
  on conflict(user_id) do update set balance=public.vuka_savings.balance+excluded.balance,updated_at=now();
  select balance into v_balance from public.vuka_savings where user_id=auth.uid();
  return jsonb_build_object('balance',v_balance,'available_today',greatest(v_available-v_amount,0));
end; $$;

create or replace function public.vuka_cloud_delete_ledger_entry(p_entry_id uuid)
returns void language plpgsql security definer set search_path=public,auth,pg_temp as $$
declare v_driver public.drivers; v_row public.ledger_entries;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into v_driver from public.drivers where user_id=auth.uid();
  if not found then raise exception 'Driver profile not found'; end if;
  select * into v_row from public.ledger_entries where id=p_entry_id and driver_id=v_driver.id for update;
  if not found then raise exception 'Transaction not found'; end if;
  if v_row.ride_id is not null then raise exception 'Ride income cannot be deleted from the manual ledger'; end if;
  if v_row.type='SAVING' then
    update public.vuka_savings set balance=greatest(0,balance-v_row.amount),updated_at=now() where user_id=auth.uid();
  end if;
  delete from public.ledger_entries where id=v_row.id;
end; $$;

-- 11. Passenger QR ride functions. Payment remains a direct passenger-to-driver
-- payment confirmation; this SQL does not connect to M-Pesa or any payment API.
create or replace function public.vuka_cloud_start_passenger_ride(
  p_driver_id text,p_pickup_name text,p_destination_name text,p_distance_km numeric,p_fare_kes numeric,
  p_pickup_lat double precision,p_pickup_lon double precision,p_destination_lat double precision,p_destination_lon double precision
)
returns uuid language plpgsql security definer set search_path=public,auth,pg_temp as $$
declare v_driver public.drivers; v_id uuid;
begin
  if auth.uid() is null or not exists(select 1 from public.vuka_profiles where user_id=auth.uid() and role='passenger') then raise exception 'Passenger session required'; end if;
  select * into v_driver from public.drivers where upper(driver_code)=upper(trim(p_driver_id)) and status in ('ACTIVE','VERIFIED');
  if not found then raise exception 'Driver is not active in the VUKA Cloud registry'; end if;
  insert into public.rides(driver_id,stage_id,passenger_user_id,pickup_name,destination_name,distance_km,fare,
    pickup_lat,pickup_lon,destination_lat,destination_lon,status,smart_meter)
  values(v_driver.id,v_driver.stage_id,auth.uid(),coalesce(p_pickup_name,'Local pickup'),coalesce(p_destination_name,'Local destination'),
    greatest(coalesce(p_distance_km,0),0),greatest(coalesce(p_fare_kes,0),0),p_pickup_lat,p_pickup_lon,p_destination_lat,p_destination_lon,'in_progress',false)
  returning id into v_id;
  return v_id;
end; $$;

create or replace function public.vuka_cloud_complete_passenger_ride(p_ride_id uuid,p_payment_method text,p_rating text)
returns void language plpgsql security definer set search_path=public,auth,pg_temp as $$
declare v_method text:=case when lower(trim(coalesce(p_payment_method,''))) in ('m-pesa','mpesa') then 'M-Pesa' else 'Cash' end;
begin
  if auth.uid() is null or not exists(select 1 from public.vuka_profiles where user_id=auth.uid() and role='passenger') then raise exception 'Passenger session required'; end if;
  update public.rides set status='completed',payment_method=v_method,payment_confirmed=true,
    passenger_rating=case when p_rating in ('Good','Bad') then p_rating else null end,completed_at=now()
  where id=p_ride_id and passenger_user_id=auth.uid() and status='in_progress';
  if not found then raise exception 'Active passenger ride not found'; end if;
end; $$;

create or replace function public.vuka_cloud_start_passenger_meter_ride(p_driver_id text,p_pickup_name text,p_pickup_lat double precision,p_pickup_lon double precision)
returns uuid language plpgsql security definer set search_path=public,auth,pg_temp as $$
declare v_driver public.drivers; v_id uuid;
begin
  if auth.uid() is null or not exists(select 1 from public.vuka_profiles where user_id=auth.uid() and role='passenger') then raise exception 'Passenger session required'; end if;
  select * into v_driver from public.drivers where upper(driver_code)=upper(trim(p_driver_id)) and status in ('ACTIVE','VERIFIED');
  if not found then raise exception 'Driver is not active in the VUKA Cloud registry'; end if;
  insert into public.rides(driver_id,stage_id,passenger_user_id,pickup_name,destination_name,pickup_lat,pickup_lon,
    destination_lat,destination_lon,distance_km,fare,status,smart_meter)
  values(v_driver.id,v_driver.stage_id,auth.uid(),coalesce(p_pickup_name,'Current location'),'Street ride (meter)',
    p_pickup_lat,p_pickup_lon,p_pickup_lat,p_pickup_lon,0,50,'in_progress',true)
  returning id into v_id;
  return v_id;
end; $$;

create or replace function public.vuka_cloud_update_passenger_meter(
  p_ride_id uuid,p_distance_km numeric,p_elapsed_seconds integer,p_current_lat double precision,p_current_lon double precision
)
returns numeric language plpgsql security definer set search_path=public,auth,pg_temp as $$
declare v_fare numeric;
begin
  if auth.uid() is null or not exists(select 1 from public.vuka_profiles where user_id=auth.uid() and role='passenger') then raise exception 'Passenger session required'; end if;
  v_fare:=ceil(50+(35*greatest(coalesce(p_distance_km,0),0)));
  update public.rides set distance_km=greatest(coalesce(p_distance_km,0),0),fare=v_fare,
    destination_lat=p_current_lat,destination_lon=p_current_lon
  where id=p_ride_id and passenger_user_id=auth.uid() and status='in_progress' and smart_meter=true;
  if not found then raise exception 'Active GPS meter ride not found'; end if;
  return v_fare;
end; $$;

create or replace function public.vuka_cloud_complete_passenger_meter_ride(
  p_ride_id uuid,p_distance_km numeric,p_elapsed_seconds integer,p_current_lat double precision,p_current_lon double precision,
  p_payment_method text,p_rating text
)
returns numeric language plpgsql security definer set search_path=public,auth,pg_temp as $$
declare v_fare numeric; v_method text:=case when lower(trim(coalesce(p_payment_method,''))) in ('m-pesa','mpesa') then 'M-Pesa' else 'Cash' end;
begin
  if auth.uid() is null or not exists(select 1 from public.vuka_profiles where user_id=auth.uid() and role='passenger') then raise exception 'Passenger session required'; end if;
  v_fare:=ceil(50+(35*greatest(coalesce(p_distance_km,0),0)));
  update public.rides set distance_km=greatest(coalesce(p_distance_km,0),0),fare=v_fare,
    destination_lat=p_current_lat,destination_lon=p_current_lon,status='completed',payment_method=v_method,
    payment_confirmed=true,passenger_rating=case when p_rating in ('Good','Bad') then p_rating else null end,completed_at=now()
  where id=p_ride_id and passenger_user_id=auth.uid() and status='in_progress' and smart_meter=true;
  if not found then raise exception 'Active GPS meter ride not found'; end if;
  return v_fare;
end; $$;

-- Seal the retired vuka_* operational tables and old public registry after the
-- one-time copy. They remain in the database for audit/rollback but cannot be
-- queried or changed by browser clients. New reads use the canonical tables.
do $vuka_seal_legacy_data$
declare obj_name text;
begin
  foreach obj_name in array array['vuka_stages','vuka_driver_profiles','vuka_rides','vuka_ledger_entries'] loop
    if to_regclass('public.'||obj_name) is not null then
      execute format('revoke all on table public.%I from public, anon, authenticated',obj_name);
    end if;
  end loop;
  if to_regclass('public.vuka_public_driver_registry') is not null then
    execute 'revoke all on public.vuka_public_driver_registry from public, anon, authenticated';
  end if;
end;
$vuka_seal_legacy_data$;

-- Retired vuka_* RPCs are revoked so old clients cannot keep writing to the
-- legacy dataset. The vuka_cloud_* functions below are the only live API.
do $vuka_revoke_legacy_rpcs$
declare fn record;
begin
  for fn in
    select p.oid::regprocedure as signature
      from pg_proc p
      join pg_namespace n on n.oid=p.pronamespace
     where n.nspname='public'
       and p.prokind='f'
       and left(p.proname,5)='vuka_'
       and left(p.proname,11)<>'vuka_cloud_'
  loop
    execute format('revoke all on function %s from public, anon, authenticated',fn.signature);
  end loop;
end;
$vuka_revoke_legacy_rpcs$;

-- Public driver registry access is deliberately limited to QR verification data.
revoke all on public.vuka_cloud_public_driver_registry from public,anon,authenticated;
grant select on public.vuka_cloud_public_driver_registry to authenticated;
-- Revoke any inherited/default grants on business tables; re-grant only what
-- authenticated clients need. RLS remains the row-level boundary.
revoke all on public.stages,public.drivers,public.rides,public.ledger_entries,public.vuka_profiles,public.vuka_savings from public,anon,authenticated;
-- RLS-protected reads for each signed-in role.
grant select on public.stages,public.drivers,public.rides,public.ledger_entries,public.vuka_profiles,public.vuka_savings to authenticated;
-- No direct client DML on ledgers: controlled RPCs and the completion trigger write them.

-- Trigger / auth hooks are never exposed as client-callable RPCs.
revoke all on function public.vuka_cloud_ride_completed_trigger() from public,anon,authenticated;
revoke all on function public.vuka_handle_new_auth_user() from public,anon,authenticated;

-- Only authenticated Supabase sessions may execute business RPCs. Passenger
-- guests are authenticated anonymous users; Driver/Lead users are authenticated with Driver ID / Lead ID and an 8-digit PIN.
revoke all on function public.vuka_cloud_update_own_profile(text,text) from public,anon;
revoke all on function public.vuka_cloud_update_settings(text,boolean) from public,anon;
revoke all on function public.vuka_cloud_update_passenger_emergency_contact(text) from public,anon;
revoke all on function public.vuka_cloud_create_stage(text,text,text,text) from public,anon;
revoke all on function public.vuka_cloud_register_driver(text,text,text,text,text) from public,anon;
revoke all on function public.vuka_cloud_add_stage_member(text,text) from public,anon;
revoke all on function public.vuka_cloud_update_member_status(text,text) from public,anon;
revoke all on function public.vuka_cloud_record_driver_ride(numeric,text) from public,anon;
revoke all on function public.vuka_cloud_record_ledger_entry(text,text,numeric,text) from public,anon;
revoke all on function public.vuka_cloud_update_savings_goal(numeric) from public,anon;
revoke all on function public.vuka_cloud_transfer_to_savings(numeric) from public,anon;
revoke all on function public.vuka_cloud_delete_ledger_entry(uuid) from public,anon;
revoke all on function public.vuka_cloud_start_passenger_ride(text,text,text,numeric,numeric,double precision,double precision,double precision,double precision) from public,anon;
revoke all on function public.vuka_cloud_complete_passenger_ride(uuid,text,text) from public,anon;
revoke all on function public.vuka_cloud_start_passenger_meter_ride(text,text,double precision,double precision) from public,anon;
revoke all on function public.vuka_cloud_update_passenger_meter(uuid,numeric,integer,double precision,double precision) from public,anon;
revoke all on function public.vuka_cloud_complete_passenger_meter_ride(uuid,numeric,integer,double precision,double precision,text,text) from public,anon;

grant execute on function public.vuka_cloud_update_own_profile(text,text) to authenticated;
grant execute on function public.vuka_cloud_update_settings(text,boolean) to authenticated;
grant execute on function public.vuka_cloud_update_passenger_emergency_contact(text) to authenticated;
grant execute on function public.vuka_cloud_create_stage(text,text,text,text) to authenticated;
grant execute on function public.vuka_cloud_register_driver(text,text,text,text,text) to authenticated;
grant execute on function public.vuka_cloud_add_stage_member(text,text) to authenticated;
grant execute on function public.vuka_cloud_update_member_status(text,text) to authenticated;
grant execute on function public.vuka_cloud_record_driver_ride(numeric,text) to authenticated;
grant execute on function public.vuka_cloud_record_ledger_entry(text,text,numeric,text) to authenticated;
grant execute on function public.vuka_cloud_update_savings_goal(numeric) to authenticated;
grant execute on function public.vuka_cloud_transfer_to_savings(numeric) to authenticated;
grant execute on function public.vuka_cloud_delete_ledger_entry(uuid) to authenticated;
grant execute on function public.vuka_cloud_start_passenger_ride(text,text,text,numeric,numeric,double precision,double precision,double precision,double precision) to authenticated;
grant execute on function public.vuka_cloud_complete_passenger_ride(uuid,text,text) to authenticated;
grant execute on function public.vuka_cloud_start_passenger_meter_ride(text,text,double precision,double precision) to authenticated;
grant execute on function public.vuka_cloud_update_passenger_meter(uuid,numeric,integer,double precision,double precision) to authenticated;
grant execute on function public.vuka_cloud_complete_passenger_meter_ride(uuid,numeric,integer,double precision,double precision,text,text) to authenticated;

-- 9. One-time recovery code hashes. The clear code is shown once to the user;
-- only an HMAC hash is stored and only the server-side Edge Function can read it.
create table if not exists public.vuka_auth_recovery (
  user_id uuid primary key references auth.users(id) on delete cascade,
  recovery_hash text not null check (length(recovery_hash)=64),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
alter table public.vuka_auth_recovery enable row level security;
revoke all on public.vuka_auth_recovery from public,anon,authenticated;
grant all on public.vuka_auth_recovery to service_role;

-- 10. Cloud-side brute-force protection for ID + PIN login. No raw ID, IP,
-- PIN or contact number is stored here; Edge Function stores HMAC keys only.
create table if not exists public.vuka_auth_login_limits (
  key_hash text primary key,
  failures integer not null default 0 check (failures >= 0),
  window_started_at timestamptz not null default now(),
  locked_until timestamptz,
  updated_at timestamptz not null default now()
);
alter table public.vuka_auth_login_limits enable row level security;
revoke all on public.vuka_auth_login_limits from public,anon,authenticated;
grant all on public.vuka_auth_login_limits to service_role;

create or replace function public.vuka_auth_fail_attempt(p_key_hash text)
returns timestamptz language plpgsql security definer set search_path=public,pg_temp as $$
declare v_row public.vuka_auth_login_limits;
begin
  if length(coalesce(p_key_hash,''))<>64 then raise exception 'Invalid auth rate-limit key'; end if;
  insert into public.vuka_auth_login_limits(key_hash,failures,window_started_at,locked_until,updated_at)
  values(p_key_hash,1,now(),null,now())
  on conflict(key_hash) do update set
    failures=case when public.vuka_auth_login_limits.window_started_at < now()-interval '15 minutes' then 1 else public.vuka_auth_login_limits.failures+1 end,
    window_started_at=case when public.vuka_auth_login_limits.window_started_at < now()-interval '15 minutes' then now() else public.vuka_auth_login_limits.window_started_at end,
    locked_until=case
      when public.vuka_auth_login_limits.locked_until>now() then public.vuka_auth_login_limits.locked_until
      when (case when public.vuka_auth_login_limits.window_started_at < now()-interval '15 minutes' then 1 else public.vuka_auth_login_limits.failures+1 end)>=5 then now()+interval '15 minutes'
      else null end,
    updated_at=now()
  returning * into v_row;
  return v_row.locked_until;
end; $$;
revoke all on function public.vuka_auth_fail_attempt(text) from public,anon,authenticated;
grant execute on function public.vuka_auth_fail_attempt(text) to service_role;

notify pgrst,'reload schema';
commit;
