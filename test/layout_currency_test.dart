import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hoshie/main.dart'
    show ArtistContactInfo, hoshieTheme, message, startupUpdateNotice;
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
      ]);
    }
    return super.noSuchMethod(c);
  }
}

void main() {
  test('MOP is available only as a custom currency', () async {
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
    await loadUnits(_UnitsDb('currencies'));
    expect(units['MOP'], 'Custom MOP');
  });
  testWidgets('Android 圆角提示在底栏上方，新增按钮自动上移并复位', (tester) async {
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
    final bar = find.byType(SnackBar);
    final notice = tester.widget<SnackBar>(bar);
    expect(
      tester
          .widget<Material>(
            find
                .descendant(
                  of: find.byWidget(notice.content),
                  matching: find.byType(Material),
                )
                .first,
          )
          .shape,
      isA<RoundedRectangleBorder>(),
    );
    expect(notice.duration, const Duration(seconds: 3));
    final surface = tester.getRect(find.byWidget(notice.content));
    expect(
      surface.bottom,
      tester.getSize(find.byType(Scaffold)).height - 80 - 12,
    );
    expect(tester.getRect(fab).bottom, lessThan(surface.top));
    expect(tester.getRect(fab).left, before.left);
    await tester.drag(bar, const Offset(0, -110));
    await tester.pumpAndSettle();
    expect(find.text('Sync complete'), findsNothing);
    expect(tester.getRect(fab), before);
    final context = tester.element(fab);
    final update = startupUpdateNotice(Theme.of(context), 'v1.0.1', () {});
    ScaffoldMessenger.of(context).showSnackBar(update);
    await tester.pumpAndSettle();
    final updateRect = tester.getRect(find.byWidget(update.content));
    expect(updateRect.bottom, surface.bottom);
    expect(tester.getRect(fab).bottom, lessThan(updateRect.top));
    await tester.tap(find.text('查看更新'));
    await tester.pumpAndSettle();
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
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ArtistContactInfo(url: link, alias: 'Mika', contact: contact),
            ),
          ),
        );
        final alias = find.text('Mika');
        expect(alias, findsOneWidget);
        expect(
          find.byType(Divider),
          findsNWidgets([link, contact].where((v) => v.isNotEmpty).length),
        );
        if (link.isNotEmpty) {
          expect(tester.getTopLeft(find.text(link)).dy, lessThan(tester.getTopLeft(alias).dy));
        }
        if (contact.isNotEmpty) {
          expect(tester.getTopLeft(alias).dy, lessThan(tester.getTopLeft(find.text(contact)).dy));
        }
      }
    }
  });
}
