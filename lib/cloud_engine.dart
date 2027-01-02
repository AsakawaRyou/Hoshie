part of 'main.dart';

const _parents = [
  'orders',
  'characters',
  'artists',
  'artist_events',
  'options',
];
const _parts = [
  'payments',
  'refunds',
  'resources',
  'milestones',
  'order_characters',
  'order_tags',
];
const _single = ['prefs', 'profile', 'currency_order', 'currencies'];
const _vault = FlutterSecureStorage();
const _slot = 'hoshie.pre.cloud';
const _task = 'hoshie.cloud.periodic';
const _workerNotice = 'hoshie.cloud.workerNotice';

// Shared by foreground sync and the Android worker. A verified edit gets a
// new revision so a late 401 from an old worker cannot block new credentials.
String _authKey(CloudMap c) =>
    'hoshie.cloud.unauthorized.${c['authRevision'] ?? c['pair']}';

Future<bool> cloudAuthPaused(CloudMap c) async =>
    await _vault.read(key: _authKey(c)) == '1';

Future<void> _pauseAuth(CloudMap c) =>
    _vault.write(key: _authKey(c), value: '1');

Future<void> _clearAuthPause(CloudMap c) async {
  if (await cloudAuthPaused(c)) await _vault.delete(key: _authKey(c));
}

const _indexName = 'head.json';
final _digestName = RegExp(r'^[0-9a-f]{64}$');
final _identity = RegExp(r'^[0-9a-f]{32}$');
String _jsonHash(Object? o) => cloudHash(utf8.encode(jsonEncode(o)));
CloudMap _strings(Object? x) => Map<String, String>.from(x as Map);

CloudMap _localMap(Object? raw, String code) {
  try {
    return _strings(jsonDecode(raw as String));
  } on FormatException {
    throw CloudIssue(code);
  } on TypeError {
    throw CloudIssue(code);
  }
}

T _validateIndex<T>(T Function() read) {
  try {
    return read();
  } on FormatException {
    throw const CloudIssue('indexInvalid');
  } on TypeError {
    throw const CloudIssue('indexInvalid');
  }
}

// Transfers may fill in missing entries from the local copy during merge.
// Check completeness only when accepting a connection or decoding a pull.
({String dataset, CloudMap index, Map raw}) _readIndex(CloudFile head) {
  checkCloudResponse(head.bytes);
  return _validateIndex(() {
    final doc = jsonDecode(utf8.decode(head.bytes)) as Map;
    requireBackup(doc['format'] is String);
    if (!acceptsIndexFormat(doc['format'])) {
      throw const CloudIssue('indexVersion');
    }
    final dataset = doc['dataset'] as String;
    final index = _strings(doc['index']);
    requireBackup(_identity.hasMatch(dataset));
    requireBackup(index.values.every(_digestName.hasMatch));
    return (dataset: dataset, index: index, raw: doc);
  });
}

void _requireCompleteIndex(CloudMap index) {
  if (!_single.every(index.containsKey)) throw const CloudIssue('indexInvalid');
}

Future<List<int>> _localBytes(File file) async {
  try {
    return await file.readAsBytes();
  } on FileSystemException {
    throw const CloudIssue('localFile');
  }
}

Future<T> _validateLocal<T>(Future<T> Function() read) async {
  try {
    return await read();
  } on FormatException {
    throw const CloudIssue('localData');
  } on TypeError {
    throw const CloudIssue('localData');
  } on FileSystemException {
    throw const CloudIssue('localFile');
  }
}

Future<WindowsCloudSettings> _desktopCloudSettings() async =>
    WindowsCloudSettings(Directory(await getDatabasesPath()));

Future<void> _saveCloudConfig(CloudMap? config) async {
  if (!Platform.isWindows) {
    if (config == null) {
      await _vault.delete(key: _slot);
    } else {
      await _vault.write(key: _slot, value: jsonEncode(config));
    }
    return;
  }
  final settings = await _desktopCloudSettings();
  if (config == null) {
    await _vault.delete(key: _slot);
    await settings.clear();
  } else {
    await settings.write(jsonEncode(config));
  }
}

Future<CloudMap?> _config() async {
  if (Platform.isWindows) {
    final settings = await _desktopCloudSettings();
    final stored = await settings.read();
    if (stored != null) return _localMap(stored, 'localConfig');

    // Remove the previous per-user entry only after a verified round trip.
    final legacy = await _vault.read(key: _slot);
    if (legacy == null) return null;
    final config = _localMap(legacy, 'localConfig');
    await settings.write(legacy);
    if (await settings.read() != legacy) {
      throw StateError('Cloud settings migration failed');
    }
    await _vault.delete(key: _slot);
    return config;
  }
  final text = await _vault.read(key: _slot);
  return text == null ? null : _localMap(text, 'localConfig');
}

Future<void> _makeState(Database db) async {
  await db.execute('''CREATE TABLE IF NOT EXISTS cloud_link(
  id INTEGER PRIMARY KEY CHECK(id=1),pair TEXT NOT NULL,generation TEXT NOT NULL,
  dataset TEXT NOT NULL,baseline TEXT NOT NULL,lastSync INTEGER NOT NULL)''');
  // Local only. A cancelled PUT may have reached the server even when the
  // client never received its response. Keep the last confirmed link intact.
  await db.execute('''CREATE TABLE IF NOT EXISTS cloud_pending(
    id INTEGER PRIMARY KEY CHECK(id=1), attempt TEXT NOT NULL,
    pair TEXT NOT NULL, generation TEXT NOT NULL, localHash TEXT NOT NULL,
    beforeHash TEXT, afterHash TEXT NOT NULL)''');
}

