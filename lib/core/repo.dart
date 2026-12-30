import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

import '../ml/decode.dart';
import '../ml/prediction.dart';
import '../ml/quality.dart';
import '../ml/raster.dart';
import 'api.dart';
import 'cfg.dart';
import 'crc32c.dart';
import 'local.dart';
import 'session.dart';

/// A photo that is taken and checked, before the tester keeps it.
class Shot {
  Shot({required this.file, required this.raster, required this.quality, required this.capturePath});

  final File file;
  final Raster raster;
  final Quality quality;
  final String capturePath;
}

/// The submissions on the phone and the work of sending them. A submission is saved to disk first, and every network step can run again.
class Repo extends ChangeNotifier {
  Repo(this.session) {
    _timer = Timer.periodic(const Duration(seconds: 45), (_) => sync());
  }

  final Session session;
  final _uuid = const Uuid();
  List<LocalSub> subs = [];
  bool syncing = false;
  Timer? _timer;
  Future<void>? _running;

  Api get _api => session.api;

  Future<void> load() async {
    subs = await session.local.loadAll();
    notifyListeners();
    unawaited(sync());
  }

  LocalSub? byId(String id) => subs.where((s) => s.id == id).firstOrNull;

  int get pending => subs.where((s) => !s.sent && s.rejected == null).length;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  // ----- capture

  Future<Shot> inspect(File file, TaskCfg task, {required String capturePath}) async {
    final bytes = await file.readAsBytes();
    final r = await decodeRaster(bytes);
    return Shot(file: file, raster: r, quality: measure(r, task.sharpnessScale), capturePath: capturePath);
  }

  /// Run every model this phone holds for the task on the photo. A model that cannot run is skipped, and the server result stands.
  Future<List<DeviceRun>> runModels(TaskCfg task, Raster r) async {
    final out = <DeviceRun>[];
    for (final m in session.modelsFor(task)) {
      final e = await session.models.engine(m);
      if (e == null) continue;
      final t0 = DateTime.now();
      try {
        final p = await e.run(r);
        out.add(DeviceRun(bundleId: m.bundleId, artefactId: m.artefactId, sha256: m.sha256, test: m.test, prediction: p, latencyMs: DateTime.now().difference(t0).inMilliseconds));
      } catch (err, st) {
        debugPrint('model ${m.key} failed: $err');
        unawaited(Sentry.captureException(err, stackTrace: st, hint: Hint.withMap({'model': m.key})));
      }
    }
    return out;
  }

  Future<LocalSub> keep(TaskCfg task, Shot shot, {String? missionId, required String code, required List<DeviceRun> runs, String? note}) async {
    final id = _uuid.v7();
    final bytes = await shot.file.readAsBytes();
    final sub = LocalSub(
      id: id,
      task: task.id,
      code: code,
      deleteToken: session.newDeleteToken(),
      createdAt: DateTime.now().toUtc().toIso8601String(),
      photoId: _uuid.v7(),
      width: shot.raster.width,
      height: shot.raster.height,
      bytes: bytes.length,
      crc: crc32cHex(bytes),
      capturePath: shot.capturePath,
      capturedAt: (await shot.file.lastModified()).toUtc().toIso8601String(),
      blind: false,
      review: session.reviewConsent && task.reviewCeiling,
      training: session.trainingConsent && task.trainingCeiling && session.reviewConsent,
      missionId: missionId,
      runs: runs,
      captureNote: note,
    );
    await session.local.subDir(id).create(recursive: true);
    await shot.file.copy(session.local.photoFile(id).path);
    await session.local.save(sub);
    subs.insert(0, sub);
    notifyListeners();
    unawaited(sync());
    return sub;
  }

  // ----- the tester's answers

  Future<void> addEvent(LocalSub s, String type, Map<String, dynamic> payload, {String? runId}) async {
    final seq = s.events.isEmpty ? 1 : s.events.map((e) => e.seq).reduce((a, b) => a > b ? a : b) + 1;
    s.events.add(LocalEvent(id: _uuid.v7(), seq: seq, type: type, payload: payload, at: DateTime.now().toUtc().toIso8601String(), runId: runId));
    await session.local.save(s);
    notifyListeners();
    unawaited(sync());
  }

  Future<void> verdict(LocalSub s, String value, {String? bundleId, Map<String, int>? stats}) => addEvent(s, 'verdict', {'value': value, 'bundle_id': ?bundleId, 'edit_stats': ?stats});

  /// Several verdicts in one batch (Compare). Each is its own event, so a partial send is safe and the retry finishes it.
  Future<void> verdicts(LocalSub s, Map<String, String> byBundle) async {
    var seq = s.events.isEmpty ? 0 : s.events.map((e) => e.seq).reduce((a, b) => a > b ? a : b);
    for (final e in byBundle.entries) {
      s.events.add(LocalEvent(id: _uuid.v7(), seq: ++seq, type: 'verdict', payload: {'value': e.value, 'bundle_id': e.key}, at: DateTime.now().toUtc().toIso8601String()));
    }
    await session.local.save(s);
    notifyListeners();
    unawaited(sync());
  }

  Future<void> correct(LocalSub s, {int? count, List<String>? texts, List<Box>? boxes, String? reason, String? note, Map<String, int>? stats}) => addEvent(s, 'correction', {
        if (texts != null) 'texts': texts else 'count': boxes?.length ?? count,
        if (boxes != null) 'boxes': [for (final b in boxes) b.toJson()],
        'reason': ?reason,
        'edit_stats': ?stats,
        if (note != null && note.isNotEmpty) 'note': note,
      });

