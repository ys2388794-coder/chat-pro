import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:chat_pro/core/theme/app_theme.dart';
import 'package:chat_pro/core/theme/dark_trust.dart';
import 'package:chat_pro/core/widgets/editorial_rows.dart';

/// The row shape the list screens share: name and detail on the left, a 48dp
/// target, a hairline under it, and no press state at all when the row has
/// nothing to do.
void main() {
  Future<void> pump(WidgetTester tester, Widget row) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.dark(),
          home: Scaffold(body: Column(children: [row])),
        ),
      ),
    );
  }

  testWidgets('a row shows its name and detail over a hairline', (tester) async {
    await pump(
      tester,
      EditorialRow(
        avatar: '',
        title: 'Mariam Hassan',
        subtitle: const Text('9:13 PM'),
        trailing: const Icon(Icons.call_rounded),
        onTap: () {},
      ),
    );

    expect(find.text('Mariam Hassan'), findsOneWidget);
    expect(find.text('9:13 PM'), findsOneWidget);
    expect(find.byType(EditorialHairline), findsOneWidget);
  });

  testWidgets('a tappable row keeps a 48dp target', (tester) async {
    await pump(
      tester,
      EditorialRow(avatar: '', title: 'Design Team', onTap: () {}),
    );

    final ink = tester.widgetList<InkWell>(find.byType(InkWell));
    expect(ink, isNotEmpty);
    for (final w in ink) {
      final size = tester.getSize(find.byWidget(w));
      expect(size.height >= DarkTrust.minTapTarget, true, reason: 'target $size');
      expect(size.width >= DarkTrust.minTapTarget, true, reason: 'target $size');
    }
  });

  testWidgets('a row with nothing to do is not a button', (tester) async {
    await pump(tester, const EditorialRow(avatar: '', title: 'Sara Mahmoud'));

    expect(find.byType(InkWell), findsNothing);
  });
}
