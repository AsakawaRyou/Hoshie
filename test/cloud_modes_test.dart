import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hoshie/cloud_transport.dart';
import 'package:hoshie/main.dart' show CloudPage;
import 'package:sqflite/sqflite.dart' show Database;

class _EmptyDb extends Fake implements Database {}

class _Store implements CloudStorage {
  bool tags = true, ignoreCreate = false, ignoreMatch = false, corrupt = false;
  int writes = 0, conditional = 0;
  CloudFile? value;
  @override
  Future<CloudFile?> read(String key) async => value;
  @override
  Future<void> put(
    String key,
    List<int> data, {
    String? match,
    bool create = false,
  }) async {
    if (match != null || create) {
      conditional++;
    }
    if (create && !ignoreCreate && value != null) {
      throw const CloudIssue('race');
    }
    if (match != null && !ignoreMatch && match != value?.tag) {
      throw const CloudIssue('race');
    }
    writes++;
    value = (
      bytes: corrupt ? <int>[99] : List<int>.of(data),
      tag: tags ? '"v$writes"' : null,
    );
  }
}

Matcher _fails(String code) =>
    throwsA(isA<CloudIssue>().having((e) => e.code, 'code', code));

void main() {
  test('existing connections default to standard', () {
    expect(usesCompatibility({}), isFalse);
    expect(usesCompatibility({'writeMode': 'unknown'}), isFalse);
    expect(usesCompatibility({'writeMode': 'compatible'}), isTrue);
  });
  test(
    'standard detects ignored conditional headers and absent ETags',
    () async {
      for (final failure in ['ok', 'etag', 'createCheck', 'matchCheck']) {
        final s = _Store();
        s.tags = failure != 'etag';
        s.ignoreCreate = failure == 'createCheck';
        s.ignoreMatch = failure == 'matchCheck';
        await s.put('probe', [42], create: true);
        final result = verifyCloudProbe(s, 'probe', false);
        if (failure == 'ok') {
          await result;
        } else {
          await expectLater(result, _fails(failure));
        }
      }
    },
  );
  test('standard rejects stale versions and weak tags', () async {
    final s = _Store();
    await s.put('head', [1]);
    final before = s.value;
    await s.put('head', [2]);
    await expectLater(
      publishCloudIndex(s, 'head', before, [3], false),
      _fails('race'),
    );
    await expectLater(
      publishCloudIndex(s, 'head', (bytes: [2], tag: 'W/"v2"'), [3], false),
      _fails('etag'),
    );
    expect(s.value!.bytes, [2]);
  });
  test(
    'compatibility works without ETag and never sends conditional headers',
    () async {
      final s = _Store()..tags = false;
      await s.put('probe', [42]);
      await verifyCloudProbe(s, 'probe', true);
      s.value = null;
      await publishCloudIndex(s, 'head', null, [1], true);
      await publishCloudIndex(s, 'head', s.value, [2], true);
      expect(s.value!.bytes, [2]);
      expect(s.conditional, 0);
    },
  );
  test(
    'compatible index detects creation, deletion and edits before PUT',
    () async {
      final s = _Store()..tags = false;
      await s.put('head', [1]);
      final original = s.value;
      await expectLater(
        publishCloudIndex(s, 'head', null, [2], true),
        _fails('race'),
      );
      await s.put('head', [3]);
      await expectLater(
        publishCloudIndex(s, 'head', original, [2], true),
        _fails('race'),
      );
      s.value = null;
      await expectLater(
        publishCloudIndex(s, 'head', original, [2], true),
        _fails('race'),
      );
      expect(s.writes, 2);
    },
  );
  test('post-write index mismatch does not report success', () async {
    final s = _Store()..corrupt = true;
    await expectLater(
      publishCloudIndex(s, 'head', null, [1], true),
      _fails('verifyIndex'),
    );
  });
  test('compatible objects are deduplicated and verified', () async {
    final s = _Store()..tags = false;
    final id = cloudHash([1]);
    await putCloudObject(s, id, [1], true);
    await putCloudObject(s, id, [1], true);
    expect(s.writes, 1);
    expect(s.conditional, 0);
    await expectLater(
      putCloudObject(s, cloudHash([2]), [2], true),
      _fails('objectMismatch'),
    );
    await expectLater(putCloudObject(s, id, [2], true), _fails('localChanged'));
    s.value = null;
    s.corrupt = true;
    await expectLater(putCloudObject(s, id, [1], true), _fails('readback'));
  });
  testWidgets(
    'both services offer either mode without making a network request',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(520, 1500));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(home: CloudPage(_EmptyDb(), Directory.systemTemp)),
      );
      final standard = find.byKey(const ValueKey('cloud-mode-standard'));
      final compatible = find.byKey(const ValueKey('cloud-mode-compatible'));
      for (final name in ['WebDAV', 'S3']) {
        if (name == 'S3') {
          await tester.tap(find.widgetWithText(ChoiceChip, name));
          await tester.pumpAndSettle();
        }
        expect(tester.widget<ChoiceChip>(standard).selected, isTrue);
        await tester.tap(compatible);
        await tester.pumpAndSettle();
        expect(tester.widget<ChoiceChip>(compatible).selected, isTrue);
        await tester.tap(standard);
        await tester.pumpAndSettle();
        expect(tester.widget<ChoiceChip>(standard).selected, isTrue);
      }
    },
  );
}
