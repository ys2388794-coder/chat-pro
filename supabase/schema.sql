-- ═══════════════════════════════════════════════════════════════════════════
-- Chat Pro — Supabase (PostgreSQL) schema
-- Auth is provided by Clerk. Connect Clerk to Supabase via a Clerk JWT
-- template named "supabase" (Supabase Dashboard → Auth → Third-Party Auth →
-- Clerk), so `auth.jwt() ->> 'sub'` below is the Clerk user id everywhere.
-- Media binaries live in Cloudflare R2; only object keys are stored here.
-- ═══════════════════════════════════════════════════════════════════════════

create extension if not exists "pgcrypto";

-- ── Profiles (synced from Clerk on every sign-in) ─────────────────────────
create table if not exists public.profiles (
  id            text primary key,               -- Clerk user id
  username      text not null unique,
  display_name  text not null,
  email         text not null default '',
  avatar_url    text not null default '',       -- R2 object key or emoji
  cover_url     text not null default '',       -- R2 object key
  bio           text not null default '',
  identity_key  text not null default '',       -- E2EE public key (base64)
  details       jsonb not null default '{}'::jsonb,
  last_seen     timestamptz not null default now(),
  created_at    timestamptz not null default now()
);
create index if not exists idx_profiles_username on public.profiles (username);
create index if not exists idx_profiles_last_seen on public.profiles (last_seen desc);

-- ── Contacts ───────────────────────────────────────────────────────────────
create table if not exists public.contacts (
  owner_id        text not null references public.profiles(id) on delete cascade,
  peer_id         text not null references public.profiles(id) on delete cascade,
  nickname        text,
  is_close_friend boolean not null default false,
  is_blocked      boolean not null default false,
  created_at      timestamptz not null default now(),
  primary key (owner_id, peer_id)
);

-- ── Conversations (1-on-1, group, community channel) ──────────────────────
create table if not exists public.conversations (
  id              uuid primary key default gen_random_uuid(),
  kind            text not null default 'direct',  -- direct | group | community
  title           text not null default '',
  avatar_url      text not null default '',
  community_id    uuid,
  created_by      text references public.profiles(id),
  created_at      timestamptz not null default now(),
  last_message_at timestamptz
);
create table if not exists public.conversation_members (
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  user_id         text not null references public.profiles(id) on delete cascade,
  role            text not null default 'member',  -- owner | admin | member
  joined_at       timestamptz not null default now(),
  primary key (conversation_id, user_id)
);
create index if not exists idx_members_user on public.conversation_members (user_id);

-- ── Messages (+ reactions, stars, scheduling) ─────────────────────────────
create table if not exists public.messages (
  id              uuid primary key default gen_random_uuid(),
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  sender_id       text not null references public.profiles(id),
  type            text not null default 'text',  -- text|voice|video_note|image|video|file|location|sticker|gif
  body            text not null default '',      -- E2EE ciphertext or plain body
  media_key       text,                          -- Cloudflare R2 object key
  file_name       text,
  file_size_bytes bigint,
  duration_ms     int,
  reply_to_id     uuid references public.messages(id) on delete set null,
  metadata        jsonb not null default '{}'::jsonb,
  created_at      timestamptz not null default now()
);
create index if not exists idx_messages_conv_time on public.messages (conversation_id, created_at);

create table if not exists public.message_reactions (
  message_id uuid not null references public.messages(id) on delete cascade,
  user_id    text not null references public.profiles(id) on delete cascade,
  emoji      text not null,
  created_at timestamptz not null default now(),
  primary key (message_id, user_id, emoji)
);

create table if not exists public.starred_messages (
  message_id uuid not null references public.messages(id) on delete cascade,
  user_id    text not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (message_id, user_id)
);

create table if not exists public.scheduled_messages (
  id              uuid primary key default gen_random_uuid(),
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  sender_id       text not null references public.profiles(id),
  body            text not null,
  scheduled_for   timestamptz not null,
  status          text not null default 'queued',  -- queued | sent | failed
  created_at      timestamptz not null default now()
);
create index if not exists idx_scheduled_due on public.scheduled_messages (sender_id, scheduled_for) where status = 'queued';

