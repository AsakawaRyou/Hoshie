part of 'main.dart';

const backupTables = [
  'prefs',
  'settings',
  'profile',
  'options',
  'artists',
  'characters',
  'orders',
  'order_characters',
  'currencies',
  'payments',
  'currency_order',
  'order_tags',
  ...journalTables,
  'artist_events',
];
const mediaColumns = {
  'profile': 'avatar',
  'characters': 'avatar',
  'orders': 'photo',
};
const prefixes = {
  'profile': 'profile',
  'characters': 'avatar',
  'orders': 'art',
};
typedef Snapshot = Map<String, List<RowData>>;

void requireBackup(bool valid) {
  if (!valid) {
    throw const FormatException('Hoshie backup');
  }
}

CloudMap backupIdentities(Snapshot data, Object? raw) {
  requireBackup(raw is Map);
  final ids = _strings(raw);
  final expected = {
    'profile_1',
    'preferences_1',
    for (final table in _parents)
      for (final row in data[table]!) '${table}_${row['id']}',
  };
  requireBackup(
    ids.length == expected.length &&
        expected.every(ids.containsKey) &&
        ids.values.every(_identity.hasMatch) &&
        ids.values.toSet().length == ids.length,
  );
  return ids;
}

Future<Snapshot> snapshot(Database db, {CloudMap? identities}) =>
    db.transaction((t) async {
      final data = <String, List<RowData>>{};
      for (final table in backupTables) {
        data[table] = await t.query(table);
      }
      if (identities != null) {
        final refs = await t.query(
          'local_changes',
          columns: ['entity', 'localId', 'uid'],
          where: 'localId IS NOT NULL',
        );
        identities.addAll(
          backupIdentities(data, {
            for (final r in refs) '${r['entity']}_${r['localId']}': r['uid'],
          }),
        );
      }
      return data;
    });

Set<String> referenced(Snapshot data) {
  final result = <String>{};
  for (final entry in mediaColumns.entries) {
    for (final row in data[entry.key]!) {
      final file = row[entry.value] as String;
      if (file.isEmpty) {
        continue;
      }
      requireBackup(
        RegExp('^${prefixes[entry.key]}_[0-9]+\\.img\$').hasMatch(file) &&
            result.add(file),
      );
    }
  }
  return result;
}

void upgradeExchangeBackup(Map<String, dynamic> content) {
  for (final table in ['payments', 'refunds']) {
    content[table] = [
      for (final row in content[table] as List)
        {...Map<String, Object?>.from(row as Map), ...exchangeDefaults},
    ];
  }
}

