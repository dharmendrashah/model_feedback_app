import 'dart:io';

/// Build-time settings, passed with `--dart-define`.
class Env {
  /// The API the app talks to. The default reaches a backend on the dev machine from an emulator or a simulator.
  static const _api = String.fromEnvironment('API_URL');
  static String get apiUrl => _api.isNotEmpty ? _api : (Platform.isAndroid ? 'http://10.0.2.2:8000' : 'http://localhost:8000');

  /// Where the Update screen sends the tester when the server gives no link: the store page or the TestFlight link.
  static const updateUrl = String.fromEnvironment('UPDATE_URL');

  /// The release list the in-app updater reads. It must answer like the GitHub "latest release" call.
  static const _releases = String.fromEnvironment('RELEASES_URL');
  static String get releasesUrl => _releases.isNotEmpty ? _releases : 'https://api.github.com/repos/dharmendrashah/model_feedback_app/releases/latest';

  /// The URL scheme of invite links that open the app.
  static const scheme = 'elitale-yolo';
}
