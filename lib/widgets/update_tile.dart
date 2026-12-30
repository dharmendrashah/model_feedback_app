import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app.dart';
import '../brand/theme.dart';
import '../core/updater.dart';
import 'kit.dart';

/// Starts the update. Android downloads the APK and opens the installer. iOS opens the TestFlight or release link, because an iPhone app cannot install itself.
Future<void> startUpdate(Updater u, String? iosLink) async {
  if (u.canInstallHere) {
    await u.install();
    return;
  }
  final link = iosLink;
  if (link != null && link.isNotEmpty) await launchUrl(Uri.parse(link), mode: LaunchMode.externalApplication).catchError((_) => false);
}

/// An update is worth showing when this phone can act on it: Android installs the APK, iOS needs a TestFlight link from the server config.
bool canAct(Updater u, String? iosLink) => u.hasUpdate && (u.canInstallHere || (iosLink != null && iosLink.isNotEmpty));

String updateLine(Updater u) => switch (u.state) {
      UpdateState.checking => 'Checking',
      UpdateState.downloading => 'Downloading ${(u.progress * 100).round()}%',
      UpdateState.needsPermission => 'Allow installs from this app, then come back and tap Update.',
      UpdateState.failed => u.error ?? 'Could not check for a new version.',
      UpdateState.available => 'Version ${u.latest?.version} is ready to install.',
      UpdateState.upToDate => 'You have the newest version.',
      UpdateState.idle => 'Tap to check.',
    };

/// The Settings row. It checks, shows progress and installs.
class UpdateTile extends StatelessWidget {
  const UpdateTile({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.session, u = s.updater;
    return ListenableBuilder(
      listenable: u,
      builder: (context, _) {
        final busy = u.state == UpdateState.checking || u.state == UpdateState.downloading;
        return Column(children: [
          ListTile(
            title: const Text('App update', style: TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Text(canAct(u, s.updateUrl) && u.state != UpdateState.downloading ? 'Version ${u.latest!.version} is out. You have ${s.appVersion}.' : updateLine(u)),
            trailing: busy
                ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
                : (canAct(u, s.updateUrl) ? FilledButton(onPressed: () => startUpdate(u, s.updateUrl), child: const Text('Update')) : TextButton(onPressed: u.check, child: const Text('Check'))),
          ),
          if (u.state == UpdateState.downloading) Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 12), child: LinearProgressIndicator(value: u.progress > 0 ? u.progress : null)),
        ]);
      },
    );
  }
}

/// A banner on the home screen that shows only while a newer build exists.
class UpdateBanner extends StatelessWidget {
  const UpdateBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.session, u = s.updater;
    return ListenableBuilder(
      listenable: u,
      builder: (context, _) {
        if (!canAct(u, s.updateUrl)) return const SizedBox.shrink();
        final busy = u.state == UpdateState.downloading;
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Banner2(
            busy ? 'Downloading version ${u.latest!.version}: ${(u.progress * 100).round()}%' : 'Version ${u.latest!.version} is out. You have ${s.appVersion}.',
            icon: Icons.system_update,
            color: Brand.teal,
            action: busy ? null : 'Update',
            onAction: busy ? null : () => startUpdate(u, s.updateUrl),
          ),
        );
      },
    );
  }
}
