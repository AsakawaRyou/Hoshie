import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hoshie/main.dart' show HomePendingTile;

void main() {
  for (final narrow in [false, true]) {
    testWidgets('Pending row aligns and opens, narrow=$narrow', (tester) async {
      var taps = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MediaQuery(
              data: MediaQueryData(
                textScaler: TextScaler.linear(narrow ? 1.7 : 1.0),
              ),
              child: SizedBox(
                width: narrow ? 320 : 400,
                child: ListView(
                  children: [
                    const ListTile(
                      leading: SizedBox(width: 60, child: Text('12/24')),
                      title: Text('Reference'),
                    ),
                    HomePendingTile(
                      title: 'Sketch',
                      artist: 'Artist',
                      currency: 'JPY',
                      cents: narrow ? 12345678900 : 15000,
                      onTap: () {
                        taps++;
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      final dateLeft = tester.getTopLeft(find.text('12/24')).dx;
      expect(tester.getTopLeft(find.text('Sketch')).dx, dateLeft);
      expect(tester.getTopLeft(find.text('Artist')).dx, dateLeft);
      final value = find.text(narrow ? 'JPY 123456789.00' : 'JPY 150.00');
      expect(value, findsOneWidget);
      expect(find.text('JPY'), findsNothing);
      final edge = tester.getTopRight(find.byType(ListTile).last).dx;
      expect(tester.getTopRight(value).dx, closeTo(edge - 24, 9));
      expect(
        tester.widget<ListTile>(find.byType(ListTile).last).trailing,
        narrow ? isNull : isNotNull,
      );
      await tester.tap(find.byType(ListTile).last);
      await tester.pumpAndSettle();
      expect(taps, 1);
      expect(tester.takeException(), isNull);
    });
  }
}
