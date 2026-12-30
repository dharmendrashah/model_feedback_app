import 'dart:async';
import 'dart:io';

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

import '../app.dart';
import '../brand/theme.dart';
import '../core/cfg.dart';
import '../core/model_store.dart';
import '../widgets/kit.dart';
import '../widgets/update_tile.dart';
import 'history.dart';
import 'review.dart';
import 'settings.dart';
import 'survey.dart';

/// The one screen the tester works in: pick the model, take a photo, answer on the next screen, and the camera opens again.
/// A photo that is dark or blurry gets a retake offer before the model reads it (plan D1).
class TestScreen extends StatefulWidget {
  const TestScreen({super.key});

  /// Tests set this to hand over photos instead of opening the camera.
  static Future<XFile?> Function(ImageSource source)? debugPick;

  @override
  State<TestScreen> createState() => _TestScreenState();
}

enum _Ready { none, waiting, downloading, failed, ready }

class _TestScreenState extends State<TestScreen> {
  final _picker = ImagePicker();
  bool _busy = false;
  String? _error;

  TaskCfg? _task(List<TaskCfg> tasks) {
    if (tasks.isEmpty) return null;
    final saved = context.session.prefs.getString('last_task');
    return tasks.where((t) => t.id == saved).firstOrNull ?? tasks.first;
  }

  _Ready _ready(TaskCfg t) {
    final s = context.session;
    final models = s.modelsFor(t);
    if (models.isEmpty) return _Ready.none;
    final states = [for (final m in models) s.models.stateOf(m)];
    if (states.contains(ModelState.ready)) return _Ready.ready;
    if (states.contains(ModelState.downloading)) return _Ready.downloading;
    if (states.contains(ModelState.failed)) return _Ready.failed;
    return _Ready.waiting;
  }

  double _progress(TaskCfg t) {
    final s = context.session;
    final models = s.modelsFor(t);
    if (models.isEmpty) return 0;
    return models.map(s.models.progressOf).reduce((a, b) => a + b) / models.length;
  }

  Future<XFile?> _pick(ImageSource src) async {
    final hook = TestScreen.debugPick;
    if (hook != null) return hook(src);
    try {
      return await _picker.pickImage(source: src, requestFullMetadata: true);
    } catch (_) {
      if (mounted) setState(() => _error = src == ImageSource.camera ? 'The camera did not open. Check the camera permission in Settings.' : 'The gallery did not open.');
      return null;
    }
  }

  /// One photo from the camera or gallery to the answer. It returns true when the tester wants the next photo.
  Future<bool> _one(TaskCfg t, ImageSource src) async {
    final repo = context.repo, s = context.session;
    final nav = Navigator.of(context);
    while (true) {
      final f = await _pick(src);
      if (f == null || !mounted) return false;
      setState(() {
        _busy = true;
        _error = null;
      });
      try {
        final shot = await repo.inspect(File(f.path), t, capturePath: src == ImageSource.camera ? 'camera' : 'gallery');
        final problem = shot.quality.problem(t.minSharpness, t.minBrightness);
        if (problem != null) {
          setState(() => _busy = false);
          final again = await _askRetake(problem);
          if (!mounted) return false;
          if (again == null) return false;
          if (again) continue;
          setState(() => _busy = true);
        }
        final runs = await repo.runModels(t, shot.raster);
        if (runs.isEmpty) {
          if (mounted) setState(() => _error = 'The model could not read this photo. Take it again.');
          return false;
        }
        final sub = await repo.keep(t, shot, code: s.newCode(), runs: runs, note: problem);
        if (!mounted) return false;
        setState(() => _busy = false);
        final r = await nav.push<String>(MaterialPageRoute<String>(builder: (_) => ReviewScreen(id: sub.id, loop: src == ImageSource.camera)));
        return r == 'next';
      } catch (e, st) {
        unawaited(Sentry.captureException(e, stackTrace: st));
        if (mounted) setState(() => _error = 'This photo could not be read. Try another one.');
        return false;
      } finally {
        if (mounted) setState(() => _busy = false);
      }
    }
  }

  Future<void> _go(TaskCfg t, ImageSource src) async {
    while (mounted) {
      final next = await _one(t, src);
      if (!next || src != ImageSource.camera) break;
    }
  }

