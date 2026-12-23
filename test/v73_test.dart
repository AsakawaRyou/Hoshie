import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hoshie/main.dart'
    show
        ExchangeInput,
        ExchangeService,
        PaymentDraft,
        NoCachedRates,
        exchange,
        exchangeCents,
        invertRate,
        upgradeExchangeBackup,
        FxTable;
import 'package:hoshie/store.dart';

const sample =
    '[{"date":"2026-12-22","base":"CNY","quote":"JPY","rate":20},'
    '{"date":"2026-12-23","base":"CNY","quote":"CAD","rate":0.2}]';

void main() {
  test('按主币种汇率表反向折算，自定义币种与内置币种共用同一逻辑', () {
    final table = FxTable.parse('CNY', sample, DateTime(2026));
    expect(exchangeCents(1000000, table.rates['JPY']!.raw), 50000);
    expect(exchangeCents(100, table.rates['CAD']!.raw), 500);
    expect(table.rates['ZZZ'], isNull);
    expect(exchangeCents(1, 2), 1);
    expect(exchangeCents(6, 12), 1);
    expect(exchangeCents(1, 1000), isNull);
    expect(invertRate(1e-7), '10000000');
    expect(invertRate(0), isNull);
    expect(
      () => FxTable.parse('EUR', sample, DateTime(2026)),
      throwsFormatException,
    );
  });
  test('相同请求合并，六小时过期，离线回退，清理后无缓存', () async {
    int calls = 0;
    var now = DateTime(2026, 5, 1);
    final service = ExchangeService(
      null,
      clock: () => now,
      fetch: (base) async {
        calls++;
        if (calls > 1) {
          throw StateError('offline');
        }
        return sample;
      },
    );
    await Future.wait([service.load('CNY'), service.load('CNY')]);
    expect(calls, 1);
    now = now.add(const Duration(hours: 5, minutes: 59));
    expect((await service.load('CNY')).offline, isFalse);
    expect(calls, 1);
    now = now.add(const Duration(minutes: 1));
    expect((await service.load('CNY')).offline, isTrue);
    expect(calls, 2);
    await service.clear();
    await expectLater(service.load('CNY'), throwsStateError);
  });
  test('旧备份和原折合金额保持不变，退款按比例并可手动改写', () {
    final data = <String, dynamic>{
      'payments': [
        {'paid': 1000, 'actual': 52},
      ],
      'refunds': [],
    };
    upgradeExchangeBackup(data);
    final saved = PaymentDraft(data['payments'][0] as RowData);
    saved.sourceChanged(2200);
    expect(saved.actual, 52);
    expect(saved.locked, isTrue);
    final r = PaymentDraft.refund(1000, 53)..sourceChanged(500);
    expect(r.actual, 27);
    r.inputActual(26);
    r.sourceChanged(250);
    expect(r.actual, 26);
    expect(r.snapshot['manualAmount'], 1);
  });
  test('不自动刷新时不主动请求，手动刷新后沿用缓存', () async {
    int calls = 0;
    var now = DateTime(2026, 12, 23);
    final service = ExchangeService(
      null,
      clock: () => now,
      fetch: (_) async {
        calls++;
        return sample;
      },
    );
    exchangeHours = 0;
    await expectLater(service.load('CNY'), throwsA(isA<NoCachedRates>()));
    expect(calls, 0);
    final first = await service.load('CNY', force: true);
    now = now.add(const Duration(days: 90));
    expect(await service.load('CNY'), same(first));
    expect(calls, 1);
    await service.clear();
    await expectLater(service.load('CNY'), throwsA(isA<NoCachedRates>()));
    expect(calls, 1);
  });
  test('各刷新间隔在到期后的第一次换算时更新', () async {
    for (final h in exchangeIntervals.where((v) => v > 0)) {
      exchangeHours = h;
      int calls = 0;
      var now = DateTime(2026, 12, 23);
      final service = ExchangeService(
        null,
        clock: () => now,
        fetch: (_) async {
          calls++;
          return sample;
        },
      );
      await service.load('CNY');
      now = now.add(Duration(hours: h, milliseconds: -1));
      await service.load('CNY');
      expect(calls, 1);
      now = now.add(const Duration(milliseconds: 1));
      await service.load('CNY');
      expect(calls, 2);
    }
  });
  late ExchangeService original;
  setUp(() {
    original = exchange;
    autoExchange = true;
  });
  tearDown(() {
    exchange = original;
    autoExchange = true;
    exchangeHours = 6;
  });
  Widget field(PaymentDraft draft, int value, {String code = 'JPY'}) =>
      MaterialApp(
        home: Scaffold(body: ExchangeInput(draft, code, 'CNY', value, () {})),
      );
  testWidgets('手动金额优先于尚未返回的请求', (tester) async {
    final pending = Completer<String>();
    exchange = ExchangeService(null, fetch: (_) => pending.future);
    final draft = PaymentDraft();
    await tester.pumpWidget(field(draft, 100000));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.enterText(find.byType(TextField), '61.58');
    pending.complete(sample);
    await tester.pumpAndSettle();
    expect(draft.actual, 6158);
    await tester.pumpWidget(field(draft, 50000));
    await tester.pumpAndSettle();
    expect(draft.actual, 6158);
    expect(draft.manual, isTrue);
  });
  testWidgets('自动换算后保存并重开，不重新获取汇率', (tester) async {
    int calls = 0;
    exchange = ExchangeService(
      null,
      fetch: (_) async {
        calls++;
        return sample;
      },
    );
    final draft = PaymentDraft();
    await tester.pumpWidget(field(draft, 100000));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(draft.actual, 5000);
    expect(draft.rateDate, '2026-12-22');
    final saved = PaymentDraft({
      'paid': 100000,
      'actual': draft.actual,
      ...draft.snapshot,
    });
    await exchange.clear();
    await tester.pumpWidget(field(saved, 100000));
    await tester.pump(const Duration(milliseconds: 400));
    expect(calls, 1);
    expect(saved.actual, 5000);
    expect(find.textContaining('已锁定'), findsNothing);
  });
  testWidgets('不支持的币种允许手动输入，关闭自动换算不请求', (tester) async {
    int calls = 0;
    exchange = ExchangeService(
      null,
      fetch: (_) async {
        calls++;
        return sample;
      },
    );
    final draft = PaymentDraft();
    await tester.pumpWidget(field(draft, 100, code: 'ZZZ'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(draft.actual, 0);
    await tester.enterText(find.byType(TextField), '15');
    expect(draft.actual, 1500);
    autoExchange = false;
    await exchange.clear();
    await tester.pumpWidget(field(PaymentDraft(), 100));
    await tester.pump(const Duration(milliseconds: 400));
    expect(calls, 1);
  });
}