Future<void> checkSnapshot(Database db, Snapshot data) async {
  for (final table in backupTables) {
    final columns = await db.rawQuery('PRAGMA table_info($table)');
    for (final row in data[table]!) {
      requireBackup(row.length == columns.length);
      for (final col in columns) {
        final key = col['name'] as String;
        final value = row[key];
        requireBackup(row.containsKey(key));
        if (value == null) {
          requireBackup(col['notnull'] == 0 && col['pk'] == 0);
        } else {
          requireBackup(col['type'] == 'TEXT' ? value is String : value is int);
        }
      }
      if (table == 'payments' || table == 'refunds') {
        requireBackup([0, 1].contains(row['manualAmount']));
        requireBackup(
          row['rateSource'] == ''
              ? row['exchangeRate'] == '' && row['rateUpdatedAt'] == ''
              : row['rateSource'] == 'Frankfurter v2' &&
                    validDay(row['rateUpdatedAt']) &&
                    validRate(row['exchangeRate'] as String),
        );
      }
      if (row.containsKey('id')) {
        requireBackup((row['id'] as int) > 0);
      }
    }
  }
  for (final row in data['characters']!) {
    requireBackup((row['name'] as String).trim().isNotEmpty);
  }
  final artistIds = data['artists']!.map((a) => a['id']).toSet();
  for (final e in data['artist_events']!) {
    requireBackup(
      artistIds.contains(e['artistId']) &&
          validDay(e['day']) &&
          (e['title'] as String).trim().isNotEmpty,
    );
    requireBackup(e['alert'] == '' || validDay(e['alert']));
    for (final k in ['minutes', 'alertMinutes']) {
      final m = e[k] as int;
      requireBackup(m >= -1 && m < 1440);
    }
  }
  for (final o in data['orders']!) {
    for (final k in ['scheduledAlert', 'dueAlert']) {
      requireBackup(validOrderAlarm(o[k]));
    }
  }
  final orders = data['orders']!.map((o) => o['id']).toSet();
  final characters = data['characters']!.map((c) => c['id']).toSet();
  final unique = <(int, int)>{};
  for (final link in data['order_characters']!) {
    requireBackup(
      orders.contains(link['orderId']) &&
          characters.contains(link['characterId']) &&
          unique.add((link['orderId'] as int, link['characterId'] as int)),
    );
  }
  requireBackup(data['orders']!.every((o) => o['characterId'] == null));
  final codes = builtinUnits.keys.toSet();
  for (final row in data['currencies']!) {
    final code = row['code'] as String;
    requireBackup(
      validCode(code) &&
          codes.add(code) &&
          (row['name'] as String).trim().isNotEmpty,
    );
  }
  final listed = <String>{};
  final ranks = <int>{};
  for (final entry in data['currency_order']!) {
    final rank = entry['rank'] as int;
    final code = entry['code'] as String;
    requireBackup(
      rank >= 0 && ranks.add(rank) && codes.contains(code) && listed.add(code),
    );
  }
  final sums = <int, List<int>>{};
  final paidRows = <int, List<RowData>>{};
  for (final row in data['payments']!) {
    final id = row['orderId'] as int;
    final day = row['paidOn'] as String;
    final paid = row['paid'] as int, actual = row['actual'] as int;
    requireBackup(orders.contains(id) && paid > 0 && actual > 0);
    if (day.isNotEmpty) {
      final d = DateTime.parse(day);
      requireBackup(d.year >= 1900 && d.year <= 2200 && dateKey(d) == day);
    }
    paidRows.putIfAbsent(id, () => <RowData>[]).add(row);
    final values = sums.putIfAbsent(id, () => [0, 0]);
    values[0] += paid;
    values[1] += actual;
  }
  final byOrder = <int, List<RowData>>{};
  for (final r in data['refunds']!) {
    requireBackup(orders.contains(r['orderId']) && validDay(r['paidOn']));
    byOrder.putIfAbsent(r['orderId'] as int, () => <RowData>[]).add(r);
  }
  for (final r in data['milestones']!) {
    requireBackup(
      orders.contains(r['orderId']) &&
          validDay(r['day']) &&
          (r['stage'] as String).trim().isNotEmpty,
    );
  }
  for (final r in data['resources']!) {
    requireBackup(
      orders.contains(r['orderId']) && homepage(r['url'] as String) != null,
    );
  }
  for (final o in data['orders']!) {
    final values = sums[o['id']] ?? [0, 0];
    final refunds = byOrder[o['id']] ?? <RowData>[];
    requireBackup(validSequence(paidRows[o['id']] ?? <RowData>[], refunds));
    requireBackup(
      validRefunds(values[0], values[1], refunds) &&
          o['paid'] == values[0] &&
          o['actual'] == values[1] - sumField(refunds, 'actual'),
    );
  }
  final prefs = data['prefs']!;
  requireBackup(
    prefs.length == 1 &&
        prefs.first['id'] == 1 &&
        codes.contains(prefs.first['unit']),
  );
  requireBackup(data['profile']!.length <= 1);
  for (final r in data['settings']!) {
    final v = r['value'] as int;
    const limits = {
      'theme': 2,
      'monochrome': 1,
      'language': 3,
      'ordersNewest': 1,
      'sortOrdered': 1,
      'galleryNewest': 1,
      'characterGrid': 1,
      'artistGrid': 1,
      'autoExchange': 1,
      'exchangeHours': 24,
    };
    if (r['key'] == 'exchangeHours') {
      requireBackup(exchangeIntervals.contains(v));
    }
    requireBackup(v >= 0 && v <= (limits[r['key']] ?? -1));
  }
  final states = <Object?>{};
  final sources = <Object?>{''};
  final tagIds = <int>{};
  for (final o in data['options']!) {
    if (o['category'] == 'stage') {
      requireBackup(classes.contains(o['kind']));
      states.add(o['name']);
    } else if (o['category'] == 'tag') {
      final color = o['tint'];
      requireBackup(
        color is int &&
            color >= 0xff000000 &&
            color <= 0xffffffff &&
            (o['name'] as String).trim().isNotEmpty &&
            tagIds.add(o['id'] as int),
      );
    } else {
      requireBackup(o['category'] == 'platform' && o['tint'] is int);
      sources.add(o['name']);
    }
  }
  requireBackup(states.isNotEmpty);
  final pairs = <(int, int)>{};
  for (final link in data['order_tags']!) {
    final order = link['orderId'] as int, tag = link['tagId'] as int;
    requireBackup(
      orders.contains(order) && tagIds.contains(tag) && pairs.add((order, tag)),
    );
  }
  for (final a in data['artists']!) {
    requireBackup(
      (a['name'] as String).trim().isNotEmpty &&
          (a['url'] == '' || homepage(a['url'] as String) != null),
    );
  }
  for (final o in data['orders']!) {
    requireBackup(
      states.contains(o['stage']) && sources.contains(o['platform']),
    );
    requireBackup(codes.contains(o['currency']) && codes.contains(o['base']));
    requireBackup(
      (o['actual'] as int) >= 0 &&
          (o['paid'] as int) >= 0 &&
          (o['price'] as int) >= (o['paid'] as int),
    );
    for (final k in ['orderedOn', 'scheduled', 'due', 'completedOn']) {
      final value = o[k] as String;
      if (value.isEmpty) {
        continue;
      }
      final d = DateTime.parse(value);
      requireBackup(
        d.year >= 1900 &&
            d.isBefore(DateTime(2200, 1, 2)) &&
            d.toIso8601String().substring(0, 10) == value,
      );
    }
  }
}

