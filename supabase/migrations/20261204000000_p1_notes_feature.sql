-- ============================================================================
-- P1 Notes Feature — Supabase PostgreSQL Migration
-- Project ref: ezepzqjthtlforvvghzj
--
-- Auth model:
--   Authentication is Clerk (native mode; Supabase Auth is NOT used).
--   Every user identity is a Clerk user id (TEXT, e.g. 'user_2abc...').
--   RLS policies extract the caller's Clerk user id from the Clerk-issued
--   JWT `sub` claim via `public.clerk_user_id()`.
--
-- Tables:
--   - public.user_mutuals  (mutual relationship graph keyed by clerk_user_id)
--   - public.close_friends (author -> close friend list keyed by clerk_user_id)
--   - public.notes         (24-hour thought bubble notes, <= 60 chars, colors, song)
--   - public.note_likes    (per-user likes on notes)
--   - public.note_replies  (replies to notes, linked to 1:1 chat message)
--
-- Security:
--   - RLS enabled on every table.
--   - Explicit policy per command (SELECT, INSERT, UPDATE, DELETE).
--   - No anon-open policy; all policies require `authenticated` role and a
--     non-empty Clerk `sub` claim.
-- ============================================================================

create extension if not exists "pgcrypto";

-- ── 1. Clerk JWT identity helper ────────────────────────────────────────────
create or replace function public.clerk_user_id()
returns text
language sql
stable
as $$
  select nullif(btrim(coalesce(auth.jwt() ->> 'sub', '')), '');
$$;

comment on function public.clerk_user_id() is
  'Returns the Clerk user id (text, e.g. user_xxx) from the JWT sub claim, or NULL if unauthenticated.';

-- ── 2. Audience relation tables (mutuals & close_friends) ──────────────────
create table if not exists public.user_mutuals (
  clerk_user_id      text not null references public.profiles(id) on delete cascade,
  peer_clerk_user_id text not null references public.profiles(id) on delete cascade,
  created_at         timestamptz not null default now(),
  primary key (clerk_user_id, peer_clerk_user_id),
  constraint user_mutuals_no_self check (clerk_user_id <> peer_clerk_user_id)
);

create index if not exists idx_user_mutuals_peer
  on public.user_mutuals (peer_clerk_user_id);

create table if not exists public.close_friends (
  clerk_user_id        text not null references public.profiles(id) on delete cascade,
  friend_clerk_user_id text not null references public.profiles(id) on delete cascade,
  created_at           timestamptz not null default now(),
  primary key (clerk_user_id, friend_clerk_user_id),
  constraint close_friends_no_self check (clerk_user_id <> friend_clerk_user_id)
);

create index if not exists idx_close_friends_friend
  on public.close_friends (friend_clerk_user_id);

-- ── 3. Notes table (upgrade legacy notes table if present, else create) ────
do $$
begin
  if exists (
    select 1
    from information_schema.tables
    where table_schema = 'public'
      and table_name = 'notes'
  ) then
    -- Rename legacy `author_id` -> `clerk_user_id` if needed.
    if exists (
      select 1 from information_schema.columns
      where table_schema = 'public' and table_name = 'notes' and column_name = 'author_id'
    ) and not exists (
      select 1 from information_schema.columns
      where table_schema = 'public' and table_name = 'notes' and column_name = 'clerk_user_id'
    ) then
      alter table public.notes rename column author_id to clerk_user_id;
    end if;

    -- Rename legacy color/url columns to canonical P1 names if present.
    if exists (
      select 1 from information_schema.columns
      where table_schema = 'public' and table_name = 'notes' and column_name = 'bg_hex'
    ) and not exists (
      select 1 from information_schema.columns
      where table_schema = 'public' and table_name = 'notes' and column_name = 'bg_color_hex'
    ) then
      alter table public.notes rename column bg_hex to bg_color_hex;
    end if;

    if exists (
      select 1 from information_schema.columns
      where table_schema = 'public' and table_name = 'notes' and column_name = 'text_hex'
    ) and not exists (
      select 1 from information_schema.columns
      where table_schema = 'public' and table_name = 'notes' and column_name = 'text_color_hex'
    ) then
      alter table public.notes rename column text_hex to text_color_hex;
    end if;

    if exists (
      select 1 from information_schema.columns
      where table_schema = 'public' and table_name = 'notes' and column_name = 'music_url'
    ) and not exists (
      select 1 from information_schema.columns
      where table_schema = 'public' and table_name = 'notes' and column_name = 'song_url'
    ) then
      alter table public.notes rename column music_url to song_url;
    end if;

    -- Ensure surrogate uuid primary key `id` exists so note_likes / note_replies can FK to it.
    if not exists (
      select 1 from information_schema.columns
      where table_schema = 'public' and table_name = 'notes' and column_name = 'id'
    ) then
      alter table public.notes add column id uuid not null default gen_random_uuid();
      alter table public.notes drop constraint if exists notes_pkey;
      alter table public.notes add primary key (id);
      alter table public.notes add constraint notes_clerk_user_id_key unique (clerk_user_id);
    end if;

    -- Normalize legacy audience values and enforce 60-char ceiling before constraints.
    update public.notes set audience = 'mutuals' where audience = 'mutual';
    update public.notes set audience = 'close_friends' where audience = 'close';
    update public.notes set text = left(text, 60) where char_length(text) > 60;
    update public.notes
      set expires_at = created_at + interval '24 hours'
      where expires_at <= created_at
         or expires_at > created_at + interval '24 hours 1 minute';
  end if;
