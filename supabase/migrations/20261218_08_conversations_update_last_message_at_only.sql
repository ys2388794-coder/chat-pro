-- ═══════════════════════════════════════════════════════════════════════════
-- Chat Pro: a conversation member may only touch the columns a chat writes.
--
-- The update policy allows any member to update the row, which also let any
-- member rename a conversation or repoint its community_id (turning a group
-- into a direct chat, or moving it into another community). The app writes
-- last_message_at on every send, and a conversation picture is written to
-- avatar_url/avatar_path, so UPDATE is granted on those three columns only.
-- title, kind, community_id and created_by are no longer writable by clients.
--
-- WHAT IT DESTROYS: nothing.
-- SAFE TO RUN TWICE: revoke + grant.
-- ═══════════════════════════════════════════════════════════════════════════

begin;

revoke update on public.conversations from anon, authenticated;
grant update (last_message_at, avatar_url, avatar_path) on public.conversations to authenticated;

commit;
