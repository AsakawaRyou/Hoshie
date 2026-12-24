import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hoshie/main.dart'
    show
        OrderEvent,
        OrderAlarmField,
        homeArtistLine,
        orderAlarmDate,
        orderAlarmMinutes,
        validOrderAlarm,
        setOrderClock,
        adjustOrderAlarm;

void main() {
  const day = '2027-02-03';
  test(
    'Scheduled and due reminders can use different clocks on the same date',
    () {
      final row = <String, Object?>{
        'scheduledAlert': setOrderClock(day, 0),
        'dueAlert': setOrderClock(day, 1439),
      };
      final start = OrderEvent(row, true, day);
      final due = OrderEvent(row, false, day);
      expect(start.alert, day);
      expect(start.customMinutes, 0);
      expect(due.alert, day);
      expect(due.customMinutes, 1439);
      row['scheduledAlert'] = day;
      expect(start.customMinutes, isNull);
      expect(due.customMinutes, 1439);
      expect(
        OrderEvent(
          {'alert': day, 'alertMinutes': 625},
          false,
          day,
          artistEvent: true,
        ).customMinutes,
        625,
      );
    },
  );
  test('Old backups and invalid clock strings', () {
    for (final v in ['', 'off', day, '2028-02-29T08:45']) {
      expect(validOrderAlarm(v), isTrue);
    }
    for (final v in [
      null,
      42,
      '2027-02-29T08:00',
      '2027-02-03T24:00',
      '2027-02-03T00:60',
      '2027-02-03T1:03',
    ]) {
      expect(validOrderAlarm(v), isFalse);
    }
    for (var m = 0; m < 1440; m++) {
      final encoded = setOrderClock(day, m);
      expect(orderAlarmDate(encoded), day);
      expect(orderAlarmMinutes(encoded), m);
    }
  });
  test('Moving a deadline clears only invalid fixed reminders', () {
    final stamp = setOrderClock(day, 645);
    expect(adjustOrderAlarm(stamp, day), stamp);
    expect(adjustOrderAlarm(stamp, '2027-02-02'), '');
    expect(adjustOrderAlarm(stamp, ''), '');
    expect(setOrderClock('off', 645), 'off');
    expect(setOrderClock('', 645), '');
    expect(setOrderClock(day, null), day);
  });
  test('Home shows the platform after the artist and omits missing labels', () {
    expect(homeArtistLine({'artist': 'A', 'platform': 'Skeb'}), 'A · Skeb');
    expect(homeArtistLine({'artist': 'A', 'platform': ''}), 'A');
    expect(homeArtistLine({'platform': 'Custom'}), 'Custom');
    expect(homeArtistLine({}), '');
  });
  testWidgets('Fixed dates expose a resettable time picker', (tester) async {
    var value = '2027-02-03T08:45';
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, refresh) => OrderAlarmField(
              day: day,
              value: value,
              title: 'Due',
              change: (v) => refresh(() => value = v),
            ),
          ),
        ),
      ),
    );
    expect(find.text('08:45'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('order-alarm-reset')));
    await tester.pumpAndSettle();
    expect(value, day);
    expect(find.byKey(const ValueKey('order-alarm-reset')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('order-alarm-clock')));
    await tester.pumpAndSettle();
    expect(find.byType(TimePickerDialog), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(orderAlarmMinutes(value), 540);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: OrderAlarmField(
            day: day,
            value: 'off',
            title: 'Due',
            change: (_) {},
          ),
        ),
      ),
    );
    expect(find.byKey(const ValueKey('order-alarm-clock')), findsNothing);
  });
}
