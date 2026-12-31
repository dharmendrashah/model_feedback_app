import '../ml/manifest.dart';
import 'flag.dart';

String _en(dynamic v) => v is Map ? '${v['en'] ?? v.values.firstOrNull ?? ''}' : '${v ?? ''}';

/// One model the phone can load: a bundle's device file with the settings to run it.
class ModelRef {
  const ModelRef({required this.bundleId, required this.artefactId, required this.format, required this.sha256, required this.bytes, required this.manifest, required this.test, this.name = '', this.releasedAt, this.markedAt});

  final String bundleId, artefactId, format, sha256;
  final int bytes;
  final ModelManifest manifest;
  final bool test;
  /// The bundle name, when the model was released, and when the admin put it on this channel (marked it stable or for test).
  final String name;
  final DateTime? releasedAt, markedAt;

  String get key => artefactId;
}

class TaskCfg {
  const TaskCfg({
    required this.id,
    required this.isText,
    required this.classes,
    required this.maxPhotos,
    required this.guide,
    required this.reasons,
    required this.reasonLabels,
    required this.minSharpness,
    required this.minBrightness,
    required this.sharpnessScale,
    required this.runOptions,
    required this.reviewCeiling,
    required this.trainingCeiling,
    required this.deviceEnabled,
    required this.denyModels,
    required this.models,
    this.flag,
  });

  final String id;
  final bool isText;
  final List<String> classes;
  final int maxPhotos;
  final String guide;
  final List<String> reasons;
  final Map<String, String> reasonLabels;
  final double minSharpness, minBrightness, sharpnessScale;
  final List<String> runOptions;
  final bool reviewCeiling, trainingCeiling;
  final bool deviceEnabled;
  final List<String> denyModels;
  final List<ModelRef> models;
  final FlagCfg? flag;

  String get title => switch (id) {
        'count' => 'Count',
        'ocr_heat_number' => 'OCR heat number',
        _ => id.replaceAll('_', ' '),
      };

  String get blurb => isText ? 'Read the handwritten heat number' : 'Count billets, rounds, blooms, rebar, coils and cold DRI';

  ModelRef? get stable => models.where((m) => !m.test).firstOrNull;
  ModelRef? get test => models.where((m) => m.test).firstOrNull;

  factory TaskCfg.fromJson(Map<String, dynamic> j) {
    final retake = Map<String, dynamic>.from(j['retake'] as Map? ?? const {});
    final labels = <String, String>{};
    ((j['reason_labels'] as Map?) ?? const {}).forEach((k, v) => labels['$k'] = _en(v));
    final ceil = Map<String, dynamic>.from(j['consent_ceiling'] as Map? ?? const {});
    final dev = Map<String, dynamic>.from(j['device'] as Map? ?? const {});
    final models = <ModelRef>[];
    ModelRef? one(String p, bool test) {
      final aid = dev['${p}artefact_id'] ?? dev['${p}artefact_id'];
      if (aid == null) return null;
      return ModelRef(
        bundleId: '${dev['${p}bundle_id']}',
        artefactId: '$aid',
        format: '${dev['${p}format'] ?? 'onnx'}',
        sha256: '${dev['${p}sha256']}',
        bytes: (dev['${p}bytes'] as num?)?.toInt() ?? 0,
        manifest: ModelManifest.fromJson(Map<String, dynamic>.from(dev['${p}manifest'] as Map? ?? const {})),
        test: test,
        name: '${dev['${p}name'] ?? ''}',
        releasedAt: DateTime.tryParse('${dev['${p}released_at'] ?? ''}')?.toLocal(),
        markedAt: DateTime.tryParse('${dev['${p}marked_at'] ?? ''}')?.toLocal(),
      );
    }

    final s = one('', false), t = one('test_', true);
    if (s != null) models.add(s);
    if (t != null) models.add(t);
    return TaskCfg(
      id: '${j['id']}',
      isText: j['result_type'] == 'text_reads',
      classes: ((j['classes'] as List?) ?? const []).map((e) => '$e').toList(),
      maxPhotos: (j['max_photos'] as num?)?.toInt() ?? 1,
      guide: _en(((j['capture_guide'] as Map?) ?? const {})),
      reasons: ((j['reasons'] as List?) ?? const []).map((e) => '$e').toList(),
      reasonLabels: labels,
      minSharpness: (retake['min_sharpness'] as num?)?.toDouble() ?? 0.35,
      minBrightness: (retake['min_brightness'] as num?)?.toDouble() ?? 0.25,
      sharpnessScale: (retake['sharpness_scale'] as num?)?.toDouble() ?? 150,
      runOptions: ((j['run_options'] as List?) ?? const ['stable']).map((e) => '$e').toList(),
      reviewCeiling: ceil['review'] != false,
      trainingCeiling: ceil['training'] == true,
      deviceEnabled: dev['enabled'] == true,
      denyModels: ((dev['deny_models'] as List?) ?? const []).map((e) => '$e').toList(),
      models: models,
      flag: j['flag'] is Map ? FlagCfg.fromJson(Map<String, dynamic>.from(j['flag'] as Map)) : null,
    );
  }
}

class Mission {
  const Mission({required this.id, required this.task, required this.title, required this.target, required this.doneMine, required this.doneTotal});

  final String id, task, title;
  final int target, doneMine, doneTotal;

  factory Mission.fromJson(Map<String, dynamic> j) => Mission(
        id: '${j['id']}',
        task: '${j['task']}',
        title: '${j['title'] ?? ''}',
        target: (j['target'] as num?)?.toInt() ?? 0,
        doneMine: (j['done_mine'] as num?)?.toInt() ?? 0,
        doneTotal: (j['done_total'] as num?)?.toInt() ?? 0,
      );
}

class AppConfig {
  const AppConfig({required this.tasks, required this.missions, required this.blindRate, required this.minAppVersion, this.updateUrl, this.banner, required this.fetchedAt});

  final List<TaskCfg> tasks;
  final List<Mission> missions;
  final double blindRate;
  final String minAppVersion;
  final String? updateUrl;
  final String? banner;
  final DateTime fetchedAt;

  TaskCfg? task(String id) => tasks.where((t) => t.id == id).firstOrNull;

  factory AppConfig.fromJson(Map<String, dynamic> j) => AppConfig(
        tasks: ((j['tasks'] as List?) ?? const []).map((e) => TaskCfg.fromJson(Map<String, dynamic>.from(e as Map))).toList(),
        missions: ((j['missions'] as List?) ?? const []).map((e) => Mission.fromJson(Map<String, dynamic>.from(e as Map))).toList(),
        blindRate: (j['blind_rate'] as num?)?.toDouble() ?? 0,
        minAppVersion: '${j['min_app_version'] ?? '0'}',
        updateUrl: (j['update_url'] as String?)?.isEmpty ?? true ? null : j['update_url'] as String,
        banner: j['banner'] == null ? null : _en(j['banner']),
        fetchedAt: DateTime.now(),
      );
}
