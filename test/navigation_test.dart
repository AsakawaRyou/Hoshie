import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hoshie/main.dart' show hoshieTheme, sectionBar;

void main() {
  for (final mode in Brightness.values) {
    testWidgets('Stable toolbar after scrolling and switching tabs $mode', (
      tester,
    ) async {
      final theme = hoshieTheme(mode);
      var page = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: StatefulBuilder(
            builder: (context, update) => Scaffold(
              appBar: sectionBar(page, 'Page $page'),
              body: IndexedStack(
                index: page,
                children: [
                  ListView(
                    primary: false,
                    itemExtent: 64,
                    children: [for (var i = 0; i < 24; i++) Text('Item $i')],
                  ),
                  const Center(child: Text('Other tab')),
                ],
              ),
              bottomNavigationBar: TextButton(
                onPressed: () => update(() => page = 1 - page),
                child: const Text('Switch'),
              ),
            ),
          ),
        ),
      );
      void checkBar() {
        final surface = find
            .descendant(
              of: find.byType(AppBar),
              matching: find.byType(Material),
            )
            .first;
        final bar = tester.widget<Material>(surface);
        expect(bar.color, theme.scaffoldBackgroundColor);
        expect(bar.elevation, 0);
      }

      checkBar();
      await tester.drag(find.byType(ListView), const Offset(0, -1600));
      await tester.pumpAndSettle();
      checkBar();
      final position = tester
          .state<ScrollableState>(find.byType(Scrollable))
          .position;
      final before = position.pixels;
      expect(before, greaterThan(0));
      for (final next in [1, 0]) {
        await tester.tap(find.text('Switch'));
        await tester.pumpAndSettle();
        expect(find.text('Page $next'), findsOneWidget);
        checkBar();
      }
      expect(
        tester.state<ScrollableState>(find.byType(Scrollable)).position.pixels,
        before,
      );
      expect(tester.takeException(), isNull);
    });
  }
}
