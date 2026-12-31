import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

import '../app.dart';
import '../core/cfg.dart';
import '../core/local.dart';
import '../ml/heat.dart';
import 'heat_progress.dart';
import 'review.dart';

/// How a photo ended: the tester answered and wants the next one, left, or asked to retake it.
enum FlowEnd { next, stop, retake }

/// One photo from a file to the answer: check the quality, run the models, keep it, and open the review.
/// The camera screen, the gallery and the phone's camera app all use it, so a photo takes the same path from any source.
Future<FlowEnd> answerPhoto(
  BuildContext context,
  TaskCfg t,
  File file, {
  required String capturePath,
  required bool loop,
  void Function(bool busy)? onBusy,
  void Function(String? message)? onError,
}) async {
  final repo = context.repo, s = context.session;
  final nav = Navigator.of(context);
  onBusy?.call(true);
  onError?.call(null);
  try {
    final shot = await repo.inspect(file, t, capturePath: capturePath);
    final problem = shot.quality.problem(t.minSharpness, t.minBrightness);
    if (problem != null) {
      onBusy?.call(false);
      if (!context.mounted) return FlowEnd.stop;
      final again = await _askRetake(context, problem);
      if (!context.mounted || again == null) return FlowEnd.stop;
      if (again) return FlowEnd.retake;
      onBusy?.call(true);
    }
    if (t.isText && repo.countModel() == null) {
      onError?.call('Heat numbers need the Count model on this phone. Open Download models in the settings drawer.');
      return FlowEnd.stop;
    }
    HeatProgress? progress;
    Route<void>? shown;
    if (t.isText) {
      progress = HeatProgress(width: shot.raster.width, height: shot.raster.height);
      shown = MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => HeatProgressScreen(file: file, progress: progress!));
      unawaited(nav.push(shown));
    }
    final List<DeviceRun> runs;
    try {
      runs = await repo.runModels(t, shot.raster, progress: progress);
      if (shown != null) await Future<void>.delayed(const Duration(milliseconds: 700));
    } finally {
      if (shown != null && shown.isActive) nav.removeRoute(shown);
    }
    if (runs.isEmpty) {
      onError?.call('The model could not read this photo. Take it again.');
      return FlowEnd.stop;
    }
    final sub = await repo.keep(t, shot, code: s.newCode(), runs: runs, note: problem);
    if (!context.mounted) return FlowEnd.stop;
    onBusy?.call(false);
    final r = await nav.push<String>(MaterialPageRoute<String>(builder: (_) => ReviewScreen(id: sub.id, loop: loop)));
    return r == 'next' ? FlowEnd.next : FlowEnd.stop;
  } catch (e, st) {
    unawaited(Sentry.captureException(e, stackTrace: st));
    onError?.call('This photo could not be read. Try another one.');
    return FlowEnd.stop;
  } finally {
    onBusy?.call(false);
  }
}

/// True to retake, false to use the photo anyway, null to leave.
Future<bool?> _askRetake(BuildContext context, String problem) => showDialog<bool>(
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
