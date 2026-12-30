import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hoshie/cloud_transport.dart';
import 'package:hoshie/main.dart' show CloudChoice, runCloud;
import 'package:hoshie/store.dart';
import 'package:hoshie/windows_storage.dart';
import 'package:sqflite/sqflite.dart';

import 'cloud_device.dart' show MemoryRemote;

enum _Stop { beforePublish, afterPublish, download }

class _Server extends MemoryRemote {
  _Stop? stop;

  @override
  Future<CloudFile?> read(String key) async {
    if (stop == _Stop.download && key.startsWith('obj-')) {
      throw const CloudIssue('cancelled');
    }
    return super.read(key);
  }

  @override
  Future<void> put(
    String key,
    List<int> data, {
    String? match,
    bool create = false,
  }) async {
    if (key == 'head.json' && stop == _Stop.beforePublish) {
      throw const CloudIssue('cancelled');
    }
    await super.put(key, data, match: match, create: create);
    if (key == 'head.json' && stop == _Stop.afterPublish) {
      throw const CloudIssue('cancelled');
    }
  }

  String? get artist {
    final doc = jsonDecode(utf8.decode(objects['head.json']!.bytes));
    final hash = doc['index']['artists_1'];
    if (hash == null) return null;
    final id = doc['objects'][hash];
    return jsonDecode(utf8.decode(objects['obj-$id']!.bytes))['row']['name'];
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final mode in ['standard', 'compatible']) {
    group('未确认的云端写入 $mode', () {
      late Directory root, media;
      late Database db;
      late _Server server;
      final cancelled = throwsA(
        isA<CloudIssue>().having((e) => e.code, 'code', 'cancelled'),
      );
      Future<bool> sync({String? direction, String? approved}) => runCloud(
        db,
        media,
        {'writeMode': mode, 'pair': 'test'},
        server,
        canApply: () => true,
        direction: direction,
        approved: approved,
      );
      Future<String?> localName() async {
        final rows = await db.query('artists');
        return rows.isEmpty ? null : rows.single['name'] as String;
      }

      setUp(() async {
        root = await Directory.systemTemp.createTemp('hoshie-recovery-');
        media = await initializeWindowsStorage(root);
        db = await openStore();
        server = _Server();
        await db.insert('prefs', {'id': 1, 'unit': 'CNY', 'seed': 123});
        await db.insert('profile', {'id': 1, 'nickname': 'test', 'avatar': ''});
      });
      tearDown(() async {
        await db.close();
        await root.delete(recursive: true);
      });

      Future<void> interrupt({bool adding = false, bool before = false}) async {
        if (!adding) await db.insert('artists', {'name': 'A'});
        await sync();
        final baseline = (await db.query('cloud_link')).single;
        if (adding) {
          await db.insert('artists', {'name': 'B'});
        } else {
          await db.update('artists', {'name': 'B'});
        }
        server.stop = before ? _Stop.beforePublish : _Stop.afterPublish;
        await expectLater(sync(), cancelled);
        server.stop = null;
        await db.close();
        db = await openStore();
        expect(await localName(), 'B');
        expect(server.artist, before ? 'A' : 'B');
        expect((await db.query('cloud_link')).single, baseline);
        expect(await db.query('local_changes', where: 'dirty=1'), isNotEmpty);
        expect(await db.query('cloud_pending'), hasLength(1));
      }

      Future<String> conflict({String expectedCloud = 'B'}) async {
        final writes = server.writes;
        try {
          await sync();
          fail('需要用户确认');
        } on CloudChoice catch (choice) {
          expect(choice.initial, isFalse);
          expect(choice.unconfirmed, isTrue);
          expect(server.writes, writes);
          expect(server.artist, expectedCloud);
          expect(await db.query('cloud_pending'), hasLength(1));
          return choice.token;
        }
      }

      test('旧库升级后仅重新上传全部画师一次，保留联系方式和身份', () async {
        await db.execute('ALTER TABLE artists DROP COLUMN note');
        await db.execute('ALTER TABLE artists DROP COLUMN alias');
        await db.setVersion(16);
        for (final name in ['A', 'B', 'C']) {
          await db.insert('artists', {'name': name, 'contact': 'contact-$name'});
        }
        await sync();
        Map index() => jsonDecode(
          utf8.decode(server.objects['head.json']!.bytes),
        )['index'] as Map;
        final before = index();
        Future<List<RowData>> identities() =>
            db.query('local_changes', columns: ['uid'], orderBy: 'uid');
        final ids = await identities();
        Future<List<int>> revisions() async => [
          for (final row in await db.query('local_changes',
              where: "entity='artists'", orderBy: 'uid'))
            row['revision'] as int,
        ];
        final original = await revisions();
        await db.close();
        db = await openStore();
        final artists = await db.query('artists', orderBy: 'id');
        expect(artists.map((row) => row['alias']), ['', '', '']);
        expect(artists.map((row) => row['note']), ['', '', '']);
        expect(await revisions(), original.map((n) => n + 1));
        expect(artists.first['contact'], 'contact-A');
        expect(await db.query('local_changes', where: 'dirty=1'), hasLength(3));
        await sync();
        final after = index();
        expect(after.keys, unorderedEquals(before.keys));
        expect(
          after.keys.where((key) => before[key] != after[key]),
          unorderedEquals(['artists_1', 'artists_2', 'artists_3']),
        );
        final writes = server.writes;
        expect(await db.query('local_changes', where: 'dirty=1'), isEmpty);
        expect(await identities(), ids);
        await db.close();
        db = await openStore();
        await sync();
        expect(server.writes, writes);
      });

      test('云端画师别名和备注可一起恢复，也可单独清空', () async {
        const channel = MethodChannel('plugins.flutter.io/path_provider');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(channel, (_) async => root.path);
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        await db.insert('artists', {'name': 'A'});
        await sync();
        for (final (alias, note) in [('星星', '第一行\n第二行'), ('星星', ''), ('', '')]) {
          await db.update('artists', {'alias': alias, 'note': note});
          server.stop = _Stop.afterPublish;
          await expectLater(sync(), cancelled);
          server.stop = null;
          await db.update('artists', {'alias': 'local', 'note': 'local'});
          final token = await conflict(expectedCloud: 'A');
          await sync(direction: 'download', approved: token);
          final artist = (await db.query('artists')).single;
          expect(artist['alias'], alias);
          expect(artist['note'], note);
        }
      });

      for (final before in [true, false]) {
        test('索引写入${before ? "前" : "后"}中断，重启后安全重试', () async {
          await interrupt(before: before);
          await sync();
          expect(await localName(), 'B');
          expect(server.artist, 'B');
          expect(await db.query('cloud_pending'), isEmpty);
          expect(await db.query('local_changes', where: 'dirty=1'), isEmpty);
        });
      }

      test('本地改回原值，暂停并保留双方，确认后使用本地版本', () async {
        await interrupt();
        await db.update('artists', {'name': 'A'});
        final token = await conflict();
        expect(await localName(), 'A');
        await sync(direction: 'upload', approved: token);
        expect(server.artist, 'A');
        expect(await db.query('cloud_pending'), isEmpty);
      });

      test('服务器仍显示旧索引时，不将本地撤销当成写入已确认', () async {
        await interrupt(before: true);
        await db.update('artists', {'name': 'A'});
        await conflict(expectedCloud: 'A');
        expect(await localName(), 'A');
        expect(await db.query('local_changes', where: 'dirty=1'), isNotEmpty);
      });

      test('写入云端后本地提交失败，回滚基准和待同步标记', () async {
        await db.insert('artists', {'name': 'A'});
        await sync();
        final baseline = await db.query('cloud_link');
        await db.update('artists', {'name': 'B'});
        await db.execute(
          '''CREATE TEMP TRIGGER fail_ack BEFORE DELETE ON cloud_pending
          BEGIN SELECT RAISE(ABORT, 'failed acknowledgement'); END''',
        );
        await expectLater(sync(), throwsA(isA<DatabaseException>()));
        expect(server.artist, 'B');
        expect(await db.query('cloud_link'), baseline);
        expect(await db.query('local_changes', where: 'dirty=1'), isNotEmpty);
        expect(await db.query('cloud_pending'), hasLength(1));
        await db.close();
        db = await openStore();
        await sync();
        expect(await db.query('cloud_pending'), isEmpty);
        expect(await localName(), 'B');
      });

      test('取消后删除新增记录，重试不会使记录复活', () async {
        await interrupt(adding: true);
        await db.delete('artists');
        await conflict();
        expect(await localName(), isNull);
        await db.close();
        db = await openStore();
        final token = await conflict();
        await sync(direction: 'upload', approved: token);
        expect(server.artist, isNull);
        expect(await localName(), isNull);
      });

      test('再次编辑后旧确认令牌不能覆盖本地修改', () async {
        await interrupt();
        await db.update('artists', {'name': 'C'});
        final token = await conflict();
        await db.update('artists', {'name': 'D'});
        await expectLater(
          sync(direction: 'download', approved: token),
          throwsA(isA<CloudIssue>().having((e) => e.code, 'code', 'changed')),
        );
        expect(await localName(), 'D');
        expect(server.artist, 'B');
      });

      test('明确选择云端后下载中断，不改变本地数据和同步基准', () async {
        await interrupt();
        await db.update('artists', {'name': 'A'});
        final baseline = await db.query('cloud_link');
        final token = await conflict();
        server.stop = _Stop.download;
        await expectLater(
          sync(direction: 'download', approved: token),
          cancelled,
        );
        expect(await localName(), 'A');
        expect(await db.query('cloud_link'), baseline);
        expect(await db.query('cloud_pending'), hasLength(1));
        expect(
          (await db.rawQuery('PRAGMA integrity_check')).single.values.single,
          'ok',
        );
      });
    }, skip: !Platform.isWindows);
  }
}
