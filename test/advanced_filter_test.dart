import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hoshie/main.dart' show FilterPage, OrderFilter, SearchBox;
import 'package:hoshie/store.dart' show choices;

Future<void> openFilter(
  WidgetTester tester,
  OrderFilter filter,
  int count,
  ValueChanged<OrderFilter?> onResult,
) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(480, 2100);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  final old = choices;
  addTearDown(() => choices = old);
  choices = [
    for (var i = 0; i < count; i++)
      {'category': 'tag', 'id': i, 'name': 'Tag-$i'},
    for (var i = 0; i < 12; i++) ...[
      {'category': 'stage', 'id': 100 + i, 'name': 'Stage-$i'},
      {'category': 'platform', 'id': 200 + i, 'name': 'Platform-$i'},
    ],
  ];
  final page = FilterPage(
    filter,
    List.generate(count, (i) => {'id': i, 'name': 'Role-$i'}),
    List.generate(count, (i) => 'Artist-$i'),
  );
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async => onResult(
              await Navigator.push<OrderFilter>(
                context,
                MaterialPageRoute(builder: (_) => page),
              ),
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
}

void main() {
  test('排单日期包含边界，支持单侧限制，与下单日期同时生效', () {
    final f = OrderFilter();
    expect(f.accepts({}), isTrue);
    f.ranges['scheduledFrom'] = '2026-05-01';
    expect(f.accepts({'scheduled': ''}), isFalse);
    expect(f.accepts({'scheduled': '2026-04-30'}), isFalse);
    expect(f.accepts({'scheduled': '2026-05-01'}), isTrue);
    f.ranges['scheduledTo'] = '2026-05-31';
    expect(f.count, 1);
    expect(f.accepts({'scheduled': '2026-05-31'}), isTrue);
    expect(f.accepts({'scheduled': '2026-06-01'}), isFalse);
    final copy = OrderFilter.copy(f)..from = '2026-04-01';
    expect(copy.count, 2);
    expect(
      copy.accepts({'orderedOn': '2026-04-10', 'scheduled': '2026-05-01'}),
      isTrue,
    );
    expect(
      copy.accepts({'orderedOn': '2026-03-10', 'scheduled': '2026-05-01'}),
      isFalse,
    );
    f.ranges.remove('scheduledFrom');
    expect(f.accepts({'scheduled': '2026-04-30'}), isTrue);
    expect(f.accepts({}), isFalse);
  });

  testWidgets('排单日期位于下单和付款之间，倒置范围不能应用', (tester) async {
    final f = OrderFilter();
    f.ranges.addAll({
      'scheduledFrom': '2026-05-02',
      'scheduledTo': '2026-05-01',
    });
    OrderFilter? result;
    await openFilter(tester, f, 0, (v) => result = v);
    double y(String title) => tester.getTopLeft(find.text(title)).dy;
    expect(y('排单日期'), inExclusiveRange(y('下单日期'), y('付款日期')));
    await tester.tap(find.text('应用筛选'));
    await tester.pumpAndSettle();
    expect(find.text('请检查日期或金额范围'), findsOneWidget);
    expect(result, isNull);
    await tester.tap(find.byIcon(Icons.clear).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('应用筛选'));
    await tester.pumpAndSettle();
    expect(result!.ranges['scheduledFrom'], '');
    expect(result!.ranges['scheduledTo'], '2026-05-01');
    expect(f.ranges['scheduledFrom'], '2026-05-02');
  });

  testWidgets('其他高级筛选分组也保留行间距和底部留白', (tester) async {
    await openFilter(tester, OrderFilter(), 0, (_) {});
    for (final key in [
      'payment',
      'kind',
      'stage',
      'platform',
      'license',
      'currency',
    ]) {
      final tile = find.byKey(PageStorageKey(key));
      await tester.tap(tile);
      await tester.pumpAndSettle();
      final chips = find.descendant(
        of: tile,
        matching: find.byType(FilterChip),
      );
      final first = tester.getRect(chips.first);
      var previous = first;
      final count = chips.evaluate().length;
      for (var i = 1; i < count; i++) {
        final rect = tester.getRect(chips.at(i));
        if (rect.top != previous.top) {
          expect(rect.top - previous.bottom, greaterThanOrEqualTo(6));
        }
        previous = rect;
      }
      if (key == 'stage' || key == 'platform') {
        expect(previous.top, greaterThan(first.top));
      }
      expect(
        tester.getRect(tile).bottom - previous.bottom,
        greaterThanOrEqualTo(6),
      );
      expect(find.byType(SearchBox), findsNothing);
      await tester.tap(
        find.descendant(of: tile, matching: find.byType(ListTile)).first,
      );
      await tester.pumpAndSettle();
    }
  });

  for (final count in [10, 11]) {
    testWidgets('$count 个选项时分别判断画师、角色和标签搜索，保留隐藏的选择', (tester) async {
      OrderFilter? result;
      await openFilter(tester, OrderFilter(), count, (v) => result = v);
      for (final entry in {
        'artist': 'Artist',
        'characters': 'Role',
        'tags': 'Tag',
      }.entries) {
        final tile = find.byKey(PageStorageKey(entry.key));
        await tester.tap(tile);
        await tester.pumpAndSettle();
        final chips = find.descendant(
          of: tile,
          matching: find.byType(FilterChip),
        );
        final firstRow = tester.getRect(chips.first);
        final nextRow = tester.getRect(chips.last);
        expect(nextRow.top - firstRow.bottom, greaterThanOrEqualTo(6));
        expect(
          tester.getRect(tile).bottom - nextRow.bottom,
          greaterThanOrEqualTo(6),
        );
        final box = find.descendant(of: tile, matching: find.byType(SearchBox));
        if (count == 10) {
          expect(box, findsNothing);
          continue;
        }
        expect(tester.widget<SearchBox>(box).compact, isTrue);
        final field = find.descendant(
          of: box,
          matching: find.byType(TextField),
        );
        final name = entry.value;
        await tester.enterText(field, ' ${name.toUpperCase()}-9 ');
        await tester.pumpAndSettle();
        expect(find.text('$name-8'), findsNothing);
        await tester.tap(find.text('$name-9'));
        await tester.pumpAndSettle();
        await tester.enterText(field, 'missing');
        await tester.pumpAndSettle();
        expect(
          find.descendant(of: tile, matching: find.text('没有匹配结果')),
          findsOneWidget,
        );
        await tester.enterText(field, '-8');
        await tester.pumpAndSettle();
        await tester.tap(find.text('$name-8'));
        await tester.pumpAndSettle();
      }
      if (count == 11) {
        expect(find.text('-8'), findsNWidgets(3));
        await tester.tap(find.text('应用筛选'));
        await tester.pumpAndSettle();
        expect(result!.groups['artist'], {'Artist-8', 'Artist-9'});
        expect(result!.groups['characters'], {8, 9});
        expect(result!.groups['tags'], {8, 9});
        expect(result!.count, 3);
      }
    });
  }
}
