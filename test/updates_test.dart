import 'package:flutter_test/flutter_test.dart';
import 'package:hoshie/main.dart' show newerHoshieTag;

void main() {
  Map<String, Object> release(String tag) => {
    'tag_name': tag,
    'draft': false,
    'prerelease': false,
  };
  test('Stable releases compare numerically', () {
    expect(newerHoshieTag('0.8.1', release('v0.8.2')), 'v0.8.2');
    expect(newerHoshieTag('0.9.9', release('0.10.0')), '0.10.0');
    expect(newerHoshieTag('0.8.1', release('v1.0.0')), 'v1.0.0');
    expect(newerHoshieTag('0.8.1', release('v0.8.1')), isNull);
    expect(newerHoshieTag('0.8.1', release('v0.8.0')), isNull);
  });
  test('Reject malformed responses and non-stable releases', () {
    for (final data in [
      null,
      {},
      release('v0.9.0-pre'),
      release('../v1.0.0'),
      {...release('v1.0.0'), 'draft': true},
      {...release('v1.0.0'), 'prerelease': true},
    ]) {
      expect(() => newerHoshieTag('0.8.1', data), throwsFormatException);
    }
  });
}
