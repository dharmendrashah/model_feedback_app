import 'dart:async';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

import '../ml/engine.dart';
import 'api.dart';
import 'cfg.dart';
import 'local.dart';

enum ModelState { missing, downloading, ready, failed }

/// The models on the phone. It downloads each device file named in the config, checks the hash, and keeps one loaded engine per file.
class ModelStore extends ChangeNotifier {
  ModelStore(this._api, this._local);

  final Api _api;
  final LocalStore _local;
  final Map<String, ModelState> _state = {};
  final Map<String, double> _progress = {};
  final Map<String, String> _error = {};
  final Map<String, Engine> _engines = {};
  final Map<String, Future<Engine>> _loading = {};

  ModelState stateOf(ModelRef m) => _state[m.key] ?? ModelState.missing;
  double progressOf(ModelRef m) => _progress[m.key] ?? 0;
  String? errorOf(ModelRef m) => _error[m.key];

  Directory _dir(ModelRef m) => _local.modelDir(m.artefactId);
  /// Mark the files that are on disk as ready, and remove the ones the config no longer names.
  Future<void> scan(List<ModelRef> wanted) async {
    final keep = {for (final m in wanted) m.artefactId};
    final root = Directory('${_local.root.path}/models');
    if (await root.exists()) {
      await for (final d in root.list()) {
        final id = d.uri.pathSegments.where((s) => s.isNotEmpty).last;
        if (d is Directory && !keep.contains(id)) {
          await d.delete(recursive: true);
          _engines.remove(id)?.close();
        }
      }
    }
    for (final m in wanted) {
      if (_state[m.key] == ModelState.downloading) continue;
      final ok = File('${_dir(m).path}/.ok');
      _state[m.key] = await ok.exists() && await ok.readAsString() == m.sha256 ? ModelState.ready : ModelState.missing;
    }
    notifyListeners();
  }

  /// Put a downloaded file in place: one `model.onnx`, or the `.onnx` files of a pack.
  static Future<void> extract(File raw, Directory dir, String format) async {
    if (format == 'onnx_pack') {
      final input = InputFileStream(raw.path);
      final zip = ZipDecoder().decodeStream(input);
      for (final f in zip) {
        if (!f.isFile || !f.name.endsWith('.onnx') || f.name.contains('/') || f.name.contains('..')) continue;
        final out = OutputFileStream('${dir.path}/${f.name}');
        f.writeContent(out);
        await out.close();
      }
      await input.close();
      await raw.delete();
    } else {
      await raw.rename('${dir.path}/model.onnx');
    }
  }

  Future<bool> download(ModelRef m) async {
    if (_state[m.key] == ModelState.downloading) return false;
    _state[m.key] = ModelState.downloading;
    _progress[m.key] = 0;
    _error.remove(m.key);
    notifyListeners();
    final dir = _dir(m);
    try {
      if (await dir.exists()) await dir.delete(recursive: true);
      await dir.create(recursive: true);
      final raw = File('${dir.path}/download.part');
      await _api.download('/v1/models/${m.artefactId}', raw, onProgress: (got, total) {
        _progress[m.key] = total > 0 ? got / total : 0;
        notifyListeners();
      });
      final digest = (await sha256.bind(raw.openRead()).first).toString();
      if (digest != m.sha256) throw StateError('The model file did not match its hash.');
      await extract(raw, dir, m.format);
      await File('${dir.path}/.ok').writeAsString(m.sha256);
      _state[m.key] = ModelState.ready;
      notifyListeners();
      return true;
    } on ApiError catch (e) {
      _fail(m, e.offline ? 'Model download paused.' : e.message);
    } catch (e) {
      _fail(m, 'Model download failed. $e');
    }
    return false;
  }

  void _fail(ModelRef m, String why) {
    _state[m.key] = ModelState.failed;
    _error[m.key] = why;
    notifyListeners();
  }

  Future<void> remove(ModelRef m) async {
    await _engines.remove(m.key)?.close();
    final d = _dir(m);
    if (await d.exists()) await d.delete(recursive: true);
    _state[m.key] = ModelState.missing;
    notifyListeners();
  }

  bool _preparing = false;

  /// Download every model that is not on the phone, one at a time, then load each so the first photo runs at once.
  Future<void> prepare(List<ModelRef> wanted) async {
    if (_preparing) return;
    _preparing = true;
    try {
      for (final m in wanted) {
        if (stateOf(m) == ModelState.missing || stateOf(m) == ModelState.failed) await download(m);
        if (stateOf(m) == ModelState.ready) await engine(m);
      }
    } finally {
      _preparing = false;
    }
  }

  /// The loaded engine, or null when the file is missing or the runtime cannot open it.
  Future<Engine?> engine(ModelRef m) async {
    if (stateOf(m) != ModelState.ready) return null;
    final have = _engines[m.key];
    if (have != null) return have;
    try {
      return await (_loading[m.key] ??= _load(m));
    } catch (e, st) {
      debugPrint('model ${m.key} did not load: $e');
      unawaited(Sentry.captureException(e, stackTrace: st, hint: Hint.withMap({'model': m.key})));
      _loading.remove(m.key);
      _fail(m, 'The model could not start on this phone.');
      return null;
    }
  }

  Future<Engine> _load(ModelRef m) async {
    final e = await Engine.load(await Engine.unpack(_dir(m)), m.manifest);
    _engines[m.key] = e;
    _loading.remove(m.key);
    return e;
  }
}
