-- ═══════════════════════════════════════════════════════════════════════════
-- Chat Pro: leaving a conversation instead of deleting it for everyone.
--
-- WHAT THIS CHANGES
-- * public.conversations used to be deletable by its creator, which removed
--   the conversation (and every message in it) for the other person too.
--   The delete policy now allows a member to delete only when nobody else is
--   still in it.
-- * A trigger on public.conversation_members removes the conversation row once
--   the last membership is gone, so no empty conversation is left behind
--   whichever way the last person leaves (leave, account deletion, cleanup).
-- * public.leave_conversation(uuid) removes the caller's membership and deletes
--   the conversation if they were the last member. It returns true when the
--   conversation was deleted, false when others remain.
--
-- WHAT IT DESTROYS: nothing. No row is deleted by running it.
-- SAFE TO RUN TWICE: every statement is guarded or replaceable.
-- ═══════════════════════════════════════════════════════════════════════════

begin;

create or replace function public.conversation_cleanup_on_member_delete()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if not exists (select 1 from public.conversation_members m where m.conversation_id = old.conversation_id) then
    delete from public.conversations c where c.id = old.conversation_id;
  end if;
  return old;
end $$;

revoke all on function public.conversation_cleanup_on_member_delete() from public;
revoke all on function public.conversation_cleanup_on_member_delete() from anon;
revoke all on function public.conversation_cleanup_on_member_delete() from authenticated;

drop trigger if exists conversation_cleanup_on_member_delete on public.conversation_members;
create trigger conversation_cleanup_on_member_delete
  after delete on public.conversation_members
  for each row execute function public.conversation_cleanup_on_member_delete();

drop policy if exists conversations_delete on public.conversations;
create policy conversations_delete on public.conversations for delete to authenticated
  using (
    public.is_conv_member(id)
    and not exists (
      select 1 from public.conversation_members m
       where m.conversation_id = conversations.id and m.user_id <> public.me()
    )
  );

create or replace function public.leave_conversation(p_conversation_id uuid)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare gone boolean := false;
begin
  if auth.uid() is null then raise exception 'not signed in'; end if;
  if not public.is_conv_member(p_conversation_id) then raise exception 'not a member'; end if;
  delete from public.conversation_members
   where conversation_id = p_conversation_id and user_id = public.me();
  if not exists (select 1 from public.conversation_members m where m.conversation_id = p_conversation_id) then
    delete from public.conversations c where c.id = p_conversation_id;
    gone := true;
  end if;
  return gone;
end $$;

revoke all on function public.leave_conversation(uuid) from public;
revoke execute on function public.leave_conversation(uuid) from anon;
grant execute on function public.leave_conversation(uuid) to authenticated;

commit;
