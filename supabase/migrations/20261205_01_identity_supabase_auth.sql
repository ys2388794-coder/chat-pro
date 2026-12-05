-- ═══════════════════════════════════════════════════════════════════════════
-- Chat Pro: identity change, Clerk -> Supabase Auth.     (PHASE 1: NOT APPLIED)
--
-- NON-DESTRUCTIVE. No column changes type, no row is deleted or updated.
--
-- Design: user-id columns stay text. After this change a user id is
-- auth.uid()::text (a uuid string); old Clerk ids ('user_2abc...') stay in
-- the tables untouched and simply never match any signed-in user, so those
-- rows become unreachable once the RLS file is applied. There is no
-- migration of Clerk users and no mapping table.
--
-- WHAT THIS DOES
--   * trigger on auth.users insert creates the profile row (with username)
--   * trigger on auth.users delete removes that profile
--   * the single username rule, in the database: 3-24 chars of [a-z0-9_.]
--     (CHECK ... NOT VALID: enforced for every new/updated row, old rows
--     are not rewritten or validated)
--   * emails are NOT copied into profiles (profiles.email stays ''): the only
--     copy is auth.users, which clients cannot read. Email lookups go through
--     find_user_by_email() (signed in, exact match, rate limited) and the
--     username-signin Edge Function (service role). No anon-callable function
--     returns an email.
--   * username_available() for sign-up
--   * auth_attempts + auth_rate_limited(): rate-limit counters
--
-- WHAT IT DESTROYS: nothing.
--
-- KNOWN SIDE EFFECT: old Clerk profile rows still own their usernames, so a
-- new user cannot take a username that a Clerk-era profile holds.
--
-- ORDER: apply this first, then 20261205_02_rls_policies.sql.
-- ═══════════════════════════════════════════════════════════════════════════

begin;

-- Two columns the app already reads/writes that the checked-in schema.sql is
-- missing (the live database has them). No-ops where they already exist.
alter table public.contacts
  add column if not exists status text not null default 'friends';
alter table public.conversation_members
  add column if not exists request_state text not null default 'accepted';

alter table public.profiles
  add constraint profiles_username_format
  check (username ~ '^[a-z0-9_.]{3,24}$') not valid;

create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  meta      jsonb := coalesce(new.raw_user_meta_data, '{}'::jsonb);
  wanted    text  := lower(nullif(trim(meta ->> 'username'), ''));
  base      text;
  candidate text;
  suffix    text;
  n         int := 0;
  display   text;
  avatar    text;
begin
  if wanted is not null then
    if wanted !~ '^[a-z0-9_.]{3,24}$' then
      raise exception 'username_invalid' using errcode = '22023';
    end if;
    if exists (select 1 from public.profiles where username = wanted) then
      raise exception 'username_taken' using errcode = '23505';
    end if;
    candidate := wanted;
  else
    -- Google sign-in sends no username: derive one from the email.
    base := regexp_replace(lower(split_part(coalesce(new.email, ''), '@', 1)), '[^a-z0-9_.]', '', 'g');
    if length(base) < 3 then base := base || 'user'; end if;
    base := left(base, 24);
    candidate := base;
    while exists (select 1 from public.profiles where username = candidate) loop
      n := n + 1;
      suffix := n::text;
      candidate := left(base, 24 - length(suffix)) || suffix;
    end loop;
  end if;

  display := coalesce(nullif(meta ->> 'display_name', ''), nullif(meta ->> 'full_name', ''),
                      nullif(meta ->> 'name', ''), candidate);
  avatar  := coalesce(nullif(meta ->> 'avatar', ''), nullif(meta ->> 'picture', ''), '');

  -- Email deliberately not stored here: profiles is readable by every
  -- signed-in user.
  insert into public.profiles (id, username, display_name, email, avatar_url)
  values (new.id::text, candidate, display, '', avatar);
  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

create or replace function public.handle_deleted_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  delete from public.profiles where id = old.id::text;
  return old;
