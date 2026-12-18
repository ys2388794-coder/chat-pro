-- ═══════════════════════════════════════════════════════════════════════════
-- Chat Pro: a conversation member may only bump last_message_at.
--
-- The update policy allows any member to update the row, which also let any
-- member rename a conversation or repoint its community_id. The app only ever
-- writes last_message_at on send, so UPDATE is granted on that column alone.
-- A future rename feature needs its own policy and grant.
--
-- WHAT IT DESTROYS: nothing.
-- SAFE TO RUN TWICE: revoke + grant.
-- ═══════════════════════════════════════════════════════════════════════════

begin;

revoke update on public.conversations from anon, authenticated;
grant update (last_message_at) on public.conversations to authenticated;

commit;