Future<void> replaceSnapshot(
  Database db,
  Directory folder,
  Directory temp,
  Snapshot data, {
  Future<void> Function(Transaction)? beforeCloud,
  Future<void> Function(Transaction)? afterCloud,
  CloudMap? identities,
}) async {
  final previous = referenced(await snapshot(db));
  final added = <File>[];
  int index = DateTime.now().microsecondsSinceEpoch;
  try {
    for (final e in mediaColumns.entries) {
      for (final row in data[e.key]!) {
        final old = row[e.value] as String;
        if (old.isEmpty) {
          continue;
        }
        String fresh;
        File file;
        do {
          fresh = '${prefixes[e.key]}_${index++}.img';
          file = File('${folder.path}/$fresh');
        } while (await file.exists());
        added.add(file);
        await File('${temp.path}/$old').copy(file.path);
        row[e.value] = fresh;
      }
    }
    await db.transaction((t) async {
      if (beforeCloud != null) {
        await beforeCloud(t);
      }
      for (final table in backupTables.reversed) {
        await t.delete(table);
      }
      await resetAfterZipRestore(t);
      for (final table in backupTables) {
        for (final row in data[table]!) {
          await t.insert(table, row);
        }
      }
      if (identities != null) {
        for (final e in identities.entries) {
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
      requireBackup((await t.rawQuery('PRAGMA foreign_key_check')).isEmpty);
      if (afterCloud != null) {
        await afterCloud(t);
      }
    });
  } catch (e) {
    for (final f in added) {
      try {
        await f.delete();
      } on FileSystemException catch (_) {}
    }
    rethrow;
  }
  for (final name in previous) {
    await discard(folder, name);
  }
}

class BackupPage extends StatefulWidget {
  final Home home;
  const BackupPage(this.home, {super.key});
  @override
  State<BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends State<BackupPage> {
  bool busy = false;
  String status = '';
  Future<void> _onDrop(String path) async {
    if (!path.toLowerCase().endsWith('.zip')) {
      setState(() => status = tr('请拖入一个 ZIP 备份文件。'));
      return;
    }
    await transfer(true, droppedPath: path);
  }

  Future<void> transfer(bool restore, {String? droppedPath}) async {
    if (busy) {
      return;
    }
    setState(() {
      busy = true;
      status = '';
    });
    final db = widget.home.db;
    final folder = widget.home.folder;
    Directory? work;
    bool restored = false;
    try {
      final temp = await (await getTemporaryDirectory()).createTemp('hoshie_');
      work = temp;
      final json = File('${temp.path}/hoshie.json');
      final args = <String, Object?>{'work': temp.path, 'folder': folder.path};
      if (!restore) {
        final identities = <String, String>{};
        final data = await snapshot(db, identities: identities);
        await checkSnapshot(db, data);
        final files = referenced(data);
        final payload = {
          'format': 'Hoshie',
          'version': 12,
          'uuids': identities,
          'platformPalette': 2,
          'time': DateTime.now().toUtc().toIso8601String(),
          'tables': data,
        };
        await json.writeAsString(jsonEncode(payload), flush: true);
        var size = await json.length();
        requireBackup(size <= 33554432 && files.length <= 50000);
        for (final f in files) {
          final bytes = await File('${folder.path}/$f').length();
          requireBackup(bytes > 0);
          size += bytes;
        }
        requireBackup(size <= 4294967296);
        final names = files.toList();
        args['names'] = names;
        final saved = Platform.isWindows
            ? await saveBackup(temp, folder, names, dateKey(DateTime.now()))
            : await documents.invokeMethod<bool>('export', args);
        if (saved == true) {
          if (_windows && mounted) {
            message(context, tr('备份已保存'));
          } else {
            status = tr('备份已保存');
          }
        }
      } else {
        final opened = Platform.isWindows
            ? await chooseBackup(temp, droppedPath: droppedPath)
            : await documents.invokeMethod<bool>('import', args);
        if (opened != true) {
          return;
        }
        final payload =
            jsonDecode(await json.readAsString()) as Map<String, dynamic>;
        requireBackup(
          payload['format'] == 'Hoshie' &&
              payload['version'] is int &&
              payload['version'] >= 1 &&
              payload['version'] <= 12,
        );
        final time = DateTime.parse(payload['time'] as String).toLocal();
        final content = payload['tables'] as Map<String, dynamic>;
        if (payload['version'] == 1) {
          upgradeBackup(content);
        }
        if ([1, 2].contains(payload['version'])) {
          upgradeFinanceBackup(content);
        }
        if ([1, 2, 3].contains(payload['version'])) {
          upgradeDatesBackup(content);
        }
        if ([1, 2, 3, 4].contains(payload['version'])) {
          upgradeContactBackup(content);
        }
        if ([1, 2, 3, 4, 5].contains(payload['version'])) {
          upgradeCompletionBackup(content);
        }
        if ([1, 2, 3, 4, 5, 6].contains(payload['version'])) {
          content['order_tags'] = <RowData>[];
        }
        if ([1, 2, 3, 4, 5, 6, 7].contains(payload['version'])) {
          for (final name in journalTables) {
            content[name] = <RowData>[];
          }
        }
        if ((payload['version'] as int) < 9) {
          content['artist_events'] = <RowData>[];
          for (final r in content['orders'] as List) {
            r['scheduledAlert'] = '';
            r['dueAlert'] = '';
          }
        }
        if ((payload['version'] as int) < 10) {
          upgradeExchangeBackup(content);
        }
        if (payload['version'] < 12) {
          upgradeArtistDetailsBackup(content);
        }
        final data = <String, List<RowData>>{
          for (final table in backupTables)
            table: [
              for (final r in content[table] as List)
                Map<String, Object?>.from(r as Map),
            ],
        };
        await checkSnapshot(db, data);
        final identities = payload['version'] >= 11
            ? backupIdentities(data, payload['uuids'])
            : null;
        if (payload['platformPalette'] == null) {
          for (final row in data['options']!) {
            final tint = updatedPlatformTint(row);
            if (tint != null) {
              row['tint'] = tint;
            }
          }
        }
        final files = referenced(data);
        requireBackup((await temp.list().length) == files.length + 1);
        for (final f in files) {
          requireBackup(await File('${temp.path}/$f').exists());
        }
        if (!mounted) {
          return;
        }
        final summary = [
          time.toString().substring(0, 16),
          '${tr('约稿')}  ${data['orders']!.length}    ${tr('画师')}  ${data['artists']!.length}',
          '${tr('角色')}  ${data['characters']!.length}    ${tr('图片')}  ${files.length}',
          if (data['artist_events']!.isNotEmpty)
            "${tr('画师事件')}  ${data['artist_events']!.length}",
          '',
          tr('恢复会替换当前全部数据，请先备份。'),
        ].join('\n');
        final accepted = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: Text(tr('确认恢复')),
            content: SingleChildScrollView(child: Text(summary)),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: Text(tr('取消')),
              ),
              TextButton(
                onPressed: () => Navigator.pop(c, true),
                child: Text(tr('替换并恢复')),
              ),
            ],
          ),
        );
        if (accepted != true || !mounted) {
          return;
        }
        await replaceSnapshot(db, folder, temp, data, identities: identities);
        await loadConfig(db);
        final settings = {
          for (final r in data['settings']!) r['key']: r['value'] as int,
        };
        language = settings['language'] ?? 0;
        widget.home.changeMode(settings['theme'] ?? 0);
        restored = true;
        try {
          await reschedule(db);
        } catch (_) {
          if (mounted) {
            message(context, tr('提醒设置失败'));
          }
        }
      }
    } catch (e) {
      status = tr(restore ? '恢复失败，请检查备份文件和剩余空间。' : '备份失败，请检查图片和剩余空间。');
    } finally {
      if (work != null) {
        try {
          await work.delete(recursive: true);
        } on FileSystemException catch (_) {}
      }
      if (mounted) {
        setState(() => busy = false);
      }
    }
    if (restored && mounted) {
      message(context, tr('恢复完成'));
      Navigator.of(context).popUntil((r) => r.isFirst);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: Scaffold(
      appBar: AppBar(title: Text(tr('备份与恢复'))),
      body: _FileDrop(
        enabled: !busy,
        onDrop: _onDrop,
        child: ListView(
          children: [
            if (busy && ModalRoute.isCurrentOf(context) == true)
              const LinearProgressIndicator(),
            ListTile(
              enabled: !busy,
              leading: const Icon(Icons.file_upload_outlined),
              title: Text(tr('导出备份')),
              subtitle: Text(tr('包含约稿、画师、角色、图片、个人资料和设置。')),
              onTap: () => transfer(false),
            ),
            ListTile(
              enabled: !busy,
              leading: const Icon(Icons.file_download_outlined),
              title: Text(tr('从备份恢复')),
              subtitle: Text(
                tr(
                  _windows
                      ? '点击选择或将 Hoshie ZIP 文件拖到此页面，核对内容后再恢复。'
                      : '选择 Hoshie ZIP 文件，核对内容后再恢复。',
                ),
              ),
              onTap: () => transfer(true),
            ),
            const Divider(),
            reportEntry(context, widget.home.db, busy),
            if (status.isNotEmpty)
              Padding(
                padding: const EdgeInsets.all(16),
                child: SelectableText(status),
              ),
          ],
        ),
      ),
    ),
  );
}

