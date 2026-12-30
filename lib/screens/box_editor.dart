import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../brand/theme.dart';
import '../ml/prediction.dart';

enum _Tool { zoom, add, erase, sweep, relabel }

/// Draws, erases and relabels boxes on the photo (plan D17). Zoom mode and the edit tools are separate, so a pan never adds a box.
/// Every edit can be undone and redone. Buttons are 48 px high, and 64 px with big buttons on.
/// With [isText] each box also carries the heat number it says. Drawing a box, or tapping one in the Text tool, asks for the text.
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
  _Tool _tool = _Tool.zoom;
  late String _cls = _commonClass();
  Offset? _from, _to;
  final _tc = TransformationController();

  static const _minSide = 0.004;

  String _commonClass() {
    final by = <String, int>{};
    for (final b in widget.start) {
      by[b.cls] = (by[b.cls] ?? 0) + 1;
    }
    if (by.isNotEmpty) return (by.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).first.key;
    return widget.classes.firstOrNull ?? 'billet';
  }

  void _change(List<Box> next) {
    _undo.add(_boxes);
    _redo.clear();
    setState(() => _boxes = next);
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

  /// A touch on the screen to a spot on the photo as fractions, undoing the zoom the tester set earlier.
  Offset _frac(Offset p, Size s) {
    final q = _tc.toScene(p);
    return Offset((q.dx / s.width).clamp(0.0, 1.0), (q.dy / s.height).clamp(0.0, 1.0));
  }

  Rect? get _rect => _from == null || _to == null ? null : Rect.fromPoints(_from!, _to!);

  int? _hit(Offset p) {
    int? best;
    var area = double.infinity;
    for (var i = 0; i < _boxes.length; i++) {
      final b = _boxes[i];
      if (p.dx >= b.x && p.dx <= b.right && p.dy >= b.y && p.dy <= b.bottom && b.w * b.h < area) {
        best = i;
        area = b.w * b.h;
      }
    }
    return best;
  }

  Future<String?> _askText(String start) {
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
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(d, c.text.trim()), child: const Text('Save')),
        ],
      ),
    );
  }

  Future<void> _tap(Offset p) async {
    final i = _hit(p);
    if (i == null) return;
    if (_tool == _Tool.erase) {
      _change([..._boxes]..removeAt(i));
    } else if (_tool == _Tool.relabel && widget.isText) {
      final t = await _askText(_boxes[i].text);
      if (t != null && mounted && i < _boxes.length) _change([..._boxes]..[i] = _boxes[i].copyWith(text: t));
    } else if (_tool == _Tool.relabel && _boxes[i].cls != _cls) {
      _change([..._boxes]..[i] = _boxes[i].copyWith(cls: _cls));
    }
  }

  Future<void> _end() async {
    final r = _rect;
    _from = _to = null;
    if (r == null) return setState(() {});
    if (_tool == _Tool.add && r.width >= _minSide && r.height >= _minSide) {
      var text = '';
      if (widget.isText) {
        setState(() {});
        final t = await _askText('');
        if (t == null || !mounted) return;
        text = t;
      }
      _change([..._boxes, Box(cls: _cls, conf: 1, x: r.left, y: r.top, w: r.width, h: r.height, text: text)]);
    } else if (_tool == _Tool.sweep) {
      final keep = [for (final b in _boxes) if (!r.contains(Offset(b.x + b.w / 2, b.y + b.h / 2))) b];
      if (keep.length != _boxes.length) {
        _change(keep);
        return;
      }
    }
    setState(() {});
  }

  @override
  void dispose() {
    _tc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hit = widget.glove ? 64.0 : 48.0;
    final zoom = _tool == _Tool.zoom;
    final draws = _tool == _Tool.add || _tool == _Tool.sweep;
    return Scaffold(
      appBar: AppBar(
        title: Text('${_boxes.length} ${_boxes.length == 1 ? 'box' : 'boxes'}'),
        actions: [
          IconButton(onPressed: _undo.isEmpty ? null : _back, icon: const Icon(Icons.undo), tooltip: 'Undo', constraints: BoxConstraints(minWidth: hit, minHeight: hit)),
          IconButton(onPressed: _redo.isEmpty ? null : _forward, icon: const Icon(Icons.redo), tooltip: 'Redo', constraints: BoxConstraints(minWidth: hit, minHeight: hit)),
        ],
      ),
      body: SafeArea(
        child: Column(children: [
          Expanded(
            child: Container(
              color: Brand.deep,
              child: LayoutBuilder(builder: (context, c) {
                final ratio = widget.width > 0 && widget.height > 0 ? widget.width / widget.height : 4 / 3;
                var w = c.maxWidth, h = w / ratio;
                if (h > c.maxHeight) {
                  h = c.maxHeight;
                  w = h * ratio;
                }
                final size = Size(w, h);
                return Center(
                  child: SizedBox(
                    width: w,
                    height: h,
                    child: Stack(children: [
                      IgnorePointer(
                        ignoring: !zoom,
                        child: InteractiveViewer(
                          transformationController: _tc,
                          minScale: 1,
                          maxScale: 10,
                          child: SizedBox(
                            width: w,
                            height: h,
                            child: Stack(fit: StackFit.expand, children: [
                              Image.file(widget.file, fit: BoxFit.fill, cacheWidth: 1600),
                              CustomPaint(painter: _EditPainter(_boxes, _rect, widget.classes)),
                            ]),
                          ),
                        ),
                      ),
                      if (!zoom)
                        Positioned.fill(
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTapUp: (d) => _tap(_frac(d.localPosition, size)),
                            onPanStart: draws ? (d) => setState(() => _from = _to = _frac(d.localPosition, size)) : null,
                            onPanUpdate: draws ? (d) => setState(() => _to = _frac(d.localPosition, size)) : null,
                            onPanEnd: draws ? (_) => _end() : null,
                          ),
                        ),
                    ]),
                  ),
                );
              }),
            ),
          ),
          Container(
            color: Colors.white,
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (!widget.isText && (_tool == _Tool.add || _tool == _Tool.relabel)) ...[
                SizedBox(
                  height: hit,
                  child: ListView(scrollDirection: Axis.horizontal, children: [
                    for (final k in widget.classes) Padding(padding: const EdgeInsets.only(right: 8), child: ChoiceChip(label: Text(k.replaceAll('_', ' ')), selected: _cls == k, onSelected: (_) => setState(() => _cls = k))),
                  ]),
                ),
                const SizedBox(height: 8),
              ],
              Text(_hint, style: const TextStyle(fontSize: 13, color: Brand.muted)),
              const SizedBox(height: 8),
              Row(children: [
                for (final t in _Tool.values) Expanded(child: _ToolButton(tool: t, on: _tool == t, height: hit, isText: widget.isText, onTap: () => setState(() => _tool = t))),
              ]),
              const SizedBox(height: 10),
              FilledButton(onPressed: () => Navigator.pop(context, _boxes), child: Text(widget.doneLabel)),
            ]),
          ),
        ]),
      ),
    );
  }

  String get _hint => switch (_tool) {
        _Tool.zoom => 'Pinch to zoom and drag to move. Nothing changes in this mode.',
        _Tool.add => widget.isText ? 'Drag a box around one heat number, then type it.' : 'Drag a box around one piece.',
        _Tool.erase => 'Tap a box to remove it.',
        _Tool.sweep => 'Drag over boxes to remove every box whose middle is inside.',
        _Tool.relabel => widget.isText ? 'Tap a box to change what it says.' : 'Pick a class, then tap a box to change it.',
      };
}

