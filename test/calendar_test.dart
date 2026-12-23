import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hoshie/main.dart'
    show MonthPage, calendarEvents, changeMonth, OrderCalendar;
import 'package:hoshie/store.dart';

void main() {
  setUp(() {
    choices = [
      {'category': 'stage', 'name': '排队', 'kind': '进行中', 'id': 2},
      {'category': 'stage', 'name': '完成', 'kind': '已完成', 'id': 7},
      {'category': 'stage', 'name': '取消', 'kind': '已取消', 'id': 8},
    ];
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
