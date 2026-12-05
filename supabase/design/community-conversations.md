# Community channels as real conversations (design, NOT applied)

Status: proposal. No migration is included in `supabase/migrations/`, nothing
here has been applied to any project. It is written so the cutover can keep
communities usable instead of shipping them as dead rooms.

## What the code does today (verified)

- `communities`, `community_channels` (`kind`: announcement | discussion) and
  `community_members` exist, and `join_community()` already inserts a
  membership and recounts `communities.member_count` under RLS.
- `communities_screen.dart` opens a channel with
  `ChatScreen(conversationId: 'com_<communityId>_<channelId>', kind: 'community')`.
- `chat_screen.dart` treats `kind == 'community'` as a group, and a group
  thread needs a uuid conversation id (`_groupRemoteId` only accepts `grp_`).
  So a community thread has no server conversation, `_initRemoteSync` returns
  early, and sending shows "Messages in this chat are not available yet"
  (`_blockedByNoServerPath`).
- Net effect: community channels cannot carry a message at all. Removing the
  old policy clause that let non-friends join community conversations changed
  nothing for users, because no community conversation exists to join. That is
  why the fix has to be the linkage below, not a policy.

## What already fits

- `conversations.community_id` exists and is unused.
- `conversations.kind` already allows `'community'`.
- `messages` policies are membership-based (`is_conv_member`), so they need no
  change once members are real.
- `direct_peers_ok()` only constrains `kind = 'direct'`, so a community
  conversation can hold members who are not friends of each other, which is
  exactly what a community is. Direct chats stay friends-only.

## The four gaps

1. **No conversation per channel.** Each channel needs one `conversations` row
   (`kind = 'community'`, `community_id`, `created_by` = community owner) and a
   way back from channel to conversation.

2. **Members cannot join.** `conv_members_insert` requires the conversation
   creator/admin plus a mutual friendship. A community member is neither. This
   needs a security-definer RPC, like `join_community`:

   ```sql
   create or replace function public.join_community_channel(p_channel uuid)
   returns uuid language plpgsql security definer set search_path = public as $$
   declare c public.community_channels; conv uuid;
   begin
     if auth.uid() is null then raise exception 'not signed in'; end if;
     select * into c from public.community_channels where id = p_channel;
     if not found then raise exception 'no such channel'; end if;
     if not public.is_community_member(c.community_id) then
       raise exception 'join the community first';
     end if;
     select id into conv from public.conversations
       where community_id = c.community_id and channel_id = c.id;
     if conv is null then
       insert into public.conversations (kind, community_id, channel_id, created_by)
       values ('community', c.community_id, c.id,
               (select owner_id from public.communities where id = c.community_id))
       returning id into conv;
     end if;
     insert into public.conversation_members (conversation_id, user_id, role)
     values (conv, public.me(), 'member') on conflict do nothing;
     return conv;
   end $$;
   ```
   with `alter table public.conversations add column if not exists channel_id uuid
   references public.community_channels(id) on delete cascade;` and a unique
   index on `(community_id, channel_id)`.

3. **Announcement channels.** `community_channels.kind = 'announcement'` means
   admins broadcast only. The rule belongs in `messages_insert`, joined through
   the conversation's channel, for example through a helper
   `channel_allows_post(conv)` that returns true unless the channel is an
   announcement and the caller is not the community owner.

4. **Leaving a community** should drop its channel memberships, or a former
   member keeps reading every channel: a `leave_community(p_community uuid)`
   definer RPC that deletes the `community_members` row and the caller's
   `conversation_members` rows for that community's conversations.

## App changes

- `communities_screen.dart`: replace
  `conversationId: 'com_<comId>_<chId>'` with
  `await client.rpc('join_community_channel', params: {'p_channel': ch['id']})`
  and pass the returned uuid as `conversationId` with `kind: 'group'` (a real
  conversation), keeping the channel name in the title.
- `chat_screen.dart`: `_groupRemoteId` can then accept a plain uuid, and the
  `com_` branch and `_blockedByNoServerPath` notice go away.
- Realtime: `subscribeToMessages` already keys on the conversation id, so
  channel messages arrive with no extra work.

## What is still a product decision (for the user, not for me)

- Community channels are open to every member of the community, friends or
  not. Groups built in the app (kind `group`) currently require every member to
  be a mutual friend of whoever adds them, so a group cannot hold a stranger.
  Should groups follow communities (anyone invited can join) or stay
  friends-only? Direct chats stay friends-only either way.
- Announcement channels: should members be able to react and reply in-thread,
  or read only?