  Future<void> note(LocalSub s, String text) => addEvent(s, 'note', {'text': text});

  Future<void> blind(LocalSub s, {int? count, String? from}) =>
      addEvent(s, 'blind_count', count == null ? {'skipped': true} : {'count': count, 'counted_from': ?from});

  Future<void> report(LocalSub s, String reason, String note) => addEvent(s, 'report', {'reason': reason, if (note.isNotEmpty) 'note': note});

  // ----- sending

  Future<void> sync() => _running ??= _sync().whenComplete(() => _running = null);

  Future<void> _sync() async {
    if (_api.tokens == null || session.phase == Phase.enrol) return;
    syncing = true;
    notifyListeners();
    try {
      for (final s in List<LocalSub>.from(subs.reversed)) {
        if (s.sent && s.server != null) continue;
        try {
          await _push(s);
          s.error = null;
        } on ApiError catch (e) {
          s.error = e.message;
          await session.local.save(s);
          if (e.offline || e.code == 'invalid_token') break;
        } catch (e) {
          s.error = '$e';
          await session.local.save(s);
        }
      }
    } finally {
      syncing = false;
      notifyListeners();
    }
  }

  Future<void> _push(LocalSub s) async {
    if (s.rejected != null) return;
    if (!s.completed) {
      final body = {
        'submission_id': s.id,
        'task': s.task,
        'photos': [
          {
            'photo_id': s.photoId,
            'crc32c': s.crc,
            'bytes': s.bytes,
            'capture_path': s.capturePath,
            'client_captured_at': s.capturedAt,
            'width': s.width,
            'height': s.height,
          }
        ],
        'code': s.code,
        'delete_token_sha256': sha256.convert(utf8.encode(s.deleteToken)).toString(),
        'client_sent_at': DateTime.now().toUtc().toIso8601String(),
        'review_consent': s.review,
        'training_consent': s.training,
        'blind': s.blind,
        if (s.missionId != null) 'mission_id': s.missionId,
        'app_version': session.appVersion,
        if (s.runs.isNotEmpty) 'device_result': s.runs.length == 1 ? s.runs.first.toServer() : s.runs.map((r) => r.toServer()).toList(),
      };
      Map<String, dynamic> reply;
      try {
        reply = await _api.createSubmission(body);
      } on ApiError catch (e) {
        if (e.code == 'invalid_device_result') {
          // The server does not accept the phone's result (a withdrawn model, say). The photo still goes and the server counts it.
          body.remove('device_result');
          s.runs = [];
          reply = await _api.createSubmission(body);
        } else {
          rethrow;
        }
      }
      s.created = true;
      final photo = ((reply['photos'] as List?) ?? const []).cast<Map>().firstWhere((p) => p['photo_id'] == s.photoId, orElse: () => {});
      if (photo['state'] == 'pending' && photo['upload_url'] != null) {
        final Uint8List bytes = await session.local.photoFile(s.id).readAsBytes();
        final r = await _api.upload('${photo['upload_url']}', bytes);
        if (r['state'] == 'rejected') {
          s.rejected = '${r['reject_reason'] ?? 'rejected'}';
          await session.local.save(s);
          notifyListeners();
          return;
        }
      } else if (photo['state'] == 'rejected') {
        s.rejected = '${photo['reject_reason'] ?? 'rejected'}';
        await session.local.save(s);
        notifyListeners();
        return;
      }
      s.uploaded = true;
      await _api.complete(s.id);
      s.completed = true;
      await session.local.save(s);
      notifyListeners();
    }
    final due = s.events.where((e) => !e.sent).toList()..sort((a, b) => a.seq.compareTo(b.seq));
    if (due.isNotEmpty) {
      final results = await _api.feedback([for (final e in due) e.toServer(s.id)]);
      for (var i = 0; i < due.length; i++) {
        final res = i < results.length ? '${results[i]['result']}' : '';
        // `blind_pending` means a later event beat the count to the server, so it stays and goes again.
        if (res == 'invalid_request' && due[i].type == 'correction' && due[i].payload.remove('boxes') != null) continue; // the server turned the boxes down, so the plain count goes instead
        if (res != 'blind_pending') due[i].sent = true;
      }
      await session.local.save(s);
      notifyListeners();
    }
    await refreshServer(s);
  }

  /// Pull what the server made of the photo: its own run and any late result.
  Future<void> refreshServer(LocalSub s) async {
    if (!s.created) return;
    try {
      s.server = await _api.submission(s.id);
      await session.local.save(s);
      notifyListeners();
    } on ApiError catch (e) {
      if (e.code == 'not_found') return;
      rethrow;
    }
  }

  /// The server count for the stable run, if the server has made one.
  int? serverCount(LocalSub s) {
    final runs = (s.server?['runs'] as List?) ?? const [];
    for (final r in runs.cast<Map>()) {
      if (r['executed_on'] == 'server' && r['channel'] == 'stable' && r['state'] == 'succeeded') return (r['prediction'] as Map?)?['count'] as int?;
    }
    return s.server?['count'] as int?;
  }

  // ----- deleting

  Future<void> remove(LocalSub s) async {
    if (s.created) {
      try {
        await _api.deleteSubmission(s.id, s.deleteToken);
      } on ApiError catch (e) {
        if (e.code != 'not_found') rethrow;
      }
    }
    await session.local.remove(s.id);
    subs.removeWhere((x) => x.id == s.id);
    notifyListeners();
  }

  Future<void> removeAll() async {
    for (final s in List<LocalSub>.from(subs)) {
      try {
        await remove(s);
      } catch (_) {}
    }
  }
}
