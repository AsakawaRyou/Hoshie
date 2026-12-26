import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hoshie/cloud_transport.dart';
import 'package:hoshie/main.dart'
    show CloudIntro, CloudPage, Details, cloudRunner;
import 'package:hoshie/strings.dart' show language;
import 'package:sqflite/sqflite.dart';

import 'dart:io';

class NoDatabase extends Fake implements Database {}

void main() {
  testWidgets('约稿详情允许上传，禁止拉取，自动同步失败只提示一次', (tester) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    addTearDown(cloudRunner.clearNotices);
    await tester.pumpWidget(
      MaterialApp(
        home: Details(NoDatabase(), Directory.systemTemp, [], {
          'id': 9,
          'title': 'A',
          'artist': 'B',
          'stage': '草稿',
          'price': 100,
          'currency': 'CNY',
          'base': 'CNY',
          'paid': 0,
          'actual': 0,
          'license': '未设置',
          'platform': '',
          'note': '',
          'due': '',
          'orderedOn': '',
          'scheduled': '',
        }),
      ),
    );
    expect(cloudRunner.uploadSurface, isNotNull);
    expect(cloudRunner.activeSurface, isNull);
    for (final code in ['HTTP 401', 'HTTP 429', 'conflict']) {
      cloudRunner.showAutoIssue(code);
      cloudRunner.showAutoIssue(code);
      await tester.pumpAndSettle();
      expect(
        find.textContaining(code == 'conflict' ? '冲突' : code),
        findsOneWidget,
      );
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
    }
  });

  testWidgets(
    'Only the WebDAV app password and both S3 keys request password input',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(540, 1350));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(home: CloudPage(NoDatabase(), Directory.systemTemp)),
      );
      void verify(String service, String name, bool sensitive) {
        final field = find.byKey(ValueKey('$service-$name'));
        final input = tester.widget<TextField>(
          find.descendant(of: field, matching: find.byType(TextField)),
        );
        expect(input.obscureText, sensitive);
        expect(
          input.keyboardType,
          sensitive ? TextInputType.visiblePassword : TextInputType.text,
        );
        expect(input.enableSuggestions, !sensitive);
      }

      verify('WebDAV', 'url', false);
      verify('WebDAV', 'directory', false);
      verify('WebDAV', 'user', false);
      verify('WebDAV', 'secret', true);
      await tester.tap(find.widgetWithText(ChoiceChip, 'S3'));
      await tester.pumpAndSettle();
      for (final k in ['url', 'region', 'bucket', 'directory']) {
        verify('S3', k, false);
      }
      for (final k in ['user', 'secret']) {
        verify('S3', k, true);
      }
    },
  );

  test('merge edits and propagate deletions only when unchanged elsewhere', () {
    expect(
      mergeIndex({'a': '1', 'b': '2', 'c': '3'}, {'a': '4', 'b': '2'}, {
        'a': '1',
        'b': '5',
        'c': '3',
      }),
      {'a': '4', 'b': '5'},
    );
    expect(mergeIndex({}, {'a': '1'}, {'a': '1'}), {'a': '1'});
    expect(mergeIndex({'a': '1'}, {'a': '1'}, {}), isEmpty);
    for (final pair in [('2', '3'), ('', '3'), ('2', '')]) {
      expect(
        () => mergeIndex({'a': '1'}, {if (pair.$1 != '') 'a': pair.$1}, {
          if (pair.$2 != '') 'a': pair.$2,
        }),
        throwsA(isA<CloudIssue>()),
      );
    }
    expect(
      () => mergeIndex({}, {'a': '1'}, {'a': '2'}),
      throwsA(isA<CloudIssue>()),
    );
  });
  test('endpoints and conditional write validators', () {
    expect(
      cloudRoot({'url': 'https://example.org/dav/files/user/'}).path,
      '/dav/files/user/hoshie-app-data/',
    );
    expect(
      cloudRoot({
        'kind': 'S3',
        'url': 'https://example.org:9000',
        'region': 'us-east-1',
        'bucket': 'demo',
      }).toString(),
      'https://example.org:9000/demo/hoshie-app-data/',
    );
    for (final url in [
      'http://example.org',
      'https://x:y@example.org',
      'https://host/?secret=1',
      'https://host/#a',
    ]) {
      expect(() => cloudRoot({'url': url}), throwsA(isA<CloudIssue>()));
    }
    expect(strongTag('"tag"'), isTrue);
    expect(strongTag('W/"tag"'), isFalse);
    expect(strongTag(null), isFalse);
  });
  testWidgets('first run can skip without storage or network', (tester) async {
    final old = language;
    addTearDown(() => language = old);
    var skipped = false;
    language = 2;
    await tester.pumpWidget(
      MaterialApp(
        key: ValueKey(language),
        home: CloudIntro(
          NoDatabase(),
          Directory.systemTemp,
          () => skipped = true,
        ),
      ),
    );
    expect(find.text('Cloud sync'), findsOneWidget);
    expect(
      find.widgetWithText(FilledButton, 'Set up cloud sync'),
      findsOneWidget,
    );
    expect(find.text('Skip for now'), findsOneWidget);
    language = 0;
    await tester.pumpWidget(
      MaterialApp(
        key: ValueKey(language),
        home: CloudIntro(
          NoDatabase(),
          Directory.systemTemp,
          () => skipped = true,
        ),
      ),
    );
    await tester.tap(find.text('暂时跳过'));
    await tester.pump();
    expect(skipped, isTrue);
  });
}
