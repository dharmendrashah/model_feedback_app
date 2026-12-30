import 'dart:io';

import 'package:crypto/crypto.dart';

import '../ml/decode.dart';
import '../ml/engine.dart';
import '../ml/manifest.dart';
import 'model_store.dart';
import 'session.dart';

/// What one bench run did, for the screen.
class BenchOutcome {
  const BenchOutcome({required this.items, required this.failed, required this.p50, required this.p95});

  final int items, failed, p50, p95;
}

/// The device bench (plan D18). A staff phone takes the file under test and the golden and held-out photos from the server,
/// runs the file on every photo and posts what it found with the time each run took. The server turns that into the G7 result.
class BenchRunner {
  BenchRunner(this.session);

  final Session session;

  Future<BenchOutcome> run(String token, {required void Function(String step, double done) onStep}) async {
    final api = session.api;
    onStep('Opening the bench', 0);
    final mf = await api.benchManifest(token);
    final art = Map<String, dynamic>.from(mf['artefact'] as Map);
    final items = (mf['items'] as List).cast<Map>();
    final dir = Directory('${session.local.root.path}/bench/${art['id']}');
    if (await dir.exists()) await dir.delete(recursive: true);
    await dir.create(recursive: true);
    Engine? engine;
    try {
      onStep('Downloading the model', 0);
      final raw = File('${dir.path}/download.part');
      await api.download('/v1/bench/$token/artefact', raw, onProgress: (got, total) => onStep('Downloading the model', total > 0 ? got / total : 0));
      final digest = (await sha256.bind(raw.openRead()).first).toString();
      if (digest != art['sha256']) throw StateError('The model file did not match its hash.');
      await ModelStore.extract(raw, dir, '${art['format']}');
      engine = await Engine.load(await Engine.unpack(dir), ModelManifest.fromJson(Map<String, dynamic>.from(mf['manifest'] as Map)));
      final isText = mf['task'] == 'ocr_heat_number' || engine.isText;
      final results = <Map<String, dynamic>>[];
      final ms = <int>[];
      var failed = 0;
      for (var i = 0; i < items.length; i++) {
        onStep('Running the model', i / items.length);
        try {
          final bytes = await api.getBytes('${items[i]['photo_url']}');
          final raster = await decodeRaster(bytes);
          final t0 = DateTime.now();
          final p = await engine.run(raster);
          final took = DateTime.now().difference(t0).inMilliseconds;
          ms.add(took);
          results.add({'item': items[i]['item'], 'prediction': isText ? {'texts': p.texts} : {'count': p.count}, 'latency_ms': took});
        } catch (_) {
          failed++;
        }
      }
      onStep('Sending the results', 0.99);
      for (var i = 0; i < results.length; i += 200) {
        await api.benchResults(token, {
          'device_model': session.deviceModel,
          'os_version': session.osVersion,
          'runtime': 'onnxruntime',
          'results': results.sublist(i, i + 200 > results.length ? results.length : i + 200),
        });
      }
      ms.sort();
      int at(double q) => ms.isEmpty ? 0 : ms[(ms.length * q).floor().clamp(0, ms.length - 1)];
      return BenchOutcome(items: results.length, failed: failed, p50: at(0.5), p95: at(0.95));
    } finally {
      await engine?.close();
      if (await dir.exists()) await dir.delete(recursive: true);
    }
  }
}
