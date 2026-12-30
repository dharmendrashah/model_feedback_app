import '../ml/prediction.dart';
import 'local.dart';

/// One finished run of a model on a photo, on this phone or on the server.
class RunView {
  const RunView({required this.bundleId, required this.onDevice, required this.test, required this.prediction, this.latencyMs});

  final String bundleId;
  final bool onDevice, test;
  final Prediction prediction;
  final int? latencyMs;

  String get where => onDevice ? 'On this phone' : 'On the server';
  String get model => test ? 'Test model' : 'Stable model';

  /// Two runs have the same result when the counts match and, for a heat number, the texts match too (plan D6).
  String get key => prediction.isText ? 'text:${(prediction.texts.toList()..sort()).join('|')}' : 'count:${prediction.count}';
}

/// Runs that finished with a result: the phone's own, then the server's. A run that failed or is still waiting has no tab and takes no verdict.
List<RunView> finishedRuns(LocalSub s) {
  final out = <RunView>[
    for (final r in s.runs) RunView(bundleId: r.bundleId, onDevice: true, test: r.test, prediction: r.prediction, latencyMs: r.latencyMs),
  ];
  for (final r in ((s.server?['runs'] as List?) ?? const []).cast<Map>()) {
    if (r['executed_on'] != 'server' || r['state'] != 'succeeded' || r['prediction'] is! Map) continue;
    final ch = '${r['channel']}';
    if (ch != 'stable' && ch != 'test') continue;
    out.add(RunView(
      bundleId: '${r['bundle_id'] ?? ''}',
      onDevice: false,
      test: ch == 'test',
      prediction: Prediction.fromJson(Map<String, dynamic>.from(r['prediction'] as Map)),
      latencyMs: (r['latency_ms'] as num?)?.toInt(),
    ));
  }
  return out;
}

/// The runs grouped by result. Each group is one tab.
List<List<RunView>> groupRuns(List<RunView> runs) {
  final by = <String, List<RunView>>{};
  for (final r in runs) {
    by.putIfAbsent(r.key, () => []).add(r);
  }
  return by.values.toList();
}

/// The verdict events for "Pick the right one": a bundle is right when any of its runs sits in the chosen group, and wrong otherwise.
/// [chosen] null means every bundle gets [all].
Map<String, String> verdictsFor(List<RunView> runs, {List<RunView>? chosen, String all = 'right'}) {
  final out = <String, String>{};
  for (final r in runs) {
    if (r.bundleId.isEmpty) continue;
    if (chosen == null) {
      out[r.bundleId] = all;
    } else if (chosen.contains(r)) {
      out[r.bundleId] = 'right';
    } else {
      out.putIfAbsent(r.bundleId, () => 'wrong');
    }
  }
  return out;
}

/// Which run of the phone the tester is looking at: the test model first, then the stable one.
/// The run the review screen shows: the test model's when the phone ran one, else the stable model's.
DeviceRun? shownRun(LocalSub s) => pickRun(s, true) ?? pickRun(s, false);

DeviceRun? pickRun(LocalSub s, bool test) {
  final want = s.runs.where((r) => r.test == test).firstOrNull;
  return want ?? (test ? null : s.runs.firstOrNull);
}
