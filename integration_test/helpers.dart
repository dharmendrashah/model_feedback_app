import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yolo_test/app.dart';
import 'package:yolo_test/screens/test.dart';

/// Wait on the real clock, because the model and the network do not run on the test clock.
Future<void> wait(WidgetTester tester, bool Function() done, {int seconds = 90}) async {
  for (var i = 0; i < seconds * 2 && !done(); i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 500)));
    await tester.pump();
    if (find.text('Use it anyway').evaluate().isNotEmpty) {
      await tester.tap(find.text('Use it anyway'));
      await tester.pump();
    }
  }
}

/// Start the app, join with the invite when the phone is new, accept the consent and land on the Test screen.
Future<BuildContext> openTestScreen(WidgetTester tester, String invite) async {
  await tester.pumpWidget(const YoloTestApp());
  await wait(tester, () => find.text('Take photo').evaluate().isNotEmpty || find.text('Join the model test').evaluate().isNotEmpty, seconds: 10);
  await tester.pumpAndSettle();
  if (find.text('Join the model test').evaluate().isEmpty) {
    final c = tester.element(find.byType(Scaffold).first);
    await tester.runAsync(() => c.session.deleteEverything());
    await tester.pumpAndSettle();
  }
  expect(find.text('Join the model test'), findsOneWidget);
  await tester.enterText(find.byType(TextField), invite);
  await tester.tap(find.widgetWithText(FilledButton, 'Join'));
  await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 3)));
  await tester.pumpAndSettle();
  if (find.text('Accept and continue').evaluate().isNotEmpty) {
    await tester.tap(find.byType(Switch).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Switch).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Accept and continue'));
    await tester.pumpAndSettle();
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 2)));
    await tester.pumpAndSettle();
  }
  expect(find.text('Which model do you test?'), findsOneWidget);
  return tester.element(find.text('Which model do you test?'));
}

bool _enabled(Finder f) => f.evaluate().isNotEmpty && (f.evaluate().first.widget as FilledButton).onPressed != null;

Finder takePhoto() => find.ancestor(of: find.text('Take photo'), matching: find.byWidgetPredicate((w) => w is FilledButton));

/// Pick a task on the Test screen and wait until its model has downloaded without a tap on any Models page.
Future<void> chooseAndWait(WidgetTester tester, String label) async {
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
  await wait(tester, () => _enabled(takePhoto()), seconds: 120);
  expect(_enabled(takePhoto()), isTrue, reason: 'the model downloads by itself');
}

/// The camera hands over these photos one by one, then reports no more.
void feed(List<File> files) {
  final queue = [...files];
  TestScreen.debugPick = (ImageSource s) async => queue.isEmpty ? null : XFile(queue.removeAt(0).path);
}

List<File> photosIn(String dir, {String ext = '.jpg'}) => Directory(dir).listSync().whereType<File>().where((f) => f.path.endsWith(ext)).toList()..sort((a, b) => a.path.compareTo(b.path));
