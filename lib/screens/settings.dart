import 'package:material_ui/material_ui.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

import '../app.dart';
import '../brand/theme.dart';
import '../core/env.dart';
import '../widgets/kit.dart';
import '../widgets/model_info.dart';
import '../widgets/update_tile.dart';
import 'bench.dart';
import 'consent.dart';
import 'models.dart';
import 'queue.dart';

/// The settings drawer on the home screen. It opens from the right and starts with the models on this phone.
class SettingsDrawer extends StatelessWidget {
  const SettingsDrawer({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.session, repo = context.repo;
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) => Drawer(
        width: MediaQuery.sizeOf(context).width.clamp(300.0, 420.0) * 0.92,
        child: SafeArea(
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 24), children: [
          Row(children: [
            const Mark(size: 34),
            const SizedBox(width: 12),
            const Expanded(child: Text('Settings', style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800))),
            IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close), tooltip: 'Close'),
          ]),
          const SectionTitle('MODELS ON THIS PHONE'),
          const ModelInfoList(),
          const SizedBox(height: 8),
          Card(
            child: Column(children: [
              SwitchListTile(value: s.glove, onChanged: s.setGlove, title: const Text('Big buttons', style: TextStyle(fontWeight: FontWeight.w600)), subtitle: const Text('Easier to press with gloves on.')),
              const Divider(),
              SwitchListTile(value: s.mobileData, onChanged: s.setMobileData, title: const Text('Download models on mobile data', style: TextStyle(fontWeight: FontWeight.w600))),
              const Divider(),
              ListTile(title: const Text('Waiting to send', style: TextStyle(fontWeight: FontWeight.w600)), subtitle: Text(repo.pending == 0 ? 'Everything is sent' : '${repo.pending} waiting'), trailing: const Icon(Icons.chevron_right), onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const QueueScreen()))),
              const Divider(),
              ListTile(title: const Text('Download models', style: TextStyle(fontWeight: FontWeight.w600)), trailing: const Icon(Icons.chevron_right), onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const ModelsScreen()))),
              const Divider(),
              ListTile(title: const Text('Device bench', style: TextStyle(fontWeight: FontWeight.w600)), subtitle: const Text('Staff only'), trailing: const Icon(Icons.chevron_right), onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const BenchScreen()))),
              const Divider(),
              ListTile(title: const Text('Consent', style: TextStyle(fontWeight: FontWeight.w600)), subtitle: Text(s.reviewConsent ? (s.trainingConsent ? 'Review and training' : 'Review only') : 'Not shared for review'), trailing: const Icon(Icons.chevron_right), onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const ConsentScreen()))),
            ]),
          ),
          const SectionTitle('YOUR DATA'),
          Card(
            child: Column(children: [
              ListTile(
                leading: const Icon(Icons.delete_outline, color: Brand.bad),
                title: const Text('Delete all my photos', style: TextStyle(fontWeight: FontWeight.w600)),
                onTap: () => _confirm(context, 'Delete all photos?', 'They leave this phone and the server.', () => repo.removeAll()),
              ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.logout, color: Brand.bad),
                title: const Text('Leave the test and delete my data', style: TextStyle(fontWeight: FontWeight.w600)),
                onTap: () => _confirm(context, 'Leave the test?', 'This removes your photos and answers from the server and from this phone. You need a new invite to join again.', () => s.deleteEverything()),
              ),
            ]),
          ),
          const SectionTitle('ABOUT'),
          Card(
            child: Column(children: [
              ListTile(onLongPress: () => Sentry.captureException(StateError('Sentry test from Settings'), stackTrace: StackTrace.current), title: const Text('Version'), trailing: Text(s.appVersion, style: const TextStyle(color: Brand.muted))),
              const Divider(),
              const UpdateTile(),
              const Divider(),
              ListTile(title: const Text('Phone'), trailing: Text(s.deviceModel, style: const TextStyle(color: Brand.muted))),
              if (Env.apiUrl.startsWith('http://')) ...[const Divider(), ListTile(title: const Text('Server'), subtitle: Text(Env.apiUrl))],
            ]),
          ),
          const SizedBox(height: 22),
          const Center(child: Text('Elitale Softwares Private Limited · elitale.com', style: TextStyle(fontSize: 12, color: Brand.muted))),
          ]),
        ),
      ),
    );
  }

  void _confirm(BuildContext context, String title, String body, Future<void> Function() go) => showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
            TextButton(
              onPressed: () {
                Navigator.pop(c);
                go();
              },
              child: const Text('Delete'),
            ),
          ],
        ),
      );
}
