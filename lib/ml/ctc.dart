import 'dart:math' as math;
import 'dart:typed_data';

/// Per-step class probabilities of the reader: T steps of V classes, row by row.
class Scores {
  const Scores(this.data, this.steps, this.classes);

  final Float32List data;
  final int steps, classes;
}

/// Turn a reader output into probabilities. It accepts `[1, T, V]`, the PyTorch CTC layout `[T, 1, V]` and `[T, V]`,
/// and applies a softmax when the rows are not probabilities yet. This follows `ocr.read_scores` on the server.
Scores readScores(Float32List out, List<int> shape) {
  late int t, v;
  if (shape.length == 3) {
    v = shape[2];
    t = shape[0] == 1 ? shape[1] : shape[0];
  } else if (shape.length == 2) {
    t = shape[0];
    v = shape[1];
  } else {
    throw ArgumentError('unexpected reader output shape $shape');
  }
  final data = Float32List.fromList(out.sublist(0, t * v));
  var needSoftmax = false;
  for (var i = 0; i < t && !needSoftmax; i++) {
    var sum = 0.0;
    for (var c = 0; c < v; c++) {
      final x = data[i * v + c];
      if (x < 0) needSoftmax = true;
      sum += x;
    }
    if ((sum - 1.0).abs() > 1e-3) needSoftmax = true;
  }
  if (needSoftmax) {
    for (var i = 0; i < t; i++) {
      var mx = -double.infinity;
      for (var c = 0; c < v; c++) {
        mx = math.max(mx, data[i * v + c]);
      }
      var sum = 0.0;
      for (var c = 0; c < v; c++) {
        final e = math.exp(data[i * v + c] - mx);
        data[i * v + c] = e;
        sum += e;
      }
      for (var c = 0; c < v; c++) {
        data[i * v + c] /= sum;
      }
    }
  }
  return Scores(data, t, v);
}

/// Greedy CTC decode. Class 0 is the blank and `charset[i - 1]` is class i.
/// The score is the lowest one among the characters kept, because one doubtful digit makes the whole number doubtful.
({String text, double conf}) ctcGreedy(Scores s, String charset, {int blank = 0}) {
  final chars = StringBuffer();
  var minScore = double.infinity;
  var kept = 0;
  var prev = blank;
  for (var i = 0; i < s.steps; i++) {
    var best = 0;
    var top = -double.infinity;
    for (var c = 0; c < s.classes; c++) {
      final x = s.data[i * s.classes + c];
      if (x > top) {
        top = x;
        best = c;
      }
    }
    if (best != blank && best != prev && best > 0 && best <= charset.length) {
      chars.write(charset[best - 1]);
      minScore = math.min(minScore, top);
      kept++;
    }
    prev = best;
  }
  return (text: chars.toString(), conf: kept == 0 ? 0.0 : minScore);
}

/// Heat numbers have no spaces and no lower case. The server stores them this way.
String normaliseText(String s) => s.replaceAll(RegExp(r'\s+'), '').toUpperCase();
