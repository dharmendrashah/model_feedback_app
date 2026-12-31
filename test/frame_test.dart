import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:yolo_test/ml/frame.dart';

/// A 4 x 2 gray frame whose left half is white and right half is black.
FramePlane _bgraPlane() {
  final b = Uint8List(4 * 2 * 4);
  for (var y = 0; y < 2; y++) {
    for (var x = 0; x < 4; x++) {
      final v = x < 2 ? 255 : 0;
      final i = (y * 4 + x) * 4;
      b[i] = v;
      b[i + 1] = v;
      b[i + 2] = v;
      b[i + 3] = 255;
    }
  }
  return FramePlane(b, 16, 4);
}

int _px(int x, int y, int w, Uint8List d) => d[(y * w + x) * 4];

void main() {
  test('no turn keeps the frame as it is', () {
    final r = frameToRaster(width: 4, height: 2, planes: [_bgraPlane()], bgra: true, rotation: 0);
    expect((r.width, r.height), (4, 2));
    expect(_px(0, 0, 4, r.rgba), 255);
    expect(_px(3, 0, 4, r.rgba), 0);
  });

  test('a 90 degree turn puts the white left half on top', () {
    final r = frameToRaster(width: 4, height: 2, planes: [_bgraPlane()], bgra: true, rotation: 90);
    expect((r.width, r.height), (2, 4));
    expect(_px(0, 0, 2, r.rgba), 255);
    expect(_px(0, 3, 2, r.rgba), 0);
  });

  test('a 270 degree turn puts the white left half at the bottom', () {
    final r = frameToRaster(width: 4, height: 2, planes: [_bgraPlane()], bgra: true, rotation: 270);
    expect(_px(0, 0, 2, r.rgba), 0);
    expect(_px(0, 3, 2, r.rgba), 255);
  });

  test('a big frame shrinks to the longest side', () {
    final w = 1280, h = 720;
    final y = FramePlane(Uint8List(w * h)..fillRange(0, w * h, 128), w, 1);
    final c = FramePlane(Uint8List(w * h ~/ 2)..fillRange(0, w * h ~/ 2, 128), w ~/ 2, 1);
    final r = frameToRaster(width: w, height: h, planes: [y, c, c], bgra: false, rotation: 90, maxSide: 640);
    expect(r.height, 640);
    expect(r.width, 360);
    expect(r.rgba[0], closeTo(128, 1));
  });

  test('a portrait frame needs no turn and a wide one turns by the sensor angle', () {
    expect(uprightTurn(720, 1280, 90), 0);
    expect(uprightTurn(1280, 720, 90), 90);
  });
}
