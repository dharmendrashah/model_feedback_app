import 'package:material_ui/material_ui.dart';

import '../brand/theme.dart';
import '../ml/prediction.dart';

/// What the reviewer did to the boxes, counted for the server (plan D17). Only numbers leave the phone.
class EditStats {
  int removed = 0, added = 0, drawn = 0, swept = 0, relabelled = 0, retyped = 0, undos = 0;

  Map<String, int> toJson(int secs) => {'secs': secs, 'removed': removed, 'added': added, 'drawn': drawn, 'swept': swept, 'relabelled': relabelled, 'retyped': retyped, 'undos': undos};

  void note(String kind, int n) {
    switch (kind) {
      case 'removed':
        removed += n;
      case 'added':
        added += n;
      case 'drawn':
        drawn += n;
      case 'swept':
        swept += n;
      case 'relabelled':
        relabelled += n;
      case 'retyped':
        retyped += n;
    }
  }
}

Future<bool> askDiscard(BuildContext context) async =>
    await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Throw away your changes?'),
        actions: [TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Keep editing')), FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Throw away'))],
      ),
    ) ??
    false;

String nice(String k) => k.isEmpty ? k : '${k[0].toUpperCase()}${k.substring(1).replaceAll('_', ' ')}';

/// The boxes of one photo while a reviewer edits them. The history, the class of the load and the stats live here,
/// so the Review screen and the standalone editor share one set of rules.
class BoxEdit extends ChangeNotifier {
  BoxEdit({required List<Box> start, required this.classes, this.isText = false})
      : start = List.of(start),
        _boxes = List.of(start) {
    cls = _commonClass();
  }

  final List<Box> start;
  final List<String> classes;
  final bool isText;
  final stats = EditStats();
  final _opened = DateTime.now();
  final _undo = <List<Box>>[];
  final _redo = <List<Box>>[];
  List<Box> _boxes;
  late String cls;
  List<Box>? _sweepBase;
  Set<int>? _twinCache;

  List<Box> get boxes => _boxes;
  bool get dirty => _undo.isNotEmpty;
  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;
  int get secs => DateTime.now().difference(_opened).inSeconds.clamp(0, 86400);
  Map<String, int> get statsJson => stats.toJson(secs);

  String _commonClass() {
    final by = <String, int>{};
    for (final b in start) {
      by[b.cls] = (by[b.cls] ?? 0) + 1;
    }
    if (by.isNotEmpty) return (by.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).first.key;
    return classes.firstOrNull ?? 'billet';
  }

  /// Boxes that differ from the load class.
  int get others => _boxes.where((b) => b.cls != cls).length;

  /// Boxes that cover mostly the same spot are probably one piece counted twice.
  Set<int> get twins => _twinCache ??= _findTwins();

  Set<int> _findTwins() {
    final out = <int>{};
    for (var i = 0; i < _boxes.length; i++) {
      for (var j = i + 1; j < _boxes.length; j++) {
        if (_iou(_boxes[i], _boxes[j]) > 0.5) out..add(i)..add(j);
      }
    }
    return out;
  }

  static double _iou(Box a, Box b) {
    final w = (a.right < b.right ? a.right : b.right) - (a.x > b.x ? a.x : b.x);
    final h = (a.bottom < b.bottom ? a.bottom : b.bottom) - (a.y > b.y ? a.y : b.y);
    if (w <= 0 || h <= 0) return 0;
    final inter = w * h;
    return inter / (a.w * a.h + b.w * b.h - inter);
  }

  void _set(List<Box> next) {
    _boxes = next;
    _twinCache = null;
    notifyListeners();
  }

  /// One edit on the history. [kind] names what it was, for the stats.
  void change(List<Box> next, String kind, {int n = 1}) {
    _undo.add(_boxes);
    _redo.clear();
    stats.note(kind, n);
    _set(next);
  }

  void undo() {
    if (_undo.isEmpty) return;
    _redo.add(_boxes);
    stats.undos++;
    _set(_undo.removeLast());
  }

  void redo() {
    if (_redo.isEmpty) return;
    _undo.add(_boxes);
    _set(_redo.removeLast());
  }

  /// A sweep removes boxes as the finger moves and joins the history as one edit when it ends.
  void sweepStart() => _sweepBase = _boxes;

  void sweepSet(List<Box> next) => _set(next);

  bool sweepEnd() {
    final base = _sweepBase;
    _sweepBase = null;
    if (base == null || base.length == _boxes.length) return false;
    _undo.add(base);
    _redo.clear();
    stats.note('swept', base.length - _boxes.length);
    notifyListeners();
    return true;
  }

  /// Sets the class of every box and of the boxes that follow.
  void setLoadClass(String k) {
    cls = k;
    change([for (final b in _boxes) b.cls == k ? b : b.copyWith(cls: k)], 'relabelled', n: _boxes.where((b) => b.cls != k).length);
  }
}

Future<String?> pickClass(BuildContext context, List<String> classes, String current, String title) => showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
            const SizedBox(height: 12),
            Wrap(spacing: 10, runSpacing: 10, children: [
              for (final k in classes)
                ChoiceChip(
                  label: Text(nice(k), style: const TextStyle(fontSize: 16)),
                  selected: k == current,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
                  onSelected: (_) => Navigator.pop(c, k),
                ),
            ]),
          ]),
        ),
      ),
    );

/// The class of the load next to the count. A tap changes the class of every box.
class ClassChip extends StatelessWidget {
  const ClassChip({super.key, required this.label, required this.extra, required this.onTap});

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
