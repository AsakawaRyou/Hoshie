import 'dart:io';

import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;

import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart'
    show PointerDeviceKind, kSecondaryMouseButton;
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hoshie/cloud_transport.dart' show CloudIssue;
import 'package:hoshie/main.dart'
    show
        Hoshie,
        Home,
        Details,
        OrderCalendar,
        documents,
        message,
        cloudAuthPaused,
        cloudRunner,
        Editor,
        CharacterPage,
        ArtistEditor;
import 'package:hoshie/store.dart';
import 'package:sqflite/sqflite.dart' show Database, Transaction;

class _Db extends Fake implements Database, Transaction {
  int reads = 0;

  @override
  dynamic noSuchMethod(Invocation call) {
    final args = call.positionalArguments;
    if (call.memberName == #transaction) {
      return Function.apply(args.first as Function, [this]);
    }
    if (call.memberName == #rawQuery || call.memberName == #query) {
      reads++;
      return Future<List<RowData>>.value([
        if (args.first == 'options') ...choices,
        if (args.first.toString().startsWith('SELECT * FROM orders'))
          {
            'id': 42,
            'title': '星空',
            'artist': '小明',
            'stage': '计划中',
            'price': 10000,
            'paid': 0,
            'actual': 0,
            'currency': 'CNY',
            'base': 'CNY',
            'scheduled': '',
            'due': '',
            'orderedOn': '',
            'platform': '',
            'license': '未设置',
            'note': '',
            'photo': '',
          },
      ]);
    }
    return super.noSuchMethod(call);
  }
}

class _RefreshDb extends _Db {
  @override
  Future<void> execute(String sql, [List<Object?>? arguments]) async {}

  @override
  dynamic noSuchMethod(Invocation call) {
    if (call.memberName == #query || call.memberName == #rawQuery) {
      final sql = call.positionalArguments.first;
      if (sql == 'local_dataset' ||
          sql == 'cloud_link' ||
          sql.toString().startsWith('SELECT lastSync FROM cloud_link')) {
        return Future.value(<RowData>[
          {
            'generation': 'local',
            'pair': 'test',
            'baseline': '{}',
            'lastSync': 1,
          },
        ]);
      }
    }
    return super.noSuchMethod(call);
  }
}

class _OfflineClient extends Fake implements HttpClient {
  Object issue = const SocketException('offline');
  final requests = <String>[];
  @override
  Duration? connectionTimeout;
  @override
  bool autoUncompress = true;
  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async {
    requests.add('$method ${url.pathSegments.last}');
    throw issue;
  }

  @override
  void close({bool force = false}) {}
}

const _refreshConfig = {
  'kind': 'WebDAV',
  'url': 'https://example.invalid/dav/',
  'pair': 'test',
  'folder': 'hoshie-app-data',
  'minutes': '0',
};

class _MenuDb extends _Db {
  _MenuDb(this.grid);
  final bool grid;
  final deleted = <String>[];
  int syncChecks = 0;
  int artistReads = 0;

  @override
  dynamic noSuchMethod(Invocation call) {
    final args = call.positionalArguments;
    if (call.memberName == #execute) return Future<void>.value();
    if (call.memberName == #update && args.first == 'characters') {
      return Future<int>.value(1);
    }
    if (call.memberName == #delete) {
      deleted.add(args.first as String);
      return Future<int>.value(1);
    }
    if (call.memberName == #query || call.memberName == #rawQuery) {
      final sql = args.first.toString();
      if (sql.contains('FROM cloud_link')) syncChecks++;
      if (sql == 'settings' && grid) {
        return Future<List<RowData>>.value([
          for (final key in ['artistGrid', 'characterGrid'])
            {'key': key, 'value': 1},
        ]);
      }
      if (sql == 'characters') {
        return Future<List<RowData>>.value([
          if (!deleted.contains('characters'))
            {'id': 4, 'name': '角色甲', 'avatar': '', 'tint': 0xff445566},
        ]);
      }
      if (sql.contains('FROM artists a')) {
        artistReads++;
        return Future<List<RowData>>.value([
          if (!deleted.contains('artists'))
            {
              'id': 8,
              'name': '画师甲',
              'url': '',
              'contact': '',
              'ordersCount': 0,
              'base': null,
            },
        ]);
      }
      if (sql.startsWith('SELECT * FROM orders') &&
          deleted.contains('orders')) {
        return Future<List<RowData>>.value([]);
      }
    }
    return super.noSuchMethod(call);
  }
}

void main() {
  setUp(() {
    // Non-Windows hosts request native sort keys while Home is loading.
    // Use the local fallback in widget tests without a native plugin.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(documents, (call) async => null);
  });

  Future<_MenuDb> openWithSync(WidgetTester tester) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    FlutterSecureStorage.setMockInitialValues({'hoshie.autoCheckUpdates': '0'});
    final db = _MenuDb(false);
    await tester.pumpWidget(
      MaterialApp(home: Home(db, Directory('.'), 0, () {}, (_) {})),
    );
    await tester.pumpAndSettle();
    cloudRunner.timer?.cancel();
    final next = cloudRunner.next;
    addTearDown(() {
      cloudRunner.config = null;
      cloudRunner.paused = false;
      cloudRunner.status = '';
      cloudRunner.next = next;
      cloudRunner.clearNotices();
    });
    cloudRunner.config = {
      'pair': 'test',
      'minutes': '0',
      'folder': 'hoshie-app-data',
    };
    return db;
  }

