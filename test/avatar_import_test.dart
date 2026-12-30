import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hoshie/main.dart' show AvatarDraft, imageMB, selectAvatar;

void main() {
  testWidgets('原图超过 10 MB 仍可裁剪，按实际输出的 PNG 判断大小', (tester) async {
    final dir = Directory.systemTemp.createTempSync('hoshie-avatar-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final source = File('${dir.path}/头像 测试.png');
    // Pad after the PNG end marker without changing its decoded pixels.
    File('assets/images/app_icon.png').copySync(source.path);
    source.writeAsBytesSync(Uint8List(10 * imageMB), mode: FileMode.append);
    expect(source.lengthSync(), greaterThan(10 * imageMB));

    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: Text('原页面'))),
    );
    final context = tester.element(find.byType(Scaffold));
    late Future<AvatarDraft?> selection;
    await tester.runAsync(() async {
      final route = ModalRoute.of(context)!;
      selection = selectAvatar(context, droppedPath: source.path);
      for (int i = 0; i < 100 && route.isCurrent; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    });
    Future<void> waitFor(Finder finder) async {
      for (int i = 0; i < 100 && finder.evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(finder, findsOneWidget);
    }

    await waitFor(find.byKey(const ValueKey('crop-canvas')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存'));
    await waitFor(find.text('原页面'));
    await tester.pumpAndSettle();
    expect(find.text('裁剪头像'), findsNothing);
    final result = await tester.runAsync(() => selection);
    expect(result, isNotNull);
    expect(result!.bytes.lengthInBytes, lessThan(3 * imageMB));
    expect(result.bytes.take(4), [137, 80, 78, 71]);
  });

  testWidgets('裁剪后 3 MB 内直接使用，超过 3 MB 可取消或确认，超过 10 MB 拒绝', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    final context = tester.element(find.byType(Scaffold));
    Future<bool> check(int size) =>
        AvatarDraft(Uint8List(size)).confirmSize(context);
    expect(await check(3 * imageMB), isTrue);
    final cancelled = check(3 * imageMB + 1);
    await tester.pumpAndSettle();
    expect(
      find.text('图片超过 3 MB，今后的备份文件及云备份（如启用）可能较大。继续使用吗？'),
      findsOneWidget,
    );
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(await cancelled, isFalse);
    final accepted = check(10 * imageMB);
    await tester.pumpAndSettle();
    await tester.tap(find.text('继续使用'));
    await tester.pumpAndSettle();
    expect(await accepted, isTrue);
    expect(await check(10 * imageMB + 1), isFalse);
    await tester.pumpAndSettle();
    expect(find.text('图片不能超过 10 MB'), findsOneWidget);
  });
}
