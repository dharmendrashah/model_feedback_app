import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../brand/theme.dart';
import '../core/cfg.dart';
import '../core/model_store.dart';
import '../widgets/kit.dart';

String mb(int b) => b >= 1048576 ? '${(b / 1048576).toStringAsFixed(1)} MB' : '${(b / 1024).ceil()} KB';

class ModelsScreen extends StatelessWidget {
  const ModelsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.session;
    return Scaffold(
      appBar: AppBar(title: const Text('Models')),
      body: ListenableBuilder(
        listenable: Listenable.merge([s, s.models]),
        builder: (context, _) {
          final tasks = s.config?.tasks ?? const <TaskCfg>[];
          final any = tasks.any((t) => t.models.isNotEmpty);
          return ListView(padding: const EdgeInsets.all(20), children: [
            const Text('The model runs on your phone, so the photo gives a result with no signal. The server checks it again.', style: TextStyle(color: Brand.muted, height: 1.4)),
            const SizedBox(height: 16),
            if (!any) const Banner2('No model is ready for download. The server counts your photos until one is.', icon: Icons.cloud_outlined),
            for (final t in tasks)
              for (final m in t.models) ...[_ModelCard(task: t, model: m), const SizedBox(height: 12)],
            const SizedBox(height: 6),
            SwitchListTile(
              value: s.mobileData,
              onChanged: s.setMobileData,
              title: const Text('Download on mobile data', style: TextStyle(fontWeight: FontWeight.w600)),
              contentPadding: const EdgeInsets.symmetric(horizontal: 4),
            ),
          ]);
        },
      ),
    );
  }
}

class _ModelCard extends StatelessWidget {
  const _ModelCard({required this.task, required this.model});

  final TaskCfg task;
  final ModelRef model;

  @override
  Widget build(BuildContext context) {
    final store = context.session.models;
    final st = store.stateOf(model);
    final denied = task.denyModels.contains(context.session.deviceModel) || !task.deviceEnabled;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(task.title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800))),
            if (model.test) const Pill('Test model', color: Brand.warn),
          ]),
          const SizedBox(height: 4),
          Text('${mb(model.bytes)}  ·  ${model.format == 'onnx_pack' ? 'detector and reader' : 'detector'}  ·  input ${model.manifest.imgsz == 640 && task.isText ? '${model.manifest.readerH}x${model.manifest.readerW}' : '${model.manifest.imgsz}'}', style: const TextStyle(fontSize: 13, color: Brand.muted)),
          const SizedBox(height: 12),
          if (denied)
            const Banner2('The server keeps this model off this phone. The server counts your photos.', icon: Icons.cloud_outlined)
          else if (st == ModelState.downloading) ...[
            ClipRRect(borderRadius: BorderRadius.circular(99), child: LinearProgressIndicator(value: store.progressOf(model) == 0 ? null : store.progressOf(model), minHeight: 8, backgroundColor: Brand.line, color: Brand.teal)),
            const SizedBox(height: 6),
            const Text('Downloading', style: TextStyle(fontSize: 13, color: Brand.muted)),
          ] else if (st == ModelState.ready)
            Row(children: [
              const Pill('Ready', color: Brand.good, icon: Icons.check_circle_outline),
              const Spacer(),
              TextButton(onPressed: () => store.remove(model), child: const Text('Delete')),
            ])
          else ...[
            if (st == ModelState.failed) ...[Banner2(store.errorOf(model) ?? 'Model download paused.', color: Brand.bad, icon: Icons.error_outline), const SizedBox(height: 10)],
            OutlinedButton.icon(onPressed: () => store.download(model), icon: const Icon(Icons.download), label: Text(st == ModelState.failed ? 'Try again' : 'Download')),
          ],
        ]),
      ),
    );
  }
}
