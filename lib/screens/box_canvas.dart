import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../brand/theme.dart';
import '../ml/prediction.dart';
import 'box_edit.dart';

enum _Drag { none, draw, sweep }

const _removeText = '\u0000remove';

/// The photo with its boxes, edited with the finger alone (plan D17).
/// - Tap a box to remove it. Tap empty space to add a box the size of the typical piece.
/// - Swipe across boxes to erase them. Drag from empty space to draw a box.
/// - Pinch to zoom and move with two fingers. Hold a box to change its class.
/// With [BoxEdit.isText] each box carries the heat number it says. A tap on a box edits its text, and a drawn box asks for the text.
class BoxCanvas extends StatefulWidget {
  const BoxCanvas({super.key, required this.edit, required this.file, required this.width, required this.height, this.glove = false});

  final BoxEdit edit;
  final File file;
  final int width, height;
  final bool glove;

  @override
  State<BoxCanvas> createState() => _BoxCanvasState();
}

class _BoxCanvasState extends State<BoxCanvas> {
  BoxEdit get _e => widget.edit;

  double _s = 1;
  Offset _o = Offset.zero;
  Size _view = Size.zero, _img = Size.zero;
  bool _onLoad = true;

  final _pts = <int, Offset>{};
  bool _pinching = false;
  double _lastDist = 1;
  Offset _lastMid = Offset.zero;

  Offset? _downAt, _last, _from, _to;
  int? _downHit;
  bool _moved = false, _held = false;
  _Drag _drag = _Drag.none;
  Timer? _hold;

  static const _slop = 10.0, _maxScale = 14.0, _minDrawPx = 8.0;

  double get _reach => widget.glove ? 18.0 : 12.0;

  // ---------- view

  void _layout(Size view) {
    if (view == _view) return;
    final ratio = widget.width > 0 && widget.height > 0 ? widget.width / widget.height : 4 / 3;
    var w = view.width, h = w / ratio;
    if (h > view.height) {
      h = view.height;
      w = h * ratio;
    }
    _view = view;
    _img = Size(w, h);
    _focus(true);
  }

  /// Zoom to the pieces, or back to the whole photo. Without boxes the whole photo shows.
  void _focus(bool onLoad) {
    _onLoad = onLoad;
    final boxes = _e.start.isNotEmpty ? _e.start : _e.boxes;
    if (!onLoad || boxes.isEmpty) {
      _s = 1;
      _o = _clamp(Offset.zero, 1);
      return;
    }
    var l = 1.0, t = 1.0, r = 0.0, b = 0.0;
    for (final x in boxes) {
      l = l < x.x ? l : x.x;
      t = t < x.y ? t : x.y;
      r = r > x.right ? r : x.right;
      b = b > x.bottom ? b : x.bottom;
    }
    final s = [_view.width / ((r - l) * _img.width * 1.2), _view.height / ((b - t) * _img.height * 1.2)].reduce((a, c) => a < c ? a : c);
    if (s < 1.15) {
      _s = 1;
      _o = _clamp(Offset.zero, 1);
      return;
    }
    _s = s.clamp(1.0, 8.0);
    _o = _clamp(Offset(_view.width / 2 - (l + r) / 2 * _img.width * _s, _view.height / 2 - (t + b) / 2 * _img.height * _s), _s);
  }

  Offset _clamp(Offset o, double s) {
    double axis(double view, double content, double v) => content <= view ? (view - content) / 2 : v.clamp(view - content, 0.0);
    return Offset(axis(_view.width, _img.width * s, o.dx), axis(_view.height, _img.height * s, o.dy));
  }

  void _zoomBy(double k) {
    final mid = Offset(_view.width / 2, _view.height / 2);
    final ns = (_s * k).clamp(1.0, _maxScale);
    setState(() {
      _o = _clamp(mid - (mid - _o) / _s * ns, ns);
      _s = ns;
      _onLoad = false;
    });
  }

  /// A spot on the screen as fractions of the photo. Outside the photo the fractions leave 0 to 1.
  Offset _frac(Offset p) => Offset((p.dx - _o.dx) / (_img.width * _s), (p.dy - _o.dy) / (_img.height * _s));

  Offset _clamp01(Offset f) => Offset(f.dx.clamp(0.0, 1.0), f.dy.clamp(0.0, 1.0));

  int? _hit(Offset f) => _hitIn(_e.boxes, f);

