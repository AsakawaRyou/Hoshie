import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hoshie/main.dart' show PaymentSummary, upgradeDatesBackup;
import 'package:hoshie/store.dart';

void main() {
  test('下单日期和交稿日期分别排序，未填写排最后', () {
    final rows = <RowData>[
      {'id': 1, 'orderedOn': '2026-10-03', 'due': '2026-11-05'},
      {'id': 2, 'orderedOn': '2026-10-01', 'due': '2026-11-08'},
      {'id': 3, 'orderedOn': '', 'due': ''},
    ];
    expect(byDate(rows, false, ordered: true).map((o) => o['id']), [2, 1, 3]);
    expect(byDate(rows, true, ordered: true).map((o) => o['id']), [1, 2, 3]);
    expect(byDate(rows, false).map((o) => o['id']), [1, 2, 3]);
    expect(rights, ['买断', '商用', '非商用', '自定义备注']);
  });
  test('旧备份保留原授权与付款日期，不猜测下单日期', () {
    final data = <String, dynamic>{
      'orders': <RowData>[
        {'license': '非商用', 'due': '2027-01-01'},
      ],
      'payments': <RowData>[
        {'paidOn': '2026-12-12'},
      ],
    };
    upgradeDatesBackup(data);
    expect(data['orders'][0]['orderedOn'], '');
    expect(data['orders'][0]['license'], '非商用');
    expect(data['payments'][0]['paidOn'], '2026-12-12');
    expect(data['currency_order'], isEmpty);
  });
  testWidgets('多币种累计和本年月实付按自定义顺序独立显示', (tester) async {
    final original = Map<String, String>.of(units);
    addTearDown(() {
      units
        ..clear()
        ..addAll(original);
      hasUnitOrder = false;
    });
    units
      ..clear()
      ..addAll({'USD': '美元', 'JPY': '日元', 'CNY': '人民币'});
    hasUnitOrder = true;
    final rows = <RowData>[
      {'base': 'CNY', 'actual': 8800},
      {
        'base': 'JPY',
        'actual': 7000,
        'payments': <RowData>[
          {'actual': 7000, 'paidOn': '2026-11-01'},
        ],
      },
      {
        'base': 'USD',
        'actual': 1000,
        'payments': <RowData>[
          {'actual': 200, 'paidOn': '2026-12-01'},
          {'actual': 800, 'paidOn': ''},
        ],
      },
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: SizedBox(
              width: 244,
              child: PaymentSummary(rows, DateTime(2026, 12, 23)),
            ),
          ),
        ),
      ),
    );
    expect(
      tester.getTopLeft(find.text('USD 10.00')).dy,
      lessThan(tester.getTopLeft(find.text('JPY 70.00').first).dy),
    );
    expect(find.text('CNY 88.00'), findsOneWidget);
    expect(find.byType(TextButton), findsNothing);
    expect(find.text('USD 2.00'), findsNWidgets(2));
    expect(find.text('JPY 70.00'), findsNWidgets(2));
    expect(find.text('USD 10.00'), findsOneWidget);
    expect(find.text('CNY 0.00'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });
}
