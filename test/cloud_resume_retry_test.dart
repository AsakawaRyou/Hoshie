import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hoshie/cloud_transport.dart';
import 'package:hoshie/main.dart' show CloudSyncSurface, cloudRunner;

class _Page extends StatefulWidget {
  const _Page();
  @override
  State<_Page> createState() => _PageState();
}

class _PageState extends State<_Page> with CloudSyncSurface<_Page> {
  @override
  Widget build(BuildContext context) => const Scaffold();
}

class _LostReply implements CloudStorage {
  int writes = 0;
  CloudFile? file;
  final List<int>? afterFailure;
  _LostReply(this.afterFailure);

  @override
  Future<CloudFile?> read(String key) async => file;

  @override
  Future<void> put(String key, List<int> data, {String? match, bool create = false}) async {
    writes++;
    if (writes == 1) {
      if (afterFailure != null) {
        file = (bytes: afterFailure!, tag: '"other"');
      }
      throw TimeoutException('reply lost');
    }
    file = (bytes: data, tag: '"new"');
  }
}

void main() {
  test('initial try plus three retries, with no real delays', () async {
    final delays = <int>[];
    var attempts = 0;
    final result = await retryIndexRequest<int>(() async {
      attempts++;
      if (attempts == 1) throw const SocketException('offline');
      if (attempts == 2) throw TimeoutException('late');
      if (attempts == 3) throw const CloudIssue('HTTP 503');
      return 42;
    }, wait: (d) async { delays.add(d.inMilliseconds); });
    expect(result, 42);
    expect(attempts, 4);
    expect(delays, [500, 800, 1000]);
  });

  for (final code in ['HTTP 401', 'HTTP 403', 'HTTP 407', 'HTTP 409', 'race', 'invalid', 'HTTP 502']) {
    test('retry budget for $code', () async {
      var attempts = 0;
      final error = CloudIssue(code);
      await expectLater(retryIndexRequest<void>(() async {
        attempts++;
        throw error;
      }, wait: (_) async {}), throwsA(same(error)));
      expect(attempts, code == 'HTTP 502' ? 4 : 1);
    });
  }

  for (final compatible in [true, false]) {
    for (final existing in <List<int>?>[null, [1], [2]]) {
      test('lost index reply, compatible=$compatible, stored=$existing', () async {
        final remote = _LostReply(existing);
        var checks = 0;
        final wrapped = IndexCreationStorage(remote, () async {
          checks++;
        }, wait: (_) async {});
        final result = publishCloudIndex(wrapped, 'head.json', null, [1], compatible);
        if (existing?.first == 2) {
          await expectLater(result, throwsA(isA<CloudIssue>().having((e) => e.code, 'code', 'race')));
          expect(remote.file!.bytes, [2]);
        } else {
          await result;
          expect(remote.file!.bytes, [1]);
        }
        expect(remote.writes, existing == null ? 2 : 1);
        expect(checks, 1);
      });
    }
  }

  testWidgets('only visible sync surfaces accept foreground pulls', (tester) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(const MaterialApp(home: _Page()));
    final first = cloudRunner.activeSurface;
    expect(first, isNotNull);
    final nav = Navigator.of(first!);
    nav.push<void>(MaterialPageRoute<void>(builder: (_) => const _Page()));
    await tester.pumpAndSettle();
    final settings = cloudRunner.activeSurface;
    expect(settings, isNotNull);
    expect(settings, isNot(same(first)));
    nav.push<void>(MaterialPageRoute<void>(builder: (_) => const Scaffold()));
    await tester.pumpAndSettle();
    expect(cloudRunner.activeSurface, isNull);
    nav.pop();
    await tester.pumpAndSettle();
    expect(cloudRunner.activeSurface, same(settings));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    expect(cloudRunner.activeSurface, isNull);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(cloudRunner.activeSurface, same(settings));
    nav.pop();
    await tester.pumpAndSettle();
    expect(cloudRunner.activeSurface, same(first));
  });
}
