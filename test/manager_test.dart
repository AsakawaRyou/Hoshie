import 'dart:io';

import 'package:flutter/foundation.dart' show debugDefaultTargetPlatformOverride;
import 'package:flutter/gestures.dart' show PointerDeviceKind, kSecondaryMouseButton;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hoshie/main.dart'
    show
        Catalog,
        Details,
        OptionEditor,
        CurrencyManager,
        OrderSettingsPage,
        ProfileHeader,
        cloudRunner,
        hoshieRepository,
        unitLabel;
import 'package:hoshie/store.dart';
import 'package:sqflite/sqflite.dart' show Database, Transaction;

class _PreferencesDb extends Fake implements Database, Transaction {
  String? saved;
  final ranks = <int, String>{};
  @override
  dynamic noSuchMethod(Invocation call) {
    final args = call.positionalArguments;
    if (call.memberName == #transaction) {
      return Function.apply(args.first as Function, [this]);
    }
    if (call.memberName == #delete && args.first == 'currency_order') {
      ranks.clear();
      return Future<int>.value(0);
    }
    if (call.memberName == #insert && args.first == 'currency_order') {
      final row = args[1] as RowData;
      ranks[row['rank'] as int] = row['code'] as String;
      return Future<int>.value(1);
    }
    if (call.memberName == #update &&
        call.positionalArguments.first == 'prefs') {
      saved = (call.positionalArguments[1] as Map)['unit'] as String;
      return Future<int>.value(1);
    }
    return super.noSuchMethod(call);
  }
}

class _CatalogDb extends _PreferencesDb {
  final deleted = <int>[];
  bool linked = true;
  String title = '稿件8';
  bool removed = false;
  bool tagBoth = false;