  /// The box under a spot. Where boxes overlap, the one whose centre sits nearest the spot wins, so a tap on a piece picks that piece.
  int? _hitIn(List<Box> boxes, Offset f) {
    final tx = _reach / (_img.width * _s), ty = _reach / (_img.height * _s);
    int? best;
    var near = double.infinity;
    for (var i = 0; i < boxes.length; i++) {
      final b = boxes[i];
      if (f.dx < b.x - tx || f.dx > b.right + tx || f.dy < b.y - ty || f.dy > b.bottom + ty) continue;
      final dx = (f.dx - (b.x + b.w / 2)) / (b.w <= 0 ? 1 : b.w), dy = (f.dy - (b.y + b.h / 2)) / (b.h <= 0 ? 1 : b.h);
      final d = dx * dx + dy * dy;
      if (d < near) {
        best = i;
        near = d;
      }
    }
    return best;
  }

  /// The size of the middle box, so a tap adds a piece of the right size at any zoom.
  Size _typical() {
    final boxes = _e.boxes;
    if (boxes.isEmpty) return const Size(0.04, 0.04);
    final w = boxes.map((b) => b.w).toList()..sort();
    final h = boxes.map((b) => b.h).toList()..sort();
    return Size(w[w.length ~/ 2], h[h.length ~/ 2]);
  }

  // ---------- touch

  (double, Offset) _pair() {
    final p = _pts.values.take(2).toList();
    return ((p[0] - p[1]).distance, (p[0] + p[1]) / 2);
  }

  void _resync() {
    final (d, m) = _pair();
    _lastDist = d;
    _lastMid = m;
  }

  void _onDown(PointerDownEvent e) {
    _pts[e.pointer] = e.localPosition;
    if (_pts.length == 1 && !_pinching) {
      _downAt = _last = e.localPosition;
      _moved = _held = false;
      _drag = _Drag.none;
      _downHit = _hit(_frac(e.localPosition));
      _hold?.cancel();
      if (_downHit != null) _hold = Timer(const Duration(milliseconds: 450), _onHold);
    } else if (_pts.length >= 2) {
      _endSingle();
      _pinching = true;
      _resync();
    }
  }

  void _onMove(PointerMoveEvent e) {
    _pts[e.pointer] = e.localPosition;
    if (_pinching) {
      if (_pts.length < 2) return;
      final (d, mid) = _pair();
      final ns = (_s * (_lastDist > 0 ? d / _lastDist : 1)).clamp(1.0, _maxScale);
      final at = (_lastMid - _o) / _s;
      setState(() {
        _o = _clamp(mid - at * ns, ns);
        _s = ns;
        _onLoad = false;
      });
      _lastDist = d;
      _lastMid = mid;
      return;
    }
    final start = _downAt;
    if (start == null) return;
    final p = e.localPosition;
    if (!_moved) {
      if ((p - start).distance < _slop) return;
      _moved = true;
      _hold?.cancel();
      if (_downHit != null) {
        _drag = _Drag.sweep;
        _e.sweepStart();
      } else {
        _drag = _Drag.draw;
        _from = _clamp01(_frac(start));
      }
      _last = start;
    }
    if (_drag == _Drag.sweep) {
      _sweepTo(p);
    } else if (_drag == _Drag.draw) {
      setState(() => _to = _clamp01(_frac(p)));
    }
  }

  void _sweepTo(Offset p) {
    final from = _last ?? p;
    final n = ((p - from).distance / 6).ceil().clamp(1, 60);
    var boxes = _e.boxes;
    for (var k = 1; k <= n; k++) {
      final i = _hitIn(boxes, _frac(Offset.lerp(from, p, k / n)!));
      if (i != null) boxes = [...boxes]..removeAt(i);
    }
    _last = p;
    if (boxes.length != _e.boxes.length) _e.sweepSet(boxes);
  }

  void _onUp(PointerUpEvent e) {
    _pts.remove(e.pointer);
    if (_pinching) {
      if (_pts.isEmpty) {
        _pinching = false;
        _downAt = null;
      } else if (_pts.length >= 2) {
        _resync();
      }
      return;
    }
    final held = _held, moved = _moved, drag = _drag, hit = _downHit;
    _hold?.cancel();
    _downAt = null;
    if (held) return;
    if (!moved) {
      _tap(_frac(e.localPosition), hit);
    } else if (drag == _Drag.sweep) {
      _endSweep();
    } else if (drag == _Drag.draw) {
      _commitDraw();
    }
  }

  void _onCancel(PointerCancelEvent e) {
    _pts.remove(e.pointer);
    if (_pts.isEmpty) _pinching = false;
    _endSingle();
  }

