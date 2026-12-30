import '../ml/prediction.dart';

/// The numbers that decide when a count is doubtful. The server signs them and sends them in the config (AI-SOW-03).
class FlagCfg {
  const FlagCfg({this.boxConf = 0.5, this.minConfidence = 0.9, this.mixedShare = 0.15});

  final double boxConf, minConfidence, mixedShare;

  factory FlagCfg.fromJson(Map<String, dynamic> j) => FlagCfg(
        boxConf: (j['box_conf'] as num?)?.toDouble() ?? 0.5,
        minConfidence: (j['min_confidence'] as num?)?.toDouble() ?? 0.9,
        mixedShare: (j['mixed_share'] as num?)?.toDouble() ?? 0.15,
      );
}

class LoadFlag {
  const LoadFlag({required this.confidence, required this.reasons});

  final double confidence;
  final List<String> reasons;

  bool get flagged => reasons.isNotEmpty;

  String get words {
    final out = <String>[
      if (reasons.contains('empty')) 'it found no pieces',
      if (reasons.contains('weak')) 'some pieces are faint',
      if (reasons.contains('mixed')) 'more than one material shows',
    ];
    return out.join(' and ');
  }
}

/// The same rule as `acceptance.assess` on the server. The phone keeps no near misses, so it judges the kept boxes alone.
LoadFlag assessLoad(List<Box> kept, FlagCfg c) {
  final solid = kept.where((b) => b.conf >= c.boxConf).length;
  final confidence = kept.isEmpty ? 0.0 : solid / kept.length;
  final by = <String, int>{};
  for (final b in kept) {
    by[b.cls] = (by[b.cls] ?? 0) + 1;
  }
  final top = by.values.fold<int>(0, (a, b) => a > b ? a : b);
  final mixed = by.isNotEmpty && (kept.length - top) / kept.length > c.mixedShare;
  return LoadFlag(confidence: confidence, reasons: [
    if (kept.isEmpty) 'empty',
    if (kept.isNotEmpty && confidence < c.minConfidence) 'weak',
    if (mixed) 'mixed',
  ]);
}
