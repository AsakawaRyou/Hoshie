import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hoshie/cloud_limits.dart';
import 'package:hoshie/main.dart' show CloudIndexProgress, cloudRunner;

void main() {
  test('Both rolling request limits apply across bursts', () {
    final starts = <int>[];
    var now = 0;
    for (var i = 0; i < 1200; i++) {
      now += cloudWaitMs(starts, now);
      expect(cloudWaitMs(starts, now), 0);
      if (i >= 10) {
        expect(now - starts[i - 10], greaterThanOrEqualTo(1000));
      }
      if (i >= 90) {
        expect(now - starts[i - 90], greaterThanOrEqualTo(10000));
      }
      starts.add(now);
    }
    expect(starts[10], 1000);
    expect(starts[90], 10000);
  });
  test('Partial windows and exact boundaries', () {
    expect(cloudWaitMs(List.filled(10, 100), 1099), 1);
    expect(cloudWaitMs(List.filled(10, 100), 1100), 0);
    expect(cloudWaitMs(List.generate(90, (i) => i * 90), 9900), 100);
    expect(cloudWaitMs(List.filled(90, 200), 201), 9999);
  });
  testWidgets('Index progress reflects completed objects and final index', (
    tester,
  ) async {
    final progress = cloudRunner.indexProgress;
    addTearDown(() {
      progress.value = (0, 0);
    });
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: CloudIndexProgress(
            phase: 'indexRebuilding',
            child: SizedBox.expand(),
          ),
        ),
      ),
    );
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    progress.value = (2, 3);
    await tester.pump();
    expect(find.text('2 / 3 · 66%'), findsOneWidget);
    expect(
      tester
          .widget<CircularProgressIndicator>(
            find.byType(CircularProgressIndicator),
          )
          .value,
      closeTo(2 / 3, 0.001),
    );
    progress.value = (3, 3);
    await tester.pump();
    expect(find.text('3 / 3 · 100%'), findsOneWidget);
  });
}
