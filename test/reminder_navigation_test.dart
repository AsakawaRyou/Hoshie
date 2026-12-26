import 'dart:io';

import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hoshie/main.dart'
    show Hoshie, Home, Details, OrderCalendar, documents, message;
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

void main() {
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
