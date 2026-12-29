import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hoshie/cloud_transport.dart';
import 'package:hoshie/main.dart'
    show CloudIntro, CloudPage, Details, cloudRunner;
import 'package:hoshie/strings.dart' show language;
import 'package:sqflite/sqflite.dart';

class NoDatabase extends Fake implements Database {}

class _LinkedDb extends NoDatabase {
  @override
  Future<void> execute(String sql, [List<Object?>? arguments]) async {}

  @override
  dynamic noSuchMethod(Invocation call) {
    if (call.memberName == #query) {
      final table = call.positionalArguments.first;
      return Future.value(<Map<String, Object?>>[
        if (table == 'local_dataset') {'generation': 'local'},
        if (table == 'cloud_link')
          {'generation': 'local', 'pair': 'test', 'baseline': '{}'},
      ]);
    }
    return super.noSuchMethod(call);
  }
}

class _StalledClient extends Fake implements HttpClient {
  final pending = Completer<HttpClientRequest>();
  int requests = 0;
  bool closed = false;
  @override
  Duration? connectionTimeout;
  @override
  bool autoUncompress = true;
  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) {
    requests++;
    return pending.future;
  }

  @override
  void close({bool force = false}) => closed = force;
}

void main() {
  testWidgets('HTTP 未获允许时新增连接的测试和验证均不发请求', (tester) async {
    await tester.binding.setSurfaceSize(const Size(560, 1500));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(home: CloudPage(NoDatabase(), Directory.systemTemp)),
    );
    for (final entry in {
      'url': 'http://example.invalid/dav/',
      'user': 'alice',
      'secret': 'test',
    }.entries) {
      await tester.enterText(
        find.byKey(ValueKey('WebDAV-${entry.key}')),
        entry.value,
      );
    }
    final client = _StalledClient();
    for (final action in ['测试连接', '验证并同步']) {
      await HttpOverrides.runZoned(
        () => tester.tap(find.text(action)),
        createHttpClient: (_) => client,
      );
      await tester.pumpAndSettle();
      expect(client.requests, 0);
      expect(find.textContaining('允许 HTTP 连接云同步'), findsOneWidget);
      expect(cloudRunner.config, isNull);
    }
  });

  testWidgets('进入编辑连接会取消无响应的同步，无需等待旧请求超时即可保存', (tester) async {
    final client = _StalledClient();
    final db = _LinkedDb();
    final cfg = {
      'kind': 'WebDAV',
      'url': 'https://example.invalid/dav/',
      'user': 'alice',
      'secret': 'old',
      'folder': 'hoshie-app-data',
      'minutes': '30',
      'pair': 'test',
    };
    cloudRunner.config = cfg;
    addTearDown(() => cloudRunner.config = null);
    await tester.binding.setSurfaceSize(const Size(540, 1100));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(home: CloudPage(db, Directory.systemTemp)),
    );
    final transfer = HttpOverrides.runZoned(
      () => cloudRunner.transfer(db, Directory.systemTemp, cfg, () => true),
      createHttpClient: (_) => client,
    );
    final cancelled = expectLater(
      transfer,
      throwsA(isA<CloudIssue>().having((e) => e.code, 'reason', 'cancelled')),
    );
    await tester.pump();
    expect(client.requests, 1);
    expect(cloudRunner.busy, isTrue);
    await tester.tap(find.text('编辑连接'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(client.closed, isTrue);
    expect(cloudRunner.busy, isFalse);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, '验证并保存'))
          .onPressed,
      isNotNull,
    );
    await cancelled;
    // A late failure from the old server cannot invalidate the edit session.
    client.pending.completeError(const SocketException('offline'));
    await tester.pump();
    expect(client.requests, 1);
    expect(cloudRunner.status, isEmpty);
    await tester.pageBack();
    await tester.pumpAndSettle();
  });

  for (final phase in ['checking', 'syncing', 'connectDav']) {
    testWidgets('云同步期间能编辑连接并返回，禁止并发写入 ($phase)', (tester) async {
      cloudRunner.config = {
        'kind': 'WebDAV',
        'url': 'https://example.invalid/dav/',
        'user': 'alice',
        'secret': 'old',
        'folder': 'hoshie-app-data',
        'minutes': '30',
      };
      cloudRunner.checking = phase == 'checking';
      cloudRunner.busy = !cloudRunner.checking;
      cloudRunner.indexPhase = phase == 'connectDav' ? phase : '';
      addTearDown(() {
        cloudRunner.config = null;
        cloudRunner.checking = false;
        cloudRunner.busy = false;
        cloudRunner.indexPhase = '';
      });
      await tester.binding.setSurfaceSize(const Size(540, 1100));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(MaterialApp(home: const Scaffold()));
      Navigator.of(tester.element(find.byType(Scaffold))).push<void>(
        MaterialPageRoute(
          builder: (_) => CloudPage(NoDatabase(), Directory.systemTemp),
        ),
      );
      Future<void> transition() async {
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump();
      }

      await transition();
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );
      await tester.tap(find.text('编辑连接'));
      await transition();
      final url = find.byKey(const ValueKey('cloud-edit-url'));
      await tester.enterText(url, 'https://new.invalid/');
      expect(find.text('https://new.invalid/'), findsOneWidget);
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );
      await tester.enterText(url, cloudRunner.config!['url']!);
      await tester.pump();
      await tester.pageBack();
      await transition();
      expect(find.byType(CloudPage), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(CloudPage), findsNothing);
    });
  }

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
