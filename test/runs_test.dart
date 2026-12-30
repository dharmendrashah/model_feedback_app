import 'package:flutter_test/flutter_test.dart';
import 'package:yolo_test/core/runs.dart';
import 'package:yolo_test/ml/prediction.dart';

Prediction count(int n) => Prediction(type: 'count_boxes', count: n);

void main() {
  test('runs with the same count share a tab', () {
    final runs = [
      RunView(bundleId: 'a', onDevice: true, test: false, prediction: count(12)),
      RunView(bundleId: 'a', onDevice: false, test: false, prediction: count(12)),
      RunView(bundleId: 'b', onDevice: false, test: true, prediction: count(14)),
    ];
    final g = groupRuns(runs);
    expect(g.length, 2);
    expect(g.first.length, 2);
  });

  test('the chosen tab is right and the others are wrong', () {
    final runs = [
      RunView(bundleId: 'a', onDevice: true, test: false, prediction: count(12)),
      RunView(bundleId: 'a', onDevice: false, test: false, prediction: count(12)),
      RunView(bundleId: 'b', onDevice: false, test: true, prediction: count(14)),
    ];
    final g = groupRuns(runs);
    expect(verdictsFor(runs, chosen: g[0]), {'a': 'right', 'b': 'wrong'});
    expect(verdictsFor(runs, chosen: g[1]), {'a': 'wrong', 'b': 'right'});
    expect(verdictsFor(runs), {'a': 'right', 'b': 'right'});
    expect(verdictsFor(runs, all: 'unsure'), {'a': 'unsure', 'b': 'unsure'});
  });

  test('a bundle with one run in the chosen tab stays right', () {
    final runs = [
      RunView(bundleId: 'a', onDevice: true, test: false, prediction: count(12)),
      RunView(bundleId: 'a', onDevice: false, test: false, prediction: count(13)),
    ];
    final g = groupRuns(runs);
    expect(verdictsFor(runs, chosen: g[1])['a'], 'right');
  });
}
