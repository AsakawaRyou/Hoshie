import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hoshie/main.dart'
    show
        Catalog,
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

void main() {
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
        MaterialPageRoute(builder: (_) => Catalog(_PreferencesDb(), group)),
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
