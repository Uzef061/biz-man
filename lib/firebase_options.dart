// Firebase configuration generated from android/app/google-services.json
// for the BizManager Android app (`com.bizmanager.biz_manager`).
//
// To configure additional platforms (iOS, web, macOS, Windows, Linux),
// run `flutterfire configure` with your Firebase project (`biz-man-76211`).
import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;

/// Default [FirebaseOptions] for use with `Firebase.initializeApp()`.
class DefaultFirebaseOptions {
  const DefaultFirebaseOptions._();

  /// Web OAuth 2.0 client ID (`client_type: 3`) from `google-services.json`.
  /// Passed as `serverClientId` to `GoogleSignIn.instance.initialize()` on
  /// Android so Google returns a Firebase-compatible ID token.
  static const String androidWebClientId =
      '1031736126942-tocs2s94k4gug142gnu0kdurhrb89cgc.apps.googleusercontent.com';

  static FirebaseOptions get currentPlatform {
    if (kIsWeb) {
      throw UnsupportedError(
        'DefaultFirebaseOptions have not been configured for web - '
        'run `flutterfire configure` to add web support.',
      );
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      case TargetPlatform.iOS:
        throw UnsupportedError(
          'DefaultFirebaseOptions have not been configured for iOS - '
          'run `flutterfire configure` to add iOS support.',
        );
      case TargetPlatform.macOS:
        throw UnsupportedError(
          'DefaultFirebaseOptions have not been configured for macOS - '
          'run `flutterfire configure` to add macOS support.',
        );
      case TargetPlatform.windows:
        throw UnsupportedError(
          'DefaultFirebaseOptions have not been configured for Windows - '
          'run `flutterfire configure` to add Windows support.',
        );
      case TargetPlatform.linux:
        throw UnsupportedError(
          'DefaultFirebaseOptions have not been configured for Linux - '
          'run `flutterfire configure` to add Linux support.',
        );
      default:
        throw UnsupportedError(
          'DefaultFirebaseOptions are not supported for this platform.',
        );
    }
  }

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyBJ-I9qo9jrIh6j__kp7zPmqsnmBw9ddJw',
    appId: '1:1031736126942:android:e573b884c2fb0678c1414f',
    messagingSenderId: '1031736126942',
    projectId: 'biz-man-76211',
    storageBucket: 'biz-man-76211.firebasestorage.app',
  );
}