  /// A second finger came down, or the touch ended without a result. Keep what a swipe already erased, drop an unfinished box.
  void _endSingle() {
    _hold?.cancel();
    if (_drag == _Drag.sweep) _endSweep();
    _from = _to = null;
    _downAt = null;
    _drag = _Drag.none;
    setState(() {});
  }

  void _endSweep() {
    _drag = _Drag.none;
    if (_e.sweepEnd()) HapticFeedback.selectionClick();
    setState(() {});
  }

  Future<void> _commitDraw() async {
    final a = _from, b = _to;
    _from = _to = null;
    _drag = _Drag.none;
    setState(() {});
    if (a == null || b == null) return;
    final r = Rect.fromPoints(a, b);
    if (r.width * _img.width * _s < _minDrawPx || r.height * _img.height * _s < _minDrawPx) return;
    var text = '';
    if (_e.isText) {
      final t = await _askText('');
      if (t == null || t == _removeText || !mounted) return;
      text = t;
    }
    _apply([..._e.boxes, Box(cls: _e.cls, conf: 1, x: r.left, y: r.top, w: r.width, h: r.height, text: text)], 'drawn');
  }

  void _apply(List<Box> next, String kind) {
    _e.change(next, kind);
    HapticFeedback.selectionClick();
  }

  Future<void> _tap(Offset f, int? hit) async {
    if (hit != null) {
      if (_e.isText) return _editText(hit);
      return _apply([..._e.boxes]..removeAt(hit), 'removed');
    }
    if (_e.isText || f.dx < 0 || f.dx > 1 || f.dy < 0 || f.dy > 1) return;
    final z = _typical();
    final x = (f.dx - z.width / 2).clamp(0.0, 1 - z.width), y = (f.dy - z.height / 2).clamp(0.0, 1 - z.height);
    _apply([..._e.boxes, Box(cls: _e.cls, conf: 1, x: x, y: y, w: z.width, h: z.height)], 'added');
  }

  void _onHold() {
    final i = _downHit;
    if (i == null || _moved || !mounted || i >= _e.boxes.length) return;
    _held = true;
    HapticFeedback.mediumImpact();
    if (_e.isText) {
      _editText(i);
    } else {
      _classOfBox(i);
    }
  }

  // ---------- dialogs

  Future<String?> _askText(String start, {bool canRemove = false}) {
    final c = TextEditingController(text: start);
    return showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('What does it say?'),
        content: TextField(
          controller: c,
          autofocus: true,
          autocorrect: false,
          enableSuggestions: false,
          textCapitalization: TextCapitalization.characters,
          decoration: const InputDecoration(hintText: 'Heat number'),
          onSubmitted: (v) => Navigator.pop(d, v.trim()),
        ),
        actions: [
          if (canRemove) TextButton(onPressed: () => Navigator.pop(d, _removeText), child: const Text('Remove box', style: TextStyle(color: Brand.bad))),
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(d, c.text.trim()), child: const Text('Save')),
        ],
      ),
    );
  }

  Future<void> _editText(int i) async {
    final t = await _askText(_e.boxes[i].text, canRemove: true);
    if (t == null || !mounted || i >= _e.boxes.length) return;
    if (t == _removeText) return _apply([..._e.boxes]..removeAt(i), 'removed');
    _apply([..._e.boxes]..[i] = _e.boxes[i].copyWith(text: t), 'retyped');
  }

  Future<void> _classOfBox(int i) async {
    if (_e.classes.length < 2) return;
    final k = await pickClass(context, _e.classes, _e.boxes[i].cls, 'Class of this box');
    if (k == null || !mounted || i >= _e.boxes.length || _e.boxes[i].cls == k) return;
    _apply([..._e.boxes]..[i] = _e.boxes[i].copyWith(cls: k), 'relabelled');
  }

  @override
  void dispose() {
    _hold?.cancel();
    super.dispose();
  }

  // ---------- screen

  @override
  Widget build(BuildContext context) {
    final hit = widget.glove ? 64.0 : 52.0;
    return LayoutBuilder(builder: (context, c) {
      _layout(Size(c.maxWidth, c.maxHeight));
      final from = _from, to = _to;
      return Stack(children: [
        Positioned.fill(
          child: Listener(
            key: const Key('photo'),
            behavior: HitTestBehavior.opaque,
            onPointerDown: _onDown,
            onPointerMove: _onMove,
            onPointerUp: _onUp,
            onPointerCancel: _onCancel,
            child: ClipRect(
              child: Stack(children: [
                Positioned(left: _o.dx, top: _o.dy, width: _img.width * _s, height: _img.height * _s, child: Image.file(widget.file, fit: BoxFit.fill, cacheWidth: 2400)),
                Positioned.fill(
                  child: IgnorePointer(
                    child: ListenableBuilder(
                      listenable: _e,
                      builder: (context, _) => CustomPaint(painter: _EditPainter(_e.boxes, _e.twins, from == null || to == null ? null : Rect.fromPoints(from, to), _e.classes, _o, _s, _img, widget.glove)),
                    ),
                  ),
                ),
              ]),
            ),
          ),
        ),
        Positioned(
          right: 10,
          bottom: 10,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            _Round(icon: Icons.add, tip: 'Zoom in', size: hit, onTap: () => _zoomBy(1.6)),
            const SizedBox(height: 8),
            _Round(icon: Icons.remove, tip: 'Zoom out', size: hit, onTap: () => _zoomBy(1 / 1.6)),
            const SizedBox(height: 8),
            _Round(icon: _onLoad ? Icons.zoom_out_map : Icons.center_focus_strong, tip: _onLoad ? 'Whole photo' : 'Zoom to the load', size: hit, onTap: () => setState(() => _focus(!_onLoad))),
          ]),
        ),
      ]);
    });
  }
}

