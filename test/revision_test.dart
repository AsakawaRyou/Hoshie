import 'package:flutter_test/flutter_test.dart';
import 'package:hoshie/main.dart'
    show GroupMode, orderGroups, orderCounts, PaymentDraft, paymentRemainder;

void main() {
  test('全部包含无日期记录，年月取下单日期，每份约稿只计一次', () {
    expect(
      orderCounts([
        {
          'orderedOn': '2026-12-03',
          'characterIds': <int>{1, 2},
        },
        {'orderedOn': '2026-09-01', 'stage': '已取消'},
        {'orderedOn': '2025-12-23', 'due': '2026-12-01'},
        {'orderedOn': ''},
      ], DateTime(2026, 12, 23)),
      [4, 2, 1],
    );
  });
  test('授权分组包含买断和未设置，自定义备注不拆分', () {
    final groups = orderGroups(
      [
        {'license': '自定义备注', 'terms': 'A'},
        {'license': '商用'},
        {'license': '买断'},
        {'license': '自定义备注', 'terms': 'B'},
        {'license': '未设置'},
      ],
      GroupMode.license,
      [],
    );
    expect(groups.map((g) => g.key), ['买断', '商用', '自定义备注', '未设置']);
    expect(groups[2].rows.length, 2);
  });
  test('结清差额不改动分次付款记录', () {
    final a = PaymentDraft({
      'paid': 3000,
      'actual': 200,
      'paidOn': '2025-01-02',
    });
    final b = PaymentDraft({
      'paid': 2500,
      'actual': 160,
      'paidOn': '2026-01-02',
    });
    expect(paymentRemainder(9000, []), 9000);
    expect(paymentRemainder(9000, [a, b]), 3500);
    expect(paymentRemainder(5500, [a, b]), 0);
    expect(a.day, '2025-01-02');
    expect(a.actual, 200);
  });
}