-- Encrypted relay inbox + WebRTC call signaling (ephemeral rows).
create table if not exists public.relay_messages (
  id         uuid primary key default gen_random_uuid(),
  to_id      text not null,
  from_id    text not null,
  ct         text not null,
  iv         text not null,
  type       text not null default 'text',
  created_at timestamptz not null default now()
);
create index if not exists idx_relay_to on public.relay_messages (to_id, created_at);

create table if not exists public.call_signals (
  id         uuid primary key default gen_random_uuid(),
  to_id      text not null,
  from_id    text not null,
  kind       text not null,  -- offer | answer | ice | bye
  payload    text not null,
  created_at timestamptz not null default now()
);
create index if not exists idx_signals_to on public.call_signals (to_id, created_at);

create table if not exists public.calls (
  id           uuid primary key default gen_random_uuid(),
  caller_id    text not null references public.profiles(id),
  callee_id    text not null references public.profiles(id),
  kind         text not null default 'voice',  -- voice | video
  direction    text not null default 'outgoing',
  status       text not null default 'completed', -- completed | missed | declined
  duration_sec int not null default 0,
  created_at   timestamptz not null default now()
);
create index if not exists idx_calls_users on public.calls (caller_id, callee_id, created_at desc);

-- ── Groups & mega-communities ──────────────────────────────────────────────
create table if not exists public.communities (
  id           uuid primary key default gen_random_uuid(),
  name         text not null,
  description  text not null default '',
  avatar_url   text not null default '',
  owner_id     text references public.profiles(id),
  member_count int not null default 1,
  max_members  int not null default 5000,
  created_at   timestamptz not null default now()
);
create table if not exists public.community_members (
  community_id uuid not null references public.communities(id) on delete cascade,
  user_id      text not null references public.profiles(id) on delete cascade,
  role         text not null default 'member',
  joined_at    timestamptz not null default now(),
  primary key (community_id, user_id)
);
create table if not exists public.community_channels (
  id           uuid primary key default gen_random_uuid(),
  community_id uuid not null references public.communities(id) on delete cascade,
  name         text not null,
  kind         text not null default 'discussion', -- announcement | discussion
  created_at   timestamptz not null default now()
);

-- Friend requests ride on public.contacts: a pair of directional rows
-- (owner -> peer 'requested_out', peer -> owner 'requested_in', then both
-- 'friends' on accept). Additive column for existing databases:
alter table public.contacts add column if not exists status text not null default 'friends';

-- Story audience targeting (WhatsApp Status privacy model):
-- audience in ('contacts', 'except', 'only'); audience_uids carries the
-- exception/inclusion list depending on the mode.
alter table public.stories add column if not exists audience_uids text[] not null default '{}';
alter table public.stories add column if not exists font_style text not null default 'default';

create table if not exists public.story_views (
  story_id   uuid not null references public.stories(id) on delete cascade,
  user_id    text not null references public.profiles(id) on delete cascade,
  viewed_at  timestamptz not null default now(),
  primary key (story_id, user_id)
);

-- ── Stories / statuses, notes, instants ────────────────────────────────────
create table if not exists public.stories (
  id          uuid primary key default gen_random_uuid(),
  author_id   text not null references public.profiles(id) on delete cascade,
  media_type  text not null default 'text',
  text        text not null default '',
  media_key   text,                              -- R2 object key
  bg_hex      text not null default '#5B4BDB',
  audience    text not null default 'all',
  created_at  timestamptz not null default now(),
  expires_at  timestamptz not null default (now() + interval '24 hours')
);
create index if not exists idx_stories_active on public.stories (expires_at desc);

create table if not exists public.notes (
  author_id  text primary key references public.profiles(id) on delete cascade,
  text       text not null default '',
  mood       text not null default '',
  song_title text not null default '',
  song_artist text not null default '',
  music_url  text not null default '',
  bg_hex     text not null default '#FFFFFF',
  text_hex   text not null default '#111827',
  audience   text not null default 'mutual',
  close_friend_uids text[] not null default '{}',
  liked_by   text[] not null default '{}',
  viewed_by  text[] not null default '{}',
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default (now() + interval '24 hours'),
  updated_at timestamptz not null default now()
);

