import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yolo_test/ml/heat.dart';
import 'package:yolo_test/ml/prediction.dart';
import 'package:yolo_test/ml/raster.dart';
import 'package:yolo_test/screens/heat_progress.dart';
import 'package:yolo_test/screens/review.dart' show numbersOf;

Raster grid(int w, int h) {
  final px = Uint8List(w * h * 4);
  for (var i = 0; i < w * h; i++) {
    px[i * 4] = i;
    px[i * 4 + 3] = 255;
  }
  return Raster(w, h, px);
}

int red(Raster r, int x, int y) => r.rgba[(y * r.width + x) * 4];

Read read(String text, bool ok) => Read(text: text, conf: ok ? 0.97 : 0.4, accepted: ok, box: const Box(cls: 'heat_number', conf: 1, x: 0.1, y: 0.1, w: 0.2, h: 0.2));

void main() {
  test('a crop keeps the pixels of its box', () {
    final c = cropRaster(grid(4, 3), 1, 1, 2, 2);
    expect([c.width, c.height], [2, 2]);
    expect([red(c, 0, 0), red(c, 1, 0), red(c, 0, 1), red(c, 1, 1)], [5, 6, 9, 10]);
  });

  test('a quarter turn clockwise moves the top left corner to the top right', () {
    final r = grid(3, 2);
    final q = rotateRaster(r, 1);
    expect([q.width, q.height], [2, 3]);
    expect(red(q, 1, 0), red(r, 0, 0));
    expect(red(q, 1, 2), red(r, 2, 0));
    expect(red(q, 0, 0), red(r, 0, 1));
  });

  test('four quarter turns and a half turn twice give the photo back', () {
    final r = grid(5, 3);
    var q = r;
    for (var i = 0; i < 4; i++) {
      q = rotateRaster(q, 1);
    }
    expect(q.rgba, r.rgba);
    expect(rotateRaster(rotateRaster(r, 2), 2).rgba, r.rgba);
    final back = rotateRaster(rotateRaster(r, 1), 3);
    expect(back.rgba, r.rgba);
  });

  test('equal reads group into one number with a count, the most common first', () {
    final g = groupNumbers([read('B22', true), read('A11', true), read('A11', true), read('A11', true), read('B22', true), read('C3', true), read('Z9', false)]);
    expect([for (final e in g) '${e.key}:${e.value}'], ['A11:3', 'B22:2', 'C3:1']);
  });

  test('the review groups the box texts and skips empty ones', () {
    const b = Box(cls: 'heat_number', conf: 1, x: 0, y: 0, w: 0.1, h: 0.1);
    final n = numbersOf([b.copyWith(text: ' A11 '), b.copyWith(text: 'A11'), b.copyWith(text: ''), b.copyWith(text: 'B2')]);
    expect([for (final e in n) '${e.key}:${e.value}'], ['A11:2', 'B2:1']);
  });

  testWidgets('the progress screen walks from finding pieces to the grouped numbers', (tester) async {
    final file = File('${Directory.systemTemp.path}/heat_progress_test.png');
    file.writeAsBytesSync(const [
      0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, 0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
      0x89, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0xF8, 0xFF, 0xFF, 0x3F, 0x00, 0x05, 0xFE, 0x02, 0xFE, 0xA7, 0x35, 0x81, 0x84, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
    ]);
    final p = HeatProgress(width: 400, height: 300);
    await tester.pumpWidget(MaterialApp(home: HeatProgressScreen(file: file, progress: p)));
    expect(find.text('Finding the pieces'), findsOneWidget);

    p.update(() {
      p.pieces = [read('', false).box, read('', false).box, read('', false).box];
      p.stage = HeatStage.reading;
      p.current = 1;
      p.turns = 1;
      p.reads[0] = read('A11', true);
    });
    await tester.pump();
    expect(find.text('Reading piece 2 of 3'), findsOneWidget);
    expect(find.text('A11'), findsOneWidget);
    expect(find.text('×1'), findsOneWidget);
    expect(find.text('Turning the piece to find which side is up.'), findsOneWidget);

    p.update(() {
      p.reads[1] = read('A11', true);
      p.reads[2] = read('', false);
      p.current = -1;
      p.stage = HeatStage.done;
    });
    await tester.pump();
    expect(find.text('×2'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
