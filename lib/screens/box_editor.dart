import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../brand/theme.dart';
import '../ml/prediction.dart';
import 'box_canvas.dart';
import 'box_edit.dart';

/// The editor on its own screen, for a correction made after the answer (Result). Review edits the same canvas in place.
/// The top bar shows the class of the load, which the model chose, and the piece count. Tap the class to change every box.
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
  late final BoxEdit _e = BoxEdit(start: widget.start, classes: widget.classes, isText: widget.isText);

  Future<void> _classOfLoad() async {
    final k = await pickClass(context, _e.classes, _e.cls, 'What is on this load?');
    if (k != null && mounted) _e.setLoadClass(k);
  }

  @override
  void dispose() {
    _e.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hit = widget.glove ? 64.0 : 52.0;
    return ListenableBuilder(
      listenable: _e,
      builder: (context, _) => PopScope(
        canPop: !_e.dirty,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          askDiscard(context).then((ok) {
            if (ok && context.mounted) Navigator.pop(context);
          });
        },
        child: Scaffold(
          backgroundColor: Brand.deep,
          appBar: AppBar(
            backgroundColor: Brand.deep,
            foregroundColor: Colors.white,
            title: Row(children: [
              Text('${_e.boxes.length}', style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, fontFeatures: [FontFeature.tabularFigures()])),
              const SizedBox(width: 10),
              Flexible(child: ClassChip(label: widget.isText ? 'Heat number' : nice(_e.cls), extra: _e.others, onTap: widget.isText || widget.classes.length < 2 ? null : _classOfLoad)),
            ]),
            actions: [
              IconButton(onPressed: _e.canUndo ? _e.undo : null, icon: const Icon(Icons.undo), tooltip: 'Undo', constraints: BoxConstraints(minWidth: hit, minHeight: hit)),
              IconButton(onPressed: _e.canRedo ? _e.redo : null, icon: const Icon(Icons.redo), tooltip: 'Redo', constraints: BoxConstraints(minWidth: hit, minHeight: hit)),
            ],
          ),
          body: SafeArea(
            child: Column(children: [
              Expanded(child: BoxCanvas(edit: _e, file: widget.file, width: widget.width, height: widget.height, glove: widget.glove)),
              Container(
                color: Brand.deep,
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(editHint(widget.isText), textAlign: TextAlign.center, style: const TextStyle(fontSize: 12.5, height: 1.35, color: Colors.white70)),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    height: hit + 4,
                    child: FilledButton(
                      onPressed: () => Navigator.pop(context, _e.boxes),
                      style: FilledButton.styleFrom(backgroundColor: Brand.mint, foregroundColor: Brand.ink, textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                      child: Text(widget.doneLabel),
                    ),
                  ),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

String editHint(bool isText) => isText
    ? 'Tap a box to change what it says. Drag to draw a box around a number.\nSwipe across boxes to erase them. Pinch to zoom.'
    : 'Tap a box to remove it. Tap empty space to add one. Drag to draw a box.\nSwipe across boxes to erase them. Hold a box to change its class. Pinch to zoom.\nOrange boxes overlap: tap one to drop the extra.';
