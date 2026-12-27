import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:io';

import 'package:flutter/gestures.dart' show PointerScrollEvent;
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart' show MethodChannel, Uint8List;
import 'package:integration_test/integration_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:hoshie/main.dart'
    show Hoshie, Home, OrderCalendar, launchHoshie, snapshot;
import 'package:hoshie/store.dart';
import 'package:hoshie/windows_storage.dart';
import 'package:hoshie/windows_font.dart';
// Match the Material widget types used by Hoshie during Flutter's migration.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

// Deliver a Unicode DROPFILES payload through the test window's native view.
// Only address the current integration-test process, never another instance.
void dropFile(String path) {
  final kernel = ffi.DynamicLibrary.open('kernel32.dll');
  final user = ffi.DynamicLibrary.open('user32.dll');
  final allocate = kernel
      .lookupFunction<
        ffi.Pointer<ffi.Uint8> Function(ffi.Uint32, ffi.UintPtr),
        ffi.Pointer<ffi.Uint8> Function(int, int)
      >('GlobalAlloc');
  final free = kernel
      .lookupFunction<
        ffi.IntPtr Function(ffi.Pointer<ffi.Uint8>),
        int Function(ffi.Pointer<ffi.Uint8>)
      >('GlobalFree');
  final findWindow = user
      .lookupFunction<
        ffi.IntPtr Function(ffi.IntPtr, ffi.IntPtr),
        int Function(int, int)
      >('FindWindowW');
  final getOwner = user
      .lookupFunction<
        ffi.Uint32 Function(ffi.IntPtr, ffi.IntPtr),
        int Function(int, int)
      >('GetWindowThreadProcessId');
  final child = user
      .lookupFunction<
        ffi.IntPtr Function(ffi.IntPtr, ffi.Uint32),
        int Function(int, int)
      >('GetWindow');
  final style = user
      .lookupFunction<
        ffi.Int32 Function(ffi.IntPtr, ffi.Int32),
        int Function(int, int)
      >('GetWindowLongW');
  final post = user
      .lookupFunction<
        ffi.Int32 Function(ffi.IntPtr, ffi.Uint32, ffi.UintPtr, ffi.IntPtr),
        int Function(int, int, int, int)
      >('PostMessageW');
  // GMEM_ZEROINIT also supplies the trailing double NUL.
  final payload = allocate(0x40, 20 + (path.length + 2) * 2);
  expect(payload.address, isNot(0));
  bool delivered = false;
  try {
    final name = payload.cast<ffi.Uint16>().asTypedList(7);
    name.setAll(0, 'Hoshie'.codeUnits);
    final window = findWindow(0, payload.address);
    expect(window, isNot(0));
    getOwner(window, payload.address);
    expect(payload.cast<ffi.Uint32>().value, pid);
    final view = child(window, 5); // GW_CHILD
    expect(style(view, -20) & 0x10, isNot(0), reason: 'WS_EX_ACCEPTFILES');
    payload.cast<ffi.Uint32>().asTypedList(5).setAll(0, [20, 0, 0, 0, 1]);
    (payload + 20)
        .cast<ffi.Uint16>()
        .asTypedList(path.length)
        .setAll(0, path.codeUnits);
    delivered = post(view, 0x233, payload.address, 0) != 0; // WM_DROPFILES
    expect(delivered, isTrue);
  } finally {
    if (!delivered) free(payload);
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'Windows first launch, desktop navigation and persistence',
    (tester) async {
      final root = await Directory.systemTemp.createTemp('hoshie-desktop-');
      addTearDown(() => root.delete(recursive: true));
      final fonts = Directory('${Platform.environment['WINDIR']}\\Fonts');
      final installed = await fonts
          .list()
          .where((e) => e is File)
          .cast<File>()
          .toList();
      for (final ext in ['ttf', 'otf', 'ttc']) {
        final files = installed.where(
          (file) => file.path.toLowerCase().endsWith('.$ext'),
        );
        if (files.isEmpty) continue;
        final font = await WindowsFont.load(files.first);
        expect(font.family, isNotNull);
        await font.save(root);
        expect((await WindowsFont.restore(root)).family, font.family);
      }
      await WindowsFont.system.save(root);
      expect(await WindowsFont.restore(root), WindowsFont.system);
      FlutterSecureStorage.setMockInitialValues({
        'hoshie.autoCheckUpdates': '0',
        'hoshie.pre.cloud': '{"folder":"test-only","secret":"integration-secret","kind":"WebDAV"}',
      });
      final storage = WindowsStorageChoice(
        Directory('${root.path}/roaming'),
        Directory('${root.path}/HoshieData'),
      );
      await storage.roaming.create(recursive: true);
      await File('${storage.roaming.path}/storage-location.txt')
          .writeAsString('exe');
      await tester.pumpWidget(await launchHoshie(storage));
      await tester.pumpAndSettle();
      expect(storage.inProgram, isTrue);
      final background = find.byKey(const ValueKey('setup-background'));
      expect(
        tester.getSize(background),
        MediaQuery.sizeOf(tester.element(background)),
      );
      expect(
        tester.widget<ColoredBox>(background).color,
        Theme.of(tester.element(background)).colorScheme.surfaceContainerLow,
      );
      Future<void> tap(String text) async {
        final target = find.text(text);
        for (var i = 0; i < 40 && target.evaluate().isEmpty; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(target, findsOneWidget);
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await tap('简体中文');
      expect(find.text('Appdata 目录'), findsOneWidget);
      final selected = find.ancestor(
        of: find.text('程序所在目录'),
        matching: find.byType(ListTile),
      );
      expect(tester.widget<ListTile>(selected).selected, isTrue);
      await tap('下一步');
      for (var i = 0; i < 60 && find.byType(Hoshie).evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      final db = tester.widget<Hoshie>(find.byType(Hoshie)).db;
      addTearDown(() async {
        if (db.isOpen) await db.close();
      });
      expect(db.path, contains('HoshieData'));
      expect(storage.inProgram, isTrue);
      await tap('下一步');
      await tap('暂不开启');
      await tap('下一步');
      await tap('极简黑白');
      expect(find.text('自定义字体'), findsOneWidget);
      for (final mode in ['暗色', '浅色']) {
        await tap(mode);
        final step = find.byKey(const ValueKey('setup-active-step'));
        if (step.evaluate().isNotEmpty) {
          final tile = tester.widget<ListTile>(step);
          final bg = tile.tileColor!.computeLuminance();
          for (final color in [
            (tile.title as Text).style!.color!,
            (tile.leading as Icon).color!,
          ]) {
            final fg = color.computeLuminance();
            expect(
              fg > bg ? (fg + .05) / (bg + .05) : (bg + .05) / (fg + .05),
              greaterThan(4.5),
            );
          }
        }
      }
      await tap('下一步');
      final avatar = File('${root.path}\\头像 测试.PNG');
      final png = await const MethodChannel('hoshie/window')
          .invokeMethod<Uint8List>('appIcon');
      await avatar.writeAsBytes(png!);
      Future<void> dropAvatar() async {
        await tester.pumpAndSettle();
        dropFile(avatar.path);
        for (var i = 0; i < 50 && find.text('裁剪头像').evaluate().isEmpty; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        await tester.pumpAndSettle();
        expect(find.text('裁剪头像'), findsOneWidget);
        expect(find.text('拖动调整位置，滚轮缩放'), findsOneWidget);
        final canvas = find.byKey(const ValueKey('crop-canvas'));
        Future<double> scroll(double delta) async {
          await tester.sendEventToBinding(
            PointerScrollEvent(
              position: tester.getCenter(canvas),
              scrollDelta: Offset(0, delta),
            ),
          );
          await tester.pump();
          return tester.widget<Slider>(find.byType(Slider)).value;
        }

        expect(await scroll(-120), greaterThan(1));
        expect(await scroll(240), 1);
        await tap('保存');
        for (var i = 0; i < 50 && find.text('移除头像').evaluate().isEmpty; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        await tester.pumpAndSettle();
        expect(find.text('移除头像'), findsOneWidget);
        await tap('移除头像');
      }

      await dropAvatar();
      await tap('跳过');
      await tap('暂时跳过');
      await tester.pumpAndSettle();
      expect(find.byType(Home), findsOneWidget);
      expect(find.byType(OrderCalendar), findsOneWidget);
      final size = MediaQuery.sizeOf(tester.element(find.byType(Home)));
      expect(
        size.width >= 760 && size.height >= 490
            ? find.byKey(const ValueKey('desktop-sidebar'))
            : find.byType(NavigationBar),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('choose-month')));
      await tester.pumpAndSettle();
      final month = find.byKey(const ValueKey('pick-month-2'));
      expect(tester.getSize(month).width, lessThan(160));
      expect(tester.getSize(month).height, lessThan(70));
      await tester.tap(month);
      await tester.pumpAndSettle();
      if (size.width >= 760 && size.height >= 490) {
        await tester.tap(find.byIcon(Icons.people_outline));
        await tester.pumpAndSettle();
        await tap('添加角色');
        await dropAvatar();
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.byIcon(Icons.assignment_outlined));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.sort), findsOneWidget);
      if (size.width >= 760 && size.height >= 490) {
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('desktop-sidebar')),
            matching: find.byType(Image),
          ),
          findsOneWidget,
        );
        await tap('不分组');
        expect(find.text('按画师'), findsOneWidget);
        await tester.tapAt(
          tester.getCenter(find.byIcon(Icons.settings_outlined)),
        );
        await tester.pumpAndSettle();
        expect(find.text('按画师'), findsNothing);
        expect(find.byIcon(Icons.sort), findsOneWidget);
        await tester.tap(find.byIcon(Icons.settings_outlined));
        await tester.pumpAndSettle();
        final bar = find.byType(AppBar);
        expect(bar, findsOneWidget);
        final sidebar = find.byKey(const ValueKey('desktop-sidebar'));
        expect(
          tester.getTopLeft(bar).dx,
          greaterThanOrEqualTo(tester.getTopRight(sidebar).dx),
        );
        await tap('个性化外观');
        final before = Theme.of(tester.element(sidebar)).colorScheme;
        await tap('Material Design 3');
        expect(
          Theme.of(tester.element(sidebar)).colorScheme.primary,
          isNot(before.primary),
        );
        expect(monochrome, isTrue);
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        expect(
          Theme.of(tester.element(find.byType(AlertDialog)))
              .colorScheme
              .primary,
          isNot(before.primary),
        );
        final shade = find.byType(AnimatedModalBarrier).last;
        expect(tester.getSize(shade), size);
        final dialogMaterial = find
            .descendant(
              of: find.byType(AlertDialog),
              matching: find.byType(Material),
            )
            .first;
        expect(
          (tester.getCenter(dialogMaterial) - size.center(Offset.zero))
              .distance,
          lessThan(1),
        );
        await tap('不保存离开');
        expect(
          Theme.of(tester.element(sidebar)).colorScheme.primary,
          before.primary,
        );
        await tap('启动与关闭');
        expect(find.text('开机自启动'), findsOneWidget);
        expect(find.text('直接退出'), findsOneWidget);
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        await tap('备份与恢复');
        final ids = <String, String>{};
        final tables = await snapshot(db, identities: ids);
        final work = await root.createTemp('zip-');
        final backup = '${work.path}\\约稿 测试.ZIP';
        await File('${work.path}/hoshie.json').writeAsString(
          jsonEncode({
            'format': 'Hoshie',
            'version': 11,
            'platformPalette': 2,
            'time': DateTime.now().toUtc().toIso8601String(),
            'tables': tables,
            'uuids': ids,
          }),
        );
        writeBackupZip(backup, work, work, []);
        dropFile('${work.path}\\hoshie.json');
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.text('请拖入一个 ZIP 备份文件。'), findsOneWidget);
        await db.update('profile', {'nickname': '保留当前资料'});
        dropFile(backup);
        await tap('取消');
        expect((await db.query('profile')).first['nickname'], '保留当前资料');
        await tester.pumpAndSettle();
        dropFile(backup);
        await tap('替换并恢复');
        for (
          var i = 0;
          i < 50 && find.byType(BackButton).evaluate().isNotEmpty;
          i++
        ) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        await tester.pumpAndSettle();
        expect(
          (await db.query('profile')).first['nickname'],
          tables['profile']!.first['nickname'],
        );
        expect(find.text('恢复完成'), findsOneWidget);
        expect(
          tester
              .widget<Material>(find.byKey(const ValueKey('desktop-notice')))
              .shape,
          isA<StadiumBorder>(),
        );
        final notice = find.byKey(const ValueKey('desktop-notice'));
        final position = tester.getCenter(notice);
        for (final icon in [
          Icons.account_circle_outlined,
          Icons.settings_outlined,
        ]) {
          await tester.tap(find.byIcon(icon));
          await tester.pump();
          for (var frame = 0; frame < 4; frame++) {
            await tester.pump(const Duration(milliseconds: 55));
            expect(tester.getCenter(notice), position);
          }
          await tester.pumpAndSettle();
        }
        await tap('存储目录');
        await tap('Appdata 目录');
        await tester.tap(find.byType(FilledButton).last);
        await tester.pumpAndSettle();
        for (var i = 0; i < 40 && storage.pending == null; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        await tester.pumpAndSettle();
        expect(storage.pending, isFalse);
        expect(find.text('请重启 Hoshie'), findsOneWidget);
        expect(find.text('立即重启'), findsOneWidget);
        await tap('稍后');
        await tester.pumpAndSettle();
        await tap('约稿设置');
        expect(sidebar, findsOneWidget);
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        expect(find.byType(BackButton), findsNothing);
        if (size.width >= 1020) {
          await tester.tap(find.byIcon(Icons.menu_open_rounded));
          await tester.pumpAndSettle();
          expect(tester.getSize(sidebar).width, 84);
          await tester.tap(find.byKey(const ValueKey('expand-sidebar')));
          await tester.pumpAndSettle();
          expect(tester.getSize(sidebar).width, 212);
        }
        await tap('约稿设置');
        await tester.tap(find.byIcon(Icons.account_circle_outlined));
        await tester.pumpAndSettle();
        expect(find.byIcon(Icons.settings_outlined), findsOneWidget);
        expect(find.byIcon(Icons.insights_outlined), findsOneWidget);
        expect(find.byType(BackButton), findsNothing);
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await loadConfig(db);
      expect(initialized, isTrue);
      expect(monochrome, isTrue);
      final secrets = WindowsCloudSettings(File(db.path).parent);
      final saved = await secrets.read();
      expect(saved, contains('integration-secret'));
      expect(
        String.fromCharCodes(await secrets.file.readAsBytes()),
        isNot(contains('integration-secret')),
      );
      await db.close();
      if (storage.pending != null) {
        final migrated = await storage.resolve();
        expect(migrated.path, storage.roaming.path);
        final moved = WindowsCloudSettings(
          Directory('${migrated.path}/database'),
        );
        expect(await moved.read(), saved);
        await moved.clear();
        expect(await moved.read(), isNull);
      }
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
    skip: !Platform.isWindows,
  );
}
