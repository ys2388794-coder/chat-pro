-- ═══════════════════════════════════════════════════════════════════════════
-- Chat Pro: a direct message's recipient must be in that same conversation.
--
-- The old check compared conversation_members.conversation_id with itself, so
-- any membership anywhere satisfied it: a sender could name a mutual friend who
-- was not in the conversation. The recipient is now looked up in this
-- conversation, and the rest of the rule is unchanged: sender must be the
-- caller, the caller must be a member, the direct-peers rule must hold, a
-- direct row needs to_id, and a non-direct row must not have one.
--
-- WHAT IT DESTROYS: nothing.
-- SAFE TO RUN TWICE: drop policy if exists + create.
-- ═══════════════════════════════════════════════════════════════════════════

begin;

drop policy if exists messages_insert on public.messages;
create policy messages_insert on public.messages for insert to authenticated
with check (
  sender_id = public.me()
  and public.is_conv_member(conversation_id)
  and public.direct_peers_ok(conversation_id)
  and case
        when (select c.kind from public.conversations c where c.id = messages.conversation_id) = 'direct'
        then (
          to_id is not null
          and to_id <> public.me()
          and exists (
            select 1 from public.conversation_members m
             where m.conversation_id = messages.conversation_id
               and m.user_id = messages.to_id
          )
          and public.mutual_friends(to_id)
        )
        else (to_id is null)
      end
);

commit;
