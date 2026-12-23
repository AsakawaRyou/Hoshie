import 'package:flutter_test/flutter_test.dart';
import 'package:hoshie/main.dart' show OrderFilter;
import 'package:hoshie/store.dart';

void main() {
  setUp(() {
    unit = 'CNY';
    choices = [
      {'category': 'stage', 'kind': '进行中', 'name': 'A', 'id': 5},
      {'category': 'stage', 'kind': '已完成', 'name': 'B', 'id': 7},
      {'category': 'stage', 'kind': '已取消', 'name': 'C', 'id': 8},
    ];
  });
  test('期限按自然日计算，已完成与取消不提示', () {
    final now = DateTime(2028, 2, 29, 23, 59);
    for (final offset in [-1, 0, 1, 3, 7, 8]) {
      expect(
        daysLeft({
          'due': dateKey(DateTime(2028, 2, 29 + offset)),
          'stage': 'A',
        }, now),
        offset,
      );
    }
    for (final stage in ['B', 'C']) {
      expect(daysLeft({'due': '2028-02-27', 'stage': stage}, now), isNull);
    }
    expect(daysLeft({'due': '', 'stage': 'A'}, now), isNull);
  });
  test('原币付款状态、退款和待付', () {
    RowData order(int paid, int returned) => <String, Object?>{
      'stage': 'A',
      'price': 10000,
      'paid': paid,
      'refunds': <RowData>[
        if (returned > 0) {'paid': returned, 'actual': returned},
      ],
    };
    expect(payState(order(0, 0)), '未付款');
    expect(payState(order(5000, 0)), '部分付款');
    expect(payState(order(10000, 0)), '已付清');
    expect(payState(order(10000, 10000)), '已退款');
    expect(payState(order(10000, 500)), '部分退款');
    expect(unpaidAmount(order(10000, 500)), 0);
    expect(unpaidAmount(order(5000, 5000)), 0);
    expect(unpaidAmount(order(5000, 2000)), 5000);
  });
  test('退款不能超出截至退款日已支付的金额', () {
    final pays = <RowData>[
      {'paidOn': '2026-12-03', 'paid': 2000, 'actual': 300},
    ];
    expect(
      validSequence(pays, [
        {'paidOn': '2026-12-02', 'paid': 1000},
      ]),
      isFalse,
    );
    expect(
      validSequence(pays, [
        {'paidOn': '2026-12-03', 'paid': 2000},
      ]),
      isTrue,
    );
    expect(
      validRefunds(2000, 300, [
        {'paid': 2001, 'actual': 200},
      ]),
      isFalse,
    );
    expect(
      validRefunds(2000, 300, [
        {'paid': 1000, 'actual': 301},
      ]),
      isFalse,
    );
  });
  test('跨年退款单独计入到账月份', () {
    final rows = <RowData>[
      {
        'base': 'CNY',
        'actual': 9800,
        'payments': <RowData>[
          {'paidOn': '2026-12-12', 'actual': 10000},
        ],
        'refunds': <RowData>[
          {'paidOn': '2027-01-03', 'actual': 200},
        ],
      },
    ];
    expect(totals(rows), 'CNY 98.00');
    expect(periodTotal(rows, DateTime(2026, 12), monthly: false), 'CNY 100.00');
    expect(periodTotal(rows, DateTime(2027, 1), monthly: true), 'CNY -2.00');
    expect(decimal(-5), '-0.05');
  });
  test('多条件交集、同类并集、金额和日期边界', () {
    final f = OrderFilter()
      ..from = '2026-01-01'
      ..to = '2026-12-31'
      ..low = 100
      ..high = 200;
    f.groups['tags'] = {1, 2};
    f.groups['characters'] = {3};
    f.groups['payment'] = {'已付清'};
    final row = <String, Object?>{
      'tagIds': {2},
      'characterIds': {3, 4},
      'paid': 200,
      'price': 200,
      'orderedOn': '2026-12-31',
    };
    expect(f.accepts(row), isTrue);
    expect(f.accepts({...row, 'orderedOn': ''}), isFalse);
    expect(f.accepts({...row, 'price': 201}), isFalse);
    expect(f.accepts({...row, 'paid': 150}), isFalse);
    final copy = OrderFilter.copy(f);
    copy.groups['characters']!.clear();
    expect(f.accepts({...row, 'characterIds': <int>{}}), isFalse);
  });
}
