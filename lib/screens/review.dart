
import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../brand/theme.dart';
import '../core/cfg.dart';
import '../core/flag.dart';
import '../core/local.dart';
import '../core/runs.dart';
import '../ml/prediction.dart';
import '../widgets/kit.dart';
import '../widgets/photo.dart';
import 'box_editor.dart';

/// The one-screen answer to a photo: what the model found, then "Right" or "Fix".
/// It pops 'next' when the tester answered and the camera should open again.
class ReviewScreen extends StatefulWidget {
  const ReviewScreen({super.key, required this.id, this.loop = true});

  final String id;
  final bool loop;

  @override
  State<ReviewScreen> createState() => _ReviewScreenState();
}

class _ReviewScreenState extends State<ReviewScreen> {
  bool _saving = false;

  LocalSub? get _sub => context.repo.byId(widget.id);

  Future<void> _done() async {
    if (!mounted) return;
    Navigator.pop(context, widget.loop ? 'next' : 'done');
  }

  Future<void> _right(LocalSub sub, DeviceRun? run) async {
    if (_saving) return;
    setState(() => _saving = true);
    await context.repo.verdict(sub, 'right', bundleId: run?.bundleId);
    await _done();
  }

  Future<void> _fix(LocalSub sub, TaskCfg? task, DeviceRun? run) async {
    final isText = task?.isText ?? false;
    final p = run?.prediction;
    final start = p == null ? const <Box>[] : (isText ? [for (final r in p.reads) r.box.copyWith(text: r.text)] : p.boxes);
    final repo = context.repo, glove = context.session.glove, file = context.session.local.photoFile(sub.id);
    final out = await Navigator.push<List<Box>>(
      context,
      MaterialPageRoute<List<Box>>(builder: (_) => BoxEditor(file: file, width: sub.width, height: sub.height, start: start, classes: task?.classes ?? const [], glove: glove, isText: isText, doneLabel: 'Save feedback')),
    );
    if (out == null || !mounted) return;
    setState(() => _saving = true);
    await repo.verdict(sub, 'wrong', bundleId: run?.bundleId);
    if (isText) {
      final marked = out.where((b) => b.text.trim().isNotEmpty).toList();
      await repo.correct(sub, texts: [for (final b in marked) b.text], boxes: marked);
    } else {
      await repo.correct(sub, boxes: out);
    }
    await _done();
  }

  Future<void> _note(LocalSub sub) async {
    final c = TextEditingController();
    final repo = context.repo;
    final text = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Add a note'),
        content: TextField(controller: c, autofocus: true, maxLines: 3, decoration: const InputDecoration(hintText: 'Say what you saw')),
        actions: [TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(d, c.text.trim()), child: const Text('Save'))],
      ),
    );
    if (text != null && text.isNotEmpty) {
      await repo.note(sub, text);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Note saved')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final repo = context.repo;
    return ListenableBuilder(
      listenable: repo,
      builder: (context, _) {
        final sub = _sub;
        if (sub == null) return Scaffold(appBar: AppBar(), body: const Center(child: Text('This photo is gone.')));
        final task = context.session.config?.task(sub.task);
        final isText = task?.isText ?? false;
        final run = pickRun(sub, true);
        final p = run?.prediction;
        final flagged = p != null && !isText && task?.flag != null ? assessLoad(p.boxes, task!.flag!) : null;
        final hit = context.session.glove ? 76.0 : 64.0;
        return Scaffold(
          appBar: AppBar(
            title: Text(isText ? 'Heat number' : 'Count'),
            leading: IconButton(icon: const Icon(Icons.close), tooltip: 'Stop', onPressed: () => Navigator.pop(context)),
            actions: [IconButton(icon: const Icon(Icons.edit_note), tooltip: 'Add a note', onPressed: () => _note(sub))],
          ),
          body: SafeArea(
            child: Column(children: [
              Expanded(
                child: ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 12), children: [
                  PhotoView(
                    file: context.session.local.photoFile(sub.id),
                    width: sub.width,
                    height: sub.height,
                    boxes: p == null ? const [] : (isText ? [for (final r in p.reads) r.box] : p.boxes),
                    labels: p == null || !isText ? const [] : [for (final r in p.reads) r.text],
                  ),
                  const SizedBox(height: 16),
                  if (p == null)
                    const Banner2('The model did not run on this photo.', icon: Icons.error_outline, color: Brand.bad)
                  else if (isText)
                    _Heat(p)
                  else
                    Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                      Text('${p.count}', style: bigNumber),
                      const SizedBox(width: 12),
                      Expanded(child: Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(_classLine(p), style: const TextStyle(color: Brand.muted, fontSize: 15)))),
                    ]),
                  if (run != null) ...[
                    const SizedBox(height: 8),
                    Wrap(spacing: 8, children: [Pill('On this phone · ${run.latencyMs} ms', color: Brand.good, icon: Icons.smartphone), if (run.test) const Pill('Test model', color: Brand.warn)]),
                  ],
                  if (flagged != null && flagged.flagged) ...[const SizedBox(height: 12), Banner2('Check this load: ${flagged.words}. Count the pieces yourself before you trust the number.', icon: Icons.flag_outlined)],
                ]),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
                child: Row(children: [
                  Expanded(
                    child: SizedBox(
                      height: hit,
                      child: OutlinedButton.icon(
                        onPressed: _saving ? null : () => _fix(sub, task, run),
                        icon: const Icon(Icons.edit_outlined),
                        label: const Text('Fix it', style: TextStyle(fontSize: 17)),
                        style: OutlinedButton.styleFrom(foregroundColor: Brand.bad, side: const BorderSide(color: Brand.bad, width: 1.5)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: SizedBox(
                      height: hit,
                      child: FilledButton.icon(
                        onPressed: _saving || run == null ? null : () => _right(sub, run),
                        icon: const Icon(Icons.check_circle_outline),
                        label: Text(widget.loop ? 'Right, next photo' : 'Right', style: const TextStyle(fontSize: 17)),
                        style: FilledButton.styleFrom(backgroundColor: Brand.good),
                      ),
                    ),
                  ),
                ]),
              ),
            ]),
          ),
        );
      },
    );
  }

  String _classLine(Prediction p) {
    final by = <String, int>{};
    for (final b in p.boxes) {
      by[b.cls] = (by[b.cls] ?? 0) + 1;
    }
    if (by.isEmpty) return 'found';
    return by.entries.map((e) => '${e.value} ${e.key.replaceAll('_', ' ')}').join(', ');
  }
}

class _Heat extends StatelessWidget {
  const _Heat(this.p);

  final Prediction p;

  @override
  Widget build(BuildContext context) {
    if (p.texts.isEmpty) return const Text('No heat number found', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: Brand.muted));
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (final t in p.texts) Text(t, style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w800, letterSpacing: 1, fontFeatures: [FontFeature.tabularFigures()])),
    ]);
  }
}
