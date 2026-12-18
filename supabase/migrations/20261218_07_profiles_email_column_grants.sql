-- ═══════════════════════════════════════════════════════════════════════════
-- Chat Pro: profiles.email is not readable by signed-in users.
--
-- profiles is readable by every signed-in user so people can be found and
-- added, but the email column was readable with it. A column-level revoke does
-- not help while the table-level SELECT grant is there, so the table grant is
-- revoked and SELECT/UPDATE are granted back on every column except email.
-- anon loses its read on profiles entirely (it had none through RLS anyway).
--
-- The app never reads or writes profiles.email: every query names its columns.
-- If a future screen needs the address it must come from auth, not this table.
--
-- WHAT IT DESTROYS: nothing (no data change).
-- SAFE TO RUN TWICE: the block recomputes the column list and re-grants.
-- ═══════════════════════════════════════════════════════════════════════════

begin;

do $$
declare cols text;
begin
  select string_agg(quote_ident(column_name), ', ' order by ordinal_position) into cols
  from information_schema.columns
  where table_schema = 'public' and table_name = 'profiles' and column_name <> 'email';
  execute 'revoke select on public.profiles from anon, authenticated';
  execute 'revoke update on public.profiles from anon, authenticated';
  execute format('grant select (%s) on public.profiles to authenticated', cols);
  execute format('grant update (%s) on public.profiles to authenticated', cols);
end $$;

commit;