  @override
  dynamic noSuchMethod(Invocation call) {
    final table = call.positionalArguments.first;
    if (call.memberName == #delete && table == 'options') {
      deleted.add((call.namedArguments[#whereArgs] as List).single as int);
      return Future<int>.value(1);
    }
    if (call.memberName == #query || call.memberName == #rawQuery) {
      return Future<List<RowData>>.value([
        if (table == 'options') ...choices,
        if (table == 'orders' && linked)
          {'id': 7},
        if (table == 'order_tags' && linked)
          {'orderId': 8, 'tagId': 2},
        if (table == 'order_tags' && linked && tagBoth)
          {'orderId': 7, 'tagId': 2},
        if (table.toString().startsWith('SELECT * FROM orders'))
          for (final id in [7, if (!removed) 8])
            {
              'id': id, 'title': id == 8 ? title : '稿件7', 'artist': '小明',
              'platform': linked && id == 7 ? '平台甲' : '平台乙',
              'stage': '计划中', 'price': 100, 'paid': 0, 'actual': 0,
              'currency': 'CNY', 'base': 'CNY', 'scheduled': '', 'due': '',
              'orderedOn': '', 'license': '未设置', 'note': '', 'photo': '',
            },
      ]);
    }
    return super.noSuchMethod(call);
  }
}

void main() {
  for (final (other, remove) in [(true, false), (false, false), (false, true)]) {
    testWidgets('从稿件返回标签列表再返回原详情 other=$other remove=$remove', (tester) async {
      final previous = choices;
      addTearDown(() => choices = previous);
      choices = [
        {'id': 2, 'category': 'tag', 'name': '标签甲', 'tint': 0xff445566},
      ];
      final db = _CatalogDb()..tagBoth = other;
      final order = (await readOrders(db)).last;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.push<void>(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => Details(db, Directory('.'), [], order),
                  ),
                ),
                child: const Text('打开详情'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开详情'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('标签甲'));
      await tester.pumpAndSettle();
      final selected = other ? '稿件7' : '稿件8';
      await tester.tap(find.text(selected));
      await tester.pumpAndSettle();
      expect(find.byType(Details), findsOneWidget);
      expect(find.text(selected), findsOneWidget);
      db.removed = remove;
      if (!other) db.title = '修改后的稿件';
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, '标签甲'), findsOneWidget);
      expect(find.byType(Details), findsNothing);
      expect(find.text(remove ? '暂无关联稿件' : db.title), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text(remove ? '打开详情' : db.title), findsOneWidget);
      expect(find.byType(Details), remove ? findsNothing : findsOneWidget);
    });
  }

  for (final windows in [false, true]) {
    for (final group in ['platform', 'tag']) {
      testWidgets('$group 菜单查看关联、编辑及删除 Windows=$windows', (tester) async {
        final previous = choices;
        final db = _CatalogDb();
        final tag = group == 'tag';
        final label = tag ? '标签甲' : '平台甲';
        final id = tag ? 2 : 1;
        choices = [
          {'id': id, 'category': group, 'name': label, 'tint': 0xff445566, 'rank': 0},
        ];
        debugDefaultTargetPlatformOverride =
            windows ? TargetPlatform.windows : TargetPlatform.android;
        try {
          await tester.pumpWidget(
            MaterialApp(home: Catalog(db, Directory('.'), group)),
          );
          await tester.pumpAndSettle();
          Future<void> choose(String action) async {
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
            expect(find.text('查看关联'), findsOneWidget);
            expect(find.text('编辑'), findsOneWidget);
            expect(find.text('删除'), findsOneWidget);
            await tester.tap(find.text(action));
            await tester.pumpAndSettle();
          }

          await choose('查看关联');
          expect(find.widgetWithText(AppBar, label), findsOneWidget);
          expect(find.text(tag ? '稿件7' : '稿件8'), findsNothing);
          await tester.tap(find.text(tag ? '稿件8' : '稿件7'));
          await tester.pumpAndSettle();
          expect(find.byType(Details), findsOneWidget);
          if (tag) {
            await tester.tap(find.text(label));
            await tester.pumpAndSettle();
            expect(find.widgetWithText(AppBar, label), findsOneWidget);
            expect(find.text('稿件7'), findsNothing);
            await tester.pageBack();
            await tester.pumpAndSettle();
            expect(find.byType(Details), findsOneWidget);
          }
          db.linked = false;
          await tester.pageBack();
          await tester.pumpAndSettle();
          expect(find.text('暂无关联稿件'), findsOneWidget);
          await tester.pageBack();
          await tester.pumpAndSettle();
          db.linked = true;
          await choose('编辑');
          expect(find.byType(OptionEditor), findsOneWidget);
          await tester.pageBack();
          await tester.pumpAndSettle();
          expect(find.byIcon(Icons.drag_handle), findsOneWidget);
          await choose('删除');
          expect(db.deleted, isEmpty);
          await tester.tap(find.text('取消'));
          await tester.pumpAndSettle();
          expect(db.deleted, isEmpty);
          await choose('删除');
          await tester.tap(find.widgetWithText(TextButton, '删除'));
          await tester.pumpAndSettle();
          if (!tag) {
            expect(db.deleted, isEmpty);
            expect(find.text('请先修改使用该选项的约稿'), findsOneWidget);
            db.linked = false;
            await choose('删除');
            await tester.tap(find.widgetWithText(TextButton, '删除'));
            await tester.pumpAndSettle();
          }
          expect(db.deleted, [id]);
          expect(find.text(label), findsNothing);
        } finally {
          debugDefaultTargetPlatformOverride = null;
          choices = previous;
        }
      });
    }
  }

  testWidgets('主币种高亮置顶，不参与其他币种排序', (tester) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final db = _PreferencesDb();
    final original = Map.of(units);
    final previous = unit;
    final sorted = hasUnitOrder;
    addTearDown(() {
      units
        ..clear()
        ..addAll(original);
      unit = previous;
      hasUnitOrder = sorted;
    });
    units
      ..clear()
      ..addAll({'CNY': '人民币', 'USD': '美元', 'JPY': '日元'});
    unit = 'JPY';
    await tester.pumpWidget(MaterialApp(home: CurrencyManager(db)));
    expect(cloudRunner.uploadSurface, isNotNull);
    expect(cloudRunner.activeSurface, isNull);
    final main = find.byKey(const ValueKey('JPY'));
    expect(tester.widget<ListTile>(main).selected, isTrue);
    expect(
      find.descendant(of: main, matching: find.byIcon(Icons.drag_handle)),
      findsNothing,
    );
    expect(
      tester.getTopLeft(main).dy,
      lessThan(tester.getTopLeft(find.text('CNY')).dy),
    );
    expect(find.byIcon(Icons.drag_handle), findsNWidgets(2));
    tester
        .widget<ReorderableListView>(find.byType(ReorderableListView))
        .onReorderItem!(1, 0);
    expect(cloudRunner.uploadSurface, isNull);
    await tester.pumpAndSettle();
    expect(cloudRunner.uploadSurface, isNotNull);
    expect(db.ranks, {0: 'JPY', 1: 'USD', 2: 'CNY'});
    expect(units.keys, ['JPY', 'USD', 'CNY']);
    expect(
      tester.getTopLeft(main).dy,
      lessThan(tester.getTopLeft(find.text('USD')).dy),
    );
  });

