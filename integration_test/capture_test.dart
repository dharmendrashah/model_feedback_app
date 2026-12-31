import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yolo_test/app.dart';
import 'package:yolo_test/screens/capture.dart';
import 'package:yolo_test/screens/review.dart';

import 'helpers.dart';

const invite = String.fromEnvironment('INVITE');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('the in-app camera opens, shows the picture and a live count', (tester) async {
    try {
      await tester.pumpWidget(const YoloTestApp());
      await wait(tester, () => find.text('Take photo').evaluate().isNotEmpty || find.text('Join the model test').evaluate().isNotEmpty, seconds: 10);
      await tester.pumpAndSettle();
      if (find.text('Join the model test').evaluate().isEmpty && find.text('Take photo').evaluate().isNotEmpty) {
        final c = tester.element(find.byType(Scaffold).first);
        await tester.runAsync(() => c.session.deleteEverything());
        await tester.pumpAndSettle();
      }
      await tester.enterText(find.byType(TextField), invite);
      await tester.tap(find.widgetWithText(FilledButton, 'Join'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 3)));
      await tester.pumpAndSettle();
      if (find.text('Your photos').evaluate().isNotEmpty) {
        await tester.tap(find.byType(Switch).first);
        await tester.tap(find.byType(Switch).last);
        await tester.scrollUntilVisible(find.text('Accept and continue'), 200);
        await tester.tap(find.text('Accept and continue'));
        await tester.pumpAndSettle();
        await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 2)));
        await tester.pumpAndSettle();
      }
    } catch (e) {
      // ignore: avoid_print
      print('SCREEN ${find.byType(Text).evaluate().map((e) => (e.widget as Text).data).toList()}');
      rethrow;
    }
    await chooseAndWait(tester, 'Count');
    await tester.tap(takePhoto());
    await tester.pumpAndSettle(const Duration(seconds: 1));
    expect(find.byType(CaptureScreen), findsOneWidget);
    for (var i = 0; i < 40; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 500)));
      await tester.pump();
      if (find.textContaining('Preview:').evaluate().isNotEmpty) break;
    }
    // ignore: avoid_print
    print('LIVE ${find.textContaining('Preview:').evaluate().map((e) => (e.widget as Text).data).toList()}');
    await tester.tap(find.bySemanticsLabel('Take photo'));
    await wait(tester, () => find.byType(ReviewScreen).evaluate().isNotEmpty, seconds: 60);
    // ignore: avoid_print
    print('REVIEW ${find.byType(ReviewScreen).evaluate().length}');
    expect(find.byType(ReviewScreen), findsOneWidget);
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 8)));
  });
}
