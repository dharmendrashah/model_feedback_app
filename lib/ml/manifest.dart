/// The model settings that the server sends with a bundle (config `device.manifest`).
/// The Dart code reads these and nothing else, so a new model needs no app release (plan D18).
class ModelManifest {
  const ModelManifest({
    this.task = '',
    this.imgsz = 640,
    this.conf = 0.25,
    this.iou = 0.7,
    this.classes = const [],
    this.charset = '0123456789',
    this.readerH = 48,
    this.readerW = 320,
    this.acceptConf = 0.9,
    this.cropPad = 0.05,
  });

  final String task;
  final int imgsz;
  final double conf, iou, acceptConf, cropPad;
  final List<String> classes;
  final String charset;
  final int readerH, readerW;

  factory ModelManifest.fromJson(Map<String, dynamic>? j) {
    j ??= const {};
    num n(String k, num d) => (j![k] as num?) ?? d;
    return ModelManifest(
      task: '${j['task'] ?? ''}',
      imgsz: n('imgsz', 640).toInt(),
      conf: n('conf', 0.25).toDouble(),
      iou: n('iou', 0.7).toDouble(),
      classes: ((j['classes'] as List?) ?? const []).map((e) => '$e').toList(),
      charset: '${j['charset'] ?? '0123456789'}',
      readerH: n('reader_h', 48).toInt(),
      readerW: n('reader_w', 320).toInt(),
      acceptConf: n('accept_conf', 0.9).toDouble(),
      cropPad: n('crop_pad', 0.05).toDouble(),
    );
  }
}
