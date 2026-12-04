# Four states for Chat Pro: loading, empty, populated, failure

One new file: `flutter_app/lib/core/widgets/editorial_states.dart`.
Base: `flutter_app/` at `02a34d275d5d8d30f8f79c51efe22e6c27c491ba`.
The patch adds that file and this document and touches nothing else. There are no
edits to `calls_screen.dart`, `groups_screen.dart` or `chat_screen.dart`: those
three files belong to the agents restyling those screens, and this document is
the wiring they can apply in their own branches.

No shared file is edited either: not `core/theme/editorial_tokens.dart`, not
`app_theme.dart`, nothing under `core/glass/`.

## What the layer is

- `EditorialPhase` - loading, empty, populated, failure.
- `resolveEditorialPhase({loading, empty, error})` - the precedence, decided once
  for the whole app: a failure outranks an empty payload, and a first load shows
  the skeleton rather than an empty line that is replaced a frame later.
- `EditorialStateView` - swaps the four states. The screen passes its own copy,
  its own populated body, and a retry callback. Nothing in this file invents
  words, names, counts or sizes.
- `EditorialStateMessage` - the empty and failure shape: 26pt w300 headline,
  15.5pt faint body, one action at w500 in a 48dp box. Failure takes an optional
  accent on the action.
- `EditorialStateAction` - the one control a state offers: 12pt caps, w500,
  minimum 48x48 of real tap area.
- `EditorialRowSkeleton` - list loading: bars where a row puts title and
  subtitle, at `EditorialTokens.rowPaddingH`, over the same hairline. No avatar,
  because Editorial rows have none.
- `EditorialThreadSkeleton` - conversation loading: rounded bubbles at the
  thread's own measure, alternating sides, delivery-label slot left empty.

Colours and measurements all come from `EditorialTokens`; the file contains zero
`Color(0x...)` literals and introduces no new token. Every state is a plain box,
not a scroll view, so it can be dropped into a `ListView` child, an `Expanded`
or a `Column` without nesting a second scrollable.

## Wiring: calls (`lib/features/calls/calls_screen.dart`)

The screen already holds the three facts: `_loading`, `_calls` and - new - the
error. The load's `catch` currently swallows it:

```dart
// field, beside the existing ones
Object? _error;

// in _load(), replace the catch
} catch (e) {
  if (mounted) {
    setState(() {
      _error = e;
      _loading = false;
    });
  }
}

// retry: clear, show the skeleton, reload through the existing path
Future<void> _retry() async {
  setState(() {
    _error = null;
    _loading = true;
  });
  await _load();
}
```

Then the three-branch body (`CircularProgressIndicator` / one grey sentence /
the list) becomes:

```dart
if (_loading || _error != null || _calls.isEmpty)
  EditorialStateView(
    phase: resolveEditorialPhase(
      loading: _loading,
      empty: _calls.isEmpty,
      error: _error,
    ),
    headline: _isArabic ? 'لا مكالمات بعد' : 'No calls yet',
    body: _isArabic
        ? 'المكالمات التي تجريها وتستقبلها ستظهر هنا.'
        : 'Calls you make and receive will appear here.',
    failureHeadline: _isArabic ? 'تعذّر تحميل المكالمات' : "Couldn't load calls",
    failureBody: _isArabic
        ? 'تحقّق من الاتصال وحاول مرة أخرى.'
        : 'Check your connection and try again.',
    actionLabel: _isArabic ? 'إعادة المحاولة' : 'Retry',
    onAction: _retry,
    populated: const SizedBox.shrink(),
  )
else
  for (final call in _calls) _callTile(context, call),
```

Rows, the FAB, the quick actions and `_startCall` stay as they are.

## Wiring: groups (`lib/features/social/groups/groups_screen.dart`)

Identical shape. The spinner and the "No groups yet. Tap + above to create one."
block become one `EditorialStateView`, with `_error` and `_retry()` as above, and
the `ListView.separated` body stays where it is:

```dart
body: _loading || _error != null || _groups.isEmpty
    ? EditorialStateView(
        phase: resolveEditorialPhase(
          loading: _loading,
          empty: _groups.isEmpty,
          error: _error,
        ),
        headline: 'لا مجموعات بعد',
        body: 'المجموعات التي تنضم إليها ستظهر هنا.',
        failureHeadline: 'تعذّر تحميل المجموعات',
        failureBody: 'تحقّق من الاتصال وحاول مرة أخرى.',
        actionLabel: 'إعادة المحاولة',
        onAction: _retry,
        populated: const SizedBox.shrink(),
      )
    : ListView.separated(/* unchanged */),
```

The account `FutureBuilder`, the create-group dialog and navigation to
`ChatScreen` stay as they are.

## Wiring: thread (`lib/features/chats/chat_screen.dart`)

Read this part before touching the message stream, because the screen has a real
gap today, not just a missing decoration.

The message `StreamBuilder<List<Message>>` around line 1086 has **no failure
state and no loading state**. It does:

```dart
final messages = snap.data ?? [];
if (messages.isEmpty) {
  return _EmptyThread(...);
}
return EditorialThread(...);
```

`snap.data ?? []` is empty while the stream is still waiting, and it is also
empty when the stream has errored. So a conversation that is still loading, and a
conversation that failed to load, both render as "start a conversation" - the
screen tells the user their history is gone when it is only late or broken. The
same file also returns `SizedBox.shrink()` when the active account is null, which
is a genuinely blank screen.

