import 'dart:typed_data';

import 'raster.dart';

/// One plane of a camera frame.
class FramePlane {
  const FramePlane(this.bytes, this.rowStride, this.pixelStride);

  final Uint8List bytes;
  final int rowStride, pixelStride;
}

/// A camera frame turned into a small upright [Raster] for the live preview.
/// [rotation] is the clockwise turn that makes the frame upright (0, 90, 180 or 270).
/// The longest side of the result is at most [maxSide], so the live model stays quick.
Raster frameToRaster({
  required int width,
  required int height,
  required List<FramePlane> planes,
  required bool bgra,
  required int rotation,
  int maxSide = 640,
}) {
  final turn = rotation == 90 || rotation == 270;
  final uw = turn ? height : width, uh = turn ? width : height;
  final scale = (uw > uh ? uw : uh) / maxSide > 1 ? (uw > uh ? uw : uh) / maxSide : 1.0;
  final ow = (uw / scale).floor().clamp(1, uw), oh = (uh / scale).floor().clamp(1, uh);
  final out = Uint8List(ow * oh * 4);
  final y = planes[0];
  final u = bgra ? null : planes[1], v = bgra ? null : planes[2];
  var o = 0;
  for (var oy = 0; oy < oh; oy++) {
    final uy = ((oy + 0.5) * scale).floor().clamp(0, uh - 1);
    for (var ox = 0; ox < ow; ox++) {
      final ux = ((ox + 0.5) * scale).floor().clamp(0, uw - 1);
      final int sx, sy;
      switch (rotation) {
        case 90:
          sx = uy;
          sy = height - 1 - ux;
        case 180:
          sx = width - 1 - ux;
          sy = height - 1 - uy;
        case 270:
          sx = width - 1 - uy;
          sy = ux;
        default:
          sx = ux;
          sy = uy;
      }
      if (bgra) {
        final i = sy * y.rowStride + sx * 4;
        out[o++] = y.bytes[i + 2];
        out[o++] = y.bytes[i + 1];
        out[o++] = y.bytes[i];
      } else {
        final yy = y.bytes[sy * y.rowStride + sx];
        final ci = (sy >> 1) * u!.rowStride + (sx >> 1) * u.pixelStride;
        final cj = (sy >> 1) * v!.rowStride + (sx >> 1) * v.pixelStride;
        final uu = u.bytes[ci] - 128, vv = v.bytes[cj] - 128;
        out[o++] = (yy + 1.402 * vv).round().clamp(0, 255);
        out[o++] = (yy - 0.344136 * uu - 0.714136 * vv).round().clamp(0, 255);
        out[o++] = (yy + 1.772 * uu).round().clamp(0, 255);
      }
      out[o++] = 255;
    }
  }
  return Raster(ow, oh, out);
}

/// How far to turn a frame so it stands upright with the phone held upright.
/// A frame that is already taller than wide needs no turn. A wide frame turns by the sensor angle.
int uprightTurn(int width, int height, int sensorOrientation) => height >= width ? 0 : (sensorOrientation % 360);
