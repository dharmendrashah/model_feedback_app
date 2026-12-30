import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../brand/theme.dart';
import '../ml/prediction.dart';

enum _Drag { none, draw, sweep }

const _removeText = '\u0000remove';

/// Fixes the boxes on a photo with the finger alone, no tool buttons (plan D17).
/// - Tap a box to remove it. Tap empty space to add a box the size of the typical piece.
/// - Swipe across boxes to erase them. Drag from empty space to draw a box.
/// - Pinch to zoom and move with two fingers. Hold a box to change its class.
/// The top bar shows the class of the load, which the model chose, and the piece count. Tap the class to change every box.
/// With [isText] each box carries the heat number it says. A tap on a box edits its text, and a drawn box asks for the text.
class BoxEditor extends StatefulWidget {
  const BoxEditor({super.key, required this.file, required this.width, required this.height, required this.start, required this.classes, this.glove = false, this.isText = false, this.doneLabel = 'Use these boxes'});

  final File file;
  final int width, height;
  final List<Box> start;
  final List<String> classes;
  final bool glove;
  final bool isText;
  final String doneLabel;

  @override
  State<BoxEditor> createState() => _BoxEditorState();
}

class _BoxEditorState extends State<BoxEditor> {
  late List<Box> _boxes = List.of(widget.start);
  final _undo = <List<Box>>[];
  final _redo = <List<Box>>[];
  late String _cls = _commonClass();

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
  List<Box>? _sweepBase;
  Timer? _hold;

  static const _slop = 10.0, _maxScale = 14.0, _minDrawPx = 8.0, _reach = 12.0;

  String _commonClass() {
    final by = <String, int>{};
    for (final b in widget.start) {
      by[b.cls] = (by[b.cls] ?? 0) + 1;
    }
    if (by.isNotEmpty) return (by.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).first.key;
    return widget.classes.firstOrNull ?? 'billet';
  }

  String _nice(String k) => k.isEmpty ? k : '${k[0].toUpperCase()}${k.substring(1).replaceAll('_', ' ')}';

  // ---------- history

  void _change(List<Box> next) {
    _undo.add(_boxes);
    _redo.clear();
    setState(() => _boxes = next);
    HapticFeedback.selectionClick();
  }

  void _back() {
    if (_undo.isEmpty) return;
    _redo.add(_boxes);
    setState(() => _boxes = _undo.removeLast());
  }

  void _forward() {
    if (_redo.isEmpty) return;
    _undo.add(_boxes);
    setState(() => _boxes = _redo.removeLast());
  }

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
    if (!onLoad || _boxes.isEmpty) {
      _s = 1;
      _o = _clamp(Offset.zero, 1);
      return;
    }
    var l = 1.0, t = 1.0, r = 0.0, b = 0.0;
    for (final x in _boxes) {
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

  /// The box under a spot. Where boxes overlap, the one whose centre sits nearest the spot wins, so a tap on a piece picks that piece.
  int? _hit(Offset f) {
    final tx = _reach / (_img.width * _s), ty = _reach / (_img.height * _s);
    int? best;
    var near = double.infinity;
    for (var i = 0; i < _boxes.length; i++) {
      final b = _boxes[i];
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

  /// Boxes that cover mostly the same spot are probably one piece counted twice.
  Set<int> _twins() {
    final out = <int>{};
    for (var i = 0; i < _boxes.length; i++) {
      for (var j = i + 1; j < _boxes.length; j++) {
        if (_iou(_boxes[i], _boxes[j]) > 0.5) out..add(i)..add(j);
      }
    }
    return out;
  }

  double _iou(Box a, Box b) {
    final w = (a.right < b.right ? a.right : b.right) - (a.x > b.x ? a.x : b.x);
    final h = (a.bottom < b.bottom ? a.bottom : b.bottom) - (a.y > b.y ? a.y : b.y);
    if (w <= 0 || h <= 0) return 0;
    final inter = w * h;
    return inter / (a.w * a.h + b.w * b.h - inter);
  }

  /// The size of the middle box, so a tap adds a piece of the right size at any zoom.
  Size _typical() {
    if (_boxes.isEmpty) return const Size(0.04, 0.04);
    final w = _boxes.map((b) => b.w).toList()..sort();
    final h = _boxes.map((b) => b.h).toList()..sort();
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
        _sweepBase = _boxes;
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
    for (var k = 1; k <= n; k++) {
      final i = _hit(_frac(Offset.lerp(from, p, k / n)!));
      if (i != null) _boxes = [..._boxes]..removeAt(i);
    }
    _last = p;
    setState(() {});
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
    final base = _sweepBase;
    _sweepBase = null;
    _drag = _Drag.none;
    if (base != null && base.length != _boxes.length) {
      _undo.add(base);
      _redo.clear();
      HapticFeedback.selectionClick();
    }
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
    if (widget.isText) {
      final t = await _askText('');
      if (t == null || t == _removeText || !mounted) return;
      text = t;
    }
    _change([..._boxes, Box(cls: _cls, conf: 1, x: r.left, y: r.top, w: r.width, h: r.height, text: text)]);
  }

  Future<void> _tap(Offset f, int? hit) async {
    if (hit != null) {
      if (widget.isText) return _editText(hit);
      return _change([..._boxes]..removeAt(hit));
    }
    if (widget.isText || f.dx < 0 || f.dx > 1 || f.dy < 0 || f.dy > 1) return;
    final z = _typical();
    final x = (f.dx - z.width / 2).clamp(0.0, 1 - z.width), y = (f.dy - z.height / 2).clamp(0.0, 1 - z.height);
    _change([..._boxes, Box(cls: _cls, conf: 1, x: x, y: y, w: z.width, h: z.height)]);
  }

  void _onHold() {
    final i = _downHit;
    if (i == null || _moved || !mounted || i >= _boxes.length) return;
    _held = true;
    HapticFeedback.mediumImpact();
    if (widget.isText) {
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
    final t = await _askText(_boxes[i].text, canRemove: true);
    if (t == null || !mounted || i >= _boxes.length) return;
    _change(t == _removeText ? ([..._boxes]..removeAt(i)) : ([..._boxes]..[i] = _boxes[i].copyWith(text: t)));
  }

  Future<String?> _pickClass(String current, String title) => showModalBottomSheet<String>(
        context: context,
        showDragHandle: true,
        builder: (c) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
              const SizedBox(height: 12),
              Wrap(spacing: 10, runSpacing: 10, children: [
                for (final k in widget.classes)
                  ChoiceChip(
                    label: Text(_nice(k), style: const TextStyle(fontSize: 16)),
                    selected: k == current,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
                    onSelected: (_) => Navigator.pop(c, k),
                  ),
              ]),
            ]),
          ),
        ),
      );