end $$;

create table if not exists public.notes (
  id             uuid primary key default gen_random_uuid(),
  clerk_user_id  text not null unique references public.profiles(id) on delete cascade,
  text           text not null default '',
  bg_color_hex   text not null default '#FFFFFF',
  text_color_hex text not null default '#111827',
  song_title     text not null default '',
  song_artist    text not null default '',
  song_url       text not null default '',
  audience       text not null default 'mutuals',
  created_at     timestamptz not null default now(),
  expires_at     timestamptz not null default (now() + interval '24 hours'),
  updated_at     timestamptz not null default now()
);

-- Ensure defaults and integrity constraints on public.notes (idempotent).
alter table public.notes alter column audience set default 'mutuals';
alter table public.notes alter column bg_color_hex set default '#FFFFFF';
alter table public.notes alter column text_color_hex set default '#111827';
alter table public.notes alter column expires_at set default (now() + interval '24 hours');

do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'notes_text_max_60') then
    alter table public.notes
      add constraint notes_text_max_60 check (char_length(text) <= 60);
  end if;
  if not exists (select 1 from pg_constraint where conname = 'notes_non_empty') then
    alter table public.notes
      add constraint notes_non_empty check (
        char_length(btrim(text)) > 0 or char_length(btrim(song_title)) > 0
      );
  end if;
  if not exists (select 1 from pg_constraint where conname = 'notes_audience_check') then
    alter table public.notes
      add constraint notes_audience_check check (audience in ('mutuals', 'close_friends'));
  end if;
  if not exists (select 1 from pg_constraint where conname = 'notes_bg_color_hex_check') then
    alter table public.notes
      add constraint notes_bg_color_hex_check check (
        bg_color_hex ~ '^#[0-9A-Fa-f]{6}([0-9A-Fa-f]{2})?$'
      );
  end if;
  if not exists (select 1 from pg_constraint where conname = 'notes_text_color_hex_check') then
    alter table public.notes
      add constraint notes_text_color_hex_check check (
        text_color_hex ~ '^#[0-9A-Fa-f]{6}([0-9A-Fa-f]{2})?$'
      );
  end if;
  if not exists (select 1 from pg_constraint where conname = 'notes_song_title_max') then
    alter table public.notes
      add constraint notes_song_title_max check (char_length(song_title) <= 120);
  end if;
  if not exists (select 1 from pg_constraint where conname = 'notes_song_artist_max') then
    alter table public.notes
      add constraint notes_song_artist_max check (char_length(song_artist) <= 120);
  end if;
  if not exists (select 1 from pg_constraint where conname = 'notes_valid_expiry') then
    alter table public.notes
      add constraint notes_valid_expiry check (
        expires_at > created_at and expires_at <= created_at + interval '24 hours 1 minute'
      );
  end if;
end $$;

create index if not exists idx_notes_expires_at on public.notes (expires_at desc);
create index if not exists idx_notes_clerk_user_id on public.notes (clerk_user_id);

-- Keep updated_at current on note edits.
create or replace function public.touch_notes_updated_at()
returns trigger
language plpgsql
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

