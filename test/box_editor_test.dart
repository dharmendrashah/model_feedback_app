import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yolo_test/ml/prediction.dart';
import 'package:yolo_test/screens/box_editor.dart';

const _a = Box(cls: 'billet', conf: 0.9, x: 0.05, y: 0.05, w: 0.2, h: 0.2);
const _b = Box(cls: 'billet', conf: 0.9, x: 0.75, y: 0.75, w: 0.2, h: 0.2);

/// Opens the editor and returns a way to read what it popped.
Future<List<Box>? Function()> open(WidgetTester tester, {List<Box> start = const [_a, _b], List<String> classes = const ['billet', 'round'], bool isText = false}) async {
  final file = File('${Directory.systemTemp.path}/box_editor_test.png')..writeAsBytesSync(_png);
  List<Box>? out;
  await tester.pumpWidget(MaterialApp(
    home: Builder(
      builder: (c) => Scaffold(
        body: TextButton(
          onPressed: () async => out = await Navigator.push<List<Box>>(c, MaterialPageRoute<List<Box>>(builder: (_) => BoxEditor(file: file, width: 400, height: 300, start: start, classes: classes, isText: isText, doneLabel: 'Save feedback'))),
          child: const Text('open'),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return () => out;
}

/// A spot on the photo, as fractions, in screen coordinates.
Offset at(WidgetTester tester, double fx, double fy) {
  final r = tester.getRect(find.byType(Image));
  return r.topLeft + Offset(fx * r.width, fy * r.height);
}

Future<void> save(WidgetTester tester) async {
  await tester.tap(find.text('Save feedback'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a tap removes a box, a tap on empty space adds one, undo and redo walk back', (tester) async {
    final out = await open(tester);
    expect(find.text('2'), findsOneWidget);
    expect(find.text('Billet'), findsOneWidget);

    await tester.tapAt(at(tester, 0.15, 0.15));
    await tester.pumpAndSettle();
    expect(find.text('1'), findsOneWidget);

    await tester.tapAt(at(tester, 0.5, 0.5));
    await tester.pumpAndSettle();
    expect(find.text('2'), findsOneWidget);

    await tester.tap(find.byTooltip('Undo'));
    await tester.pumpAndSettle();
    expect(find.text('1'), findsOneWidget);
    await tester.tap(find.byTooltip('Redo'));
    await tester.pumpAndSettle();
    expect(find.text('2'), findsOneWidget);

    await save(tester);
    final boxes = out()!;
    expect(boxes.length, 2);
    final added = boxes.last;
    expect(added.w, closeTo(0.2, 1e-9));
    expect(added.x + added.w / 2, closeTo(0.5, 0.01));
    expect(added.cls, 'billet');
  });

  testWidgets('a drag from empty space draws a box, a swipe across boxes erases them', (tester) async {
    final out = await open(tester);
    await tester.dragFrom(at(tester, 0.4, 0.4), at(tester, 0.6, 0.6) - at(tester, 0.4, 0.4));
    await tester.pumpAndSettle();
    expect(find.text('3'), findsOneWidget);

    await tester.dragFrom(at(tester, 0.05, 0.15), at(tester, 0.97, 0.85) - at(tester, 0.05, 0.15));
    await tester.pumpAndSettle();
    expect(find.text('0'), findsOneWidget);

    await tester.tap(find.byTooltip('Undo'));
    await tester.pumpAndSettle();
    expect(find.text('3'), findsOneWidget);
    await save(tester);
    expect(out()!.length, 3);
  });

  testWidgets('two fingers zoom and move the photo and add no box', (tester) async {
    await open(tester);
    final before = tester.getRect(find.byType(Image));
    final c = before.center;
    final one = await tester.startGesture(c + const Offset(-20, 0), pointer: 1);
    final two = await tester.startGesture(c + const Offset(20, 0), pointer: 2);
    await one.moveTo(c + const Offset(-90, 0));
    await two.moveTo(c + const Offset(90, 0));
    await one.up();
    await two.up();
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byType(Image)).width, greaterThan(before.width * 1.5));
    expect(find.text('2'), findsOneWidget);
  });

  testWidgets('the zoom buttons change the scale and the load button comes back', (tester) async {
    await open(tester);
    final w0 = tester.getRect(find.byType(Image)).width;
    await tester.tap(find.byTooltip('Zoom in'));
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byType(Image)).width, greaterThan(w0 * 1.5));
    await tester.tap(find.byTooltip('Whole photo').evaluate().isEmpty ? find.byTooltip('Zoom to the load') : find.byTooltip('Whole photo'));
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byType(Image)).width, closeTo(w0, 1));
  });

  testWidgets('a tap in an overlap picks the box whose centre is nearest', (tester) async {
    final out = await open(tester, start: const [
      Box(cls: 'billet', conf: 1, x: 0.1, y: 0.3, w: 0.3, h: 0.3),
      Box(cls: 'billet', conf: 1, x: 0.3, y: 0.3, w: 0.3, h: 0.3),
    ]);
    await tester.tapAt(at(tester, 0.15, 0.45));
    await tester.pumpAndSettle();
    await save(tester);
    expect(out()!.single.x, closeTo(0.3, 1e-9));
  });

  testWidgets('twin boxes on one piece can be removed one at a time', (tester) async {
    final out = await open(tester, start: const [
      Box(cls: 'billet', conf: 1, x: 0.2, y: 0.2, w: 0.3, h: 0.3),
      Box(cls: 'billet', conf: 1, x: 0.21, y: 0.21, w: 0.3, h: 0.3),
    ]);
    await tester.tapAt(at(tester, 0.36, 0.36));
    await tester.pumpAndSettle();
    expect(find.text('1'), findsOneWidget);
    await save(tester);
    expect(out()!.length, 1);
  });

  testWidgets('the class chip sets the class of every box', (tester) async {
    final out = await open(tester);
    await tester.tap(find.text('Billet'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Round'));
    await tester.pumpAndSettle();
    expect(find.text('Round'), findsOneWidget);
    await save(tester);
    expect(out()!.map((b) => b.cls), ['round', 'round']);
  });

  testWidgets('holding a box changes the class of that box only', (tester) async {
    final out = await open(tester);
    final g = await tester.startGesture(at(tester, 0.15, 0.15));
    await tester.pump(const Duration(milliseconds: 600));
    await g.up();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Round'));
    await tester.pumpAndSettle();
    expect(find.text('Billet +1 other'), findsOneWidget);
    await save(tester);
    expect(out()!.map((b) => b.cls), ['round', 'billet']);
  });

  testWidgets('the chip names the class most boxes carry', (tester) async {
    await open(tester, start: const [Box(cls: 'round', conf: 1, x: 0.05, y: 0.05, w: 0.2, h: 0.2), Box(cls: 'round', conf: 1, x: 0.4, y: 0.4, w: 0.2, h: 0.2), _b]);
    expect(find.text('Round +1 other'), findsOneWidget);
  });

  testWidgets('back asks before it throws away edits', (tester) async {
    await open(tester);
    await tester.tapAt(at(tester, 0.15, 0.15));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Throw away your changes?'), findsOneWidget);
    await tester.tap(find.text('Keep editing'));
    await tester.pumpAndSettle();
    expect(find.text('Save feedback'), findsOneWidget);
  });

  testWidgets('a heat number box asks for its text, a tap edits it, and Remove box drops it', (tester) async {
    final out = await open(tester, start: const [Box(cls: 'heat_number', conf: 0.9, x: 0.05, y: 0.05, w: 0.2, h: 0.2, text: '10581'), Box(cls: 'heat_number', conf: 0.9, x: 0.75, y: 0.75, w: 0.2, h: 0.2, text: '77')], classes: const ['heat_number'], isText: true);
    expect(find.text('Heat number'), findsOneWidget);

    await tester.dragFrom(at(tester, 0.5, 0.5), at(tester, 0.8, 0.7) - at(tester, 0.5, 0.5));
    await tester.pumpAndSettle();
    expect(find.text('What does it say?'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '10 582');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('3'), findsOneWidget);

    await tester.tapAt(at(tester, 0.15, 0.15));
    await tester.pumpAndSettle();
    expect(find.text('What does it say?'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '10583');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    await tester.tapAt(at(tester, 0.65, 0.6));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove box'));
    await tester.pumpAndSettle();
    expect(find.text('2'), findsOneWidget);

    await save(tester);
    expect(out()!.map((b) => b.text), ['10583', '77']);
  });
}

const _png = <int>[
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, 0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0xF8, 0xCF, 0xC0, 0xF0, 0x1F, 0x00, 0x05, 0x00, 0x01, 0xFF, 0x89, 0x99, 0x3D, 0x1D, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82
];
