import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hoshie/cloud_transport.dart';
import 'package:hoshie/main.dart'
    show editedCloudConfig, editedCloudDataset, cloudIndexFormat;

void main() {
  const dav = {
    'kind': 'WebDAV',
    'url': 'https://example.invalid/dav/',
    'user': 'alice',
    'secret': 'old',
    'folder': 'hoshie-app-data',
    'pair': 'original',
    'minutes': '60',
    'writeMode': 'compatible',
  };
  final s3 = {...dav, 'kind': 'S3', 'bucket': 'demo', 'region': 'auto'};
  test(
    'WebDAV password rotation retains pairing and does not mutate old config',
    () {
      final c = editedCloudConfig(dav, {
        'secret': ' new ',
        'minutes': '0',
        'pair': 'other',
      });
      expect(c, {...dav, 'secret': ' new '});
      expect(dav['secret'], 'old');
    },
  );
  test('WebDAV login rename can keep the password on the same server', () {
    expect(editedCloudConfig(dav, {'user': ' bob ', 'secret': ''}), {
      ...dav,
      'user': 'bob',
    });
    expect(
      () => editedCloudConfig(dav, {'user': ''}),
      throwsA(isA<CloudIssue>()),
    );
  });
  test('S3 keys are retained if blank, and can be rotated', () {
    expect(editedCloudConfig(s3, {'user': '', 'secret': ''}), s3);
    expect(
      editedCloudConfig(s3, {
        'user': 'key',
        'secret': 'new',
        'region': 'us-west-2',
        'bucket': 'bucket2',
      }),
      {
        ...s3,
        'user': 'key',
        'secret': 'new',
        'region': 'us-west-2',
        'bucket': 'bucket2',
      },
    );
  });
  test('Do not forward stored secrets to another URL', () {
    const url = 'https://new.invalid/';
    for (final c in [dav, s3]) {
      expect(
        () => editedCloudConfig(c, {'url': url}),
        throwsA(isA<CloudIssue>()),
      );
    }
    expect(
      () => editedCloudConfig(s3, {'url': url, 'secret': 'new'}),
      throwsA(isA<CloudIssue>()),
    );
    expect(
      editedCloudConfig(s3, {
        'url': url,
        'secret': 'new',
        'user': 'key',
      })['url'],
      url,
    );
  });
  test('Invalid address, bucket and region are rejected', () {
    for (final changes in [
      {'url': 'http://example.invalid', 'user': 'new', 'secret': 'new'},
      {'bucket': 'Bad Bucket'},
      {'region': ''},
    ]) {
      expect(() => editedCloudConfig(s3, changes), throwsA(isA<CloudIssue>()));
    }
  });
  test('Distinguish missing, invalid and valid indexes', () {
    expect(editedCloudDataset(null), isNull);
    CloudFile file(Object o) => (bytes: utf8.encode(jsonEncode(o)), tag: null);
    final id = List.filled(32, 'a').join();
    final digest = List.filled(64, 'b').join();
    final head = {
      'format': cloudIndexFormat,
      'dataset': id,
      'index': {
        for (final k in ['prefs', 'profile', 'currency_order', 'currencies'])
          k: digest,
      },
    };
    expect(editedCloudDataset(file(head)), id);
    for (final data in [
      {...head, 'index': {}},
      {...head, 'format': 'unknown'},
      {...head, 'dataset': 'bad'},
    ]) {
      expect(() => editedCloudDataset(file(data)), throwsA(isA<CloudIssue>()));
    }
  });
}
