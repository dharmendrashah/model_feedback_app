import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yolo_test/ml/prediction.dart';
import 'package:yolo_test/screens/box_editor.dart';

void main() {
  testWidgets('add, erase and undo change the box list, and a pan in zoom mode adds nothing', (tester) async {
    final file = File('${Directory.systemTemp.path}/box_editor_test.png')..writeAsBytesSync(_png);
    List<Box>? out;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (c) => Scaffold(
          body: TextButton(
            onPressed: () async => out = await Navigator.push<List<Box>>(c, MaterialPageRoute<List<Box>>(builder: (_) => BoxEditor(file: file, width: 400, height: 300, start: const [Box(cls: 'billet', conf: 0.9, x: 0.1, y: 0.1, w: 0.2, h: 0.2)], classes: const ['billet', 'round'], glove: false))),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('1 box'), findsOneWidget);

    await tester.drag(find.byType(InteractiveViewer), const Offset(60, 40));
    await tester.pumpAndSettle();
    expect(find.text('1 box'), findsOneWidget);

    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    await tester.dragFrom(const Offset(300, 200), const Offset(80, 70));
    await tester.pumpAndSettle();
    expect(find.text('2 boxes'), findsOneWidget);

    await tester.tap(find.byTooltip('Undo'));
    await tester.pumpAndSettle();
    expect(find.text('1 box'), findsOneWidget);
    await tester.tap(find.byTooltip('Redo'));
    await tester.pumpAndSettle();
    expect(find.text('2 boxes'), findsOneWidget);

    await tester.tap(find.text('Sweep'));
    await tester.pumpAndSettle();
    final r = tester.getRect(find.byType(Image));
    await tester.dragFrom(r.topLeft + const Offset(2, 2), Offset(r.width - 4, r.height - 4));
    await tester.pumpAndSettle();
    expect(find.text('0 boxes'), findsOneWidget);

    await tester.tap(find.text('Use these boxes'));
    await tester.pumpAndSettle();
    expect(out, isEmpty);
  });
  testWidgets('a heat number box asks for its text and returns it', (tester) async {
    final file = File('${Directory.systemTemp.path}/box_editor_text_test.png')..writeAsBytesSync(_png);
    List<Box>? out;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (c) => Scaffold(
          body: TextButton(
            onPressed: () async => out = await Navigator.push<List<Box>>(c, MaterialPageRoute<List<Box>>(builder: (_) => BoxEditor(file: file, width: 400, height: 300, start: const [Box(cls: 'heat_number', conf: 0.9, x: 0.1, y: 0.1, w: 0.2, h: 0.2, text: '10581')], classes: const ['heat_number'], isText: true, doneLabel: 'Save feedback'))),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    await tester.dragFrom(const Offset(300, 200), const Offset(80, 70));
    await tester.pumpAndSettle();
    expect(find.text('What does it say?'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '10 582');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('2 boxes'), findsOneWidget);
    await tester.tap(find.text('Save feedback'));
    await tester.pumpAndSettle();
    expect(out!.map((b) => b.text), ['10581', '10 582']);
    expect(out!.last.toJson()['text'], '10 582');
  });
}

const _png = <int>[
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, 0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0xF8, 0xCF, 0xC0, 0xF0, 0x1F, 0x00, 0x05, 0x00, 0x01, 0xFF, 0x89, 0x99, 0x3D, 0x1D, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82
];
