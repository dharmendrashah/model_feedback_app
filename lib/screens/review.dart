
import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../brand/theme.dart';
import '../core/flag.dart';
import '../core/local.dart';
import '../core/runs.dart';
import '../ml/prediction.dart';
import '../widgets/kit.dart';
import 'box_canvas.dart';
import 'box_edit.dart';
import 'box_editor.dart' show editHint;

/// The one-screen answer to a photo: the photo with what the model found. A tap on the one button says Right.
/// A reviewer who edits the boxes on the photo turns the button into Save fix, so a fix needs no second screen.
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
  BoxEdit? _edit;

  LocalSub? get _sub => context.repo.byId(widget.id);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_edit != null) return;
    final sub = _sub;
    if (sub == null) return;
    final task = context.session.config?.task(sub.task);
    final isText = task?.isText ?? false;
    final p = shownRun(sub)?.prediction;
    final start = p == null ? const <Box>[] : (isText ? [for (final r in p.reads) r.box.copyWith(text: r.accepted ? r.text : '')] : p.boxes);
    _edit = BoxEdit(start: start, classes: task?.classes ?? const [], isText: isText)..addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _edit?.dispose();
    super.dispose();
  }

  Future<void> _done() async {
    await context.session.countAnswer();
    if (!mounted) return;
    Navigator.pop(context, widget.loop ? 'next' : 'done');
  }

  Future<void> _right(LocalSub sub, DeviceRun? run, BoxEdit e) async {
    if (_saving) return;
    setState(() => _saving = true);
    await context.repo.verdict(sub, 'right', bundleId: run?.bundleId, stats: {'secs': e.secs});
    await _done();
  }

  Future<void> _fix(LocalSub sub, DeviceRun? run, BoxEdit e) async {
    if (_saving) return;
    setState(() => _saving = true);
    final repo = context.repo;
    await repo.verdict(sub, 'wrong', bundleId: run?.bundleId);
    if (e.isText) {
      final marked = e.boxes.where((b) => b.text.trim().isNotEmpty).toList();
      await repo.correct(sub, texts: [for (final n in numbersOf(marked)) n.key], boxes: marked, stats: e.statsJson);
    } else {
      await repo.correct(sub, boxes: e.boxes, stats: e.statsJson);
    }
    await _done();
  }

  Future<void> _classOfLoad(BoxEdit e) async {
    final k = await pickClass(context, e.classes, e.cls, 'What is on this load?');
    if (k != null && mounted) e.setLoadClass(k);
  }

  Future<void> _leave(bool didPop) async {
    if (didPop) return;
    if (await askDiscard(context) && mounted) Navigator.pop(context);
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
        final e = _edit;
        if (sub == null || e == null) return Scaffold(appBar: AppBar(), body: const Center(child: Text('This photo is gone.')));
        final task = context.session.config?.task(sub.task);
        final isText = e.isText;
        final run = shownRun(sub);
        final p = run?.prediction;
        final flagged = p != null && !isText && task?.flag != null ? assessLoad(p.boxes, task!.flag!) : null;
        final glove = context.session.glove;
        final hit = glove ? 76.0 : 64.0;
        final small = glove ? 56.0 : 48.0;
        final fixing = e.dirty;
        final numbers = numbersOf(e.boxes);
        return PopScope(
          canPop: !e.dirty,
          onPopInvokedWithResult: (didPop, _) => _leave(didPop),
          child: Scaffold(
            appBar: AppBar(
              leading: IconButton(icon: const Icon(Icons.close), tooltip: 'Stop', onPressed: () => Navigator.maybePop(context)),
              title: Row(children: [
                if (!isText) ...[
                  Text('${e.boxes.length}', style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800, fontFeatures: [FontFeature.tabularFigures()])),
                  const SizedBox(width: 10),
                ],
                Flexible(child: ClassChip(label: isText ? 'Heat number' : nice(e.cls), extra: e.others, onTap: isText || e.classes.length < 2 ? null : () => _classOfLoad(e))),
              ]),
              actions: [
                if (fixing) ...[
                  IconButton(onPressed: e.canUndo ? e.undo : null, icon: const Icon(Icons.undo), tooltip: 'Undo', constraints: BoxConstraints(minWidth: small, minHeight: small)),
                  IconButton(onPressed: e.canRedo ? e.redo : null, icon: const Icon(Icons.redo), tooltip: 'Redo', constraints: BoxConstraints(minWidth: small, minHeight: small)),
                ] else
                  IconButton(icon: const Icon(Icons.edit_note), tooltip: 'Add a note', onPressed: () => _note(sub)),
              ],
            ),
            body: SafeArea(
              child: Column(children: [
                Expanded(
                  child: Container(
                    margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                    decoration: BoxDecoration(color: Brand.deep, borderRadius: BorderRadius.circular(18)),
                    clipBehavior: Clip.antiAlias,
                    child: BoxCanvas(edit: e, file: context.session.local.photoFile(sub.id), width: sub.width, height: sub.height, glove: glove),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    if (p == null) const Banner2('The model did not run on this photo. Draw the boxes yourself.', icon: Icons.error_outline, color: Brand.bad),
                    if (isText && p != null)
                      numbers.isEmpty
                          ? const Text('No heat number found', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: Brand.muted))
                          : Wrap(spacing: 16, runSpacing: 2, crossAxisAlignment: WrapCrossAlignment.end, children: [
                              for (final n in numbers)
                                Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
                                  Text(n.key, style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800, letterSpacing: 1, fontFeatures: [FontFeature.tabularFigures()])),
                                  const SizedBox(width: 6),
                                  Text(n.value == 1 ? '1 piece' : '${n.value} pieces', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Brand.muted)),
                                ]),
                            ]),
                    if (run != null) ...[
                      const SizedBox(height: 6),
                      Wrap(spacing: 8, runSpacing: 4, children: [
                        Pill('On this phone · ${run.latencyMs} ms', color: Brand.good, icon: Icons.smartphone),
                        if (run.test) const Pill('Test model', color: Brand.warn),
                        if (isText && p != null && p.reads.isNotEmpty) Pill('${e.boxes.where((b) => b.text.trim().isNotEmpty).length} of ${e.boxes.length} pieces read', color: Brand.teal, icon: Icons.manage_search),
                        if (fixing && !isText && p != null) Pill('Model said ${e.start.length}', color: Brand.muted),
                      ]),
                    ],
                    if (flagged != null && flagged.flagged) ...[const SizedBox(height: 8), Banner2('Check this load: ${flagged.words}. Count the pieces yourself before you trust the number.', icon: Icons.flag_outlined)],
                    if (context.session.editHintDue) ...[
                      const SizedBox(height: 6),
                      Text(editHint(isText), style: const TextStyle(fontSize: 12, height: 1.35, color: Brand.muted)),
                    ],
                  ]),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                  child: SizedBox(
                    width: double.infinity,
                    height: hit,
                    child: FilledButton.icon(
                      onPressed: _saving || (!fixing && run == null) ? null : () => fixing ? _fix(sub, run, e) : _right(sub, run, e),
                      icon: Icon(fixing ? Icons.save_outlined : Icons.check_circle_outline),
                      label: Text(fixing ? (widget.loop ? 'Save fix, next photo' : 'Save fix') : (widget.loop ? 'Right, next photo' : 'Right'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                      style: FilledButton.styleFrom(backgroundColor: fixing ? Brand.teal : Brand.good),
                    ),
                  ),
                ),
              ]),
            ),
          ),
        );
      },
    );
  }
}

/// The heat numbers on the boxes with how many pieces say each, the most common first.
List<MapEntry<String, int>> numbersOf(Iterable<Box> boxes) {
  final by = <String, int>{};
  for (final b in boxes) {
    final t = b.text.trim();
    if (t.isNotEmpty) by[t] = (by[t] ?? 0) + 1;
  }
  return by.entries.toList()
    ..sort((a, b) {
      final c = b.value.compareTo(a.value);
      return c != 0 ? c : a.key.compareTo(b.key);
    });
}
