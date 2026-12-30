import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../brand/theme.dart';
import '../core/cfg.dart';
import '../core/local.dart';
import '../core/runs.dart';
import '../widgets/kit.dart';
import '../widgets/photo.dart';

/// Every run of a photo side by side: one tab per distinct result, with the phone and the server marked (plan D6, D17).
class CompareScreen extends StatefulWidget {
  const CompareScreen({super.key, required this.id});

  final String id;

  @override
  State<CompareScreen> createState() => _CompareScreenState();
}

class _CompareScreenState extends State<CompareScreen> {
  int _i = 0;

  Future<void> _write(LocalSub sub, Map<String, String> v) async {
    final nav = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    await context.repo.verdicts(sub, v);
    messenger.showSnackBar(const SnackBar(content: Text('Saved.')));
    nav.pop();
  }

  @override
  Widget build(BuildContext context) {
    final repo = context.repo;
    return ListenableBuilder(
      listenable: repo,
      builder: (context, _) {
        final sub = repo.byId(widget.id);
        if (sub == null) return Scaffold(appBar: AppBar(), body: const Center(child: Text('This photo is gone.')));
        final TaskCfg? task = context.session.config?.task(sub.task);
        final runs = finishedRuns(sub);
        final groups = groupRuns(runs);
        if (groups.isEmpty) return Scaffold(appBar: AppBar(title: const Text('Compare')), body: const Padding(padding: EdgeInsets.all(20), child: Banner2('No run has a result yet.', icon: Icons.hourglass_top, color: Brand.muted)));
        final i = _i.clamp(0, groups.length - 1);
        final g = groups[i];
        final p = g.first.prediction;
        final isText = p.isText || (task?.isText ?? false);
        final pending = ((sub.server?['runs'] as List?) ?? const []).cast<Map>().where((r) => r['executed_on'] == 'server' && (r['state'] == 'queued' || r['state'] == 'running')).length;
        return Scaffold(
          appBar: AppBar(title: const Text('Compare runs')),
          body: SafeArea(
            child: ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 28), children: [
              PhotoView(
                file: context.session.local.photoFile(sub.id),
                width: sub.width,
                height: sub.height,
                boxes: isText ? [for (final r in p.reads) r.box] : p.boxes,
                labels: isText ? [for (final r in p.reads) r.text] : const [],
              ),
              const SizedBox(height: 14),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (var k = 0; k < groups.length; k++) ChoiceChip(label: Text(_tab(groups[k], isText)), selected: k == i, onSelected: (_) => setState(() => _i = k)),
              ]),
              const SizedBox(height: 14),
              Row(children: [
                Expanded(child: OutlinedButton.icon(onPressed: i == 0 ? null : () => setState(() => _i = i - 1), icon: const Icon(Icons.chevron_left), label: const Text('Previous'))),
                Padding(padding: const EdgeInsets.symmetric(horizontal: 14), child: Text('${i + 1} of ${groups.length}', style: const TextStyle(color: Brand.muted, fontWeight: FontWeight.w600))),
                Expanded(child: OutlinedButton.icon(onPressed: i == groups.length - 1 ? null : () => setState(() => _i = i + 1), iconAlignment: IconAlignment.end, icon: const Icon(Icons.chevron_right), label: const Text('Next'))),
              ]),
              const SizedBox(height: 18),
              if (isText)
                Text(p.texts.isEmpty ? 'No heat number' : p.texts.join('\n'), style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w800, letterSpacing: 1))
              else
                Text('${p.count}', style: bigNumber),
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 6, children: [
                for (final r in g) Pill('${r.where} · ${r.model}${r.latencyMs == null ? '' : ' · ${r.latencyMs} ms'}', color: r.onDevice ? Brand.good : Brand.teal, icon: r.onDevice ? Icons.smartphone : Icons.cloud_done_outlined),
              ]),
              if (groups.length == 1) ...[const SizedBox(height: 12), const Banner2('Every run gave the same result.', icon: Icons.check_circle_outline, color: Brand.good)],
              if (pending > 0) ...[const SizedBox(height: 12), Banner2('$pending more ${pending == 1 ? 'run is' : 'runs are'} still working. Come back to compare them.', icon: Icons.hourglass_top, color: Brand.muted)],
              const SectionTitle('PICK THE RIGHT ONE'),
              FilledButton.icon(onPressed: () => _write(sub, verdictsFor(runs, chosen: g)), icon: const Icon(Icons.check_circle_outline), label: const Text('This one is right')),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(child: OutlinedButton(onPressed: () => _write(sub, verdictsFor(runs)), child: const Text('All right'))),
                const SizedBox(width: 10),
                Expanded(child: OutlinedButton(onPressed: () => _write(sub, verdictsFor(runs, all: 'wrong')), child: const Text('None right'))),
              ]),
              const SizedBox(height: 10),
              OutlinedButton(onPressed: () => _write(sub, verdictsFor(runs, all: 'unsure')), child: const Text('Not sure')),
            ]),
          ),
        );
      },
    );
  }

  String _tab(List<RunView> g, bool isText) {
    final r = g.first;
    final head = isText ? (r.prediction.texts.isEmpty ? 'No text' : r.prediction.texts.first) : '${r.prediction.count}';
    final dev = g.any((x) => x.onDevice), srv = g.any((x) => !x.onDevice);
    final tag = dev && srv ? 'Phone and server' : (dev ? 'Phone' : 'Server');
    return '$head · $tag';
  }
}
