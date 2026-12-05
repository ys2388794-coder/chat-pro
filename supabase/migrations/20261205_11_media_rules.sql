-- ═══════════════════════════════════════════════════════════════════════════
-- Chat Pro: two rules a future reader has to know.             (PHASE 1: NOT APPLIED)
--
-- Comment-only, like 08. It records the two things that will bite whoever
-- touches this next, on the objects they will be looking at.
--
-- RULE 1: the path column and the URL are written together.
--   A policy reads coalesce(<path column>, media_path_of(<url>)). The path
--   column wins the moment it is not null. So an update that sets avatar_path
--   but leaves the old avatar_url behind makes the old object unreadable by
--   everyone but its uploader, and if the new object is not there yet the
--   profile shows a picture nobody can load. Write both fields in the same
--   statement, always. Test 17.12 pins the consequence.
--
-- RULE 2: media_path_of() and the orphan sweep must agree on what a path is.
--   The same derivation now exists twice: public.media_path_of() here, and
--   pathFromRef() in supabase/functions/purge-orphan-media/index.ts. They
--   accept the same three stored forms (public URL, signed URL, bare path)
--   and both refuse anything else. If one of them starts accepting a fourth
--   form, the sweep and the read policy disagree about the same object: the
--   sweep deletes bytes the policy still authorises, or the policy refuses
--   bytes the sweep keeps. Change them together, and change the list of
--   accepted forms in the sweep's header with them.
--
-- ORDER: after 20261205_10_surface_media.sql.
-- ROLLBACK: nothing to roll back; this migration changes no structure.
-- ═══════════════════════════════════════════════════════════════════════════

begin;

comment on column public.messages.media_path is
  'Storage object path of the message attachment. Write it in the same statement as media_key: the read policy matches this column, and the sweep needs both to see the same object.';

comment on column public.profiles.avatar_path is
  'Storage object path of the avatar. Write it in the same statement as avatar_url: the path column wins the policy match, so setting one without the other hides the old object from everyone else. NULL on rows written before 09; media_path_of(avatar_url) covers those.';
comment on column public.profiles.cover_path is
  'Storage object path of the cover image. Write it in the same statement as cover_url. NULL on rows written before 09.';
comment on column public.conversations.avatar_path is
  'Storage object path of the conversation picture, readable by members. Write it in the same statement as avatar_url.';
comment on column public.communities.avatar_path is
  'Storage object path of the community picture, readable by members. Write it in the same statement as avatar_url.';
comment on column public.stories.media_path is
  'Storage object path of the story media, readable through story_visible(). Write it in the same statement as media_key.';
comment on column public.instants_posts.media_path is
  'Storage object path of the instant media, readable by any signed-in user. Write it in the same statement as media_key.';
comment on column public.notes.music_path is
  'Storage object path of the note track, readable through note_visible(). Write it in the same statement as music_url.';

comment on function public.media_path_of(text) is
  'Object path behind a stored media value: public URL, signed URL, or bare path; NULL for anything else. Must stay in agreement with pathFromRef() in supabase/functions/purge-orphan-media/index.ts - if the two disagree, the sweep and the read policy disagree about the same object.';

commit;