String _indexHash(CloudMap index) => _jsonHash({
  for (final key in index.keys.toList()..sort()) key: index[key],
});

Future<String> _fingerprint(DatabaseExecutor db) async => _jsonHash([
  await db.query('local_dataset'),
  await db.query(
    'local_changes',
    columns: ['uid', 'revision', 'localId'],
    orderBy: 'uid',
  ),
  await db.query('settings', orderBy: 'key'),
  await db.query('cloud_link'),
  await db.query('cloud_pending'),
]);

class CloudPack {
  final map = <String, String>{};
  final bodies = <String, List<int>>{};
  final files = <String, File>{};
  void put(String key, Object value) {
    final bytes = utf8.encode(jsonEncode(value));
    if (bytes.length > 16 * imageMB) {
      throw const CloudIssue('limit');
    }
    final digest = cloudHash(bytes);
    bodies[digest] = bytes;
    map[key] = digest;
  }
}

RowData _ordered(RowData row) => {
  for (final key in row.keys.toList()..sort()) key: row[key],
};
Future<CloudPack> _pack(Snapshot data, Directory folder, CloudMap ids) async {
  final result = CloudPack();
  referenced(data);
  for (final entry in mediaColumns.entries) {
    final key = entry.value;
    for (final r in data[entry.key]!) {
      final name = r[key] as String;
      if (name.isEmpty) {
        continue;
      }
      final f = File('${folder.path}/$name');
      if (await f.length() > 10 * imageMB) {
        throw const CloudIssue('limit');
      }
      final digest = (await sha256.bind(f.openRead()).first).toString();
      result.files[digest] = f;
      r[key] = digest;
    }
  }
  for (final table in _single) {
    final rows = data[table]!.map(_ordered).toList();
    rows.sort((a, b) => jsonEncode(a).compareTo(jsonEncode(b)));
    result.put(table, rows);
  }
  final groups = <Object?, Map<String, List<RowData>>>{};
  for (final table in _parts) {
    final rows = data[table]!;
    final sortKey = table == 'order_tags'
        ? 'tagId'
        : table == 'order_characters'
        ? 'characterId'
        : 'id';
    rows.sort((a, b) => (a[sortKey] as int).compareTo(b[sortKey] as int));
    for (final r in rows) {
      final group = groups.putIfAbsent(r['orderId'], () => {});
      (group[table] ??= []).add(_ordered(r)..remove('id'));
    }
  }
  for (final table in _parents) {
    for (final r in data[table]!) {
      final key = '${table}_${r['id']}';
      final uid = ids[key]!;
      final bindings = <String, String>{};
      void bind(String t, Object? id) {
        final ref = '${t}_$id';
        bindings[ref] = ids[ref]!;
      }

      if (table == 'artist_events') {
        bind('artists', r['artistId']);
      }
      if (table == 'orders') {
        final children = groups[r['id']];
        for (final item in children?['order_characters'] ?? const <RowData>[]) {
          bind('characters', item['characterId']);
        }
        for (final item in children?['order_tags'] ?? const <RowData>[]) {
          bind('options', item['tagId']);
        }
      }
      result.put(key, {
        'uid': uid,
        'bindings': bindings,
        'row': _ordered(r),
        if (table == 'orders') 'details': groups[r['id']] ?? {},
      });
    }
  }
  return result;
}

class CloudChoice implements Exception {
  final String token;
  final bool initial;
  final bool unconfirmed;
  CloudChoice(this.token, this.initial, {this.unconfirmed = false});

  String get status => unconfirmed ? 'unconfirmed' : initial ? 'review' : 'conflict';
}

Future<List<int>> _fetch(
  CloudStorage remote,
  CloudObjects objects,
  String digest,
) async {
  requireBackup(_digestName.hasMatch(digest));
  // Older indexes can omit the media list. The verified row supplies the hash.
  if (objects.legacy) objects.names.putIfAbsent(digest, () => digest);
  final id = objects.names[digest];
  if (id == null) throw const CloudIssue('indexInvalid');
  final got = await remote.read('obj-$id');
  if (got == null) throw const CloudIssue('objectMissing');
  if (cloudHash(got.bytes) != digest) {
    checkCloudResponse(got.bytes);
    throw const CloudIssue('objectMismatch');
  }
  return got.bytes;
}

