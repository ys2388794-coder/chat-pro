import 'package:chat_pro/features/chats/chat_list_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// The handle is the only user-chosen, unbounded string in the app bar. On a
/// 320pt-wide phone the five action buttons leave it very little room, so it
/// has to ellipsise instead of taking its intrinsic width and overflowing.
void main() {
  testWidgets('a long handle ellipsises at 320pt instead of overflowing',
      (tester) async {
    tester.view.physicalSize = const Size(640, 1280);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(useMaterial3: true),
        home: Scaffold(
          appBar: AppBar(
            titleSpacing: 16,
            title: ChatListHeaderTitle(
              avatar: 'Y',
              username: 'yousef_with_a_handle_long_enough_to_overflow_the_bar',
              onTap: () {},
            ),
            actions: const [
              Icon(Icons.diversity_3_outlined),
              Icon(Icons.search),
              Icon(Icons.more_vert),
              Icon(Icons.lock_outline),
              Icon(Icons.settings_outlined),
            ],
          ),
          body: const SizedBox.shrink(),
        ),
      ),
    );
    await tester.pump();

    // A RenderFlex overflow is reported as a Flutter error in debug builds.
    expect(tester.takeException(), isNull);

    final handle = tester.widget<Text>(
      find.text('@yousef_with_a_handle_long_enough_to_overflow_the_bar'),
    );
    expect(handle.maxLines, 1);
    expect(handle.overflow, TextOverflow.ellipsis);
  });
}
