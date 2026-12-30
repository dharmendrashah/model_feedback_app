import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'env.dart';

/// A failed call. [code] is the server's error code, or `offline` when no response came back.
class ApiError implements Exception {
  ApiError(this.status, this.code, this.message, {this.retryAfter, this.updateUrl});

  final int status;
  final String code;
  final String message;
  final int? retryAfter;
  final String? updateUrl;

  bool get offline => status == 0;
  bool get transient => offline || status >= 500 || status == 429;

  @override
  String toString() => '$code: $message';
}

class Tokens {
  const Tokens(this.access, this.refresh, this.expiresAt);

  final String access, refresh;
  final DateTime expiresAt;

  bool get fresh => DateTime.now().isBefore(expiresAt.subtract(const Duration(minutes: 2)));
}

typedef AppCheckToken = Future<String?> Function();

/// The phone API (plan D21). It refreshes the access token before it expires and once more on `token_expired`.
class Api {
  Api({required this.appVersion, this.appCheck, this.onTokens, this.onSignedOut, this.onTooOld});

  final String appVersion;
  final AppCheckToken? appCheck;
  final void Function(Tokens)? onTokens;
  final void Function()? onSignedOut;
  final void Function(String? updateUrl)? onTooOld;
  final http.Client _http = http.Client();
  Tokens? tokens;
  Future<void>? _refreshing;

  Uri _uri(String path, [Map<String, String>? q]) => Uri.parse('${Env.apiUrl}$path').replace(queryParameters: q);

  Future<Map<String, String>> _headers({bool auth = true, bool json = true}) async {
    final h = <String, String>{'X-App-Version': appVersion};
    if (json) h['Content-Type'] = 'application/json';
    if (auth && tokens != null) h['Authorization'] = 'Bearer ${tokens!.access}';
    final ac = await appCheck?.call();
    if (ac != null) h['X-Firebase-AppCheck'] = ac;
    return h;
  }

  ApiError _error(http.Response r) {
    String code = 'error', msg = 'Something went wrong';
    String? update;
    try {
      final j = jsonDecode(utf8.decode(r.bodyBytes));
      final d = j is Map ? (j['detail'] ?? j) : null;
      if (d is Map) {
        code = '${d['code'] ?? code}';
        msg = '${d['message'] ?? msg}';
        final u = '${d['update_url'] ?? ''}';
        if (u.isNotEmpty) update = u;
      } else if (d is String) {
        msg = d;
      }
    } catch (_) {}
    return ApiError(r.statusCode, code, msg, retryAfter: int.tryParse(r.headers['retry-after'] ?? ''), updateUrl: update);
  }

  Future<http.Response> _send(Future<http.Response> Function() f) async {
    try {
      return await f().timeout(const Duration(seconds: 45));
    } on SocketException {
      throw ApiError(0, 'offline', 'No signal');
    } on TimeoutException {
      throw ApiError(0, 'offline', 'No signal');
    } on http.ClientException {
      throw ApiError(0, 'offline', 'No signal');
    }
  }

  Future<void> refresh() => _refreshing ??= _doRefresh().whenComplete(() => _refreshing = null);

  Future<void> _doRefresh() async {
    final t = tokens;
    if (t == null) throw ApiError(401, 'invalid_token', 'Not enrolled');
    final r = await _send(() async => _http.post(_uri('/v1/token'), headers: await _headers(auth: false), body: jsonEncode({'refresh_token': t.refresh})));
    if (r.statusCode != 200) {
      final e = _error(r);
      if (e.code == 'invalid_token' || e.code == 'invite_revoked') onSignedOut?.call();
      throw e;
    }
    _accept(jsonDecode(r.body) as Map<String, dynamic>);
  }

  void _accept(Map<String, dynamic> j) {
    final t = Tokens('${j['access_token']}', '${j['refresh_token']}', DateTime.now().add(Duration(seconds: (j['expires_in'] as num?)?.toInt() ?? 3600)));
    tokens = t;
    onTokens?.call(t);
  }

  Future<dynamic> _call(String method, String path, {Object? body, Map<String, String>? query, bool auth = true, Map<String, String>? extra}) async {
    if (auth && tokens != null && !tokens!.fresh) await refresh();
    Future<http.Response> once() async {
      final h = await _headers(auth: auth, json: body != null);
      if (extra != null) h.addAll(extra);
      final u = _uri(path, query);
      final enc = body == null ? null : jsonEncode(body);
      return switch (method) {
        'GET' => _http.get(u, headers: h),
        'POST' => _http.post(u, headers: h, body: enc),
        'DELETE' => _http.delete(u, headers: h),
        _ => throw ArgumentError(method),
      };
    }

    var r = await _send(once);
    if (r.statusCode == 401 && auth && _error(r).code == 'token_expired') {
      await refresh();
      r = await _send(once);
    }
    if (r.statusCode >= 400) {
      final e = _error(r);
      if (e.code == 'invalid_token' && auth) onSignedOut?.call();
      if (e.code == 'app_too_old') onTooOld?.call(e.updateUrl);
      throw e;
    }
    if (r.statusCode == 204 || r.body.isEmpty) return null;
    return jsonDecode(utf8.decode(r.bodyBytes));
  }

