import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hoshie/cloud_transport.dart';
import 'package:hoshie/main.dart'
    show
        CloudPull,
        acceptsIndexFormat,
        cloudIndexFormat,
        authorizeIndexRebuild,
        confirmIndexRebuild;
import 'package:hoshie/strings.dart' show language;

class _Remote implements CloudStorage {
  int reads = 0;
  CloudFile? head;
  @override
  Future<CloudFile?> read(String key) async {
    expect(key, 'head.json');
    reads++;
    return head;
  }

  @override
  Future<void> put(
    String key,
    List<int> data, {
    String? match,
    bool create = false,
  }) async {
    fail('Authorization must never write data');
  }
}

void main() {
  test('new format and previous index reader', () {
    expect(cloudIndexFormat, 'Hoshie2');
    expect(acceptsIndexFormat('HoshiePre1'), isTrue);
    expect(acceptsIndexFormat('Hoshie'), isTrue);
    expect(acceptsIndexFormat('HoshieStatistics'), isFalse);
    expect(acceptsIndexFormat(null), isFalse);
  });
  test(
    'missing index requires explicit foreground confirmation and a second read',
    () async {
      final remote = _Remote();
      var prompts = 0;
      Future<void> attempt(bool bg, bool answer) => authorizeIndexRebuild(
        remote,
        background: bg,
        canApply: () => true,
        confirm: () async {
          prompts++;
          return answer;
        },
      );
      await expectLater(attempt(true, true), throwsA(isA<CloudIssue>()));
      expect(prompts, 0);
      await expectLater(attempt(false, false), throwsA(isA<CloudIssue>()));
      expect(remote.reads, 0);
      await attempt(false, true);
      expect(remote.reads, 1);
      remote.head = (bytes: <int>[1], tag: null);
      await expectLater(
        attempt(false, true),
        throwsA(isA<CloudIssue>().having((e) => e.code, 'reason', 'changed')),
      );
      expect(remote.reads, 2);
    },
  );
  testWidgets('rebuild dialog offers cancel and explicit approval', (
    tester,
  ) async {
    final old = language;
    addTearDown(() => language = old);
    language = 0;
    bool? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await confirmIndexRebuild(context);
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    for (final answer in [false, true]) {
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.textContaining('head.json'), findsOneWidget);
      await tester.tap(find.text(answer ? '用本机数据重建' : '取消'));
      await tester.pumpAndSettle();
      expect(result, answer);
    }
  });
  testWidgets('pull refresh requires sync and works with a short list', (
    tester,
  ) async {
    var calls = 0;
    for (final enabled in [false, true]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CloudPull(
              enabled: enabled,
              onRefresh: () async {
                calls++;
              },
              child: ListView(children: const [Text('short')]),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byType(RefreshIndicator),
        enabled ? findsOneWidget : findsNothing,
      );
      await tester.drag(find.byType(ListView), const Offset(0, 420));
      await tester.pumpAndSettle();
      expect(calls, enabled ? 1 : 0);
    }
  });
}