void upgradeBackup(Map<String, dynamic> content) {
  final links = <RowData>[];
  for (final raw in content['orders'] as List) {
    final row = raw as Map<String, dynamic>;
    if (row['characterId'] != null) {
      links.add({'orderId': row['id'], 'characterId': row['characterId']});
      row['characterId'] = null;
    }
  }
  content['order_characters'] = links;
}

void upgradeFinanceBackup(Map<String, dynamic> content) {
  final codes = <String>{};
  final items = <RowData>[];
  for (final row in content['prefs'] as List) {
    codes.add(row['unit'] as String);
  }
  for (final row in content['orders'] as List) {
    codes.add(row['base'] as String);
    codes.add(row['currency'] as String);
    if ((row['paid'] as int) > 0) {
      items.add({
        'id': items.length + 1,
        'orderId': row['id'],
        'paid': row['paid'],
        'actual': row['actual'],
        'paidOn': '',
      });
    }
  }
  content['payments'] = items;
  content['currencies'] = [
    for (final code in codes)
      if (!builtinUnits.containsKey(code)) {'code': code, 'name': code},
  ];
  (content['settings'] as List).removeWhere((r) => r['key'] == 'galleryNewest');
}

void upgradeDatesBackup(Map<String, dynamic> content) {
  content['currency_order'] = <RowData>[];
  for (final row in content['orders'] as List) {
    row['orderedOn'] = '';
  }
}

void upgradeArtistDetailsBackup(Map<String, dynamic> content) {
  for (final artist in content['artists'] as List) {
    artist['alias'] = '';
    artist['note'] = '';
  }
}

void upgradeContactBackup(Map<String, dynamic> content) {
  for (final artist in content['artists'] as List) {
    artist['contact'] = '';
  }
}

void upgradeCompletionBackup(Map<String, dynamic> content) {
  for (final row in content['orders'] as List) {
    row['completedOn'] = '';
  }
}
