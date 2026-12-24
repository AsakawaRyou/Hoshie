import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hoshie/main.dart' show PendingSummary, FxTable;
import 'package:hoshie/store.dart';

void main() {
  const trigger = ValueKey('pending-fx-details');
  final rows = <RowData>[
    {'currency': 'CNY', 'price': 3000, 'paid': 1000},
    {'currency': 'JPY', 'price': 120000, 'paid': 20000},
    {'currency': 'ZZZ', 'price': 500, 'paid': 0},
  ];
  final table = FxTable.parse(
    'CNY',
    '[{"date":"2026-12-22","base":"CNY","quote":"JPY","rate":20}]',
    DateTime(2026),
  );
  final old = unit;
  setUp(() {
    unit = 'CNY';
  });
  tearDown(() {
    unit = old;
  });
  Widget view(List<RowData> orders, FxTable? rates) => MaterialApp(
    home: Scaffold(
      body: Center(
        child: SizedBox(
          width: 160,
          child: PendingSummary(orders, false, () {}, rates: rates),
        ),
      ),
    ),
  );
  testWidgets(
    'Converted pending amount shows its exact components and closes outside',
    (tester) async {
      await tester.pumpWidget(view(rows, table));
      expect(find.text('CNY 70.00'), findsOneWidget);
      expect(find.text('JPY 1000.00'), findsNothing);
      await tester.tap(find.byKey(trigger));
      await tester.pumpAndSettle();
      expect(find.text('CNY 20.00'), findsOneWidget);
      expect(find.text('JPY 1000.00'), findsOneWidget);
      expect(find.text('CNY 50.00'), findsOneWidget);
      expect(find.text('ZZZ 5.00'), findsNWidgets(2));
      await tester.tapAt(const Offset(4, 4));
      await tester.pumpAndSettle();
      expect(find.text('CNY 50.00'), findsNothing);
      expect(find.text('CNY 70.00'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('No details when conversion is unavailable or unnecessary', (
    tester,
  ) async {
    await tester.pumpWidget(view(rows, null));
    expect(find.byKey(trigger), findsNothing);
    await tester.pumpWidget(view([rows.first, rows.last], table));
    expect(find.byKey(trigger), findsNothing);
  });
}
