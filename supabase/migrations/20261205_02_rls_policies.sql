-- ═══════════════════════════════════════════════════════════════════════════
-- Chat Pro: row level security.                          (PHASE 1: NOT APPLIED)
--
-- Replaces every "app client access ... using (true) with check (true)" policy
-- (22 table policies plus the storage.objects policies) with per-user policies
-- keyed on auth.uid(). Requires the app to sign in through Supabase Auth.
--
-- WHAT IT DESTROYS: no data. It drops the old open policies and, from the
-- moment it is applied, an anon-key client with no signed-in user can read and
-- write nothing, and Clerk-era rows (non-uuid ids) are unreachable to everyone.
-- Apply it only together with the app build that signs in through Supabase
-- Auth; the currently shipped Clerk build stops working the moment this lands.
-- Rollback: re-create the old "app client access" policies (see schema.sql).
--
-- User ids are text columns holding auth.uid()::text, so every check compares
-- to public.me().
-- ═══════════════════════════════════════════════════════════════════════════

begin;

-- ── helpers ────────────────────────────────────────────────────────────────
create or replace function public.me() returns text
language sql stable as $$ select auth.uid()::text $$;

create or replace function public.is_uuid_text(t text) returns boolean
language sql immutable as $$
  select t ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
$$;

-- Definer functions read the membership tables without re-entering their own
-- policies (which would recurse).
create or replace function public.is_conv_member(c uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.conversation_members
                 where conversation_id = c and user_id = public.me())
$$;
create or replace function public.is_conv_admin(c uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.conversation_members
                 where conversation_id = c and user_id = public.me()
                   and role in ('owner', 'admin'))
$$;
create or replace function public.is_conv_creator(c uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.conversations
                 where id = c and created_by = public.me())
$$;
create or replace function public.is_community_member(c uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.community_members
                 where community_id = c and user_id = public.me())
$$;
create or replace function public.is_community_owner(c uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.communities
                 where id = c and owner_id = public.me())
$$;
-- Either side has blocked the other. Blocking wins over friendship: it stops
-- messages, calls, requests and audience visibility without deleting the
-- friend rows, so unblocking restores the friendship.
create or replace function public.is_blocked_either(other text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.blocks
                 where (owner_id = public.me() and target_id = other)
                    or (owner_id = other and target_id = public.me()))
$$;
-- True when `requester` sent me a request I have not answered yet.
create or replace function public.has_incoming_request_from(requester text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.contacts
                 where owner_id = public.me() and peer_id = requester
                   and status in ('requested_in', 'friends'))
$$;
-- Accepted friendship = BOTH directional rows are 'friends'. A request leaves
-- the pair as requested_out / requested_in, which never counts.
create or replace function public.mutual_friends(other text) returns boolean
language sql stable security definer set search_path = public as $$
  select not public.is_blocked_either(other)
     and exists (select 1 from public.contacts
                 where owner_id = public.me() and peer_id = other and status = 'friends')
     and exists (select 1 from public.contacts
                 where owner_id = other and peer_id = public.me() and status = 'friends')
$$;
-- True when `other` has sent me a request (or we are already friends): the
-- only state from which I may mark my own row 'friends'.
create or replace function public.other_side_allows_friends(other text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.contacts
                 where owner_id = other and peer_id = public.me()
                   and status in ('requested_out', 'friends'))
