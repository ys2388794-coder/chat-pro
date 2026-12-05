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
--   * username_available() and email_for_username(), callable before sign-in
--
-- WHAT IT DESTROYS: nothing.
--
-- KNOWN SIDE EFFECT: old Clerk profile rows still own their usernames, so a
-- new user cannot take a username that a Clerk-era profile holds.
--
-- ORDER: apply this first, then 20261205_02_rls_policies.sql.
-- ═══════════════════════════════════════════════════════════════════════════

begin;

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

  insert into public.profiles (id, username, display_name, email, avatar_url)
  values (new.id::text, candidate, display, coalesce(new.email, ''), avatar);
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

-- Lookups used before sign-in (caller is anon, so they run as definer).
-- SECURITY NOTE: email_for_username returns the account's email to anyone who
-- knows a username, and confirms that the username exists. It exists because
-- username sign-in has no Supabase equivalent. Move it behind a rate-limited
-- Edge Function, or drop username sign-in, before wide release.
create or replace function public.username_available(p_username text)
returns boolean
language sql stable security definer set search_path = public
as $$
  select p_username ~ '^[a-z0-9_.]{3,24}$'
     and not exists (select 1 from public.profiles where username = lower(p_username));
$$;

create or replace function public.email_for_username(p_username text)
returns text
language sql stable security definer set search_path = public
as $$
  -- Only accounts created through Supabase Auth (uuid ids) can sign in.
  select email from public.profiles
  where username = lower(p_username) and email <> ''
    and id ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
  limit 1;
$$;

revoke all on function public.username_available(text) from public;
revoke all on function public.email_for_username(text) from public;
grant execute on function public.username_available(text) to anon, authenticated;
grant execute on function public.email_for_username(text) to anon, authenticated;

commit;
