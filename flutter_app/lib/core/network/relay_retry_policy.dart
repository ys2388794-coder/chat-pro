/// Retry schedule for an incoming relay envelope that could not be stored on
/// this device yet.
///
/// The common case is a sender whose encryption key is not cached here: the
/// envelope is valid, we simply cannot read it until the profile carrying the
/// key has been fetched. Dropping it (or waiting for the next app start) is
/// what made a first message from someone new look lost, so the receiver
/// retries on a fixed backoff instead. The envelope stays on the server until
/// it is stored, so a receiver that gives up here still gets it on next launch.
class RelayRetryPolicy {
  const RelayRetryPolicy._();

  /// Seconds before retry 1, 2, ... A sender's key usually arrives with the
  /// first retry; the long tail covers a profile written a moment later.
  static const List<int> delaysSeconds = <int>[5, 15, 45, 120, 300, 600];

  static int get maxAttempts => delaysSeconds.length;

  /// [attemptsMade] counts the retries already scheduled for this envelope.
  static bool shouldRetry(int attemptsMade) => attemptsMade < maxAttempts;

  /// Delay before the next attempt, given the retries already scheduled.
  static Duration delayAfter(int attemptsMade) {
    final index = (attemptsMade <= 0 ? 1 : attemptsMade).clamp(1, maxAttempts) - 1;
    return Duration(seconds: delaysSeconds[index]);
  }
}
