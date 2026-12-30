import 'dart:typed_data';
import 'dart:ui' as ui;

import 'raster.dart';

/// Decode a JPEG or PNG into upright RGBA. The platform codec applies the EXIF rotation, as the server does.
Future<Raster> decodeRaster(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(bytes);
  try {
    final frame = await codec.getNextFrame();
    final image = frame.image;
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    final r = Raster(image.width, image.height, data!.buffer.asUint8List());
    image.dispose();
    return r;
  } finally {
    codec.dispose();
  }
}
