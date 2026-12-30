import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app.dart';
import '../brand/theme.dart';
import '../widgets/kit.dart';

/// Replaces the app when the server needs a newer build (plan D17). One button opens the store page or the TestFlight link.
class UpdateScreen extends StatefulWidget {
  const UpdateScreen({super.key});

  @override
  State<UpdateScreen> createState() => _UpdateScreenState();
}

class _UpdateScreenState extends State<UpdateScreen> {
  bool _busy = false;
  String? _note;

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
            if (url != null) FilledButton.icon(onPressed: () => _open(url), icon: const Icon(Icons.system_update), label: const Text('Update app')) else const Banner2('Ask your cohort admin for the new build.', icon: Icons.person_outline, color: Brand.teal),
            const SizedBox(height: 10),
            OutlinedButton(onPressed: _busy ? null : _again, child: Text(_busy ? 'Checking' : 'I updated, check again')),
          ]),
        ),
      ),
    );
  }
}
