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
const _indexName = 'head.json';
final _digestName = RegExp(r'^[0-9a-f]{64}$');
final _identity = RegExp(r'^[0-9a-f]{32}$');
String _jsonHash(Object? o) => cloudHash(utf8.encode(jsonEncode(o)));
CloudMap _strings(Object? x) => Map<String, String>.from(x as Map);
Future<CloudMap?> _config() async {
  final text = await _vault.read(key: _slot);
  return text == null ? null : _strings(jsonDecode(text));
}

Future<void> _makeState(Database db) =>
    db.execute('''CREATE TABLE IF NOT EXISTS cloud_link(
  id INTEGER PRIMARY KEY CHECK(id=1),pair TEXT NOT NULL,generation TEXT NOT NULL,
  dataset TEXT NOT NULL,baseline TEXT NOT NULL,lastSync INTEGER NOT NULL)''');
Future<String> _fingerprint(DatabaseExecutor db) async => _jsonHash([
  await db.query('local_dataset'),
  await db.query(
    'local_changes',
    columns: ['uid', 'revision', 'localId'],
    orderBy: 'uid',
  ),
  await db.query('settings', orderBy: 'key'),
  await db.query('cloud_link'),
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
Future<CloudPack> _pack(
  Snapshot data,
  Directory folder,
  List<RowData> refs,
) async {
  final result = CloudPack();
  final ids = {
    for (final r in refs) '${r['entity']}_${r['localId']}': r['uid'],
  };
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
      final uid = ids[key] as String;
      final bindings = <String, String>{};
      void bind(String t, Object? id) {
        final ref = '${t}_$id';
        bindings[ref] = ids[ref] as String;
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
  CloudChoice(this.token, this.initial);
}

Future<List<int>> _fetch(CloudStorage remote, String digest) async {
  requireBackup(_digestName.hasMatch(digest));
  final got = await remote.read('obj-$digest');
  requireBackup(got != null && cloudHash(got.bytes) == digest);
  return got!.bytes;
}

class _Incoming {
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
    requireBackup(_single.every(index.containsKey));
    var total = 0;
    final bindings = <CloudMap>[];
    for (final key in index.keys.toList()..sort()) {
      final digest = index[key]!;
      final bytes = local.bodies[digest] ?? (await _fetch(remote, digest));
      total += bytes.length;
      if (total > 64 * imageMB) {
        throw const CloudIssue('limit');
      }
      final value = jsonDecode(utf8.decode(bytes));
      if (_single.contains(key)) {
        data[key] = [for (final row in value as List) RowData.from(row as Map)];
        continue;
      }
      final table = key.substring(0, key.lastIndexOf('_'));
      requireBackup(_parents.contains(table));
      final row = RowData.from(value['row'] as Map);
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
          ? await _fetch(remote, entry.value)
          : await f.readAsBytes();
      total += bytes.length;
      if (total > 512 * imageMB || bytes.length > 10 * imageMB) {
        throw const CloudIssue('limit');
      }
      requireBackup(cloudHash(bytes) == entry.value);
      requireBackup(
        avatarFormat('a.png', bytes) || avatarFormat('a.jpg', bytes),
      );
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
  final fingerprint = await _fingerprint(db);
  final links = await db.query('cloud_link');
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
      : _strings(jsonDecode(link['baseline'] as String));
  final compatible = usesCompatibility(config);
  final head = !background && link == null
      ? await retryIndexRequest(() => remote.read(_indexName))
      : await remote.read(_indexName);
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
  final doc = head == null ? null : jsonDecode(utf8.decode(head.bytes)) as Map;
  if (doc != null) {
    requireBackup(
      acceptsIndexFormat(doc['format']) &&
          _identity.hasMatch(doc['dataset'] as String),
    );
  }
  final dataset = direction == 'upload'
      ? cloudNonce()
      : (doc?['dataset'] as String? ?? cloudNonce());
  final cloud = doc == null ? <String, String>{} : _strings(doc['index']);
  requireBackup(cloud.values.every(_digestName.hasMatch));
  if (link != null && background && link['dataset'] != dataset) {
    throw const CloudIssue('review');
  }
  final snap = await snapshot(db);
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
  await checkSnapshot(db, snap);
  final local = await _pack(
    {
      for (final e in snap.entries)
        e.key: [for (final r in e.value) RowData.from(r)],
    },
    folder,
    await db.query('local_changes', where: 'localId IS NOT NULL'),
  );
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
  final token = _jsonHash([
    fingerprint,
    head == null ? null : cloudHash(head.bytes),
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
      (!background && doc?['format'] == 'HoshiePre1');
  if (pull && (background || !canApply())) {
    throw const CloudIssue('review');
  }
  final incoming = _Incoming();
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
      }
      temp = await (await getTemporaryDirectory()).createTemp('hoshie-sync-');
      await incoming.stage(temp, remote, local);
    }
    if (push) {
      final known = cloud.values.toSet();
      final sent = <String>{
        if (doc != null)
          ...List<String>.from(doc['media'] as List? ?? const []),
      };
      final objects = next.values.toSet().difference(known);
      final report = head == null && !background ? onIndexProgress : null;
      final total = objects.length + local.files.length + 1;
      var done = 0;
      report?.call(0, total);
      void completed() {
        done++;
        report?.call(done, total);
      }

      for (final hash in objects) {
        final bytes = local.bodies[hash]!;
        final body = jsonDecode(utf8.decode(bytes));
        final rows = body is List ? body : [body['row']];
        for (final row in rows) {
          for (final key in ['avatar', 'photo']) {
            final id = row[key];
            if (id is String && id.isNotEmpty && sent.add(id)) {
              final file = local.files[id]!;
              await putCloudObject(
                destination,
                id,
                await file.readAsBytes(),
                compatible,
              );
              completed();
            }
          }
        }
        await putCloudObject(destination, hash, bytes, compatible);
        completed();
      }
      final bytes = utf8.encode(
        jsonEncode({
          'format': cloudIndexFormat,
          'dataset': dataset,
          'index': next,
          'media': (pull ? incoming.images.values : local.files.keys)
              .toSet()
              .toList(),
        }),
      );
      if (bytes.length > 16 * imageMB) {
        throw const CloudIssue('limit');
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
      await publishCloudIndex(destination, _indexName, head, bytes, compatible);
      completed();
    }
    if (compatible && pull && !push) {
      final latest = await remote.read(_indexName);
      if (latest == null ||
          head == null ||
          cloudHash(latest.bytes) != cloudHash(head.bytes)) {
        throw const CloudIssue('race');
      }
    }
    Future<void> commit(Transaction t) async {
      if (pull) {
        for (final e in incoming.uid.entries) {
          final i = e.key.lastIndexOf('_');
          final changed = await t.update(
            'local_changes',
            {'uid': e.value},
            where: 'entity=? AND localId=?',
            whereArgs: [
              e.key.substring(0, i),
              int.parse(e.key.substring(i + 1)),
            ],
          );
          requireBackup(changed == 1);
        }
      }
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
        afterCloud: commit,
      );
    } else {
      await db.transaction((t) async {
        await guard(t);
        await commit(t);
      });
    }
    return pull;
  } finally {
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
    try {
      if (name != _task) {
        return true;
      }
      final c = await _config();
      if (c?['folder'] != 'hoshie-app-data') {
        return true;
      }
      if (c == null || c['minutes'] == '0' || c['pair'] != input?['pair']) {
        return true;
      }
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
      }
      return true;
    } on CloudChoice {
      return true;
    } on CloudIssue catch (e) {
      return e.code == 'review' || e.code == 'missing';
    } catch (_) {
      return false;
    }
  });
}

Future<void> _schedule(CloudMap? config) async {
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
  final surfaces = <CloudSyncSurface<StatefulWidget>, ModalRoute<dynamic>>{};
  _HomeState? _owner;
  bool _queued = false;
  bool _scheduled = false;

  BuildContext? get activeSurface {
    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return null;
    }
    for (final entry in surfaces.entries) {
      if (entry.value.isCurrent && entry.key.mounted && entry.key.allowsCloudPull) {
        return entry.key.context;
      }
    }
    return null;
  }

  void _detach(_HomeState home) {
    if (_owner == home) {
      timer?.cancel();
      _owner = null;
      _queued = false;
    }
  }

  void retryWhenVisible() {
    if (!_queued || _scheduled || checking || busy || paused) {
      return;
    }
    _scheduled = true;
    Timer.run(() {
      _scheduled = false;
      final home = _owner;
      if (_queued && home != null && home.mounted && activeSurface != null) {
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
      await _vault.write(key: _slot, value: jsonEncode(updated));
      config = updated;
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
  CloudMap? config;
  bool busy = false;
  String status = '';
  int pending = 0;
  DateTime? last;
  Timer? timer;
  DateTime next = DateTime.now();
  bool checking = false, paused = false;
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
      timer?.cancel();
      timer = Timer.periodic(const Duration(seconds: 5), (_) => tick(home));
      await tick(home, force: true);
    } catch (_) {
      status = 'failed';
      notifyListeners();
    }
  }

  Future<void> tick(
    _HomeState home, {
    bool force = false,
    bool manual = false,
  }) async {
    if (!home.mounted ||
        config == null ||
        (paused && !manual) ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    if (busy || checking) {
      _queued = _queued || force;
      return;
    }
    final requested = force || _queued;
    if (activeSurface == null && requested) {
      _queued = true;
      return;
    }
    _queued = false;
    checking = true;
    try {
      final db = home.widget.db;
      final now = DateTime.now();
      if (!requested && now.isBefore(next)) {
        return;
      }
      await statusFrom(db);
      if (busy || config == null || !home.mounted) {
        return;
      }
      final minutes = int.parse(config!['minutes']!);
      final due =
          minutes > 0 &&
          (last == null || now.difference(last!).inMinutes >= minutes);
      if (!requested && !due && pending == 0 && status.isEmpty) {
        return;
      }
      bool safe() => home.mounted && activeSurface != null;
      if (!safe()) {
        _queued = true;
        return;
      }
      if (last == null || config?['folder'] != 'hoshie-app-data') {
        status = 'review';
        paused = true;
        notifyListeners();
        return;
      }
      final changed = await transfer(
        db,
        home.widget.folder,
        config!,
        safe,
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
        if (home.mounted) {
          await home._syncArtists.currentState?.reload();
        }
      }
    } on CloudChoice {
      status = 'conflict';
      paused = true;
    } catch (e) {
      if (e is CloudIssue && e.code == 'review') {
        // A route or lifecycle change interrupted this foreground pull.
        _queued = true;
        return;
      }
      status = _errorCode(e);
      if (status == 'missing') {
        paused = true;
      }
    } finally {
      if (status != '') {
        next = DateTime.now().add(const Duration(seconds: 60));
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
    try {
      await remote.probe();
      await _vault.write(key: _slot, value: jsonEncode(configToSave));
      config = configToSave;
      if (!paused) {
        status = '';
      }
    } finally {
      remote.close();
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
    bool onboarding = false,
    String? direction,
    String? approved,
    Future<bool> Function()? confirmMissing,
  }) async {
    if (busy) {
      throw const CloudIssue('busy');
    }
    busy = true;
    notifyListeners();
    final remote = RemoteFiles(c);
    try {
      if (setup) {
        indexPhase = _connecting(c);
        notifyListeners();
        await remote.probe();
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
        await _vault.write(key: _slot, value: jsonEncode(c));
        config = c;
      }
      await statusFrom(db);
      paused = false;
      status = '';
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
      indexPhase = '';
      indexProgress.value = (0, 0);
      remote.close();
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
