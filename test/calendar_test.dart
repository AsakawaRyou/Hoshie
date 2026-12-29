import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hoshie/main.dart'
    show
        MonthPage,
        calendarEvents,
        changeMonth,
        OrderCalendar,
        OrderEvent,
        homeWidgetData,
        widgetPaidTotals;
import 'package:hoshie/store.dart';

void main() {
  setUp(() {
    choices = [
      {'category': 'stage', 'name': '排队', 'kind': '进行中', 'id': 2},
      {'category': 'stage', 'name': '完成', 'kind': '已完成', 'id': 7},
      {'category': 'stage', 'name': '取消', 'kind': '已取消', 'id': 8},
    ];
  });
  test('近期稿件保留逾期交稿，排除过期排单、已完成和取消的稿件', () {
    RowData order(int id, String stage, String due) => {
      'id': id, 'stage': stage, 'title': '稿件$id', 'due': due, 'dueAlert': 'off',
      'price': 300, 'paid': stage == '完成' ? 300 : 100, 'currency': 'CNY',
    };
    final rows = [
      order(1, '排队', '2028-03-01')..['artist'] = '  小明  ',
      order(2, '排队', '2028-02-28')..['scheduled'] = '2028-02-27',
      order(3, '完成', '2028-02-26'),
      order(4, '取消', '2028-02-26'),
      order(5, '排队', '2028-02-29')..['artist'] = '  ',
    ];
    final events = calendarEvents(rows);
    events['2028-02-29']!.add(OrderEvent({}, true, '2028-02-29', artistEvent: true));
    final data = homeWidgetData(events, rows, DateTime(2028, 2, 29, 18));
    final agenda = data['agenda'] as List;
    expect(agenda.map((row) => row['title']), ['稿件2', '稿件5', '稿件1']);
    expect(agenda.map((row) => row['artist']), [null, null, '小明']);
    expect(agenda.map((row) => row['orderId']), [2, 5, 1]);
    expect(agenda.first['date'], '2028-02-28');
    expect(agenda.first['start'], isFalse);
    expect(agenda[1]['date'], data['asOf']);
    rows[1]['stage'] = '完成';
    final updated = homeWidgetData(calendarEvents(rows), rows, DateTime(2028, 3));
    expect((updated['agenda'] as List).map((row) => row['orderId']), [5, 1]);
    expect(data['active'], 3);
    expect(data['unpaid'], 3);
    expect((data['paidByMonth'] as Map)['2028-02'], [amount(unit, 0)]);
    expect(data.containsKey('completed'), isFalse);
  });
  test('拉高近期稿件时可展示超过五条逾期或同日安排，缓存最多六十四条', () {
    final rows = <RowData>[
      for (int id = 1; id <= 70; id++)
        {
          'id': id,
          'title': '稿件$id',
          'stage': '排队',
          'due': id <= 7 ? '2028-02-28' : '2028-02-29',
          'price': 0,
          'paid': 0,
        },
    ];
    final data = homeWidgetData(calendarEvents(rows), rows, DateTime(2028, 2, 29));
    final agenda = data['agenda'] as List;
    expect(agenda, hasLength(64));
    expect(agenda.where((row) => row['date'] == '2028-02-28'), hasLength(7));
    expect(agenda.map((row) => row['orderId']), List.generate(64, (i) => i + 1));
  });

  test('稿件统计按近十二个自然月逐币种计算净实付，跨月移除最早月份', () {
    final rows = <RowData>[
      {
        'base': 'CNY',
        'currency': 'JPY',
        'payments': <RowData>[
          {'paidOn': '', 'actual': 999},
          {'paidOn': '2027-02-28', 'actual': 888},
          {'paidOn': '2027-03-01', 'actual': 1000},
          {'paidOn': '2028-02-29', 'actual': 2000},
          {'paidOn': '2028-03-01', 'actual': 500},
        ],
        'refunds': <RowData>[
          {'paidOn': '2028-01-01', 'actual': 300},
        ],
      },
      {
        'base': 'USD',
        'refunds': <RowData>[
          {'paidOn': '2027-12-31', 'actual': 125},
        ],
      },
    ];
    final paid = widgetPaidTotals(rows, DateTime(2028, 2, 29));
    expect(paid['2028-02'], unorderedEquals(['CNY 27.00', 'USD -1.25']));
    expect(paid['2028-03'], unorderedEquals(['CNY 22.00', 'USD -1.25']));
    expect(paid['2029-01'], ['CNY 25.00']);
  });
  test('排单与交稿可同日，改期、推进、取消和删除均会重算', () {
    final rows = <RowData>[
      {'stage': '排队', 'scheduled': '2028-02-29', 'due': '2028-02-29'},
      {'stage': '草稿', 'due': '2028-02-29'},
      {'stage': '完成', 'due': '2028-02-29'},
      {'stage': '取消', 'due': '2028-02-29'},
      {'stage': '草稿', 'due': '2027-02-29'},
      {'stage': '草稿', 'due': ''},
    ];
    final result = calendarEvents(rows);
    expect(result.keys, ['2028-02-29']);
    expect(result.values.single.map((e) => e.start), [true, false, false]);
    rows.first['stage'] = '草稿';
    rows.first['due'] = '2028-03-01';
    rows[1]['stage'] = '取消';
    expect(calendarEvents(rows).keys, ['2028-03-01']);
    rows.removeAt(0);
    expect(calendarEvents(rows), isEmpty);
    expect(changeMonth(DateTime(2028, 1, 31), 1), DateTime(2028, 2, 29));
    expect(changeMonth(DateTime(2027, 1, 1), -1), DateTime(2026, 12, 1));
  });
  testWidgets('年月选择保留日号并处理闰年月底', (tester) async {
    DateTime? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await Navigator.push<DateTime>(
                  context,
                  MaterialPageRoute<DateTime>(
                    builder: (_) => MonthPage(DateTime(2027, 1, 31)),
                  ),
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.chevron_right));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('pick-month-2')));
    await tester.pumpAndSettle();
    expect(result, DateTime(2028, 2, 29));
    expect(tester.takeException(), isNull);
  });
  testWidgets('选择日期打开对应约稿', (tester) async {
    final row = <String, Object?>{
      'id': 42,
      'stage': '草稿',
      'title': 'Test order',
      'due': '2028-02-29',
    };
    var selected = DateTime(2028, 2, 1);
    RowData? opened;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [
              StatefulBuilder(
                builder: (context, update) => OrderCalendar(
                  selected,
                  calendarEvents([row]),
                  (day) => update(() => selected = day),
                  (item) => opened = item,
                  () {},
                ),
              ),
            ],
          ),
        ),
      ),
    );
    final day = find.byKey(const ValueKey('calendar-day-2028-02-29'));
    expect(find.text('Test order'), findsNothing);
    await tester.ensureVisible(day);
    await tester.pumpAndSettle();
    await tester.tap(day);
    await tester.pumpAndSettle();
    expect(selected, DateTime(2028, 2, 29));
    expect(tester.takeException(), isNull);
    expect(find.text('Test order'), findsOneWidget);
    final event = find.byKey(const ValueKey('calendar-event-42-false'));
    await tester.ensureVisible(event);
    await tester.pumpAndSettle();
    await tester.tap(event);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(opened, same(row));
  });
}
