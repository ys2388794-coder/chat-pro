-- ═══════════════════════════════════════════════════════════════════════════
-- Chat Pro: group rows expire too.                            (PHASE 1: NOT APPLIED)
--
-- Product decision: the server is a delivery buffer for groups as well, not a
-- store of group history. 04 left group rows with expires_at null, so nothing
-- ever removed them and group history accumulated on the server for as long as
-- the project lived. That contradicted what the app tells people about
-- server-side retention, and it was true only for one-to-one chats.
--
-- RETENTION: 30 days from creation. Long enough that a member away for a few
-- weeks still catches up, short enough that the server does not quietly become
-- the permanent archive of every group.
--
-- WHAT THIS DOES
--   * the queue guard stamps expires_at = now() + 30 days on a group row at
--     insert time, the same way it stamps 14 days on a queue row. Nothing has
--     to run on a schedule for the expiry to be true.
--   * nothing else. purge_expired_messages() already deletes every row whose
--     expires_at has passed, regardless of to_id, so it covers group rows
--     without a change (test 16.2 pins that).
--   * the select policy already reads (expires_at is null or expires_at >
--     now()), so an expired group row is invisible to clients before the purge
--     runs, exactly like an expired queue row.
--
-- WHAT THIS GIVES UP (and the app wording has to match it):
--   * a member offline for more than 30 days does not receive the group
--     messages they missed. The row is gone; there is no server history to
--     catch up from. This is the only retention the server has for group
--     content, so it is also the whole of what a device can recover.
--   * attachments follow the message: the media object is orphaned once the
--     row is purged and is removed by the orphan sweep (05).
--
-- SCOPE: group conversations only. Community channels keep today's behaviour
-- (no expiry), because a community feed is a different product surface and
-- whether its posts may disappear after 30 days is not a decision this
-- migration makes. The guard refuses to_id on those rows exactly as before.
--
-- EXISTING ROWS: not touched. Rows written before this migration keep
-- expires_at null and live on the server. Stamping them from created_at would
-- make every group message older than 30 days vanish for every user at once,
-- which is a data decision and a cutover step, not a migration:
--   update public.messages m set expires_at = m.created_at + interval '30 days'
--    where m.to_id is null
--      and m.expires_at is null
--      and exists (select 1 from public.conversations c
--                   where c.id = m.conversation_id and c.kind = 'group');
-- Run it only when the client reads group history from the device, and count
-- the rows it would affect before running it.
--
-- ORDER: after 20261205_07_media_index.sql.
-- ROLLBACK: restore messages_queue_guard() from 05 (the group branch
-- stamps nothing there), restore the expires_at column comment, and
--   update public.messages set expires_at = null where to_id is null;
-- to un-expire rows already stamped.
-- ═══════════════════════════════════════════════════════════════════════════

begin;

create or replace function public.messages_queue_guard()
returns trigger
language plpgsql security definer set search_path = public
as $$
declare conv_kind text;
begin
  select c.kind into conv_kind from public.conversations c where c.id = new.conversation_id;

  if conv_kind = 'direct' then
    if new.to_id is null then
      raise exception 'direct_message_needs_recipient'
        using errcode = '23514',
              hint = 'set to_id to the other member of the conversation';
    end if;
    if new.to_id = new.sender_id then
      raise exception 'direct_message_to_self' using errcode = '23514';
    end if;
    new.expires_at := coalesce(new.expires_at, now() + interval '14 days');
  elsif conv_kind = 'group' then
    if new.to_id is not null then
      raise exception 'only_direct_messages_are_queued'
        using errcode = '23514',
              hint = 'group and community messages carry no to_id';
    end if;
    -- Insert only. A row written before this migration has no expiry, and an
    -- edit to it must not hand it a fresh 30 days.
    if tg_op = 'INSERT' then
      new.expires_at := coalesce(new.expires_at, now() + interval '30 days');
    end if;
  elsif new.to_id is not null then
    raise exception 'only_direct_messages_are_queued'
      using errcode = '23514',
            hint = 'group and community messages carry no to_id';
  end if;

  if tg_op = 'UPDATE' and new.to_id is distinct from old.to_id then
    raise exception 'queue_recipient_is_immutable' using errcode = '23514';
  end if;

  return new;
end $$;

comment on column public.messages.expires_at is
  'When a row stops being deliverable or readable: 14 days for an undelivered queue row, 30 days for a group row. NULL for community and legacy rows, which do not expire.';

commit;
