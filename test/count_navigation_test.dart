import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hoshie/main.dart' show OrderCounts, OrderFilter, hoshieTheme;

void main() {
  for (final brightness in Brightness.values) {
    testWidgets(
      'Count shortcuts keep ink inside the inactive tab $brightness',
      (tester) async {
        var index = 1;
        OrderFilter? filter;
        await tester.pumpWidget(
          MaterialApp(
            theme: hoshieTheme(brightness),
            home: StatefulBuilder(
              builder: (context, update) => Scaffold(
                body: IndexedStack(
                  index: index,
                  children: [
                    TextButton(
                      onPressed: () => update(() => index = 1),
                      child: const Text('Back to profile'),
                    ),
                    ListView(
                      children: [
                        OrderCounts(
                          [],
                          DateTime(2028, 2, 12),
                          onSelect: (value) {
                            update(() {
                              filter = value;
                              index = 0;
                            });
                          },
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        const ranges = [
          ('', ''),
          ('2028-01-01', '2028-12-31'),
          ('2028-02-01', '2028-02-29'),
        ];
        for (var i = 0; i < ranges.length; i++) {
          final local = find.descendant(
            of: find.byType(OrderCounts),
            matching: find.byType(Material),
          );
          expect(local, findsOneWidget);
          final buttons = find.descendant(
            of: local,
            matching: find.byType(InkWell),
          );
          expect(buttons, findsNWidgets(3));
          await tester.tap(buttons.at(i));
          await tester.pump();
          expect(index, 0);
          expect(filter?.from, ranges[i].$1);
          expect(filter?.to, ranges[i].$2);
          await tester.pump(const Duration(milliseconds: 32));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Back to profile'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }
      },
    );
  }
}
