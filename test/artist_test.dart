import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hoshie/main.dart'
    show
        ArtistEditor,
        Home,
        cloudRunner,
        CharacterPage,
        upgradeContactBackup,
        upgradeArtistDetailsBackup,
        ArtistsPage,
        artistSummaries,
        OrderFilter,
        ArtistOverview,
        OrderCounts,
        PaymentSummary;
import 'package:hoshie/store.dart';
import 'package:sqflite/sqflite.dart' show Database, Transaction;

class _MemoryArtists extends Fake implements Database, Transaction {
  final List<RowData> names = List.generate(
    15,
    (i) => <String, Object?>{
      'name': 'Artist $i',
      'id': i + 1,
      'url': '',
      'ordersCount': 0,
      'base': null,
      'spent': 0,
    },
  );
  @override
  dynamic noSuchMethod(Invocation call) {
    if (call.memberName == #rawQuery) {
      final sql = call.positionalArguments.first as String;
      if (sql.contains('FROM artists a')) {
        return Future<List<RowData>>.value(names.toList());
      }
      if (sql.contains('SELECT * FROM orders') &&
          (call.positionalArguments[1] as List).contains('Artist 0')) {
        return Future<List<RowData>>.value(<RowData>[
          {
            'id': 20,
            'artist': 'Artist 0',
            'title': 'Study',
            'orderedOn': '2026-12-20',
            'base': 'CNY',
            'actual': 4500,
            'stage': '草稿',
            'platform': '',
            'due': '',
          },
        ]);
      }
      return Future<List<RowData>>.value(<RowData>[]);
    }
    if (call.memberName == #query) {
      return Future<List<RowData>>.value(<RowData>[]);
    }
    if (call.memberName == #transaction) {
      final action = call.positionalArguments.first as Function;
      return Function.apply(action, [this]);
    }
    if (call.memberName == #insert) {
      final values = call.positionalArguments[1] as Map;
      final id = names.length + 1;
      names.add({
        'id': id,
        'name': values['name'],
        'url': values['url'],
        'alias': values['alias'],
        'contact': values['contact'],
        'note': values['note'],
        'ordersCount': 0,
        'base': null,
        'spent': 0,
      });
      return Future<int>.value(id);
    }
    return super.noSuchMethod(call);
  }
}

// Stop at the pairing check so tests never contact a real cloud service.
class _SyncDb extends Fake implements Database, Transaction {
  final character = <String, Object?>{
    'id': 1,
    'name': 'Yuki',
    'avatar': '',
    'tint': 0xff123456,
  };
  final artist = <String, Object?>{
    'id': 1,
    'name': 'Mika',
    'url': '',
    'contact': '',
  };
  int syncChecks = 0;
  bool linked = false;
  @override
  dynamic noSuchMethod(Invocation call) {
    final args = call.positionalArguments;
    switch (call.memberName) {
      case #transaction:
        return Function.apply(args.first as Function, [this]);
      case #execute:
        return Future<void>.value();
      case #rawQuery:
        final sql = args.first as String;
        if (sql.contains('FROM cloud_link')) syncChecks++;
        return Future<List<RowData>>.value([
          if (linked && sql.startsWith('SELECT * FROM orders'))
            {
              'id': 2,
              'title': '关联测试',
              'artist': 'Mika',
              'stage': '草稿',
              'platform': 'Skeb',
              'photo': '',
              'note': '',
              'license': '未设置',
              'currency': 'CNY',
              'base': 'CNY',
              'price': 100,
              'paid': 0,
              'actual': 0,
              'scheduled': '',
              'orderedOn': '',
              'due': '',
            },
          if (linked && sql.contains('FROM order_characters'))
            {'orderId': 2, 'characterId': 1, 'name': 'Yuki'},
        ]);
      case #delete:
        if (args.first == 'orders') linked = false;
        return Future<int>.value(1);
      case #query:
        return Future<List<RowData>>.value([
          if (args.first == 'artists') artist,
          if (args.first == 'characters') character,
        ]);
      case #update:
        if (args.first == 'artists') artist.addAll(args[1] as RowData);
        return Future<int>.value(1);
      case #insert:
        return Future<int>.value(1);
    }
    return super.noSuchMethod(call);
  }
}

