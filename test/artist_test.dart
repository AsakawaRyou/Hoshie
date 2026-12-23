import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hoshie/main.dart'
    show
        ArtistEditor,
        CharacterPage,
        upgradeContactBackup,
        ArtistsPage,
        artistSummaries,
        ArtistOverview,
        OrderCounts,
        PaymentSummary;
import 'package:hoshie/store.dart';
import 'package:sqflite/sqflite.dart' show Database, Transaction;

class _MemoryArtists extends Fake implements Database, Transaction {
  final List<RowData> names = List.generate(
    15,
    (i) => <String, Object?>{
      'name': 'Artist $i',
      'id': i + 1,
      'url': '',
      'ordersCount': 0,
      'base': null,
      'spent': 0,
    },
  );
  @override
  dynamic noSuchMethod(Invocation call) {
    if (call.memberName == #rawQuery) {
      final sql = call.positionalArguments.first as String;
      if (sql.contains('FROM artists a')) {
        return Future<List<RowData>>.value(names.toList());
      }
      if (sql.contains('SELECT * FROM orders') &&
          (call.positionalArguments[1] as List).contains('Artist 0')) {
        return Future<List<RowData>>.value(<RowData>[
          {
            'id': 20,
            'artist': 'Artist 0',
            'title': 'Study',
            'orderedOn': '2026-12-20',
            'base': 'CNY',
            'actual': 4500,
            'stage': '草稿',
            'platform': '',
            'due': '',
          },
        ]);
      }
      return Future<List<RowData>>.value(<RowData>[]);
    }
    if (call.memberName == #query) {
      return Future<List<RowData>>.value(<RowData>[]);
    }
    if (call.memberName == #transaction) {
      final action = call.positionalArguments.first as Function;
      return Function.apply(action, [this]);
    }
    if (call.memberName == #insert) {
      final values = call.positionalArguments[1] as Map;
      final id = names.length + 1;
      names.add({
        'id': id,
        'name': values['name'],
        'url': values['url'],
        'contact': values['contact'],
        'ordersCount': 0,
        'base': null,
        'spent': 0,
      });
      return Future<int>.value(id);
    }
    return super.noSuchMethod(call);
  }
}

void main() {
  Future<void> openEditor(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(home: ArtistsPage(_MemoryArtists(), Directory('.'))),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
  }

  testWidgets('返回时可继续编辑，确认放弃后离开', (tester) async {
    await openEditor(tester);
    await tester.enterText(find.byType(TextFormField).first, 'Mika');
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    await tester.tap(find.text('继续编辑'));
    await tester.pumpAndSettle();
    expect(find.text('Mika'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('不保存离开'));
    await tester.pumpAndSettle();
    expect(find.byType(ArtistEditor), findsNothing);
    expect(find.byType(ArtistsPage), findsOneWidget);
  });
  testWidgets('恢复原值后返回不弹窗', (tester) async {
    await openEditor(tester);
    final field = find.byType(TextFormField).first;
    await tester.enterText(field, 'Mika');
    await tester.pumpAndSettle();
    await tester.enterText(field, '');
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.byType(ArtistEditor), findsNothing);
  });
  testWidgets('角色没有约稿时不显示分区标题', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: CharacterPage(_MemoryArtists(), Directory('.'), {
          'id': 42,
          'name': 'Yuki',
          'avatar': '',
          'tint': 0xff123456,
        }),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('关联约稿'), findsNothing);
    expect(find.text('删除角色'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  test('Older contacts are empty and links survive', () {
    final data = <String, dynamic>{
      'artists': <RowData>[
        {'name': 'A', 'url': 'https://example.org'},
      ],
    };
    upgradeContactBackup(data);
    expect(data['artists'][0]['contact'], '');
    expect(data['artists'][0]['url'], 'https://example.org');
  });
  test('Artist totals keep currencies separate', () {
    final list = artistSummaries([
      {
        'id': 1,
        'name': 'A',
        'url': '',
        'base': 'CNY',
        'ordersCount': 2,
        'spent': 12345,
      },
      {
        'id': 1,
        'name': 'A',
        'url': '',
        'base': 'USD',
        'ordersCount': 1,
        'spent': 500,
      },
      {
        'id': 2,
        'name': 'B',
        'url': '',
        'base': null,
        'ordersCount': 0,
        'spent': 0,
      },
    ]);
    expect(list.length, 2);
    expect(list[0]['count'], 3);
    expect(list[0]['spent'], 'CNY 123.45  ·  USD 5.00');
    expect(list[1]['spent'], 'CNY 0.00');
  });
  testWidgets('Saving preserves the filter and refreshes the artist list', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(home: ArtistsPage(_MemoryArtists(), Directory('.'))),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Artist 1');
    await tester.pumpAndSettle();
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'Zeta');
    await tester.enterText(find.byType(TextFormField).last, 'zeta@example.org');
    await tester.tap(find.widgetWithText(TextButton, '保存'));
    await tester.pumpAndSettle();
    expect(find.text('Artist 1'), findsWidgets);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'Artist 1',
    );
    expect(find.text('Zeta'), findsNothing);
    await tester.enterText(find.byType(TextField), 'Zeta');
    await tester.pumpAndSettle();
    final saved = find.byKey(const ValueKey<int>(16));
    expect(
      find.descendant(of: saved, matching: find.text('Zeta')),
      findsOneWidget,
    );
    await tester.tap(saved);
    await tester.pumpAndSettle();
    expect(find.byType(ArtistOverview), findsOneWidget);
    expect(
      tester.widget<SelectableText>(find.byType(SelectableText)).data,
      'zeta@example.org',
    );
    expect(find.text('暂无关联稿件'), findsNothing);
    expect(find.text('关联稿件'), findsNothing);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'Artist overview shows only linked orders and the matching spend',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(home: ArtistsPage(_MemoryArtists(), Directory('.'))),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<int>(1)));
      await tester.pumpAndSettle();
      expect(
        tester.widget<OrderCounts>(find.byType(OrderCounts)).rows.length,
        1,
      );
      expect(
        tester
            .widget<PaymentSummary>(find.byType(PaymentSummary))
            .rows
            .single['artist'],
        'Artist 0',
      );
      expect(find.text('CNY 45.00'), findsOneWidget);
      expect(find.text('关联稿件'), findsOneWidget);
      expect(find.text('Study'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
