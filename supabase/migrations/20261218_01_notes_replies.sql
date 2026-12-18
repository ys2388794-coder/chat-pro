-- ═══════════════════════════════════════════════════════════════════════════
-- Chat Pro: note replies, keyed to the current auth (Supabase Auth).
--
-- WHAT THIS ADDS
--   * public.note_replies — one row per reply someone leaves on a note. The
--     reply is also sent to the 1:1 chat with the note's author (that part is
--     the app's job); this table is what lets the author read the replies on
--     the note itself, like Instagram does.
--   * RLS on it: a signed-in user reads their own replies and every reply on
--     their own note, writes only as themselves and never on their own note,
--     and can only see a note they are allowed to see (public.note_visible,
--     the same rule the notes policies already use).
--   * A trigger that clears a note's replies when the note's own content
--     changes, matching notes_clear_reactions from 20261205_03_notes_parity.sql:
--     old replies never sit under a different note.
--
-- WHAT IT CHANGES IN EXISTING DATA: nothing. It creates one new table and one
-- trigger. No existing column is altered, dropped or retyped, and no row of
-- public.notes or public.profiles is touched.
--
-- WHAT IT DESTROYS: nothing.
--
-- IDENTITY: user ids are text holding auth.uid()::text, exactly like the rest
-- of the schema after 20261205_01_identity_supabase_auth.sql. Columns are
-- user_id (who replied) and note_author_id (whose note it is). There is no
-- Clerk id anywhere in it.
--
-- ORDER: after 20261205_01 (identity) and 20261205_02 (public.me(),
-- public.note_visible()). Runs after them by filename.
--
-- SAFE TO RUN TWICE: every statement is guarded, so a re-run changes nothing.
-- ═══════════════════════════════════════════════════════════════════════════

begin;

create extension if not exists "pgcrypto";

-- ── the table ──────────────────────────────────────────────────────────────
-- note_author_id is the note's key: public.notes has one live row per author
-- (author_id is its primary key), so a reply belongs to that author's note
-- until the note is deleted (cascade) or its content changes (trigger below).
create table if not exists public.note_replies (
  id             uuid primary key default gen_random_uuid(),
  note_author_id text not null references public.notes(author_id) on delete cascade,
  user_id        text not null references public.profiles(id) on delete cascade,
  body           text not null,
  conversation_id text,
  message_id     text,
  created_at     timestamptz not null default now(),
  constraint note_replies_body_len check (char_length(btrim(body)) between 1 and 1000),
  constraint note_replies_not_own_note check (user_id <> note_author_id)
);

create index if not exists idx_note_replies_note
  on public.note_replies (note_author_id, created_at desc);
create index if not exists idx_note_replies_user
  on public.note_replies (user_id, created_at desc);

-- ── privileges: no anon, and only the verbs the app uses ──────────────────
alter table public.note_replies enable row level security;

revoke all on public.note_replies from public;
revoke all on public.note_replies from anon;
-- Supabase grants ALL on a new table to authenticated by default. Take it back:
-- a reply is added or removed, never edited, so UPDATE is refused here and by
-- having no update policy.
revoke all on public.note_replies from authenticated;
grant select, insert, delete on public.note_replies to authenticated;

-- ── policies ───────────────────────────────────────────────────────────────
drop policy if exists note_replies_select on public.note_replies;
drop policy if exists note_replies_insert on public.note_replies;
drop policy if exists note_replies_delete on public.note_replies;

-- Read: your own replies, and every reply on your own note. A third person's
-- reply to someone else's note is not visible to you.
create policy note_replies_select on public.note_replies for select to authenticated
  using (user_id = public.me() or note_author_id = public.me());

-- Write: only as yourself, never on your own note, and only on a note you are
-- allowed to see — the same visibility rule the notes policies use, so nobody
-- can reply to a note they could not have read.
create policy note_replies_insert on public.note_replies for insert to authenticated
  with check (
    user_id = public.me()
    and note_author_id <> public.me()
    and exists (
      select 1 from public.notes n
      where n.author_id = note_replies.note_author_id
        and public.note_visible(n.author_id, n.audience, n.close_friend_uids)
    )
  );

-- Delete: withdraw your own reply. The note's author may also clear replies on
-- their own note (used when the note is deleted; the cascade covers that).
create policy note_replies_delete on public.note_replies for delete to authenticated
  using (user_id = public.me() or note_author_id = public.me());

-- ── realtime, guarded ──────────────────────────────────────────────────────
do $$
begin
  alter publication supabase_realtime add table public.note_replies;
exception
  when duplicate_object then null;
  when undefined_object then null;
end $$;

-- ── clear replies when the note itself changes ────────────────────────────
-- Same shape and same column list as note_clear_reactions (20261205_03): an
-- update that really changes the note's content drops its replies, so an old
-- reply can never appear under different text, song, GIF or style. Viewing a
-- note (viewed_by) and reacting to it never reach this trigger.
-- SECURITY DEFINER so the author's session can delete other people's rows for
-- this one note; it takes nothing from the caller.
create or replace function public.note_clear_replies() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  delete from public.note_replies where note_author_id = new.author_id;
  return new;
end
$$;
revoke all on function public.note_clear_replies() from public;
revoke all on function public.note_clear_replies() from anon;
revoke all on function public.note_clear_replies() from authenticated;

drop trigger if exists notes_clear_replies on public.notes;
create trigger notes_clear_replies
  after update of text, mood, song_title, song_artist, music_url, bg_hex, text_hex,
                  gif_url, gif_id, emoji, bubble_style, location_name,
                  song_artwork_url, song_preview_url, song_duration_s, created_at
  on public.notes
  for each row
  when (
    (old.text, old.mood, old.song_title, old.song_artist, old.music_url, old.bg_hex, old.text_hex,
     old.gif_url, old.gif_id, old.emoji, old.bubble_style, old.location_name,
     old.song_artwork_url, old.song_preview_url, old.song_duration_s, old.created_at)
    is distinct from
    (new.text, new.mood, new.song_title, new.song_artist, new.music_url, new.bg_hex, new.text_hex,
     new.gif_url, new.gif_id, new.emoji, new.bubble_style, new.location_name,
     new.song_artwork_url, new.song_preview_url, new.song_duration_s, new.created_at)
  )
  execute function public.note_clear_replies();

commit;
