import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import 'env.dart';

/// Firebase App Check (plan D3). With no Firebase settings the app sends no token, or the fixed dev token when built with DEV_APP_CHECK.
class AppCheck {
  AppCheck._(this.active);

  final bool active;

  static const _dev = bool.fromEnvironment('DEV_APP_CHECK');

  static Future<AppCheck> start() async {
    if (!Env.firebase) return AppCheck._(false);
    try {
      await Firebase.initializeApp(
        options: const FirebaseOptions(
          apiKey: Env.firebaseApiKey,
          appId: Env.firebaseAppId,
          messagingSenderId: Env.firebaseSenderId,
          projectId: Env.firebaseProjectId,
        ),
      );
      await FirebaseAppCheck.instance.activate(
        providerAndroid: kDebugMode ? const AndroidDebugProvider() : const AndroidPlayIntegrityProvider(),
        providerApple: kDebugMode ? const AppleDebugProvider() : const AppleAppAttestWithDeviceCheckFallbackProvider(),
      );
      return AppCheck._(true);
    } catch (e) {
      debugPrint('App Check did not start: $e');
      return AppCheck._(false);
    }
  }

  Future<String?> token() async {
    if (active) {
      try {
        return await FirebaseAppCheck.instance.getToken();
      } catch (_) {
        return null;
      }
    }
    return _dev ? 'dev-token' : null;
  }
}
