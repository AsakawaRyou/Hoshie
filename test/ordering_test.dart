import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hoshie/main.dart'
    show
        tagColors,
        OrderListRow,
        OrderTagPicker,
        TagSelector,
        alphabetical,
        upgradeBackup,
        SearchBox;
import 'package:hoshie/store.dart';

void main() {
  test('Dates, ties and undated orders', () {
    final rows = <RowData>[
      {'id': 2, 'due': '2027-01-01'},
      {'id': 4, 'due': ''},
      {'id': 1, 'due': '2027-01-01'},
      {'id': 3, 'due': '2027-02-01'},
    ];
    expect(byDate(rows, false).map((o) => o['id']), [1, 2, 3, 4]);
    expect(byDate(rows, true).map((o) => o['id']), [3, 2, 1, 4]);
  });
  test('Names ignore case', () async {
    final result = await alphabetical([
      {'name': 'Zoe', 'id': 2},
      {'name': 'amy', 'id': 1},
    ]);
    expect(result.first['id'], 1);
  });
  test('Import v1 backup with and without a character', () {
    final data = <String, dynamic>{
      'orders': <Map<String, dynamic>>[
        {'id': 1, 'characterId': 3},
        {'id': 2, 'characterId': null},
      ],
    };
    upgradeBackup(data);
    expect(data['order_characters'], [
      {'orderId': 1, 'characterId': 3},
    ]);
    expect(data['orders'][0]['characterId'], isNull);
  });
  testWidgets('Toggle several characters independently', (tester) async {
    final tags = <int>{};
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (_, refresh) => TagSelector(
              people: const [
                {'id': 1, 'name': 'A'},
                {'id': 2, 'name': 'B'},
              ],
              selected: tags,
              onToggle: (id) => refresh(() {
                if (!tags.add(id)) {
                  tags.remove(id);
                }
              }),
            ),
          ),
        ),
      ),
    );
    for (final name in ['A', 'B', 'A']) {
      await tester.tap(find.text(name));
      await tester.pumpAndSettle();
      if (name == 'B') {
        expect(tags, {1, 2});
      }
    }
    expect(tags, {2});
  });
  testWidgets('选中角色的底色和勾选颜色跟随角色主题', (tester) async {
    for (final mode in Brightness.values) {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: mode),
          home: Scaffold(
            body: TagSelector(
              people: const [
                {'id': 1, 'name': 'A', 'tint': 0xff08bfd3},
                {'id': 2, 'name': 'B', 'tint': 0xfffe6c78},
              ],
              selected: const {1, 2},
              onToggle: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (final (id, tint) in [(1, 0xff08bfd3), (2, 0xfffe6c78)]) {
        final chip = tester.widget<FilterChip>(find.byKey(ValueKey(id)));
        final (bg, ink) = tagColors(tint, mode);
        expect(chip.selectedColor, bg);
        expect(chip.checkmarkColor, ink);
        expect((chip.label as Text).style?.color, ink);
      }
    }
  });
  testWidgets('Clear search', (tester) async {
    String query = '';
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: SearchBox('Search', (s) => query = s))),
    );
    await tester.enterText(find.byType(TextField), 'Hello');
    await tester.pumpAndSettle();
    expect(query, 'hello');
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(query, '');
  });
  testWidgets('10 项常显，第 11 项起角色展开、标签收起，保留选中项', (tester) async {
    Future<void> show(int count) async {
      final people = <RowData>[
        for (var i = 0; i < count; i++) {'id': i, 'name': 'C$i'},
      ];
      choices = [
        for (var i = 0; i < count; i++)
          {'category': 'tag', 'id': i, 'name': 'T$i', 'tint': 0xfffe6c78},
      ];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  TagSelector(
                    people: people,
                    selected: {1},
                    onToggle: (_) {},
                    onCreate: () {},
                  ),
                  OrderTagPicker({1}, () {}, (_) {}),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    final characters = find.byKey(const ValueKey('toggle-characters'));
    final tags = find.byKey(const ValueKey('toggle-tags'));
    await show(10);
    expect(characters, findsNothing);
    expect(tags, findsNothing);
    expect(find.text('T9'), findsOneWidget);
    await show(11);
    expect(find.text('C10'), findsOneWidget);
    expect(find.text('T10'), findsNothing);
    expect(find.text('T1'), findsOneWidget);
    expect(find.byType(SearchBox), findsOneWidget);
    await tester.tap(characters);
    await tester.pumpAndSettle();
    expect(find.text('C10'), findsNothing);
    expect(find.text('C1'), findsOneWidget);
    expect(find.byType(SearchBox), findsNothing);
    await tester.tap(tags);
    await tester.pumpAndSettle();
    expect(find.text('T10'), findsOneWidget);
    expect(find.text('C10'), findsNothing);
    expect(tester.takeException(), isNull);
  });
  testWidgets('窄屏下金额在右侧状态上方', (tester) async {
    choices = [];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 320,
            child: OrderListRow(
              {
                'title': 'Study',
                'artist': 'Artist',
                'platform': '',
                'due': '',
                'price': 12345678,
                'currency': 'JPY',
                'stage': 'Draft',
              },
              sortOrdered: false,
              onTap: () {},
            ),
          ),
        ),
      ),
    );
    final price = tester.getRect(find.text('JPY 123456.78'));
    final stage = tester.getRect(find.text('Draft'));
    expect(price.bottom, lessThan(stage.top));
    expect(price.left, greaterThan(tester.getRect(find.text('Study')).right));
    expect(tester.takeException(), isNull);
  });
}