$$;
-- Direct chats: every other member must still be a mutual friend of the
-- sender. Groups and community channels are decided when members are added.
create or replace function public.direct_peers_ok(c uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select case
    when (select kind from public.conversations where id = c) <> 'direct' then true
    else not exists (select 1 from public.conversation_members m
                     where m.conversation_id = c and m.user_id <> public.me()
                       and not public.mutual_friends(m.user_id))
  end
$$;

-- Audiences are permissions, using the MUTUAL friendship and honouring blocks.
create or replace function public.story_visible(author text, aud text, uids text[]) returns boolean
language sql stable security definer set search_path = public as $$
  select author = public.me()
      or (not public.is_blocked_either(author) and (
            aud = 'all'
         or (aud = 'contacts' and public.mutual_friends(author))
         or (aud = 'except'   and public.mutual_friends(author) and not (public.me() = any(uids)))
         or (aud = 'only'     and public.me() = any(uids))))
$$;
create or replace function public.note_visible(author text, aud text, close_uids text[]) returns boolean
language sql stable security definer set search_path = public as $$
  select author = public.me()
      or (not public.is_blocked_either(author) and (
            (aud = 'mutual' and public.mutual_friends(author))
         or (aud = 'close'  and public.me() = any(close_uids))))
$$;

-- ── drop the open policies ─────────────────────────────────────────────────
do $$
declare t text;
begin
  foreach t in array array[
    'profiles','contacts','conversations','conversation_members','messages',
    'message_reactions','starred_messages','scheduled_messages','relay_messages',
    'call_signals','calls','communities','community_members','community_channels',
    'stories','story_reactions','story_views','notes','instants_posts',
    'typing_indicators','blocks','reports']
  loop
    execute format('drop policy if exists "app client access" on public.%I', t);
    execute format('alter table public.%I enable row level security', t);
  end loop;
end $$;

-- ── profiles: directory is readable by signed-in users; each user writes only their own row.
-- No insert/delete policy: rows are created by the auth trigger and removed with the auth user.
-- Clerk-era rows (non-uuid ids) are hidden.
create policy profiles_select on public.profiles for select to authenticated
  using (public.is_uuid_text(id));
create policy profiles_update_own on public.profiles for update to authenticated
  using (id = public.me()) with check (id = public.me());

-- ── contacts: friend requests are a pair of directional rows.
create policy contacts_select on public.contacts for select to authenticated
  using (owner_id = public.me() or peer_id = public.me());
create policy contacts_insert on public.contacts for insert to authenticated
  with check (((owner_id = public.me() and peer_id <> public.me() and status = 'requested_out')
            or (peer_id  = public.me() and owner_id <> public.me() and status = 'requested_in'))
           and not public.is_blocked_either(case when owner_id = public.me() then peer_id else owner_id end));
-- Own row: yes, but it can become 'friends' only after the other side has
-- sent a request (nobody can make themselves someone's friend). The other
-- side's row: only to accept a request I received.
create policy contacts_update on public.contacts for update to authenticated
  using (owner_id = public.me()
         or (peer_id = public.me() and public.has_incoming_request_from(owner_id)))
  with check ((owner_id = public.me()
               and (status <> 'friends' or public.other_side_allows_friends(peer_id)))
           or (peer_id = public.me() and status = 'friends'
               and public.has_incoming_request_from(owner_id)));
create policy contacts_delete on public.contacts for delete to authenticated
  using (owner_id = public.me() or peer_id = public.me());

-- ── conversations / members
create policy conversations_select on public.conversations for select to authenticated
  using (public.is_conv_member(id) or created_by = public.me());
create policy conversations_insert on public.conversations for insert to authenticated
  with check (created_by = public.me());
create policy conversations_update on public.conversations for update to authenticated
  using (public.is_conv_member(id)) with check (public.is_conv_member(id));
create policy conversations_delete on public.conversations for delete to authenticated
  using (created_by = public.me());

create policy conv_members_select on public.conversation_members for select to authenticated
  using (user_id = public.me() or public.is_conv_member(conversation_id));
-- FRIENDS-ONLY RULE. Members are added by the conversation creator or an
-- admin, and every member other than the adder must be a mutual friend of the
-- adder. A conversation row alone has no members, so the check lives here.
-- The creator may add themself (self-chat, or the first row of any chat).
create policy conv_members_insert on public.conversation_members for insert to authenticated
  with check ((public.is_conv_creator(conversation_id) or public.is_conv_admin(conversation_id))
              and (user_id = public.me() or public.mutual_friends(user_id)));
-- No community clause: community channel chat is not server-backed today
-- (the app's channel conversation ids are not uuids), so nothing needs to
-- join community conversations without being a friend.
create policy conv_members_update on public.conversation_members for update to authenticated
  using (user_id = public.me() or public.is_conv_admin(conversation_id))
  with check (user_id = public.me() or public.is_conv_admin(conversation_id));
create policy conv_members_delete on public.conversation_members for delete to authenticated
  using (user_id = public.me() or public.is_conv_admin(conversation_id));

-- ── messages and per-message data
create policy messages_select on public.messages for select to authenticated
  using (public.is_conv_member(conversation_id));
create policy messages_insert on public.messages for insert to authenticated
  with check (sender_id = public.me() and public.is_conv_member(conversation_id)
              and public.direct_peers_ok(conversation_id));
create policy messages_update on public.messages for update to authenticated
  using (sender_id = public.me()) with check (sender_id = public.me());
create policy messages_delete on public.messages for delete to authenticated
  using (sender_id = public.me());

-- The sub-select on messages is itself filtered by messages_select.
create policy reactions_select on public.message_reactions for select to authenticated
  using (exists (select 1 from public.messages m where m.id = message_id));
create policy reactions_insert on public.message_reactions for insert to authenticated
  with check (user_id = public.me() and exists (select 1 from public.messages m where m.id = message_id));
create policy reactions_delete on public.message_reactions for delete to authenticated
  using (user_id = public.me());

create policy starred_all on public.starred_messages for all to authenticated
  using (user_id = public.me()) with check (user_id = public.me());

create policy scheduled_all on public.scheduled_messages for all to authenticated
  using (sender_id = public.me())
  with check (sender_id = public.me() and public.is_conv_member(conversation_id)
              and public.direct_peers_ok(conversation_id));

-- ── relay inbox and call signalling: sender writes (to a mutual friend only), recipient reads and deletes.
create policy relay_select on public.relay_messages for select to authenticated
  using (to_id = public.me() or from_id = public.me());
create policy relay_insert on public.relay_messages for insert to authenticated
  with check (from_id = public.me() and (to_id = public.me() or public.mutual_friends(to_id)));
create policy relay_delete on public.relay_messages for delete to authenticated
  using (to_id = public.me() or from_id = public.me());

create policy signals_select on public.call_signals for select to authenticated
  using (to_id = public.me() or from_id = public.me());
create policy signals_insert on public.call_signals for insert to authenticated
  with check (from_id = public.me() and (to_id = public.me() or public.mutual_friends(to_id)));
create policy signals_delete on public.call_signals for delete to authenticated
  using (to_id = public.me() or from_id = public.me());

-- ── call history: either party may log it.
create policy calls_select on public.calls for select to authenticated
  using (caller_id = public.me() or callee_id = public.me());
create policy calls_insert on public.calls for insert to authenticated
  with check (caller_id = public.me() or callee_id = public.me());
create policy calls_delete on public.calls for delete to authenticated
  using (caller_id = public.me() or callee_id = public.me());

-- ── communities: discoverable by signed-in users; the owner manages them.
create policy communities_select on public.communities for select to authenticated
  using (owner_id is null or public.is_uuid_text(owner_id));
create policy communities_insert on public.communities for insert to authenticated
  with check (owner_id = public.me());
create policy communities_update on public.communities for update to authenticated
  using (owner_id = public.me()) with check (owner_id = public.me());
create policy communities_delete on public.communities for delete to authenticated
  using (owner_id = public.me());

create policy com_members_select on public.community_members for select to authenticated
  using (user_id = public.me() or public.is_community_member(community_id)
         or public.is_community_owner(community_id));
create policy com_members_insert on public.community_members for insert to authenticated
  with check (user_id = public.me()
              and (role = 'member' or public.is_community_owner(community_id)));
create policy com_members_update on public.community_members for update to authenticated
  using (public.is_community_owner(community_id)) with check (public.is_community_owner(community_id));
create policy com_members_delete on public.community_members for delete to authenticated
  using (user_id = public.me() or public.is_community_owner(community_id));

create policy com_channels_select on public.community_channels for select to authenticated
  using (true);
create policy com_channels_write on public.community_channels for all to authenticated
  using (public.is_community_owner(community_id)) with check (public.is_community_owner(community_id));

-- ── stories: the audience setting becomes a permission, not a UI filter.
-- Values: all | contacts | except | only. Any other value is visible to the author only.
create policy stories_select on public.stories for select to authenticated
  using (public.story_visible(author_id, audience, audience_uids));
create policy stories_write on public.stories for all to authenticated
  using (author_id = public.me()) with check (author_id = public.me());

-- The sub-selects are filtered by stories_select.
create policy story_views_select on public.story_views for select to authenticated
  using (user_id = public.me()
         or exists (select 1 from public.stories s where s.id = story_id and s.author_id = public.me()));
create policy story_views_write on public.story_views for all to authenticated
  using (user_id = public.me())
  with check (user_id = public.me() and exists (select 1 from public.stories s where s.id = story_id));

create policy story_reactions_select on public.story_reactions for select to authenticated
  using (user_id = public.me()
         or exists (select 1 from public.stories s where s.id = story_id and s.author_id = public.me()));
create policy story_reactions_write on public.story_reactions for all to authenticated
  using (user_id = public.me())
  with check (user_id = public.me() and exists (select 1 from public.stories s where s.id = story_id));

-- ── notes: audience is a permission. mutual = friends, close = listed uids.
-- liked_by / viewed_by are changed only through note_set_flag() below.
create policy notes_select on public.notes for select to authenticated
  using (public.note_visible(author_id, audience, close_friend_uids));
create policy notes_write on public.notes for all to authenticated
  using (author_id = public.me()) with check (author_id = public.me());

-- ── instants feed: readable by signed-in users (Clerk-era posts hidden); author writes.
create policy instants_select on public.instants_posts for select to authenticated
  using (public.is_uuid_text(author_id));
create policy instants_insert on public.instants_posts for insert to authenticated
  with check (author_id = public.me());
create policy instants_update on public.instants_posts for update to authenticated
  using (author_id = public.me()) with check (author_id = public.me());
create policy instants_delete on public.instants_posts for delete to authenticated
  using (author_id = public.me());

-- ── typing indicators
create policy typing_select on public.typing_indicators for select to authenticated
  using (public.is_conv_member(conversation_id));
create policy typing_write on public.typing_indicators for all to authenticated
  using (user_id = public.me())
  with check (user_id = public.me() and public.is_conv_member(conversation_id));

-- ── blocks and reports
-- Owner only: a blocked user must not be able to see that they are blocked.
-- The block checks above run as definer, so they still see both directions.
create policy blocks_select on public.blocks for select to authenticated
  using (owner_id = public.me());
create policy blocks_write on public.blocks for all to authenticated
  using (owner_id = public.me()) with check (owner_id = public.me());
create policy reports_insert on public.reports for insert to authenticated
  with check (reporter_id = public.me());
create policy reports_select on public.reports for select to authenticated
  using (reporter_id = public.me());

-- ── RPCs for the three writes that touch another user's row.
create or replace function public.like_instant(p_post_id uuid) returns void
language sql security definer set search_path = public as $$
  update public.instants_posts set like_count = like_count + 1
  where id = p_post_id and public.is_uuid_text(author_id) and auth.uid() is not null;
$$;

create or replace function public.join_community(p_community_id uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'not signed in'; end if;
  insert into public.community_members (community_id, user_id, role)
  values (p_community_id, public.me(), 'member')
  on conflict do nothing;
  update public.communities c set member_count =
    (select count(*) from public.community_members m where m.community_id = c.id)
  where c.id = p_community_id;
end $$;

-- Adds or removes the caller's uid in a note's liked_by / viewed_by, only on a note the caller may see.
create or replace function public.note_set_flag(p_author text, p_column text, p_add boolean) returns void
language plpgsql security definer set search_path = public as $$
declare n public.notes;
begin
  if auth.uid() is null then raise exception 'not signed in'; end if;
  if p_column not in ('liked_by', 'viewed_by') then raise exception 'bad column'; end if;
  select * into n from public.notes where author_id = p_author;
  if not found or not public.note_visible(n.author_id, n.audience, n.close_friend_uids) then return; end if;
  if p_column = 'liked_by' then
    update public.notes set liked_by = case when p_add
      then (select array(select distinct unnest(liked_by || public.me()))) else array_remove(liked_by, public.me()) end
      where author_id = p_author;
  else
    update public.notes set viewed_by = case when p_add
      then (select array(select distinct unnest(viewed_by || public.me()))) else array_remove(viewed_by, public.me()) end
      where author_id = p_author;
  end if;
end $$;

revoke all on function public.like_instant(uuid), public.join_community(uuid),
  public.note_set_flag(text, text, boolean) from public, anon;
grant execute on function public.like_instant(uuid), public.join_community(uuid),
  public.note_set_flag(text, text, boolean) to authenticated;

-- ── storage.objects (buckets chat-pro-media, chat-pro).
-- Reads stay public: both buckets are public, and the app stores public URLs.
-- Writes need a signed-in user; changing or deleting an object needs to be its uploader.
do $$
declare p text;
begin
  foreach p in array array[
    'chat media public read','chat media app insert','chat media app update',
    'chat media app delete','chat media authenticated write','chat media owner update',
    'chat media owner delete']
  loop
    execute format('drop policy if exists %I on storage.objects', p);
  end loop;
end $$;
create policy "chat media public read" on storage.objects for select
  using (bucket_id in ('chat-pro-media', 'chat-pro'));
create policy "chat media insert signed in" on storage.objects for insert to authenticated
  with check (bucket_id in ('chat-pro-media', 'chat-pro'));
create policy "chat media update own" on storage.objects for update to authenticated
  using (bucket_id in ('chat-pro-media', 'chat-pro') and owner_id = public.me())
  with check (bucket_id in ('chat-pro-media', 'chat-pro') and owner_id = public.me());
create policy "chat media delete own" on storage.objects for delete to authenticated
  using (bucket_id in ('chat-pro-media', 'chat-pro') and owner_id = public.me());

commit;
