-- ═══════════════════════════════════════════════════════════════════════════
-- Chat Pro: last seen and profile photo, hidden on the server.
--
-- WHAT THIS CHANGES
-- * public.profiles gains show_last_seen and show_profile_photo. Both default
--   to true: every existing account keeps behaving exactly as it does today
--   until its owner turns something off.
-- * public.profiles_public becomes the read path for a profile. It returns
--   NULL for last_seen, '' for avatar_url and NULL for avatar_path when the
--   owner turned them off, and the owner still sees their own real values
--   there (so the profile screen and the avatar picker keep working).
-- * SELECT on profiles.last_seen is revoked from authenticated, so the masked
--   value cannot be read around the view by querying the table. The app reads
--   last_seen only through profiles_public.
-- * The avatar storage read policy refuses a photo whose owner turned
--   show_profile_photo off. The file itself becomes unreadable, not just its
--   URL, so a path copied from an older row leads nowhere.
--
-- The view is a definer view on purpose: it must read last_seen to decide
-- whether to mask it, and the caller no longer has that privilege. Its WHERE
-- clause repeats profiles_select's own predicate (is_uuid_text) so it cannot
-- widen what a signed-in user may see.
--
-- WHAT IT DESTROYS: nothing. No row, column or file is removed, and no value
-- changes; two defaults are added and one read path is masked.
-- SAFE TO RUN TWICE: columns are guarded, the view is replaced, the policy is
-- dropped and recreated, the grants are recomputed.
--
-- WHAT IT DOES NOT TOUCH: the cover photo, the email grant from
-- 20261218_07, the message path, and the profile row's own writes.
-- ═══════════════════════════════════════════════════════════════════════════

begin;

alter table public.profiles
  add column if not exists show_last_seen boolean not null default true,
  add column if not exists show_profile_photo boolean not null default true;

comment on column public.profiles.show_last_seen is
  'When false, other people never see this profile''s last_seen: profiles_public returns NULL.';
comment on column public.profiles.show_profile_photo is
  'When false, other people get no avatar URL, and the avatar storage policy refuses the file.';

-- The owner writes both switches on their own row; the update policy already
-- limits it to profiles.id = me().
grant update (show_last_seen, show_profile_photo) on public.profiles to authenticated;

create or replace view public.profiles_public as
select
  p.id,
  p.username,
  p.display_name,
  case
    when p.show_profile_photo or p.id = public.me() then p.avatar_url
    else ''
  end as avatar_url,
  case
    when p.show_profile_photo or p.id = public.me() then p.avatar_path
    else null
  end as avatar_path,
  p.cover_url,
  p.cover_path,
  p.bio,
  p.identity_key,
  p.details,
  case
    when p.show_last_seen or p.id = public.me() then p.last_seen
    else null
  end as last_seen,
  p.created_at,
  p.show_last_seen,
  p.show_profile_photo
from public.profiles p
where public.is_uuid_text(p.id);

comment on view public.profiles_public is
  'The profile as other people may see it. last_seen and the avatar are masked for everyone but the owner.';

revoke all on public.profiles_public from anon;
grant select on public.profiles_public to authenticated;

-- last_seen is only readable through the view now. Every other column keeps
-- the grants 20261218_07 set up.
revoke select (last_seen) on public.profiles from authenticated;

-- A hidden photo is unreadable at the file, not just unlinked from the row.
drop policy if exists "profile media read" on storage.objects;
create policy "profile media read" on storage.objects for select to authenticated
  using (
    bucket_id in ('chat-pro-media', 'chat-pro')
    and exists (
      select 1 from public.profiles p
       where (
               coalesce(p.avatar_path, public.media_path_of(p.avatar_url)) = storage.objects.name
               and (p.show_profile_photo or p.id = public.me())
             )
          or coalesce(p.cover_path, public.media_path_of(p.cover_url)) = storage.objects.name
    )
  );

commit;
