import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:photo_manager/photo_manager.dart';

import '../brand/theme.dart';
import '../core/cfg.dart';
import 'photo_flow.dart';

/// The phone's photos inside the app. The tester taps many, and the app runs the chosen model on each in turn.
class GalleryScreen extends StatefulWidget {
  const GalleryScreen({super.key, required this.task});

  final TaskCfg task;

  @override
  State<GalleryScreen> createState() => _GalleryScreenState();
}

class _GalleryScreenState extends State<GalleryScreen> {
  static const _page = 90;

  final _scroll = ScrollController();
  final _assets = <AssetEntity>[];
  final _picked = <AssetEntity>[];
  AssetPathEntity? _album;
  PermissionState? _perm;
  bool _loading = true, _more = true, _running = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.extentAfter < 600) unawaited(_next());
    });
    unawaited(_open());
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    setState(() => _loading = true);
    try {
      final p = await PhotoManager.requestPermissionExtend();
      if (!mounted) return;
      _perm = p;
      if (!p.hasAccess) {
        setState(() => _loading = false);
        return;
      }
      final albums = await PhotoManager.getAssetPathList(type: RequestType.image, onlyAll: true);
      _album = albums.firstOrNull;
      _assets.clear();
      _more = _album != null;
      await _next();
    } catch (_) {
      if (mounted) setState(() => _error = 'The gallery did not open.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _next() async {
    final a = _album;
    if (a == null || !_more || _running) return;
    final got = await a.getAssetListPaged(page: _assets.length ~/ _page, size: _page);
    if (!mounted) return;
    setState(() {
      _assets.addAll(got);
      if (got.length < _page) _more = false;
    });
  }

  void _toggle(AssetEntity a) => setState(() => _picked.contains(a) ? _picked.remove(a) : _picked.add(a));

  Future<void> _run() async {
    final queue = [..._picked];
    setState(() {
      _running = true;
      _error = null;
    });
    try {
      for (var i = 0; i < queue.length; i++) {
        final f = await queue[i].file;
        if (f == null || !mounted) continue;
        final end = await answerPhoto(
          context,
          widget.task,
          f,
          capturePath: 'gallery',
          loop: i < queue.length - 1,
          onError: (m) => mounted ? setState(() => _error = m) : null,
        );
        if (end == FlowEnd.stop) break;
      }
    } finally {
      if (mounted) {
        setState(() {
          _running = false;
          _picked.clear();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final denied = _perm != null && !_perm!.hasAccess;
    return Scaffold(
      appBar: AppBar(
        title: Text(_picked.isEmpty ? 'Gallery' : '${_picked.length} selected'),
        actions: [
          if (_perm == PermissionState.limited) TextButton(onPressed: () async => PhotoManager.presentLimited(), child: const Text('Add photos')),
          if (_picked.isNotEmpty) TextButton(onPressed: _running ? null : () => setState(_picked.clear), child: const Text('Clear')),
        ],
      ),
      body: SafeArea(
        child: Column(children: [
          if (_error != null) Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 8), child: Text(_error!, style: const TextStyle(color: Brand.bad))),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : denied
                    ? _Denied(onOpen: PhotoManager.openSetting, onRetry: _open)
                    : _assets.isEmpty
                        ? const Center(child: Text('No photos on this phone.', style: TextStyle(color: Brand.muted)))
                        : GridView.builder(
                            controller: _scroll,
                            padding: const EdgeInsets.all(2),
                            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, mainAxisSpacing: 2, crossAxisSpacing: 2),
                            itemCount: _assets.length,
                            itemBuilder: (_, i) {
                              final a = _assets[i];
                              final n = _picked.indexOf(a);
                              return _Thumb(key: ValueKey(a.id), asset: a, order: n < 0 ? null : n + 1, onTap: _running ? null : () => _toggle(a));
                            },
                          ),
          ),
          if (_picked.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _running ? null : _run,
                  icon: _running ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white)) : const Icon(Icons.play_arrow),
                  label: Text(_running ? 'Working' : 'Test ${_picked.length} ${_picked.length == 1 ? 'photo' : 'photos'}'),
                ),
              ),
            ),
        ]),
      ),
    );
  }
}

class _Thumb extends StatefulWidget {
  const _Thumb({super.key, required this.asset, required this.order, required this.onTap});

  final AssetEntity asset;
  final int? order;
  final VoidCallback? onTap;

  @override
  State<_Thumb> createState() => _ThumbState();
}

class _ThumbState extends State<_Thumb> {
  Uint8List? _bytes;

  @override
  void initState() {
    super.initState();
    widget.asset.thumbnailDataWithSize(const ThumbnailSize.square(260)).then((b) {
      if (mounted) setState(() => _bytes = b);
    });
  }

  @override
  Widget build(BuildContext context) {
    final on = widget.order != null;
    return GestureDetector(
      onTap: widget.onTap,
      child: Stack(fit: StackFit.expand, children: [
        _bytes == null ? const ColoredBox(color: Brand.line) : Image.memory(_bytes!, fit: BoxFit.cover, gaplessPlayback: true),
        if (on) const ColoredBox(color: Color(0x551F4647)),
        Positioned(
          top: 6,
          right: 6,
          child: Container(
            width: 26,
            height: 26,
            alignment: Alignment.center,
            decoration: BoxDecoration(shape: BoxShape.circle, color: on ? Brand.teal : const Color(0x55000000), border: Border.all(color: Colors.white, width: 1.5)),
            child: on ? Text('${widget.order}', style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w800)) : null,
          ),
        ),
      ]),
    );
  }
}

class _Denied extends StatelessWidget {
  const _Denied({required this.onOpen, required this.onRetry});

  final Future<void> Function() onOpen;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.photo_library_outlined, size: 48, color: Brand.muted),
            const SizedBox(height: 12),
            const Text('Allow photo access so the app can show your gallery.', textAlign: TextAlign.center, style: TextStyle(fontSize: 16, height: 1.4)),
            const SizedBox(height: 16),
            FilledButton(onPressed: onOpen, child: const Text('Open Settings')),
            TextButton(onPressed: onRetry, child: const Text('Try again')),
          ]),
        ),
      );
}
