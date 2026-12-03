-- WoW Forever BiS - profile storage for Supabase.
-- Run once in the Supabase dashboard: SQL Editor -> New query -> paste -> Run.
-- BEFORE running, change the two codes at the bottom (group code + admin code).
--
-- Rules enforced here (the web page cannot get around them):
--   * everyone can read all profiles (name + settings + collected items)
--   * changing a profile needs its 4-digit code; 5 wrong codes lock it for 15 minutes
--   * creating a profile needs the group code
--   * the admin code can set a new code for a profile or delete it
--   * codes are stored as bcrypt hashes and are never readable from the page

create extension if not exists pgcrypto with schema extensions;

create table if not exists public.profiles (
  id          uuid primary key default gen_random_uuid(),
  name        text not null,
  data        jsonb not null default '{}'::jsonb,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  constraint profiles_name_len check (char_length(name) between 1 and 24),
  constraint profiles_data_size check (pg_column_size(data) < 200000)
);
create unique index if not exists profiles_name_unique on public.profiles (lower(name));

create table if not exists public.profile_secrets (
  profile_id   uuid primary key references public.profiles(id) on delete cascade,
  pin_hash     text not null,
  fails        int not null default 0,
  locked_until timestamptz
);

create table if not exists public.bis_settings (
  key        text primary key,      -- 'group' | 'admin'
  value_hash text not null
);

-- access: the page (role anon) may only SELECT profiles; everything else goes through the functions below
alter table public.profiles        enable row level security;
alter table public.profile_secrets enable row level security;
alter table public.bis_settings    enable row level security;
drop policy if exists "profiles are public" on public.profiles;
create policy "profiles are public" on public.profiles for select using (true);
revoke all on public.profiles, public.profile_secrets, public.bis_settings from anon, authenticated;
grant select on public.profiles to anon, authenticated;

-- internal: check a profile code with lockout. Returns 'ok' | 'wrong' | 'locked:<seconds>' | 'not_found'
create or replace function public.bis_verify(p_id uuid, p_pin text) returns text
language plpgsql security definer set search_path = public, extensions as $$
declare s public.profile_secrets%rowtype;
begin
  select * into s from public.profile_secrets where profile_id = p_id for update;
  if not found then return 'not_found'; end if;
  if s.locked_until is not null and s.locked_until > now() then
    return 'locked:' || ceil(extract(epoch from (s.locked_until - now())))::int;
  end if;
  if s.pin_hash = crypt(coalesce(p_pin, ''), s.pin_hash) then
    update public.profile_secrets set fails = 0, locked_until = null where profile_id = p_id;
    return 'ok';
  end if;
  if s.fails + 1 >= 5 then
    update public.profile_secrets set fails = 0, locked_until = now() + interval '15 minutes' where profile_id = p_id;
    return 'locked:900';
  end if;
  update public.profile_secrets set fails = s.fails + 1 where profile_id = p_id;
  return 'wrong';
end $$;

create or replace function public.bis_setting_ok(p_key text, p_value text) returns boolean
language sql security definer set search_path = public, extensions as $$
  select exists (select 1 from public.bis_settings where key = p_key and value_hash = crypt(coalesce(p_value, ''), value_hash));
$$;

create or replace function public.bis_create_profile(group_code text, p_name text, p_pin text, p_data jsonb) returns json
language plpgsql security definer set search_path = public, extensions as $$
declare new_id uuid;
begin
  if not public.bis_setting_ok('group', lower(trim(group_code))) then return json_build_object('status', 'bad_group'); end if;
  if p_name is null or char_length(trim(p_name)) not between 1 and 24 then return json_build_object('status', 'bad_name'); end if;
  if p_pin !~ '^\d{4}$' then return json_build_object('status', 'bad_pin'); end if;
  if exists (select 1 from public.profiles where lower(name) = lower(trim(p_name))) then return json_build_object('status', 'name_taken'); end if;
  insert into public.profiles (name, data) values (trim(p_name), coalesce(p_data, '{}'::jsonb)) returning id into new_id;
  insert into public.profile_secrets (profile_id, pin_hash) values (new_id, crypt(p_pin, gen_salt('bf')));
  return json_build_object('status', 'ok', 'id', new_id);
end $$;

create or replace function public.bis_check_pin(p_id uuid, p_pin text) returns text
language sql security definer set search_path = public, extensions as $$ select public.bis_verify(p_id, p_pin); $$;

create or replace function public.bis_save_profile(p_id uuid, p_pin text, p_data jsonb) returns text
language plpgsql security definer set search_path = public, extensions as $$
declare r text;
begin
  r := public.bis_verify(p_id, p_pin);
  if r <> 'ok' then return r; end if;
  if pg_column_size(p_data) >= 200000 then return 'too_big'; end if;
  update public.profiles set data = coalesce(p_data, '{}'::jsonb), updated_at = now() where id = p_id;
  return 'ok';
end $$;

create or replace function public.bis_rename_profile(p_id uuid, p_pin text, p_name text) returns text
language plpgsql security definer set search_path = public, extensions as $$
declare r text;
begin
  r := public.bis_verify(p_id, p_pin);
  if r <> 'ok' then return r; end if;
  if p_name is null or char_length(trim(p_name)) not between 1 and 24 then return 'bad_name'; end if;
  if exists (select 1 from public.profiles where lower(name) = lower(trim(p_name)) and id <> p_id) then return 'name_taken'; end if;
  update public.profiles set name = trim(p_name), updated_at = now() where id = p_id;
  return 'ok';
end $$;

create or replace function public.bis_admin_reset(admin_code text, p_id uuid, p_new_pin text) returns text
language plpgsql security definer set search_path = public, extensions as $$
begin
  if not public.bis_setting_ok('admin', admin_code) then perform pg_sleep(1); return 'bad_admin'; end if;
  if p_new_pin !~ '^\d{4}$' then return 'bad_pin'; end if;
  update public.profile_secrets set pin_hash = crypt(p_new_pin, gen_salt('bf')), fails = 0, locked_until = null where profile_id = p_id;
  if not found then return 'not_found'; end if;
  return 'ok';
end $$;

create or replace function public.bis_admin_delete(admin_code text, p_id uuid) returns text
language plpgsql security definer set search_path = public, extensions as $$
begin
  if not public.bis_setting_ok('admin', admin_code) then perform pg_sleep(1); return 'bad_admin'; end if;
  delete from public.profiles where id = p_id;
  if not found then return 'not_found'; end if;
  return 'ok';
end $$;

-- only the public functions may be called from the page
revoke all on function public.bis_verify(uuid, text), public.bis_setting_ok(text, text) from public, anon, authenticated;
grant execute on function public.bis_create_profile(text, text, text, jsonb), public.bis_check_pin(uuid, text),
  public.bis_save_profile(uuid, text, jsonb), public.bis_rename_profile(uuid, text, text),
  public.bis_admin_reset(text, uuid, text), public.bis_admin_delete(text, uuid) to anon, authenticated;

-- ===================== CHANGE THESE TWO BEFORE RUNNING =====================
-- group code: what your friends type to create a profile (not case sensitive)
-- admin code: a password of 8+ characters, only for you (reset a forgotten code, delete a profile)
insert into public.bis_settings (key, value_hash) values
  ('group', crypt(lower(trim('CHANGE-ME-group-code')), gen_salt('bf'))),
  ('admin', crypt('CHANGE-ME-admin-password', gen_salt('bf')))
on conflict (key) do update set value_hash = excluded.value_hash;