class _Incoming {
  final CloudObjects objects;
  _Incoming(this.objects);
  final data = <String, List<RowData>>{for (final t in backupTables) t: []};
  final uid = <String, String>{};
  final images = <String, String>{};
  Future<void> decode(
    Database db,
    CloudStorage remote,
    CloudMap index,
    CloudPack local,
    List<RowData> settings,
  ) async {
    data['settings'] = settings;
    _requireCompleteIndex(index);
    var total = 0;
    final bindings = <CloudMap>[];
    for (final key in index.keys.toList()..sort()) {
      final digest = index[key]!;
      final bytes =
          local.bodies[digest] ?? (await _fetch(remote, objects, digest));
      total += bytes.length;
      if (total > 64 * imageMB) {
        throw const CloudIssue('limit');
      }
      final value = jsonDecode(utf8.decode(bytes));
      if (_single.contains(key)) {
        data[key] = [for (final row in value as List) RowData.from(row as Map)];
        continue;
      }
      requireBackup(value is Map);
      final split = key.lastIndexOf('_');
      requireBackup(split > 0);
      final table = key.substring(0, split);
      requireBackup(_parents.contains(table));
      final row = RowData.from(value['row'] as Map);
      if (table == 'artists') {
        row.putIfAbsent('alias', () => '');
        row.putIfAbsent('note', () => '');
      }
      requireBackup(
        key == '${table}_${row['id']}' &&
            _identity.hasMatch(value['uid'] as String),
      );
      uid[key] = value['uid'] as String;
      bindings.add(_strings(value['bindings']));
      data[table]!.add(row);
      if (table == 'orders') {
        final children = value['details'] as Map;
        requireBackup(children.keys.every(_parts.contains));
        for (final t in _parts) {
          for (final r in (children[t] as List? ?? const [])) {
            final item = RowData.from(r as Map);
            requireBackup(item['orderId'] == row['id']);
            if (!t.startsWith('order_')) {
              item['id'] = data[t]!.length + 1;
            }
            data[t]!.add(item);
          }
        }
      }
      final field = mediaColumns[table];
      if (field != null && row[field] != '') {
        final hash = row[field] as String;
        requireBackup(_digestName.hasMatch(hash));
        final filename = '${prefixes[table]}_${images.length + 1}.img';
        images[filename] = hash;
        row[field] = filename;
      }
    }
    for (final r in data['profile']!) {
      if (r['avatar'] == '') {
        continue;
      }
      final hash = r['avatar'] as String;
      requireBackup(_digestName.hasMatch(hash));
      images['profile_0.img'] = hash;
      r['avatar'] = 'profile_0.img';
    }
    requireBackup(uid.values.toSet().length == uid.length);
    for (final refs in bindings) {
      for (final ref in refs.entries) {
        if (uid[ref.key] != ref.value) {
          throw const CloudIssue('conflict');
        }
      }
    }
    for (final checks in [
      ('characters', 'name'),
      ('artists', 'name'),
      ('options', 'id'),
      ('currencies', 'code'),
      ('currency_order', 'code'),
    ]) {
      final rows = data[checks.$1]!;
      requireBackup(
        rows.map((x) => x[checks.$2]).toSet().length == rows.length,
      );
    }
    final options = data['options']!;
    requireBackup(
      options.map((x) => (x['category'], x['name'])).toSet().length ==
          options.length,
    );
    await checkSnapshot(db, data);
    referenced(data);
  }

  Future<void> stage(
    Directory dir,
    CloudStorage remote,
    CloudPack local,
  ) async {
    var total = 0;
    for (final entry in images.entries) {
      final f = local.files[entry.value];
      final bytes = f == null
          ? await _fetch(remote, objects, entry.value)
          : await _localBytes(f);
      total += bytes.length;
      if (total > 512 * imageMB || bytes.length > 10 * imageMB) {
        throw const CloudIssue('limit');
      }
      if (f != null && cloudHash(bytes) != entry.value) {
        throw const CloudIssue('localChanged');
      }
      if (!avatarFormat('a.png', bytes) && !avatarFormat('a.jpg', bytes)) {
        throw CloudIssue(f == null ? 'cloudImage' : 'localImage');
      }
      await File('${dir.path}/${entry.key}').writeAsBytes(bytes, flush: true);
    }
  }
}

