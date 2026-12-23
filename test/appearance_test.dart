import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hoshie/appearance.dart';

void main() {
  for (final width in [288.0, 328.0, 380.0]) {
    for (final scale in [1.0, 1.5, 2.0]) {
      testWidgets('外观选项 width=$width scale=$scale', (tester) async {
        int mode = 0;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Center(
                child: MediaQuery(
                  data: MediaQueryData(textScaler: TextScaler.linear(scale)),
                  child: SizedBox(
                    width: width,
                    child: StatefulBuilder(
                      builder: (context, update) => AppearancePicker(
                        mode: mode,
                        onChange: (n) => update(() => mode = n),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        for (final i in [2, 1, 0]) {
          final label = find.text(AppearancePicker.labels[i]);
          await tester.tap(label);
          await tester.pumpAndSettle();
          expect(mode, i);
          expect(tester.widget<Text>(find.text('跟随系统')).maxLines, 1);
          expect(tester.takeException(), isNull);
        }
      });
    }
  }
}
