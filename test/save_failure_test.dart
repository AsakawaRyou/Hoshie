import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hoshie/main.dart'
    show ArtistEditor, CharacterPage, Editor, OptionEditor, StylePage;
import 'package:hoshie/store.dart' show choices, RowData;
import 'package:sqflite/sqflite.dart' show Database, DatabaseException;

class _WriteError extends DatabaseException {
  _WriteError(super.message);

  @override
  int? getResultCode() => null;
  @override
  Object? get result => null;
}

class _FailedDb extends Fake implements Database {
  final Exception error;
  _FailedDb(this.error);

  @override
  dynamic noSuchMethod(Invocation call) {
    if (call.memberName == #query) {
      return Future<List<RowData>>.value(<RowData>[]);
    }
    if (call.memberName == #transaction ||
        call.memberName == #insert ||
        call.memberName == #update) {
      throw error;
    }
    return super.noSuchMethod(call);
  }
}

void main() {
  for (final editing in [false, true]) {
    testWidgets('角色重名与其他写入错误分开提示，保留输入 editing=$editing', (tester) async {
      for (final (error, expected) in [
        (_WriteError('UNIQUE constraint failed: characters.name'), '角色名已存在'),
        (_WriteError('UNIQUE constraint failed: characters.id'), '操作失败，请稍后重试'),
        (const FileSystemException('private path'), '操作失败，请稍后重试'),
      ]) {
        await tester.pumpWidget(
          MaterialApp(
            key: UniqueKey(),
            home: CharacterPage(
              _FailedDb(error),
              Directory('.'),
              editing
                  ? {'id': 42, 'name': 'Yuki', 'avatar': '', 'tint': 0xff123456}
                  : null,
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextFormField).first, 'Mika');
        await tester.tap(find.text('保存'));
        await tester.pumpAndSettle();
        expect(find.text(expected), findsOneWidget);
        expect(find.text('Mika'), findsOneWidget);
        expect(find.textContaining('Exception'), findsNothing);
        expect(
          tester
              .widget<TextButton>(find.widgetWithText(TextButton, '保存'))
              .onPressed,
          isNotNull,
        );
      }
    });
  }

  for (final group in ['artist', 'stage', 'platform', 'tag']) {
    testWidgets('$group 只在同名时提示重名，其他错误不显示内部详情', (tester) async {
      final artist = group == 'artist';
      final fields = artist ? 'artists.name' : 'options.category, options.name';
      for (final (error, expected) in [
        (
          _WriteError('UNIQUE constraint failed: $fields'),
          artist ? '画师名已存在' : '名称已存在',
        ),
        (_WriteError('database is locked'), '操作失败，请稍后重试'),
        (const FileSystemException('private path'), '操作失败，请稍后重试'),
      ]) {
        final db = _FailedDb(error);
        await tester.pumpWidget(
          MaterialApp(
            key: UniqueKey(),
            home: artist
                ? ArtistEditor(db, null)
                : OptionEditor(db, group, null),
          ),
        );
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextFormField).first, 'Mika');
        await tester.tap(find.text('保存'));
        await tester.pumpAndSettle();
        expect(find.text(expected), findsOneWidget);
        expect(find.textContaining('Exception'), findsNothing);
        expect(
          tester
              .widget<EditableText>(find.byType(EditableText).first)
              .controller
              .text,
          'Mika',
        );
      }
    });
  }

  testWidgets('外观保存失败不显示异常详情', (tester) async {
    final db = _FailedDb(_WriteError('database is locked'));
    await tester.pumpWidget(
      MaterialApp(home: StylePage(db, 0, (_) => fail('不应应用外观'))),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(find.text('无法保存'), findsOneWidget);
    expect(find.textContaining('database is locked'), findsNothing);
  });

  testWidgets('约稿保存失败不显示异常详情', (tester) async {
    final old = choices;
    addTearDown(() => choices = old);
    choices = [
      {'category': 'stage', 'name': '草稿', 'kind': '进行中', 'id': 3},
    ];
    final db = _FailedDb(_WriteError('database is locked'));
    final item = <String, Object?>{
      'id': 9,
      'title': 'A',
      'artist': 'B',
      'price': 1000,
      'currency': 'CNY',
      'base': 'CNY',
      'stage': '草稿',
      'license': '未设置',
      'platform': '',
      'due': '',
      'orderedOn': '',
      'scheduled': '',
      'paid': 1000,
      'actual': 1000,
      'payments': <RowData>[
        {'paid': 1000, 'actual': 1000, 'paidOn': '2026-01-01'},
      ],
    };
    await tester.pumpWidget(
      MaterialApp(home: Editor(db, Directory('.'), [], item, section: 2)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(find.text('保存失败'), findsOneWidget);
    expect(find.textContaining('database is locked'), findsNothing);
  });
}
