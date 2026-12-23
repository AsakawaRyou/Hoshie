import 'package:flutter_test/flutter_test.dart';
import 'package:hoshie/main.dart' show hoshieAutoCheckEnabled;

void main() {
  test('New installations and unset preferences default to on', () {
    expect(hoshieAutoCheckEnabled(null), isTrue);
  });
  test('Remember explicit choices across upgrades', () {
    expect(hoshieAutoCheckEnabled('0'), isFalse);
    expect(hoshieAutoCheckEnabled('1'), isTrue);
  });
}
