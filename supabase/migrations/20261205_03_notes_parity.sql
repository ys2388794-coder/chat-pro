-- Notes parity: GIF, emoji, bubble style, location, richer song data, and a
-- real reactions table.
--
-- RUNS AFTER 20261205_01_identity_supabase_auth.sql and
-- 20261205_02_rls_policies.sql (branch auth/supabase-auth). It assumes those
-- already ran: it uses public.me() and public.note_visible() from them, and it
-- does not touch the notes policies they created.
--
-- CLEARING IS ENFORCED IN THE DATABASE, FOR REAL CHANGES. A trigger at the
-- bottom of this file deletes a note's reactions when an update changes a
-- content value (text, song, GIF, emoji, style, location, created_at, ...), so
-- old hearts cannot sit on a note with different content, even if the client is
-- offline or errors between its upsert and its delete.
--
-- The trigger compares values. Republishing an IDENTICAL note, same values and
-- same created_at, is not a change and does NOT clear reactions. That path is
-- covered by the client, which deletes the author's reactions on every publish.
-- So: the database guarantees clearing on changed content; the client's delete
-- covers an identical republish.
--
-- profiles.id is the primary key of public.profiles (schema.sql, and 01 does not
-- change it), as is notes.author_id, so both foreign keys below can be created.
--
-- Additive only. liked_by is NOT dropped, so note_set_flag() from 02 keeps working
-- unchanged and nothing in 02 is replaced here. No column is dropped or retyped and no row is rewritten.
-- Every new column is nullable or defaulted, so a client on the old shape keeps
-- working while this lands. liked_by stays as it is for existing notes and is
-- read by the app as a fallback; new reactions go to note_reactions and old
-- data is not migrated.

alter table public.notes add column if not exists gif_url text;
alter table public.notes add column if not exists gif_id text;
alter table public.notes add column if not exists emoji text not null default '';
alter table public.notes add column if not exists bubble_style text not null default '';
alter table public.notes add column if not exists location_name text;
alter table public.notes add column if not exists song_artwork_url text;
alter table public.notes add column if not exists song_preview_url text;
alter table public.notes add column if not exists song_duration_s integer;

-- One reaction per person per note. note_author_id is the note's key: there is
-- one live note per author, so a reaction belongs to that note until it is
-- replaced or deleted (the author's note row is replaced by upsert, so the app
-- clears the reactions of the old note when it publishes a new one).
create table if not exists public.note_reactions (
  note_author_id text not null references public.notes(author_id) on delete cascade,
  user_id        text not null references public.profiles(id) on delete cascade,
  reaction       text not null default 'heart',
  created_at     timestamptz not null default now(),
  primary key (note_author_id, user_id)
);
create index if not exists idx_note_reactions_note on public.note_reactions (note_author_id, created_at desc);

-- RLS is switched on HERE. The enable loop in 02 only covers tables that existed
-- when 02 ran, and this table did not, so without this line the anon key would
-- read and write every row. FORCE is not used, to match the other tables.
alter table public.note_reactions enable row level security;

-- Defence in depth: no table privilege for anon or public at all, and only the
-- four verbs the app uses for signed-in users. Policies below still gate rows.
revoke all on public.note_reactions from public;
revoke all on public.note_reactions from anon;
-- Supabase grants ALL on new tables to authenticated by default, so take it all
-- back and give only what the app uses. UPDATE (and TRUNCATE, REFERENCES,
-- TRIGGER) are refused by privilege here and, for UPDATE, by having no policy.
revoke all on public.note_reactions from authenticated;
grant select, insert, delete on public.note_reactions to authenticated;

drop policy if exists note_reactions_select on public.note_reactions;
drop policy if exists note_reactions_insert on public.note_reactions;
drop policy if exists note_reactions_update on public.note_reactions;
drop policy if exists note_reactions_delete on public.note_reactions;

-- Read: your own reactions, and every reaction on YOUR note. A friend's
-- reactions on someone else's note are not visible to you. The author is the
-- only person who sees who reacted, so no note_visible() is needed here.
create policy note_reactions_select on public.note_reactions for select to authenticated
  using (user_id = public.me() or note_author_id = public.me());

-- Insert: only as yourself, never on your own note, and only on a note you are
-- allowed to see (note_visible covers blocks and audience, close friends
-- included). A stranger cannot react to a note they cannot see.
create policy note_reactions_insert on public.note_reactions for insert to authenticated
  with check (
    user_id = public.me()
    and note_author_id <> public.me()
    and exists (
      select 1 from public.notes n
      where n.author_id = note_reactions.note_author_id
        and public.note_visible(n.author_id, n.audience, n.close_friend_uids)
    )
  );

-- No update policy and no update privilege: a reaction is added or removed,
-- never edited, so there is no way to re-point a row at another note.

-- Delete: remove your own reaction. The note's author may also clear reactions
-- on their own note (used when a new note replaces the old one).
create policy note_reactions_delete on public.note_reactions for delete to authenticated
  using (user_id = public.me() or note_author_id = public.me());

-- Realtime. Guarded so a re-run does not fail. Realtime applies the select
-- policy above, so subscribers only receive rows they could select.
do $$
begin
  alter publication supabase_realtime add table public.note_reactions;
exception
  when duplicate_object then null;   -- already in the publication
  when undefined_object then null;   -- no supabase_realtime publication on this project
end $$;

-- ── clear reactions when the note itself changes ───────────────────────────
-- Fires on UPDATE of the content columns only, and only when a value really
-- changed. It does not fire for liked_by, viewed_by or updated_at, so viewing
-- or old-style liking never wipes reactions. (A deleted-and-reinserted note is
-- covered by the ON DELETE CASCADE on note_reactions.note_author_id.)
-- SECURITY DEFINER because the author's own session may not delete other
-- people's reaction rows through policy alone; it deletes only rows of this
-- one note, and nothing in it takes input from the caller.
create or replace function public.note_clear_reactions() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  delete from public.note_reactions where note_author_id = new.author_id;
  return new;
end
$$;
revoke all on function public.note_clear_reactions() from public;
revoke all on function public.note_clear_reactions() from anon;
revoke all on function public.note_clear_reactions() from authenticated;

drop trigger if exists notes_clear_reactions on public.notes;
create trigger notes_clear_reactions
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
  execute function public.note_clear_reactions();
