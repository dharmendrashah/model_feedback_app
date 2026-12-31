import 'package:flutter/foundation.dart';

import 'engine.dart';
import 'prediction.dart';
import 'raster.dart';

enum HeatStage { finding, reading, grouping, done }

/// What the heat number flow is doing, for the screen that shows it. The flow updates it and the screen listens.
class HeatProgress extends ChangeNotifier {
  HeatProgress({required this.width, required this.height});

  final int width, height;
  HeatStage stage = HeatStage.finding;

  /// Every piece the Count model found, in reading order.
  List<Box> pieces = const [];

  /// One entry per piece that is done: its read, or null when nothing readable came out.
  final Map<int, Read> reads = {};
  int current = -1;

  /// Quarter turns the flow tries on the current piece (0 is as the photo shows it).
  int turns = 0;

  int get done => reads.length;
  int get total => pieces.length;

  /// The accepted numbers with how many pieces say each, the most common first.
  List<MapEntry<String, int>> get numbers => groupNumbers(reads.values);

  void update(void Function() change) {
    change();
    notifyListeners();
  }
}

/// Group the accepted reads by text. A number that most pieces agree on comes first.
List<MapEntry<String, int>> groupNumbers(Iterable<Read> reads) {
  final by = <String, int>{};
  for (final r in reads) {
    if (r.accepted) by[r.text] = (by[r.text] ?? 0) + 1;
  }
  return by.entries.toList()
    ..sort((a, b) {
      final c = b.value.compareTo(a.value);
      return c != 0 ? c : a.key.compareTo(b.key);
    });
}

/// The turns to try on a crop: as it is, then a quarter either way, then upside down.
const readingTurns = [0, 1, 3, 2];

/// The heat number flow: the Count model finds each piece, each piece is cropped, the reader reads the crop
/// the way up that gives the most sure read, and the reads group into the numbers of the load.
Future<Prediction> readHeatNumbers(Engine counter, Engine reader, Raster img, {HeatProgress? progress}) async {
  final m = reader.manifest;
  final found = await counter.detect(img);
  final pieces = [...found]..sort((a, b) {
      final rows = ((a.y + a.h / 2) * 12).floor().compareTo(((b.y + b.h / 2) * 12).floor());
      return rows != 0 ? rows : a.x.compareTo(b.x);
    });
  progress?.update(() {
    progress.pieces = pieces;
    progress.stage = HeatStage.reading;
  });

  final reads = <Read>[];
  for (var i = 0; i < pieces.length; i++) {
    final b = pieces[i];
    progress?.update(() {
      progress.current = i;
      progress.turns = 0;
    });
    final px = b.w * m.cropPad, py = b.h * m.cropPad;
    final x0 = ((b.x - px).clamp(0.0, 1.0) * img.width).truncate(), y0 = ((b.y - py).clamp(0.0, 1.0) * img.height).truncate();
    final x1 = ((b.x + b.w + px).clamp(0.0, 1.0) * img.width).truncate(), y1 = ((b.y + b.h + py).clamp(0.0, 1.0) * img.height).truncate();
    final cw = x1 - x0, ch = y1 - y0;
    var best = (text: '', conf: 0.0);
    if (cw >= 4 && ch >= 4) {
      final crop = cropRaster(img, x0, y0, cw, ch);
      for (final t in readingTurns) {
        progress?.update(() => progress.turns = t);
        final r = await reader.readCrop(rotateRaster(crop, t));
        if (r.text.isNotEmpty && r.conf > best.conf) best = r;
        if (best.text.isNotEmpty && best.conf >= m.acceptConf) break;
      }
    }
    final read = Read(text: best.text, conf: best.conf, accepted: best.text.isNotEmpty && best.conf >= m.acceptConf, box: Box(cls: 'heat_number', conf: b.conf, x: b.x, y: b.y, w: b.w, h: b.h));
    reads.add(read);
    progress?.update(() => progress.reads[i] = read);
  }

  progress?.update(() => progress.stage = HeatStage.grouping);
  final accepted = reads.where((r) => r.accepted).toList();
  final prediction = Prediction(
    type: 'text_reads',
    count: accepted.length,
    boxes: [for (final r in accepted) r.box],
    texts: [for (final e in groupNumbers(reads)) e.key],
    reads: reads,
  );
  progress?.update(() {
    progress.current = -1;
    progress.stage = HeatStage.done;
  });
  return prediction;
}
