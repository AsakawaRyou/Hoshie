import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hoshie/main.dart' show avatarSquare, OrderFilter, directoryBar;
import 'package:hoshie/store.dart';

void main() {
  test('裁剪框始终在原图内，支持横图、竖图、缩放与边缘', () {
    expect(
      avatarSquare(const Size(800, 400), const Offset(400, 200), 1),
      const Rect.fromLTWH(200, 0, 400, 400),
    );
    expect(
      avatarSquare(const Size(400, 800), const Offset(-80, 900), 2),
      const Rect.fromLTWH(0, 600, 200, 200),
    );
    for (final size in [
      const Size(1, 1),
      const Size(301, 1200),
      const Size(1199, 500),
    ]) {
      for (final z in [0.0, 1.0, 2.5, 6.0, 7.0]) {
        final r = avatarSquare(size, const Offset(3000, -10), z);
        expect(r.width, closeTo(r.height, 0.00001));
        expect(r.right, closeTo(size.width, 0.00001));
        expect(r.top, 0);
        expect(r.left, greaterThanOrEqualTo(0));
        expect(r.bottom, lessThanOrEqualTo(size.height));
      }
    }
  });
  test('按自定义进度所属阶段多选，叠加具体进度和下单日期', () {
    final old = choices;
    addTearDown(() {
      choices = old;
    });
    choices = [
      for (final k in classes) {'category': 'stage', 'name': '步骤$k', 'kind': k},
    ];
    final f = OrderFilter();
    f.groups['kind'] = {'计划中', '已完成'};
    f.from = '2026-03-01';
    f.to = '2026-03-31';
    for (final k in classes) {
      expect(
        f.accepts({'stage': '步骤$k', 'orderedOn': f.from}),
        k == '计划中' || k == '已完成',
      );
    }
    final copy = OrderFilter.copy(f);
    copy.groups['stage'] = {'步骤已完成'};
    expect(copy.accepts({'stage': '步骤计划中', 'orderedOn': f.to}), isFalse);
    expect(copy.accepts({'stage': '步骤已完成', 'orderedOn': f.to}), isTrue);
    expect(
      copy.accepts({'stage': '步骤已完成', 'orderedOn': '2026-04-01'}),
      isFalse,
    );
    expect(f.count, 2);
  });
  testWidgets('目录搜索与布局切换', (tester) async {
    String query = '';
    bool grid = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 320,
            child: directoryBar(
              '搜索角色',
              (s) => query = s,
              grid,
              (value) => grid = value,
            ),
          ),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), ' Eirlys ');
    expect(query, 'eirlys');
    await tester.tap(find.byIcon(Icons.grid_view_rounded));
    await tester.pumpAndSettle();
    expect(grid, isTrue);
    expect(tester.takeException(), isNull);
  });
}
