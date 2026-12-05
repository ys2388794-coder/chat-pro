-- ═══════════════════════════════════════════════════════════════════════════
-- Chat Pro: the instant surface is not guarded, because it is empty.
--                                                             (PHASE 1: NOT APPLIED)
--
-- 09 added a path column, an expression index and a read policy for
-- instants_posts.media_key. Nothing writes that column: the only insert in the
-- app (instants_feed_screen.dart _publishInstant) sends author_id, text and
-- like_count, and there is no instant media upload anywhere in the client.
-- The column is not a foreign URL either, so there is nothing to resolve.
--
-- A read policy over a column nothing writes is worse than no policy: it looks
-- like the surface has been thought about, so the next person to add instant
-- media assumes the read path is already handled and ships an upload whose
-- objects nobody can sign.
--
-- WHAT THIS DOES
--   * drops the "instant media read" policy, idx_instants_media_path and
--     instants_posts.media_path, all three of which 09 added and nothing used.
--   * leaves the rest of 09 alone: avatars, covers, conversation and community
--     pictures, story media and note tracks are written by the client today
--     and keep their columns, indexes and policies.
--
-- WHEN INSTANT MEDIA ARRIVES: add the column, the index and the policy back
-- together, in the same change as the upload, so the policy and the writer
-- cannot drift apart again. The predicate to reuse is the one in 09:
-- is_uuid_text(author_id), which is instants_select.
--
-- ORDER: after 20261205_11_media_rules.sql. Rides with 10 at stage 3.
-- ROLLBACK: re-add the column, the index and the policy exactly as 09 has
-- them. Nothing is lost, because nothing wrote the column.
-- ═══════════════════════════════════════════════════════════════════════════

begin;

drop policy if exists "instant media read" on storage.objects;
drop index if exists public.idx_instants_media_path;
alter table public.instants_posts drop column if exists media_path;

commit;
