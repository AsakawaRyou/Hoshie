import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hoshie/main.dart'
    show
        tagColors,
        OrderTagPicker,
        GroupMode,
        PendingSummary,
        orderGroups,
        scheduleLabel;
import 'package:hoshie/store.dart';

void main() {
  setUp(() {
    choices = [
      {'id': 9, 'name': 'Skeb', 'category': 'platform', 'tint': 0xff228866},
      {'id': 8, 'name': '已取消', 'category': 'stage', 'kind': '已取消'},
    ];
    unit = 'CNY';
  });
  test('角色按 ID 分组，多选、不关联及同名角色', () {
    final people = <RowData>[
      {'id': 2, 'name': 'A', 'tint': 0xff667788},
      {'id': 1, 'name': 'A'},
    ];
    final rows = <RowData>[
      {
        'id': 10,
        'characterIds': <int>{1, 2},
      },
      {
        'id': 11,
        'characterIds': <int>{1},
      },
      {'id': 12},
    ];
    final groups = orderGroups(rows, GroupMode.character, people);
    expect(groups.map((g) => g.key), [2, 1, '']);
    expect(groups[0].tint, 0xff667788);
    expect(groups[0].rows, [rows[0]]);
    expect(groups[1].rows, [rows[0], rows[1]]);
    expect(groups[2].rows, [rows[2]]);
    expect(rows.length, 3);
  });
  test('平台和画师保留组内日期排序，未指定排最后', () {
    final rows = <RowData>[
      {'id': 1, 'artist': 'B', 'platform': '', 'due': ''},
      {'id': 2, 'artist': 'A', 'platform': 'Skeb', 'due': '2027-02-02'},
      {'id': 3, 'artist': 'A', 'platform': 'Skeb', 'due': '2027-03-02'},
    ];
    final platforms = orderGroups(byDate(rows, true), GroupMode.platform, []);
    expect(platforms.first.tint, 0xff228866);
    expect(platforms.first.rows, [rows[2], rows[1]]);
    expect(platforms.last.rows, [rows[0]]);
    final artists = orderGroups(
      byDate(rows, false),
      GroupMode.artist,
      [],
      artists: ['A', 'B'],
    );
    expect(artists.map((g) => g.title), ['A', 'B']);
    expect(artists.first.rows, [rows[1], rows[2]]);
    expect(
      orderGroups(
        [rows[0]],
        GroupMode.artist,
        [],
        artists: ['A', 'B'],
      ).single.title,
      'B',
    );
    expect(scheduleLabel('2027-02-02'), '02/02');
    expect(scheduleLabel(''), '未定');
  });
  testWidgets('多币种默认两行，主币种优先，展开收起且排除取消项', (tester) async {
    final rows = <RowData>[
      for (final code in ['USD', 'CNY', 'JPY', 'CNY'])
        {'currency': code, 'price': 1200, 'paid': 200},
      {'currency': 'AUD', 'price': 1000, 'paid': 0, 'stage': '已取消'},
    ];
    var expanded = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 134,
              child: StatefulBuilder(
                builder: (context, update) => PendingSummary(
                  rows,
                  expanded,
                  () => update(() => expanded = !expanded),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.text('CNY 20.00'), findsOneWidget);
    expect(find.text('JPY 10.00'), findsOneWidget);
    expect(find.text('USD 10.00'), findsNothing);
    await tester.tap(find.byType(TextButton));
    await tester.pumpAndSettle();
    expect(find.text('USD 10.00'), findsOneWidget);
    expect(find.text('AUD 10.00'), findsNothing);
    await tester.tap(find.byType(TextButton));
    await tester.pumpAndSettle();
    expect(find.text('USD 10.00'), findsNothing);
    expect(tester.takeException(), isNull);
  });
  test('多标签按管理顺序分组，未标记排最后，金额不重复', () {
    choices = [
      {'category': 'tag', 'id': 32, 'name': '头像', 'tint': 0xff08bfd3},
      {'category': 'tag', 'id': 31, 'name': '冬季', 'tint': 0xfffe6c78},
    ];
    final rows = <RowData>[
      {
        'id': 1,
        'tagIds': <int>{31, 32},
        'base': 'CNY',
        'actual': 300,
      },
      {
        'id': 2,
        'tagIds': <int>{31},
        'base': 'CNY',
        'actual': 200,
      },
      {'id': 3, 'base': 'CNY', 'actual': 100},
    ];
    final groups = orderGroups(rows, GroupMode.tag, []);
    expect(groups.map((g) => g.title), ['头像', '冬季', '无标签']);
    expect(groups.first.tint, 0xff08bfd3);
    expect(groups.first.rows, [rows.first]);
    expect(groups[1].rows, [rows.first, rows[1]]);
    expect(groups.last.rows, [rows.last]);
    expect(totals(rows), 'CNY 6.00');
  });
  test('标签文字在浅色和暗色背景保持对比度', () {
    for (final mode in Brightness.values) {
      for (final tint in [
        0xff000000,
        0xffffffff,
        0xfffe6c78,
        0xff08bfd3,
        0xffc2f755,
        0xff0000ff,
      ]) {
        final (bg, fg) = tagColors(tint, mode);
        final x = bg.computeLuminance() + .05, y = fg.computeLuminance() + .05;
        expect(x > y ? x / y : y / x, greaterThanOrEqualTo(4.5));
      }
    }
  });
  testWidgets('约稿标签可同时选择和单独取消', (tester) async {
    choices = [
      {'category': 'tag', 'id': 32, 'name': '头像', 'tint': 0xff08bfd3},
      {'category': 'tag', 'id': 31, 'name': '冬季', 'tint': 0xfffe6c78},
    ];
    final picked = <int>{};
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (_, refresh) => OrderTagPicker(
              picked,
              () {},
              (id) => refresh(() {
                if (!picked.add(id)) {
                  picked.remove(id);
                }
              }),
            ),
          ),
        ),
      ),
    );
    for (final name in ['头像', '冬季', '头像']) {
      await tester.tap(find.text(name));
      await tester.pumpAndSettle();
      if (name == '冬季') {
        expect(picked, {32, 31});
      }
    }
    expect(picked, {31});
    expect(tester.takeException(), isNull);
  });
}
