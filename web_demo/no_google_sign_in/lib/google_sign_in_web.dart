import 'package:flutter_web_plugins/flutter_web_plugins.dart';
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';

class _AndroidOnly implements Exception {
  const _AndroidOnly();

  @override
  String toString() => 'Google Drive sync only works in the Android app.';
}

/// Never signs in and never contacts Google.
class NoGoogleSignIn extends GoogleSignInPlatform {
  static void registerWith(Registrar registrar) {
    GoogleSignInPlatform.instance = NoGoogleSignIn();
  }

  @override
  Future<void> initWithParams(SignInInitParameters params) async {}

  @override
  Future<GoogleSignInUserData?> signInSilently() async => null;

  @override
  Future<GoogleSignInUserData?> signIn() async => throw const _AndroidOnly();

  @override
  Future<void> signOut() async {}
}
