import 'dart:async';

/// How long any screen-level fetch waits before it gives up.
///
/// A screen that loads from the server must always be able to end: an
/// unanswered request lands on the retry state instead of a spinner that
/// never stops. Twelve seconds is longer than a slow mobile round trip and
/// shorter than a user's patience.
const Duration kFetchTimeout = Duration(seconds: 12);

/// Thrown when a fetch runs past [kFetchTimeout].
class FetchTimeout implements Exception {
  const FetchTimeout(this.label);

  /// What was being fetched, so the retry copy can name it.
  final String label;

  @override
  String toString() => 'Timed out loading $label';
}

/// Runs [future] with [kFetchTimeout] and fails with [FetchTimeout] instead of
/// hanging. Every server read that a screen waits on goes through this.
Future<T> withFetchTimeout<T>(
  Future<T> future, {
  String label = 'data',
  Duration timeout = kFetchTimeout,
}) {
  return future.timeout(
    timeout,
    onTimeout: () => throw FetchTimeout(label),
  );
}
