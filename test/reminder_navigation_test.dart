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
        FilterPage,
        OrderFilter,
        Details,
        OrderCalendar,
        OrderListRow,
        HomePendingSummary,
        StatsPage,
        documents,
        message,
        cloudAuthPaused,
        cloudRunner,
        Editor,
        CharacterPage,
        CharacterSummary,
        OrderCounts,
        ArtistEditor;
import 'package:hoshie/store.dart';
import 'package:sqflite/sqflite.dart' show Database, Transaction;

class _Db extends Fake implements Database, Transaction {
  int reads = 0;
  int paid = 0;
  List<RowData> extraOrders = [];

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
        if (args.first == 'payments' && paid > 0)
          {
            'orderId': 42,
            'paid': paid,
            'actual': paid,
            'paidOn': dateKey(DateTime.now()),
          },
        if (args.first.toString().startsWith('SELECT * FROM orders')) ...[
          {
            'id': 42,
            'title': '星空',
            'artist': '小明',
            'stage': '计划中',
            'price': 10000,
            'paid': paid,
            'actual': paid,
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
          ...extraOrders,
        ],
      ]);
    }
    return super.noSuchMethod(call);
  }
}

class _OverviewDb extends _MenuDb {
  _OverviewDb() : super(false);

  @override
  dynamic noSuchMethod(Invocation call) {
    final sql = call.positionalArguments.first.toString();
    if (sql == 'artists') {
      return Future.value(<RowData>[
        {'id': 8, 'name': '画师甲', 'url': ''},
      ]);
    }
    if (sql == 'prefs') {
      return Future.value(<RowData>[{'unit': unit, 'seed': seed}]);
    }
    if (sql.startsWith('SELECT * FROM orders WHERE artist=')) {
      return Future.value(extraOrders.where((o) => o['artist'] == '画师甲').toList());
    }
    if (sql.contains('FROM order_characters l')) {
      return Future.value(<RowData>[
        for (final row in extraOrders)
          if (row['id'] != 5)
            {'orderId': row['id'], 'characterId': 4, 'name': characterName},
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
  String characterName = '角色甲';
  int characterFailures = 0;
  int characterLookups = 0;

  @override
  dynamic noSuchMethod(Invocation call) {
    final args = call.positionalArguments;
    if (call.memberName == #execute) return Future<void>.value();
    if (call.memberName == #update && args.first == 'characters') {
      characterName = (args[1] as RowData)['name'] as String;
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
        if (call.namedArguments[#where] == 'id=?') {
          characterLookups++;
          if (characterFailures > 0) {
            characterFailures--;
            return Future<List<RowData>>.error(StateError('Read failed'));
          }
        }
        return Future<List<RowData>>.value([
          if (!deleted.contains('characters'))
            {'id': 4, 'name': characterName, 'avatar': '', 'tint': 0xff445566},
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

  for (final failures in [1, 3]) {
    testWidgets('角色保存后读取失败 $failures 次，刷新成功前不能编辑旧资料', (tester) async {
      final db = _MenuDb(false);
      await tester.pumpWidget(
        MaterialApp(
          home: CharacterPage.overview(db, Directory('.'), {'id': 4}),
        ),
      );
      await tester.pumpAndSettle();
      final edit = find.widgetWithIcon(IconButton, Icons.edit_outlined);
      await tester.tap(edit);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, '角色乙');
      db.characterFailures = failures;
      await tester.tap(find.text('保存'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.widget<IconButton>(edit).onPressed, isNull);
      expect(find.text('角色甲'), findsNothing);
      await tester.pumpAndSettle();
      expect(db.characterLookups, failures == 1 ? 3 : 4);
      if (failures == 3) {
        expect(find.text('读取失败'), findsOneWidget);
        expect(tester.widget<IconButton>(edit).onPressed, isNull);
        await tester.tap(find.text('重试'));
        await tester.pumpAndSettle();
      }
      expect(find.widgetWithText(AppBar, '角色乙'), findsOneWidget);
      await tester.tap(edit);
      await tester.pumpAndSettle();
      expect(find.text('角色乙'), findsOneWidget);
    });
  }

  for (final windows in [false, true]) {
    testWidgets('角色与画师详情统计跳到约稿并应用高级筛选 Windows=$windows', (tester) async {
      final previous = initialized;
      final oldChoices = choices;
      choices = [
        {'id': 1, 'category': 'stage', 'name': '草稿', 'kind': '进行中'},
        {'id': 2, 'category': 'stage', 'name': '计划中', 'kind': '计划中'},
        {'id': 3, 'category': 'stage', 'name': '已完成', 'kind': '已完成'},
      ];
      addTearDown(() => choices = oldChoices);
      initialized = true;
      addTearDown(() => initialized = previous);
      FlutterSecureStorage.setMockInitialValues({
        'hoshie.autoCheckUpdates': '0',
        'hoshie.orders.filter': '已取消',
      });
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(windows ? 1280 : 420, 900);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      debugDefaultTargetPlatformOverride =
          windows ? TargetPlatform.windows : TargetPlatform.android;
      try {
        final db = _OverviewDb();
        final sample = (await db.rawQuery('SELECT * FROM orders')).single;
        final now = DateTime.now();
        final otherMonth = DateTime(now.year, now.month == 1 ? 2 : 1);
        final yesterday = dateKey(DateTime(now.year, now.month, now.day - 1));
        final dates = [
          '',
          dateKey(DateTime(now.year - 1)),
          dateKey(otherMonth),
          dateKey(now),
          dateKey(now),
          dateKey(now),
        ];
        db.extraOrders = [
          for (final (i, date) in dates.indexed)
            {
              ...sample,
              'id': i + 1,
              'artist': i == 5 ? '画师乙' : '画师甲',
              'due': switch (i) {
                0 || 1 || 2 || 5 => yesterday,
                3 => dateKey(now),
                _ => '',
              },
              'stage': i == 1 || i == 2 ? '已完成' : '草稿',
              'completedOn': switch (i) {
                1 => dateKey(now),
                2 => yesterday,
                _ => '',
              },
              'title': '测试稿件$i',
              'orderedOn': date,
            },
        ];
        await tester.pumpWidget(Hoshie(db, Directory('.'), 0));
        await tester.pumpAndSettle();
        for (final character in [true, false]) {
          final labels = [
            '全部约稿',
            '本年约稿',
            if (!character) ...['本月约稿', '逾期约稿'],
            '进行中',
          ];
          for (final (i, label) in labels.indexed) {
            await tester.tap(find.byIcon(
              character ? Icons.people_outline : Icons.brush_outlined,
            ));
            await tester.pumpAndSettle();
            await tester.tap(find.text(character ? '角色甲' : '画师甲'));
            await tester.pumpAndSettle();
            if (i == 0) {
              final overdue = find.text('逾期约稿');
              if (character) {
                expect(overdue, findsNothing);
              } else {
                final cell = find.ancestor(
                  of: overdue,
                  matching: find.byType(InkWell),
                ).first;
                expect(tester.widget<InkWell>(cell).onTap, isNotNull);
                expect(find.descendant(of: cell, matching: find.text('2')), findsOneWidget);
                expect(
                  tester.getCenter(overdue).dx,
                  inExclusiveRange(
                    tester.getCenter(find.text('全部约稿')).dx,
                    tester.getCenter(find.text('本年约稿')).dx,
                  ),
                );
              }
            }
            final target = find.descendant(
              of: find.byType(character ? CharacterSummary : OrderCounts),
              matching: find.text(label),
            );
            await tester.tap(target);
            await tester.pumpAndSettle();
            final ids = tester.widgetList<OrderListRow>(find.byType(OrderListRow))
                .map((row) => row.order['id']);
            if (label == '逾期约稿') {
              expect(ids, unorderedEquals([1, 2]));
            } else {
              expect(ids, unorderedEquals([
                if (i == 0) ...[1, 2],
                if (label == '进行中') 1,
                if (i < 2) 3,
                4,
                character ? 6 : 5,
              ]));
            }
            await tester.tap(find.byTooltip('高级筛选'));
            await tester.pumpAndSettle();
            final filter = tester.widget<FilterPage>(find.byType(FilterPage)).filter;
            expect(filter.groups, {
              if (character) 'characters': {4} else 'artist': {'画师甲'},
              if (label == '进行中') 'kind': {'进行中'},
              if (label == '逾期约稿') 'kind': {'逾期稿件'},
            });
            if (label == '逾期约稿') {
              await tester.tap(find.text('阶段分类'));
              await tester.pumpAndSettle();
              final chip = find.widgetWithText(FilterChip, '逾期稿件');
              expect(tester.widget<FilterChip>(chip).selected, isTrue);
            }
            final period = label == '本年约稿' || label == '本月约稿'
                ? OrderFilter.period(now, year: label == '本年约稿')
                : OrderFilter();
            expect((filter.from, filter.to), (period.from, period.to));
            await tester.binding.handlePopRoute();
            await tester.pumpAndSettle();
          }
        }
        for (final name in ['角色甲', '画师甲']) {
          await tester.tap(find.text('测试稿件3'));
          await tester.pumpAndSettle();
          final link = find.descendant(
            of: find.byType(Details),
            matching: find.text(name),
          );
          await tester.ensureVisible(link);
          await tester.pumpAndSettle();
          await tester.tap(link);
          await tester.pumpAndSettle();
          await tester.tap(find.text(name == '角色甲' ? '本年约稿' : '本月约稿'));
          await tester.pumpAndSettle();
          expect(find.byType(Details), findsNothing);
          expect(find.byType(OrderListRow), findsNWidgets(name == '角色甲' ? 3 : 2));
          expect(find.text(name == '角色甲' ? '测试稿件5' : '测试稿件4'), findsOneWidget);
        }
      } finally {
        await tester.pumpWidget(const SizedBox());
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }

  testWidgets('角色详情只读，编辑后刷新名称，删除后返回列表', (tester) async {
    final db = await openWithSync(tester);
    await tester.tap(find.byIcon(Icons.people_outline));
    await tester.pumpAndSettle();
    await tester.tap(find.text('角色甲'));
    await tester.pumpAndSettle();
    expect(find.text('全部约稿'), findsOneWidget);
    expect(find.byType(TextFormField), findsNothing);
    expect(find.text('删除角色'), findsNothing);
    expect(find.text('保存'), findsNothing);
    expect(db.syncChecks, 0);

    Future<void> edit() async {
      await tester.tap(find.byTooltip('编辑角色'));
      await tester.pumpAndSettle();
    }

    await edit();
    await tester.enterText(find.byType(TextFormField).first, '角色乙');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AppBar, '角色乙'), findsOneWidget);
    expect(find.byType(TextFormField), findsNothing);
    expect(db.syncChecks, 1);
    await edit();
    // The offline sync notice may cover the bottom of a short screen.
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('删除角色'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除角色'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, '删除'));
    await tester.pumpAndSettle();
    expect(find.byType(CharacterPage), findsNothing);
    expect(find.text('角色乙'), findsNothing);
    expect(db.deleted, contains('characters'));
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
            if (table == 'characters') {
              await tester.tap(find.text(label));
              await tester.pumpAndSettle();
              expect(find.byTooltip('编辑角色'), findsOneWidget);
              expect(find.byType(TextFormField), findsNothing);
              await tester.pageBack();
              await tester.pumpAndSettle();
            }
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
            if (table == 'characters') {
              expect(find.text('角色名称'), findsOneWidget);
            }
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
  for (final (platform, manual) in [
    (TargetPlatform.android, false),
    (TargetPlatform.android, true),
    (TargetPlatform.windows, false),
    (TargetPlatform.windows, true),
  ]) {
    testWidgets('$platform 启动同步等待 400 毫秒，手动刷新不重复请求 manual=$manual', (tester) async {
      final previous = initialized;
      final previousNext = cloudRunner.next;
      initialized = true;
      debugDefaultTargetPlatformOverride = platform;
      try {
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        FlutterSecureStorage.setMockInitialValues({'hoshie.autoCheckUpdates': '0'});
        await tester.pumpWidget(Hoshie(_RefreshDb(), Directory('.'), 0));
        await tester.pumpAndSettle();
        cloudRunner.config = _refreshConfig;
        cloudRunner.paused = false;
        final client = _OfflineClient();
        await HttpOverrides.runZoned(() async {
          cloudRunner.startSyncTimer();
          await tester.pump(const Duration(milliseconds: 399));
          expect(await cloudRunner.tick(
            tester.state(find.byType(Home)), force: true,
          ), 'notStarted');
          expect(client.requests, isEmpty);
          if (manual) {
            expect(await cloudRunner.tick(
              tester.state(find.byType(Home)), force: true, manual: true,
            ), 'failed');
            expect(client.requests, ['GET head.json']);
          }
          await tester.pump(const Duration(milliseconds: 1));
          await tester.pump();
          expect(client.requests, ['GET head.json']);
        }, createHttpClient: (_) => client);
      } finally {
        await tester.pumpWidget(const SizedBox());
        cloudRunner.timer?.cancel();
        cloudRunner.config = null;
        cloudRunner.last = null;
        cloudRunner.next = previousNext;
        cloudRunner.status = '';
        cloudRunner.clearNotices();
        initialized = previous;
        debugDefaultTargetPlatformOverride = null;
      }
    });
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

  for (final mode in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets('Windows ${mode.name} 普通提示使用胶囊，3 秒后关闭', (tester) async {
      final previous = initialized;
      initialized = true;
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      FlutterSecureStorage.setMockInitialValues({'hoshie.autoCheckUpdates': '0'});
      try {
        await tester.pumpWidget(
          Hoshie(_Db(), Directory('.'), mode.index),
        );
        await tester.pumpAndSettle();
        final home = tester.element(find.byType(Home));
        final colors = Theme.of(home).colorScheme;
        final dark = mode == ThemeMode.dark;
        expect(colors.brightness, dark ? Brightness.dark : Brightness.light);
        message(home, '保存失败');
        await tester.pumpAndSettle();
        final pill = find.byKey(const ValueKey('desktop-notice'));
        final material = tester.widget<Material>(pill);
        expect(material.shape, isA<StadiumBorder>());
        expect(find.byType(SnackBar), findsNothing);
        expect(
          material.color,
          dark ? colors.surfaceContainer : colors.inverseSurface,
        );
        expect(
          tester.widget<Text>(find.text('保存失败')).style?.color,
          dark ? colors.onSurface : colors.onInverseSurface,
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
  }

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
  void prepareWidgetEditor() {
    final old = choices;
    choices = [
      {'id': 1, 'category': 'stage', 'name': '计划中', 'kind': '计划中'},
      {'id': 2, 'category': 'stage', 'name': '排队', 'kind': '进行中'},
    ];
    addTearDown(() => choices = old);
    FlutterSecureStorage.setMockInitialValues({'hoshie.autoCheckUpdates': '0'});
  }

  testWidgets('稿件统计切换普通筛选，近期稿件按编号打开详情', (tester) async {
    prepareWidgetEditor();
    final messenger = tester.binding.defaultBinaryMessenger;
    Map<String, Object> target = {'widget': 'active'};
    messenger.setMockMethodCallHandler(documents, (call) async {
      if (call.method == 'takeReminder') return target;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(documents, null));
    Future<void> tapWidget(Map<String, Object> next) async {
      target = next;
      await messenger.handlePlatformMessage(
        documents.name,
        documents.codec.encodeMethodCall(const MethodCall('reminderTap')),
        (_) {},
      );
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(
      MaterialApp(home: Home(_Db(), Directory('.'), 0, () {}, (_) {})),
    );
    await tester.pumpAndSettle();
    bool selected(String label) =>
        tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, label)).selected;
    expect(selected('进行中'), isTrue);
    expect(find.text('星空'), findsNothing);
    await tapWidget({'widget': 'unpaid'});
    expect(selected('待付款'), isTrue);
    expect(find.text('星空'), findsOneWidget);
    await tapWidget({'widget': 'order', 'day': '2028-02-29', 'orderId': 42});
    expect(find.byType(Details), findsOneWidget);
    await tapWidget({'widget': 'active'});
    expect(find.byType(Details), findsNothing);
    expect(selected('进行中'), isTrue);
  });

  for (final creating in [false, true]) {
    testWidgets('未保存约稿时拦截所有小组件入口，撤销修改后可以跳转 新建=$creating', (tester) async {
      prepareWidgetEditor();
      final db = _Db();
      final sample = (await db.rawQuery('SELECT * FROM orders')).single;
      db.extraOrders = [
        {...sample, 'id': 55, 'title': '另一份约稿'},
      ];
      final messenger = tester.binding.defaultBinaryMessenger;
      const other = {'widget': 'order', 'day': '2028-02-29', 'orderId': 55};
      Map<String, Object> target = creating
          ? {'widget': 'add'}
          : {'widget': 'order', 'day': '2028-02-29', 'orderId': 42};
      messenger.setMockMethodCallHandler(documents, (call) async {
        if (call.method == 'takeReminder') return target;
        return null;
      });
      Future<void> tapWidget(Map<String, Object> next) async {
        target = next;
        await messenger.handlePlatformMessage(
          documents.name,
          documents.codec.encodeMethodCall(const MethodCall('reminderTap')),
          (_) {},
        );
        await tester.pumpAndSettle();
      }

      await tester.pumpWidget(
        MaterialApp(home: Home(db, Directory('.'), 0, () {}, (_) {})),
      );
      await tester.pumpAndSettle();
      if (!creating) {
        await tester.tap(find.text('编辑'));
        await tester.pumpAndSettle();
      }
      final title = find.byKey(const ValueKey('title'));
      await tester.enterText(title, '未保存的修改');
      await tester.pumpAndSettle();
      for (final action in ['order', 'home', 'stats', 'active', 'unpaid', 'add']) {
        await tapWidget(action == 'order' ? other : {'widget': action});
        expect(find.text('请先完成当前约稿的编辑'), findsOneWidget);
        expect(find.text('未保存的修改'), findsOneWidget);
        expect(find.byType(Editor, skipOffstage: false), findsOneWidget);
        await tester.pump(const Duration(seconds: 4));
        await tester.pumpAndSettle();
        expect(find.text('请先完成当前约稿的编辑'), findsNothing);
      }
      await tester.enterText(title, creating ? '' : '星空');
      await tester.pumpAndSettle();
      await tapWidget(other);
      expect(tester.widget<Details>(find.byType(Details)).item['id'], 55);
    });
  }

  testWidgets('近期稿件重复点击正在编辑的约稿时保留原稿，退出后可以再打开', (tester) async {
    prepareWidgetEditor();
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(documents, (call) async {
      if (call.method == 'takeReminder') {
        return {'day': '2028-02-29', 'orderId': 42};
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(documents, null));
    Future<void> tapOrder() async {
      await messenger.handlePlatformMessage(
        documents.name,
        documents.codec.encodeMethodCall(const MethodCall('reminderTap')),
        (_) {},
      );
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(
      MaterialApp(home: Home(_Db(), Directory('.'), 0, () {}, (_) {})),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('编辑'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('title')), '未保存的星空');
    await tapOrder();
    expect(find.text('请先完成当前约稿的编辑'), findsOneWidget);
    expect(find.text('未保存的星空'), findsOneWidget);
    expect(find.byType(Details, skipOffstage: false), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('不保存离开'));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tapOrder();
    expect(find.byType(Details), findsOneWidget);
  });

  testWidgets('编辑已有约稿时点击小组件加号提示先完成编辑并保留草稿', (tester) async {
    prepareWidgetEditor();
    final messenger = tester.binding.defaultBinaryMessenger;
    Map<String, Object> target = {'day': '2028-02-29', 'orderId': 42};
    messenger.setMockMethodCallHandler(documents, (call) async {
      if (call.method == 'takeReminder') return target;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(documents, null));
    await tester.pumpWidget(
      MaterialApp(home: Home(_Db(), Directory('.'), 0, () {}, (_) {})),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('编辑'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('title')), '星空草稿');
    target = {'widget': 'add'};
    await messenger.handlePlatformMessage(
      documents.name,
      documents.codec.encodeMethodCall(const MethodCall('reminderTap')),
      (_) {},
    );
    await tester.pumpAndSettle();
    expect(find.text('请先完成当前约稿的编辑'), findsOneWidget);
    expect(find.byType(Editor, skipOffstage: false), findsOneWidget);
    expect(tester.widget<Editor>(find.byType(Editor)).item?['id'], 42);
    expect(find.text('星空草稿'), findsOneWidget);
  });

  testWidgets('冷启动点击桌面小组件加号打开空白约稿', (tester) async {
    prepareWidgetEditor();
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(documents, (call) async {
      if (call.method == 'takeReminder') return {'widget': 'add'};
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(documents, null));
    await tester.pumpWidget(
      MaterialApp(home: Home(_Db(), Directory('.'), 0, () {}, (_) {})),
    );
    await tester.pumpAndSettle();
    expect(tester.widget<Editor>(find.byType(Editor)).item, isNull);
    await tester.enterText(find.byKey(const ValueKey('title')), '新建中的约稿');
    await messenger.handlePlatformMessage(
      documents.name,
      documents.codec.encodeMethodCall(const MethodCall('reminderTap')),
      (_) {},
    );
    await tester.pumpAndSettle();
    expect(find.byType(Editor, skipOffstage: false), findsOneWidget);
    expect(find.text('新建中的约稿'), findsOneWidget);
  });
  testWidgets('桌面小组件进入首页，点击实付打开统计，加号新建约稿', (tester) async {
    prepareWidgetEditor();
    final messenger = tester.binding.defaultBinaryMessenger;
    var target = 'home';
    final db = _Db();
    messenger.setMockMethodCallHandler(documents, (call) async {
      if (call.method == 'takeReminder') return {'widget': target};
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(documents, null));
    await tester.pumpWidget(
      MaterialApp(home: Home(db, Directory('.'), 0, () {}, (_) {})),
    );
    await tester.pumpAndSettle();
    expect(find.byType(HomePendingSummary), findsOneWidget);
    await tester.tap(find.byIcon(Icons.assignment_outlined));
    await tester.pumpAndSettle();
    // A detail screen has saved a payment, but Home still holds the old list.
    db.paid = 2300;
    target = 'stats';
    await messenger.handlePlatformMessage(
      documents.name,
      documents.codec.encodeMethodCall(const MethodCall('reminderTap')),
      (_) {},
    );
    await tester.pumpAndSettle();
    final stats = tester.widget<StatsPage>(find.byType(StatsPage));
    expect(stats.orders.single['actual'], 2300);
    expect(installments(stats.orders.single).single['actual'], 2300);
    await tester.pageBack();
    await tester.pumpAndSettle();
    target = 'add';
    await messenger.handlePlatformMessage(
      documents.name,
      documents.codec.encodeMethodCall(const MethodCall('reminderTap')),
      (_) {},
    );
    await tester.pumpAndSettle();
    expect(tester.widget<Editor>(find.byType(Editor)).item, isNull);
  });
  testWidgets('稿件按需构建，搜索覆盖屏外稿件，折叠不改变总数', (tester) async {
    FlutterSecureStorage.setMockInitialValues({
      'hoshie.autoCheckUpdates': '0',
      'hoshie.orders.filter': '全部',
    });
    final db = _Db();
    final sample = (await db.rawQuery('SELECT * FROM orders')).single;
    db.extraOrders = [
      for (var i = 100; i < 200; i++)
        {...sample, 'id': i, 'title': '稿件$i'},
    ];
    await tester.pumpWidget(
      MaterialApp(home: Home(db, Directory('.'), 0, () {}, (_) {})),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.assignment_outlined));
    await tester.pumpAndSettle();
    Finder count(int n) => find.widgetWithText(AppBar, '$n');
    expect(count(101), findsOneWidget);
    final search = find.byType(TextField).first;
    final list = find.ancestor(of: search, matching: find.byType(ListView));
    expect(
      tester.widget<ListView>(list).childrenDelegate,
      isA<SliverChildBuilderDelegate>(),
    );
    expect(find.text('稿件150'), findsNothing);
    await tester.enterText(search, '稿件150');
    await tester.pumpAndSettle();
    expect(find.byType(OrderListRow), findsOneWidget);
    expect(find.widgetWithText(OrderListRow, '稿件150'), findsOneWidget);
    expect(count(1), findsOneWidget);
    await tester.enterText(search, '');
    await tester.pumpAndSettle();
    await tester.tap(find.text('不分组'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('按画师'));
    await tester.pumpAndSettle();
    final header = find.widgetWithText(ListTile, '小明').first;
    await tester.tap(header);
    await tester.pumpAndSettle();
    expect(find.byType(OrderListRow), findsNothing);
    expect(count(101), findsOneWidget);
    await tester.tap(header);
    await tester.pumpAndSettle();
    expect(find.byType(OrderListRow), findsWidgets);
  });

  testWidgets('已逾期仅显示交稿日早于今天的进行中稿件，已取消筛选仍可恢复', (tester) async {
    final old = choices;
    addTearDown(() => choices = old);
    choices = [
      for (final (i, name) in classes.indexed)
        {'id': i + 1, 'category': 'stage', 'name': name, 'kind': name},
    ];
    FlutterSecureStorage.setMockInitialValues({
      'hoshie.autoCheckUpdates': '0',
      'hoshie.orders.filter': '已取消',
    });
    final db = _Db();
    final sample = (await db.rawQuery('SELECT * FROM orders')).single;
    final now = DateTime.now();
    String day(int offset) => dateKey(DateTime(now.year, now.month, now.day + offset));
    db.extraOrders = [
      for (final (i, stage) in classes.indexed)
        {...sample, 'id': i, 'stage': stage, 'title': '昨日$stage', 'due': day(-1)},
      for (final offset in [0, 1])
        {...sample, 'id': 10 + offset, 'stage': '进行中', 'due': day(offset)},
      {...sample, 'id': 12, 'stage': '进行中', 'due': ''},
    ];
    await tester.pumpWidget(
      MaterialApp(home: Home(db, Directory('.'), 0, () {}, (_) {})),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.assignment_outlined));
    await tester.pumpAndSettle();
    expect(find.text('昨日已取消'), findsOneWidget);
    final overdue = find.widgetWithText(ChoiceChip, '已逾期');
    await tester.ensureVisible(overdue);
    await tester.pumpAndSettle();
    await tester.tap(overdue);
    await tester.pumpAndSettle();
    expect(find.byType(OrderListRow), findsOneWidget);
    expect(find.text('昨日进行中'), findsOneWidget);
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
