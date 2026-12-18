-- ═══════════════════════════════════════════════════════════════════════════
-- Chat Pro: indexes on the paths the app actually queries.
--
-- The hot paths were already covered (messages by conversation and time,
-- messages by recipient, relay by recipient and time, notes/replies/reactions
-- by author and time, usernames, story expiry). These nine were missing:
--   notes(expires_at)                  the scheduled expiry cleanup
--   community_channels(community_id)   the channel list of one community
--   community_members(user_id)         my memberships, and the RLS check
--   contacts(peer_id)                  the friendship checks in RLS
--   reports(reporter_id)               my reports
--   calls(callee_id, created_at desc)  the call list
--   starred_messages(user_id)          my starred messages
--   conversations(created_by)          the select policy
--   instants_posts(author_id)          an author's instants
--
-- WHAT IT DESTROYS: nothing.
-- SAFE TO RUN TWICE: create index if not exists.
-- ═══════════════════════════════════════════════════════════════════════════

begin;

create index if not exists idx_notes_expires_at on public.notes (expires_at);
create index if not exists idx_com_channels_community on public.community_channels (community_id, created_at);
create index if not exists idx_com_members_user on public.community_members (user_id);
create index if not exists idx_contacts_peer on public.contacts (peer_id);
create index if not exists idx_reports_reporter on public.reports (reporter_id);
create index if not exists idx_calls_callee on public.calls (callee_id, created_at desc);
create index if not exists idx_starred_user on public.starred_messages (user_id);
create index if not exists idx_conversations_created_by on public.conversations (created_by);
create index if not exists idx_instants_author on public.instants_posts (author_id);

commit;
