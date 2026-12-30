import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hoshie/main.dart'
    show Details, Journal, Palette, orderFilters, CurrencyPage;
import 'package:hoshie/store.dart';
import 'package:sqflite/sqflite.dart' show Database;

class _Db extends Fake implements Database {}

void main() {
  test('按自然日计算逾期，忽略无效日期和按期交稿', () {
    int days(String end) =>
        completionDelay({'due': '2024-02-28', 'completedOn': end});
    expect(days('2024-03-01'), 2);
    expect(days('2024-02-28'), 0);
    expect(days('2024-02-27'), 0);
    expect(days(''), 0);
    expect(days('2024-02-30'), 0);
    expect(orderFilters, ['全部', '进行中', '待付款', '已完成', '已逾期', '已取消', '计划中']);
  });

  testWidgets('详情标题右侧显示原币总额，完成日期显示逾期天数', (tester) async {
    final old = choices;
    addTearDown(() => choices = old);
    choices = [
      {'category': 'stage', 'name': '已完成', 'kind': '已完成', 'id': 7},
    ];
    await tester.binding.setSurfaceSize(const Size(360, 1150));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Details(_Db(), Directory('.'), [], {
          'id': 1,
          'title': '测试稿件',
          'artist': 'A',
          'stage': '已完成',
          'price': 10000,
          'paid': 0,
          'actual': 0,
          'currency': 'CNY',
          'base': 'CNY',
          'scheduled': '',
          'due': '2026-03-01',
          'completedOn': '2026-03-04',
          'orderedOn': '',
          'platform': '',
          'license': '未设置',
          'note': '',
        }),
      ),
    );
    expect(
      tester.getTopRight(find.text('CNY 100.00').first).dx,
      closeTo(340, 1),
    );
    expect(find.text('完成日期 · 逾期 3 天'), findsOneWidget);
    expect(find.text('总金额'), findsOneWidget);
  });

  testWidgets('时间线按日期倒序，左侧日期右侧进度，保留编辑入口', (tester) async {
    RowData? edited;
    final row = <String, Object?>{
      'day': '2026-12-05',
      'stage': '线稿',
      'note': '第一版',
    };
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Journal({
            'orderedOn': '2026-12-03',
            'milestones': <RowData>[row],
          }, (value) => edited = value),
        ),
      ),
    );
    expect(
      tester.getCenter(find.text('2026-12-05')).dx,
      lessThan(tester.getCenter(find.text('线稿')).dx),
    );
    expect(
      tester.getCenter(find.text('线稿')).dy,
      lessThan(tester.getCenter(find.text('下单')).dy),
    );
    await tester.tap(find.text('第一版'));
    expect(edited, same(row));
  });

  testWidgets('自定义取色盘取消不改变色值，确认同步色值', (tester) async {
    var value = 0xffff0000;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (_, update) =>
                Palette(value, (v) => update(() => value = v)),
          ),
        ),
      ),
    );
    for (final action in ['取消', '确认']) {
      await tester.tap(find.byTooltip('选择颜色'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('color-plane')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(action));
      await tester.pumpAndSettle();
      if (action == '取消') expect(value, 0xffff0000);
    }
    expect(value, isNot(0xffff0000));
    expect(
      find.text(value.toRadixString(16).substring(2).toUpperCase()),
      findsOneWidget,
    );
  });

  testWidgets('首次设置包含主币种锁定说明', (tester) async {
    await tester.pumpWidget(MaterialApp(home: CurrencyPage(_Db(), () {})));
    expect(find.textContaining('初始化完成后无法更改主要币种'), findsOneWidget);
  });
}
