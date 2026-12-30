import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import 'api.dart';
import 'cfg.dart';
import 'env.dart';
import 'local.dart';
import 'model_store.dart';
import 'updater.dart';

enum Phase { loading, enrol, consent, ready, revoked, update }

const _alphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';

/// The invite code alphabet has 32 characters, so a typed code is 10 of them.
bool looksTyped(String raw) {
  final c = raw.trim().toUpperCase().replaceAll('-', '').replaceAll(' ', '');
  return c.length == 10 && c.split('').every(_alphabet.contains);
}

/// Who this phone is to the server, what the server told it to do, and how the tester set the app up.
class Session extends ChangeNotifier {
  Session._(this.prefs, this.secure, this.local, this.api, this.appVersion, this.deviceModel, this.osVersion);

  final SharedPreferences prefs;
  final FlutterSecureStorage secure;
  final LocalStore local;
  final Api api;
  final String appVersion, deviceModel, osVersion;
  late final ModelStore models = ModelStore(api, local);
  late final Updater updater = Updater(appVersion);

  Phase phase = Phase.loading;
  AppConfig? config;
  String? configNote;
  String? revokedReason;
  String? _updateUrl;

  String? get updateUrl => _updateUrl ?? config?.updateUrl ?? (Env.updateUrl.isEmpty ? null : Env.updateUrl);

  static Future<Session> start() async {
    final prefs = await SharedPreferences.getInstance();
    const secure = FlutterSecureStorage();
    final local = await LocalStore.open();
    final info = await PackageInfo.fromPlatform();
    var model = 'unknown', os = 'unknown';
    try {
      final d = DeviceInfoPlugin();
      if (Platform.isAndroid) {
        final a = await d.androidInfo;
        model = '${a.manufacturer} ${a.model}';
        os = 'Android ${a.version.release}';
      } else if (Platform.isIOS) {
        final i = await d.iosInfo;
        model = i.utsname.machine;
        os = 'iOS ${i.systemVersion}';
      }
    } catch (_) {}
    late final Session s;
    final api = Api(
      appVersion: info.version,
      onTokens: (t) => s._saveTokens(t),
      onSignedOut: () => s._signedOut(),
      onTooOld: (u) => s._tooOld(u),
    );
    s = Session._(prefs, secure, local, api, info.version, model, os);
    await s._restore();
    unawaited(s.updater.check());
    return s;
  }

  // ----- settings

  bool get glove => prefs.getBool('glove') ?? false;

  /// The gesture hint shows under the photo until the reviewer has answered a few photos.
  bool get editHintDue => (prefs.getInt('answers') ?? 0) < 10;

  Future<void> countAnswer() => prefs.setInt('answers', (prefs.getInt('answers') ?? 0) + 1);
  bool get mobileData => prefs.getBool('mobile_data') ?? true;
  bool get reviewConsent => prefs.getBool('consent_review') ?? false;
  bool get trainingConsent => prefs.getBool('consent_training') ?? false;
  bool get consentDone => prefs.getBool('consent_done') ?? false;

  /// A mission is done for the tester when the cohort reached the target and this phone added to it. The survey comes once per mission.
  List<Mission> get surveysDue => [
        for (final m in config?.missions ?? const <Mission>[])
          if (m.target > 0 && m.doneTotal >= m.target && m.doneMine > 0 && !(prefs.getBool('survey_${m.id}') ?? false)) m,
      ];

  Future<void> sendSurvey(Mission m, Map<String, dynamic> answers) async {
    await api.clientEvent('survey', answers, missionId: m.id);
    await prefs.setBool('survey_${m.id}', true);
    notifyListeners();
  }

  Future<void> setGlove(bool v) async {
    await prefs.setBool('glove', v);
    notifyListeners();
  }

  Future<void> setMobileData(bool v) async {
    await prefs.setBool('mobile_data', v);
    notifyListeners();
  }

  Future<void> setConsent(bool review, bool training) async {
    await prefs.setBool('consent_review', review);
    await prefs.setBool('consent_training', review && training);
    await prefs.setBool('consent_done', true);
    if (phase == Phase.consent) phase = Phase.ready;
    notifyListeners();
  }

  // ----- tokens

  Future<void> _saveTokens(Tokens t) async {
    await secure.write(key: 'tokens', value: jsonEncode({'a': t.access, 'r': t.refresh, 'e': t.expiresAt.toIso8601String()}));
  }

  Future<void> _restore() async {
    final raw = await secure.read(key: 'tokens');
    if (raw != null) {
      try {
        final j = jsonDecode(raw) as Map;
        api.tokens = Tokens('${j['a']}', '${j['r']}', DateTime.parse('${j['e']}'));
      } catch (_) {}
    }
    final cached = await _readConfig();
    if (cached != null) config = cached;
    phase = api.tokens == null ? Phase.enrol : (consentDone ? Phase.ready : Phase.consent);
    notifyListeners();
    if (api.tokens != null) {
      await refreshConfig();
    }
  }

