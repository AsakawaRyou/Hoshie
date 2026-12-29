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
  test('HTTP requires opt-in for WebDAV and S3 without weakening URL checks', () {
    for (final base in [dav, s3]) {
      final fields = {
        'url': 'http://example.invalid:8080/dav/',
        'user': 'new',
        'secret': 'new',
      };
      expect(
        () => editedCloudConfig(base, fields),
        throwsA(isA<CloudIssue>().having((e) => e.code, 'code', 'httpDisabled')),
      );
      final saved = editedCloudConfig(base, fields, allowHttp: true);
      final client = RemoteFiles(saved);
      try {
        expect(client.root.scheme, 'http');
        expect(client.root.port, 8080);
        expect(client.root.path, base == dav
            ? '/dav/hoshie-app-data/'
            : '/dav/demo/hoshie-app-data/');
      } finally {
        client.close();
      }
      expect(
        () => editedCloudConfig(base, {'url': fields['url']!}, allowHttp: true),
        throwsA(isA<CloudIssue>().having((e) => e.code, 'code', 'editCredentials')),
      );
      for (final url in [
        'ftp://example.invalid',
        'http://a:b@example.invalid',
        'http://example.invalid/?key=value',
        'http://example.invalid/#fragment',
      ]) {
        expect(
          () => editedCloudConfig(base, {...fields, 'url': url}, allowHttp: true),
          throwsA(isA<CloudIssue>().having((e) => e.code, 'code', 'address')),
        );
      }
    }
  });
  test('optional nested folder follows URL and bucket and can be cleared', () {
    for (final base in [dav, s3]) {
      final edited = editedCloudConfig(base, {'directory': ' /我的 备份//作品/ '});
      expect(edited['directory'], '我的 备份/作品');
      expect(cloudRoot(edited).pathSegments, [
        'dav',
        if (base['kind'] == 'S3') 'demo',
        '我的 备份',
        '作品',
        'hoshie-app-data',
        '',
      ]);
      expect(
        cloudRoot(editedCloudConfig(edited, {'directory': ' '})),
        cloudRoot(base),
      );
      for (final input in [
        '../x',
        'a/./b',
        '%2e%2e/a',
        r'a\b',
        'https://bad.test',
      ]) {
        expect(
          () => editedCloudConfig(base, {'directory': input}),
          throwsA(isA<CloudIssue>()),
        );
      }
    }
  });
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
      'objects': {digest: id},
      'retired': <String>[],
      'media': <String>[],
      'index': {
        for (final k in ['prefs', 'profile', 'currency_order', 'currencies'])
          k: digest,
      },
    };
    expect(editedCloudDataset(file(head)), id);
    for (final data in [
      {...head, 'index': {}},
      {
        ...head,
        'retired': [id],
      },
      {...head, 'dataset': 'bad'},
      {...head, 'objects': []},
    ]) {
      expect(
        () => editedCloudDataset(file(data)),
        throwsA(isA<CloudIssue>().having((e) => e.code, 'code', 'indexInvalid')),
      );
    }
    expect(
      () => editedCloudDataset(file({...head, 'format': 'unknown'})),
      throwsA(isA<CloudIssue>().having((e) => e.code, 'code', 'indexVersion')),
    );
  });
}
