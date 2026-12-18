import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:chat_pro/core/net/fetch_timeout.dart';

/// Every server read a screen waits on goes through withFetchTimeout. These
/// lock the two things that matter: a fast answer comes back untouched, and a
/// hung request ends in a FetchTimeout that names what was loading, so the
/// screen can show a retry instead of a spinner that never stops.
void main() {
  test('a fetch that answers in time returns its value', () async {
    final value = await withFetchTimeout(Future.value(42), label: 'calls');
    expect(value, 42);
  });

  test('a hung fetch ends in FetchTimeout instead of hanging', () async {
    final never = Completer<int>().future;
    await expectLater(
      withFetchTimeout(never, label: 'messages', timeout: const Duration(milliseconds: 20)),
      throwsA(isA<FetchTimeout>()),
    );
  });

  test('the timeout names what was loading', () async {
    const e = FetchTimeout('calls');
    expect(e.label, 'calls');
    expect(e.toString(), 'Timed out loading calls');
  });

  test('an error from the fetch is not replaced by a timeout', () async {
    final failing = Future<int>.error(StateError('boom'));
    await expectLater(
      withFetchTimeout(failing, label: 'groups'),
      throwsA(isA<StateError>()),
    );
  });
}
