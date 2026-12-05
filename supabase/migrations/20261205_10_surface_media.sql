-- ═══════════════════════════════════════════════════════════════════════════
-- Chat Pro: the media that is not a message.                  (PHASE 1: NOT APPLIED)
--
-- 05 made both buckets private and authorized an object by the message row
-- that points at it. That covers chat attachments and nothing else. An avatar,
-- a cover, a conversation or community picture, a story, an instant and a note
-- track have no message row, so the only people who could sign one were the
-- people who uploaded it. Everyone else got a failed signed URL, which the
-- avatar widget turns into a silhouette: no error, just a profile that looks
-- like it has no photo.
--
-- WHAT THIS DOES
--   * a path column per surface, so a policy can match an object to a row
--     without parsing a URL on every read:
--       profiles.avatar_path, profiles.cover_path, conversations.avatar_path,
--       communities.avatar_path, stories.media_path, instants_posts.media_path,
--       notes.music_path
--     The client writes it from now on. Existing rows keep it null.
--   * public.media_path_of(): derives the object path from a stored value, so
--     rows written before those columns existed still resolve. It understands
--     the public and signed URL forms, a bare path, and refuses anything else,
--     including an unknown scheme, which must never be read as a path.
--   * expression indexes on coalesce(<path column>, media_path_of(<url>)), so
--     the legacy fallback is a lookup rather than a scan of the table.
--   * one select policy per surface, each resolving through that surface's own
--     visibility rule. No path-prefix allowlist: a story filed under stories/
--     can be audience 'only', and a prefix rule readable by any signed-in user
--     would hand it to someone outside that audience.
--
-- AUDIENCE, per surface (decided 2026-12-05)
--   avatars, covers          any signed-in user. Narrower than the public
--                            bucket they live in today, and a profile picture
--                            that only people who already opened the profile
--                            could load would be circular.
--   conversation picture     members of that conversation.
--   community picture        members of that community.
--   story media              story_visible(author, audience, audience_uids).
--   instant media            any signed-in user, matching instants_select.
--   note track               note_visible(author, audience, close_friend_uids).
--
-- ALSO: owner_id::text = public.me(). 05 compared owner_id to a text value
-- directly. That is right when storage.objects.owner_id is text and an error
-- when it is uuid; the cast is correct either way and costs nothing, because
-- owner_id is not the indexed side of that check.
--
-- WHAT THIS DOES NOT DO
--   * no data rewrite. Nothing is copied, nothing is deleted, and a row whose
--     path column is still null keeps working through media_path_of.
--   * no client change here. Until the app writes the path columns, every
--     surface resolves through the legacy URL, which is correct but slower.
--   * the same path derivation now exists in three places: this function, the
--     orphan sweep (TypeScript) and the client. They have to agree, and the
--     three accepted stored forms are listed in purge-orphan-media/index.ts.
--
-- ORDER: after 20261205_09_policy_decisions.sql. Rides with 06 at stage 3.
-- ROLLBACK: drop the six policies added here, drop the seven columns and the
--   seven indexes, drop public.media_path_of(), and restore the two storage
--   policies from 05 (owner_id without the cast).
-- ═══════════════════════════════════════════════════════════════════════════

begin;

-- ── 1. the path columns ───────────────────────────────────────────────────
alter table public.profiles
  add column if not exists avatar_path text,
  add column if not exists cover_path  text;
alter table public.conversations  add column if not exists avatar_path text;
alter table public.communities    add column if not exists avatar_path text;
alter table public.stories        add column if not exists media_path text;
alter table public.instants_posts add column if not exists media_path text;
alter table public.notes          add column if not exists music_path text;

comment on column public.profiles.avatar_path is
  'Storage object path of the avatar. NULL on rows written before this column existed; media_path_of(avatar_url) covers those.';
comment on column public.profiles.cover_path is
  'Storage object path of the cover image. NULL on rows written before this column existed.';
comment on column public.conversations.avatar_path is
  'Storage object path of the conversation picture, readable by members.';
comment on column public.communities.avatar_path is
  'Storage object path of the community picture, readable by members.';
comment on column public.stories.media_path is
  'Storage object path of the story media, readable through story_visible().';
comment on column public.instants_posts.media_path is
  'Storage object path of the instant media, readable by any signed-in user.';
comment on column public.notes.music_path is
  'Storage object path of the note track, readable through note_visible().';

-- ── 2. the path behind a stored value ─────────────────────────────────────
-- Immutable, because the expression indexes below are built on it. Understands
-- .../object/public/<bucket>/<path>, .../object/sign/<bucket>/<path>, and a
-- bare path. Anything else, including any other scheme, returns null: an
-- unknown URL must never be read as a path.
create or replace function public.media_path_of(p_value text)
returns text
language plpgsql immutable
as $$
declare v text;
begin
  if p_value is null or p_value = '' then return null; end if;

  if p_value like 'http://%' or p_value like 'https://%' then
    if position('/object/public/' in p_value) > 0 then
      v := split_part(p_value, '/object/public/', 2);
    elsif position('/object/sign/' in p_value) > 0 then
      v := split_part(p_value, '/object/sign/', 2);
    else
      return null;
    end if;
    v := split_part(v, '?', 1);
    if v like 'chat-pro-media/%' then
      v := substr(v, length('chat-pro-media/') + 1);
    elsif v like 'chat-pro/%' then
      v := substr(v, length('chat-pro/') + 1);
    end if;
    return nullif(v, '');
  end if;

  if position('://' in p_value) > 0 then return null; end if;
  return nullif(p_value, '');
