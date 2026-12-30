import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart' show Database;
import 'package:hoshie/main.dart'
    show Editor, upgradeFinanceBackup, upgradeCompletionBackup;
import 'package:hoshie/store.dart';

class _FakeDb extends Fake implements Database {
  @override
  dynamic noSuchMethod(Invocation c) {
    if (c.memberName == #insert &&
        c.positionalArguments.first == 'characters') {
      return Future<int>.value(22);
    }
    if (c.memberName == #query) {
      return Future<List<RowData>>.value(<RowData>[]);
    }
    return super.noSuchMethod(c);
  }
}

void main() {
  test('Year and month use individual payments, excluding undated records', () {
    final rows = <RowData>[
      {
        'base': 'CNY',
        'actual': 1000,
        'payments': <RowData>[
          {'paidOn': '2026-12-31', 'actual': 100},
          {'paidOn': '2027-01-01', 'actual': 200},
          {'paidOn': '2027-02-01', 'actual': 300},
          {'paidOn': '', 'actual': 400},
        ],
      },
    ];
    final today = DateTime(2027, 2, 3);
    expect(periodTotal(rows, today, monthly: true), 'CNY 3.00');
    expect(periodTotal(rows, today, monthly: false), 'CNY 5.00');
    expect(totals(rows), 'CNY 10.00');
  });
  test(
    'Legacy backups keep old currencies and leave the payment date unknown',
    () {
      final content = <String, dynamic>{
        'prefs': [
          {'unit': 'CAD'},
        ],
        'settings': <RowData>[],
        'orders': [
          {
            'id': 1,
            'currency': 'JPY',
            'base': 'CAD',
            'paid': 300,
            'actual': 102,
          },
        ],
      };
      upgradeFinanceBackup(content);
      expect(content['currencies'], [
        {'code': 'CAD', 'name': 'CAD'},
      ]);
      expect(content['payments'][0]['paidOn'], '');
      expect(
        builtinUnits.keys.join(' '),
        'CNY JPY USD EUR HKD TWD GBP KRW SGD AUD',
      );
    },
  );
  testWidgets('Selecting a stage clears the text field focus', (tester) async {
    choices = [
      {'category': 'stage', 'name': '草稿', 'kind': '进行中', 'id': 3},
      {'category': 'stage', 'name': '线稿', 'kind': '进行中', 'id': 4},
    ];
    await tester.pumpWidget(
      MaterialApp(home: Editor(_FakeDb(), Directory('.'), [], null)),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'Study');
    await tester.pumpAndSettle();
    final field = tester.widget<EditableText>(find.byType(EditableText).first);
    expect(field.focusNode.hasFocus, isTrue);
    final stage = find.text('草稿');
    await tester.ensureVisible(stage);
    await tester.pumpAndSettle();
    await tester.tap(stage);
    await tester.pumpAndSettle();
    await tester.tap(find.text('线稿').last);
    await tester.pumpAndSettle();
    expect(field.focusNode.hasFocus, isFalse);
    expect(find.text('线稿'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  test('旧备份不虚构完成日期', () {
    final content = <String, dynamic>{
      'orders': [
        <String, dynamic>{'stage': '已完成', 'due': '2026-12-31'},
      ],
    };
    upgradeCompletionBackup(content);
    expect(content['orders'].first['completedOn'], '');
    expect(content['orders'].first['due'], '2026-12-31');
  });
  testWidgets('选择已完成显示今天，切回草稿隐藏完成日期', (tester) async {
    choices = [
      {'category': 'stage', 'name': '草稿', 'kind': '进行中', 'id': 3},
      {'category': 'stage', 'name': '已完成', 'kind': '已完成', 'id': 7},
    ];
    await tester.pumpWidget(
      MaterialApp(home: Editor(_FakeDb(), Directory('.'), [], null)),
    );
    await tester.pumpAndSettle();
    final date = find.byKey(const ValueKey('completedOn'));
    expect(date, findsNothing);
    Future<void> change(String from, String to) async {
      await tester.ensureVisible(find.text(from));
      await tester.pumpAndSettle();
      await tester.tap(find.text(from));
      await tester.pumpAndSettle();
      await tester.tap(find.text(to).last);
      await tester.pumpAndSettle();
    }

    await change('草稿', '已完成');
    expect(
      find.descendant(of: date, matching: find.text(dateKey(DateTime.now()))),
      findsOneWidget,
    );
    await change('已完成', '草稿');
    expect(date, findsNothing);
  });
  testWidgets('快捷更新进度直接显示日期，不显示折叠标题', (tester) async {
    choices = [
      {'category': 'stage', 'name': '草稿', 'kind': '进行中', 'id': 3},
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: Editor(_FakeDb(), Directory('.'), [], null, section: 1),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('进度与日期'), findsNothing);
    expect(find.text('进度日期'), findsOneWidget);
    expect(find.text('更新进度'), findsOneWidget);
  });
  testWidgets('添加退款预填剩余可退的原币和折合金额', (tester) async {
    choices = [
      {'category': 'stage', 'name': '草稿', 'kind': '进行中', 'id': 3},
    ];
    final RowData item = {
      'id': 9,
      'title': 'A',
      'artist': 'B',
      'price': 100000,
      'currency': 'JPY',
      'base': 'CNY',
      'stage': '草稿',
      'license': '未设置',
      'platform': '',
      'due': '',
      'orderedOn': '',
      'scheduled': '',
      'paid': 100000,
      'actual': 1500,
      'payments': <RowData>[
        {'paid': 100000, 'actual': 2000, 'paidOn': '2026-01-01'},
      ],
      'refunds': <RowData>[
        {'paid': 25000, 'actual': 500, 'paidOn': '2026-01-02'},
      ],
    };
    await tester.pumpWidget(
      MaterialApp(
        home: Editor(_FakeDb(), Directory('.'), [], item, section: 2),
      ),
    );
    await tester.pumpAndSettle();
    final add = find.text('添加退款');
    await tester.ensureVisible(add);
    await tester.pumpAndSettle();
    await tester.tap(add);
    await tester.pumpAndSettle();
    final fields = tester
        .widgetList<TextField>(find.byType(TextField))
        .map((w) => w.controller?.text);
    expect(fields, containsAll(['750.00', '15.00']));
  });
  testWidgets('新建约稿默认全额付款，切换分次付款后金额仍为空', (tester) async {
    choices = [
      {'category': 'stage', 'name': '草稿', 'kind': '进行中', 'id': 3},
    ];
    await tester.pumpWidget(
      MaterialApp(home: Editor(_FakeDb(), Directory('.'), [], null)),
    );
    await tester.pumpAndSettle();
    final full = find.widgetWithText(ChoiceChip, '全额付款');
    final split = find.widgetWithText(ChoiceChip, '分次付款');
    expect(tester.widget<ChoiceChip>(full).selected, isTrue);
    await tester.ensureVisible(split);
    await tester.pumpAndSettle();
    await tester.tap(split);
    await tester.pumpAndSettle();
    expect(tester.widget<ChoiceChip>(split).selected, isTrue);
    final fields = tester
        .widgetList<TextField>(find.byType(TextField))
        .where((f) => f.keyboardType.index == TextInputType.number.index);
    expect(fields.length, 2);
    for (final f in fields) {
      expect(f.controller?.text ?? '', '');
      expect(f.decoration?.hintText, isNot('0.00'));
    }
    expect(find.text('0.00'), findsNothing);
  });
  testWidgets('从约稿中新建角色自动选中且保留原稿', (tester) async {
    choices = [
      {'category': 'stage', 'name': '草稿', 'kind': '进行中', 'id': 3},
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: Editor(_FakeDb(), Directory('.'), [
          {'id': 1, 'name': 'A'},
        ], null),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'Study');
    await tester.pumpAndSettle();
    await tester.tap(find.text('A'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('新建角色'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'Yuki');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, '保存'));
    await tester.pumpAndSettle();
    expect(find.text('Study'), findsOneWidget);
    for (final name in ['A', 'Yuki']) {
      expect(
        tester
            .widget<FilterChip>(find.widgetWithText(FilterChip, name))
            .selected,
        isTrue,
      );
    }
    expect(tester.takeException(), isNull);
  });
}
