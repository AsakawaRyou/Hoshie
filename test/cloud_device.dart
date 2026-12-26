// Debug entry point. Two isolated SQLite files and an in-memory remote.
// Run with flutter run -t test/cloud_device.dart on an Android test device.
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:hoshie/main.dart'
    show runCloud, CloudChoice, snapshot, replaceSnapshot;
import 'package:hoshie/cloud_transport.dart';
import 'package:hoshie/store.dart';

class MemoryRemote implements ReclaimableStorage {
  final objects = <String, CloudFile>{};
  int writes = 0;
  bool stale = false;
  @override
  Future<void> deleteObject(String id) async {
    objects.remove('obj-$id');
  }

  @override
  Future<CloudFile?> read(String key) async => objects[key];
  @override
  Future<void> put(
    String key,
    List<int> data, {
    String? match,
    bool create = false,
  }) async {
    if ((create && objects.containsKey(key)) ||
        (match != null && objects[key]?.tag != match) ||
        (key == 'head.json' && stale)) {
      throw const CloudIssue('race');
    }
    objects[key] = (bytes: List<int>.of(data), tag: '"${++writes}"');
  }
}

void check(bool ok, String details) {
  if (!ok) {
    throw StateError(details);
  }
}

Future<void> exercise() async {
  final folder = await (await getTemporaryDirectory()).createTemp(
    'hoshie-local-check-',
  );
  final databases = <Database>[];
  final remote = MemoryRemote();
  Future<bool> run(
    int i, {
    String? direction,
    String? approved,
    bool allowPull = true,
  }) => runCloud(
    databases[i],
    folder,
    {'pair': 'test-$i'},
    remote,
    canApply: () => allowPull,
    direction: direction,
    approved: approved,
  );
  try {
    for (final name in ['a', 'b']) {
      final db = await openStore(testPath: '${folder.path}/$name.db');
      databases.add(db);
      await db.insert('prefs', {'id': 1, 'seed': 123, 'unit': 'CNY'});
      await db.insert('profile', {'id': 1, 'nickname': name, 'avatar': ''});
    }
    final a = databases.first, b = databases.last;
    await a.insert('artists', {'name': 'A'});
    await a.insert('characters', {'name': 'C'});
    await a.insert('orders', {
      'title': 'test',
      'artist': 'A',
      'stage': '草稿',
      'price': 500,
      'paid': 500,
      'actual': 400,
      'due': '',
      'note': '',
      'photo': '',
    });
    await a.insert('payments', {
      'orderId': 1,
      'paid': 500,
      'actual': 500,
      'paidOn': '2026-01-01',
    });
    await a.insert('refunds', {
      'orderId': 1,
      'paid': 100,
      'actual': 100,
      'paidOn': '2026-01-02',
    });
    await a.insert('order_characters', {'orderId': 1, 'characterId': 1});
    await run(0);
    final count = remote.writes;
    await run(0);
    check(remote.writes == count, 'unchanged rows were re-uploaded');
    final ids = <String, String>{};
    final data = await snapshot(a, identities: ids);
    await replaceSnapshot(a, folder, folder, data, identities: ids);
    final restored = <String, String>{};
    await snapshot(a, identities: restored);
    check(
      ids.length == restored.length &&
          ids.entries.every((e) => restored[e.key] == e.value),
      'lost backup IDs',
    );
    await run(0);
    check(remote.writes == count, 'identical restore changed remote objects');
    try {
      await run(1);
      throw StateError('initial overwrite without confirmation');
    } on CloudChoice catch (e) {
      await run(1, direction: 'download', approved: e.token);
    }
    check((await b.query('orders')).single['actual'] == 400, 'wrong amount');
    check((await b.query('refunds')).single['paid'] == 100, 'missing refund');
    check(
      (await b.query('order_characters')).length == 1,
      'missing character link',
    );
    await b.update('characters', {'name': 'B'});
    await a.update('artists', {'contact': 'A1'});
    await run(0, allowPull: false);
    check(remote.writes == count + 3, 'expected upload, index and cleanup');
    check(remote.objects.length == count, 'retired object left behind');
    try {
      await run(1, allowPull: false);
      throw StateError('detail screen allowed a pull');
    } on CloudIssue catch (e) {
      check(e.code == 'review', 'expected deferred merge');
    }
    check(remote.writes == count + 3, 'deferred merge changed cloud');
    check(
      (await b.query('characters')).single['name'] == 'B',
      'lost local edit',
    );
    await run(1);
    await run(0);
    check((await a.query('characters')).single['name'] == 'B', 'merge failed');
    check(
      (await b.query('artists')).single['contact'] == 'A1',
      'missing contact',
    );
    await a.update('orders', {'note': 'a'});
    await b.update('orders', {'note': 'b'});
    remote.stale = true;
    final beforeRace = remote.objects.length;
    try {
      await run(0);
      throw StateError('lost conditional write');
    } on CloudIssue catch (e) {
      check(e.code == 'race', 'unexpected failure');
    }
    remote.stale = false;
    check(remote.objects.length == beforeRace, 'failed upload left objects');
    await run(0);
    try {
      await run(1);
      throw StateError('missed conflict');
    } on CloudChoice catch (e) {
      check(!e.initial, 'lost baseline');
    }
    check(
      (await b.query('orders')).single['note'] == 'b',
      'overwrote local changes',
    );
  } finally {
    for (final db in databases) {
      await db.close();
    }
    await folder.delete(recursive: true);
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  var result = 'PASS';
  try {
    await exercise();
  } catch (e, s) {
    result = 'FAIL\n$e\n$s';
  }
  debugPrint(result);
  runApp(
    MaterialApp(
      home: Scaffold(
        body: SafeArea(
          child: SingleChildScrollView(child: SelectableText(result)),
        ),
      ),
    ),
  );
}
