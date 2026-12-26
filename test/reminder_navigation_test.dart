import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hoshie/main.dart' show Home, Details, OrderCalendar, documents;
import 'package:hoshie/store.dart';
import 'package:sqflite/sqflite.dart' show Database, Transaction;

class _Db extends Fake implements Database, Transaction {
  @override
  dynamic noSuchMethod(Invocation call) {
    final args = call.positionalArguments;
    if (call.memberName == #transaction) {
      return Function.apply(args.first as Function, [this]);
    }
    if (call.memberName == #rawQuery || call.memberName == #query) {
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
