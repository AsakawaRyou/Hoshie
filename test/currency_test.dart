import 'package:flutter_test/flutter_test.dart';
import 'package:hoshie/store.dart';

void main() {
  setUp(() {
    choices = [
      {'category': 'stage', 'name': '待上色', 'kind': '进行中'},
      {'category': 'stage', 'name': '终稿', 'kind': '已完成'},
      {'category': 'stage', 'name': '撤单', 'kind': '已取消'},
    ];
  });
  final samples = <RowData>[
    {
      'stage': '待上色',
      'currency': 'JPY',
      'base': 'CNY',
      'price': 3000000,
      'paid': 1500000,
      'actual': 71525,
    },
    {
      'stage': '终稿',
      'currency': 'CNY',
      'base': 'CNY',
      'price': 80000,
      'paid': 75000,
      'actual': 75000,
    },
    {
      'stage': '撤单',
      'currency': 'USD',
      'base': 'USD',
      'price': 10000,
      'paid': 2000,
      'actual': 2000,
    },
  ];
  test('实际花费按记录时主要币种分组', () {
    expect(totals(samples), 'CNY 1465.25  ·  USD 20.00');
  });
  test('未付款分币种，排除取消的订单', () {
    expect(totals(samples, pending: true), 'JPY 15000.00  ·  CNY 50.00');
  });
  test('自定义进度使用统计归类', () {
    expect(kind(samples[1]), '已完成');
  });
}
