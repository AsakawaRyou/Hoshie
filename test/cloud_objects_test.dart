import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hoshie/cloud_transport.dart';
import 'package:hoshie/main.dart'
    show
        CloudObjects,
        collectCloudObjects,
        cloudIndexFormat,
        backupIdentities,
        Snapshot;

import 'cloud_device.dart' show MemoryRemote;

class _Remote extends MemoryRemote {
  bool offline = false;
  @override
  Future<void> deleteObject(String id) async {
    if (offline) throw const CloudIssue('failed');
    await super.deleteObject(id);
  }
}

void main() {
  final a = cloudHash([1]), b = cloudHash([2]), image = cloudHash([3]);
  final legacy = CloudObjects.read({
    'format': 'Hoshie',
    'index': {'orders_1': a},
    'media': [image, image],
  });
  final next = legacy.advance({b, image});
  final doc = {
    'format': cloudIndexFormat,
    'index': {'orders_1': b},
    'media': [image],
    ...next.fields,
  };
  final published = utf8.encode(jsonEncode(doc));

  test(
    'legacy files survive migration and reused content gets a fresh name',
    () {
      expect(legacy.advance({a, image}).retired, isEmpty);
      expect(next.retired, {a});
      expect(next.names[image], image);
      final reverted = CloudObjects.read(jsonDecode(utf8.decode(published)))
          .advance({a});
      expect(reverted.names[a], isNot(a));
      expect(reverted.retired, {a, image, next.names[b]});
      expect(
        reverted.names.values.toSet().intersection(reverted.retired),
        isEmpty,
      );
    },
  );

  test('refuse live, malformed or missing object names', () {
    for (final patch in [
      {
        'retired': [image],
      },
      {
        'retired': ['../head.json'],
      },
      {
        'objects': {b: next.names[b]},
      },
    ]) {
      expect(
        () => CloudObjects.read({...doc, ...patch}),
        throwsFormatException,
      );
    }
  });

  for (final compatible in [true, false]) {
    test(
      'cleanup rechecks head, retries failure and protects media ($compatible)',
      () async {
        final remote = _Remote();
        await remote.put('obj-$a', [1]);
        await remote.put('obj-$image', [3]);
        await remote.put('head.json', [0]);
        Future<void> collect() =>
            collectCloudObjects(remote, published, compatible);
        await collect();
        expect(remote.objects, contains('obj-$a'));
        await remote.put('head.json', published);
        remote.offline = true;
        await collect();
        expect(remote.objects['head.json']!.bytes, published);
        remote.offline = false;
        await collect();
        expect(remote.objects, isNot(contains('obj-$a')));
        expect(remote.objects, contains('obj-$image'));
        final updated = jsonDecode(
          utf8.decode(remote.objects['head.json']!.bytes),
        );
        expect(CloudObjects.read(updated).retired, isEmpty);
      },
    );
  }

  test('backup identities match exactly and survive JSON round trip', () {
    final Snapshot data = {
      'orders': [
        {'id': 8},
      ],
      'artists': [],
      'options': [],
      'characters': [],
      'artist_events': [
        {'id': 7},
      ],
    };
    final ids = {
      for (final k in [
        'profile_1',
        'preferences_1',
        'orders_8',
        'artist_events_7',
      ])
        k: cloudNonce(),
    };
    expect(backupIdentities(data, jsonDecode(jsonEncode(ids))), ids);
    for (final bad in [
      {...ids}..remove('orders_8'),
      {...ids, 'orders_8': ids['profile_1']},
      {...ids, 'orders_8': 'invalid'},
      {...ids, 'artists_1': cloudNonce()},
    ]) {
      expect(() => backupIdentities(data, bad), throwsFormatException);
    }
  });
}
