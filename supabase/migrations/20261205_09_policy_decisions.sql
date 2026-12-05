-- ═══════════════════════════════════════════════════════════════════════════
-- Chat Pro: decision record, not a schema change.             (PHASE 1: NOT APPLIED)
--
-- Recorded here, and on the policy object itself, so the next person to read
-- messages_select finds the reason before the diff.
--
-- messages_select (05) branches on to_id. A queue row is sender-or-recipient
-- and the block check applies. A group row is conversation membership only,
-- and the block check does not apply: a member who has blocked another member
-- still reads that member's group messages.
--
-- That asymmetry is the decision, taken deliberately on 2026-12-05.
--   * Hiding a blocked person's group messages is a different feature from
--     refusing their direct messages.
--   * In a group it surprises people mid-thread: replies keep arriving to
--     something they can no longer see, and the conversation stops making
--     sense.
--   * The messengers people already use behave the way this policy does.
--
-- Do not "fix" it by moving the block check into the else branch. That would
-- silently remove other people's messages from a group conversation for anyone
-- who blocks one member, which is not what blocking means here. Blocking a
-- person still stops their direct messages (05 drops queued rows between the
-- pair) and their friend-only surfaces.
--
-- Test 14.10 pins the behaviour and test 16.5 pins this record's presence.
-- ═══════════════════════════════════════════════════════════════════════════

begin;

comment on policy messages_select on public.messages is
  'Queue rows (to_id set): sender or named recipient, and a block between the pair hides them. Group rows (to_id null): conversation membership only, so blocking never hides a member''s group messages. That asymmetry is deliberate - see migration 09.';

commit;
