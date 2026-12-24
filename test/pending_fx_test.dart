import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hoshie/main.dart'
    show
        ExchangeSetup,
        HomePendingSummary,
        ExchangeService,
        exchange,
        homePendingFx;
import 'package:hoshie/store.dart';

void main() {
  const sample =
      '[{"date":"2026-12-22","base":"CNY","quote":"JPY","rate":20},'
      '{"date":"2026-12-23","base":"CNY","quote":"CAD","rate":0.2}]';
  final rows = <RowData>[
    {'currency': 'CNY', 'price': 3000, 'paid': 1000},
    {'currency': 'JPY', 'price': 120000, 'paid': 20000},
    {'currency': 'CAD', 'price': 100, 'paid': 0},
    {'currency': 'ZZZ', 'price': 500, 'paid': 0},
  ];
  var calls = 0;
  final old = exchange;
  final oldBase = unit;
  final enabled = autoExchange;
  final previousHomeFx = homePendingFx;
  final interval = exchangeHours;
  setUp(() {
    calls = 0;
    unit = 'CNY';
    homePendingFx = true;
    autoExchange = true;
    exchangeHours = 6;
    exchange = ExchangeService(
      null,
      fetch: (base) async {
        calls++;
        return sample;
      },
    );
  });
  tearDown(() {
    exchange = old;
    unit = oldBase;
    autoExchange = enabled;
    homePendingFx = previousHomeFx;
    exchangeHours = interval;
  });
  Widget home(List<RowData> data) => MaterialApp(
    home: Scaffold(body: HomePendingSummary(data, true, data, true, () {})),
  );
  testWidgets(
    'Only outstanding balances convert, unknown currency stays visible',
    (tester) async {
      final before = rows.map((r) => Map<String, Object?>.of(r)).toList();
      await tester.pumpWidget(home(rows));
      await tester.pumpAndSettle();
      expect(find.text('CNY 75.00'), findsOneWidget);
      expect(find.text('ZZZ 5.00'), findsOneWidget);
      expect(find.text('JPY 1000.00'), findsNothing);
      expect(rows, before);
      autoExchange = false;
      await tester.pumpWidget(home(rows));
      await tester.pumpAndSettle();
      expect(find.text('JPY 1000.00'), findsOneWidget);
      expect(find.text('CNY 20.00'), findsOneWidget);
      expect(calls, 1);
    },
  );
  testWidgets(
    'No network for domestic orders, disabled conversion or manual refresh',
    (tester) async {
      await tester.pumpWidget(home([rows.first]));
      await tester.pumpAndSettle();
      autoExchange = false;
      await tester.pumpWidget(home(rows));
      await tester.pumpAndSettle();
      autoExchange = true;
      exchangeHours = 0;
      await tester.pumpWidget(home(rows));
      await tester.pumpAndSettle();
      expect(calls, 0);
      expect(find.text('JPY 1000.00'), findsOneWidget);
      await exchange.load('CNY', force: true);
      await tester.pumpWidget(home([...rows]));
      await tester.pumpAndSettle();
      expect(find.text('CNY 75.00'), findsOneWidget);
      expect(calls, 1);
    },
  );
  testWidgets(
    'Home switch controls the total without changing payment settings',
    (tester) async {
      homePendingFx = false;
      await tester.pumpWidget(home(rows));
      await tester.pumpAndSettle();
      expect(calls, 0);
      expect(autoExchange, isTrue);
      expect(find.text('CNY 20.00'), findsOneWidget);
      expect(find.text('JPY 1000.00'), findsOneWidget);
      homePendingFx = true;
      await tester.pumpWidget(home(rows));
      await tester.pumpAndSettle();
      expect(find.text('CNY 75.00'), findsOneWidget);
      expect(find.textContaining('≈'), findsNothing);
      expect(calls, 1);
    },
  );
  testWidgets('Offline with no quotes keeps original balances', (tester) async {
    exchange = ExchangeService(
      null,
      fetch: (_) async => throw const FormatException(),
    );
    await tester.pumpWidget(home(rows));
    await tester.pumpAndSettle();
    expect(find.text('CNY 20.00'), findsOneWidget);
    expect(find.text('CAD 1.00'), findsOneWidget);
    expect(find.text('JPY 1000.00'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Do not show raw currencies before a delayed quote or on tab return',
    (tester) async {
      final reply = Completer<String>();
      exchange = ExchangeService(
        null,
        fetch: (_) {
          calls++;
          return reply.future;
        },
      );
      Widget tab(bool visible) => MaterialApp(
        home: Scaffold(
          body: HomePendingSummary(rows, visible, rows, true, () {}),
        ),
      );
      await tester.pumpWidget(tab(true));
      await tester.pump();
      expect(find.byKey(const ValueKey('pending-fx-loading')), findsOneWidget);
      expect(find.text('JPY 1000.00'), findsNothing);
      expect(find.text('CNY 20.00'), findsNothing);
      reply.complete(sample);
      await tester.pumpAndSettle();
      expect(find.text('CNY 75.00'), findsOneWidget);
      await tester.pumpWidget(tab(false));
      await tester.pumpWidget(tab(true));
      expect(find.text('CNY 75.00'), findsOneWidget);
      expect(find.text('JPY 1000.00'), findsNothing);
      expect(calls, 1);
    },
  );
  testWidgets('Raw totals appear only after failure without cache', (
    tester,
  ) async {
    final reply = Completer<String>();
    exchange = ExchangeService(null, fetch: (_) => reply.future);
    await tester.pumpWidget(home(rows));
    await tester.pump();
    expect(find.text('JPY 1000.00'), findsNothing);
    reply.complete('[]');
    await tester.pumpAndSettle();
    expect(find.text('JPY 1000.00'), findsOneWidget);
    expect(find.text('CNY 20.00'), findsOneWidget);
  });
  testWidgets('Disabling the preference ignores a late result', (tester) async {
    final reply = Completer<String>();
    exchange = ExchangeService(null, fetch: (_) => reply.future);
    await tester.pumpWidget(home(rows));
    await tester.pump();
    homePendingFx = false;
    await tester.pumpWidget(home(rows));
    expect(find.text('JPY 1000.00'), findsOneWidget);
    reply.complete(sample);
    await tester.pumpAndSettle();
    expect(find.text('JPY 1000.00'), findsOneWidget);
    expect(find.text('CNY 75.00'), findsNothing);
  });

  testWidgets('First setup shows the home switch only with exchange enabled', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: ExchangeSetup(initial: null, back: () {}, next: (v, h) {}),
      ),
    );
    final toggle = find.byKey(const ValueKey('setup-home-pending-fx'));
    expect(toggle, findsNothing);
    await tester.tap(find.byKey(const ValueKey('fx-enable-true')));
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(toggle).value, isTrue);
    await tester.ensureVisible(toggle);
    await tester.pumpAndSettle();
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
    expect(homePendingFx, isTrue);
    final disable = find.byKey(const ValueKey('fx-enable-false'));
    await tester.ensureVisible(disable);
    await tester.pumpAndSettle();
    await tester.tap(disable);
    await tester.pumpAndSettle();
    expect(toggle, findsNothing);
  });
}
