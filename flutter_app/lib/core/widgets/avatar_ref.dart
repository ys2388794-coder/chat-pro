import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show StorageException;

import '../storage/supabase_storage_service.dart';
import '../supabase/supabase_service.dart';

/// Avatar values in `profiles.avatar_url` come in four shapes:
///  1. an emoji (original picker),
///  2. a legacy full public URL of the `chat-pro-media` bucket,
///  3. a bare object path in that bucket (written from now on),
///  4. any other http(s) URL (not ours, shown as is).
/// Shapes 2 and 4 are drawn directly, exactly as before: while the bucket is
/// public they work, and nothing is signed for them. Only shape 3 is signed at
/// render. If signing fails (no Supabase session yet) the public URL of that
/// path is drawn instead, which works while the bucket is public and shows the
/// silhouette once it is private.
///
/// Set false to keep writing full URLs (the old behaviour). Flip it only
/// together with every other reader of `profiles.avatar_url`, because
/// `UserAvatar` draws a bare path as text.
const bool kStoreAvatarAsObjectPath = true;

const _bucket = SupabaseStorageService.bucket;
const _urlMarkers = [
  '/object/public/$_bucket/',
  '/object/sign/$_bucket/',
  '/object/authenticated/$_bucket/',
];

/// The object path inside the bucket for a public/signed URL of the
/// `chat-pro-media` bucket, or null for any other string. Works for every
/// folder (avatars, stories, chats), so stories reuse it for their write path.
String? mediaObjectPath(String? url) {
  final v = url?.trim() ?? '';
  if (!(v.startsWith('http://') || v.startsWith('https://'))) return null;
  for (final marker in _urlMarkers) {
    final i = v.indexOf(marker);
    if (i < 0) continue;
    var rest = v.substring(i + marker.length);
    final q = rest.indexOf('?');
    if (q >= 0) rest = rest.substring(0, q);
    if (rest.isEmpty) return null;
    try {
      return Uri.decodeComponent(rest);
    } catch (_) {
      return rest;
    }
  }
  return null;
}

/// The object path inside the bucket for a stored avatar value, or null when
/// the value is an emoji, empty, or a URL that is not this bucket's.
String? avatarObjectPath(String? stored) {
  final v = stored?.trim() ?? '';
  if (v.isEmpty) return null;
  if (v.startsWith('http://') || v.startsWith('https://')) return mediaObjectPath(v);
  // A bare path: avatars are uploaded under `avatars/<uid>/`. An emoji never
  // contains a slash, so this cannot swallow one.
  if (v.startsWith('avatars/') && !v.contains(' ')) return v;
  return null;
}

/// True for a bare object path (shape 3): the only shape that is signed.
bool avatarNeedsSigning(String? stored) {
  final v = stored?.trim() ?? '';
  return !v.startsWith('http://') && !v.startsWith('https://') && avatarObjectPath(v) != null;
}

/// What to write to `profiles.avatar_url` after an upload that returned
/// [uploadedUrl]. Falls back to the URL when no path can be parsed out of it.
String avatarValueForStorage(String uploadedUrl) {
  if (!kStoreAvatarAsObjectPath) return uploadedUrl;
  return avatarObjectPath(uploadedUrl) ?? uploadedUrl;
}

typedef AvatarSigner = Future<String> Function(String objectPath, int seconds);

/// Resolves stored avatar values to signed URLs, cached until shortly before
/// they expire. A failure returns null and is not cached, so the next build
/// retries.
class AvatarUrlResolver {
  AvatarUrlResolver(this._sign, {DateTime Function()? now, this.onFailure, this.publicUrlFor})
      : _now = now ?? DateTime.now;

  /// Called once per failed signing attempt, so the caller can tell the
  /// expected failure (no session yet) from a real one (policy refusal).
  final void Function(String path, Object error)? onFailure;

  /// Drawn when signing fails, so a bucket that is still public keeps working.
  /// This works ONLY while the bucket is public. It is expected to fail into
  /// the silhouette once the bucket is private. That is intended: do not
  /// remove it as dead code.
  final String Function(String path)? publicUrlFor;

  final AvatarSigner _sign;
  final DateTime Function() _now;
  final Map<String, _Signed> _cache = {};
  final Map<String, Future<String?>> _inFlight = {};
  final Map<String, DateTime> _failedUntil = {};