class _ToolButton extends StatelessWidget {
  const _ToolButton({required this.tool, required this.on, required this.height, required this.onTap, required this.isText});

  final bool isText;
  final _Tool tool;
  final bool on;
  final double height;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final (icon, label) = switch (tool) {
      _Tool.zoom => (Icons.zoom_in, 'Zoom'),
      _Tool.add => (Icons.add_box_outlined, 'Add'),
      _Tool.erase => (Icons.backspace_outlined, 'Erase'),
      _Tool.sweep => (Icons.gesture, 'Sweep'),
      _Tool.relabel => isText ? (Icons.edit_outlined, 'Text') : (Icons.label_outline, 'Class'),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Material(
        color: on ? Brand.teal : Brand.paper,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: SizedBox(
            height: height + 8,
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(icon, size: 22, color: on ? Colors.white : Brand.ink),
              Text(label, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: on ? Colors.white : Brand.ink)),
            ]),
          ),
        ),
      ),
    );
  }
}

class _EditPainter extends CustomPainter {
  _EditPainter(this.boxes, this.drag, this.classes);

  final List<Box> boxes;
  final Rect? drag;
  final List<String> classes;

  static const _colors = [Brand.mint, Color(0xFFF2C14E), Color(0xFFE88873), Color(0xFF8FB8FF), Color(0xFFC59BFF), Color(0xFFFFFFFF), Color(0xFFB8E986)];

  @override
  void paint(Canvas canvas, Size size) {
    final sw = (size.width / 400).clamp(1.0, 3.0);
    for (final b in boxes) {
      final i = classes.indexOf(b.cls);
      final line = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = sw
        ..color = _colors[(i < 0 ? 0 : i) % _colors.length];
      final r = Rect.fromLTWH(b.x * size.width, b.y * size.height, b.w * size.width, b.h * size.height);
      canvas.drawRect(r, line);
      if (b.text.isNotEmpty) {
        final tp = TextPainter(text: TextSpan(text: b.text, style: TextStyle(color: Colors.white, fontSize: (size.width / 28).clamp(11.0, 18.0), fontWeight: FontWeight.w700)), textDirection: TextDirection.ltr)..layout(maxWidth: size.width);
        final top = r.top - tp.height - 3 < 0 ? r.bottom : r.top - tp.height - 3;
        canvas.drawRect(Rect.fromLTWH(r.left, top, tp.width + 8, tp.height + 3), Paint()..color = Brand.deep.withValues(alpha: 0.85));
        tp.paint(canvas, Offset(r.left + 4, top + 1.5));
      }
    }
    final d = drag;
    if (d != null) {
      final r = Rect.fromLTRB(d.left * size.width, d.top * size.height, d.right * size.width, d.bottom * size.height);
      canvas.drawRect(r, Paint()..color = Colors.white.withValues(alpha: 0.18));
      canvas.drawRect(r, Paint()..style = PaintingStyle.stroke..strokeWidth = sw * 1.4..color = Colors.white);
    }
  }

  @override
  bool shouldRepaint(_EditPainter old) => true;
}
