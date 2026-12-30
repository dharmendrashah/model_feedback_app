import 'package:flutter_test/flutter_test.dart';
import 'package:yolo_test/core/local.dart';
import 'package:yolo_test/core/runs.dart';
import 'package:yolo_test/ml/prediction.dart';

DeviceRun _run(String id, {required bool test}) => DeviceRun(
      bundleId: id,
      artefactId: 'a',
      sha256: 's',
      test: test,
      prediction: const Prediction(type: 'count_boxes', count: 3, boxes: []),
      latencyMs: 10,
    );

LocalSub _sub(List<DeviceRun> runs) => LocalSub(
      id: 'i', task: 'count', code: 'c', deleteToken: 't', createdAt: 'x', photoId: 'p', width: 1, height: 1, bytes: 1, crc: 'c',
      capturePath: 'camera', capturedAt: 'x', blind: false, review: false, training: false, runs: runs,
    );

void main() {
  test('the review shows the stable run when the phone ran no test model', () {
    expect(shownRun(_sub([_run('stable', test: false)]))?.bundleId, 'stable');
  });

  test('the review prefers the test run when both ran', () {
    expect(shownRun(_sub([_run('stable', test: false), _run('test', test: true)]))?.bundleId, 'test');
  });

  test('a photo with no run shows none', () {
    expect(shownRun(_sub(const [])), isNull);
  });
}
