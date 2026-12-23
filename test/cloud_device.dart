// Debug entry point. Two isolated SQLite files and an in-memory remote.
// Run with flutter run -t test/cloud_device.dart on an Android test device.
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:hoshie/main.dart' show runCloud, CloudChoice;
import 'package:hoshie/cloud_transport.dart';
import 'package:hoshie/store.dart';

class MemoryRemote implements CloudStorage {
  final objects = <String, CloudFile>{};
  int writes = 0;
  bool stale = false;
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
  Future<bool> run(int i, {String? direction, String? approved}) => runCloud(
    databases[i],
    folder,
    {'pair': 'test-$i'},
    remote,
    canApply: () => true,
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
    await run(0);
    check(remote.writes == count + 2, 'expected one changed object and index');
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
    try {
      await run(0);
      throw StateError('lost conditional write');
    } on CloudIssue catch (e) {
      check(e.code == 'race', 'unexpected failure');
    }
    remote.stale = false;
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