  for (final group in ['platform', 'stage', 'tag']) {
    testWidgets('$group 管理页允许上传，编辑表单内暂停同步', (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpWidget(
        MaterialApp(home: OrderSettingsPage(_PreferencesDb(), Directory('.'))),
      );
      expect(cloudRunner.activeSurface, isNotNull);
      final nav = Navigator.of(cloudRunner.activeSurface!);
      nav.push<void>(
        MaterialPageRoute(
          builder: (_) => Catalog(_PreferencesDb(), Directory('.'), group),
        ),
      );
      await tester.pumpAndSettle();
      expect(cloudRunner.uploadSurface, isNotNull);
      expect(cloudRunner.activeSurface, isNull);
      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();
      expect(cloudRunner.uploadSurface, isNull);
      expect(cloudRunner.activeSurface, isNull);
    });
  }

  testWidgets(
    'Currency management locks the main currency and retains sorting',
    (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final db = _PreferencesDb();
      final before = unit;
      addTearDown(() {
        unit = before;
      });
      unit = 'CNY';
      await tester.pumpWidget(MaterialApp(home: CurrencyManager(db)));
      await tester.pumpAndSettle();
      expect(find.byType(FloatingActionButton), findsOneWidget);
      expect(find.byType(ReorderableListView), findsOneWidget);
      await tester.tap(find.text('JPY'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byIcon(Icons.lock_outline), findsNothing);
      expect(find.textContaining('主要币种已锁定'), findsNothing);
      for (final code in ['CNY', 'JPY']) {
        expect(tester.getTopLeft(find.text(code)).dx, 16);
        expect(tester.getTopLeft(find.text(unitLabel(code))).dx, 16);
      }
      expect(db.saved, isNull);
      expect(unit, 'CNY');
      expect(find.byType(CurrencyManager), findsOneWidget);
      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();
      expect(find.byType(TextFormField), findsNWidgets(2));
      expect(cloudRunner.uploadSurface, isNull);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(cloudRunner.uploadSurface, isNotNull);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Nickname starts by the top of the avatar', (tester) async {
    bool tapped = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 300,
              child: ProfileHeader(
                Directory('.'),
                'Eirlys',
                '',
                () => tapped = true,
              ),
            ),
          ),
        ),
      ),
    );
    final avatarRect = tester.getRect(find.byType(CircleAvatar));
    final labelRect = tester.getRect(
      find.byKey(const ValueKey('profile-name')),
    );
    expect(labelRect.left, closeTo(avatarRect.right + 14, 0.5));
    expect(labelRect.top, closeTo(avatarRect.top, 0.5));
    await tester.tap(find.text('Eirlys'));
    await tester.pumpAndSettle();
    expect(tapped, isTrue);
    expect(tester.takeException(), isNull);
  });
  test('Repository destination', () {
    expect(hoshieRepository, 'https://github.com/AsakawaRyou/Hoshie');
  });
}