end $$;

-- ── 3. indexes for the transition ─────────────────────────────────────────
create index if not exists idx_profiles_avatar_path
  on public.profiles ((coalesce(avatar_path, public.media_path_of(avatar_url))));
create index if not exists idx_profiles_cover_path
  on public.profiles ((coalesce(cover_path, public.media_path_of(cover_url))));
create index if not exists idx_conversations_avatar_path
  on public.conversations ((coalesce(avatar_path, public.media_path_of(avatar_url))));
create index if not exists idx_communities_avatar_path
  on public.communities ((coalesce(avatar_path, public.media_path_of(avatar_url))));
create index if not exists idx_stories_media_path
  on public.stories ((coalesce(media_path, public.media_path_of(media_key))));
create index if not exists idx_instants_media_path
  on public.instants_posts ((coalesce(media_path, public.media_path_of(media_key))));
create index if not exists idx_notes_music_path
  on public.notes ((coalesce(music_path, public.media_path_of(music_url))));

-- ── 4. the message-media policies, with the cast ──────────────────────────
-- Same rules as 05, restated here only to compare owner_id as text. Policies
-- on the same table and command are permissive, so these replace the two from
-- 05 rather than adding to them.
drop policy if exists "chat media participant read" on storage.objects;
create policy "chat media participant read" on storage.objects for select to authenticated
  using (
    bucket_id in ('chat-pro-media', 'chat-pro')
    and (
      owner_id::text = public.me()
      or exists (
        select 1 from public.messages m
         where m.media_path = storage.objects.name
           and (m.to_id = public.me()
                or (m.to_id is null and public.is_conv_member(m.conversation_id)))
      )
    )
  );

drop policy if exists "chat media participant delete" on storage.objects;
create policy "chat media participant delete" on storage.objects for delete to authenticated
  using (
    bucket_id in ('chat-pro-media', 'chat-pro')
    and (
      owner_id::text = public.me()
      or exists (select 1 from public.messages m
                  where m.media_path = storage.objects.name and m.to_id = public.me())
    )
  );

-- ── 5. one read policy per surface ────────────────────────────────────────
-- Avatars and covers: any signed-in user, as long as some profile points at
-- the object. An upload that no profile references yet is still readable by
-- whoever uploaded it, through the owner branch above.
create policy "profile media read" on storage.objects for select to authenticated
  using (
    bucket_id in ('chat-pro-media', 'chat-pro')
    and exists (
      select 1 from public.profiles p
       where coalesce(p.avatar_path, public.media_path_of(p.avatar_url)) = storage.objects.name
          or coalesce(p.cover_path,  public.media_path_of(p.cover_url))  = storage.objects.name
    )
  );

create policy "conversation picture read" on storage.objects for select to authenticated
  using (
    bucket_id in ('chat-pro-media', 'chat-pro')
    and exists (
      select 1 from public.conversations c
       where coalesce(c.avatar_path, public.media_path_of(c.avatar_url)) = storage.objects.name
         and public.is_conv_member(c.id)
    )
  );

create policy "community picture read" on storage.objects for select to authenticated
  using (
    bucket_id in ('chat-pro-media', 'chat-pro')
    and exists (
      select 1 from public.communities cm
       where coalesce(cm.avatar_path, public.media_path_of(cm.avatar_url)) = storage.objects.name
         and public.is_community_member(cm.id)
    )
  );

create policy "story media read" on storage.objects for select to authenticated
  using (
    bucket_id in ('chat-pro-media', 'chat-pro')
    and exists (
      select 1 from public.stories s
       where coalesce(s.media_path, public.media_path_of(s.media_key)) = storage.objects.name
         and public.story_visible(s.author_id, s.audience, s.audience_uids)
    )
  );

create policy "instant media read" on storage.objects for select to authenticated
  using (
    bucket_id in ('chat-pro-media', 'chat-pro')
    and exists (
      select 1 from public.instants_posts i
       where coalesce(i.media_path, public.media_path_of(i.media_key)) = storage.objects.name
         and public.is_uuid_text(i.author_id)
    )
  );

create policy "note track read" on storage.objects for select to authenticated
  using (
    bucket_id in ('chat-pro-media', 'chat-pro')
    and exists (
      select 1 from public.notes n
       where coalesce(n.music_path, public.media_path_of(n.music_url)) = storage.objects.name
         and public.note_visible(n.author_id, n.audience, n.close_friend_uids)
    )
  );

commit;
