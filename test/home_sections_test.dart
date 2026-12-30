import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hoshie/main.dart'
    show
        SpendingTrend,
        StatsPage,
        HomeSectionHeading,
        homeSectionClosed,
        orderCounts;
import 'package:hoshie/strings.dart' show orderCount;

void main() {
  test('Only lists over four items respect a saved collapse', () {
    expect(homeSectionClosed(4, true), isFalse);
    expect(homeSectionClosed(5, false), isFalse);
    expect(homeSectionClosed(5, true), isTrue);
  });
  testWidgets('Home section toggles on title tap', (tester) async {
    bool closed = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, refresh) => HomeSectionHeading(
              title: 'Due',
              count: 5,
              closed: closed,
              onTap: () => refresh(() => closed = !closed),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Due'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.expand_more), findsOneWidget);
  });
  testWidgets('全部约稿的统计范围说明位于每月明细之外、分类统计之前', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: StatsPage([])));
    final note = find.text('以下各项统计全部约稿，不限于近十二个月。');
    await tester.scrollUntilVisible(note, 200);
    await tester.pumpAndSettle();
    expect(
      find.ancestor(of: note, matching: find.byType(ExpansionTile)),
      findsNothing,
    );
    final y = tester.getTopLeft(note).dy;
    expect(y, greaterThan(tester.getTopLeft(find.text('每月明细')).dy));
    expect(y, lessThan(tester.getTopLeft(find.text('按画师')).dy));
  });

  testWidgets('近十二个月合计跟随币种和稿件数切换，排除范围外的记录', (tester) async {
    final orders = <Map<String, Object?>>[
      {
        'base': 'CNY',
        'orderedOn': '2026-02-01',
        'payments': [
          {'paidOn': '2026-01-31', 'actual': 5000},
          {'paidOn': '2026-02-01', 'actual': 10000},
        ],
        'refunds': [
          {'paidOn': '2027-01-10', 'actual': 200},
        ],
      },
      {
        'base': 'USD',
        'orderedOn': '2027-01-02',
        'payments': [
          {'paidOn': '2027-01-03', 'actual': 350},
        ],
      },
      {'base': 'CNY', 'orderedOn': '2026-01-31'},
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(children: [SpendingTrend(orders, DateTime(2027, 1))]),
        ),
      ),
    );
    expect(find.text('近十二个月 · CNY 98.00'), findsOneWidget);
    expect(find.text('CNY -2.00'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.arrow_drop_down));
    await tester.pumpAndSettle();
    await tester.tap(find.text('USD'));
    await tester.pumpAndSettle();
    expect(find.text('近十二个月 · USD 3.50'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('trend-count')));
    await tester.pumpAndSettle();
    expect(find.text('近十二个月 · ${orderCount(2)}'), findsOneWidget);
    expect(find.text(orderCount(1)), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('trend-money')));
    await tester.pumpAndSettle();
    expect(find.text('近十二个月 · USD 3.50'), findsOneWidget);
  });

  testWidgets('Count by order date across currencies and year boundaries', (
    tester,
  ) async {
    final now = DateTime(2027, 1, 10);
    final orders = <Map<String, Object?>>[
      {'base': 'CNY', 'orderedOn': '2026-12-30'},
      {'base': 'JPY', 'orderedOn': '2027-01-01'},
      {'base': 'CNY', 'orderedOn': '2027-01-02'},
      {'base': 'JPY', 'orderedOn': ''},
    ];
    expect(orderCounts(orders, now), [4, 2, 2]);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: ListView(children: [SpendingTrend(orders, now)])),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('trend-count')));
    await tester.pumpAndSettle();
    expect(find.text(orderCount(2)), findsOneWidget);
    await tester.tap(find.byIcon(Icons.show_chart));
    await tester.pumpAndSettle();
    expect(find.text(orderCount(2)), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('trend-money')));
    await tester.pumpAndSettle();
    expect(find.text(orderCount(2)), findsNothing);
  });
}
