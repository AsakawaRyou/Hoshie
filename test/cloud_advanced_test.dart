import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hoshie/cloud_limits.dart';
import 'package:hoshie/main.dart' show CloudRateForm;

void main() {
  test('Fresh and existing installations start with limits enabled', () {
    final r = CloudRate.fromRow(null);
    expect([r.enabled, r.one, r.ten], [true, 10, 90]);
    final off = CloudRate.fromRow({
      'enabled': 0,
      'short_limit': 13,
      'long_limit': 150,
    });
    expect([off.enabled, off.one, off.ten], [false, 13, 150]);
    expect(cloudWaitMs(List.filled(300, 0), 1, rate: off), 0);
  });
  test('Both windows apply, including the maximum settings', () {
    for (final rate in [
      const CloudRate(one: 30, ten: 250),
      const CloudRate(one: 1, ten: 1),
      const CloudRate(one: 15, ten: 7),
    ]) {
      final times = <int>[];
      var now = 0;
      for (var i = 0; i < 600; i++) {
        now += cloudWaitMs(times, now, rate: rate);
        if (i >= rate.one) {
          expect(now - times[i - rate.one], greaterThanOrEqualTo(1000));
        }
        if (i >= rate.ten) {
          expect(now - times[i - rate.ten], greaterThanOrEqualTo(10000));
        }
        times.add(now);
      }
    }
  });
  test('Custom limits and out of range values', () {
    const rate = CloudRate(one: 30, ten: 250);
    expect(cloudWaitMs(List.filled(29, 0), 0, rate: rate), 0);
    expect(cloudWaitMs(List.filled(30, 0), 0, rate: rate), 1000);
    expect(cloudWaitMs(List.filled(250, 0), 9999, rate: rate), 1);
    for (final r in [
      const CloudRate(one: 0),
      const CloudRate(one: 31),
      const CloudRate(ten: 0),
      const CloudRate(ten: 251),
    ]) {
      expect(() => cloudWaitMs([], 0, rate: r), throwsArgumentError);
    }
  });
  testWidgets('Reject excessive values and allow saving the maxima', (
    tester,
  ) async {
    CloudRate? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push<void>(
                MaterialPageRoute<void>(
                  builder: (_) => CloudRateForm(
                    initial: const CloudRate(),
                    save: (r) async {
                      result = r;
                    },
                  ),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    final fields = find.byType(TextField);
    final save = find.descendant(
      of: find.byType(AppBar),
      matching: find.byType(TextButton),
    );
    expect(
      tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
      isTrue,
    );
    await tester.enterText(fields.first, '31');
    await tester.pump();
    expect(tester.widget<TextButton>(save).onPressed, isNull);
    await tester.enterText(fields.first, '30');
    await tester.enterText(fields.last, '251');
    await tester.pump();
    expect(tester.widget<TextButton>(save).onPressed, isNull);
    await tester.enterText(fields.last, '250');
    await tester.pump();
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect([result!.one, result!.ten], [30, 250]);
  });
}
