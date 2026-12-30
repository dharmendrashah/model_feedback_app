import 'dart:io';

/// Build-time settings, passed with `--dart-define`.
class Env {
  /// The API the app talks to. The default reaches a backend on the dev machine from an emulator or a simulator.
  static const _api = String.fromEnvironment('API_URL');
  static String get apiUrl => _api.isNotEmpty ? _api : (Platform.isAndroid ? 'http://10.0.2.2:8000' : 'http://localhost:8000');

  /// Where the Update screen sends the tester when the server gives no link: the store page or the TestFlight link.
  static const updateUrl = String.fromEnvironment('UPDATE_URL');

  /// The URL scheme of invite links that open the app.
  static const scheme = 'elitale-yolo';
}
