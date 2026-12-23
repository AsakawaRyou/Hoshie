import 'package:flutter_test/flutter_test.dart';
import 'package:hoshie/main.dart' show authorizeIndexRebuild;
import 'package:hoshie/cloud_transport.dart';

class _Dav extends RemoteFiles {
  _Dav() : super({'kind': 'WebDAV', 'writeMode': 'compatible'});
  final steps = <String>[];
  bool exists = false;
  bool restored = false;
  bool conflict = false;
  @override
  Future<void> ensureRebuildFolder() async {
    steps.add('folder');
    if (conflict) {
      throw const CloudIssue('davFolder409');
    }
    exists = true;
  }

  @override
  Future<CloudFile?> read(String key) async {
    steps.add(key);
    if (!exists) {
      throw const CloudIssue('HTTP 409');
    }
    return restored ? (bytes: <int>[1], tag: null) : null;
  }
}

void main() {
  late _Dav dav;
  setUp(() {
    dav = _Dav();
  });
  tearDown(() {
    dav.close();
  });
  Future<void> run({bool bg = false, bool agree = true}) =>
      authorizeIndexRebuild(
        dav,
        background: bg,
        canApply: () => true,
        confirm: () async {
          dav.steps.add('ask');
          return agree;
        },
      );
  test('WebDAV recreate folder before index recheck', () async {
    await run();
    expect(dav.steps, ['ask', 'folder', 'head.json']);
  });
  test('Existing folder and missing index', () async {
    dav.exists = true;
    await run();
    expect(dav.steps, ['ask', 'folder', 'head.json']);
  });
  test('No directory creation on cancel or background sync', () async {
    await expectLater(run(bg: true), throwsA(isA<CloudIssue>()));
    await expectLater(run(agree: false), throwsA(isA<CloudIssue>()));
    expect(dav.steps, ['ask']);
  });
  test('Do not overwrite a concurrently restored index', () async {
    dav.restored = true;
    await expectLater(
      run(),
      throwsA(isA<CloudIssue>().having((e) => e.code, 'code', 'changed')),
    );
  });
  test('Parent directory conflict stops rebuild', () async {
    dav.conflict = true;
    await expectLater(
      run(),
      throwsA(isA<CloudIssue>().having((e) => e.code, 'code', 'davFolder409')),
    );
    expect(dav.steps, ['ask', 'folder']);
  });
}
