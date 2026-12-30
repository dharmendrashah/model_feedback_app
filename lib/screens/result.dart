import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../app.dart';
import '../brand/theme.dart';
import '../core/cfg.dart';
import '../core/flag.dart';
import '../core/local.dart';
import '../ml/prediction.dart';
import '../widgets/kit.dart';
import '../widgets/photo.dart';
import '../core/runs.dart';
import 'box_editor.dart';
import 'compare.dart';

class ResultScreen extends StatelessWidget {
  const ResultScreen({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context) {
    final repo = context.repo;
    return ListenableBuilder(
      listenable: repo,
      builder: (context, _) {
        final sub = repo.byId(id);
        final task = context.session.config?.task(sub?.task ?? '');
        if (sub == null) {
          return Scaffold(appBar: AppBar(), body: const Center(child: Text('This photo is gone.')));
        }
        if (sub.blindOpen) return _BlindPage(sub: sub, task: task);
        return _ResultPage(sub: sub, task: task);
      },
    );
  }
}

// ----- blind

class _BlindPage extends StatefulWidget {
  const _BlindPage({required this.sub, required this.task});

  final LocalSub sub;
  final TaskCfg? task;

  @override
  State<_BlindPage> createState() => _BlindPageState();
}

class _BlindPageState extends State<_BlindPage> {
  int _n = 0;
  String _from = 'scene';
  final _field = TextEditingController(text: '0');

  void _set(int v) => setState(() {
        _n = v < 0 ? 0 : v;
        _field.text = '$_n';
      });

  @override
  Widget build(BuildContext context) {
    final s = widget.sub;
    final repo = context.repo;
    return Scaffold(
      appBar: AppBar(title: const Text('Count first')),
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.all(20), children: [
          PhotoView(file: context.session.local.photoFile(s.id), width: s.width, height: s.height),
          const SizedBox(height: 20),
          const Text('How many do you count?', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, letterSpacing: -0.3)),
          const SizedBox(height: 6),
          const Text('Count before you see the model. This shows how close the model is to a person.', style: TextStyle(color: Brand.muted, height: 1.4)),
          const SizedBox(height: 18),
          Row(children: [
            IconButton.filledTonal(onPressed: () => _set(_n - 1), icon: const Icon(Icons.remove), iconSize: 28),
            const SizedBox(width: 12),
            Expanded(
              child: TextField(
                controller: _field,
                keyboardType: TextInputType.number,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w800),
                onChanged: (v) => _n = int.tryParse(v) ?? 0,
              ),
            ),
            const SizedBox(width: 12),
            IconButton.filledTonal(onPressed: () => _set(_n + 1), icon: const Icon(Icons.add), iconSize: 28),
          ]),
          const SizedBox(height: 16),
          const Text('Did you count at the scene, or from the photo?', style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          SegmentedButton<String>(
            segments: const [ButtonSegment(value: 'scene', label: Text('At the scene')), ButtonSegment(value: 'photo', label: Text('From the photo'))],
            selected: {_from},
            onSelectionChanged: (v) => setState(() => _from = v.first),
          ),
          const SizedBox(height: 22),
          FilledButton(onPressed: () => repo.blind(s, count: _n, from: _from), child: const Text('Show the model result')),
          const SizedBox(height: 8),
          TextButton(onPressed: () => repo.blind(s), child: const Text('Skip')),
        ]),
      ),
    );
  }
}

// ----- result

class _ResultPage extends StatefulWidget {
  const _ResultPage({required this.sub, required this.task});

  final LocalSub sub;
  final TaskCfg? task;

  @override
  State<_ResultPage> createState() => _ResultPageState();
}

class _ResultPageState extends State<_ResultPage> {
  bool _test = false;
  bool _fixing = false;
  final _count = TextEditingController();
  final _texts = TextEditingController();
  final _note = TextEditingController();
  String? _reason;
  List<Box>? _boxes;

  LocalSub get sub => widget.sub;
  bool get isText => widget.task?.isText ?? false;

  @override
  void initState() {
    super.initState();
    final repo = context.getInheritedWidgetOfExactType<Scope>()!.repo;
    repo.refreshServer(sub).catchError((_) {});
  }

  void _openFix(Prediction? p) {
    _count.text = '${p?.count ?? 0}';
    _texts.text = (p?.texts ?? const []).join('\n');
    _boxes = null;
    setState(() => _fixing = true);
  }

  bool get _needsReason => (widget.task?.reasons ?? const []).isNotEmpty;

  bool get _canSave {
    if (_needsReason && _reason == null) return false;
    if (isText) return true;
    final n = int.tryParse(_count.text.trim());
    return n != null && n >= 0;
  }