end;
$$;

drop trigger if exists on_auth_user_deleted on auth.users;
create trigger on_auth_user_deleted
  after delete on auth.users
  for each row execute function public.handle_deleted_user();

-- Sign-up needs to know whether a username is free before the user exists.
-- Usernames are not secret (the signed-in directory lists them), so this only
-- confirms what the directory already shows. It is anon-callable.
create or replace function public.username_available(p_username text)
returns boolean
language sql stable security definer set search_path = public
as $$
  select p_username ~ '^[a-z0-9_.]{3,24}$'
     and not exists (select 1 from public.profiles where username = lower(p_username));
$$;
revoke all on function public.username_available(text) from public;
grant execute on function public.username_available(text) to anon, authenticated;

-- Rate limiting. Written only by definer functions and the service role.
create table if not exists public.auth_attempts (
  key text not null,
  ts  timestamptz not null default now()
);
create index if not exists idx_auth_attempts_key_ts on public.auth_attempts (key, ts desc);
alter table public.auth_attempts enable row level security;  -- no policies: clients get nothing
revoke all on public.auth_attempts from anon, authenticated;

-- Records one attempt for p_key and returns true when it is over the limit.
create or replace function public.auth_rate_limited(p_key text, p_limit int, p_window interval)
returns boolean
language plpgsql security definer set search_path = public
as $$
declare n int;
begin
  delete from public.auth_attempts where ts < now() - interval '1 day';
  select count(*) into n from public.auth_attempts where key = p_key and ts > now() - p_window;
  if n >= p_limit then return true; end if;
  insert into public.auth_attempts (key) values (p_key);
  return false;
end $$;
revoke all on function public.auth_rate_limited(text, int, interval) from public, anon, authenticated;
grant execute on function public.auth_rate_limited(text, int, interval) to service_role;

-- Username sign-in, server side: the Edge Function calls this with the service
-- role, then signs in with the returned email. The email never reaches a client.
create or replace function public.email_for_username(p_username text)
returns text
language sql stable security definer set search_path = public
as $$
  select u.email from public.profiles p
  join auth.users u on u.id::text = p.id
  where p.username = lower(p_username) and u.email is not null
  limit 1;
$$;
revoke all on function public.email_for_username(text) from public, anon, authenticated;
grant execute on function public.email_for_username(text) to service_role;

-- "Find a friend by email" without exposing emails: signed-in users only,
-- exact match only, at most 20 lookups per hour per user, returns directory
-- fields only, never the email, and skips blocked users either way.
create or replace function public.find_user_by_email(p_email text)
returns table (id text, username text, display_name text, avatar_url text)
language plpgsql security definer set search_path = public
as $$
begin
  if auth.uid() is null then raise exception 'not signed in'; end if;
  if p_email is null or p_email !~ '^[^@\s]+@[^@\s]+$' then return; end if;
  -- inline the counter so the rate limit works for the authenticated caller
  delete from public.auth_attempts where ts < now() - interval '1 day';
  if (select count(*) from public.auth_attempts
      where key = 'find_email:' || auth.uid()::text and ts > now() - interval '1 hour') >= 20 then
    raise exception 'rate_limited' using errcode = '54000';
  end if;
  insert into public.auth_attempts (key) values ('find_email:' || auth.uid()::text);
  return query
    select p.id, p.username, p.display_name, p.avatar_url
    from auth.users u
    join public.profiles p on p.id = u.id::text
    where lower(u.email) = lower(trim(p_email))
      and p.id <> auth.uid()::text
      and not exists (select 1 from public.blocks b
                      where (b.owner_id = auth.uid()::text and b.target_id = p.id)
                         or (b.owner_id = p.id and b.target_id = auth.uid()::text))
    limit 1;
end $$;
revoke all on function public.find_user_by_email(text) from public, anon;
grant execute on function public.find_user_by_email(text) to authenticated;

commit;
