import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hoshie/main.dart'
    show SpendingTrend, HomeSectionHeading, homeSectionClosed, orderCounts;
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
