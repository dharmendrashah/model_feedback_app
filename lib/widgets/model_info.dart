import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../brand/theme.dart';
import '../core/cfg.dart';
import '../core/model_store.dart';
import '../screens/models.dart' show mb;
import 'kit.dart';

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

String shortDate(DateTime? d) =>
    d == null ? 'unknown' : '${d.day} ${_months[d.month - 1]} ${d.year}';

/// Every model the phone holds: which one, its state on the phone, when it was released and when it went stable.
/// Both tests show here, and the phone runs all of them with no server.
class ModelInfoList extends StatelessWidget {
  const ModelInfoList({super.key, this.only});

  /// Show the models of this task alone.
  final String? only;

  @override
  Widget build(BuildContext context) {
    final s = context.session;
    return ListenableBuilder(
      listenable: s.models,
      builder: (context, _) {
        final tasks = [
          for (final t in s.config?.tasks ?? const <TaskCfg>[])
            if (only == null || t.id == only) t,
        ];
        final rows = [
          for (final t in tasks)
            for (final m in t.models) _ModelRow(task: t, model: m),
        ];
        if (rows.isEmpty) {
          return const Banner2(
            'No model is set up for you yet. Ask your admin to put one on your cohort.',
            icon: Icons.hourglass_empty,
            color: Brand.muted,
          );
        }
        return Column(
          children: [
            for (var i = 0; i < rows.length; i++) ...[
              if (i > 0) const SizedBox(height: 10),
              rows[i],
            ],
          ],
        );
      },
    );
  }
}

class _ModelRow extends StatelessWidget {
  const _ModelRow({required this.task, required this.model});

  final TaskCfg task;
  final ModelRef model;

  @override
  Widget build(BuildContext context) {
    final store = context.session.models;
    final st = store.stateOf(model);
    final (stateText, stateColor) = switch (st) {
      ModelState.ready => ('On this phone', Brand.good),
      ModelState.downloading => ('Downloading', Brand.warn),
      ModelState.failed => ('Download paused', Brand.bad),
      ModelState.missing => ('Not downloaded', Brand.muted),
    };
    final name = model.name.isEmpty ? model.bundleId : model.name;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Brand.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                task.isText ? Icons.text_fields : Icons.pin_outlined,
                size: 20,
                color: Brand.deep,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  task.isText ? 'Heat number' : 'Count',
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: Brand.muted,
                  ),
                ),
              ),
              Pill(
                model.test ? 'Test' : 'Stable',
                color: model.test ? Brand.warn : Brand.good,
                icon: model.test
                    ? Icons.science_outlined
                    : Icons.verified_outlined,
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            name,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          _Line('Released', shortDate(model.releasedAt)),
          _Line(
            model.test ? 'Put on test' : 'Marked stable',
            shortDate(model.markedAt),
          ),
          _Line('Size', mb(model.bytes)),
          const SizedBox(height: 8),
          Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: stateColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                stateText,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: stateColor,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.label, this.value);

  final String label, value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 2),
    child: Row(
      children: [
        SizedBox(
          width: 108,
          child: Text(
            label,
            style: const TextStyle(fontSize: 13.5, color: Brand.muted),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    ),
  );
}
