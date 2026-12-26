import 'dart:io';

import 'package:flutter/material.dart';
import 'package:sqflite/sqflite.dart' show Database;
import 'package:flutter_test/flutter_test.dart';
import 'package:hoshie/main.dart' show choiceName, Hoshie;
import 'package:hoshie/store.dart';
import 'package:hoshie/strings.dart';

class _TestDatabase extends Fake implements Database {
  @override
  dynamic noSuchMethod(Invocation call) {
    if (call.memberName == #insert) {
      return Future<int>.value(1);
    }
    return super.noSuchMethod(call);
  }
}

void main() {
  testWidgets('首次设置语言、币种、头像首字', (tester) async {
    initialized = false;
    language = 0;
    await tester.pumpWidget(Hoshie(_TestDatabase(), Directory('.'), 0));
    await tester.pumpAndSettle();
    for (final name in languageNames) {
      expect(find.text(name), findsOneWidget);
    }
    await tester.tap(find.text('English'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('Choose your main currency'), findsOneWidget);
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('Enable automatic conversion?'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Next'))
          .onPressed,
      isNull,
    );
    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    expect(find.text('Refresh interval'), findsNothing);
    await tester.tap(find.text('Enable conversion'));
    await tester.pumpAndSettle();
    final manual = find.byKey(const ValueKey('fx-hours-0'));
    await tester.ensureVisible(manual);
    await tester.pumpAndSettle();
    await tester.tap(manual);
    await tester.pumpAndSettle();
    expect(tester.widget<ChoiceChip>(manual).selected, isTrue);
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(exchangeHours, 0);
    expect(autoExchange, isTrue);
    expect(find.text('Appearance'), findsOneWidget);
    await tester.tap(find.text('Minimal monochrome'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(monochrome, isTrue);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('Appearance'), findsOneWidget);
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(monochrome, isTrue);
    expect(find.text('Profile'), findsOneWidget);
    expect(find.text('Skip'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Next'), findsOneWidget);
    expect(find.text('H'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), '星河');
    await tester.pumpAndSettle();
    expect(find.text('星'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), '');
    await tester.pumpAndSettle();
    expect(find.text('H'), findsOneWidget);
  });
  tearDown(() {
    monochrome = false;
    language = 0;
    exchangeHours = 6;
    autoExchange = true;
  });
  test('四个语言选项与系统语言匹配', () {
    expect(initialLanguage(const Locale('zh', 'CN')), 0);
    expect(initialLanguage(const Locale('zh', 'HK')), 1);
    expect(
      initialLanguage(
        const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant'),
      ),
      1,
    );
    expect(initialLanguage(const Locale('en', 'GB')), 2);
    expect(initialLanguage(const Locale('ja')), 3);
    expect(initialLanguage(const Locale('fr')), 0);
    expect(locales.length, 4);
    for (final row in translations.values) {
      expect(row.length, 4);
      expect(row.every((s) => s.isNotEmpty), isTrue);
      expect(row.map((s) => '{}'.allMatches(s).length).toSet().length, 1);
    }
  });
  test('切换界面语言不会修改进度或自定义名称', () {
    final stage = <String, Object?>{
      'id': 2,
      'category': 'stage',
      'name': '已排单',
      'kind': '进行中',
    };
    final custom = <String, Object?>{
      'id': 77,
      'category': 'stage',
      'name': '草稿',
    };
    final order = <String, Object?>{
      'stage': '已排单',
      'currency': 'JPY',
      'base': 'CNY',
      'actual': 2100,
    };
    choices = [stage];
    for (int i = 0; i < 4; i++) {
      language = i;
      expect(choiceName(stage), ['已排单', '已排程', 'Scheduled', '着手待ち'][i]);
      expect(choiceName(custom), '草稿');
      expect(kind(order), '进行中');
      expect(isBooked(order), isTrue);
      expect(totals([order]), 'CNY 21.00');
      expect(order['currency'], 'JPY');
      expect(tr('删除“{}”？', 'ABC'), contains('ABC'));
    }
  });
}
