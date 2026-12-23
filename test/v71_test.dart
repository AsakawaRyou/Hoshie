import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hoshie/main.dart'
    show OrderFilter, OrderEvent, avatarFormat, SpendingTrend, OrderCounts;
import 'package:hoshie/store.dart';

void main() {
  test('零元、部分退款与双币显示', () {
    expect(payState({'price': 0, 'paid': 0}), '已付清');
    final RowData row = {
      'price': 100000,
      'paid': 100000,
      'currency': 'JPY',
      'base': 'CNY',
      'actual': 1500,
      'refunds': <RowData>[
        {'paid': 25000, 'actual': 500},
      ],
    };
    expect(grossBase(row), 2000);
    expect(pairedAmount(row, 100000, grossBase(row)), 'JPY 1000.00(CNY 20.00)');
    expect(pairedAmount({...row, 'currency': 'CNY'}, 2000, 2000), 'CNY 20.00');
    expect(payState(row), '部分退款');
  });
  test('年月边界、任意一笔付款符合、主币种已付按退款前计算', () {
    unit = 'CNY';
    final month = DateTime(2028, 2, 29);
    final RowData row = {
      'orderedOn': '2028-02-29',
      'base': 'CNY',
      'actual': 1300,
      'due': '2028-04-01',
      'completedOn': '2028-03-25',
      'refunds': <RowData>[
        {'actual': 200, 'paid': 200},
      ],
      'payments': <RowData>[
        {'paidOn': '2028-01-05'},
        {'paidOn': '2028-02-29'},
      ],
    };
    final f = OrderFilter.period(month, payment: true);
    expect(f.accepts(row), isTrue);
    expect(
      f.accepts({
        ...row,
        'payments': <RowData>[
          {'paidOn': '2028-03-01'},
        ],
      }),
      isFalse,
    );
    f.ranges.addAll({'dueFrom': '2028-04-01', 'completedTo': '2028-03-25'});
    f.paidMin = 1500;
    f.paidMax = 1500;
    expect(OrderFilter.copy(f).accepts(row), isTrue);
    expect(f.accepts({...row, 'completedOn': ''}), isFalse);
    expect(f.accepts({...row, 'base': 'USD'}), isFalse);
    expect(OrderFilter.period(month).to, '2028-02-29');
    expect(OrderFilter.period(month, year: true).to, '2028-12-31');
  });
  test('独立提醒日期与画师事件', () {
    final RowData o = {'scheduledAlert': '2027-02-01', 'dueAlert': 'off'};
    expect(OrderEvent(o, true, '2027-02-03').alert, '2027-02-01');
    expect(OrderEvent(o, false, '2027-03-03').alert, 'off');
    final e = OrderEvent(
      {'alert': '2027-03-10', 'minutes': 630, 'artist': 'A', 'title': 'B'},
      false,
      '2027-03-11',
      artistEvent: true,
    );
    expect(e.alert, '2027-03-10');
    expect(e.summary, contains('10:30'));
  });
  test('头像格式与文件头一致', () {
    expect(avatarFormat('demo.JPEG', [255, 216, 255]), isTrue);
    expect(avatarFormat('demo.png', [137, 80, 78, 71, 13, 10, 26, 10]), isTrue);
    expect(avatarFormat('demo.webp', [255, 216, 255]), isFalse);
    expect(avatarFormat('demo.jpg', [1, 2, 3]), isFalse);
  });
  testWidgets('切换图表和按月查看', (tester) async {
    OrderFilter? chosen;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              OrderCounts([], DateTime(2028, 2), onSelect: (f) => chosen = f),
              SpendingTrend([], DateTime(2028, 2)),
            ],
          ),
        ),
      ),
    );
    await tester.tap(find.text('本月约稿'));
    await tester.pumpAndSettle();
    expect(chosen?.from, '2028-02-01');
    await tester.tap(find.byIcon(Icons.show_chart));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
