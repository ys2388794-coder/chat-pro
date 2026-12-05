# 4.1.4 patch notes

Build 4.1.4 is 4.1.2 plus two visible fixes from the glass pass.

## In this build

- Chat list header no longer overflows. The AppBar title is a real widget
  (ChatListHeaderTitle): the avatar stays fixed, the name and the @handle take
  one line each and ellipsize, so a long handle can no longer slide under the
  five action buttons. Locked by test/chat_list_header_test.dart, which pumps
  the title at a 320pt surface.
- Nav pill highlight stays inside the pill. The travelling highlight is
  wrapped in a ClipRRect at the pill's 28pt radius and clamped on both axes:
  top keeps the arc inside the pill, left keeps the travelling rect inside the
  width, while the clip handles the corners. Locked by
  test/glass_nav_clip_test.dart at rest, mid-arc and at the last item.

## Deliberately not in this build

- The teal filter chips and the purple "Ask Gemini" gradient are old-palette
  survivors sitting inside the editorial shell. They belong to the restyle
  thread and wait for the owner's reference screenshot. Nothing here touches
  them, and they are expected to look out of place until that thread lands.