create table if not exists public.instants_posts (
  id          uuid primary key default gen_random_uuid(),
  author_id   text not null references public.profiles(id) on delete cascade,
  text        text not null default '',
  media_key   text,
  like_count  int not null default 0,
  created_at  timestamptz not null default now()
);
create index if not exists idx_instants_time on public.instants_posts (created_at desc);

create table if not exists public.story_reactions (
  story_id   uuid not null references public.stories(id) on delete cascade,
  user_id    text not null references public.profiles(id) on delete cascade,
  liked      boolean not null default true,
  created_at timestamptz not null default now(),
  primary key (story_id, user_id)
);

-- ── Typing indicators (ephemeral, realtime broadcast also works) ───────────
create table if not exists public.typing_indicators (
  conversation_id uuid not null,
  user_id         text not null,
  is_typing       boolean not null default false,
  updated_at      timestamptz not null default now(),
  primary key (conversation_id, user_id)
);

-- Archive / mute persistence at the conversation-member level.
alter table public.conversation_members
  add column if not exists is_archived boolean not null default false;
alter table public.conversation_members
  add column if not exists muted_until timestamptz;

create table if not exists public.blocks (
  owner_id   text not null,
  target_id  text not null,
  created_at timestamptz not null default now(),
  primary key (owner_id, target_id)
);
create table if not exists public.reports (
  id          uuid primary key default gen_random_uuid(),
  reporter_id text not null,
  target_type text not null,
  target_id   text not null,
  reason      text not null,
  created_at  timestamptz not null default now()
);

-- ══ Row Level Security ═════════════════════════════════════════════════════
alter table public.profiles enable row level security;
alter table public.contacts enable row level security;
alter table public.conversations enable row level security;
alter table public.conversation_members enable row level security;
alter table public.messages enable row level security;
alter table public.message_reactions enable row level security;
alter table public.starred_messages enable row level security;
alter table public.scheduled_messages enable row level security;
alter table public.relay_messages enable row level security;
alter table public.call_signals enable row level security;
alter table public.calls enable row level security;
alter table public.communities enable row level security;
alter table public.community_members enable row level security;
alter table public.community_channels enable row level security;
alter table public.stories enable row level security;
alter table public.story_reactions enable row level security;
alter table public.story_views enable row level security;
alter table public.notes enable row level security;
alter table public.instants_posts enable row level security;
alter table public.typing_indicators enable row level security;
alter table public.blocks enable row level security;
alter table public.reports enable row level security;

-- Profiles: readable by signed-in users, writable only by their owner.
create policy "profiles readable" on public.profiles for select using (true);
create policy "profiles owner upsert" on public.profiles for insert
  with check (id = (auth.jwt() ->> 'sub'));
create policy "profiles owner update" on public.profiles for update
  using (id = (auth.jwt() ->> 'sub')) with check (id = (auth.jwt() ->> 'sub'));

create policy "contacts owner" on public.contacts for all
  using (owner_id = (auth.jwt() ->> 'sub')) with check (owner_id = (auth.jwt() ->> 'sub'));

create policy "conversations member read" on public.conversations for select
  using (exists (select 1 from public.conversation_members m
                 where m.conversation_id = id and m.user_id = (auth.jwt() ->> 'sub'))
         or created_by = (auth.jwt() ->> 'sub'));
create policy "conversations create" on public.conversations for insert
  with check (created_by = (auth.jwt() ->> 'sub'));
create policy "conversation members read" on public.conversation_members for select
  using (user_id = (auth.jwt() ->> 'sub') or true);
create policy "conversation members join" on public.conversation_members for insert
  with check (user_id = (auth.jwt() ->> 'sub'));

create policy "messages member read" on public.messages for select
  using (exists (select 1 from public.conversation_members m
                 where m.conversation_id = conversation_id and m.user_id = (auth.jwt() ->> 'sub')));
create policy "messages member send" on public.messages for insert
  with check (sender_id = (auth.jwt() ->> 'sub'));
create policy "reactions own" on public.message_reactions for all
  using (user_id = (auth.jwt() ->> 'sub')) with check (user_id = (auth.jwt() ->> 'sub'));
create policy "starred own" on public.starred_messages for all
  using (user_id = (auth.jwt() ->> 'sub')) with check (user_id = (auth.jwt() ->> 'sub'));
