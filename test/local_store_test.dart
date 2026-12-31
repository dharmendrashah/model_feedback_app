import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yolo_test/core/local.dart';

LocalSub _sub(String id) => LocalSub(
      id: id, task: 'count', code: 'c', deleteToken: 't', createdAt: 'x', photoId: 'p', width: 1, height: 1, bytes: 1, crc: 'c',
      capturePath: 'camera', capturedAt: 'x', blind: false, review: false, training: false, runs: const [],
    );

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('store'));
  tearDown(() => tmp.deleteSync(recursive: true));

  test('overlapping saves of one submission all finish and leave a readable file', () async {
    final store = LocalStore.at(tmp);
    final s = _sub('a');
    await Future.wait([for (var i = 0; i < 20; i++) store.save(s)]);
    expect((await store.loadAll()).single.id, 'a');
  });

  test('a save after the submission was removed does not bring it back or throw', () async {
    final store = LocalStore.at(tmp);
    final s = _sub('b');
    await store.save(s);
    final pending = store.save(s);
    await store.remove('b');
    await pending;
    await store.save(s);
    expect(await store.loadAll(), isEmpty);
  });
}
