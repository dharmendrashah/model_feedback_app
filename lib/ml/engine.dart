import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_onnxruntime/flutter_onnxruntime.dart';

import 'ctc.dart';
import 'manifest.dart';
import 'prediction.dart';
import 'raster.dart';
import 'yolo.dart';

/// Run an ONNX session on one planar float tensor and return the first output with its shape.
Future<(Float32List, List<int>)> _run(OrtSession s, Float32List chw, List<int> shape) async {
  final input = await OrtValue.fromList(chw, shape);
  final outs = await s.run({s.inputNames.first: input});
  try {
    final first = outs[s.outputNames.first]!;
    final flat = await first.asFlattenedList();
    final data = Float32List(flat.length);
    for (var i = 0; i < flat.length; i++) {
      data[i] = (flat[i] as num).toDouble();
    }
    return (data, List<int>.from(first.shape));
  } finally {
    await input.dispose();
    for (final o in outs.values) {
      await o.dispose();
    }
  }
}

/// The model on the phone. Count tasks load one detector. Heat number tasks load a reader and, when there is one, a detector.
class Engine {
  Engine._(this.manifest, this._detector, this._reader);

  final ModelManifest manifest;
  final OrtSession? _detector;
  final OrtSession? _reader;

  bool get isText => _reader != null;

  /// [files] maps `model.onnx`, or `reader.onnx` and `detector.onnx`, to paths.
  static Future<Engine> load(Map<String, String> files, ModelManifest m) async {
    final ort = OnnxRuntime();
    final opts = OrtSessionOptions(intraOpNumThreads: 2);
    Future<OrtSession?> open(String? path) async => path == null ? null : ort.createSession(path, options: opts);
    final reader = await open(files['reader.onnx']);
    final detector = await open(files['detector.onnx'] ?? files['model.onnx']);
    if (reader == null && detector == null) throw StateError('the model has no files');
    return Engine._(m, detector, reader);
  }

  /// The pieces a count detector finds in a photo.
  Future<List<Box>> detect(Raster img) => _detect(img);

  /// What the reader says one crop shows, and how sure it is. The crop is the whole raster.
  Future<({String text, double conf})> readCrop(Raster crop) async {
    final m = manifest;
    final chw = readerInput(crop, 0, 0, crop.width, crop.height, m.readerH, m.readerW);
    final (data, shape) = await _run(_reader!, chw, [1, 3, m.readerH, m.readerW]);
    return ctcGreedy(readScores(data, shape), m.charset);
  }

  Future<Prediction> run(Raster img) async => isText ? _runText(img) : _runCount(img);

  Future<List<Box>> _detect(Raster img) async {
    final g = letterbox(img, manifest.imgsz);
    final (data, shape) = await _run(_detector!, g.chw, [1, 3, manifest.imgsz, manifest.imgsz]);
    return decodeYolo(data, shape, g, manifest, img.width, img.height);
  }

  Future<Prediction> _runCount(Raster img) async {
    final boxes = await _detect(img);
    return Prediction(type: 'count_boxes', count: boxes.length, boxes: boxes);
  }

  Future<Prediction> _runText(Raster img) async {
    final m = manifest;
    final marks = _detector != null ? await _detect(img) : const [Box(cls: 'heat_number', conf: 1.0, x: 0, y: 0, w: 1, h: 1)];
    final reads = <Read>[];
    for (final b in marks) {
      final px = b.w * m.cropPad, py = b.h * m.cropPad;
      final x0 = (b.x - px).clamp(0.0, 1.0), y0 = (b.y - py).clamp(0.0, 1.0);
      final x1 = (b.x + b.w + px).clamp(0.0, 1.0), y1 = (b.y + b.h + py).clamp(0.0, 1.0);
      final cx0 = (x0 * img.width).truncate(), cy0 = (y0 * img.height).truncate();
      final cx1 = (x1 * img.width).truncate(), cy1 = (y1 * img.height).truncate();
      final cw = (cx1 > cx0 ? cx1 : cx0 + 1) - cx0, ch = (cy1 > cy0 ? cy1 : cy0 + 1) - cy0;
      final chw = readerInput(img, cx0, cy0, cw, ch, m.readerH, m.readerW);
      final (data, shape) = await _run(_reader!, chw, [1, 3, m.readerH, m.readerW]);
      final r = ctcGreedy(readScores(data, shape), m.charset);
      reads.add(Read(text: r.text, conf: r.conf, accepted: r.text.isNotEmpty && r.conf >= m.acceptConf, box: b));
    }
    final accepted = reads.where((r) => r.accepted).toList();
    return Prediction(
      type: 'text_reads',
      count: accepted.length,
      boxes: [for (final r in accepted) r.box],
      texts: [for (final r in accepted) r.text],
      reads: reads,
    );
  }

  Future<void> close() async {
    await _detector?.close();
    await _reader?.close();
  }

  static Future<Map<String, String>> unpack(Directory dir) async {
    final out = <String, String>{};
    await for (final f in dir.list()) {
      if (f is File && f.path.endsWith('.onnx')) out[f.uri.pathSegments.last] = f.path;
    }
    return out;
  }
}
