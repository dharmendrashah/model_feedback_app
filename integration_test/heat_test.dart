import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yolo_test/app.dart';
import 'package:yolo_test/core/bench.dart';

import 'helpers.dart';

const invite = String.fromEnvironment('INVITE');
const photoDir = String.fromEnvironment('PHOTO_DIR');
const benchToken = String.fromEnvironment('BENCH_TOKEN');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('read heat numbers on the phone, answer in a loop, mark and fix one, run the bench', (tester) async {
    final ctx = await openTestScreen(tester, invite);
    final repo = ctx.repo, session = ctx.session;
    final task = session.config!.task('ocr_heat_number')!;
    expect(task.isText, isTrue);

    if (benchToken.isNotEmpty) {
      late BenchOutcome out;
      await tester.runAsync(() async {
        out = await BenchRunner(session).run(benchToken, onStep: (s, d) {});
      });
      // ignore: avoid_print
      print('BENCH items=${out.items} failed=${out.failed} p50=${out.p50} p95=${out.p95}');
      expect(out.items, greaterThan(0));
      expect(out.failed, 0);
    }
    if (task.models.isEmpty) {
      // ignore: avoid_print
      print('NO MODEL on a channel yet, so only the bench ran');
      return;
    }

    await chooseAndWait(tester, 'Heat number');
    final labels = (jsonDecode(File('$photoDir/labels.json').readAsStringSync()) as Map).cast<String, String>();
    final names = labels.keys.toList()..sort();
    final files = [for (final n in names.take(9)) File('$photoDir/$n')];

    // Eight photos, one tap: Right moves to the next photo each time.
    feed(files.take(8).toList());
    await tester.tap(takePhoto());
    var right = 0;
    for (var i = 0; i < 8; i++) {
      await wait(tester, () => repo.subs.length == i + 1 && find.text('Right, next photo').evaluate().isNotEmpty);
      await tester.pumpAndSettle();
      final sub = repo.subs.first;
      final got = sub.runs.first.prediction.texts;
      final want = labels[files[i].uri.pathSegments.last];
      if (got.length == 1 && got.first == want) right++;
      // ignore: avoid_print
      print('PHONE want=$want got=$got ms=${sub.runs.first.latencyMs}');
      await tester.tap(find.text('Right, next photo'));
      await tester.pumpAndSettle();
    }
    // ignore: avoid_print
    print('HEAT right=$right of 8');
    expect(right, greaterThanOrEqualTo(7));
    expect(find.text('Take photo'), findsOneWidget);

    // A wrong read: draw a box and type what it says.
    feed([files[8]]);
    await tester.tap(takePhoto());
    await wait(tester, () => repo.subs.length == 9 && find.text('Fix it').evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fix it'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Erase'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    final r = tester.getRect(find.byType(Image).first);
    await tester.dragFrom(r.topLeft + Offset(r.width * 0.3, r.height * 0.3), Offset(r.width * 0.3, r.height * 0.2));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '99 123');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save feedback'));
    await tester.pumpAndSettle();
    await wait(tester, () => repo.subs.first.correction != null);
    final fix = repo.subs.first.correction!.payload;
    // ignore: avoid_print
    print('CORRECTION $fix');
    expect(fix['texts'], isNotEmpty);
    expect(((fix['boxes'] as List).last as Map)['text'], '99 123');

    await wait(tester, () => repo.pending == 0, seconds: 60);
    expect(repo.pending, 0, reason: 'the server accepted the boxes with their text');
  });
}
