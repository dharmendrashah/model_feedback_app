import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../brand/theme.dart';
import '../core/cfg.dart';
import '../widgets/kit.dart';

const _problems = ['The result was wrong', 'The app was slow', 'The photo was hard to take', 'I did not understand a screen', 'The app lost my photo', 'Nothing went wrong'];

/// Three questions after a mission (plan D23): was it easy, what went wrong, would you use it.
class SurveyScreen extends StatefulWidget {
  const SurveyScreen({super.key, required this.mission});

  final Mission mission;

  @override
  State<SurveyScreen> createState() => _SurveyScreenState();
}

class _SurveyScreenState extends State<SurveyScreen> {
  int? _easy;
  final _wrong = <String>{};
  final _note = TextEditingController();
  String? _use;
  bool _busy = false;
  String? _error;

  Future<void> _send() async {
    final s = context.session;
    final nav = Navigator.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await s.sendSurvey(widget.mission, {
        'easy': _easy,
        'wrong': _wrong.toList(),
        if (_note.text.trim().isNotEmpty) 'wrong_note': _note.text.trim(),
        'would_use': _use,
        'task': widget.mission.task,
      });
      nav.pop();
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Could not send without signal. Try again online.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final ready = _easy != null && _use != null;
    return Scaffold(
      appBar: AppBar(title: const Text('Quick questions')),
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 28), children: [
          const Text('This checks the model and the app, not you.', style: TextStyle(color: Brand.muted, height: 1.4)),
          const SectionTitle('WAS IT EASY?'),
          Row(children: [
            for (var i = 1; i <= 5; i++) ...[
              Expanded(child: _Score(value: i, on: _easy == i, onTap: () => setState(() => _easy = i))),
              if (i < 5) const SizedBox(width: 8),
            ]
          ]),
          const Padding(padding: EdgeInsets.fromLTRB(4, 6, 4, 0), child: Row(children: [Text('Hard', style: TextStyle(fontSize: 12.5, color: Brand.muted)), Spacer(), Text('Easy', style: TextStyle(fontSize: 12.5, color: Brand.muted))])),
          const SectionTitle('WHAT WENT WRONG?'),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final p in _problems)
              FilterChip(label: Text(p), selected: _wrong.contains(p), onSelected: (v) => setState(() => v ? _wrong.add(p) : _wrong.remove(p))),
          ]),
          const SizedBox(height: 12),
          TextField(controller: _note, maxLines: 2, decoration: const InputDecoration(hintText: 'Tell us more (optional)')),
          const SectionTitle('WOULD YOU USE IT?'),
          SegmentedButton<String>(
            segments: const [ButtonSegment(value: 'yes', label: Text('Yes')), ButtonSegment(value: 'maybe', label: Text('Maybe')), ButtonSegment(value: 'no', label: Text('No'))],
            selected: {?_use},
            emptySelectionAllowed: true,
            onSelectionChanged: (v) => setState(() => _use = v.isEmpty ? null : v.first),
          ),
          if (_error != null) ...[const SizedBox(height: 14), Banner2(_error!, color: Brand.bad, icon: Icons.error_outline)],
          const SizedBox(height: 24),
          FilledButton(onPressed: ready && !_busy ? _send : null, child: Text(_busy ? 'Sending' : 'Send')),
        ]),
      ),
    );
  }
}

class _Score extends StatelessWidget {
  const _Score({required this.value, required this.on, required this.onTap});

  final int value;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: on ? Brand.teal : Colors.white,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Container(
            height: 56,
            alignment: Alignment.center,
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: on ? Brand.teal : Brand.line, width: 1.5)),
            child: Text('$value', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: on ? Colors.white : Brand.ink)),
          ),
        ),
      );
}