  /// A failure is remembered this long so a screen full of avatars does not
  /// hit the network on every rebuild. It is short on purpose: once signing
  /// starts to work (for instance after sign-in) the next attempt succeeds
  /// within this window, and a failure is never kept as if it were a result.
  static const failureBackoff = Duration(seconds: 20);

  /// Forget remembered failures, e.g. right after a session appears.
  void clearFailures() => _failedUntil.clear();

  static const lifetimeSeconds = 3600;
  static const _refreshMargin = Duration(minutes: 5);

  /// A drawable URL for [stored], or null when it cannot be resolved. Any
  /// http(s) value (legacy public URL or foreign) comes back unchanged and is
  /// never signed. A bare path is signed, falling back to its public URL when
  /// signing fails. Emoji and empty values return null.
  Future<String?> resolve(String? stored) {
    final v = stored?.trim() ?? '';
    if (v.startsWith('http://') || v.startsWith('https://')) return Future.value(v);
    final path = avatarObjectPath(v);
    if (path == null) return Future.value(null);
    final hit = _cache[path];
    if (hit != null && hit.expires.isAfter(_now())) {
      return Future.value(hit.url);
    }
    final until = _failedUntil[path];
    if (until != null && until.isAfter(_now())) return Future.value(_fallback(path));
    return _inFlight[path] ??= _fetch(path).whenComplete(() {
      // Block body: returning remove()'s value would make whenComplete wait
      // on the very future it is completing.
      _inFlight.remove(path);
    });
  }

  String? _fallback(String path) {
    try {
      return publicUrlFor?.call(path);
    } catch (_) {
      return null; // client not initialised: nothing to fall back to
    }
  }

  Future<String?> _fetch(String path) async {
    try {
      final url = await _sign(path, lifetimeSeconds);
      _cache[path] = _Signed(
        url,
        _now().add(const Duration(seconds: lifetimeSeconds) - _refreshMargin),
      );
      _failedUntil.remove(path);
      return url;
    } catch (error) {
      _failedUntil[path] = _now().add(failureBackoff);
      onFailure?.call(path, error);
      return _fallback(path);
    }
  }
}

class _Signed {
  const _Signed(this.url, this.expires);
  final String url;
  final DateTime expires;
}

/// One process-wide resolver, so every avatar shares one cache. It signs with
/// the app's Supabase client. That client is initialised with the anon key only
/// (supabase_service.dart), so signing needs a storage.objects SELECT policy
/// for the anon role on this bucket.
final AvatarUrlResolver defaultAvatarUrlResolver = AvatarUrlResolver(
  (path, seconds) async {
    await supabaseService.ensureInitialized();
    return supabaseService.client.storage.from(_bucket).createSignedUrl(path, seconds);
  },
  onFailure: logAvatarSigningFailure,
  publicUrlFor: (path) =>
      supabaseService.client.storage.from(_bucket).getPublicUrl(path),
);

bool _loggedNoSession = false;
bool _loggedRefusal = false;

/// Two different failures, logged differently and each only once per run:
/// no Supabase session (expected until the Clerk-to-Supabase auth lands) and a
/// refusal from the storage policy or the server (a real problem).
@visibleForTesting
String classifyAvatarSigningFailure(Object error, {required bool hasSession}) {
  if (!hasSession) return 'no-session';
  if (error is StorageException) return 'refused';
  return 'error';
}

void logAvatarSigningFailure(String path, Object error) {
  var hasSession = false;
  try {
    hasSession = supabaseService.client.auth.currentSession != null;
  } catch (_) {}
  final kind = classifyAvatarSigningFailure(error, hasSession: hasSession);
  if (kind == 'no-session') {
    if (_loggedNoSession) return;
    _loggedNoSession = true;
    debugPrint('avatar signing: no Supabase session, showing silhouettes (expected until auth lands)');
  } else {
    if (_loggedRefusal) return;
    _loggedRefusal = true;
    debugPrint('avatar signing FAILED with a session ($kind): $error. Check the storage.objects policy.');
  }
}

final avatarUrlResolverProvider = Provider<AvatarUrlResolver>((ref) => defaultAvatarUrlResolver);
