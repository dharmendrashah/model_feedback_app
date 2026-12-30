import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yolo_test/app.dart';

import 'helpers.dart';

const invite = String.fromEnvironment('INVITE');
const photoDir = String.fromEnvironment('PHOTO_DIR');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('open the app, the model loads itself, photo and Right in a loop, then fix with boxes', (tester) async {
    final ctx = await openTestScreen(tester, invite);
    final repo = ctx.repo;
    await chooseAndWait(tester, 'Count');

    // Two photos in a row: Right sends the tester straight back to the camera.
    final files = photosIn(photoDir);
    feed(files.take(2).toList());
    await tester.tap(takePhoto());
    await wait(tester, () => find.text('Right, next photo').evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    expect(find.text('Right, next photo'), findsOneWidget);
    await tester.tap(find.text('Right, next photo'));
    await tester.pumpAndSettle();
    await wait(tester, () => find.text('Right, next photo').evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    expect(repo.subs.length, 2, reason: 'the second photo came without another tap');
    await tester.tap(find.text('Right, next photo'));
    await tester.pumpAndSettle();
    expect(find.text('Take photo'), findsOneWidget, reason: 'the loop ends when the camera has no more photos');
    expect(repo.subs.every((s) => s.verdictFor(s.runs.first.bundleId) == 'right'), isTrue);

    // A wrong count: erase one box in the editor and save.
    feed(files.skip(2).take(1).toList());
    await tester.tap(takePhoto());
    await wait(tester, () => find.text('Fix it').evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fix it'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Erase'));
    await tester.pumpAndSettle();
    await tester.tapAt(tester.getCenter(find.byType(Image).first));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save feedback'));
    await tester.pumpAndSettle();
    await wait(tester, () => repo.subs.first.correction != null);
    final fix = repo.subs.first.correction!.payload;
    // ignore: avoid_print
    print('CORRECTION $fix');
    expect(fix['boxes'], isNotNull);
    expect(repo.subs.first.verdictFor(repo.subs.first.runs.first.bundleId), 'wrong');

    await wait(tester, () => repo.pending == 0, seconds: 60);
    expect(repo.pending, 0);
  });
}
