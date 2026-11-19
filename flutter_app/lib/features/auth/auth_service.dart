import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../../core/firebase/firebase_bootstrap.dart';

/// Thin, UI-independent wrapper around Firebase Auth + Google Sign-In.
///
/// Every method first makes sure Firebase has finished initializing
/// ([requireFirebaseApp]) so sign-in attempts never crash with
/// `[core/no-app]` when startup initialization was slow or failed.
/// Failures are thrown as-is and translated to friendly, bilingual text
/// by `friendlyErrorMessage` in the UI layer.
class AuthService {
  AuthService({GoogleSignIn? googleSignIn})
      : _googleSignIn = googleSignIn ?? GoogleSignIn();

  final GoogleSignIn _googleSignIn;

  Future<void> _ensureReady() => requireFirebaseApp();

  FirebaseAuth get _auth => FirebaseAuth.instance;

  Future<UserCredential> signInWithEmail({
    required String email,
    required String password,
  }) async {
    await _ensureReady();
    return _auth.signInWithEmailAndPassword(email: email, password: password);
  }

  Future<UserCredential> registerWithEmail({
    required String email,
    required String password,
  }) async {
    await _ensureReady();
    return _auth.createUserWithEmailAndPassword(email: email, password: password);
  }

  /// Returns `null` when the user simply closed the Google account picker.
  Future<UserCredential?> signInWithGoogle() async {
    await _ensureReady();
    final googleUser = await _googleSignIn.signIn();
    if (googleUser == null) return null;
    final googleAuth = await googleUser.authentication;
    final credential = GoogleAuthProvider.credential(
      accessToken: googleAuth.accessToken,
      idToken: googleAuth.idToken,
    );
    return _auth.signInWithCredential(credential);
  }

  Future<void> signOut() => signOutFirebaseIfAvailable();
}

final authServiceProvider = Provider<AuthService>((ref) => AuthService());
