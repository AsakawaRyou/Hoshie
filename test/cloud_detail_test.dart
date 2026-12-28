import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hoshie/cloud_transport.dart';
import 'package:hoshie/main.dart' show runCloud, Snapshot;
import 'package:hoshie/store.dart' show RowData;
import 'package:sqflite/sqflite.dart' show Database, Transaction;

import 'cloud_device.dart' show MemoryRemote;

class _Data extends Fake implements Database, Transaction {
  final Snapshot tables = {
    'local_dataset': [
      {'generation': cloudNonce()},
    ],
    'local_changes': [
      for (final name in ['preferences', 'profile', 'options', 'orders'])
        {'entity': name, 'localId': 1, 'uid': cloudNonce(), 'revision': 1},
    ],
    'prefs': [
      {'id': 1, 'unit': 'CNY'},
    ],
    'options': [
      {'id': 1, 'category': 'stage', 'name': '草稿', 'kind': '进行中'},
    ],
    'orders': [
      {
        'id': 1,
        'stage': '草稿',
        'title': '初稿',
        'price': 100,
        'actual': 0,
        'paid': 0,
        'currency': 'CNY',
        'base': 'CNY',
        'photo': '',
        'platform': '',
        'orderedOn': '',
        'scheduled': '',
        'due': '',
        'completedOn': '',
        'scheduledAlert': '',
        'dueAlert': '',
      },
    ],
  };

  @override
  dynamic noSuchMethod(Invocation call) {
    final args = call.positionalArguments;
    switch (call.memberName) {
      case #execute:
        return Future<void>.value();
      case #transaction:
        return Function.apply(args.first as Function, [this]);
      case #query:
        return Future<List<RowData>>.value(tables[args.first] ?? []);
      case #rawQuery:
        final table = RegExp(r'table_info\((\w+)\)')
            .firstMatch(args.first as String)![1];
        final rows = tables[table];
        return Future<List<RowData>>.value([
          if (rows != null)
            for (final field in rows.first.entries)
              {
                'name': field.key,
                'type': field.value is String ? 'TEXT' : 'INTEGER',
              },
        ]);
      case #update:
        return Future<int>.value(1);
      case #delete:
        return Future<int>.value(tables.remove(args.first)?.length ?? 0);
      case #insert:
        tables[args.first as String] = [args[1] as RowData];
        return Future<int>.value(1);
    }
    return super.noSuchMethod(call);
  }
}

void main() {
  test('详情页上传已保存的约稿，遇到需要拉取的变更时保留两端数据', () async {
    final db = _Data();
    final remote = MemoryRemote();
    Future<bool> sync() => runCloud(
      db,
      Directory.systemTemp,
      {'pair': 'a'},
      remote,
      canApply: () => false,
    );
    await sync();
    final count = remote.objects.length;
    final order = db.tables['orders']!.single;
    order['title'] = '第二稿';
    expect(await sync(), isFalse);
    expect(remote.objects.length, count);
    final index = jsonDecode(utf8.decode(remote.objects['head.json']!.bytes));
    final name = index['objects'][index['index']['orders_1']];
    final uploaded = jsonDecode(
      utf8.decode(remote.objects['obj-$name']!.bytes),
    );
    expect(uploaded['row']['title'], '第二稿');
    final prefs = utf8.encode('[{"id":1,"unit":"JPY"}]');
    final id = cloudNonce();
    await remote.put('obj-$id', prefs);
    index['objects'].remove(index['index']['prefs']);
    index['index']['prefs'] = cloudHash(prefs);
    index['objects'][cloudHash(prefs)] = id;
    await remote.put('head.json', utf8.encode(jsonEncode(index)));
    final writes = remote.writes;
    order['title'] = '第三稿';
    await expectLater(
      sync(),
      throwsA(isA<CloudIssue>().having((e) => e.code, 'code', 'review')),
    );
    expect(remote.writes, writes);
    expect(order['title'], '第三稿');
  });
}
