import 'package:flutter_test/flutter_test.dart';
import 'package:hoshie/main.dart' show homepage, referenced, Snapshot;
import 'package:hoshie/store.dart' show RowData;

void main() {
  test('artist links', () {
    expect(homepage('example.org/artist')?.scheme, 'https');
    expect(homepage('https://example.org/artist')?.host, 'example.org');
    expect(homepage('file:///etc/path'), isNull);
    expect(homepage('javascript:alert(1)'), isNull);
    expect(homepage('http://user@example.org'), isNull);
  });
  test('include all image types and reject invalid paths', () {
    final Snapshot rows = {
      'characters': <RowData>[
        {'avatar': 'avatar_2.img'},
      ],
      'profile': <RowData>[
        {'avatar': 'profile_1.img'},
      ],
      'orders': <RowData>[
        {'photo': 'art_3.img'},
        {'photo': ''},
      ],
    };
    expect(referenced(rows), {'avatar_2.img', 'profile_1.img', 'art_3.img'});
    rows['orders']!.last['photo'] = 'art_3.img';
    expect(() => referenced(rows), throwsFormatException);
    rows['orders']!.last['photo'] = '../art_2.img';
    expect(() => referenced(rows), throwsFormatException);
  });
}
