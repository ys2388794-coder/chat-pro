-- ═══════════════════════════════════════════════════════════════════════════
-- Chat Pro: a community's channels are visible to its members only.
--
-- The select policy on public.community_channels was literally `true`, so any
-- signed-in user could list the channels of a community they had never joined.
-- It now requires membership (or ownership) of the community.
--
-- WHAT IT DESTROYS: nothing.
-- SAFE TO RUN TWICE: drop policy if exists + create.
-- ═══════════════════════════════════════════════════════════════════════════

begin;

drop policy if exists com_channels_select on public.community_channels;
create policy com_channels_select on public.community_channels for select to authenticated
  using (public.is_community_member(community_id) or public.is_community_owner(community_id));

commit;
