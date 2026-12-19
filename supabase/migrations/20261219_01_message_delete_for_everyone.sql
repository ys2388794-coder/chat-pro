-- ═══════════════════════════════════════════════════════════════════════════
-- Chat Pro: "delete for everyone", two hours, sender only.
--
-- WHAT THIS CHANGES
-- * public.messages gains two columns: deleted_at and deleted_by. A deleted
--   message is not removed from the table: its content is emptied and the row
--   stays as a tombstone, so both sides see "deleted" in place of the bubble
--   instead of a hole in the thread.
-- * public.delete_message_for_everyone(uuid) is the only way to do it. It
--   refuses anyone who is not the sender, refuses a message older than two
--   hours, and empties body, media_key, media_path, file_name,
--   file_size_bytes, duration_ms and metadata. Nothing else about the row
--   changes. media_path is the storage object path the attachment is fetched
--   by (see 20261205_06), so it goes with the rest: a tombstone must not keep
--   a working pointer to the file.
--
-- WHAT IT DESTROYS: message content, and only when the sender calls the
-- function on their own message inside the window. No row is deleted.
-- SAFE TO RUN TWICE: every statement is guarded or replaceable.
--
-- WHAT IT DOES NOT TOUCH: the sealing path. body is the ciphertext the app
-- already writes; emptying it removes the ciphertext and nothing else. No key,
-- no envelope shape, no attachment encryption changes here.
-- ═══════════════════════════════════════════════════════════════════════════

begin;

alter table public.messages
  add column if not exists deleted_at timestamptz,
  add column if not exists deleted_by text references public.profiles(id);

comment on column public.messages.deleted_at is
  'Set when the sender deleted the message for everyone. The row is a tombstone.';
comment on column public.messages.deleted_by is
  'Who deleted it for everyone. Only ever the sender.';

create index if not exists idx_messages_deleted
  on public.messages (conversation_id, deleted_at)
  where deleted_at is not null;

create or replace function public.delete_message_for_everyone(p_message_id uuid)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_sender text;
  v_created timestamptz;
  v_deleted timestamptz;
begin
  select m.sender_id, m.created_at, m.deleted_at
    into v_sender, v_created, v_deleted
    from public.messages m
   where m.id = p_message_id;

  if v_sender is null then
    return false;
  end if;

  -- Only the sender may delete their own message for everyone.
  if v_sender <> auth.uid()::text then
    raise exception 'not the sender' using errcode = '42501';
  end if;

  -- Already a tombstone: nothing to do, and no error for a retry.
  if v_deleted is not null then
    return true;
  end if;

  -- Two hours, like WhatsApp.
  if v_created < now() - interval '2 hours' then
    raise exception 'the two hour window has passed' using errcode = '22007';
  end if;

  update public.messages
     set body = '',
         media_key = null,
         media_path = null,
         file_name = null,
         file_size_bytes = null,
         duration_ms = null,
         metadata = '{}'::jsonb,
         deleted_at = now(),
         deleted_by = auth.uid()::text
   where id = p_message_id;

  return true;
end $$;

revoke all on function public.delete_message_for_everyone(uuid) from public;
revoke all on function public.delete_message_for_everyone(uuid) from anon;
grant execute on function public.delete_message_for_everyone(uuid) to authenticated;

-- Members of the conversation may already read the row; the tombstone is what
-- they read. Nothing here opens an UPDATE policy on public.messages: the
-- function above is the only writer.

commit;