  // ----- enrol

  Future<Map<String, dynamic>> claim(String inviteCode) async => await _call('POST', '/v1/invites/claim', body: {'invite_code': inviteCode}, auth: false) as Map<String, dynamic>;

  Future<void> enroll({required String enrolId, String? claimId, String? typedCode, required String platform, required String deviceModel, required String osVersion}) async {
    final j = await _call('POST', '/v1/enroll', auth: false, body: {
      'enrol_id': enrolId,
      'claim_id': ?claimId,
      'typed_code': ?typedCode,
      'platform': platform,
      'device_model': deviceModel,
      'os_version': osVersion,
      'app_version': appVersion,
    });
    _accept(j as Map<String, dynamic>);
  }

  // ----- reads

  Future<Map<String, dynamic>> config() async => await _call('GET', '/v1/config') as Map<String, dynamic>;

  Future<List<dynamic>> submissions({int limit = 50}) async => (await _call('GET', '/v1/submissions', query: {'limit': '$limit'}) as Map)['items'] as List;

  Future<Map<String, dynamic>> submission(String id) async => await _call('GET', '/v1/submissions/$id') as Map<String, dynamic>;

  // ----- writes

  Future<Map<String, dynamic>> createSubmission(Map<String, dynamic> body) async => await _call('POST', '/v1/submissions', body: body) as Map<String, dynamic>;

  Future<Map<String, dynamic>> complete(String id) async => await _call('POST', '/v1/submissions/$id/complete', body: const {}) as Map<String, dynamic>;

  Future<void> deleteSubmission(String id, String deleteToken) => _call('DELETE', '/v1/submissions/$id', extra: {'X-Delete-Token': deleteToken});

  Future<List<Map<String, dynamic>>> feedback(List<Map<String, dynamic>> events) async {
    final j = await _call('POST', '/v1/feedback', body: {'events': events}) as Map;
    return (j['results'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  Future<void> clientEvent(String kind, Map<String, dynamic> payload, {String? missionId}) =>
      _call('POST', '/v1/client-events', body: {'kind': kind, 'payload': payload, 'mission_id': ?missionId});

  // ----- device bench (plan D18)

  Future<Map<String, dynamic>> benchManifest(String token) async => await _call('GET', '/v1/bench/$token') as Map<String, dynamic>;

  Future<Uint8List> getBytes(String path) async {
    if (tokens != null && !tokens!.fresh) await refresh();
    final r = await _send(() async => _http.get(_uri(path), headers: await _headers(json: false)));
    if (r.statusCode >= 400) throw _error(r);
    return r.bodyBytes;
  }

  Future<void> benchResults(String token, Map<String, dynamic> body) => _call('POST', '/v1/bench/$token/results', body: body);

  Future<void> deleteMe() => _call('DELETE', '/v1/me');

  /// The signed upload URL carries its own proof, so the call sends no token.
  Future<Map<String, dynamic>> upload(String url, Uint8List bytes) async {
    var u = Uri.parse(url.startsWith('http') ? url : '${Env.apiUrl}$url');
    final api = Uri.parse(Env.apiUrl);
    // A dev server names itself localhost in the signed URL. An emulator reaches it at another address, so keep the path and use the API's own origin.
    if (u.host == 'localhost' || u.host == '127.0.0.1') {
      u = u.replace(scheme: api.scheme, host: api.host, port: api.hasPort ? api.port : null);
    }
    final r = await _send(() => _http.put(u, headers: {'Content-Type': 'image/jpeg', 'X-App-Version': appVersion}, body: bytes));
    if (r.statusCode >= 400) throw _error(r);
    return jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
  }

  /// Download a model file to [dest], reporting progress. Returns nothing: the caller checks the hash.
  Future<void> download(String path, File dest, {void Function(int got, int total)? onProgress}) async {
    if (tokens != null && !tokens!.fresh) await refresh();
    final req = http.Request('GET', _uri(path))..headers.addAll(await _headers(json: false));
    http.StreamedResponse res;
    try {
      res = await _http.send(req).timeout(const Duration(seconds: 60));
    } on SocketException {
      throw ApiError(0, 'offline', 'No signal');
    } on TimeoutException {
      throw ApiError(0, 'offline', 'No signal');
    }
    if (res.statusCode >= 400) throw _error(await http.Response.fromStream(res));
    final sink = dest.openWrite();
    var got = 0;
    try {
      await for (final chunk in res.stream) {
        sink.add(chunk);
        got += chunk.length;
        onProgress?.call(got, res.contentLength ?? 0);
      }
    } finally {
      await sink.close();
    }
  }
}
