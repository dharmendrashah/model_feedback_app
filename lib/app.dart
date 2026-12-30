import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:material_ui/material_ui.dart';

import 'brand/theme.dart';
import 'core/repo.dart';
import 'core/session.dart';
import 'screens/consent.dart';
import 'screens/enrol.dart';
import 'screens/splash.dart';
import 'screens/stop.dart';
import 'screens/test.dart';
import 'screens/update.dart';

/// Hands the session and the repo to every screen.
class Scope extends InheritedWidget {
  const Scope({super.key, required this.session, required this.repo, required super.child});

  final Session session;
  final Repo repo;

  static Scope of(BuildContext c) => c.dependOnInheritedWidgetOfExactType<Scope>()!;

  @override
  bool updateShouldNotify(Scope old) => false;
}

extension ScopeX on BuildContext {
  Session get session => Scope.of(this).session;
  Repo get repo => Scope.of(this).repo;
}

class YoloTestApp extends StatefulWidget {
  const YoloTestApp({super.key});

  @override
  State<YoloTestApp> createState() => _YoloTestAppState();
}

class _YoloTestAppState extends State<YoloTestApp> with WidgetsBindingObserver {
  Session? _session;
  Repo? _repo;
  Object? _failure;
  bool _minTime = false;
  StreamSubscription<Uri>? _links;
  final _nav = GlobalKey<NavigatorState>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Future.delayed(const Duration(milliseconds: 1700), () => mounted ? setState(() => _minTime = true) : null);
    _boot();
  }

  Future<void> _boot() async {
    try {
      final s = await Session.start();
      final r = Repo(s);
      s.addListener(() => mounted ? setState(() {}) : null);
      await r.load();
      setState(() {
        _session = s;
        _repo = r;
      });
      final links = AppLinks();
      final first = await links.getInitialLink();
      if (first != null) _link(first);
      _links = links.uriLinkStream.listen(_link);
    } catch (e) {
      setState(() => _failure = e);
    }
  }

  void _link(Uri u) {
    final s = _session;
    if (s == null || s.phase != Phase.enrol) return;
    s.enrol(u.toString()).catchError((Object e) {
      _nav.currentContext?.let((c) => ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text('$e'))));
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _session != null && _session!.phase == Phase.ready) {
      _session!.refreshConfig();
      _repo!.sync();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _links?.cancel();
    _repo?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = _session, r = _repo;
    final ready = s != null && r != null && _minTime;
    return MaterialApp(
      navigatorKey: _nav,
      title: 'Elitale Model Test',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(glove: s?.glove ?? false),
      home: _failure != null
          ? StopScreen(title: 'The app could not start', body: '$_failure', icon: Icons.error_outline)
          : !ready
              ? const SplashScreen()
              : _home(s),
      builder: (context, child) => s != null && r != null ? Scope(session: s, repo: r, child: child!) : child!,
    );
  }

  Widget _home(Session s) => switch (s.phase) {
        Phase.loading => const SplashScreen(),
        Phase.enrol => const EnrolScreen(),
        Phase.consent => const ConsentScreen(first: true),
        Phase.ready => const TestScreen(),
        Phase.revoked => StopScreen(title: 'Access stopped', body: s.revokedReason ?? 'Ask your cohort admin.', icon: Icons.block),
        Phase.update => const UpdateScreen(),
      };
}

extension _Let<T> on T {
  R let<R>(R Function(T) f) => f(this);
}