class _Round extends StatelessWidget {
  const _Round({required this.icon, required this.tip, required this.size, required this.onTap});

  final IconData icon;
  final String tip;
  final double size;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: tip,
        child: Material(
          color: Colors.black.withValues(alpha: 0.55),
          shape: const CircleBorder(),
          child: InkWell(customBorder: const CircleBorder(), onTap: onTap, child: SizedBox(width: size, height: size, child: Icon(icon, color: Colors.white, size: 26))),
        ),
      );
}

/// Paints in screen space, so the lines keep one width at every zoom.
class _EditPainter extends CustomPainter {
  _EditPainter(this.boxes, this.twins, this.drag, this.classes, this.origin, this.scale, this.img, this.glove);

  final List<Box> boxes;
  final Set<int> twins;
  final Rect? drag;
  final List<String> classes;
  final Offset origin;
  final double scale;
  final Size img;
  final bool glove;

  static const _colors = [Brand.mint, Color(0xFFF2C14E), Color(0xFFE88873), Color(0xFF8FB8FF), Color(0xFFC59BFF), Color(0xFFFFFFFF), Color(0xFFB8E986)];
  static const _twin = Color(0xFFFF8A3D);

  Rect _px(double x, double y, double w, double h) => Rect.fromLTWH(origin.dx + x * img.width * scale, origin.dy + y * img.height * scale, w * img.width * scale, h * img.height * scale);

  @override
  void paint(Canvas canvas, Size size) {
    for (var n = 0; n < boxes.length; n++) {
      final b = boxes[n];
      final i = classes.indexOf(b.cls);
      final r = _px(b.x, b.y, b.w, b.h);
      final small = r.width < 18;
      final twin = twins.contains(n);
      final color = twin ? _twin : _colors[(i < 0 ? 0 : i) % _colors.length];
      canvas.drawRect(r, Paint()..color = color.withValues(alpha: 0.14));
      canvas.drawRect(r, Paint()..style = PaintingStyle.stroke..strokeWidth = ((twin ? 3 : (small ? 1.4 : 2.2)) * (glove ? 1.3 : 1))..color = color);
      if (b.text.isNotEmpty) {
        final tp = TextPainter(text: TextSpan(text: b.text, style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w700)), textDirection: TextDirection.ltr)..layout(maxWidth: size.width);
        final top = r.top - tp.height - 3 < 0 ? r.bottom : r.top - tp.height - 3;
        canvas.drawRect(Rect.fromLTWH(r.left, top, tp.width + 8, tp.height + 3), Paint()..color = Brand.deep.withValues(alpha: 0.9));
        tp.paint(canvas, Offset(r.left + 4, top + 1.5));
      }
    }
    final d = drag;
    if (d != null) {
      final r = _px(d.left, d.top, d.width, d.height);
      canvas.drawRect(r, Paint()..color = Colors.white.withValues(alpha: 0.2));
      canvas.drawRect(r, Paint()..style = PaintingStyle.stroke..strokeWidth = 2.4..color = Colors.white);
    }
  }

  @override
  bool shouldRepaint(_EditPainter old) => true;
}
