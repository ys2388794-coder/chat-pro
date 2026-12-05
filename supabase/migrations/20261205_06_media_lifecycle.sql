-- ═══════════════════════════════════════════════════════════════════════════
-- Chat Pro: attachment bytes follow the message.            (PHASE 1: NOT APPLIED)
--
-- A queue row is deleted on ack (05), but the file it points at was
-- not: the object sat in a public bucket with a permanent URL. This closes
-- that hole and the two related ones.
--
-- WHAT THIS DOES
--   1. buckets become private; a download needs a signed URL, and creating one
--      requires a SELECT policy, so only participants can ask for it.
--   2. messages.media_path holds the object path (media_key holds a full public
--      URL today, which cannot be matched against storage.objects.name).
--   3. the recipient may DELETE the object while the message still exists, so
--      the client can remove the bytes and then ack.
--   4. a block drops queued rows between the pair instead of leaving them to
--      expire, and a queue row from a blocked sender is unreadable.
--
-- ORDER OF OPERATIONS ON THE CLIENT (this is the contract, and it matters):
--   receive a row -> store the message locally -> download and store every
--   media object -> delete those objects with the Storage API -> ack_message().
--   Ack only when all three happened. If a download fails, do not ack: the row
--   stays deliverable for its 14 days and the device can retry. A lost object
--   delete is caught by the orphan sweep below.
--
-- WHY SQL CANNOT DO THE DELETE ITSELF
--   Supabase's docs are explicit: "Deleting objects should always be done via
--   the Storage API and NOT via a SQL query. Deleting objects via a SQL query
--   will not remove the object from the bucket and will result in the object
--   being orphaned." So the delete is the client's call, authorised by the
--   policy here, and the backstop is a scheduled sweep.
--
-- THE BACKSTOP (not in this migration)
--   There is no rule in Supabase Storage that deletes an object because no row
--   references it. Bucket lifecycle policies exist, but they only expire
--   NONCURRENT versions, do nothing until versioning is turned on for the
--   bucket, and reject every filter but {} - they cannot see a Postgres row.
--   So the backstop is a scheduled job that calls the Storage API with the
--   service key and removes chat-media objects older than 7 days that no
--   message references: supabase/functions/purge-orphan-media/ (code only,
--   not deployed).
--
-- WHAT THIS BREAKS, and it is bigger than the message table
--   Every stored image URL in the app becomes dead when the buckets go private:
--   chat photos, voice notes, avatars, covers, stories and instants all use
--   getPublicUrl today. This migration must go live ONLY with a client build
--   that requests signed URLs for every one of those surfaces (and derives the
--   object path from a stored URL for rows written before media_path existed).
--
-- ORDER: after 20261205_05_message_queue.sql.
-- ROLLBACK: set the buckets public again, drop the policies added here, drop
--   media_path, and restore messages_select from 05.
-- ═══════════════════════════════════════════════════════════════════════════

begin;

-- ── 1. the object path, so a policy can match a row to an object ───────────
alter table public.messages add column if not exists media_path text;
comment on column public.messages.media_path is
  'Storage object path inside the media bucket. media_key may hold a legacy public URL; this is the path the Storage API needs.';

-- ── 2. private buckets ────────────────────────────────────────────────────
update storage.buckets set public = false
 where id in ('chat-pro-media', 'chat-pro');

drop policy if exists "chat media public read" on storage.objects;

-- Participants only. A queue row is visible to its sender and its recipient
-- (05), so this subquery inherits exactly that rule.
create policy "chat media participant read" on storage.objects for select to authenticated
  using (
    bucket_id in ('chat-pro-media', 'chat-pro')
    and (
      owner_id = public.me()
      or exists (
        select 1 from public.messages m
         where m.media_path = storage.objects.name
           and (m.to_id = public.me()
                or (m.to_id is null and public.is_conv_member(m.conversation_id)))
      )
    )
  );

-- The recipient must be able to remove the bytes before acking, while the row
-- still exists to authorise it. The uploader keeps their own delete right.
drop policy if exists "chat media delete own" on storage.objects;
create policy "chat media participant delete" on storage.objects for delete to authenticated
  using (
    bucket_id in ('chat-pro-media', 'chat-pro')
    and (
      owner_id = public.me()
      or exists (select 1 from public.messages m
                  where m.media_path = storage.objects.name and m.to_id = public.me())
    )
  );

-- ── 3. blocking drops queued rows ─────────────────────────────────────────
-- A queued message from someone you just blocked is not delivered and not
-- kept. Any media on those rows becomes an orphan for the sweep.
create or replace function public.drop_blocked_queue_rows()
returns trigger
language plpgsql security definer set search_path = public
as $$
begin
  delete from public.messages
   where to_id is not null
     and ((sender_id = new.owner_id and to_id = new.target_id)
       or (sender_id = new.target_id and to_id = new.owner_id));
  return new;
end $$;

drop trigger if exists blocks_drop_queue on public.blocks;
create trigger blocks_drop_queue
  after insert on public.blocks
  for each row execute function public.drop_blocked_queue_rows();

-- And a queue row from a blocked sender is unreadable, so a row that survived
-- (a race, or a block written while the row existed) cannot be read or acked.
drop policy if exists messages_select on public.messages;
create policy messages_select on public.messages for select to authenticated
  using (
    (expires_at is null or expires_at > now())
    and case
          when to_id is not null then
            (sender_id = public.me() or to_id = public.me())
            and not public.is_blocked_either(sender_id)
          else public.is_conv_member(conversation_id)
        end
  );

commit;
