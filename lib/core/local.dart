import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../ml/prediction.dart';

/// What one model on the phone found in a photo.
class DeviceRun {
  const DeviceRun({required this.bundleId, required this.artefactId, required this.sha256, required this.test, required this.prediction, required this.latencyMs});

  final String bundleId, artefactId, sha256;
  final bool test;
  final Prediction prediction;
  final int latencyMs;

  factory DeviceRun.fromJson(Map<String, dynamic> j) => DeviceRun(
        bundleId: '${j['bundle_id']}',
        artefactId: '${j['artefact_id']}',
        sha256: '${j['artefact_sha256']}',
        test: j['test'] == true,
        prediction: Prediction.fromJson(Map<String, dynamic>.from(j['prediction'] as Map)),
        latencyMs: (j['latency_ms'] as num?)?.toInt() ?? 0,
      );

  Map<String, dynamic> toJson() => {
        'bundle_id': bundleId,
        'artefact_id': artefactId,
        'artefact_sha256': sha256,
        'test': test,
        'latency_ms': latencyMs,
        'prediction': prediction.toJson(),
      };

  /// What the server validates: the prediction without extras, small enough for the 64 KB cap.
  Map<String, dynamic> toServer() {
    var p = prediction.toJson();
    if (jsonEncode(p).length > 30000) p = {'type': p['type'], 'count': p['count'], if (prediction.isText) 'texts': p['texts']};
    return {'bundle_id': bundleId, 'artefact_id': artefactId, 'artefact_sha256': sha256, 'prediction': p};
  }
}

class LocalEvent {
  LocalEvent({required this.id, required this.seq, required this.type, required this.payload, required this.at, this.runId, this.sent = false});

  final String id;
  final int seq;
  final String type;
  final Map<String, dynamic> payload;
  final String at;
  final String? runId;
  bool sent;

  factory LocalEvent.fromJson(Map<String, dynamic> j) => LocalEvent(
        id: '${j['id']}',
        seq: (j['seq'] as num).toInt(),
        type: '${j['type']}',
        payload: Map<String, dynamic>.from(j['payload'] as Map? ?? const {}),
        at: '${j['at']}',
        runId: j['run_id'] as String?,
        sent: j['sent'] == true,
      );

  Map<String, dynamic> toJson() => {'id': id, 'seq': seq, 'type': type, 'payload': payload, 'at': at, 'run_id': runId, 'sent': sent};

  Map<String, dynamic> toServer(String submissionId) => {
        'event_id': id,
        'seq': seq,
        'type': type,
        'submission_id': submissionId,
        if (runId != null) 'run_id': runId,
        'client_at': at,
        'payload': payload,
      };
}

/// One submission on the phone: the photo, what the model said, the tester's answers and how far the upload got.
class LocalSub {
  LocalSub({
    required this.id,
    required this.task,
    required this.code,
    required this.deleteToken,
    required this.createdAt,
    required this.photoId,
    required this.width,
    required this.height,
    required this.bytes,
    required this.crc,
    required this.capturePath,
    required this.capturedAt,
    required this.blind,
    required this.review,
    required this.training,
    this.missionId,
    this.runs = const [],
    List<LocalEvent>? events,
    this.created = false,
    this.uploaded = false,
    this.completed = false,
    this.rejected,
    this.error,
    this.server,
    this.captureNote,
  }) : events = events ?? [];

  final String id, task, code, deleteToken, createdAt, photoId, crc, capturePath, capturedAt;
  final int width, height, bytes;
  final bool blind, review, training;
  final String? missionId;
  List<DeviceRun> runs;
  final List<LocalEvent> events;
  bool created, uploaded, completed;
  String? rejected;
  String? error;
  Map<String, dynamic>? server;
  String? captureNote;

  bool get sent => completed && events.every((e) => e.sent);

  /// The blind question is open until the tester answers or skips.
  bool get blindOpen => blind && !events.any((e) => e.type == 'blind_count');

  String? get verdict => events.lastWhere((e) => e.type == 'verdict', orElse: () => LocalEvent(id: '', seq: 0, type: '', payload: const {}, at: '')).payload['value'] as String?;

  /// The tester's latest verdict on one bundle. A verdict with no bundle counts for every run.
  String? verdictFor(String? bundleId) {
    final v = events.where((e) => e.type == 'verdict' && (bundleId == null || e.payload['bundle_id'] == null || e.payload['bundle_id'] == bundleId));
    return v.isEmpty ? null : v.last.payload['value'] as String?;
  }

  LocalEvent? get correction => events.where((e) => e.type == 'correction').lastOrNull;

  LocalEvent? get blindCount => events.where((e) => e.type == 'blind_count').lastOrNull;

  String get state {
    if (rejected != null) return 'rejected';
    if (sent) return 'received';
    if (error != null && !created) return 'paused';
    return 'queued';
  }