  void _tooOld(String? url) {
    if (url != null && url.isNotEmpty) _updateUrl = url;
    if (phase == Phase.ready || phase == Phase.consent) {
      phase = Phase.update;
      notifyListeners();
    }
  }

  void _signedOut() {
    secure.delete(key: 'tokens');
    api.tokens = null;
    phase = Phase.enrol;
    notifyListeners();
  }

  // ----- enrol

  /// [raw] is a link, a long invite code or the 10 character code the landing page shows.
  Future<void> enrol(String raw) async {
    var text = raw.trim();
    final hash = text.indexOf('#');
    if (hash >= 0) text = text.substring(hash + 1);
    final m = RegExp('^${Env.scheme}://claim/(.+)\$').firstMatch(text);
    String? claimId = m?.group(1);
    String? typed;
    if (claimId == null) {
      if (looksTyped(text)) {
        typed = text;
      } else {
        final c = await api.claim(Uri.decodeComponent(text));
        claimId = '${c['claim_id']}';
      }
    }
    var id = prefs.getString('enrol_id');
    if (id == null) {
      id = const Uuid().v4();
      await prefs.setString('enrol_id', id);
    }
    await api.enroll(
      enrolId: id,
      claimId: claimId,
      typedCode: typed,
      platform: Platform.isIOS ? 'ios' : 'android',
      deviceModel: deviceModel,
      osVersion: osVersion,
    );
    await prefs.remove('enrol_id');
    phase = consentDone ? Phase.ready : Phase.consent;
    notifyListeners();
    await refreshConfig();
  }

  // ----- config

  Future<AppConfig?> _readConfig() async {
    try {
      final f = local.configFile;
      if (await f.exists()) return AppConfig.fromJson(jsonDecode(await f.readAsString()) as Map<String, dynamic>);
    } catch (_) {}
    return null;
  }

  List<ModelRef> _wanted() => [for (final t in config?.tasks ?? const <TaskCfg>[]) ...t.models];

  bool _runsHere(ModelRef m) => [for (final t in config?.tasks ?? const <TaskCfg>[]) ...modelsFor(t)].contains(m);

  Future<void> refreshConfig() async {
    try {
      final j = await api.config();
      await local.configFile.writeAsString(jsonEncode(j));
      config = AppConfig.fromJson(j);
      configNote = null;
      if (_older(appVersion, config!.minAppVersion)) {
        phase = Phase.update;
      } else if (phase == Phase.update) {
        phase = consentDone ? Phase.ready : Phase.consent;
      }
    } on ApiError catch (e) {
      if (e.code == 'app_too_old') {
        _tooOld(e.updateUrl);
      } else if (e.code == 'install_blocked') {
        phase = Phase.revoked;
        revokedReason = 'This device was blocked. Ask your cohort admin.';
      } else if (e.code == 'invite_revoked') {
        phase = Phase.revoked;
        revokedReason = 'Link revoked, ask for a new one.';
      } else if (config != null) {
        final age = DateTime.now().difference(config!.fetchedAt);
        configNote = age > const Duration(days: 7) ? 'Waiting for the server.' : (age > const Duration(hours: 24) ? 'Config may be out of date.' : null);
        if (age > const Duration(days: 7)) config = null;
      }
    }
    if (config != null && (phase == Phase.ready || phase == Phase.consent)) {
      await models.scan(_wanted());
      models.prepare(_wanted().where(_runsHere).toList());
    }
    notifyListeners();
  }

  bool _older(String a, String b) => versionOlder(a, b);

  /// Models for a task that this phone should run: the config enables device runs and this phone is not on the deny list.
  List<ModelRef> modelsFor(TaskCfg t) => t.deviceEnabled && !t.denyModels.contains(deviceModel) ? t.models : const [];

  // ----- identifiers

  String newCode() {
    final r = Random.secure();
    final body = List.generate(10, (_) => _alphabet[r.nextInt(32)]);
    var sum = 0;
    for (var i = 0; i < body.length; i++) {
      sum += _alphabet.indexOf(body[i]) * (i + 1);
    }
    return body.join() + _alphabet[sum % 32];
  }

  String newDeleteToken() {
    final r = Random.secure();
    return List.generate(32, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
  }

  Future<void> deleteEverything() async {
    try {
      await api.deleteMe();
    } catch (_) {}
    await local.wipe();
    await secure.deleteAll();
    await prefs.clear();
    api.tokens = null;
    config = null;
    phase = Phase.enrol;
    notifyListeners();
  }
}