drop trigger if exists trg_notes_updated_at on public.notes;
create trigger trg_notes_updated_at
  before update on public.notes
  for each row execute function public.touch_notes_updated_at();

-- ── 4. Note Likes table ────────────────────────────────────────────────────
create table if not exists public.note_likes (
  id            uuid primary key default gen_random_uuid(),
  note_id       uuid not null references public.notes(id) on delete cascade,
  clerk_user_id text not null references public.profiles(id) on delete cascade,
  created_at    timestamptz not null default now(),
  constraint note_likes_unique_user_per_note unique (note_id, clerk_user_id)
);

create index if not exists idx_note_likes_note_created
  on public.note_likes (note_id, created_at desc);
create index if not exists idx_note_likes_clerk_user
  on public.note_likes (clerk_user_id);

-- ── 5. Note Replies table (routes into 1:1 chat with note author) ──────────
create table if not exists public.note_replies (
  id                        uuid primary key default gen_random_uuid(),
  note_id                   uuid not null references public.notes(id) on delete cascade,
  clerk_user_id             text not null references public.profiles(id) on delete cascade,
  note_author_clerk_user_id text not null references public.profiles(id) on delete cascade,
  body                      text not null,
  conversation_id           uuid references public.conversations(id) on delete set null,
  message_id                uuid references public.messages(id) on delete set null,
  created_at                timestamptz not null default now(),
  constraint note_replies_body_valid check (
    char_length(btrim(body)) > 0 and char_length(body) <= 1000
  )
);

create index if not exists idx_note_replies_note_created
  on public.note_replies (note_id, created_at asc);
create index if not exists idx_note_replies_replier
  on public.note_replies (clerk_user_id);
create index if not exists idx_note_replies_author
  on public.note_replies (note_author_clerk_user_id);

-- ── 6. Audience & visibility helper functions (SECURITY DEFINER) ───────────
create or replace function public.is_blocked_between(
  a_clerk_id text,
  b_clerk_id text
)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
    from public.blocks b
    where (b.owner_id = a_clerk_id and b.target_id = b_clerk_id)
       or (b.owner_id = b_clerk_id and b.target_id = a_clerk_id)
  );
$$;

create or replace function public.is_note_mutual(
  author_clerk_id text,
  viewer_clerk_id text
)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select
    author_clerk_id is not null
    and viewer_clerk_id is not null
    and author_clerk_id <> viewer_clerk_id
    and not public.is_blocked_between(author_clerk_id, viewer_clerk_id)
    and (
      -- Explicit bidirectional mutuals relation
      (
        exists (
          select 1 from public.user_mutuals m1
          where m1.clerk_user_id = author_clerk_id
            and m1.peer_clerk_user_id = viewer_clerk_id
        )
        and exists (
          select 1 from public.user_mutuals m2
          where m2.clerk_user_id = viewer_clerk_id
            and m2.peer_clerk_user_id = author_clerk_id
        )
      )
      or
      -- Bidirectional accepted friendships in public.contacts
      (
        exists (
          select 1 from public.contacts c1
          where c1.owner_id = author_clerk_id
            and c1.peer_id = viewer_clerk_id
            and c1.status = 'friends'
            and not c1.is_blocked
        )
        and exists (
          select 1 from public.contacts c2
          where c2.owner_id = viewer_clerk_id
            and c2.peer_id = author_clerk_id
            and c2.status = 'friends'
            and not c2.is_blocked
        )
      )
    );
$$;

create or replace function public.is_close_friend_of(
  author_clerk_id text,
  viewer_clerk_id text
)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select
    author_clerk_id is not null
    and viewer_clerk_id is not null
    and author_clerk_id <> viewer_clerk_id
    and not public.is_blocked_between(author_clerk_id, viewer_clerk_id)
    and (
      exists (
        select 1 from public.close_friends cf
        where cf.clerk_user_id = author_clerk_id
          and cf.friend_clerk_user_id = viewer_clerk_id
      )
      or exists (
        select 1 from public.contacts c
        where c.owner_id = author_clerk_id
          and c.peer_id = viewer_clerk_id
          and c.is_close_friend = true
          and not c.is_blocked
      )
    );
$$;