  factory LocalSub.fromJson(Map<String, dynamic> j) => LocalSub(
        id: '${j['id']}',
        task: '${j['task']}',
        code: '${j['code']}',
        deleteToken: '${j['delete_token']}',
        createdAt: '${j['created_at']}',
        photoId: '${j['photo_id']}',
        width: (j['width'] as num?)?.toInt() ?? 0,
        height: (j['height'] as num?)?.toInt() ?? 0,
        bytes: (j['bytes'] as num?)?.toInt() ?? 0,
        crc: '${j['crc']}',
        capturePath: '${j['capture_path']}',
        capturedAt: '${j['captured_at']}',
        blind: j['blind'] == true,
        review: j['review'] == true,
        training: j['training'] == true,
        missionId: j['mission_id'] as String?,
        runs: ((j['runs'] as List?) ?? const []).map((e) => DeviceRun.fromJson(Map<String, dynamic>.from(e as Map))).toList(),
        events: ((j['events'] as List?) ?? const []).map((e) => LocalEvent.fromJson(Map<String, dynamic>.from(e as Map))).toList(),
        created: j['created'] == true,
        uploaded: j['uploaded'] == true,
        completed: j['completed'] == true,
        rejected: j['rejected'] as String?,
        error: j['error'] as String?,
        server: j['server'] == null ? null : Map<String, dynamic>.from(j['server'] as Map),
        captureNote: j['capture_note'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'task': task,
        'code': code,
        'delete_token': deleteToken,
        'created_at': createdAt,
        'photo_id': photoId,
        'width': width,
        'height': height,
        'bytes': bytes,
        'crc': crc,
        'capture_path': capturePath,
        'captured_at': capturedAt,
        'blind': blind,
        'review': review,
        'training': training,
        'mission_id': missionId,
        'runs': runs.map((r) => r.toJson()).toList(),
        'events': events.map((e) => e.toJson()).toList(),
        'created': created,
        'uploaded': uploaded,
        'completed': completed,
        'rejected': rejected,
        'error': error,
        'server': server,
        'capture_note': captureNote,
      };
}

/// Files under the app's private folder: submissions, models and the cached config.
class LocalStore {
  LocalStore._(this.root);

  @visibleForTesting
  LocalStore.at(this.root);

  final Directory root;

  static Future<LocalStore> open() async {
    final d = await getApplicationSupportDirectory();
    final s = LocalStore._(d);
    for (final p in ['submissions', 'models']) {
      await Directory('${d.path}/$p').create(recursive: true);
    }
    return s;
  }

  Directory subDir(String id) => Directory('${root.path}/submissions/$id');
  File photoFile(String id) => File('${subDir(id).path}/photo.jpg');
  Directory modelDir(String artefactId) => Directory('${root.path}/models/$artefactId');
  File get configFile => File('${root.path}/config.json');

  final _saving = <String, Future<void>>{};
  final _removed = <String>{};

  /// Saves for one submission run one after another, because a sync and a new answer can overlap and share the temp file.
  Future<void> save(LocalSub s) {
    final prev = _saving[s.id] ?? Future<void>.value();
    final next = prev.catchError((_) {}).then((_) => _write(s));
    _saving[s.id] = next;
    return next.whenComplete(() {
      if (identical(_saving[s.id], next)) _saving.remove(s.id);
    });
  }

  Future<void> _write(LocalSub s) async {
    if (_removed.contains(s.id)) return;
    final dir = subDir(s.id);
    await dir.create(recursive: true);
    final tmp = File('${dir.path}/meta.json.tmp');
    await tmp.writeAsString(jsonEncode(s.toJson()), flush: true);
    try {
      await tmp.rename('${dir.path}/meta.json');
    } on FileSystemException {
      if (_removed.contains(s.id)) return;
      await dir.create(recursive: true);
      await File('${dir.path}/meta.json').writeAsString(jsonEncode(s.toJson()), flush: true);
    }
  }

  Future<List<LocalSub>> loadAll() async {
    final out = <LocalSub>[];
    final dir = Directory('${root.path}/submissions');
    if (!await dir.exists()) return out;
    await for (final e in dir.list()) {
      final f = File('${e.path}/meta.json');
      if (e is Directory && await f.exists()) {
        try {
          out.add(LocalSub.fromJson(jsonDecode(await f.readAsString()) as Map<String, dynamic>));
        } catch (_) {}
      }
    }
    out.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return out;
  }

  Future<void> remove(String id) async {
    _removed.add(id);
    await _saving[id]?.catchError((_) {});
    final d = subDir(id);
    if (await d.exists()) await d.delete(recursive: true);
  }

  Future<void> wipe() async {
    if (await root.exists()) {
      await for (final e in root.list()) {
        await e.delete(recursive: true);
      }
    }
    for (final p in ['submissions', 'models']) {
      await Directory('${root.path}/$p').create(recursive: true);
    }
  }
}
