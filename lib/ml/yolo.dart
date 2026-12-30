import 'dart:math' as math;
import 'dart:typed_data';

import 'manifest.dart';
import 'prediction.dart';
import 'raster.dart';

/// Turn a YOLO output tensor into boxes, with the same rules as the server (`inference.run_onnx`).
///
/// Two layouts are handled: the classic `[1, 4 + classes, N]` with a per-class NMS here, and the
/// NMS-free `[1, N, 6]` of YOLO26 (x1 y1 x2 y2 score class).
List<Box> decodeYolo(Float32List out, List<int> shape, Letterboxed g, ModelManifest m, int srcW, int srcH) {
  final dims = shape.length == 3 ? shape.sublist(1) : shape;
  if (dims.length != 2) throw ArgumentError('unexpected YOLO output shape $shape');
  final end2end = dims[1] == 6 && dims[0] > 6;

  late final int n;
  late final List<double> cx, cy, bw, bh, scores;
  late final List<int> cls;
  if (end2end) {
    n = dims[0];
    cx = List.filled(n, 0.0);
    cy = List.filled(n, 0.0);
    bw = List.filled(n, 0.0);
    bh = List.filled(n, 0.0);
    scores = List.filled(n, 0.0);
    cls = List.filled(n, 0);
    for (var i = 0; i < n; i++) {
      final o = i * 6;
      final x1 = out[o], y1 = out[o + 1], x2 = out[o + 2], y2 = out[o + 3];
      cx[i] = (x1 + x2) / 2;
      cy[i] = (y1 + y2) / 2;
      bw[i] = x2 - x1;
      bh[i] = y2 - y1;
      scores[i] = out[o + 4];
      cls[i] = out[o + 5].toInt();
    }
  } else {
    final channels = dims[0];
    n = dims[1];
    cx = List.generate(n, (i) => out[i].toDouble());
    cy = List.generate(n, (i) => out[n + i].toDouble());
    bw = List.generate(n, (i) => out[2 * n + i].toDouble());
    bh = List.generate(n, (i) => out[3 * n + i].toDouble());
    scores = List.filled(n, 0.0);
    cls = List.filled(n, 0);
    for (var i = 0; i < n; i++) {
      var best = -double.infinity;
      var bc = 0;
      for (var c = 4; c < channels; c++) {
        final v = out[c * n + i];
        if (v > best) {
          best = v.toDouble();
          bc = c - 4;
        }
      }
      scores[i] = best;
      cls[i] = bc;
    }
  }

  var idx = [for (var i = 0; i < n; i++) if (scores[i] >= m.conf) i];
  if (idx.length > 3000) {
    idx.sort((a, b) => scores[b].compareTo(scores[a]));
    idx = idx.sublist(0, 3000);
  }
  if (idx.isEmpty) return const [];

  final x0 = <double>[], y0 = <double>[], x1 = <double>[], y1 = <double>[];
  for (final i in idx) {
    final off = end2end ? 0.0 : cls[i] * (m.imgsz * 2).toDouble();
    x0.add(cx[i] - bw[i] / 2 + off);
    y0.add(cy[i] - bh[i] / 2 + off);
    x1.add(cx[i] + bw[i] / 2 + off);
    y1.add(cy[i] + bh[i] / 2 + off);
  }
  final keep = end2end ? List.generate(idx.length, (k) => k) : _nms(x0, y0, x1, y1, [for (final i in idx) scores[i]], m.iou);

  final boxes = <Box>[];
  for (final k in keep) {
    final i = idx[k];
    final off = end2end ? 0.0 : cls[i] * (m.imgsz * 2).toDouble();
    final bx0 = ((x0[k] - off - g.padX) / g.ratio / srcW).clamp(0.0, 1.0);
    final by0 = ((y0[k] - off - g.padY) / g.ratio / srcH).clamp(0.0, 1.0);
    final bx1 = ((x1[k] - off - g.padX) / g.ratio / srcW).clamp(0.0, 1.0);
    final by1 = ((y1[k] - off - g.padY) / g.ratio / srcH).clamp(0.0, 1.0);
    if (bx1 <= bx0 || by1 <= by0) continue;
    final c = cls[i];
    boxes.add(Box(cls: c >= 0 && c < m.classes.length ? m.classes[c] : '$c', conf: scores[i], x: bx0, y: by0, w: bx1 - bx0, h: by1 - by0));
  }
  return boxes;
}

List<int> _nms(List<double> x0, List<double> y0, List<double> x1, List<double> y1, List<double> s, double iou) {
  final n = s.length;
  final order = List<int>.generate(n, (i) => i)..sort((a, b) => s[b].compareTo(s[a]));
  final area = List.generate(n, (i) => (x1[i] - x0[i]) * (y1[i] - y0[i]));
  final removed = List<bool>.filled(n, false);
  final keep = <int>[];
  for (var a = 0; a < n; a++) {
    final i = order[a];
    if (removed[i]) continue;
    keep.add(i);
    for (var b = a + 1; b < n; b++) {
      final j = order[b];
      if (removed[j]) continue;
      final iw = math.max(0.0, math.min(x1[i], x1[j]) - math.max(x0[i], x0[j]));
      final ih = math.max(0.0, math.min(y1[i], y1[j]) - math.max(y0[i], y0[j]));
      final inter = iw * ih;
      final ovr = inter / (area[i] + area[j] - inter + 1e-9);
      if (ovr > iou) removed[j] = true;
    }
  }
  return keep;
}
