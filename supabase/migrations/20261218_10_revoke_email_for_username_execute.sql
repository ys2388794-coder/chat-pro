-- ═══════════════════════════════════════════════════════════════════════════
-- Chat Pro: email_for_username is server-side only.
--
-- public.email_for_username(text) is SECURITY DEFINER and resolves a username
-- to the account's email address out of auth.users. It was executable by anon
-- and authenticated, so anyone holding the app's public key could turn a
-- username into an email address. The username sign-in function
-- (supabase/functions/username-signin) calls it with the service role, which
-- keeps execute.
--
-- WHAT IT DESTROYS: nothing.
-- SAFE TO RUN TWICE: revoke.
-- ═══════════════════════════════════════════════════════════════════════════

begin;

revoke execute on function public.email_for_username(text) from public;
revoke execute on function public.email_for_username(text) from anon;
revoke execute on function public.email_for_username(text) from authenticated;

commit;
