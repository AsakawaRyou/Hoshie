import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hoshie/main.dart' show reportSheets, reportNames, Snapshot;
import 'package:hoshie/strings.dart' show language;

void main() {
  final Snapshot source = {
    'orders': [
      {
        'id': 1,
        'title': '星空',
        'artist': 'A',
        'price': 50000,
        'paid': 35000,
        'actual': 1400,
        'currency': 'JPY',
        'base': 'CNY',
        'stage': '草稿',
        'photo': 'private-art.img',
      },
    ],
    'payments': [
      {'orderId': 1, 'paid': 30000, 'actual': 1500, 'paidOn': '2026-01-01'},
      {'orderId': 1, 'paid': 5000, 'actual': 210, 'paidOn': '2026-02-01'},
    ],
    'refunds': [
      {'orderId': 1, 'paid': 6000, 'actual': 310, 'paidOn': '2026-03-01'},
    ],
    'characters': [
      {'id': 1, 'name': 'A', 'avatar': 'private-avatar.img'},
      {'id': 2, 'name': 'B'},
    ],
    'order_characters': [
      {'orderId': 1, 'characterId': 1},
      {'orderId': 1, 'characterId': 2},
    ],
    'options': [
      {'id': 8, 'name': '冬', 'category': 'tag'},
    ],
    'order_tags': [
      {'orderId': 1, 'tagId': 8},
    ],
    'profile': [
      {'nickname': 'private-profile'},
    ],
    'settings': [
      {'key': 'private-setting'},
    ],
  };
  test('One order per row and separate signed transactions', () {
    final tables = reportSheets(source, jsonKeys: true);
    expect(tables.length, 9);
    expect(jsonEncode(tables), isNot(contains('private-')));
    final order = tables.first;
    final values = (order['rows'] as List).single as List;
    Object? field(String k) => values[(order['keys'] as List).indexOf(k)];
    expect(field('characters'), 'A · B');
    expect(field('tags'), '冬');
    expect(field('paidBase'), 1710);
    expect(field('refundedBase'), 310);
    expect(field('netBase'), 1400);
    expect(field('net'), 29000);
    expect(field('outstanding'), 15000);
    final tx = tables[1];
    final index = (tx['keys'] as List).indexOf('amountBase');
    expect((tx['rows'] as List).map((r) => r[index]), [1500, 210, -310]);
    expect((tx['rows'] as List).last[4], 'refund');
  });
  test('CSV exports a single table and all localized titles fit Excel', () {
    final before = language;
    addTearDown(() => language = before);
    for (var l = 0; l < 4; l++) {
      language = l;
      final titles = <String>{};
      for (final key in reportNames.keys) {
        final t = reportSheets(source, only: key).single;
        final title = t['title'] as String;
        expect(titles.add(title), isTrue);
        expect(title.length, inInclusiveRange(1, 31));
        expect(title.contains(RegExp(r'[\[\]:*?/\\]')), isFalse);
        final columns = (t['keys'] as List).length;
        expect(columns, lessThanOrEqualTo(26));
        expect(t['labels'], hasLength(columns));
        for (final r in t['rows'] as List) {
          expect(r, hasLength(columns));
        }
      }
    }
  });
}
