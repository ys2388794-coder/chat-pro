import 'dart:io';

import 'package:sqlcipher_flutter_libs/sqlcipher_flutter_libs.dart';
import 'package:sqlite3/open.dart';

/// Points the `sqlite3` package at the bundled SQLCipher library on Android.
///
/// Without this the package looks for `libsqlite3.so`, which this app does not
/// ship (only `libsqlcipher.so`), so the first database open fails. It has to
/// run in every isolate that opens a database.
void useSqlCipherOnAndroid() {
  if (Platform.isAndroid) {
    open.overrideFor(OperatingSystem.android, openCipherOnAndroid);
  }
}