  Future<void> _classOfLoad() async {
    if (widget.isText || widget.classes.length < 2) return;
    final k = await _pickClass(_cls, 'What is on this load?');
    if (k == null || !mounted) return;
    _cls = k;
    _change([for (final b in _boxes) b.cls == k ? b : b.copyWith(cls: k)]);
  }

  Future<void> _classOfBox(int i) async {
    if (widget.classes.length < 2) return;
    final k = await _pickClass(_boxes[i].cls, 'Class of this box');
    if (k == null || !mounted || i >= _boxes.length || _boxes[i].cls == k) return;
    _change([..._boxes]..[i] = _boxes[i].copyWith(cls: k));
  }

  Future<void> _askLeave() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Throw away your changes?'),
        actions: [TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Keep editing')), FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Throw away'))],
      ),
    );
    if (ok == true && mounted) Navigator.pop(context);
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
    final others = _boxes.where((b) => b.cls != _cls).length;
    return PopScope(
      canPop: _undo.isEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _askLeave();
      },
      child: Scaffold(
        backgroundColor: Brand.deep,
        appBar: AppBar(
          backgroundColor: Brand.deep,
          foregroundColor: Colors.white,
          title: Row(children: [
            Text('${_boxes.length}', style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, fontFeatures: [FontFeature.tabularFigures()])),
            const SizedBox(width: 10),
            Flexible(child: _ClassChip(label: widget.isText ? 'Heat number' : _nice(_cls), extra: others, onTap: widget.isText || widget.classes.length < 2 ? null : _classOfLoad)),
          ]),
          actions: [
            IconButton(onPressed: _undo.isEmpty ? null : _back, icon: const Icon(Icons.undo), tooltip: 'Undo', constraints: BoxConstraints(minWidth: hit, minHeight: hit)),
            IconButton(onPressed: _redo.isEmpty ? null : _forward, icon: const Icon(Icons.redo), tooltip: 'Redo', constraints: BoxConstraints(minWidth: hit, minHeight: hit)),
          ],
        ),
        body: SafeArea(
          child: Column(children: [
            Expanded(
              child: LayoutBuilder(builder: (context, c) {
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
                              child: CustomPaint(painter: _EditPainter(_boxes, _twins(), from == null || to == null ? null : Rect.fromPoints(from, to), widget.classes, _o, _s, _img, widget.glove)),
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
              }),
            ),
            Container(
              color: Brand.deep,
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(_hint, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12.5, height: 1.35, color: Colors.white70)),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  height: hit + 4,
                  child: FilledButton(
                    onPressed: () => Navigator.pop(context, _boxes),
                    style: FilledButton.styleFrom(backgroundColor: Brand.mint, foregroundColor: Brand.ink, textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                    child: Text(widget.doneLabel),
                  ),
                ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  String get _hint => widget.isText
      ? 'Tap a box to change what it says. Drag to draw a box around a number.\nSwipe across boxes to erase them. Pinch to zoom.'
      : 'Tap a box to remove it. Tap empty space to add one. Drag to draw a box.\nSwipe across boxes to erase them. Hold a box to change its class. Pinch to zoom.\nOrange boxes overlap: tap one to drop the extra.';
}

class _ClassChip extends StatelessWidget {
  const _ClassChip({required this.label, required this.extra, required this.onTap});

  final String label;
  final int extra;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: Brand.teal,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 7, 10, 7),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Flexible(child: Text(extra > 0 ? '$label +$extra other' : label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Colors.white))),
              if (onTap != null) const Icon(Icons.arrow_drop_down, color: Colors.white),
              if (onTap == null) const SizedBox(width: 4),
            ]),
          ),
        ),
      );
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

  Rect _px(double x, double y, double w, double h) => Rect.fromLTWH(origin.dx + x * img.width * scale, origin.dy + y * img.height * scale, w * img.width * scale, h * img.height * scale);

  @override
  void paint(Canvas canvas, Size size) {
    for (var n = 0; n < boxes.length; n++) {
      final b = boxes[n];
      final i = classes.indexOf(b.cls);
      final r = _px(b.x, b.y, b.w, b.h);
      final small = r.width < 18;
      final color = twins.contains(n) ? const Color(0xFFFF8A3D) : _colors[(i < 0 ? 0 : i) % _colors.length];
      canvas.drawRect(r, Paint()..color = color.withValues(alpha: 0.14));
      canvas.drawRect(r, Paint()..style = PaintingStyle.stroke..strokeWidth = (small ? 1.4 : 2.2) * (glove ? 1.3 : 1)..color = color);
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
