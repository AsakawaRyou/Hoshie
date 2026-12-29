import 'dart:async';

import 'cloud_limits.dart';

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';

typedef CloudMap = Map<String, String>;
typedef CloudFile = ({List<int> bytes, String? tag});

String cloudHash(List<int> bytes) => sha256.convert(bytes).toString();
String cloudNonce() {
  final random = Random.secure();
  return List.generate(
    16,
    (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
}

class CloudIssue implements Exception {
  final String code;
  const CloudIssue(this.code);
}

// Some endpoints return a login page with HTTP 200. Never display its body.
void checkCloudResponse(List<int> bytes) {
  final prefix = utf8.decode(bytes.take(256).toList(), allowMalformed: true);
  if (RegExp(r'^\s*<(?:!doctype\s+html|html|head|body)\b', caseSensitive: false)
      .hasMatch(prefix)) {
    throw const CloudIssue('serverHtml');
  }
}

List<String> cloudDirectory(String? value) {
  final parts = (value ?? '')
      .trim()
      .split('/')
      .where((s) => s.isNotEmpty)
      .toList();
  if (parts.any(
    (s) =>
        s == '.' ||
        s == '..' ||
        s.trim().isEmpty ||
        RegExp(r'[\\%?#:\x00-\x1f\x7f]').hasMatch(s),
  )) {
    throw const CloudIssue('directoryInvalid');
  }
  return parts;
}

Uri cloudRoot(CloudMap config, {bool allowHttp = false}) {
  final u = Uri.tryParse(config['url']!.trim());
  if (u == null ||
      (u.scheme != 'https' && u.scheme != 'http') ||
      u.host.isEmpty ||
      u.userInfo.isNotEmpty ||
      u.hasQuery ||
      u.hasFragment ||
      u.pathSegments.any((e) => e == '.' || e == '..' || e.contains('/'))) {
    throw const CloudIssue('address');
  }
  if (u.scheme == 'http' && !allowHttp) {
    throw const CloudIssue('httpDisabled');
  }
  final s3 = config['kind'] == 'S3';
  if (s3 &&
      (!RegExp(r'^[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]$')
              .hasMatch(config['bucket']!) ||
          !RegExp(r'^[a-z0-9-]+$').hasMatch(config['region']!) ||
          !RegExp(r'^[/a-zA-Z0-9._~-]*$').hasMatch(u.path))) {
    throw const CloudIssue('address');
  }
  return u.replace(
    pathSegments: [
      ...u.pathSegments.where((s) => s.isNotEmpty),
      if (s3) config['bucket']!,
      ...cloudDirectory(config['directory']),
      'hoshie-app-data',
      '',
    ],
  );
}

abstract interface class CloudStorage {
  Future<CloudFile?> read(String key);
  Future<void> put(
    String key,
    List<int> data, {
    String? match,
    bool create = false,
  });
}

abstract interface class ReclaimableStorage implements CloudStorage {
  Future<void> deleteObject(String id);
}

class RemoteFiles implements ReclaimableStorage {
  final CloudMap config;
  // HTTP consent is checked when adding or editing a connection.
  late final Uri root = cloudRoot(config, allowHttp: true);
  final HttpClient _client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 15)
    ..autoUncompress = false;
  RemoteFiles(this.config);
  bool get s3 => config['kind'] == 'S3';
  final _pending = <Completer<CloudFile?>>{};
  bool _cancelled = false;
  bool _unauthorized = false;
  bool get unauthorized => _unauthorized;
  bool _sendingIndex = false;
  bool _cancelAfterIndex = false;

  void checkCancelled() {
    if (_cancelled) throw const CloudIssue('cancelled');
  }

  void cancel() {
    if (_cancelled) return;
    // Once the index body is on the wire, closing the socket cannot undo
    // publication. Let this request finish, but start no further requests.
    if (_sendingIndex) {
      _cancelAfterIndex = true;
      return;
    }
    _cancelled = true;
    // Closing sockets alone cannot interrupt DNS or a rate-limit wait.
    for (final request in _pending) {
      request.completeError(const CloudIssue('cancelled'));
    }
    _client.close(force: true);
  }

  void close() {
    if (!_cancelled) _client.close(force: true);
  }

  void _sign(HttpClientRequest r, List<int> data) {
    final user = config['user']!, secret = config['secret']!;
    if (!s3) {
      r.headers.set(
        'Authorization',
        'Basic ${base64Encode(utf8.encode('$user:$secret'))}',
      );
      return;
    }
    final now =
        DateTime.now()
            .toUtc()
            .toIso8601String()
            .split('.')
            .first
            .replaceAll(RegExp('[-:]'), '') +
        'Z';
    final day = now.substring(0, 8), region = config['region']!;
    final payload = cloudHash(data);
    final scope = '$day/$region/s3/aws4_request';
    final headers =
        'host:${r.uri.authority}\nx-amz-content-sha256:$payload\nx-amz-date:$now\n';
    const names = 'host;x-amz-content-sha256;x-amz-date';
    // S3 signs only unreserved path characters literally.
    final path = r.uri.pathSegments
        .map(
          (segment) => Uri.encodeComponent(segment).replaceAllMapped(
            RegExp(r"[!'()*]"),
            (m) => '%${m[0]!.codeUnitAt(0).toRadixString(16).toUpperCase()}',
          ),
        )
        .join('/');
    final canonical = '${r.method}\n/$path\n\n$headers\n$names\n$payload';
    final value =
        'AWS4-HMAC-SHA256\n$now\n$scope\n${cloudHash(utf8.encode(canonical))}';
    List<int> key = utf8.encode('AWS4$secret');
    for (final token in [day, region, 's3', 'aws4_request']) {
      key = Hmac(sha256, key).convert(utf8.encode(token)).bytes;
    }
    final signature = Hmac(sha256, key).convert(utf8.encode(value));
    r.headers.set('x-amz-date', now);
    r.headers.set('x-amz-content-sha256', payload);
    r.headers.set(
      'Authorization',
      'AWS4-HMAC-SHA256 Credential=$user/$scope, SignedHeaders=$names, Signature=$signature',
    );
  }

  Future<CloudFile?> _send(
    String method,
    String key, {
    List<int> data = const [],
    String? match,
    bool create = false,
  }) async {
    checkCancelled();
    // Cleanup may be best-effort, but must not retry rejected credentials.
    if (_unauthorized) throw const CloudIssue('HTTP 401');
    final stop = Completer<CloudFile?>();
    _pending.add(stop);
    try {
      return await Future.any([
        stop.future,
        _request(method, key, data, match, create),
      ]);
    } on CloudIssue catch (e) {
      if (e.code == 'HTTP 401') _unauthorized = true;
      rethrow;
    } finally {
      _pending.remove(stop);
      if (method == 'PUT' && key == 'head.json') {
        _sendingIndex = false;
        if (_cancelAfterIndex) cancel();
      }
    }
  }

  Future<CloudFile?> _request(
    String method,
    String key,
    List<int> data,
    String? match,
    bool create,
  ) async {
    final req = await _client
        .openUrl(method, root.resolve(key))
        .timeout(const Duration(seconds: 25));
    if (_cancelled) {
      req.abort();
      checkCancelled();
    }
    req.followRedirects = false;
    if (method == 'GET' && usesCompatibility(config)) {
      req.headers.set('Cache-Control', 'no-cache');
    }
    if (match != null) {
      req.headers.set('If-Match', match);
    }
    if (create) {
      req.headers.set('If-None-Match', '*');
    }
    if (method == 'PUT' || method == 'MKCOL') {
      req.contentLength = data.length;
    }
    _sign(req, data);
    try {
      await reserveCloudRequest(checkCancelled: checkCancelled);
      checkCancelled();
    } catch (_) {
      req.abort();
      rethrow;
    }
    if (method == 'PUT' && key == 'head.json') _sendingIndex = true;
    if (data.isNotEmpty) {
      req.add(data);
    }
    final res = await req.close().timeout(const Duration(seconds: 50));
    if (const {401, 403, 407}.contains(res.statusCode)) {
      // Do not treat a broken authentication error body as a network failure.
      try {
        await res.listen(null, onError: (Object _) {}).cancel();
      } catch (_) {}
      throw CloudIssue('HTTP ${res.statusCode}');
    }
    final bytes = <int>[];
    await for (final part in res.timeout(const Duration(seconds: 30))) {
      if (bytes.length + part.length > 16 * 1024 * 1024) {
        throw const CloudIssue('limit');
      }
      bytes.addAll(part);
    }
    final n = res.statusCode;
    if (n == 404 && (method == 'GET' || method == 'DELETE')) {
      return null;
    }
    if (n == 405 && method == 'MKCOL') {
      return null;
    }
    if (n == 412) {
      throw const CloudIssue('race');
    }
    if (n < 200 || n >= 300) {
      throw CloudIssue('HTTP $n');
    }
    if (method == 'GET') checkCloudResponse(bytes);
    return (bytes: bytes, tag: res.headers.value('etag'));
  }

  @override
  Future<CloudFile?> read(String key) => _send('GET', key);
  @override
  Future<void> deleteObject(String id) async {
    if (!RegExp(r'^[0-9a-f]{32}([0-9a-f]{32})?$').hasMatch(id)) {
      throw const CloudIssue('indexInvalid');
    }
    await _send('DELETE', 'obj-$id');
  }

  @override
  Future<void> put(
    String key,
    List<int> data, {
    String? match,
    bool create = false,
  }) async {
    await _send('PUT', key, data: data, match: match, create: create);
  }

  // Called only for a confirmed rebuild. Never recreate user-supplied ancestors.
  Future<void> ensureRebuildFolder() async {
    if (s3) {
      return;
    }
    try {
      await _send('MKCOL', '');
    } on CloudIssue catch (e) {
      if (e.code == 'HTTP 409') {
        throw const CloudIssue('davFolder409');
      }
      rethrow;
    }
  }

  Future<void> probe() async {
    if (!s3) {
      // Only create explicitly configured subfolders below the existing URL.
      final depth = cloudDirectory(config['directory']).length;
      for (var i = depth; i > 0; i--) {
        await _send('MKCOL', '../' * i);
      }
      await ensureRebuildFolder();
    }
    final key = 'test-${cloudNonce()}';
    final compatible = usesCompatibility(config);
    try {
      await put(key, [42], create: !compatible);
    } on CloudIssue catch (e) {
      if (!compatible &&
          ['HTTP 400', 'HTTP 501', 'HTTP 405'].contains(e.code)) {
        throw const CloudIssue('createCheck');
      }
      rethrow;
    }
    var done = false;
    try {
      await verifyCloudProbe(this, key, compatible);
      done = true;
    } finally {
      try {
        await _send('DELETE', key);
      } catch (_) {
        if (done) {
          throw const CloudIssue('cleanup');
        }
      }
    }
  }
}

bool usesCompatibility(CloudMap config) => config['writeMode'] == 'compatible';

bool _sameContent(CloudFile? file, List<int>? expected) {
  if (file == null || expected == null) {
    return file == null && expected == null;
  }
  return file.bytes.length == expected.length &&
      cloudHash(file.bytes) == cloudHash(expected);
}

Future<void> verifyCloudProbe(
  CloudStorage remote,
  String key,
  bool compatible,
) async {
  final got = await remote.read(key);
  if (!_sameContent(got, [42])) {
    throw const CloudIssue('readback');
  }
  if (!compatible) {
    if (!strongTag(got?.tag)) {
      throw const CloudIssue('etag');
    }
    for (final create in [true, false]) {
      final code = create ? 'createCheck' : 'matchCheck';
      try {
        await remote.put(
          key,
          [43],
          create: create,
          match: create ? null : '"hoshie-invalid"',
        );
      } on CloudIssue catch (e) {
        if (e.code == 'race') {
          continue;
        }
        if (['HTTP 400', 'HTTP 501', 'HTTP 405'].contains(e.code)) {
          throw CloudIssue(code);
        }
        rethrow;
      }
      throw CloudIssue(code);
    }
  }
  await remote.put(key, [44], match: compatible ? null : got?.tag);
  final result = await remote.read(key);
  if (!_sameContent(result, [44])) {
    throw const CloudIssue('readback');
  }
  if (!compatible && (!strongTag(result?.tag) || result?.tag == got?.tag)) {
    throw const CloudIssue('staleTag');
  }
}

// Content-addressed objects are immutable. Never overwrite unexpected data.
Future<void> putCloudObject(
  CloudStorage remote,
  String hash,
  List<int> data,
  bool compatible, {
  String? objectId,
}) async {
  if (cloudHash(data) != hash) {
    throw const CloudIssue('localChanged');
  }
  final key = 'obj-${objectId ?? hash}';
  if (compatible) {
    final found = await remote.read(key);
    if (found != null) {
      if (!_sameContent(found, data)) {
        throw const CloudIssue('objectMismatch');
      }
      return;
    }
    await remote.put(key, data);
  } else {
    try {
      await remote.put(key, data, create: true);
      return;
    } on CloudIssue catch (e) {
      if (e.code != 'race') {
        rethrow;
      }
    }
  }
  if (!_sameContent(await remote.read(key), data)) {
    throw const CloudIssue('readback');
  }
}

// A preflight read narrows the race window but cannot replace an atomic CAS.
Future<void> publishCloudIndex(
  CloudStorage remote,
  String key,
  CloudFile? previous,
  List<int> data,
  bool compatible,
) async {
  if (!compatible) {
    if (previous != null && !strongTag(previous.tag)) {
      throw const CloudIssue('etag');
    }
    await remote.put(key, data, match: previous?.tag, create: previous == null);
    return;
  }
  if (!_sameContent(await remote.read(key), previous?.bytes)) {
    throw const CloudIssue('race');
  }
  await remote.put(key, data);
  if (!_sameContent(await remote.read(key), data)) {
    throw const CloudIssue('verifyIndex');
  }
}

bool strongTag(String? value) =>
    value != null && RegExp(r'^"[^"\r\n]+"$').hasMatch(value);

CloudMap mergeIndex(CloudMap base, CloudMap local, CloudMap remote) {
  final output = <String, String>{};
  for (final key in {...base.keys, ...local.keys, ...remote.keys}) {
    final original = base[key], a = local[key], b = remote[key];
    if (a != b && a != original && b != original) {
      throw const CloudIssue('conflict');
    }
    final chosen = a == original ? b : a;
    if (chosen != null) {
      output[key] = chosen;
    }
  }
  return output;
}

bool _temporaryIndexError(Object error) {
  if (error is CloudIssue) {
    return const {
      'HTTP 408',
      'HTTP 429',
      'HTTP 500',
      'HTTP 502',
      'HTTP 503',
      'HTTP 504',
    }.contains(error.code);
  }
  return error is TimeoutException ||
      error is SocketException ||
      error is HttpException;
}

Future<T> retryIndexRequest<T>(
  Future<T> Function() action, {
  Future<void> Function(Duration)? wait,
}) async {
  const delays = [500, 800, 1000];
  for (var attempt = 0; ; attempt++) {
    try {
      return await action();
    } catch (e) {
      if (attempt >= delays.length || !_temporaryIndexError(e)) {
        rethrow;
      }
      final delay = Duration(milliseconds: delays[attempt]);
      if (wait == null) {
        await Future<void>.delayed(delay);
      } else {
        await wait(delay);
      }
    }
  }
}

// Only used for an absent index. Never replay a normal index update.
class IndexCreationStorage implements CloudStorage {
  final CloudStorage inner;
  final Future<void> Function() validate;
  final Future<void> Function(Duration)? wait;
  IndexCreationStorage(this.inner, this.validate, {this.wait});

  @override
  Future<CloudFile?> read(String key) =>
      retryIndexRequest(() => inner.read(key), wait: wait);

  @override
  Future<void> put(
    String key,
    List<int> data, {
    String? match,
    bool create = false,
  }) async {
    if (match != null) {
      throw const CloudIssue('race');
    }
    var uncertain = false;
    await retryIndexRequest<void>(() async {
      if (uncertain) {
        await validate();
        final existing = await inner.read(key);
        if (existing != null) {
          if (!_sameContent(existing, data)) {
            throw const CloudIssue('race');
          }
          return;
        }
      }
      uncertain = true;
      await inner.put(key, data, create: create);
    }, wait: wait);
  }
}
