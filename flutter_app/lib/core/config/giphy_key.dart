/// GIPHY's free-tier key, built in so GIF search works on a fresh install
/// instead of asking him to paste a key first.
///
/// The free tier allows 100 requests an hour, so a 429 is a normal rate limit
/// and is retried quietly rather than shown as a failure.
///
/// A key saved in Settings still wins: [resolveGiphyKey] returns the stored
/// value whenever it is not empty, so a pasted key (or a future replacement)
/// overrides this one without touching code.
const String kDefaultGiphyKey = '0nG2i2Qy9Y406WbTjToRM2QgV9wbclv9';

/// Settings key holding the user's own GIPHY key, if they saved one.
const String kGiphyKeySetting = 'byo_giphy_key';

/// The key to send to GIPHY: the stored override when there is one, otherwise
/// the built-in free-tier key.
String resolveGiphyKey(String? stored) {
  final trimmed = stored?.trim() ?? '';
  return trimmed.isEmpty ? kDefaultGiphyKey : trimmed;
}
