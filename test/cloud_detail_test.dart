import 'dart:convert';
import 'dart:io';

// Use the same MaterialLocalizations and widget types as CloudPage.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hoshie/cloud_transport.dart';
import 'package:hoshie/main.dart' show CloudPage, cloudRunner, runCloud, Snapshot;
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
  for (final format in ['HoshiePre1', 'Hoshie']) {
    test('$format 缺少本机可补齐的条目时先合并再升级索引', () async {
      final db = _Data();
      final remote = MemoryRemote();
      Future<bool> sync() => runCloud(
        db,
        Directory.systemTemp,
        {'pair': 'a'},
        remote,
        canApply: () => true,
      );
      await sync();
      final head = jsonDecode(utf8.decode(remote.objects['head.json']!.bytes));
      final original = Map<String, String>.from(head['index']);
      final legacy = Map.of(original)..remove('profile');
      for (final digest in legacy.values.toSet()) {
        final file = remote.objects['obj-${head['objects'][digest]}']!;
        await remote.put('obj-$digest', file.bytes);
      }
      await remote.put(
        'head.json',
        utf8.encode(jsonEncode({
          'format': format,
          'dataset': head['dataset'],
          'index': legacy,
        })),
      );
      // If profile disappeared since the last sync, the merged index is
      // incomplete and must never replace the local copy.
      final before = remote.writes;
      await expectLater(
        sync(),
        throwsA(isA<CloudIssue>().having((e) => e.code, 'code', 'indexInvalid')),
      );
      expect(remote.writes, before);
      // An older baseline without profile lets the local entry fill the gap.
      db.tables['cloud_link']!.single['baseline'] = jsonEncode(legacy);
      expect(await sync(), isFalse);
      final updated = jsonDecode(utf8.decode(remote.objects['head.json']!.bytes));
      expect(updated['format'], 'Hoshie2');
      expect(updated['index'], original);
      final writes = remote.writes;
      await sync();
      expect(remote.writes, writes);
    });
  }

  test('后台发现其他数据集时先暂停，不读取其对象或上传', () async {
    final db = _Data();
    final remote = MemoryRemote();
    Future<bool> sync(bool background) => runCloud(
      db,
      Directory.systemTemp,
      {'pair': 'a'},
      remote,
      canApply: () => true,
      background: background,
    );
    await sync(false);
    final head = jsonDecode(utf8.decode(remote.objects['head.json']!.bytes));
    head['dataset'] = cloudNonce();
    head.remove('objects');
    await remote.put('head.json', utf8.encode(jsonEncode(head)));
    final writes = remote.writes;
    await expectLater(
      sync(true),
      throwsA(isA<CloudIssue>().having((e) => e.code, 'code', 'review')),
    );
    expect(remote.writes, writes);
  });

  testWidgets('云同步页面显示本次校验原因，不被上次网络错误遮挡', (tester) async {
    final db = _Data();
    db.tables['cloud_link'] = [
      {
        'pair': 'a',
        'generation': db.tables['local_dataset']!.single['generation'],
        'baseline': '{',
      },
    ];
    cloudRunner.config = {
      'kind': 'WebDAV',
      'url': 'https://example.invalid/dav/',
      'user': 'test',
      'secret': 'test',
      'folder': 'hoshie-app-data',
      'minutes': '30',
      'pair': 'a',
    };
    cloudRunner.status = 'failed';
    addTearDown(() {
      cloudRunner.config = null;
      cloudRunner.status = '';
    });
    await tester.binding.setSurfaceSize(const Size(540, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(home: CloudPage(db, Directory.systemTemp)),
    );
    expect(find.textContaining('同步失败'), findsOneWidget);
    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();
    expect(find.textContaining('本机上次同步记录无法解析'), findsOneWidget);
    expect(find.textContaining('同步失败'), findsNothing);
    cloudRunner.status = 'objectMissing';
    await tester.pumpWidget(
      MaterialApp(home: CloudPage(db, Directory.systemTemp)),
    );
    expect(find.textContaining('找不到云端索引引用的文件'), findsOneWidget);
    expect(find.textContaining('本机上次同步记录无法解析'), findsNothing);
  });

  for (final code in [
    'serverHtml',
    'indexInvalid',
    'objectMissing',
    'objectMismatch',
    'recordInvalid',
    'localBaseline',
    'localData',
    'localFile',
  ]) {
    test('同步校验失败给出具体原因且不写入云端 $code', () async {
      final db = _Data();
      final remote = MemoryRemote();
      final folder = await Directory.systemTemp.createTemp('hoshie-validation-');
      addTearDown(() => folder.delete(recursive: true));
      Future<bool> sync() => runCloud(
        db,
        folder,
        {'pair': 'a'},
        remote,
        canApply: () => true,
      );
      await sync();
      final head = remote.objects['head.json']!;
      final doc = jsonDecode(utf8.decode(head.bytes));
      final order = db.tables['orders']!.single;
      final link = db.tables['cloud_link']!.single;
      switch (code) {
        case 'serverHtml':
          await remote.put('head.json', utf8.encode('  <!DOCTYPE html><html>'));
        case 'indexInvalid':
          await remote.put('head.json', utf8.encode('{"format":'));
        case 'localBaseline':
          link['baseline'] = '{';
        case 'localData':
          order['photo'] = '../invalid.img';
        case 'localFile':
          order['photo'] = 'art_1.img';
        default:
          final bytes = utf8.encode('{"bad":true}');
          final id = cloudNonce();
          doc['objects'].remove(doc['index']['prefs']);
          doc['index']['prefs'] = cloudHash(bytes);
          doc['objects'][cloudHash(bytes)] = id;
          if (code != 'objectMissing') {
            await remote.put('obj-$id', code == 'objectMismatch' ? [1] : bytes);
          }
          await remote.put('head.json', utf8.encode(jsonEncode(doc)));
      }
      final writes = remote.writes;
      final baseline = link['baseline'];
      await expectLater(
        sync(),
        throwsA(isA<CloudIssue>().having((e) => e.code, 'code', code)),
      );
      expect(remote.writes, writes);
      expect(db.tables['cloud_link']!.single['baseline'], baseline);
      expect(db.tables['orders']!.single['title'], '初稿');
    });
  }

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