Future<bool> runCloud(
  Database db,
  Directory folder,
  CloudMap config,
  CloudStorage remote, {
  required bool Function() canApply,
  String? direction,
  String? approved,
  Future<bool> Function()? confirmMissing,
  bool background = false,
  bool onboarding = false,
  void Function()? onRestore,
  void Function(int, int)? onIndexProgress,
  void Function(bool)? onIndexStart,
}) async {
  await _makeState(db);
  var fingerprint = await _fingerprint(db);
  final links = await db.query('cloud_link');
  final pending = await db.query('cloud_pending');
  final generation =
      (await db.query('local_dataset')).single['generation'] as String;
  final link =
      links.isNotEmpty &&
          links.first['pair'] == config['pair'] &&
          links.first['generation'] == generation
      ? links.first
      : null;
  if (background && link == null) {
    throw const CloudIssue('review');
  }
  final base = link == null
      ? <String, String>{}
      : _localMap(link['baseline'], 'localBaseline');
  final compatible = usesCompatibility(config);
  final head = !background && link == null
      ? await retryIndexRequest(() => remote.read(_indexName))
      : await remote.read(_indexName);
  if (remote is RemoteFiles) remote.checkCancelled();
  if (!compatible && head != null && !strongTag(head.tag)) {
    throw const CloudIssue('etag');
  }
  final editedTarget = config['editedTarget'] == '1';
  if (head == null && (link != null || editedTarget)) {
    if (!background && !canApply()) {
      throw const CloudIssue('review');
    }
    await authorizeIndexRebuild(
      remote,
      background: background,
      canApply: canApply,
      confirm: confirmMissing,
    );
  }
  if (head == null && !background) {
    onIndexStart?.call(link != null);
  }
  final doc = head == null ? null : _readIndex(head);
  final dataset = direction == 'upload'
      ? cloudNonce()
      : (doc?.dataset ?? cloudNonce());
  final cloud = doc?.index ?? <String, String>{};
  if (link != null && background && link['dataset'] != dataset) {
    throw const CloudIssue('review');
  }
  final previous = _validateIndex(() => CloudObjects.read(doc?.raw));
  final identities = <String, String>{};
  final snap = await _validateLocal(() => snapshot(db, identities: identities));
  if (onboarding) {
    if (background || direction != null || !canApply()) {
      throw const CloudIssue('review');
    }
    if (!canInitializeCloud(linked: links.isNotEmpty, records: snap)) {
      throw const CloudIssue('localPresent');
    }
    if (head != null) {
      onRestore?.call();
    }
  }
  final local = await _validateLocal(() async {
    await checkSnapshot(db, snap);
    return _pack(
      {
        for (final e in snap.entries)
          e.key: [for (final r in e.value) RowData.from(r)],
      },
      folder,
      identities,
    );
  });
  Future<void> guard(DatabaseExecutor t) async {
    if (fingerprint != await _fingerprint(t)) {
      throw const CloudIssue('changed');
    }
  }

  final CloudStorage destination = head == null && !background
      ? IndexCreationStorage(remote, () async {
          await guard(db);
          if (!canApply()) {
            throw const CloudIssue('changed');
          }
        })
      : remote;
  await guard(db);
  if (remote is RemoteFiles) remote.checkCancelled();
  final headHash = head == null ? null : cloudHash(head.bytes);
  final token = _jsonHash([
    fingerprint,
    headHash,
    compatible ? null : head?.tag,
    cloud,
    local.map,
  ]);
  CloudMap next;
  if (direction != null) {
    if (!['download', 'upload'].contains(direction) || approved != token) {
      throw const CloudIssue('changed');
    }
    next = direction == 'download' ? cloud : local.map;
  } else if (head == null) {
    next = local.map;
  } else if (onboarding) {
    next = cloud;
  } else if (link == null || link['dataset'] != dataset) {
    if (mapEquals(cloud, local.map)) {
      next = local.map;
    } else {
      throw CloudChoice(token, true);
    }
  } else {
    // A local revert (or deletion of a new row) looks unchanged against the
    // old baseline. Do not silently pull the interrupted upload over it.
    if (pending.isNotEmpty) {
      final write = pending.single;
      final before = write['beforeHash'] == headHash;
      final after = write['afterHash'] == headHash;
      // Even equal copies can be stale if the server still shows the old
      // index and the user reverted the local edit while the PUT was pending.
      if (write['pair'] == config['pair'] &&
          write['generation'] == generation &&
          (before || !mapEquals(local.map, cloud)) &&
          (write['localHash'] != _indexHash(local.map) || (!before && !after))) {
        throw CloudChoice(token, false, unconfirmed: true);
      }
    }
    try {
      next = mergeIndex(base, local.map, cloud);
    } on CloudIssue {
      throw CloudChoice(token, false);
    }
  }
  final pull = !mapEquals(next, local.map);
  final push =
      head == null ||
      !mapEquals(next, cloud) ||
      (!background && previous.legacy);
  if (pull && (background || !canApply())) {
    throw const CloudIssue('review');
  }
  final incoming = _Incoming(previous);
  var published = head?.bytes;
  var objects = previous;
  final unpublished = <String>[];
  Directory? temp;
  try {
    if (pull) {
      try {
        await incoming.decode(db, remote, next, local, snap['settings']!);
      } on CloudIssue catch (e) {
        if (e.code == 'conflict' && direction == null) {
          throw CloudChoice(token, false);
        }
        rethrow;
      } on FormatException {
        throw const CloudIssue('recordInvalid');
      } on TypeError {
        throw const CloudIssue('recordInvalid');
      }
      temp = await (await getTemporaryDirectory()).createTemp('hoshie-sync-');
      await incoming.stage(temp, remote, local);
    }
    if (push) {
      final media = (pull ? incoming.images.values : local.files.keys).toSet();
      objects = previous.advance({...next.values, ...media});
      final uploads = objects.names.keys.toSet().difference(
        previous.names.keys.toSet(),
      );
      final report = head == null && !background ? onIndexProgress : null;
      final total = uploads.length + 1;
      var done = 0;
      report?.call(0, total);
      void completed() {
        done++;
        report?.call(done, total);
      }

      final bytes = utf8.encode(
        jsonEncode({
          'format': cloudIndexFormat,
          'dataset': dataset,
          'index': next,
          'media': media.toList(),
          ...objects.fields,
        }),
      );
      if (bytes.length > 16 * imageMB) {
        throw const CloudIssue('limit');
      }
      for (final hash in uploads) {
        final body =
            local.bodies[hash] ?? await _localBytes(local.files[hash]!);
        final id = objects.names[hash]!;
        await putCloudObject(destination, hash, body, compatible, objectId: id);
        unpublished.add(id);
        completed();
      }
      await guard(db);
      if (background) {
        final currentConfig = await _config();
        if (currentConfig == null ||
            currentConfig['pair'] != config['pair'] ||
            usesCompatibility(currentConfig) != compatible) {
          throw const CloudIssue('changed');
        }
      }
      if ((onboarding || (head == null && (link != null || editedTarget))) &&
          !canApply()) {
        throw const CloudIssue('changed');
      }
      // Commit the recovery record before sending head.json. A second worker
      // with the old fingerprint cannot publish or acknowledge this attempt.
      if (remote is RemoteFiles) remote.checkCancelled();
      await db.transaction((t) async {
        await guard(t);
        await t.insert('cloud_pending', {
          'id': 1,
          'attempt': cloudNonce(),
          'pair': config['pair'],
          'generation': generation,
          'localHash': _indexHash(local.map),
          'beforeHash': headHash,
          'afterHash': cloudHash(bytes),
        }, conflictAlgorithm: ConflictAlgorithm.replace);
        fingerprint = await _fingerprint(t);
      });
      // Once publication starts a timeout may mean success. Only a definite
      // conditional rejection proves the new names are still private.
      final candidates = unpublished.toList();
      unpublished.clear();
      try {
        await publishCloudIndex(
          destination,
          _indexName,
          head,
          bytes,
          compatible,
        );
      } on CloudIssue catch (e) {
        if (head != null && e.code == 'race') unpublished.addAll(candidates);
        rethrow;
      }
      published = bytes;
      completed();
    }
    if (compatible && pull && !push) {
      final latest = await remote.read(_indexName);
      if (latest == null || cloudHash(latest.bytes) != cloudHash(head.bytes)) {
        throw const CloudIssue('race');
      }
    }
    Future<void> commit(Transaction t) async {
      final current = (await t.query('local_dataset')).single;
      await t.update('local_changes', {'dirty': 0}, where: 'dirty=1');
      await t.insert('cloud_link', {
        'id': 1,
        'pair': config['pair'],
        'generation': current['generation'],
        'dataset': dataset,
        'baseline': jsonEncode(next),
        'lastSync': DateTime.now().millisecondsSinceEpoch,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      await t.delete('cloud_pending');
    }

    if (pull) {
      await replaceSnapshot(
        db,
        folder,
        temp!,
        incoming.data,
        beforeCloud: (t) async {
          await guard(t);
          if (!canApply()) {
            throw const CloudIssue('review');
          }
        },
        identities: incoming.uid,
        afterCloud: commit,
      );
    } else {
      await db.transaction((t) async {
        await guard(t);
        await commit(t);
      });
    }
    if (remote is ReclaimableStorage &&
        published != null &&
        objects.retired.isNotEmpty) {
      await collectCloudObjects(remote, published, compatible);
    }
    return pull;
  } finally {
    if (remote is ReclaimableStorage) {
      for (final id in unpublished) {
        try {
          await remote.deleteObject(id);
        } catch (_) {
          break;
        }
      }
    }
    if (temp != null) {
      try {
        await temp.delete(recursive: true);
      } catch (_) {}
    }
  }
}

@pragma('vm:entry-point')
void hoshieWorker() {
  Workmanager().executeTask((name, input) async {
    if (name != _task) return true;
    final pair = input?['pair'];
    Future<void> record(String? code) async {
      if (pair is! String) return;
      try {
        if (code == null) {
          await _vault.delete(key: _workerNotice);
        } else {
          await _vault.write(
            key: _workerNotice,
            value: jsonEncode({'pair': pair, 'code': code}),
          );
        }
      } catch (_) {
        // A notification failure must not change the worker's retry result.
      }
    }

    try {
      final c = await _config();
      if (c?['folder'] != 'hoshie-app-data') {
        return true;
      }
      if (c == null || c['minutes'] == '0' || c['pair'] != input?['pair']) {
        return true;
      }
      if (await cloudAuthPaused(c)) return true;
      final db = await openStore();
      final remote = RemoteFiles(c);
      try {
        await runCloud(
          db,
          await getApplicationDocumentsDirectory(),
          c,
          remote,
          canApply: () => false,
          background: true,
        );
      } finally {
        remote.close();
        if (remote.unauthorized) await _pauseAuth(c);
      }
      await record(null);
      return true;
    } on CloudChoice catch (choice) {
      await record(choice.status);
      return true;
    } on CloudIssue catch (e) {
      // The durable pause is also the foreground notice. Do not enqueue a
      // WorkManager retry or leave a stale notice after a credential edit.
      if (e.code == 'HTTP 401') return true;
      // A background pull is deferred normally until a safe screen opens.
      if (e.code != 'review') await record(e.code);
      return e.code == 'review' || e.code == 'missing';
    } catch (e) {
      await record(_errorCode(e));
      return false;
    }
  });
}

Future<void> _schedule(CloudMap? config) async {
  // Windows uses CloudRunner's timer while the app is running.
  if (Platform.isWindows) return;
  await Workmanager().initialize(hoshieWorker);
  await Workmanager().cancelByUniqueName(_task);
  if (config == null) {
    return;
  }
  final minutes = int.parse(config['minutes']!);
  if (minutes == 0) {
    return;
  }
  final duration = Duration(minutes: minutes);
  await Workmanager().registerPeriodicTask(
    _task,
    _task,
    frequency: duration,
    initialDelay: duration,
    inputData: {'pair': config['pair']},
    constraints: Constraints(networkType: NetworkType.connected),
  );
}

bool canInitializeCloud({
  required bool linked,
  required Map<String, List<dynamic>> records,
}) =>
    !linked &&
    [
      'orders',
      'artists',
      'characters',
      'artist_events',
    ].every((name) => records[name]?.isEmpty == true);

class CloudRunner extends ChangeNotifier {
  RemoteFiles? _syncRemote;
  bool _editingConnection = false;
  bool _authPaused = false;
  bool _reviewPaused = false;
  bool get paused => _authPaused || _reviewPaused;
  set paused(bool value) {
    _reviewPaused = value;
    if (!value) _authPaused = false;
  }

  void _stopForAuth() {
    _authPaused = true;
    _queued = false;
    status = 'authPaused';
  }

  Future<void> _rememberUnauthorized(CloudMap c) async {
    _stopForAuth();
    try {
      await _pauseAuth(c);
    } catch (_) {
      // Keep this session paused even if secure storage is unavailable.
    }
  }

  void beginConnectionEdit() {
    _editingConnection = true;
    _syncRemote?.cancel();
  }

  void endConnectionEdit() {
    _editingConnection = false;
    retryWhenVisible();
  }

  String? _lastNotice;
  String? _pendingNotice;

  void showAutoIssue(String code) {
    if (code.isEmpty || code == _lastNotice) return;
    final context = uploadSurface;
    if (context == null) {
      _pendingNotice = code;
      return;
    }
    _pendingNotice = null;
    _lastNotice = code;
    message(context, _c(code));
  }

  void clearNotices() {
    _lastNotice = null;
    _pendingNotice = null;
  }

  Future<void> _readWorkerNotice() async {
    try {
      final raw = await _vault.read(key: _workerNotice);
      if (raw == null) return;
      final saved = _strings(jsonDecode(raw));
      await _vault.delete(key: _workerNotice);
      if (saved['pair'] == config?['pair']) showAutoIssue(saved['code']!);
    } catch (_) {
      // Keep foreground sync available even if the notice cannot be read.
    }
  }

  final surfaces = <CloudSyncSurface<StatefulWidget>, ModalRoute<dynamic>>{};
  _HomeState? _owner;
  bool _queued = false;
  bool _scheduled = false;
  bool _waitingForPull = false;

  void requestUpload() {
    if (config == null || paused) return;
    _queued = true;
    retryWhenVisible();
  }

  BuildContext? get activeSurface => _surface(pull: true);
  BuildContext? get uploadSurface => _surface(pull: false);
  BuildContext? _surface({required bool pull}) {
    if (!_canSync ||
        (pull && WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed)) {
      return null;
    }
    for (final entry in surfaces.entries) {
      if (entry.value.isCurrent &&
          entry.key.mounted &&
          (pull ? entry.key.allowsCloudPull : entry.key.allowsCloudUpload)) {
        return entry.key.context;
      }
    }
    return null;
  }

  void _detach(_HomeState home) {
    if (_owner == home) {
      _startupSync?.cancel();
      timer?.cancel();
      _owner = null;
      _queued = false;
      _waitingForPull = false;
      clearNotices();
    }
  }

  void retryWhenVisible() {
    if (_pendingNotice != null) {
      Timer.run(() {
        if (_pendingNotice != null) showAutoIssue(_pendingNotice!);
      });
    }
    if ((!_queued && !_waitingForPull) ||
        _scheduled ||
        checking ||
        busy ||
        paused) {
      return;
    }
    _scheduled = true;
    Timer.run(() {
      _scheduled = false;
      final home = _owner;
      if (home != null &&
          home.mounted &&
          ((_queued && uploadSurface != null) ||
              (_waitingForPull && activeSurface != null))) {
        tick(home, force: true);
      }
    });
  }

  Future<bool> verifyEdit(
    Database db,
    CloudMap original,
    CloudMap candidate,
    bool save,
    Future<bool> Function(bool) approve,
    bool Function() active,
  ) async {
    if (busy || checking || !mapEquals(config, original)) {
      throw const CloudIssue('busy');
    }
    final client = RemoteFiles(candidate);
    busy = true;
    indexPhase = _connecting(candidate);
    notifyListeners();
    try {
      await client.probe();
      if (!save) {
        return true;
      }
      Future<String?> readDataset() async {
        final head = await client.read(_indexName);
        if (head != null &&
            !usesCompatibility(candidate) &&
            !strongTag(head.tag)) {
          throw const CloudIssue('etag');
        }
        return editedCloudDataset(head);
      }

      final dataset = await readDataset();
      final rows = await db.rawQuery(
        'SELECT dataset FROM cloud_link WHERE pair=? AND generation=(SELECT generation FROM local_dataset)',
        [original['pair']],
      );
      final same =
          dataset != null &&
          rows.length == 1 &&
          rows.single['dataset'] == dataset;
      final updated = Map<String, String>.of(candidate);
      if (!same) {
        indexPhase = '';
        notifyListeners();
        if (!active() || !await approve(dataset == null) || !active()) {
          return false;
        }
        indexPhase = _connecting(candidate);
        notifyListeners();
        if (await readDataset() != dataset) {
          throw const CloudIssue('changed');
        }
        updated['pair'] = cloudNonce();
        updated['editedTarget'] = '1';
      }
      if (!active() || !mapEquals(config, original)) {
        throw const CloudIssue('changed');
      }
      updated['authRevision'] = cloudNonce();
      await _saveCloudConfig(updated);
      config = updated;
      _authPaused = false;
      clearNotices();
      try {
        await _clearAuthPause(original);
      } catch (_) {
        // The old revision is no longer used.
      }
      if (!same) {
        paused = true;
        last = null;
        status = 'review';
        try {
          await _schedule(updated);
        } catch (_) {
          status = 'schedule';
        }
      } else if (!paused) {
        status = '';
        next = DateTime.now();
      } else if (status == 'authPaused') {
        // Verification must not clear an independent data review.
        status = 'review';
      }
      return true;
    } finally {
      client.close();
      indexPhase = '';
      busy = false;
      notifyListeners();
      retryWhenVisible();
    }
  }

  final indexProgress = ValueNotifier<(int, int)>((0, 0));
  String _connecting(CloudMap cfg) =>
      cfg['kind'] == 'S3' ? 'connectS3' : 'connectDav';
  Future<void> testConnection(RemoteFiles client, CloudMap cfg) async {
    if (busy) {
      throw const CloudIssue('busy');
    }
    busy = true;
    indexPhase = _connecting(cfg);
    notifyListeners();
    try {
      await client.probe();
    } finally {
      indexPhase = '';
      busy = false;
      notifyListeners();
      retryWhenVisible();
    }
  }

  String indexPhase = '';
  bool get connecting => indexPhase == 'connectDav' || indexPhase == 'connectS3';
  bool get blockingTransfer => indexPhase.isNotEmpty && !connecting;
  CloudMap? config;
  bool busy = false;
  String status = '';
  int pending = 0;
  DateTime? last;
  Timer? timer;
  Timer? _startupSync;
  DateTime next = DateTime.now();
  bool checking = false;
  Future<void> statusFrom(Database db) async {
    await _makeState(db);
    final rows = await db.rawQuery(
      'SELECT lastSync FROM cloud_link WHERE pair=? AND generation=(SELECT generation FROM local_dataset)',
      [config?['pair']],
    );
    last = rows.isEmpty
        ? null
        : DateTime.fromMillisecondsSinceEpoch(rows.first['lastSync'] as int);
    pending =
        Sqflite.firstIntValue(
          await db.rawQuery('SELECT count(*) FROM local_changes WHERE dirty=1'),
        ) ??
        0;
  }

  Future<void> start(_HomeState home) async {
    _owner = home;
    try {
      config = await _config();
      if (config != null && config?['folder'] != 'hoshie-app-data') {
        paused = true;
        status = 'folderNote';
      }
      if (!home.mounted) {
        return;
      }
      if (config != null) {
        await statusFrom(home.widget.db);
      }
      notifyListeners();
      if (!home.mounted) {
        return;
      }
      startSyncTimer();
    } catch (e) {
      status = _errorCode(e);
      if (home.mounted) showAutoIssue(status);
      notifyListeners();
    }
  }

  void startSyncTimer() {
    final home = _owner;
    if (home == null || !home.mounted) return;
    timer?.cancel();
    _startupSync?.cancel();
    timer = Timer.periodic(const Duration(seconds: 5), (_) => tick(home));
    if (config == null) return;
    _startupSync = Timer(const Duration(milliseconds: 400), () {
      if (home.mounted && _owner == home) tick(home, force: true);
    });
  }

  bool get _canSync {
    final state = WidgetsBinding.instance.lifecycleState;
    return state == AppLifecycleState.resumed ||
        (_windows &&
            (state == AppLifecycleState.inactive || state == AppLifecycleState.hidden));
  }

  // Only a completed transfer can report success. A queued or skipped tick
  // must not inherit the previous sync's status.
  Future<String> tick(
    _HomeState home, {
    bool force = false,
    bool manual = false,
  }) async {
    if (_editingConnection) return 'cancelled';
    // A resume event can also request a sync during startup.
    if (!manual && (_startupSync?.isActive ?? false)) return 'notStarted';
    // A manual refresh can arrive before the desktop lifecycle or the
    // surface registry is ready. Recheck the route after every async gap.
    bool manualHome() {
      if (!manual || !home.mounted || !home.allowsCloudUpload) return false;
      final state = WidgetsBinding.instance.lifecycleState;
      if (!_canSync &&
          !(_windows && (state == null || state == AppLifecycleState.detached))) {
        return false;
      }
      final route = ModalRoute.of(home.context);
      if (route == null || !route.isCurrent) return false;
      surfaces[home] = route;
      return true;
    }

    if (!home.mounted ||
        config == null ||
        (paused && !manual) ||
        (!_canSync && !manualHome())) {
      return config == null ? 'off' : 'notStarted';
    }
    if (busy || checking) {
      _queued = _queued || force;
      return 'busy';
    }
    if (manual) _startupSync?.cancel();
    final requested =
        force || _queued || (_waitingForPull && activeSurface != null);
    if (_waitingForPull && !requested) return 'deferredPull';
    if (requested && uploadSurface == null && !manualHome()) {
      _queued = true;
      return 'notStarted';
    }
    _queued = false;
    if (activeSurface != null) _waitingForPull = false;
    checking = true;
    var attempted = false;
    try {
      final db = home.widget.db;
      final now = DateTime.now();
      if (!requested && now.isBefore(next)) {
        return 'notStarted';
      }
      attempted = true;
      if (requested && !manual) await _readWorkerNotice();
      await statusFrom(db);
      if (_editingConnection) return 'cancelled';
      if (busy || config == null || !home.mounted) {
        return busy ? 'busy' : 'notStarted';
      }
      final minutes = int.tryParse(config!['minutes'] ?? '');
      if (minutes == null || minutes < 0) throw const CloudIssue('localConfig');
      final due =
          minutes > 0 &&
          (last == null || now.difference(last!).inMinutes >= minutes);
      if (!requested && !due && pending == 0 && status.isEmpty) {
        return 'notStarted';
      }
      if (!manual && await cloudAuthPaused(config!)) {
        _stopForAuth();
        return status;
      }
      if (_editingConnection || !home.mounted) return 'cancelled';
      bool safe() => home.mounted && activeSurface != null;
      if (uploadSurface == null && !manualHome()) {
        _queued = true;
        return 'notStarted';
      }
      if (last == null || config?['folder'] != 'hoshie-app-data') {
        status = 'review';
        paused = true;
        notifyListeners();
        return status;
      }
      final changed = await transfer(
        db,
        home.widget.folder,
        config!,
        safe,
        automatic: !manual,
        confirmMissing: () async {
          if (!safe()) {
            return false;
          }
          return confirmIndexRebuild(activeSurface!);
        },
      );
      if (home.mounted) {
        for (final surface in surfaces.keys.toList()) {
          if (surface.mounted) {
            surface.onCloudReload();
          }
        }
      }
      if (changed && home.mounted) {
        home.widget.refreshLanguage();
        await home.reload();
      }
      return _authPaused ? status : 'done';
    } on CloudChoice catch (choice) {
      status = choice.status;
      paused = true;
      return status;
    } catch (e) {
      if (e is CloudIssue && e.code == 'cancelled') {
        attempted = false;
        return 'cancelled';
      }
      if (e is CloudIssue && e.code == 'review') {
        // Do not replace local data underneath an open editor.
        _waitingForPull = true;
        if (uploadSurface != null && activeSurface == null) {
          status = 'deferredPull';
        }
        return 'deferredPull';
      }
      if (e is CloudIssue && e.code == 'HTTP 401' && _authPaused) {
        return 'authPaused';
      }
      status = _errorCode(e);
      if (status == 'missing') {
        paused = true;
      }
      return status;
    } finally {
      if (attempted && status.isNotEmpty) {
        next = DateTime.now().add(const Duration(seconds: 60));
        if (!manual && home.mounted) showAutoIssue(status);
      }
      checking = false;
      notifyListeners();
      retryWhenVisible();
    }
  }

  Future<void> changeMode(CloudMap configToSave) async {
    if (busy || checking) {
      throw const CloudIssue('busy');
    }
    busy = true;
    notifyListeners();
    final remote = RemoteFiles(configToSave);
    _syncRemote = remote;
    try {
      await remote.probe();
      remote.checkCancelled();
      await _saveCloudConfig(configToSave);
      config = configToSave;
      if (!paused) {
        status = '';
      }
    } finally {
      _syncRemote = null;
      remote.close();
      if (remote.unauthorized) await _rememberUnauthorized(configToSave);
      busy = false;
      notifyListeners();
      retryWhenVisible();
    }
  }

  Future<bool> transfer(
    Database db,
    Directory folder,
    CloudMap c,
    bool Function() safe, {
    bool setup = false,
    bool automatic = false,
    bool onboarding = false,
    String? direction,
    String? approved,
    Future<bool> Function()? confirmMissing,
  }) async {
    if (busy) {
      throw const CloudIssue('busy');
    }
    _startupSync?.cancel();
    busy = true;
    notifyListeners();
    final remote = RemoteFiles(c);
    _syncRemote = remote;
    try {
      if (setup) {
        indexPhase = _connecting(c);
        notifyListeners();
        await remote.probe();
        if (!safe()) throw const CloudIssue('review');
      }
      final changed = await runCloud(
        db,
        folder,
        c,
        remote,
        canApply: safe,
        direction: direction,
        approved: approved,
        confirmMissing: confirmMissing,
        onboarding: onboarding && setup,
        onRestore: () {
          indexPhase = 'cloudLoading';
          notifyListeners();
        },
        onIndexProgress: (done, total) {
          indexProgress.value = (done, total);
        },
        onIndexStart: (rebuild) {
          if (!safe()) throw const CloudIssue('review');
          indexProgress.value = (0, 0);
          indexPhase = rebuild ? 'indexRebuilding' : 'indexCreating';
          notifyListeners();
        },
      );
      if (changed) {
        await loadConfig(db);
        try {
          await reschedule(db);
        } catch (_) {}
      }
      if (setup) {
        await _saveCloudConfig(c);
        config = c;
      }
      await statusFrom(db);
      if (!automatic && !setup && !remote.unauthorized) {
        try {
          await _clearAuthPause(c);
        } catch (_) {
          // A storage error cannot undo an already committed transfer.
          if (_authPaused) {
            status = 'authPauseStorage';
            return changed;
          }
        }
      }
      paused = false;
      status = '';
      clearNotices();
      _waitingForPull = false;
      next = DateTime.now();
      if (setup) {
        try {
          await _schedule(c);
        } catch (_) {
          status = 'schedule';
        }
      }
      return changed;
    } finally {
      _syncRemote = null;
      indexPhase = '';
      indexProgress.value = (0, 0);
      remote.close();
      if (remote.unauthorized && !setup) await _rememberUnauthorized(c);
      busy = false;
      notifyListeners();
      retryWhenVisible();
    }
  }
}

final cloudRunner = CloudRunner();
String _errorCode(Object e) => e is CloudIssue
    ? e.code
    : e is FormatException
    ? 'invalid'
    : 'failed';
