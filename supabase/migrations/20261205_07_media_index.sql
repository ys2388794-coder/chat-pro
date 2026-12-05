-- ═══════════════════════════════════════════════════════════════════════════
-- Chat Pro: the index the media policies need.            (PHASE 1: NOT APPLIED)
--
-- 06 made the buckets private and keyed object access on
-- `m.media_path = storage.objects.name`. That comparison runs once per object
-- read, and nothing indexes media_path, so every signed-URL request and every
-- attachment delete would scan messages. This adds the index and nothing else.
--
-- WHY text_pattern_ops: the same column is read two ways. The policies do an
-- equality lookup (`= storage.objects.name`), and the orphan sweep reads live
-- paths by prefix (`like 'chats/%'`). A default btree cannot serve a prefix
-- LIKE under a non-C collation; text_pattern_ops serves both, because the
-- operator class covers `=` as well as the pattern operators.
--
-- ONE BUCKET, NOT TWO
-- Message attachments share chat-pro-media with avatars, covers, stories and
-- instants. A separate chat-attachments bucket was considered and rejected.
-- The policies in 05 already say exactly who may read and delete an
-- attachment: the message's participants for reading, the recipient or the
-- uploader for deleting. A second bucket would restate that and every future
-- change would have to be made twice, with a window where the two disagree.
-- What actually needed separating was the sweep's reach, and that is done by
-- path prefix, not by bucket.
--
-- GROUP ATTACHMENTS ARE READABLE BUT NOT DELETABLE BY OTHER MEMBERS
-- For a group message to_id is null, so the delete policy matches nobody but
-- the uploader. That is deliberate: a group has no acknowledgement, so nothing
-- should be deleting group media on read, and a membership-keyed delete would
-- let any member remove any other member's photo.
--
-- ORDER: after 20261205_06_media_lifecycle.sql.
-- ROLLBACK: drop index if exists public.idx_messages_media_path;
-- ═══════════════════════════════════════════════════════════════════════════

begin;

create index if not exists idx_messages_media_path
  on public.messages (media_path text_pattern_ops)
  where media_path is not null;

commit;