  testWidgets('首次和再次切入画师页时首帧直接显示列表，不重复查询', (tester) async {
    FlutterSecureStorage.setMockInitialValues({'hoshie.autoCheckUpdates': '0'});
    final db = _MenuDb(false);
    await tester.pumpWidget(
      MaterialApp(home: Home(db, Directory('.'), 0, () {}, (_) {})),
    );
    await tester.pumpAndSettle();
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.byIcon(Icons.brush_outlined));
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('画师甲'), findsOneWidget);
      expect(db.artistReads, 1);
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.people_outline));
      await tester.pumpAndSettle();
    }
  });

  testWidgets('角色快捷编辑取消后不请求同步，保存后立即请求同步', (tester) async {
    final db = await openWithSync(tester);
    await tester.tap(find.byIcon(Icons.people_outline));
    await tester.pumpAndSettle();
    for (final saved in [false, true]) {
      await tester.longPress(find.text('角色甲'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('编辑'));
      await tester.pumpAndSettle();
      if (saved) {
        await tester.enterText(find.byType(TextFormField).first, '角色乙');
        await tester.tap(find.text('保存'));
      } else {
        await tester.pageBack();
      }
      await tester.pumpAndSettle();
      expect(find.byType(CharacterPage), findsNothing);
      expect(db.syncChecks, saved ? 1 : 0);
    }
  });

  testWidgets('约稿快捷编辑仅在保存成功后立即请求同步', (tester) async {
    final db = await openWithSync(tester);
    await tester.tap(find.byIcon(Icons.assignment_outlined));
    await tester.pumpAndSettle();
    for (final saved in [false, true]) {
      await tester.longPress(find.text('星空'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('编辑'));
      await tester.pumpAndSettle();
      final editor = tester.element(find.byType(Editor));
      Navigator.of(editor).pop(saved ? true : null);
      await tester.pumpAndSettle();
      expect(db.syncChecks, saved ? 1 : 0);
    }
  });

  for (final windows in [true, false]) {
    for (final grid in [true, false]) {
      testWidgets('约稿角色画师菜单 编辑与确认删除 Windows=$windows grid=$grid', (
        tester,
      ) async {
        FlutterSecureStorage.setMockInitialValues({
          'hoshie.autoCheckUpdates': '0',
        });
        debugDefaultTargetPlatformOverride = windows
            ? TargetPlatform.windows
            : TargetPlatform.android;
        try {
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = const Size(500, 850);
          final db = _MenuDb(grid);
          await tester.pumpWidget(
            MaterialApp(home: Home(db, Directory('.'), 0, () {}, (_) {})),
          );
          await tester.pumpAndSettle();
          for (final (icon, label, editor, table) in [
            (Icons.assignment_outlined, '星空', Editor, 'orders'),
            (Icons.people_outline, '角色甲', CharacterPage, 'characters'),
            (Icons.brush_outlined, '画师甲', ArtistEditor, 'artists'),
          ]) {
            await tester.tap(find.byIcon(icon));
            await tester.pumpAndSettle();
            Future<void> menu() async {
              if (windows) {
                await tester.tap(
                  find.text(label),
                  kind: PointerDeviceKind.mouse,
                  buttons: kSecondaryMouseButton,
                );
              } else {
                await tester.longPress(find.text(label));
              }
              await tester.pumpAndSettle();
              expect(find.text('编辑'), findsOneWidget);
              expect(find.text('删除'), findsOneWidget);
            }

            await menu();
            await tester.tap(find.text('编辑'));
            await tester.pumpAndSettle();
            expect(find.byType(editor), findsOneWidget);
            await tester.pageBack();
            await tester.pumpAndSettle();
            await menu();
            await tester.tap(find.text('删除'));
            await tester.pumpAndSettle();
            expect(find.byType(AlertDialog), findsOneWidget);
            expect(db.deleted, isNot(contains(table)));
            await tester.tap(find.text('删除'));
            await tester.pumpAndSettle();
            expect(db.deleted, contains(table));
            expect(find.text(label), findsNothing);
          }
        } finally {
          await tester.pumpWidget(const SizedBox());
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
          debugDefaultTargetPlatformOverride = null;
        }
      });
    }
  }
  testWidgets('401 暂停自动同步，重启后仍生效，允许手动重试且不影响新凭据', (tester) async {
    final previous = initialized;
    initialized = true;
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() {
      initialized = previous;
      debugDefaultTargetPlatformOverride = null;
    });
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    FlutterSecureStorage.setMockInitialValues({'hoshie.autoCheckUpdates': '0'});
    final db = _RefreshDb();
    await tester.pumpWidget(Hoshie(db, Directory('.'), 0));
    await tester.pumpAndSettle();
    cloudRunner.timer?.cancel();
    final previousNext = cloudRunner.next;
    addTearDown(() {
      cloudRunner.config = null;
      cloudRunner.last = null;
      cloudRunner.next = previousNext;
      cloudRunner.status = '';
      cloudRunner.paused = false;
      cloudRunner.clearNotices();
    });
    cloudRunner.config = _refreshConfig;
    final client = _OfflineClient()..issue = const CloudIssue('HTTP 401');
    Future<String> sync({bool manual = false}) => HttpOverrides.runZoned(
      () => cloudRunner.tick(
        tester.state(find.byType(Home)),
        force: true,
        manual: manual,
      ),
      createHttpClient: (_) => client,
    );
    expect(await sync(), 'authPaused');
    await tester.pumpAndSettle();
    expect(find.textContaining('已暂停自动同步'), findsOneWidget);
    expect(cloudRunner.paused, isTrue);
    expect(await cloudAuthPaused(_refreshConfig), isTrue);
    cloudRunner.requestUpload();
    expect(await sync(), 'notStarted');
    expect(client.requests, ['GET head.json']);

    // Discard in-memory state as on restart. Both engines use the same marker.
    cloudRunner.paused = false;
    cloudRunner.status = '';
    expect(await sync(), 'authPaused');
    expect(client.requests, hasLength(1));
    client.issue = const SocketException('offline');
    expect(await sync(manual: true), 'failed');
    expect(await sync(), 'notStarted');
    expect(client.requests, hasLength(2));
    expect(await cloudAuthPaused(_refreshConfig), isTrue);
    expect(await cloudAuthPaused({..._refreshConfig, 'pair': 'other'}), isFalse);
    cloudRunner.config = {..._refreshConfig, 'authRevision': 'new'};
    cloudRunner.paused = false;
    client.issue = const CloudIssue('HTTP 403');
    expect(await sync(), 'HTTP 403');
    expect(cloudRunner.paused, isFalse);
    expect(client.requests, hasLength(3));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Windows 首页同步页面尚未登记时，点击刷新仍会尝试同步', (tester) async {
    final previous = initialized;
    initialized = true;
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    FlutterSecureStorage.setMockInitialValues({'hoshie.autoCheckUpdates': '0'});
    try {
      final db = _RefreshDb();
      await tester.pumpWidget(Hoshie(db, Directory('.'), 0));
      await tester.pumpAndSettle();
      cloudRunner.timer?.cancel();
      final client = _OfflineClient();
      cloudRunner.config = _refreshConfig;
      await tester.pumpWidget(Hoshie(db, Directory('.'), 0));
      await tester.pumpAndSettle();
      cloudRunner.surfaces.remove(tester.state(find.byType(Home)));
      expect(cloudRunner.uploadSurface, isNull);
      await HttpOverrides.runZoned(
        () => tester.tap(find.byIcon(Icons.sync_rounded)),
        createHttpClient: (_) => client,
      );
      await tester.pumpAndSettle();
      expect(client.requests, ['GET head.json']);
      expect(find.textContaining('同步失败'), findsOneWidget);
      expect(find.textContaining('未开始同步'), findsNothing);
      expect(find.text('同步完成'), findsNothing);
      cloudRunner.status = '';
      for (final state in const [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.detached,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      expect(cloudRunner.uploadSurface, isNull);
      await HttpOverrides.runZoned(
        () => tester.sendKeyEvent(LogicalKeyboardKey.f5),
        createHttpClient: (_) => client,
      );
      await tester.idle();
      expect(client.requests, ['GET head.json', 'GET head.json']);
      expect(cloudRunner.status, 'failed');
      expect(cloudRunner.activeSurface, isNull);
    } finally {
      cloudRunner.config = null;
      cloudRunner.last = null;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpWidget(const SizedBox());
      cloudRunner.status = '';
      cloudRunner.clearNotices();
      initialized = previous;
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('Windows F5 遇到网络错误、延迟拉取时不误报同步完成', (tester) async {
    final previous = initialized;
    initialized = true;
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    FlutterSecureStorage.setMockInitialValues({'hoshie.autoCheckUpdates': '0'});
    final db = _RefreshDb();
    try {
      await tester.pumpWidget(Hoshie(db, Directory('.'), 0));
      await tester.pumpAndSettle();
      cloudRunner.timer?.cancel();
      final client = _OfflineClient();
      cloudRunner.config = _refreshConfig;
      Future<bool> refresh() => HttpOverrides.runZoned(
        () => tester.sendKeyEvent(LogicalKeyboardKey.f5),
        createHttpClient: (_) => client,
      );
      cloudRunner.status = '';
      await refresh();
      await tester.pumpAndSettle();
      expect(client.requests, ['GET head.json']);
      expect(find.textContaining('同步失败'), findsOneWidget);
      expect(find.text('同步完成'), findsNothing);
      cloudRunner.status = '';
      cloudRunner.paused = true;
      client.issue = const CloudIssue('review');
      await refresh();
      await tester.pumpAndSettle();
      expect(find.textContaining('返回设置或主页'), findsOneWidget);
      expect(find.text('同步完成'), findsNothing);
    } finally {
      await tester.pumpWidget(const SizedBox());
      cloudRunner.config = null;
      cloudRunner.last = null;
      cloudRunner.paused = false;
      cloudRunner.status = '';
      cloudRunner.clearNotices();
      initialized = previous;
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('Windows 暗色普通提示使用深色药丸，3 秒后关闭', (tester) async {
    final previous = initialized;
    initialized = true;
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    FlutterSecureStorage.setMockInitialValues({'hoshie.autoCheckUpdates': '0'});
    try {
      await tester.pumpWidget(
        Hoshie(_Db(), Directory('.'), ThemeMode.dark.index),
      );
      await tester.pumpAndSettle();
      final home = tester.element(find.byType(Home));
      final colors = Theme.of(home).colorScheme;
      message(home, '保存失败');
      await tester.pumpAndSettle();
      final pill = find.byKey(const ValueKey('desktop-notice'));
      final material = tester.widget<Material>(pill);
      expect(material.shape, isA<StadiumBorder>());
      expect(material.color, colors.surfaceContainer);
      expect(
        tester.widget<Text>(find.text('保存失败')).style?.color,
        colors.onSurface,
      );
      await tester.pump(const Duration(seconds: 2));
      expect(pill, findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(pill, findsNothing);
    } finally {
      await tester.pumpWidget(const SizedBox());
      initialized = previous;
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('Windows 宽窗口侧栏和窄窗口底栏切换时保留当前页面', (tester) async {
    final previous = initialized;
    initialized = true;
    addTearDown(() => initialized = previous);
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    FlutterSecureStorage.setMockInitialValues({'hoshie.autoCheckUpdates': '0'});
    try {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 720);
      final db = _Db();
      await tester.pumpWidget(Hoshie(db, Directory('.'), 0));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('desktop-sidebar')), findsOneWidget);
      expect(
        tester.widget<Text>(find.text('Hoshie')).style?.decoration,
        TextDecoration.none,
      );
      expect(find.byKey(const ValueKey('desktop-dashboard')), findsOneWidget);
      expect(find.byType(VerticalDivider), findsNothing);
      expect(find.byType(FloatingActionButton), findsNothing);
      expect(find.text('添加约稿'), findsOneWidget);
      final reads = db.reads;
      await tester.sendKeyEvent(LogicalKeyboardKey.f5);
      await tester.pumpAndSettle();
      expect(db.reads, greaterThan(reads));
      expect(find.byKey(const ValueKey('desktop-notice')), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
      tester.view.physicalSize = const Size(860, 620);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('desktop-sidebar')), findsOneWidget);
      expect(
        tester.getSize(find.byKey(const ValueKey('desktop-sidebar'))).width,
        84,
      );
      expect(find.byKey(const ValueKey('expand-sidebar')), findsNothing);
      expect(find.byIcon(Icons.menu_open_rounded), findsNothing);
      expect(find.byKey(const ValueKey('desktop-dashboard')), findsNothing);
      tester.view.physicalSize = const Size(1280, 720);
      await tester.pumpAndSettle();
      expect(
        tester.getSize(find.byKey(const ValueKey('desktop-sidebar'))).width,
        212,
      );
      tester.view.physicalSize = const Size(860, 620);
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.assignment_outlined));
      await tester.pumpAndSettle();
      expect(find.text('星空'), findsOneWidget);
      await tester.tap(find.text('不分组'));
      await tester.pumpAndSettle();
      expect(find.text('按画师'), findsOneWidget);
      final sidebar = find.byKey(const ValueKey('desktop-sidebar'));
      await tester.tapAt(tester.getCenter(sidebar));
      await tester.pumpAndSettle();
      expect(find.text('按画师'), findsNothing);
      await tester.tap(find.text('不分组'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('按画师'));
      await tester.pumpAndSettle();
      expect(
        find.byIcon(Icons.brush_outlined),
        findsNWidgets(2),
      ); // Sidebar and selector.
      await tester.tap(find.byIcon(Icons.expand_more_rounded).first);
      await tester.pumpAndSettle();
      expect(find.text('星空'), findsNothing);
      await tester.tap(find.byIcon(Icons.expand_more_rounded).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('星空'));
      await tester.pumpAndSettle();
      expect(find.byType(Details), findsOneWidget);
      expect(find.byKey(const ValueKey('desktop-sidebar')), findsOneWidget);
      await tester.tap(find.byIcon(Icons.assignment));
      await tester.pumpAndSettle();
      expect(find.byType(Details), findsNothing);
      tester.view.physicalSize = const Size(420, 650);
      await tester.pumpAndSettle();
      expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        1,
      );
      expect(find.text('星空'), findsOneWidget);
    } finally {
      await tester.pumpWidget(const SizedBox());
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      debugDefaultTargetPlatformOverride = null;
    }
  });
  testWidgets('冷启动打开约稿，点击画师事件返回日历，重启保留计划中筛选', (tester) async {
    final old = choices;
    choices = [
      {'id': 1, 'category': 'stage', 'name': '计划中', 'kind': '计划中'},
    ];
    addTearDown(() => choices = old);
    FlutterSecureStorage.setMockInitialValues({'hoshie.autoCheckUpdates': '0'});
    final messenger = tester.binding.defaultBinaryMessenger;
    Map<String, Object>? pending = {'day': '2026-01-01', 'orderId': 42};
    messenger.setMockMethodCallHandler(documents, (call) async {
      if (call.method != 'takeReminder') return null;
      final result = pending;
      pending = null;
      return result;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(documents, null));
    Future<void> launch() async {
      await tester.pumpWidget(
        MaterialApp(home: Home(_Db(), Directory('.'), 0, () {}, (_) {})),
      );
      await tester.pumpAndSettle();
    }

    await launch();
    expect(find.byType(Details), findsOneWidget);
    pending = {'day': '2028-02-29', 'orderId': 0};
    await messenger.handlePlatformMessage(
      documents.name,
      documents.codec.encodeMethodCall(const MethodCall('reminderTap')),
      (_) {},
    );
    await tester.pumpAndSettle();
    expect(find.byType(Details), findsNothing);
    expect(
      tester.widget<OrderCalendar>(find.byType(OrderCalendar)).selected,
      DateTime(2028, 2, 29),
    );
    await tester.tap(find.byIcon(Icons.assignment_outlined));
    await tester.pumpAndSettle();
    final planned = find.widgetWithText(ChoiceChip, '计划中');
    await tester.ensureVisible(planned);
    await tester.tap(planned);
    await tester.pumpAndSettle();
    expect(find.text('星空'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await launch();
    await tester.tap(find.byIcon(Icons.assignment_outlined));
    await tester.pumpAndSettle();
    expect(tester.widget<ChoiceChip>(planned).selected, isTrue);
    await tester.pumpWidget(const SizedBox());
  });
}
