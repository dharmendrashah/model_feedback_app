import 'dart:typed_data';

/// A decoded photo: RGBA bytes, upright.
class Raster {
  const Raster(this.width, this.height, this.rgba);

  final int width, height;
  final Uint8List rgba;
}

/// Python's round(): halves go to the even number. The server uses it, and the box edges must agree.
int pyRound(double v) {
  final f = v.floorToDouble();
  final d = v - f;
  final i = f.toInt();
  if (d < 0.5) return i;
  if (d > 0.5) return i + 1;
  return i.isEven ? i : i + 1;
}

/// Bilinear resize of a region of [src] to [dw] x [dh], returned as RGB bytes.
/// It follows OpenCV's INTER_LINEAR (pixel centres at half steps, edges clamped), which the server uses.
Uint8List resizeRgb(Raster src, int dw, int dh, {int x0 = 0, int y0 = 0, int? w, int? h}) {
  final sw = w ?? src.width - x0, sh = h ?? src.height - y0;
  final out = Uint8List(dw * dh * 3);
  final xi = Int32List(dw), xi1 = Int32List(dw);
  final xf = Float64List(dw);
  final sx = sw / dw, sy = sh / dh;
  for (var x = 0; x < dw; x++) {
    var fx = (x + 0.5) * sx - 0.5;
    var i = fx.floor();
    var f = fx - i;
    if (i < 0) {
      i = 0;
      f = 0;
    }
    if (i >= sw - 1) {
      i = sw - 1;
      f = 0;
    }
    xi[x] = x0 + i;
    xi1[x] = x0 + (i + 1 < sw ? i + 1 : i);
    xf[x] = f;
  }
  final px = src.rgba;
  var o = 0;
  for (var y = 0; y < dh; y++) {
    var fy = (y + 0.5) * sy - 0.5;
    var j = fy.floor();
    var g = fy - j;
    if (j < 0) {
      j = 0;
      g = 0;
    }
    if (j >= sh - 1) {
      j = sh - 1;
      g = 0;
    }
    final r0 = (y0 + j) * src.width, r1 = (y0 + (j + 1 < sh ? j + 1 : j)) * src.width;
    for (var x = 0; x < dw; x++) {
      final a = (r0 + xi[x]) * 4, b = (r0 + xi1[x]) * 4, c = (r1 + xi[x]) * 4, d = (r1 + xi1[x]) * 4;
      final fx = xf[x];
      for (var k = 0; k < 3; k++) {
        final top = px[a + k] + (px[b + k] - px[a + k]) * fx;
        final bot = px[c + k] + (px[d + k] - px[c + k]) * fx;
        out[o++] = (top + (bot - top) * g + 0.5).floor().clamp(0, 255);
      }
    }
  }
  return out;
}

/// The letterboxed model input and the numbers needed to map boxes back to the photo.
class Letterboxed {
  const Letterboxed(this.chw, this.ratio, this.padX, this.padY);

  final Float32List chw;
  final double ratio;
  final int padX, padY;
}

/// Scale to fit a square of [imgsz] keeping the aspect ratio and pad with grey 114, as ultralytics and the server do.
/// The result is planar [3, imgsz, imgsz] in 0..1.
Letterboxed letterbox(Raster img, int imgsz) {
  final w = img.width, h = img.height;
  final r = (imgsz / w) < (imgsz / h) ? imgsz / w : imgsz / h;
  final nw = pyRound(w * r), nh = pyRound(h * r);
  final dw = (imgsz - nw) / 2, dh = (imgsz - nh) / 2;
  final px = pyRound(dw - 0.1), py = pyRound(dh - 0.1);
  final rgb = (w == nw && h == nh) ? _rgbOf(img) : resizeRgb(img, nw, nh);
  final plane = imgsz * imgsz;
  final out = Float32List(3 * plane)..fillRange(0, 3 * plane, 114 / 255);
  for (var y = 0; y < nh; y++) {
    final cy = py + y;
    if (cy < 0 || cy >= imgsz) continue;
    for (var x = 0; x < nw; x++) {
      final cx = px + x;
      if (cx < 0 || cx >= imgsz) continue;
      final s = (y * nw + x) * 3, d = cy * imgsz + cx;
      out[d] = rgb[s] / 255;
      out[plane + d] = rgb[s + 1] / 255;
      out[2 * plane + d] = rgb[s + 2] / 255;
    }
  }
  return Letterboxed(out, r, px, py);
}

Uint8List _rgbOf(Raster img) {
  final out = Uint8List(img.width * img.height * 3);
  for (var i = 0, o = 0; i < img.rgba.length; i += 4) {
    out[o++] = img.rgba[i];
    out[o++] = img.rgba[i + 1];
    out[o++] = img.rgba[i + 2];
  }
  return out;
}

/// A crop scaled to the reader height (keeping the aspect ratio), padded on the right with grey, as planar [3, h, w] in 0..1.
Float32List readerInput(Raster img, int x0, int y0, int cw, int ch, int h, int w) {
  var nw = pyRound(cw * h / ch);
  if (nw > w) nw = w;
  if (nw < 1) nw = 1;
  final rgb = resizeRgb(img, nw, h, x0: x0, y0: y0, w: cw, h: ch);
  final plane = h * w;
  final out = Float32List(3 * plane)..fillRange(0, 3 * plane, 114 / 255);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < nw; x++) {
      final s = (y * nw + x) * 3, d = y * w + x;
      out[d] = rgb[s] / 255;
      out[plane + d] = rgb[s + 1] / 255;
      out[2 * plane + d] = rgb[s + 2] / 255;
    }
  }
  return out;
}

/// The part of [src] inside the pixel box, as its own raster.
Raster cropRaster(Raster src, int x0, int y0, int w, int h) {
  final out = Uint8List(w * h * 4);
  for (var y = 0; y < h; y++) {
    final from = ((y0 + y) * src.width + x0) * 4;
    out.setRange(y * w * 4, (y + 1) * w * 4, src.rgba, from);
  }
  return Raster(w, h, out);
}

/// [src] turned [turns] quarter turns clockwise.
Raster rotateRaster(Raster src, int turns) {
  final t = turns % 4;
  if (t == 0) return src;
  final w = src.width, h = src.height;
  final nw = t == 2 ? w : h, nh = t == 2 ? h : w;
  final bytes = src.rgba.offsetInBytes % 4 == 0 ? src.rgba : Uint8List.fromList(src.rgba);
  final from = bytes.buffer.asUint32List(bytes.offsetInBytes, w * h);
  final out = Uint32List(nw * nh);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final v = from[y * w + x];
      final int nx, ny;
      switch (t) {
        case 1:
          nx = h - 1 - y;
          ny = x;
        case 2:
          nx = w - 1 - x;
          ny = h - 1 - y;
        default:
          nx = y;
          ny = w - 1 - x;
      }
      out[ny * nw + nx] = v;
    }
  }
  return Raster(nw, nh, out.buffer.asUint8List());
}
