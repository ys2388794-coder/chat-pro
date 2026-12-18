-- ═══════════════════════════════════════════════════════════════════════════
-- Chat Pro: take TRUNCATE, TRIGGER and REFERENCES away from the client roles.
--
-- Supabase grants ALL on every public table to anon and authenticated by
-- default, which includes TRUNCATE. RLS does not apply to TRUNCATE, so the
-- grant is a foot-gun even though the API cannot issue one today. Row policies
-- are untouched; SELECT/INSERT/UPDATE/DELETE stay as they are.
--
-- WHAT IT DESTROYS: nothing.
-- SAFE TO RUN TWICE: revoke.
-- ═══════════════════════════════════════════════════════════════════════════

begin;

revoke truncate, trigger, references on all tables in schema public from anon, authenticated;

commit;