  void _step(int by) {
    final n = (int.tryParse(_count.text.trim()) ?? 0) + by;
    setState(() => _count.text = '${n < 0 ? 0 : n}');
  }

  Future<void> _editBoxes(Prediction? p) async {
    final out = await Navigator.push<List<Box>>(
      context,
      MaterialPageRoute<List<Box>>(builder: (_) => BoxEditor(file: context.session.local.photoFile(sub.id), width: sub.width, height: sub.height, start: _boxes ?? p?.boxes ?? const [], classes: widget.task?.classes ?? const [], glove: context.session.glove)),
    );
    if (out == null || !mounted) return;
    setState(() {
      _boxes = out;
      _count.text = '${out.length}';
    });
  }

  Future<void> _saveFix() async {
    final repo = context.repo;
    if (!_canSave) return;
    if (isText) {
      final list = _texts.text.split('\n').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
      await repo.correct(sub, texts: list, reason: _reason);
    } else if (_boxes != null) {
      await repo.correct(sub, boxes: _boxes, reason: _reason);
    } else {
      await repo.correct(sub, count: int.parse(_count.text.trim()), reason: _reason);
    }
    if (mounted) setState(() => _fixing = false);
  }

  void _compare() => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => CompareScreen(id: sub.id)));

  Future<void> _share() async {
    final s = context.session;
    final run = pickRun(sub, _test);
    final line = isText ? 'Heat number: ${(run?.prediction.texts ?? const []).join(', ')}' : 'Count: ${run?.prediction.count ?? context.repo.serverCount(sub) ?? '-'}';
    await SharePlus.instance.share(ShareParams(text: '$line\nCode ${showCode(sub.code)}', files: [XFile(s.local.photoFile(sub.id).path)]));
  }

  Future<void> _report() async {
    final t = widget.task;
    final reasons = t?.reasons ?? const <String>[];
    final note = TextEditingController();
    String? pick;
    final repo = context.repo;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => Padding(
          padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.of(c).viewInsets.bottom),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('What is wrong?', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final r in reasons) ChoiceChip(label: Text(t?.reasonLabels[r] ?? r), selected: pick == r, onSelected: (_) => set(() => pick = r)),
            ]),
            const SizedBox(height: 12),
            TextField(controller: note, maxLines: 2, decoration: const InputDecoration(hintText: 'Add a note (optional)')),
            const SizedBox(height: 14),
            FilledButton(
              onPressed: pick == null
                  ? null
                  : () {
                      repo.report(sub, pick!, note.text.trim());
                      Navigator.pop(c);
                    },
              child: const Text('Send report'),
            ),
          ]),
        ),
      ),
    );
  }

  Future<void> _delete() async {
    final repo = context.repo;
    final nav = Navigator.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Delete this photo?'),
        content: const Text('It leaves this phone and the server.'),
        actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Keep')), TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Delete'))],
      ),
    );
    if (ok != true) return;
    try {
      await repo.remove(sub);
      nav.pop();
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not delete without signal. Try again online.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.session, repo = context.repo;
    final stable = sub.runs.where((r) => !r.test).firstOrNull, test = sub.runs.where((r) => r.test).firstOrNull;
    final run = _test && test != null ? test : (stable ?? test);
    final p = run?.prediction;
    final serverN = repo.serverCount(sub);
    final serverTexts = _serverTexts();
    final verdict = sub.verdictFor(run?.bundleId);
    final nRuns = finishedRuns(sub).length;
    final fix = sub.correction;
    return Scaffold(
      appBar: AppBar(title: Text(widget.task?.title ?? 'Result'), actions: [IconButton(onPressed: _share, icon: const Icon(Icons.ios_share), tooltip: 'Share')]),
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 28), children: [
          PhotoView(
            file: s.local.photoFile(sub.id),
            width: sub.width,
            height: sub.height,
            boxes: p == null ? const [] : (isText ? [for (final r in p.reads) r.box] : p.boxes),
            labels: p == null || !isText ? const [] : [for (final r in p.reads) r.text],
          ),
          if (stable != null && test != null) ...[
            const SizedBox(height: 12),
            SegmentedButton<bool>(
              segments: const [ButtonSegment(value: false, label: Text('Stable model')), ButtonSegment(value: true, label: Text('Test model'))],
              selected: {_test},
              onSelectionChanged: (v) => setState(() => _test = v.first),
            ),
          ],
          const SizedBox(height: 18),
          if (p != null) ...[
            if (isText)
              _TextResult(p)
            else
              Row(crossAxisAlignment: CrossAxisAlignment.end, children: [Text('${p.count}', style: bigNumber), const SizedBox(width: 12), Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(_classLine(p), style: const TextStyle(color: Brand.muted, fontSize: 15)))]),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 6, children: [
              Pill('On this phone · ${run!.latencyMs} ms', color: Brand.good, icon: Icons.smartphone),
              if (run.test) const Pill('Test model', color: Brand.warn),
            ]),
          ] else if (serverN != null || serverTexts.isNotEmpty) ...[
            if (isText) Text(serverTexts.join('\n'), style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800)) else Text('$serverN', style: bigNumber),
            const SizedBox(height: 8),
            const Pill('Server check', color: Brand.teal, icon: Icons.cloud_done_outlined),
          ] else
            Banner2(sub.state == 'rejected' ? 'The server could not use this photo (${sub.rejected}). Take it again.' : 'No model on this phone, so the server checks the photo. The result shows here when it is ready.', icon: sub.state == 'rejected' ? Icons.error_outline : Icons.hourglass_top, color: sub.state == 'rejected' ? Brand.bad : Brand.muted),
          if (p != null && !isText && widget.task?.flag != null && assessLoad(p.boxes, widget.task!.flag!).flagged) ...[
            const SizedBox(height: 12),
            Banner2('Check this load: ${assessLoad(p.boxes, widget.task!.flag!).words}. Count the pieces yourself before you trust the number.', icon: Icons.flag_outlined),
          ],
          if (p != null && !isText && serverN != null && serverN != p.count) ...[const SizedBox(height: 12), Banner2('The server counts $serverN. This phone counts ${p.count}.', icon: Icons.compare_arrows, action: 'Compare', onAction: _compare)],
          if (p != null && isText && serverTexts.isNotEmpty && serverTexts.join('|') != p.texts.join('|')) ...[const SizedBox(height: 12), Banner2('The server reads ${serverTexts.join(', ')}.', icon: Icons.compare_arrows, action: 'Compare', onAction: _compare)],
          if (nRuns > 1) ...[const SizedBox(height: 12), OutlinedButton.icon(onPressed: _compare, icon: const Icon(Icons.compare_arrows), label: Text('Compare $nRuns runs'))],
          const SectionTitle('IS THIS RIGHT?'),
          Row(children: [
            for (final v in const [('right', 'Right', Icons.check_circle_outline, Brand.good), ('wrong', 'Wrong', Icons.cancel_outlined, Brand.bad), ('unsure', 'Not sure', Icons.help_outline, Brand.warn)]) ...[
              Expanded(
                child: _VerdictButton(
                  label: v.$2,
                  icon: v.$3,
                  color: v.$4,
                  on: verdict == v.$1,
                  onTap: () {
                    repo.verdict(sub, v.$1, bundleId: run?.bundleId);
                    if (v.$1 == 'wrong') _openFix(p);
                  },
                ),
              ),
              if (v.$1 != 'unsure') const SizedBox(width: 10),
            ]
          ]),
          if (verdict == 'wrong' && !_fixing) ...[
            const SizedBox(height: 12),
            fix == null
                ? OutlinedButton.icon(onPressed: () => _openFix(p), icon: const Icon(Icons.edit_outlined), label: Text(isText ? 'Type the right heat number' : 'Enter the right count'))
                : Banner2(isText ? 'Your answer: ${((fix.payload['texts'] as List?) ?? const []).join(', ')}' : 'Your count: ${fix.payload['count']}${fix.payload['boxes'] != null ? ' (boxes drawn)' : ''}', icon: Icons.check, color: Brand.good, action: 'Change', onAction: () => _openFix(p)),
          ],
          if (_fixing) ...[const SizedBox(height: 14), _fixCard(p)],
          const SectionTitle('NOTE'),
          TextField(
            controller: _note,
            maxLines: 2,
            decoration: InputDecoration(hintText: 'Say what you saw (optional)', suffixIcon: IconButton(icon: const Icon(Icons.send), onPressed: () {
              final t = _note.text.trim();
              if (t.isEmpty) return;
              repo.note(sub, t);
              _note.clear();
              FocusScope.of(context).unfocus();
            })),
          ),
          for (final e in sub.events.where((e) => e.type == 'note')) Padding(padding: const EdgeInsets.only(top: 8, left: 4), child: Text('• ${e.payload['text']}', style: const TextStyle(color: Brand.muted))),
          const SizedBox(height: 22),
          Row(children: [
            Expanded(child: OutlinedButton.icon(onPressed: _report, icon: const Icon(Icons.flag_outlined), label: const Text('Report a problem'))),
            const SizedBox(width: 10),
            IconButton.outlined(onPressed: _delete, icon: const Icon(Icons.delete_outline), tooltip: 'Delete'),
          ]),
          const SizedBox(height: 18),
          Row(children: [
            _Sync(sub),
            const Spacer(),
            Text('Code ${showCode(sub.code)}', style: const TextStyle(fontSize: 12.5, color: Brand.muted, fontFeatures: [FontFeature.tabularFigures()])),
          ]),
        ]),
      ),
    );
  }

  Widget _fixCard(Prediction? p) {
    final t = widget.task;
    final drawn = _boxes != null;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(isText ? 'What does the heat number say?' : 'How many are there?', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
          const SizedBox(height: 10),
          if (isText)
            TextField(controller: _texts, maxLines: 3, autocorrect: false, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(hintText: 'One heat number per line'), onChanged: (_) => setState(() {}))
          else ...[
            Row(children: [
              IconButton.filledTonal(onPressed: drawn ? null : () => _step(-1), icon: const Icon(Icons.remove), tooltip: 'One less'),
              const SizedBox(width: 10),
              Expanded(child: TextField(controller: _count, enabled: !drawn, keyboardType: TextInputType.number, textAlign: TextAlign.center, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800), onChanged: (_) => setState(() {}))),
              const SizedBox(width: 10),
              IconButton.filledTonal(onPressed: drawn ? null : () => _step(1), icon: const Icon(Icons.add), tooltip: 'One more'),
            ]),
            const SizedBox(height: 10),
            OutlinedButton.icon(onPressed: () => _editBoxes(p), icon: const Icon(Icons.edit_outlined), label: Text(drawn ? 'Edit the boxes again' : 'Edit the boxes')),
            if (drawn) TextButton(onPressed: () => setState(() => _boxes = null), child: const Text('Use a plain count instead')),
          ],
          if ((t?.reasons ?? const []).isNotEmpty) ...[
            const SizedBox(height: 14),
            const Text('What went wrong?', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final r in t!.reasons) ChoiceChip(label: Text(t.reasonLabels[r] ?? r), selected: _reason == r, onSelected: (v) => setState(() => _reason = v ? r : null)),
            ]),
          ],
          const SizedBox(height: 14),
          Row(children: [
            Expanded(child: FilledButton(onPressed: _canSave ? _saveFix : null, child: const Text('Save'))),
            const SizedBox(width: 10),
            TextButton(onPressed: () => setState(() => _fixing = false), child: const Text('Cancel')),
          ]),
        ]),
      ),
    );
  }

  List<String> _serverTexts() {
    final runs = (sub.server?['runs'] as List?) ?? const [];
    for (final r in runs.cast<Map>()) {
      if (r['executed_on'] == 'server' && r['channel'] == 'stable' && r['state'] == 'succeeded') {
        return (((r['prediction'] as Map?)?['texts'] as List?) ?? const []).map((e) => '$e').toList();
      }
    }
    return const [];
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

class _TextResult extends StatelessWidget {
  const _TextResult(this.p);

  final Prediction p;

  @override
  Widget build(BuildContext context) {
    if (p.texts.isEmpty) return const Text('No heat number found', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: Brand.muted));
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (final t in p.texts) Text(t, style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w800, letterSpacing: 1, fontFeatures: [FontFeature.tabularFigures()])),
    ]);
  }
}

class _VerdictButton extends StatelessWidget {
  const _VerdictButton({required this.label, required this.icon, required this.color, required this.on, required this.onTap});

  final String label;
  final IconData icon;
  final Color color;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: on ? color : Colors.white,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Container(
            height: 76,
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: on ? color : Brand.line, width: 1.5)),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(icon, color: on ? Colors.white : color, size: 26),
              const SizedBox(height: 4),
              Text(label, style: TextStyle(fontWeight: FontWeight.w700, color: on ? Colors.white : Brand.ink)),
            ]),
          ),
        ),
      );
}

class _Sync extends StatelessWidget {
  const _Sync(this.sub);

  final LocalSub sub;

  @override
  Widget build(BuildContext context) {
    final (text, color, icon) = switch (sub.state) {
      'received' => ('Sent to Elitale', Brand.good, Icons.cloud_done_outlined),
      'rejected' => ('Not accepted', Brand.bad, Icons.error_outline),
      'paused' => ('Waiting for signal', Brand.warn, Icons.cloud_off),
      _ => ('Sending', Brand.muted, Icons.cloud_upload_outlined),
    };
    return Pill(text, color: color, icon: icon);
  }
}
