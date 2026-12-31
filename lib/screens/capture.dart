import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sentry_flutter/sentry_flutter.dart' hide Scope;

import '../app.dart';
import '../brand/theme.dart';
import '../core/cfg.dart';
import '../core/model_store.dart';
import '../ml/engine.dart';
import '../ml/frame.dart';
import '../ml/prediction.dart';
import '../ml/raster.dart';
import '../widgets/photo.dart';
import 'gallery.dart';
import 'photo_flow.dart';

/// The camera inside the app. The tester picks the model on top, sees the model's boxes on the live picture,
/// taps the shutter, answers, and lands on the camera again. The gallery opens from the corner.
class CaptureScreen extends StatefulWidget {
  const CaptureScreen({super.key});

  @override
  State<CaptureScreen> createState() => _CaptureScreenState();
}

class _CaptureScreenState extends State<CaptureScreen> with WidgetsBindingObserver {
  static const _every = Duration(milliseconds: 350);

  CameraController? _cam;
  CameraDescription? _desc;
  String? _problem;
  bool _starting = false, _busy = false, _live = true, _inferring = false, _torch = false;
  DateTime _last = DateTime(2000);
  Prediction? _pred;
  String? _predKey;
  int? _liveMs;
  String? _error;
  final _picker = ImagePicker();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _live = context.getInheritedWidgetOfExactType<Scope>()!.session.prefs.getBool('live_boxes') ?? true;
    unawaited(_start());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    final c = _cam;
    _cam = null;
    if (c != null) unawaited(_close(c));
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive || state == AppLifecycleState.paused) {
      final c = _cam;
      if (c == null) return;
      _cam = null;
      unawaited(_close(c));
      if (mounted) setState(() => _pred = null);
    } else if (state == AppLifecycleState.resumed && _cam == null && !_busy) {
      unawaited(_start());
    }
  }

  Future<void> _close(CameraController c) async {
    try {
      if (c.value.isStreamingImages) await c.stopImageStream();
    } catch (_) {}
    try {
      await c.dispose();
    } catch (_) {}
  }

  Future<void> _start() async {
    if (_starting || _cam != null) return;
    _starting = true;
    try {
      final all = await availableCameras();
      final desc = all.where((d) => d.lensDirection == CameraLensDirection.back).firstOrNull ?? all.firstOrNull;
      if (desc == null) {
        _fail('This phone has no camera the app can use.');
        return;
      }
      final c = CameraController(
        desc,
        ResolutionPreset.veryHigh,
        enableAudio: false,
        imageFormatGroup: Platform.isIOS ? ImageFormatGroup.bgra8888 : ImageFormatGroup.yuv420,
      );
      await c.initialize();
      await c.lockCaptureOrientation(DeviceOrientation.portraitUp);
      await c.setFlashMode(_torch ? FlashMode.torch : FlashMode.off);
      if (!mounted) {
        await c.dispose();
        return;
      }
      setState(() {
        _cam = c;
        _desc = desc;
        _problem = null;
      });
      _stream();
    } on CameraException catch (e) {
      final denied = e.code.toLowerCase().contains('denied') || e.code.toLowerCase().contains('restricted');
      _fail(denied ? 'The camera is blocked. Allow the camera for this app in Settings, then come back.' : 'The camera did not open (${e.code}).');
    } catch (e, st) {
      unawaited(Sentry.captureException(e, stackTrace: st));
      _fail('The camera did not open.');
    } finally {
      _starting = false;
    }
  }

  void _fail(String m) {
    if (mounted) setState(() => _problem = m);
  }

  // ----- the live picture

  TaskCfg? get _task {
    final tasks = context.session.config?.tasks ?? const <TaskCfg>[];
    if (tasks.isEmpty) return null;
    final saved = context.session.prefs.getString('last_task');
    return tasks.where((t) => t.id == saved).firstOrNull ?? tasks.first;
  }

  /// The model the live picture runs: the test model when the phone holds one, else the stable one, and only when it is ready.
  ModelRef? _liveModel(TaskCfg t) {
    final s = context.session;
    if (t.isText) return context.repo.countModel();
    final ready = [for (final m in s.modelsFor(t)) if (s.models.stateOf(m) == ModelState.ready) m];
    return ready.where((m) => m.test).firstOrNull ?? ready.firstOrNull;
  }

  void _stream() {
    final c = _cam;
    if (c == null || !_live || !c.value.isInitialized || c.value.isStreamingImages) return;
    c.startImageStream(_onFrame).catchError((Object e, StackTrace st) {
      unawaited(Sentry.captureException(e, stackTrace: st));
    });
  }

  Future<void> _unstream() async {
    final c = _cam;
    if (c != null && c.value.isStreamingImages) {
      try {
        await c.stopImageStream();
      } catch (_) {}
    }
  }

  void _onFrame(CameraImage img) {
    if (_inferring || _busy || !mounted) return;
    final now = DateTime.now();
    if (now.difference(_last) < _every) return;
    final t = _task;
    final desc = _desc;
    if (t == null || desc == null) return;
    final m = _liveModel(t);
    if (m == null) return;
    _last = now;
    _inferring = true;
    final bgra = img.format.group == ImageFormatGroup.bgra8888;
    final raster = frameToRaster(
      width: img.width,
      height: img.height,
      planes: [for (final p in img.planes) FramePlane(p.bytes, p.bytesPerRow, p.bytesPerPixel ?? 1)],
      bgra: bgra,
      rotation: uprightTurn(img.width, img.height, desc.sensorOrientation),
    );
    unawaited(_infer(m, t.id, raster));
  }

  Future<void> _infer(ModelRef m, String taskId, Raster raster) async {
    try {
      final Engine? e = await context.session.models.engine(m);
      if (e == null || !mounted) return;
      final t0 = DateTime.now();
      final p = await e.run(raster);
      if (!mounted || _busy || _task?.id != taskId) return;
      setState(() {
        _pred = p;
        _predKey = m.key;
        _liveMs = DateTime.now().difference(t0).inMilliseconds;
      });
    } catch (e, st) {
      unawaited(Sentry.captureException(e, stackTrace: st, hint: Hint.withMap({'where': 'live'})));
    } finally {
      _inferring = false;
    }
  }

  // ----- actions

  Future<void> _shoot() async {
    final c = _cam, t = _task;
    if (_busy || c == null || t == null || !c.value.isInitialized || c.value.isTakingPicture) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _unstream();
      final x = await c.takePicture();
      if (!mounted) return;
      await answerPhoto(context, t, File(x.path), capturePath: 'camera', loop: true, onBusy: (b) => mounted ? setState(() => _busy = b) : null, onError: (m) => mounted ? setState(() => _error = m) : null);
    } on CameraException catch (e) {
      if (mounted) setState(() => _error = 'The photo did not save (${e.code}).');
    } catch (e, st) {
      unawaited(Sentry.captureException(e, stackTrace: st));
      if (mounted) setState(() => _error = 'The photo did not save.');
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _pred = null;
        });
        _stream();
      }
    }
  }

  Future<void> _phoneCamera() async {
    final t = _task;
    if (t == null || _busy) return;
    await _unstream();
    try {
      final f = await _picker.pickImage(source: ImageSource.camera, requestFullMetadata: true);
      if (f == null || !mounted) return;
      await answerPhoto(context, t, File(f.path), capturePath: 'camera', loop: true, onBusy: (b) => mounted ? setState(() => _busy = b) : null, onError: (m) => mounted ? setState(() => _error = m) : null);
    } catch (_) {
      if (mounted) setState(() => _error = 'The phone camera did not open.');
    } finally {
      if (mounted) {
        setState(() => _pred = null);
        _stream();
      }
    }
  }

  Future<void> _gallery() async {
    final t = _task;
    if (t == null || _busy) return;
    await _unstream();
    if (!mounted) return;
    await Navigator.push<void>(context, MaterialPageRoute<void>(builder: (_) => GalleryScreen(task: t)));
    if (mounted) {
      setState(() => _pred = null);
      _stream();
    }
  }

  Future<void> _toggleTorch() async {
    final c = _cam;
    if (c == null) return;
    final next = !_torch;
    try {
      await c.setFlashMode(next ? FlashMode.torch : FlashMode.off);
      setState(() => _torch = next);
    } catch (_) {}
  }

  void _toggleLive() {
    final on = !_live;
    context.session.prefs.setBool('live_boxes', on);
    setState(() {
      _live = on;
      _pred = null;
    });
    if (on) {
      _stream();
    } else {
      unawaited(_unstream());
    }
  }

  void _choose(TaskCfg t) {
    if (t.id == _task?.id) return;
    context.session.prefs.setString('last_task', t.id);
    setState(() {
      _pred = null;
      _error = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = context.session;
    return ListenableBuilder(
      listenable: s.models,
      builder: (context, _) {
        final tasks = s.config?.tasks ?? const <TaskCfg>[];
        final t = _task;
        final ready = t != null && _liveModel(t) != null;
        final c = _cam;
        final showing = _pred != null && _live && ready && _predKey == _liveModel(t)?.key;
        return Scaffold(
          backgroundColor: Colors.black,
          body: Stack(fit: StackFit.expand, children: [
            Positioned.fill(child: _preview(c, showing, t)),
            SafeArea(
              child: Column(children: [
                _top(tasks, t),
                const Spacer(),
                if (_error != null) _note(_error!, Brand.bad, Icons.error_outline),
                if (t != null && !ready) _note(s.modelsFor(t).isEmpty ? 'No model is set up for this test yet.' : 'The model is still downloading. The shutter opens when it is ready.', Brand.warn, Icons.download_outlined),
                if (showing) _liveChip(t),
                _bottom(ready && c != null && !_busy),
              ]),
            ),
          ]),
        );
      },
    );
  }

  Widget _preview(CameraController? c, bool showing, TaskCfg? t) {
    if (_problem != null) {
      return Center(child: Padding(padding: const EdgeInsets.all(32), child: Text(_problem!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 16, height: 1.4))));
    }
    if (c == null || !c.value.isInitialized) return const Center(child: CircularProgressIndicator(color: Brand.mint));
    final ratio = 1 / c.value.aspectRatio;
    return Center(
      child: AspectRatio(
        aspectRatio: ratio,
        child: Stack(fit: StackFit.expand, children: [
          CameraPreview(c),
          if (showing)
            BoxOverlay(boxes: _pred!.boxes, labels: _pred!.isText ? _pred!.texts : const []),
          if (_busy) const ColoredBox(color: Color(0x66000000), child: Center(child: CircularProgressIndicator(color: Brand.mint))),
        ]),
      ),
    );
  }

  Widget _top(List<TaskCfg> tasks, TaskCfg? t) {
    final s = context.session;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
      child: Row(children: [
        IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close, color: Colors.white), tooltip: 'Close'),
        Expanded(
          child: Center(
            child: Wrap(spacing: 8, children: [
              for (final k in tasks)
                ChoiceChip(
                  selected: k.id == t?.id,
                  showCheckmark: false,
                  onSelected: _busy ? null : (_) => _choose(k),
                  avatar: Icon(k.isText ? Icons.text_fields : Icons.pin_outlined, size: 18, color: k.id == t?.id ? Brand.deep : Colors.white),
                  label: Text(k.isText ? 'Heat number' : 'Count'),
                  labelStyle: TextStyle(fontWeight: FontWeight.w700, color: k.id == t?.id ? Brand.deep : Colors.white),
                  backgroundColor: const Color(0x55000000),
                  selectedColor: Brand.mint,
                  side: BorderSide(color: s.modelsFor(k).any((m) => s.models.stateOf(m) == ModelState.ready) ? Brand.mint : Colors.white38),
                ),
            ]),
          ),
        ),
        IconButton(onPressed: _toggleLive, icon: Icon(_live ? Icons.crop_free : Icons.hide_image_outlined, color: _live ? Brand.mint : Colors.white), tooltip: _live ? 'Live boxes on' : 'Live boxes off'),
        IconButton(onPressed: _toggleTorch, icon: Icon(_torch ? Icons.flash_on : Icons.flash_off, color: _torch ? Brand.mint : Colors.white), tooltip: 'Light'),
      ]),
    );
  }

  Widget _note(String text, Color color, IconData icon) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: color.withValues(alpha: 0.9), borderRadius: BorderRadius.circular(12)),
          child: Row(children: [Icon(icon, color: Colors.white, size: 20), const SizedBox(width: 10), Expanded(child: Text(text, style: const TextStyle(color: Colors.white, fontSize: 14)))]),
        ),
      );

  Widget _liveChip(TaskCfg t) {
    final p = _pred!;
    final what = '${p.count} ${t.isText ? 'pieces to read' : 'found'}';
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(color: const Color(0xAA000000), borderRadius: BorderRadius.circular(99)),
        child: Text('Preview: $what${_liveMs == null ? '' : ' (${_liveMs}ms)'}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 14)),
      ),
    );
  }

  Widget _bottom(bool canShoot) => Container(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 20),
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          _Side(icon: Icons.photo_library_outlined, label: 'Gallery', onTap: _busy ? null : _gallery),
          GestureDetector(
            onTap: canShoot ? _shoot : null,
            child: Semantics(
              button: true,
              label: 'Take photo',
              child: AnimatedOpacity(
                opacity: canShoot ? 1 : 0.4,
                duration: const Duration(milliseconds: 150),
                child: Container(
                  width: 82,
                  height: 82,
                  padding: const EdgeInsets.all(5),
                  decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 4)),
                  child: const DecoratedBox(decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white)),
                ),
              ),
            ),
          ),
          _Side(icon: Icons.camera_alt_outlined, label: 'Phone camera', onTap: _busy ? null : _phoneCamera),
        ]),
      );
}

class _Side extends StatelessWidget {
  const _Side({required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 84,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, color: onTap == null ? Colors.white38 : Colors.white, size: 30),
              const SizedBox(height: 4),
              Text(label, textAlign: TextAlign.center, style: TextStyle(color: onTap == null ? Colors.white38 : Colors.white, fontSize: 12.5, fontWeight: FontWeight.w600)),
            ]),
          ),
        ),
      );
}