  /// True to retake, false to use the photo anyway, null to leave.
  Future<bool?> _askRetake(String problem) => showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Retake this photo?'),
          content: Text(problem),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Use it anyway')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Retake')),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final s = context.session, repo = context.repo;
    return ListenableBuilder(
      listenable: Listenable.merge([s, s.models, repo]),
      builder: (context, _) {
        final cfg = s.config;
        final tasks = cfg?.tasks ?? const <TaskCfg>[];
        final t = _task(tasks);
        final st = t == null ? _Ready.none : _ready(t);
        final today = repo.subs.where((x) => DateTime.tryParse(x.createdAt)?.toLocal().day == DateTime.now().day && DateTime.now().difference(DateTime.tryParse(x.createdAt) ?? DateTime(2000)).inHours < 24).length;
        return Scaffold(
          body: SafeArea(
            child: RefreshIndicator(
              onRefresh: s.refreshConfig,
              child: ListView(padding: const EdgeInsets.fromLTRB(20, 14, 20, 24), children: [
                Row(children: [
                  const Mark(size: 38),
                  const SizedBox(width: 12),
                  const Expanded(child: Text('Model test', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, letterSpacing: -0.3))),
                  IconButton(
                    onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const HistoryScreen())),
                    icon: Badge(isLabelVisible: repo.pending > 0, label: Text('${repo.pending}'), child: const Icon(Icons.history)),
                    tooltip: 'History',
                  ),
                  IconButton(onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const SettingsScreen())), icon: const Icon(Icons.tune), tooltip: 'Settings'),
                ]),
                const SizedBox(height: 18),
                const UpdateBanner(),
                if (s.configNote != null) ...[Banner2(s.configNote!, icon: Icons.cloud_off), const SizedBox(height: 12)],
                for (final m in s.surveysDue) ...[
                  Banner2('${m.title.isEmpty ? 'The mission' : m.title} is done. Three quick questions?', icon: Icons.rate_review_outlined, color: Brand.teal, action: 'Answer', onAction: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => SurveyScreen(mission: m)))),
                  const SizedBox(height: 12),
                ],
                if (cfg?.banner != null) ...[Banner2(cfg!.banner!, color: Brand.teal, icon: Icons.campaign_outlined), const SizedBox(height: 12)],
                if (tasks.isEmpty)
                  const Banner2('No tests are open for you yet. Pull down to check again.', icon: Icons.hourglass_empty)
                else ...[
                  const Text('Which model do you test?', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Brand.muted)),
                  const SizedBox(height: 10),
                  Row(children: [
                    for (var i = 0; i < tasks.length; i++) ...[
                      if (i > 0) const SizedBox(width: 12),
                      Expanded(child: _Choice(task: tasks[i], on: tasks[i].id == t?.id, state: _ready(tasks[i]), progress: _progress(tasks[i]), onTap: () => _choose(tasks[i]))),
                    ],
                  ]),
                  const SizedBox(height: 18),
                  _Guide(task: t!),
                  const SizedBox(height: 16),
                  if (st == _Ready.none) const Banner2('No model is set up for this test yet. Ask your admin to put one on your cohort.', icon: Icons.hourglass_empty, color: Brand.muted),
                  if (st == _Ready.waiting || st == _Ready.downloading) Banner2(st == _Ready.downloading ? 'Getting the model onto your phone. This happens once.' : 'The model downloads next.', icon: Icons.download_outlined),
                  if (st == _Ready.failed) Banner2('The model did not download.', icon: Icons.error_outline, color: Brand.bad, action: 'Try again', onAction: s.refreshConfig),
                  if (_error != null) ...[const SizedBox(height: 12), Banner2(_error!, color: Brand.bad, icon: Icons.error_outline)],
                  const SizedBox(height: 16),
                  SizedBox(
                    height: s.glove ? 84 : 72,
                    child: FilledButton.icon(
                      onPressed: _busy || st != _Ready.ready ? null : () => _go(t, ImageSource.camera),
                      icon: _busy ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white)) : const Icon(Icons.photo_camera, size: 28),
                      label: Text(_busy ? 'Reading the photo' : 'Take photo', style: const TextStyle(fontSize: 18)),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Center(child: TextButton.icon(onPressed: _busy || st != _Ready.ready ? null : () => _go(t, ImageSource.gallery), icon: const Icon(Icons.photo_library_outlined), label: const Text('Choose from gallery'))),
                  const SizedBox(height: 14),
                  Center(child: Text(today == 0 ? 'The model runs on this phone.' : '$today ${today == 1 ? 'photo' : 'photos'} today${repo.pending > 0 ? ', ${repo.pending} waiting to send' : ''}', style: const TextStyle(fontSize: 13, color: Brand.muted))),
                ],
              ]),
            ),
          ),
        );
      },
    );
  }

  void _choose(TaskCfg t) {
    context.session.prefs.setString('last_task', t.id);
    setState(() => _error = null);
  }
}

class _Choice extends StatelessWidget {
  const _Choice({required this.task, required this.on, required this.state, required this.progress, required this.onTap});

  final TaskCfg task;
  final bool on;
  final _Ready state;
  final double progress;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (state) {
      _Ready.ready => ('Ready', Brand.good),
      _Ready.downloading => (progress > 0 ? 'Downloading ${(progress * 100).round()}%' : 'Downloading', Brand.warn),
      _Ready.failed => ('Download paused', Brand.bad),
      _Ready.waiting => ('Starting', Brand.warn),
      _Ready.none => ('No model yet', Brand.muted),
    };
    return Material(
      color: on ? Brand.deep : Colors.white,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), border: Border.all(color: on ? Brand.deep : Brand.line, width: 1.5)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(task.isText ? Icons.text_fields : Icons.pin_outlined, color: on ? Brand.mint : Brand.deep, size: 28),
            const SizedBox(height: 10),
            Text(task.isText ? 'Heat number' : 'Count', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: on ? Colors.white : Brand.ink)),
            const SizedBox(height: 6),
            Row(children: [
              Container(width: 8, height: 8, decoration: BoxDecoration(color: state == _Ready.ready ? Brand.mint : color, shape: BoxShape.circle)),
              const SizedBox(width: 6),
              Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: on ? const Color(0xDDFFFFFF) : Brand.muted))),
            ]),
          ]),
        ),
      ),
    );
  }
}

class _Guide extends StatelessWidget {
  const _Guide({required this.task});

  final TaskCfg task;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: Brand.mint.withValues(alpha: 0.35), borderRadius: BorderRadius.circular(16)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Icon(Icons.tips_and_updates_outlined, color: Brand.deep),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              task.guide.isEmpty ? (task.isText ? 'Get close so the number fills the frame.' : 'Shoot the whole load with the camera still.') : task.guide,
              style: const TextStyle(fontSize: 14.5, height: 1.4, color: Brand.deep),
            ),
          ),
        ]),
      );
}
