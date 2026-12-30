import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../brand/theme.dart';
import '../core/local.dart';
import '../widgets/kit.dart';
import 'result.dart';

class HistoryScreen extends StatelessWidget {
  const HistoryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final repo = context.repo, s = context.session;
    return ListenableBuilder(
      listenable: repo,
      builder: (context, _) {
        final subs = repo.subs;
        return Scaffold(
          appBar: AppBar(title: const Text('History')),
          body: subs.isEmpty
              ? const Center(child: Padding(padding: EdgeInsets.all(32), child: Text('Your photos show here after you take them.', textAlign: TextAlign.center, style: TextStyle(color: Brand.muted, fontSize: 16))))
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                  itemCount: subs.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (c, i) => _Row(sub: subs[i], session: s),
                ),
        );
      },
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.sub, required this.session});

  final LocalSub sub;
  final dynamic session;

  @override
  Widget build(BuildContext context) {
    final s = context.session, repo = context.repo;
    final run = sub.runs.where((r) => !r.test).firstOrNull ?? sub.runs.firstOrNull;
    final isText = run?.prediction.isText ?? s.config?.task(sub.task)?.isText ?? false;
    final headline = sub.blindOpen
        ? 'Count first'
        : run != null
            ? (isText ? (run.prediction.texts.isEmpty ? 'No heat number' : run.prediction.texts.join(', ')) : '${run.prediction.count}')
            : (repo.serverCount(sub)?.toString() ?? 'Server check');
    final v = sub.verdict;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => ResultScreen(id: sub.id))),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(children: [
            ClipRRect(borderRadius: BorderRadius.circular(12), child: Image.file(s.local.photoFile(sub.id), width: 68, height: 68, fit: BoxFit.cover, cacheWidth: 200, errorBuilder: (_, _, _) => Container(width: 68, height: 68, color: Brand.line))),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(headline, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                const SizedBox(height: 2),
                Text('${s.config?.task(sub.task)?.title ?? sub.task} · ${niceTime(sub.createdAt)}', style: const TextStyle(fontSize: 13, color: Brand.muted)),
              ]),
            ),
            if (v != null) Pill(v == 'right' ? 'Right' : (v == 'wrong' ? 'Wrong' : 'Unsure'), color: v == 'right' ? Brand.good : (v == 'wrong' ? Brand.bad : Brand.warn)),
            if (!sub.sent) const Padding(padding: EdgeInsets.only(left: 8), child: Icon(Icons.cloud_upload_outlined, size: 20, color: Brand.muted)),
          ]),
        ),
      ),
    );
  }
}