create or replace function public.can_view_note(
  p_note_id uuid,
  p_viewer_clerk_id text
)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
    from public.notes n
    where n.id = p_note_id
      and n.expires_at > now()
      and p_viewer_clerk_id is not null
      and (
        n.clerk_user_id = p_viewer_clerk_id
        or (
          n.audience = 'mutuals'
          and public.is_note_mutual(n.clerk_user_id, p_viewer_clerk_id)
        )
        or (
          n.audience = 'close_friends'
          and public.is_close_friend_of(n.clerk_user_id, p_viewer_clerk_id)
        )
      )
  );
$$;

-- ── 7. Row Level Security (strict, per-command, no anon-open policies) ─────
alter table public.user_mutuals enable row level security;
alter table public.close_friends enable row level security;
alter table public.notes enable row level security;
alter table public.note_likes enable row level security;
alter table public.note_replies enable row level security;

-- Revoke any anon privileges explicitly so unauthenticated callers cannot read/write.
revoke all on table public.user_mutuals from anon;
revoke all on table public.close_friends from anon;
revoke all on table public.notes from anon;
revoke all on table public.note_likes from anon;
revoke all on table public.note_replies from anon;

grant select, insert, update, delete on table public.user_mutuals to authenticated;
grant select, insert, update, delete on table public.close_friends to authenticated;
grant select, insert, update, delete on table public.notes to authenticated;
grant select, insert, update, delete on table public.note_likes to authenticated;
grant select, insert, update, delete on table public.note_replies to authenticated;

-- Drop any legacy permissive policy on public.notes.
drop policy if exists "app client access" on public.notes;

-- 7a. Policies for public.user_mutuals (per command)
drop policy if exists "user_mutuals_select" on public.user_mutuals;
drop policy if exists "user_mutuals_insert" on public.user_mutuals;
drop policy if exists "user_mutuals_update" on public.user_mutuals;
drop policy if exists "user_mutuals_delete" on public.user_mutuals;

create policy "user_mutuals_select"
  on public.user_mutuals
  for select
  to authenticated
  using (
    public.clerk_user_id() is not null
    and (
      clerk_user_id = public.clerk_user_id()
      or peer_clerk_user_id = public.clerk_user_id()
    )
  );

create policy "user_mutuals_insert"
  on public.user_mutuals
  for insert
  to authenticated
  with check (
    public.clerk_user_id() is not null
    and clerk_user_id = public.clerk_user_id()
  );

create policy "user_mutuals_update"
  on public.user_mutuals
  for update
  to authenticated
  using (
    public.clerk_user_id() is not null
    and clerk_user_id = public.clerk_user_id()
  )
  with check (
    public.clerk_user_id() is not null
    and clerk_user_id = public.clerk_user_id()
  );

create policy "user_mutuals_delete"
  on public.user_mutuals
  for delete
  to authenticated
  using (
    public.clerk_user_id() is not null
    and clerk_user_id = public.clerk_user_id()
  );

-- 7b. Policies for public.close_friends (per command)
drop policy if exists "close_friends_select" on public.close_friends;
drop policy if exists "close_friends_insert" on public.close_friends;
drop policy if exists "close_friends_update" on public.close_friends;
drop policy if exists "close_friends_delete" on public.close_friends;

create policy "close_friends_select"
  on public.close_friends
  for select
  to authenticated
  using (
    public.clerk_user_id() is not null
    and clerk_user_id = public.clerk_user_id()
  );

create policy "close_friends_insert"
  on public.close_friends
  for insert
  to authenticated
  with check (
    public.clerk_user_id() is not null
    and clerk_user_id = public.clerk_user_id()
  );

create policy "close_friends_update"
  on public.close_friends
  for update
  to authenticated
  using (
    public.clerk_user_id() is not null
    and clerk_user_id = public.clerk_user_id()
  )
  with check (
    public.clerk_user_id() is not null
    and clerk_user_id = public.clerk_user_id()
  );

create policy "close_friends_delete"
  on public.close_friends
  for delete
  to authenticated
  using (
    public.clerk_user_id() is not null
    and clerk_user_id = public.clerk_user_id()
  );

-- 7c. Policies for public.notes (per command)
drop policy if exists "notes_select" on public.notes;
drop policy if exists "notes_insert" on public.notes;
drop policy if exists "notes_update" on public.notes;
drop policy if exists "notes_delete" on public.notes;

