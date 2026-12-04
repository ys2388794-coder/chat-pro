import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

/// Shared test bootstrap for every `flutter test` run in this package.
///
/// 1. **No network font fetching.** `AppTheme` builds its text theme with
///    `GoogleFonts.inter()`; on first use the package tries to download the
///    font, which fails on a network-less CI VM ("google_fonts was unable to
///    load font Inter-Regular"). The two OFL-licensed Inter faces the app needs
///    are bundled under `assets/google_fonts/` (registered in `pubspec.yaml`),
///    so runtime fetching is simply off.
/// 2. **Register those faces up front** so any test that does build a real
///    `AppTheme` resolves Inter-Regular / Inter-Bold from the bundle instead of
///    throwing.
///
/// `flutter test` invokes `testExecutable` around each test file's `main`.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  // The binding must exist before FontLoader can be used.
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;
  await _loadBundledFonts();
  await testMain();
}

Future<void> _loadBundledFonts() async {
  Future<void> load(String family, List<String> paths) async {
    final files = <ByteData>[];
    for (final path in paths) {
      final file = File(path);
      if (!file.existsSync()) continue;
      files.add(ByteData.view(Uint8List.fromList(file.readAsBytesSync()).buffer));
    }
    if (files.isEmpty) return;
    final loader = FontLoader(family);
    for (final data in files) {
      loader.addFont(Future<ByteData>.value(data));
    }
    await loader.load();
  }

  await load('Inter', const [
    'assets/google_fonts/Inter-Regular.ttf',
    'assets/google_fonts/Inter-Bold.ttf',
  ]);
}
