-- ═══════════════════════════════════════════════════════════════════════════
-- Chat Pro: messages become a delivery queue.               (PHASE 1: NOT APPLIED)
--
-- Product decision: the server stops being the permanent store of one-to-one
-- messages. A row now exists to carry a sealed body to the recipient's device
-- and is deleted when that device acknowledges it. History lives on the
-- devices, not here.
--
-- SCOPE: direct conversations only. Group and community messages keep today's
-- behaviour (stored, no queue, no expiry), because they are still plaintext
-- and the device-side history work has not reached them.
--
-- WHAT THIS DOES
--   * messages.to_id: the named recipient of a queue row.
--   * messages.expires_at: when an undelivered row stops being deliverable.
--   * a trigger that stamps expires_at on queue rows and refuses a direct
--     message with no recipient.
--   * ack_message(): the single call a device makes after it has stored a
--     message locally. It deletes the row. Idempotent.
--   * purge_expired_messages(): service-role only, for undelivered rows that
--     outlived their retention.
--   * select policy: a queue row is readable by its sender and its named
--     recipient, nobody else, and only until it expires.
--   * insert policy: a direct message must name its recipient, that recipient
--     must be the other member of the conversation, and must be a mutual
--     friend (the friends-only rule is unchanged).
--
-- RETENTION: 14 days for an undelivered row. Long enough that someone offline
-- for two weeks still receives everything; short enough that a message to
-- someone who never comes back cannot pile up. Expired rows are already
-- invisible and unackable before the purge job runs; the purge only reclaims
-- disk. Scheduling the purge needs pg_cron on the hosted project:
--   select cron.schedule('purge-messages', '*/30 * * * *',
--                        $$select public.purge_expired_messages()$$);
-- That is a live change and is not part of this migration.
--
-- WHAT THIS GIVES UP (accepted, and it must be said in the app, not only here):
--   * no server-side history: a device that reinstalls has no messages;
--   * no multi-device: a second device sees only what arrives after it exists;
--   * no recovery after a reinstall or a lost device;
--   * no server-side search or backup, and no server-side export;
--   * the sender's ticks are local; the server cannot report delivery once the
--     row is gone.
--
-- CLIENT CONTRACT (what the app must do):
--   1. send: include to_id = the other member for direct conversations.
--   2. after storing a received row locally: select public.ack_message('<id>').
--      Call it after the local write commits, never before; a lost ack means
--      redelivery, which the client dedupes by message id.
--   3. history: read from the device, not from this table.
--
-- ORDER: after 20261205_04_message_envelope.sql.
-- ROLLBACK: drop the two functions, the trigger and the two columns; restore
-- the messages_select and messages_insert policies from 20261205_02.
-- ═══════════════════════════════════════════════════════════════════════════

begin;

alter table public.messages
  add column if not exists to_id text references public.profiles(id) on delete cascade,
  add column if not exists expires_at timestamptz;

comment on column public.messages.to_id is
  'Named recipient of a delivery-queue row (direct conversations). NULL for group, community and legacy rows, which are not a queue.';
comment on column public.messages.expires_at is
  'When an undelivered queue row stops being deliverable. NULL for non-queue rows, which never expire.';

-- The recipient's fetch and the purge both scan on these.
create index if not exists idx_messages_to_id on public.messages (to_id)
  where to_id is not null;
create index if not exists idx_messages_expires_at on public.messages (expires_at)
  where expires_at is not null;

-- Stamps the retention window and keeps the queue addressing honest.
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

drop trigger if exists messages_queue_guard on public.messages;
create trigger messages_queue_guard
  before insert or update on public.messages
  for each row execute function public.messages_queue_guard();

-- ── policies ───────────────────────────────────────────────────────────────
-- A queue row belongs to two people and to nobody else. Expired rows are gone
-- as far as every client is concerned, purge or no purge.
drop policy if exists messages_select on public.messages;
create policy messages_select on public.messages for select to authenticated
  using (
    (expires_at is null or expires_at > now())
    and case
          when to_id is not null then (sender_id = public.me() or to_id = public.me())
          else public.is_conv_member(conversation_id)
        end
  );

drop policy if exists messages_insert on public.messages;
create policy messages_insert on public.messages for insert to authenticated
  with check (
    sender_id = public.me()
    and public.is_conv_member(conversation_id)
    and public.direct_peers_ok(conversation_id)
    and case
          when (select c.kind from public.conversations c where c.id = conversation_id) = 'direct'
          then to_id is not null
               and to_id <> public.me()
               and exists (select 1 from public.conversation_members m
                            where m.conversation_id = conversation_id and m.user_id = to_id)
               and public.mutual_friends(to_id)
          else to_id is null
        end
  );

-- ── the acknowledgement ────────────────────────────────────────────────────
-- One call, one meaning: this device has stored the message. Only the named
-- recipient may acknowledge, and the row is deleted rather than kept. Safe to
-- repeat: a second call finds nothing and returns false.
create or replace function public.ack_message(p_message_id uuid)
returns boolean
language plpgsql security definer set search_path = public
as $$
begin
  if auth.uid() is null then raise exception 'not signed in'; end if;
  delete from public.messages
   where id = p_message_id
     and to_id = public.me();
  return found;
end $$;
revoke all on function public.ack_message(uuid) from public, anon;
grant execute on function public.ack_message(uuid) to authenticated;

-- ── the purge ──────────────────────────────────────────────────────────────
-- Undelivered rows past their retention. Service role only: no client may
-- delete another user's mail. Returns how many rows it removed.
create or replace function public.purge_expired_messages()
returns integer
language plpgsql security definer set search_path = public
as $$
declare removed integer;
begin
  delete from public.messages where expires_at is not null and expires_at < now();
  get diagnostics removed = row_count;
  return removed;
end $$;
revoke all on function public.purge_expired_messages() from public, anon, authenticated;
grant execute on function public.purge_expired_messages() to service_role;

commit;
