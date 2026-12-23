import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hoshie/main.dart' show CloudIndexProgress;

void main() {
  testWidgets('Index progress keeps the page and clears after transfer', (
    tester,
  ) async {
    var taps = 0;
    Widget view(String phase) => MaterialApp(
      home: Scaffold(
        body: CloudIndexProgress(
          phase: phase,
          child: TextButton(onPressed: () => taps++, child: const Text('page')),
        ),
      ),
    );
    for (final phase in ['indexCreating', 'indexRebuilding']) {
      await tester.pumpWidget(view(phase));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await tester.tapAt(const Offset(30, 30));
      expect(taps, 0);
    }
    await tester.pumpWidget(view(''));
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await tester.tap(find.text('page'));
    expect(taps, 1);
  });
}
