import 'package:flutter_test/flutter_test.dart';
import 'package:hoshie/store.dart';

void main() {
  test('按排单日期排序，进度推进后保留原日期', () {
    choices = [
      {'category': 'stage', 'name': '已排单', 'id': 2, 'kind': '进行中'},
      {'category': 'stage', 'name': '草稿', 'id': 3, 'kind': '进行中'},
    ];
    final rows = <RowData>[
      {'stage': '已排单', 'scheduled': '2027-02-01', 'due': '2027-02-02'},
      {'stage': '已排单', 'scheduled': '2027-01-21', 'due': '2027-02-08'},
      {'stage': '已排单', 'scheduled': ''},
    ];
    expect(scheduledOrders(rows), [rows[1], rows[0]]);
    rows[1]['stage'] = '草稿';
    expect(scheduledOrders(rows), [rows[0]]);
    expect(rows[1]['scheduled'], '2027-01-21');
    expect(rows[1]['due'], '2027-02-08');
  });
}
