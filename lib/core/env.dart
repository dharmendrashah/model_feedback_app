import 'dart:io';

/// Build-time settings, passed with `--dart-define`.
class Env {
  /// The API the app talks to. The default reaches a backend on the dev machine from an emulator or a simulator.
  static const _api = String.fromEnvironment('API_URL');
  static String get apiUrl => _api.isNotEmpty ? _api : (Platform.isAndroid ? 'http://10.0.2.2:8000' : 'http://localhost:8000');

  /// Firebase settings for App Check. With no project id the app skips App Check and the server must run with it off or in header mode.
  static const firebaseProjectId = String.fromEnvironment('FIREBASE_PROJECT_ID');
  static const firebaseApiKey = String.fromEnvironment('FIREBASE_API_KEY');
  static const firebaseAppId = String.fromEnvironment('FIREBASE_APP_ID');
  static const firebaseSenderId = String.fromEnvironment('FIREBASE_SENDER_ID');
  static bool get firebase => firebaseProjectId.isNotEmpty && firebaseApiKey.isNotEmpty && firebaseAppId.isNotEmpty && firebaseSenderId.isNotEmpty;

  /// Where the Update screen sends the tester when the server gives no link: the store page or the TestFlight link.
  static const updateUrl = String.fromEnvironment('UPDATE_URL');

  /// The URL scheme of invite links that open the app.
  static const scheme = 'elitale-yolo';
}
