-- Notes: a song that plays a chosen second inside the app.
--
-- The note's song is a YouTube video now, so the row needs the video id and the
-- second playback starts at. Both columns are additive and defaulted: a client
-- on the old shape keeps working while this lands, and old notes simply have no
-- video and start at 0.
--
-- The reaction-clearing trigger from 20261205_03_notes_parity.sql is recreated
-- here with the two new columns in its value list. Changing the song or the
-- second it starts at is a content change, so the old hearts must go, exactly
-- like a changed title. Nothing else about the trigger changes.

alter table public.notes add column if not exists song_video_id text not null default '';
alter table public.notes add column if not exists song_start_s integer not null default 0;

drop trigger if exists notes_clear_reactions on public.notes;
create trigger notes_clear_reactions
  after update of text, mood, song_title, song_artist, music_url, bg_hex, text_hex,
                  gif_url, gif_id, emoji, bubble_style, location_name,
                  song_artwork_url, song_preview_url, song_duration_s,
                  song_video_id, song_start_s, created_at
  on public.notes
  for each row
  when (
    (old.text, old.mood, old.song_title, old.song_artist, old.music_url, old.bg_hex, old.text_hex,
     old.gif_url, old.gif_id, old.emoji, old.bubble_style, old.location_name,
     old.song_artwork_url, old.song_preview_url, old.song_duration_s,
     old.song_video_id, old.song_start_s, old.created_at)
    is distinct from
    (new.text, new.mood, new.song_title, new.song_artist, new.music_url, new.bg_hex, new.text_hex,
     new.gif_url, new.gif_id, new.emoji, new.bubble_style, new.location_name,
     new.song_artwork_url, new.song_preview_url, new.song_duration_s,
     new.song_video_id, new.song_start_s, new.created_at)
  )
  execute function public.note_clear_reactions();
