# Dead controls: what 4.1.2 removed and what it connected

The 4.1.2 audit looked for controls that looked live but did nothing. This
records what shipped from that pass, so the next person does not re-add a
switch nobody reads.

## Block enforcement on the Supabase path (N01)

The Supabase transport has no server-side block, so a blocked contact could
still reach a thread that was moved onto it. The chat screen now checks the
contact record on both sides of the thread:

- an inbound message from a blocked contact is dropped before it is stored;
- send, attachment and sticker paths refuse with the notice "Unblock this
  contact to send messages" / "ألغِ الحظر لإرسال الرسائل".

The check is skipped for groups and for threads with no resolved peer.

## Notification rows that wrote keys nothing read (N02)

The notifications page offered three toggles whose keys (`notify_messages`,
`notify_notes`, `notify_streaks`) had no consumer in the app, and a global
ringtone tile with no player behind it. They are gone, along with the reads
that loaded them, and the settings summary line no longer lists a ringtone.
The rows that remain write keys the call and message paths actually read
(`notify_calls`, `mute_calls`).

`test/settings_pages_test.dart` locks this down: the page must list only
controls that do something, and the mute-calls row must write the key the call
router reads (N03).

## Group send over Supabase (N04)

Group sends go through the Supabase path with the same NOT SENT handling as
direct chats: a send that fails shows the failure instead of a delivered tick.

## Sticker and GIF entry from the composer (N05)

The composer's sticker button now opens the sticker studio, and the studio
returns the chosen sticker to the thread. Before this the button had no route.

## Not covered

Anything that needs a server change (push delivery, server-side block lists)
is out of scope for this pass; the client is honest about it rather than
showing a control that cannot work.
