/// What a model finds in one photo. The shape matches the `prediction` JSON of the server (plan D13),
/// so a phone result and a server result read the same way.
class Box {
  const Box({required this.cls, required this.conf, required this.x, required this.y, required this.w, required this.h, this.text = ''});

  final String cls;
  final double conf;

  /// What a heat number box says. A count box leaves it empty.
  final String text;

  /// Left, top, width and height as fractions of the photo (0 to 1).
  final double x, y, w, h;

  double get right => x + w;
  double get bottom => y + h;

  factory Box.fromJson(Map<String, dynamic> j) => Box(
        cls: '${j['cls'] ?? ''}',
        conf: (j['conf'] as num?)?.toDouble() ?? 1.0,
        x: (j['x'] as num).toDouble(),
        y: (j['y'] as num).toDouble(),
        w: (j['w'] as num).toDouble(),
        h: (j['h'] as num).toDouble(),
        text: '${j['text'] ?? ''}',
      );

  Map<String, dynamic> toJson() => {'cls': cls, 'conf': _r4(conf), 'x': _r5(x), 'y': _r5(y), 'w': _r5(w), 'h': _r5(h), if (text.isNotEmpty) 'text': text};

  Box copyWith({String? cls, double? x, double? y, double? w, double? h, String? text}) =>
      Box(cls: cls ?? this.cls, conf: conf, x: x ?? this.x, y: y ?? this.y, w: w ?? this.w, h: h ?? this.h, text: text ?? this.text);
}

/// One heat number the reader looked at: the text, its score, and whether the model stands behind it.
class Read {
  const Read({required this.text, required this.conf, required this.accepted, required this.box});

  final String text;
  final double conf;
  final bool accepted;
  final Box box;

  factory Read.fromJson(Map<String, dynamic> j) => Read(
        text: '${j['text'] ?? ''}',
        conf: (j['conf'] as num?)?.toDouble() ?? 0.0,
        accepted: j['accepted'] == true,
        box: Box.fromJson(j),
      );

  Map<String, dynamic> toJson() => {
        'cls': box.cls,
        'text': text,
        'conf': _r4(conf),
        'det_conf': _r4(box.conf),
        'accepted': accepted,
        'x': _r5(box.x),
        'y': _r5(box.y),
        'w': _r5(box.w),
        'h': _r5(box.h),
      };
}

class Prediction {
  const Prediction({required this.type, required this.count, this.boxes = const [], this.texts = const [], this.reads = const []});

  /// `count_boxes` or `text_reads`.
  final String type;
  final int count;
  final List<Box> boxes;
  final List<String> texts;
  final List<Read> reads;

  bool get isText => type == 'text_reads';

  static const emptyCount = Prediction(type: 'count_boxes', count: 0);
  static const emptyText = Prediction(type: 'text_reads', count: 0);

  factory Prediction.fromJson(Map<String, dynamic> j) {
    final type = '${j['type'] ?? (j['texts'] != null ? 'text_reads' : 'count_boxes')}';
    final boxes = ((j['boxes'] as List?) ?? const []).map((e) => Box.fromJson(Map<String, dynamic>.from(e as Map))).toList();
    final reads = ((j['reads'] as List?) ?? const []).map((e) => Read.fromJson(Map<String, dynamic>.from(e as Map))).toList();
    final texts = ((j['texts'] as List?) ?? const []).map((e) => '$e').toList();
    return Prediction(type: type, count: (j['count'] as num?)?.toInt() ?? (texts.isNotEmpty ? texts.length : boxes.length), boxes: boxes, texts: texts, reads: reads);
  }

  Map<String, dynamic> toJson() => {
        'type': type,
        'count': count,
        'boxes': boxes.map((b) => b.toJson()).toList(),
        if (isText) 'texts': texts,
        if (isText) 'reads': reads.map((r) => r.toJson()).toList(),
      };
}

double _r4(double v) => (v * 10000).roundToDouble() / 10000;
double _r5(double v) => (v * 100000).roundToDouble() / 100000;
