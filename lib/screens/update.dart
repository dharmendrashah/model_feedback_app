import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app.dart';
import '../brand/theme.dart';
import '../core/updater.dart';
import '../widgets/kit.dart';
import '../widgets/update_tile.dart';

/// Replaces the app when the server needs a newer build (plan D17). One button opens the store page or the TestFlight link.
class UpdateScreen extends StatefulWidget {
  const UpdateScreen({super.key});

  @override
  State<UpdateScreen> createState() => _UpdateScreenState();
}

class _UpdateScreenState extends State<UpdateScreen> {
  bool _busy = false;
  String? _note;

  @override
  void initState() {
    super.initState();
    context.session.updater.check();
  }

  Future<void> _open(String url) async {
    final ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication).catchError((_) => false);
    if (!ok && mounted) setState(() => _note = 'The link did not open. Ask your cohort admin for the new build.');
  }

  Future<void> _again() async {
    setState(() {
      _busy = true;
      _note = null;
    });
    await context.session.refreshConfig();
    if (mounted) {
      setState(() {
        _busy = false;
        if (context.session.phase.name == 'update') _note = 'This build is still too old.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.session;
    final url = s.updateUrl;
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(children: [
            const Spacer(),
            const Mark(size: 72),
            const SizedBox(height: 26),
            const Text('Update the app', textAlign: TextAlign.center, style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, letterSpacing: -0.4)),
            const SizedBox(height: 10),
            Text('This version (${s.appVersion}) is too old for the server. Your photos and answers are safe on this phone.', textAlign: TextAlign.center, style: const TextStyle(fontSize: 16, color: Brand.muted, height: 1.4)),
            if (_note != null) ...[const SizedBox(height: 16), Banner2(_note!, icon: Icons.info_outline)],
            const Spacer(),
            ListenableBuilder(
              listenable: s.updater,
              builder: (context, _) {
                final u = s.updater;
                final direct = u.canInstallHere && u.latest?.apkUrl != null;
                if (u.state == UpdateState.downloading) {
                  return Column(children: [LinearProgressIndicator(value: u.progress > 0 ? u.progress : null), const SizedBox(height: 8), Text(updateLine(u), style: const TextStyle(color: Brand.muted))]);
                }
                if (direct) {
                  return Column(children: [
                    FilledButton.icon(onPressed: () => startUpdate(u, url), icon: const Icon(Icons.system_update), label: Text('Install version ${u.latest!.version}')),
                    if (u.state == UpdateState.needsPermission || u.state == UpdateState.failed) Padding(padding: const EdgeInsets.only(top: 8), child: Text(updateLine(u), textAlign: TextAlign.center, style: const TextStyle(color: Brand.muted))),
                  ]);
                }
                return url != null ? FilledButton.icon(onPressed: () => _open(url), icon: const Icon(Icons.system_update), label: const Text('Update app')) : const Banner2('Ask your cohort admin for the new build.', icon: Icons.person_outline, color: Brand.teal);
              },
            ),
            const SizedBox(height: 10),
            OutlinedButton(onPressed: _busy ? null : _again, child: Text(_busy ? 'Checking' : 'I updated, check again')),
          ]),
        ),
      ),
    );
  }
}
