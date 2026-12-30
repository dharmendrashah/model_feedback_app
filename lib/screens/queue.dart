import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../brand/theme.dart';
import '../widgets/kit.dart';
import 'result.dart';

/// What has not reached the server yet. Everything here retries on its own, and the button runs it now.
class QueueScreen extends StatelessWidget {
  const QueueScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final repo = context.repo;
    return ListenableBuilder(
      listenable: repo,
      builder: (context, _) {
        final waiting = repo.subs.where((s) => !s.sent).toList();
        return Scaffold(
          appBar: AppBar(title: const Text('Queue')),
          body: RefreshIndicator(
            onRefresh: repo.sync,
            child: ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 20), children: [
              if (waiting.isEmpty)
                const Padding(padding: EdgeInsets.only(top: 80), child: Column(children: [Icon(Icons.cloud_done_outlined, size: 56, color: Brand.good), SizedBox(height: 14), Text('Everything is sent', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800))]))
              else ...[
                FilledButton.icon(onPressed: repo.syncing ? null : repo.sync, icon: repo.syncing ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white)) : const Icon(Icons.sync), label: Text(repo.syncing ? 'Sending' : 'Send now')),
                const SizedBox(height: 14),
                for (final s in waiting) ...[
                  Card(
                    child: ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                      title: Text(context.session.config?.task(s.task)?.title ?? s.task, style: const TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: Text(s.rejected != null ? 'Not accepted: ${s.rejected}' : (s.error ?? 'Waiting to send'), maxLines: 2, overflow: TextOverflow.ellipsis),
                      trailing: Text(niceTime(s.createdAt), style: const TextStyle(color: Brand.muted, fontSize: 12.5)),
                      onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => ResultScreen(id: s.id))),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
              ],
            ]),
          ),
        );
      },
    );
  }
}
