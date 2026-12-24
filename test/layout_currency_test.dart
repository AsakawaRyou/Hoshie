import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hoshie/main.dart' show ArtistContactInfo, hoshieTheme, message;
import 'package:hoshie/store.dart';
import 'package:sqflite/sqflite.dart' show Database;

class _UnitsDb extends Fake implements Database {
  final String source;
  _UnitsDb(this.source);
  @override
  dynamic noSuchMethod(Invocation c) {
    if (c.memberName == #query) {
      final table = c.positionalArguments.first;
      return Future<List<RowData>>.value([
        if (table == 'currency_order') {'code': 'MOP', 'rank': 0},
        if (table == source && source == 'currencies')
          {'code': 'MOP', 'name': 'Custom MOP'},
        if (table == source && source == 'prefs') {'unit': 'MOP'},
        if (table == source && source == 'orders') {'id': 1},
      ]);
    }
    return super.noSuchMethod(c);
  }
}

void main() {
  test(
    'Default units exclude MOP but existing MOP references survive',
    () async {
      final old = Map<String, String>.of(units);
      final sorted = hasUnitOrder;
      addTearDown(() {
        units
          ..clear()
          ..addAll(old);
        hasUnitOrder = sorted;
      });
      expect(builtinUnits.containsKey('MOP'), isFalse);
      await loadUnits(_UnitsDb('none'));
      expect(units.containsKey('MOP'), isFalse);
      for (final table in ['prefs', 'orders']) {
        await loadUnits(_UnitsDb(table));
        expect(units.keys.first, 'MOP');
      }
      await loadUnits(_UnitsDb('currencies'));
      expect(units['MOP'], 'Custom MOP');
    },
  );
  testWidgets('Bottom notification lifts the add button until dismissed', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: hoshieTheme(Brightness.light),
        home: Scaffold(
          bottomNavigationBar: const SizedBox(height: 80),
          floatingActionButton: FloatingActionButton(
            onPressed: () {},
            child: const Icon(Icons.add),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final fab = find.byType(FloatingActionButton);
    final before = tester.getRect(fab);
    message(tester.element(fab), 'Sync complete');
    await tester.pumpAndSettle();
    final during = tester.getRect(fab);
    expect(during.top, lessThan(before.top));
    expect(during.left, before.left);
    expect(
      during.bottom,
      lessThanOrEqualTo(tester.getTopLeft(find.byType(SnackBar)).dy),
    );
    ScaffoldMessenger.of(tester.element(fab)).hideCurrentSnackBar();
    await tester.pumpAndSettle();
    expect(find.text('Sync complete'), findsNothing);
    expect(tester.getRect(fab), before);
  });
  testWidgets('Show only supplied artist details', (tester) async {
    for (final link in ['', 'https://example.org']) {
      for (final contact in ['', 'contact name']) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ArtistContactInfo(url: link, contact: contact),
            ),
          ),
        );
        expect(
          find.byIcon(Icons.open_in_new),
          link.isEmpty ? findsNothing : findsOneWidget,
        );
        expect(
          find.byType(SelectableText),
          contact.isEmpty ? findsNothing : findsOneWidget,
        );
        expect(
          find.byType(Divider),
          link.isNotEmpty && contact.isNotEmpty ? findsOneWidget : findsNothing,
        );
      }
    }
  });
}
