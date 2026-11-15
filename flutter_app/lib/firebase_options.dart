import 'package:firebase_core/firebase_core.dart';

/// Firebase config comes from `--dart-define` (GitHub secrets in CI), so no
/// google-services.json has to be committed. All values are public client
/// identifiers; security is enforced by `firestore.rules`.
class DefaultFirebaseOptions {
  static const _apiKey = String.fromEnvironment('FIREBASE_API_KEY');
  static const _appId = String.fromEnvironment('FIREBASE_APP_ID');
  static const _sender = String.fromEnvironment('FIREBASE_MESSAGING_SENDER_ID');
  static const _project = String.fromEnvironment('FIREBASE_PROJECT_ID');
  static const _authDomain = String.fromEnvironment('FIREBASE_AUTH_DOMAIN');

  static bool get isConfigured => _apiKey.isNotEmpty && _project.isNotEmpty;

  static FirebaseOptions get currentPlatform => FirebaseOptions(
        apiKey: _apiKey,
        appId: _appId,
        messagingSenderId: _sender,
        projectId: _project,
        authDomain: _authDomain.isEmpty ? null : _authDomain,
        storageBucket: '$_project.appspot.com',
      );
}