create policy "notes_select"
  on public.notes
  for select
  to authenticated
  using (
    public.clerk_user_id() is not null
    and expires_at > now()
    and (
      clerk_user_id = public.clerk_user_id()
      or public.can_view_note(id, public.clerk_user_id())
    )
  );

create policy "notes_insert"
  on public.notes
  for insert
  to authenticated
  with check (
    public.clerk_user_id() is not null
    and clerk_user_id = public.clerk_user_id()
  );

create policy "notes_update"
  on public.notes
  for update
  to authenticated
  using (
    public.clerk_user_id() is not null
    and clerk_user_id = public.clerk_user_id()
  )
  with check (
    public.clerk_user_id() is not null
    and clerk_user_id = public.clerk_user_id()
  );

create policy "notes_delete"
  on public.notes
  for delete
  to authenticated
  using (
    public.clerk_user_id() is not null
    and clerk_user_id = public.clerk_user_id()
  );

-- 7d. Policies for public.note_likes (per command)
drop policy if exists "note_likes_select" on public.note_likes;
drop policy if exists "note_likes_insert" on public.note_likes;
drop policy if exists "note_likes_update" on public.note_likes;
drop policy if exists "note_likes_delete" on public.note_likes;

create policy "note_likes_select"
  on public.note_likes
  for select
  to authenticated
  using (
    public.clerk_user_id() is not null
    and public.can_view_note(note_id, public.clerk_user_id())
  );

create policy "note_likes_insert"
  on public.note_likes
  for insert
  to authenticated
  with check (
    public.clerk_user_id() is not null
    and clerk_user_id = public.clerk_user_id()
    and public.can_view_note(note_id, public.clerk_user_id())
  );

-- Likes are immutable (toggle by INSERT / DELETE only).
create policy "note_likes_update"
  on public.note_likes
  for update
  to authenticated
  using (false)
  with check (false);

create policy "note_likes_delete"
  on public.note_likes
  for delete
  to authenticated
  using (
    public.clerk_user_id() is not null
    and clerk_user_id = public.clerk_user_id()
  );

-- 7e. Policies for public.note_replies (per command)
drop policy if exists "note_replies_select" on public.note_replies;
drop policy if exists "note_replies_insert" on public.note_replies;
drop policy if exists "note_replies_update" on public.note_replies;
drop policy if exists "note_replies_delete" on public.note_replies;

create policy "note_replies_select"
  on public.note_replies
  for select
  to authenticated
  using (
    public.clerk_user_id() is not null
    and (
      clerk_user_id = public.clerk_user_id()
      or note_author_clerk_user_id = public.clerk_user_id()
    )
    and public.can_view_note(note_id, public.clerk_user_id())
  );

create policy "note_replies_insert"
  on public.note_replies
  for insert
  to authenticated
  with check (
    public.clerk_user_id() is not null
    and clerk_user_id = public.clerk_user_id()
    and public.can_view_note(note_id, public.clerk_user_id())
    and exists (
      select 1
      from public.notes n
      where n.id = note_id
        and n.clerk_user_id = note_author_clerk_user_id
        and n.expires_at > now()
    )
  );

create policy "note_replies_update"
  on public.note_replies
  for update
  to authenticated
  using (
    public.clerk_user_id() is not null
    and clerk_user_id = public.clerk_user_id()
  )
  with check (
    public.clerk_user_id() is not null
    and clerk_user_id = public.clerk_user_id()
  );

create policy "note_replies_delete"
  on public.note_replies
  for delete
  to authenticated
  using (
    public.clerk_user_id() is not null
    and (
      clerk_user_id = public.clerk_user_id()
      or note_author_clerk_user_id = public.clerk_user_id()
    )
  );

-- ── 8. Realtime publication (idempotent) ───────────────────────────────────
do $$
declare
  tbl text;
begin
  foreach tbl in array array[
    'notes',
    'note_likes',
    'note_replies',
    'user_mutuals',
    'close_friends'
  ] loop
    if not exists (
      select 1
      from pg_publication_tables
      where pubname = 'supabase_realtime'
        and schemaname = 'public'
        and tablename = tbl
    ) then
      execute format('alter publication supabase_realtime add table public.%I', tbl);
    end if;
  end loop;
end $$;
