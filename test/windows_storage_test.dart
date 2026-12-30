import 'dart:io';
import 'dart:convert';

import 'package:hoshie/windows_report.dart';
import 'package:hoshie/main.dart'
    show
        windowsAlertTimes,
        windowsReminderSettings,
        OrderEvent,
        snapshot,
        checkSnapshot,
        replaceSnapshot,
        backupIdentities;

import 'package:archive/archive_io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hoshie/store.dart';
import 'package:hoshie/windows_storage.dart';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart' as p;

void main() {
  test('Windows 首次开启提醒后，修改交稿日期不影响排单通知', () {
    final config = windowsReminderSettings(null)
      ..['enabled'] = true
      ..['leads'] = [0, 1, 3]
      ..['customLeads'] = [14];
    final saved = windowsReminderSettings(jsonEncode(config));
    expect(saved['startLeads'], [0]);
    expect(saved['startCustom'], isEmpty);
    final start = OrderEvent({'id': 1}, true, '2027-01-10');
    final due = OrderEvent({'id': 1}, false, '2027-01-10');
    expect(windowsAlertTimes(start, saved), [DateTime(2027, 1, 10, 9)]);
    expect(windowsAlertTimes(due, saved), [
      DateTime(2027, 1, 10, 9),
      DateTime(2027, 1, 9, 9),
      DateTime(2027, 1, 7, 9),
    ]);
  });

  test('Windows 旧版共用提醒日期只继承一次，保留独立的排单设置', () {
    final config = windowsReminderSettings('{"lead":3,"customLeads":[14]}')
      ..['leads'] = [1]
      ..['customLeads'] = [21];
    final saved = windowsReminderSettings(jsonEncode(config));
    expect(saved['startLeads'], [3]);
    expect(saved['startCustom'], [14]);
    expect(saved['leads'], [1]);
    expect(saved['customLeads'], [21]);
  });

  test('Windows 提醒按自然日跨年，固定提醒优先且可以关闭', () {
    final event = OrderEvent({'id': 1}, false, '2027-01-01');
    final config = {
      'enabled': true,
      'minutes': 600,
      'leads': [1],
    };
    expect(windowsAlertTimes(event, config), [DateTime(2026, 12, 31, 10)]);
    event.order['dueAlert'] = '2026-12-28T11:25';
    expect(windowsAlertTimes(event, config), [DateTime(2026, 12, 28, 11, 25)]);
    event.order['dueAlert'] = 'off';
    expect(windowsAlertTimes(event, config), isEmpty);
    final artist = OrderEvent(
      {'alert': '2026-12-30', 'alertMinutes': 30},
      false,
      '2027-01-01',
      artistEvent: true,
    );
    expect(windowsAlertTimes(artist, config), [DateTime(2026, 12, 30, 0, 30)]);
  });
  late Directory root, work, media;
  late String path;
  setUp(() {
    root = Directory.systemTemp.createTempSync('星 绘');
    work = Directory(p.join(root.path, 'work'))..createSync();
    media = Directory(p.join(root.path, 'media'))..createSync();
    path = p.join(root.path, '备份.zip');
  });
  tearDown(() => root.delete(recursive: true));
  test('Windows 切换路径在重启时复制最新数据，来回切换保留备份', () async {
    WindowsStorageChoice start() => WindowsStorageChoice(work, media);
    final settings = start();
    expect((await settings.resolve()).path, work.path);
    final database = File(p.join(work.path, 'database', 'hoshie.db'));
    await database.create(recursive: true);
    final picture = File(p.join(work.path, 'images', '头像.img'));
    await picture.create(recursive: true);
    await picture.writeAsString('image');
    final original = File(p.join(work.path, 'database', 'windows-font.txt'));
    await original.writeAsString(r'C:\Fonts\自定义.ttf');
    await settings.select(true);
    expect(settings.current.path, work.path);
    await database.writeAsString('last edit');
    final portable = start();
    expect((await portable.resolve()).path, media.path);
    expect(await original.exists(), isFalse);
    final font = File(p.join(media.path, 'database', 'windows-font.txt'));
    expect(await font.readAsString(), r'C:\Fonts\自定义.ttf');
    await font.writeAsString(r'D:\Fonts\new.otf');
    expect(
      await File(p.join(media.path, 'database', 'hoshie.db')).readAsString(),
      'last edit',
    );
    expect(
      await File(p.join(media.path, 'images', '头像.img')).readAsString(),
      'image',
    );
    expect(
      work.listSync().any(
        (e) => p.basename(e.path).startsWith('Hoshie-backup-'),
      ),
      isTrue,
    );
    await portable.select(false);
    expect((await start().resolve()).path, work.path);
    expect(await database.readAsString(), 'last edit');
    expect(await picture.readAsString(), 'image');
    expect(
      await File(p.join(work.path, 'database', 'windows-font.txt'))
          .readAsString(),
      r'D:\Fonts\new.otf',
    );
  });
  test('Windows 切换可撤销，遇到目标目录冲突不覆盖', () async {
    final choice = WindowsStorageChoice(work, media);
    await choice.resolve();
    final db = File(p.join(work.path, 'database', 'hoshie.db'));
    await db.create(recursive: true);
    await choice.select(true);
    await choice.select(false);
    expect((await choice.resolve()).path, work.path);
    await choice.select(true);
    final existing = File(p.join(media.path, 'database', 'hoshie.db'));
    await existing.create(recursive: true);
    await existing.writeAsString('keep');
    expect((await choice.resolve()).path, work.path);
    expect(choice.failed, isTrue);
    expect(await existing.readAsString(), 'keep');
    await expectLater(choice.select(true), throwsA(isA<FileSystemException>()));
  });
  test('Windows 报表保留金额和中文，表格文本不会当作公式', () {
    final tables = [
      {
        'key': 'orders',
        'title': '约稿',
        'keys': ['name', 'amount'],
        'labels': ['名称', '金额'],
        'money': ['amount'],
        'rows': [
          ['=A1&星', 12345],
        ],
      },
    ];
    final file = File(path);
    writeStatistics(path, 'json', tables);
    expect(jsonDecode(file.readAsStringSync())['orders'][0]['amount'], 123.45);
    writeStatistics(path, 'csv', tables);
    expect(file.readAsStringSync(), contains("'=A1&星"));
    writeStatistics(path, 'xlsx', tables);
    final zip = ZipDecoder().decodeBytes(file.readAsBytesSync(), verify: true);
    final text = utf8.decode(zip.findFile('xl/worksheets/sheet1.xml')!.content);
    expect(text, contains('=A1&amp;星'));
    expect(text, contains('<v>123.45</v>'));
    expect(text, isNot(contains('<f>')));
  });
  test('Windows SQLite creates and reopens a real Hoshie database', () async {
    final folder = await initializeWindowsStorage(root);
    expect(folder.existsSync(), isTrue);
    expect(
      p.equals(await getDatabasesPath(), p.join(root.path, 'database')),
      isTrue,
    );
    final db = await openStore();
    await db.insert('prefs', {'id': 1, 'unit': 'CNY', 'seed': defaultSeed});
    await db.insert('profile', {'id': 1, 'nickname': '星绘', 'avatar': ''});
    await db.insert('artists', {'name': 'A', 'alias': '星星', 'note': '周末回复'});
    final ids = <String, String>{};
    final data = await snapshot(db, identities: ids);
    await checkSnapshot(db, data);
    File(p.join(work.path, 'hoshie.json'))
        .writeAsStringSync(jsonEncode({'tables': data, 'uuids': ids}));
    writeBackupZip(path, work, folder, []);
    readBackupZip(path, media);
    final decoded = jsonDecode(
      File(p.join(media.path, 'hoshie.json')).readAsStringSync(),
    );
    final restored = <String, List<RowData>>{
      for (final key in data.keys)
        key: (decoded['tables'][key] as List).cast<RowData>(),
    };
    await db.update('profile', {'nickname': 'changed'});
    await db.update('artists', {'alias': '', 'note': ''});
    await replaceSnapshot(
      db,
      folder,
      media,
      restored,
      identities: backupIdentities(restored, decoded['uuids']),
    );
    await db.close();
    final reopened = await openStore();
    try {
      await loadConfig(reopened);
      expect(initialized, isTrue);
      expect(nickname, '星绘');
      final artist = (await reopened.query('artists')).single;
      expect(artist['alias'], '星星');
      expect(artist['note'], '周末回复');
      final restoredIds = <String, String>{};
      await snapshot(reopened, identities: restoredIds);
      expect(restoredIds, ids);
      expect(
        (await reopened.rawQuery('PRAGMA integrity_check'))
            .single
            .values
            .single,
        'ok',
      );
    } finally {
      await reopened.close();
    }
  }, skip: !Platform.isWindows);

  test('read Android-style streaming ZIP with descriptors and verify CRC', () {
    // java.util.zip.ZipOutputStream at level 1, matching MainActivity.kt.
    final bytes = base64Decode(
      'UEsDBBQACAgIAKoxb1cAAAAAAAAAAAAAAAALAAAAaG9zaGllLmpzb26rrgUAUEsHCEO/pqMEAAAAAgAAAFBLAwQUAAgICACqMW9XAAAAAAAAAAAAAAAACgAAAGFydF80Mi5pbWdjZGIGAFBLBwgdgLxVBQAAAAMAAABQSwECFAAUAAgICACqMW9XQ7+mowQAAAACAAAACwAAAAAAAAAAAAAAAAAAAAAAaG9zaGllLmpzb25QSwECFAAUAAgICACqMW9XHYC8VQUAAAADAAAACgAAAAAAAAAAAAAAAAA9AAAAYXJ0XzQyLmltZ1BLBQYAAAAAAgACAHEAAAB6AAAAAAA=',
    );
    File(path).writeAsBytesSync(bytes);
    readBackupZip(path, work);
    expect(File(p.join(work.path, 'art_42.img')).readAsBytesSync(), [1, 2, 3]);
    bytes[42] ^= 1;
    File(path).writeAsBytesSync(bytes);
    expect(() => readBackupZip(path, media), throwsA(anything));
  });

  test('backup streams JSON and attachments through a Unicode path', () {
    File(p.join(work.path, 'hoshie.json')).writeAsStringSync('{"name":"星"}');
    File(p.join(media.path, 'avatar_123.img')).writeAsBytesSync([0, 1, 255]);
    writeBackupZip(path, work, media, ['avatar_123.img']);
    final out = Directory(p.join(root.path, 'out'))..createSync();
    readBackupZip(path, out);
    expect(File(p.join(out.path, 'avatar_123.img')).readAsBytesSync(), [
      0,
      1,
      255,
    ]);
    expect(
      File(p.join(out.path, 'hoshie.json')).readAsStringSync(),
      '{"name":"星"}',
    );
  });

  test('rejects unexpected zip paths before extraction', () {
    final archive = Archive()
      ..addFile(ArchiveFile.string('hoshie.json', '{}'))
      ..addFile(ArchiveFile.string('../avatar_123.img', 'unsafe'));
    File(path).writeAsBytesSync(ZipEncoder().encode(archive));
    expect(() => readBackupZip(path, work), throwsA(anything));
    expect(work.listSync(), isEmpty);
    expect(File(p.join(root.path, 'avatar_123.img')).existsSync(), isFalse);
  });
}