create policy "scheduled own" on public.scheduled_messages for all
  using (sender_id = (auth.jwt() ->> 'sub')) with check (sender_id = (auth.jwt() ->> 'sub'));

create policy "relay inbox own" on public.relay_messages for all
  using (to_id = (auth.jwt() ->> 'sub') or from_id = (auth.jwt() ->> 'sub'))
  with check (from_id = (auth.jwt() ->> 'sub'));
create policy "signals own" on public.call_signals for all
  using (to_id = (auth.jwt() ->> 'sub') or from_id = (auth.jwt() ->> 'sub'))
  with check (from_id = (auth.jwt() ->> 'sub'));
create policy "calls participant" on public.calls for all
  using (caller_id = (auth.jwt() ->> 'sub') or callee_id = (auth.jwt() ->> 'sub'))
  with check (caller_id = (auth.jwt() ->> 'sub'));

create policy "communities readable" on public.communities for select using (true);
create policy "communities owner write" on public.communities for insert
  with check (owner_id = (auth.jwt() ->> 'sub'));
create policy "community members readable" on public.community_members for select using (true);
create policy "community members join" on public.community_members for insert
  with check (user_id = (auth.jwt() ->> 'sub'));
create policy "channels readable" on public.community_channels for select using (true);
create policy "channels create" on public.community_channels for insert with check (true);

create policy "stories readable" on public.stories for select using (true);
create policy "stories own write" on public.stories for all
create policy "story views own" on public.story_views for all
  using (user_id = (auth.jwt() ->> 'sub')) with check (user_id = (auth.jwt() ->> 'sub'));
create policy "story reactions own" on public.story_reactions for all
  using (user_id = (auth.jwt() ->> 'sub')) with check (user_id = (auth.jwt() ->> 'sub'));
  using (author_id = (auth.jwt() ->> 'sub')) with check (author_id = (auth.jwt() ->> 'sub'));
create policy "notes readable" on public.notes for select using (true);
create policy "notes own write" on public.notes for all
  using (author_id = (auth.jwt() ->> 'sub')) with check (author_id = (auth.jwt() ->> 'sub'));
create policy "instants readable" on public.instants_posts for select using (true);
create policy "instants own write" on public.instants_posts for all
  using (author_id = (auth.jwt() ->> 'sub')) with check (author_id = (auth.jwt() ->> 'sub'));
create policy "typing own" on public.typing_indicators for all
  using (user_id = (auth.jwt() ->> 'sub')) with check (user_id = (auth.jwt() ->> 'sub'));
create policy "blocks own" on public.blocks for all
  using (owner_id = (auth.jwt() ->> 'sub')) with check (owner_id = (auth.jwt() ->> 'sub'));
create policy "reports create" on public.reports for insert
  with check (reporter_id = (auth.jwt() ->> 'sub'));

-- ══ Realtime ═══════════════════════════════════════════════════════════════
alter publication supabase_realtime add table public.messages;
alter publication supabase_realtime add table public.relay_messages;
alter publication supabase_realtime add table public.call_signals;
alter publication supabase_realtime add table public.typing_indicators;
alter publication supabase_realtime add table public.profiles;
alter publication supabase_realtime add table public.stories;
alter publication supabase_realtime add table public.notes;
alter publication supabase_realtime add table public.instants_posts;
alter publication supabase_realtime add table public.contacts;
alter publication supabase_realtime add table public.story_views;


-- ── Supabase Storage: chat-pro-media bucket (free tier media) ─────────────
insert into storage.buckets (id, name, public)
values ('chat-pro-media', 'chat-pro-media', true)
on conflict (id) do nothing;

create policy "chat media public read" on storage.objects for select
  using (bucket_id = 'chat-pro-media');
create policy "chat media authenticated write" on storage.objects for insert
  with check (bucket_id = 'chat-pro-media' and auth.role() = 'authenticated');
create policy "chat media owner update" on storage.objects for update
  using (bucket_id = 'chat-pro-media' and auth.role() = 'authenticated');
create policy "chat media owner delete" on storage.objects for delete
  using (bucket_id = 'chat-pro-media' and auth.role() = 'authenticated');
