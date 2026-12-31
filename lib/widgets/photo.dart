import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../brand/theme.dart';
import '../ml/prediction.dart';

/// The photo with the model's boxes drawn over it. The boxes are fractions of the upright photo.
class PhotoView extends StatelessWidget {
  const PhotoView({super.key, required this.file, required this.width, required this.height, this.boxes = const [], this.labels = const []});

  final File file;
  final int width, height;
  final List<Box> boxes;
  final List<String> labels;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: AspectRatio(
          aspectRatio: width > 0 && height > 0 ? width / height : 4 / 3,
          child: Stack(fit: StackFit.expand, children: [
            Image.file(file, fit: BoxFit.fill, cacheWidth: 1600),
            CustomPaint(painter: _Boxes(boxes, labels)),
          ]),
        ),
      );
}

/// Boxes drawn over any picture, such as the live camera. The boxes are fractions of the picture.
class BoxOverlay extends StatelessWidget {
  const BoxOverlay({super.key, required this.boxes, this.labels = const []});

  final List<Box> boxes;
  final List<String> labels;

  @override
  Widget build(BuildContext context) => IgnorePointer(child: CustomPaint(painter: _Boxes(boxes, labels)));
}

class _Boxes extends CustomPainter {
  _Boxes(this.boxes, this.labels);

  final List<Box> boxes;
  final List<String> labels;

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = (size.width / 300).clamp(1.5, 3.5)
      ..color = Brand.mint;
    final shade = Paint()..color = Brand.deep.withValues(alpha: 0.85);
    for (var i = 0; i < boxes.length; i++) {
      final b = boxes[i];
      final r = Rect.fromLTWH(b.x * size.width, b.y * size.height, b.w * size.width, b.h * size.height);
      canvas.drawRect(r, line);
      if (i < labels.length && labels[i].isNotEmpty) {
        final tp = TextPainter(text: TextSpan(text: labels[i], style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700)), textDirection: TextDirection.ltr)..layout(maxWidth: size.width);
        final top = r.top - tp.height - 4 < 0 ? r.bottom : r.top - tp.height - 4;
        canvas.drawRect(Rect.fromLTWH(r.left, top, tp.width + 8, tp.height + 4), shade);
        tp.paint(canvas, Offset(r.left + 4, top + 2));
      }
    }
  }

  @override
  bool shouldRepaint(_Boxes old) => old.boxes != boxes || old.labels != labels;
}
