import 'package:flutter_test/flutter_test.dart';
import 'package:hoshie/store.dart';

void main() {
  test('金额以分存储', () {
    expect(cents('12.3'), 1230);
    expect(cents('0.01'), 1);
    expect(cents('1.234'), isNull);
    expect(cents('-1'), isNull);
    expect(money(1234), '¥12.34');
  });
}
