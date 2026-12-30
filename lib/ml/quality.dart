import 'dart:typed_data';

import 'raster.dart';

class Quality {
  const Quality(this.sharpness, this.brightness);

  /// 0 to 1: the variance of the Laplacian of the grey photo over a constant.
  final double sharpness;

  /// 0 to 1: the mean luma.
  final double brightness;

  String? problem(double minSharpness, double minBrightness) {
    if (brightness < minBrightness) return 'Too dark. Use your camera\'s flash or move to the light.';
    if (sharpness < minSharpness) return 'Blurry. Wipe the lens and hold still.';
    return null;
  }
}

/// Check sharpness and brightness on a copy of at most 1600 px on the long side (plan D1). The original is the file that uploads.
Quality measure(Raster img, double sharpnessScale) {
  final long = img.width > img.height ? img.width : img.height;
  final k = long > 1600 ? 1600 / long : 1.0;
  final w = (img.width * k).round().clamp(3, 1600), h = (img.height * k).round().clamp(3, 1600);
  final rgb = k == 1.0 ? resizeRgb(img, img.width, img.height) : resizeRgb(img, w, h);
  final g = Float32List(w * h);
  var sum = 0.0;
  for (var i = 0, o = 0; i < g.length; i++, o += 3) {
    final y = 0.299 * rgb[o] + 0.587 * rgb[o + 1] + 0.114 * rgb[o + 2];
    g[i] = y;
    sum += y;
  }
  final mean = sum / g.length / 255;
  var n = 0;
  var s = 0.0, s2 = 0.0;
  for (var y = 1; y < h - 1; y++) {
    for (var x = 1; x < w - 1; x++) {
      final i = y * w + x;
      final l = g[i - 1] + g[i + 1] + g[i - w] + g[i + w] - 4 * g[i];
      s += l;
      s2 += l * l;
      n++;
    }
  }
  final variance = n == 0 ? 0.0 : s2 / n - (s / n) * (s / n);
  return Quality((variance / sharpnessScale).clamp(0.0, 1.0), mean);
}
