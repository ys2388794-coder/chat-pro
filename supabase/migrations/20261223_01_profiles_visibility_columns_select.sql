-- 20261223_01 — restore SELECT on the two profile visibility switches.
--
-- 20261219_02 added show_last_seen and show_profile_photo and granted UPDATE on
-- them, but not SELECT. 20261218_07 had already replaced the table-level SELECT
-- grant with per-column grants, so the two new columns arrived unreadable by
-- `authenticated`.
--
-- That broke far more than the switches. The storage policy "profile media
-- read" reads show_profile_photo, and every permissive policy for a command is
-- evaluated, so every storage.objects SELECT as an authenticated user failed
-- with 403 "permission denied for table profiles" — which is the check
-- createSignedUrl runs. Every attachment in the app became undownloadable, not
-- just profile photos.
--
-- last_seen stays unreadable on purpose: it is the column the privacy migration
-- hides, and profiles_public is the only path to it.
--
-- SAFE TO RUN TWICE.

begin;

grant select (show_last_seen, show_profile_photo) on public.profiles to authenticated;

commit;
