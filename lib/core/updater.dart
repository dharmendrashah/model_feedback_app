import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'env.dart';

/// True when version [a] is older than version [b]. Compares the first three numbers.
bool versionOlder(String a, String b) {
  List<int> p(String s) => s.replaceFirst(RegExp(r'^v'), '').split('+').first.split('.').map((e) => int.tryParse(e) ?? 0).toList()..addAll([0, 0, 0]);
  final x = p(a), y = p(b);
  for (var i = 0; i < 3; i++) {
    if (x[i] != y[i]) return x[i] < y[i];
  }
  return false;
}

/// A published build: its version, the APK to download and the page that lists it.
class UpdateInfo {
  const UpdateInfo({required this.version, required this.page, this.apkUrl, this.size, this.sha256});

  final String version, page;
  final String? apkUrl, sha256;
  final int? size;

  /// Reads the GitHub "latest release" answer. A release with no APK still counts, for iOS.
  static UpdateInfo? fromRelease(Map<String, dynamic> j) {
    final tag = j['tag_name'];
    if (tag is! String || tag.isEmpty) return null;
    Map<String, dynamic>? apk;
    for (final a in (j['assets'] as List? ?? const [])) {
      if (a is Map<String, dynamic> && '${a['name']}'.endsWith('.apk')) apk = a;
    }
    final digest = apk?['digest'];
    return UpdateInfo(
      version: tag.replaceFirst(RegExp(r'^v'), ''),
      page: '${j['html_url'] ?? ''}',
      apkUrl: apk?['browser_download_url'] as String?,
      size: apk?['size'] as int?,
      sha256: digest is String && digest.startsWith('sha256:') ? digest.substring(7) : null,
    );
  }
}

enum UpdateState { idle, checking, upToDate, available, downloading, needsPermission, failed }

/// Looks for a newer build, downloads the APK and hands it to the Android installer (Android shows its own confirm sheet).
/// On iOS no app can install itself, so the caller opens the TestFlight or release link instead.
class Updater extends ChangeNotifier {
  Updater(this.installed, {HttpClient Function()? client}) : _client = client ?? HttpClient.new;

  static const _channel = MethodChannel('com.elitale.yolotest/installer');

  final String installed;
  final HttpClient Function() _client;

  UpdateState state = UpdateState.idle;
  UpdateInfo? latest;
  double progress = 0;
  String? error;
  File? _file;

  bool get canInstallHere => Platform.isAndroid;
  bool get hasUpdate => latest != null && versionOlder(installed, latest!.version);

  Future<void> check() async {
    if (state == UpdateState.checking || state == UpdateState.downloading) return;
    _set(UpdateState.checking);
    try {
      final c = _client();
      final req = await c.getUrl(Uri.parse(Env.releasesUrl)).timeout(const Duration(seconds: 15));
      req.headers.set('Accept', 'application/vnd.github+json');
      final res = await req.close().timeout(const Duration(seconds: 15));
      final body = await res.transform(utf8.decoder).join();
      c.close();
      if (res.statusCode != 200) throw HttpException('The release list answered ${res.statusCode}');
      latest = UpdateInfo.fromRelease(jsonDecode(body) as Map<String, dynamic>);
      error = null;
      _set(hasUpdate ? UpdateState.available : UpdateState.upToDate);
    } catch (e) {
      error = 'Could not check for a new version.';
      _set(UpdateState.failed);
    }
  }

  /// Downloads the APK and opens the installer. Android asks the tester to allow installs from this app once.
  Future<void> install() async {
    final u = latest;
    if (!canInstallHere || u == null || u.apkUrl == null) return;
    if (!(await _channel.invokeMethod<bool>('canInstall') ?? false)) {
      _set(UpdateState.needsPermission);
      await _channel.invokeMethod<void>('openSettings');
      return;
    }
    progress = 0;
    error = null;
    _set(UpdateState.downloading);
    try {
      final dir = Directory('${(await getTemporaryDirectory()).path}/updates');
      await dir.create(recursive: true);
      for (final f in dir.listSync()) {
        if (f is File) f.deleteSync();
      }
      final file = File('${dir.path}/yolo-test-${u.version}.apk');
      final c = _client();
      final req = await c.getUrl(Uri.parse(u.apkUrl!));
      final res = await req.close();
      if (res.statusCode != 200) throw HttpException('The download answered ${res.statusCode}');
      final total = res.contentLength > 0 ? res.contentLength : (u.size ?? 0);
      final sink = file.openWrite();
      var got = 0;
      await for (final chunk in res) {
        sink.add(chunk);
        got += chunk.length;
        if (total > 0) {
          progress = got / total;
          notifyListeners();
        }
      }
      await sink.close();
      c.close();
      if (u.size != null && got != u.size) throw const FormatException('The download is incomplete.');
      if (u.sha256 != null && (await sha256.bind(file.openRead()).first).toString() != u.sha256) throw const FormatException('The download did not match its checksum.');
      _file = file;
      _set(UpdateState.available);
      await _channel.invokeMethod<void>('install', {'path': file.path});
    } catch (e) {
      error = e is FormatException ? e.message : 'The download failed. Check the connection and try again.';
      _set(UpdateState.failed);
    }
  }

  /// Opens the installer again for an APK that is already downloaded.
  Future<void> reopen() async {
    final f = _file;
    if (f != null && f.existsSync()) await _channel.invokeMethod<void>('install', {'path': f.path});
  }

  void _set(UpdateState s) {
    state = s;
    notifyListeners();
  }
}
