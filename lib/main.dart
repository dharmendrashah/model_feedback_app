import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

import 'app.dart';

/// The DSN only lets a build send events. It reads nothing. Debug builds and tests send nothing unless SENTRY_DSN is set.
const _dsn = String.fromEnvironment('SENTRY_DSN', defaultValue: kReleaseMode ? 'https://db560dd7788e29f65c2116c4f27e7a80@o4512690706776064.ingest.us.sentry.io/4512690710642688' : '');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  await SentryFlutter.init(
    (o) {
      o.dsn = _dsn;
      o.environment = kReleaseMode ? 'production' : 'development';
      o.tracesSampleRate = 0.2;
      // A cold start on a phone in low power mode takes 2 to 3 seconds. That is not a hang worth a report.
      o.appHangTimeoutInterval = const Duration(seconds: 4);
      // The photos are the tester's data and stay out of Sentry: no screenshots, no replay, no personal data.
      o.sendDefaultPii = false;
      o.attachScreenshot = false;
      o.attachViewHierarchy = false;
    },
    appRunner: () => runApp(const YoloTestApp()),
  );
}