void main() {
  test('逾期稿件排除已取消稿件，已完成只看实际完成日期', () {
    final old = choices;
    addTearDown(() => choices = old);
    choices = [
      for (final stage in ['计划中', '进行中', '已取消', '已完成'])
        {'category': 'stage', 'name': stage, 'kind': stage},
    ];
    final today = DateTime(2027, 1, 3);
    final filter = OrderFilter()..groups['kind'] = {'逾期稿件'};
    bool matches(RowData row) => filter.accepts(row, now: today);
    for (final stage in ['进行中', '计划中']) {
      expect(matches({'stage': stage, 'due': '2027-01-02'}), isTrue);
      expect(matches({'stage': stage, 'due': '2027-01-03'}), isFalse);
      expect(matches({'stage': stage, 'due': ''}), isFalse);
    }
    for (final stage in ['已完成', '已取消']) {
      for (final day in ['', '2027-01-01', '2027-01-02', '2027-01-03']) {
        final row = <String, Object?>{
          'stage': stage,
          'due': '2027-01-02',
          'completedOn': day,
          'milestones': <RowData>[
            {'stage': stage, 'day': '2027-01-03'},
          ],
        };
        expect(matches(row), stage == '已完成' && day == '2027-01-03');
      }
    }
    filter.groups['kind']!.add('计划中');
    expect(matches({'stage': '计划中', 'due': ''}), isTrue);
    expect(matches({'stage': '进行中', 'due': '2027-01-02'}), isTrue);
    expect(matches({'stage': '进行中', 'due': ''}), isFalse);
  });

  Future<void> openWithSync(
    WidgetTester tester,
    _SyncDb db,
    Widget page,
  ) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    FlutterSecureStorage.setMockInitialValues({'hoshie.autoCheckUpdates': '0'});
    await tester.pumpWidget(
      MaterialApp(home: Home(db, Directory('.'), 0, () {}, (_) {})),
    );
    await tester.pumpAndSettle();
    cloudRunner.timer?.cancel();
    addTearDown(() {
      cloudRunner.config = null;
      cloudRunner.paused = false;
      cloudRunner.status = '';
      cloudRunner.clearNotices();
    });
    Navigator.of(cloudRunner.activeSurface!)
        .push<void>(MaterialPageRoute(builder: (_) => page));
    await tester.pumpAndSettle();
    cloudRunner.config = {
      'pair': 'test',
      'minutes': '0',
      'folder': 'hoshie-app-data',
    };
    expect(cloudRunner.uploadSurface, isNotNull);
    expect(cloudRunner.activeSurface, isNull);
  }

  testWidgets('仅角色详情展示统计和关联约稿，删除关联约稿后刷新并同步', (tester) async {
    final db = _SyncDb();
    final page = CharacterPage.overview(db, Directory('.'), db.character);
    db.linked = true;
    await tester.binding.setSurfaceSize(const Size(480, 1500));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await openWithSync(tester, db, page);
    expect(find.text('全部约稿'), findsOneWidget);
    expect(find.text('关联约稿'), findsOneWidget);
    await tester.tap(find.byTooltip('编辑角色'));
    await tester.pumpAndSettle();
    expect(find.text('全部约稿'), findsNothing);
    expect(find.text('关联约稿'), findsNothing);
    expect(find.text('关联测试'), findsNothing);
    expect(find.text('角色主题色'), findsOneWidget);
    expect(find.text('删除角色'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).first, 'Yuki draft');
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('不保存离开'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AppBar, 'Yuki'), findsOneWidget);
    expect(db.syncChecks, 0);
    expect(find.text('Mika · Skeb · 草稿'), findsOneWidget);
    await tester.tap(find.text('关联测试'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除约稿'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, '删除'));
    await tester.pumpAndSettle();
    expect(find.byType(CharacterPage), findsOneWidget);
    expect(find.widgetWithText(AppBar, 'Yuki'), findsOneWidget);
    expect(find.text('关联约稿'), findsNothing);
    expect(find.text('关联测试'), findsNothing);
    expect(db.syncChecks, 1);
    await tester.pumpWidget(const SizedBox());
  });

  for (final action in ['编辑画师', '添加事件']) {
    testWidgets('$action 保存后直接在画师档案发起同步，取消不触发', (tester) async {
      final db = _SyncDb();
      await openWithSync(
        tester,
        db,
        ArtistOverview(db, Directory('.'), db.artist),
      );
      Future<void> edit() async {
        final button = find.byTooltip(action);
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pumpAndSettle();
        expect(cloudRunner.uploadSurface, isNull);
      }

      await edit();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(db.syncChecks, 0);
      await edit();
      await tester.enterText(find.byType(TextFormField).first, 'New name');
      await tester.tap(find.widgetWithText(TextButton, '保存'));
      await tester.pumpAndSettle();
      expect(find.byType(ArtistOverview), findsOneWidget);
      expect(db.syncChecks, 1);
      await tester.pumpWidget(const SizedBox());
    });
  }
  Future<void> openEditor(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(home: ArtistsPage(_MemoryArtists(), Directory('.'))),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
  }

  testWidgets('返回时可继续编辑，确认放弃后离开', (tester) async {
    await openEditor(tester);
    await tester.enterText(find.byType(TextFormField).first, 'Mika');
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    await tester.tap(find.text('继续编辑'));
    await tester.pumpAndSettle();
    expect(find.text('Mika'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('不保存离开'));
    await tester.pumpAndSettle();
    expect(find.byType(ArtistEditor), findsNothing);
    expect(find.byType(ArtistsPage), findsOneWidget);
  });
  testWidgets('恢复原值后返回不弹窗', (tester) async {
    await openEditor(tester);
    final field = find.byType(TextFormField).first;
    await tester.enterText(field, 'Mika');
    await tester.pumpAndSettle();
    await tester.enterText(field, '');
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.byType(ArtistEditor), findsNothing);
  });
  testWidgets('编辑角色不展示约稿统计和关联列表', (tester) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(
      MaterialApp(
        home: CharacterPage(_MemoryArtists(), Directory('.'), {
          'id': 42,
          'name': 'Yuki',
          'avatar': '',
          'tint': 0xff123456,
        }),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('关联约稿'), findsNothing);
    expect(find.text('全部约稿'), findsNothing);
    expect(find.text('删除角色'), findsOneWidget);
    expect(cloudRunner.uploadSurface, isNotNull);
    expect(cloudRunner.activeSurface, isNull);
    expect(tester.takeException(), isNull);
  });
  test('Older contacts are empty and links survive', () {
    final data = <String, dynamic>{
      'artists': <RowData>[
        {'name': 'A', 'url': 'https://example.org'},
      ],
    };
    upgradeContactBackup(data);
    upgradeArtistDetailsBackup(data);
    expect(data['artists'][0]['alias'], '');
    expect(data['artists'][0]['note'], '');
    expect(data['artists'][0]['contact'], '');
    expect(data['artists'][0]['url'], 'https://example.org');
  });
  test('Artist totals keep currencies separate', () {
    final list = artistSummaries([
      {
        'id': 1,
        'name': 'A',
        'url': '',
        'base': 'CNY',
        'ordersCount': 2,
        'spent': 12345,
      },
      {
        'id': 1,
        'name': 'A',
        'url': '',
        'base': 'USD',
        'ordersCount': 1,
        'spent': 500,
      },
      {
        'id': 2,
        'name': 'B',
        'url': '',
        'base': null,
        'ordersCount': 0,
        'spent': 0,
      },
    ]);
    expect(list.length, 2);
    expect(list[0]['count'], 3);
    expect(list[0]['spent'], 'CNY 123.45  ·  USD 5.00');
    expect(list[1]['spent'], 'CNY 0.00');
  });
  testWidgets('Saving preserves the filter and refreshes the artist list', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(home: ArtistsPage(_MemoryArtists(), Directory('.'))),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Artist 1');
    await tester.pumpAndSettle();
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'Zeta');
    await tester.enterText(find.byType(TextFormField).at(2), '  Starlight  ');
    await tester.enterText(find.byType(TextFormField).at(3), 'zeta@example.org');
    await tester.enterText(find.byType(TextFormField).last, '  偏好邮件\n周末回复  ');
    await tester.tap(find.widgetWithText(TextButton, '保存'));
    await tester.pumpAndSettle();
    expect(find.text('Artist 1'), findsWidgets);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'Artist 1',
    );
    expect(find.text('Zeta'), findsNothing);
    await tester.enterText(find.byType(TextField), 'starlight');
    await tester.pumpAndSettle();
    final saved = find.byKey(const ValueKey<int>(16));
    expect(
      find.descendant(of: saved, matching: find.text('Zeta')),
      findsOneWidget,
    );
    await tester.tap(saved);
    await tester.pumpAndSettle();
    expect(find.byType(ArtistOverview), findsOneWidget);
    expect(
      tester
          .widgetList<SelectableText>(find.byType(SelectableText))
          .map((t) => t.data),
      ['Starlight', 'zeta@example.org', '偏好邮件\n周末回复'],
    );
    expect(find.text('暂无关联稿件'), findsNothing);
    expect(find.text('关联稿件'), findsNothing);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'Artist overview shows only linked orders and the matching spend',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(home: ArtistsPage(_MemoryArtists(), Directory('.'))),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<int>(1)));
      await tester.pumpAndSettle();
      expect(
        tester.widget<OrderCounts>(find.byType(OrderCounts)).rows.length,
        1,
      );
      expect(
        tester
            .widget<PaymentSummary>(find.byType(PaymentSummary))
            .rows
            .single['artist'],
        'Artist 0',
      );
      expect(find.text('CNY 45.00'), findsOneWidget);
      expect(find.text('关联稿件'), findsOneWidget);
      expect(find.text('Study'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