The fix is three branches ahead of the existing empty branch:

```dart
// field on the State class
int _threadReload = 0;

// on the StreamBuilder itself - this is the part that matters
return StreamBuilder<List<Message>>(
  key: ValueKey('thread-$_threadReload'),
  stream: db.messagesDao.watchMessages(me.uid, _targetUid),
  builder: (context, snap) {
    final messages = snap.data ?? [];

    if (snap.hasError) {
      return EditorialStateView(
        phase: EditorialPhase.failure,
        headline: _isArabic ? 'تعذّر تحميل المحادثة' : "Couldn't load this conversation",
        body: _isArabic
            ? 'تحقّق من الاتصال وحاول مرة أخرى.'
            : 'Check your connection and try again.',
        actionLabel: _isArabic ? 'إعادة المحاولة' : 'Retry',
        onAction: () => setState(() => _threadReload++),
        populated: const SizedBox.shrink(),
      );
    }

    if (snap.connectionState == ConnectionState.waiting && messages.isEmpty) {
      return const EditorialStateView(
        phase: EditorialPhase.loading,
        loadingIsThread: true,
        populated: SizedBox.shrink(),
      );
    }

    if (messages.isEmpty) {
      return _EmptyThread(...); // unchanged, it is this screen's own empty design
    }
    return EditorialThread(...); // unchanged
  },
);
```

**Why the retry bumps a key and does not just call `setState`.** A
`StreamBuilder` subscribes once to the stream instance it is given. Calling
`setState` alone rebuilds the widget with an equal `watchMessages(...)` stream,
which does not re-subscribe, so a retry button would sit there doing nothing and
the failure state would never clear - a control that cannot help, which is worse
than no control. Changing the `ValueKey` forces the element to be replaced, which
disposes the old subscription and opens a new one, so the retry actually retries.
If the DAO ever exposes an explicit re-subscribe or a refresh token, use that
instead and drop the key.

Keep `_EmptyThread` for the empty case: it is the real screen's empty design
(accent dateline plus the conversation title) and the populated list already
carries the inline per-message retry for a failed send. Those stay.

## Row gutter: make the bones land where the rows land

`EditorialRowSkeleton` has an `inset` that defaults to `EditorialTokens.rowPaddingH` (28). Leave it alone unless the screen's own rows sit on a different gutter, then pass that number.

Measured, at 400pt wide, in a ListView, a plain Column and a scroll view: the first bone's left edge is at 28.0pt and its width is 0.52 x 352 = 183.0pt. The hairline starts at 28.0pt too, matching `dividerInset`.

Worth knowing before you wire it:

- The chat list rows sit at 28 (`editorial_chat_list.dart`), so the default is right there and in any screen that adopts editorial rows.
- The calls screen's rows are at 16 page padding + 4 inner = 20 today (`calls_screen.dart` around line 302 and 398). If calls keeps that gutter when its loading state goes in, pass `inset: 20`; if it moves to editorial rows, leave the default.
- The skeleton has to be laid out with a bounded width. That was already true (it sizes bones as a fraction of the row), and both of its columns now stretch, so it fills the width it is given instead of shrinking to the bones and centring itself.

## Copy

| | Arabic | English |
| --- | --- | --- |
| Calls empty | `لا مكالمات بعد` | No calls yet |
| Calls empty body | `المكالمات التي تجريها وتستقبلها ستظهر هنا.` | Calls you make and receive will appear here. |
| Calls failure | `تعذّر تحميل المكالمات` | Couldn't load calls |
| Groups empty | `لا مجموعات بعد` | No groups yet |
| Groups empty body | `المجموعات التي تنضم إليها ستظهر هنا.` | Groups you join will appear here. |
| Groups failure | `تعذّر تحميل المجموعات` | Couldn't load groups |
| Thread failure | `تعذّر تحميل المحادثة` | Couldn't load this conversation |
| Failure body | `تحقّق من الاتصال وحاول مرة أخرى.` | Check your connection and try again. |
| Retry | `إعادة المحاولة` | Retry |

Empty states carry no action: "retry" on a screen with nothing in it cannot help.
Only the failure state offers a control.

## Verified in the real tree

Flutter 3.50.1 / Dart 3.14.0, after `flutter gen-l10n` and
`dart run build_runner build --build-filter="lib/core/db/app_database.g.dart"`:

- `flutter analyze`: 36 issues, 0 errors - identical to the 02a34d27 baseline.
- `flutter test`: 69 passed, 1 skipped - identical to the baseline.
- `flutter analyze lib/core/widgets/editorial_states.dart`: no issues.
- Renders: 11 goldens in `renders/`, 390x844, Inter with NotoSansArabic fallback,
  Arabic RTL light for calls, groups and thread in loading, empty and failure,
  plus calls failure and thread loading in English dark.

The renders use Inter because `app_theme.dart` sets `GoogleFonts.inter()`. The
design document still says Roboto; that discrepancy belongs to whoever settles
the document against the code, not to this widget.

## Open items for the owning agents

1. `chat_screen.dart` still returns `SizedBox.shrink()` when the active account is
   null. That is "no account", not "loading", so a skeleton would spin forever;
   it needs a decision about what an account-less thread should show.
2. The calls and groups rows themselves are still on the old palette
   (`AppTheme.accentGreen`, `FlatSurfaceCard`, `CircleAvatar`). That is the
   restyle those two agents are doing; this document only covers the state block.
