import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hoshie/main.dart'
    show
        Home,
        SettingsPage,
        hoshieAutoCheckEnabled,
        hoshieTheme,
        startupUpdateNotice;
import 'package:hoshie/store.dart' show monochrome;
import 'package:sqflite/sqflite.dart' show Database;

class _Db extends Fake implements Database {}

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('启动更新提示可四向滑动关闭，闲置 5 秒后自动关闭 $brightness', (tester) async {
      final theme = hoshieTheme(brightness);
      await tester.pumpWidget(
        MaterialApp(theme: theme, home: const Scaffold()),
      );
      final messenger = ScaffoldMessenger.of(
        tester.element(find.byType(Scaffold)),
      );
      final notice = startupUpdateNotice(theme, 'v1.0.1', () => fail('误触查看更新'));
      for (final offset in const [
        Offset(0, -110),
        Offset(0, 110),
        Offset(-700, 0),
        Offset(700, 0),
      ]) {
        final shown = messenger.showSnackBar(notice);
        await tester.pumpAndSettle();
        await tester.drag(find.byType(SnackBar), offset);
        await tester.pumpAndSettle();
        expect(find.byType(SnackBar), findsNothing);
        expect(await shown.closed, SnackBarClosedReason.swipe);
      }
      final shown = messenger.showSnackBar(notice);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 4));
      expect(find.byType(SnackBar), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
      expect(await shown.closed, SnackBarClosedReason.timeout);
    });
    for (final minimal in [false, true]) {
      testWidgets('启动更新提示在窄屏可读且可点击，$brightness 极简黑白=$minimal', (tester) async {
        final previous = monochrome;
        monochrome = minimal;
        addTearDown(() => monochrome = previous);
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 600);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final theme = hoshieTheme(brightness);
        await tester.pumpWidget(
          MaterialApp(theme: theme, home: const Scaffold()),
        );
        var opened = false;
        final notice = startupUpdateNotice(
          theme,
          'v1.0.1',
          () => opened = true,
        );
        ScaffoldMessenger.of(tester.element(find.byType(Scaffold)))
            .showSnackBar(notice);
        await tester.pumpAndSettle();
        final surface = tester.widget<Material>(
          find
              .descendant(
                of: find.byWidget(notice.content),
                matching: find.byType(Material),
              )
              .first,
        );
        expect(surface.shape, isA<RoundedRectangleBorder>());
        expect(
          surface.color,
          brightness == Brightness.dark
              ? theme.colorScheme.surfaceContainer
              : theme.colorScheme.surfaceContainerHigh,
        );
        expect(notice.duration, const Duration(seconds: 5));
        final text = tester.widget<Text>(find.text('发现新版本 v1.0.1'));
        final action = tester.widget<SnackBarAction>(
          find.byType(SnackBarAction),
        );
        for (final color in [text.style!.color!, action.textColor!]) {
          final fg = color.computeLuminance() + 0.05;
          final bg = surface.color!.computeLuminance() + 0.05;
          final contrast = fg > bg ? fg / bg : bg / fg;
          expect(contrast, greaterThanOrEqualTo(4.5));
        }
        await tester.tap(find.text('查看更新'));
        await tester.pumpAndSettle();
        expect(opened, isTrue);
        expect(find.byType(SnackBar), findsNothing);
      });
    }
  }

  testWidgets(
    '检查更新页在名称上方居中显示应用图标',
    (tester) async {
      FlutterSecureStorage.setMockInitialValues({});
      await tester.pumpWidget(
        MaterialApp(
          home: SettingsPage(Home(_Db(), Directory('.'), 0, () {}, (_) {})),
        ),
      );
      await tester.scrollUntilVisible(find.text('检查更新'), 200);
      await tester.tap(find.text('检查更新'));
      await tester.pumpAndSettle();
      final image = find.byType(Image);
      final title = find.text('Hoshie');
      expect(
        (tester.widget<Image>(image).image as AssetImage).assetName,
        'assets/images/app_icon.png',
      );
      expect(tester.getCenter(image).dx, tester.getCenter(title).dx);
      expect(
        tester.getBottomLeft(image).dy,
        lessThan(tester.getTopLeft(title).dy),
      );
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.windows,
    }),
  );

  test('New installations and unset preferences default to on', () {
    expect(hoshieAutoCheckEnabled(null), isTrue);
  });
  test('Remember explicit choices across upgrades', () {
    expect(hoshieAutoCheckEnabled('0'), isFalse);
    expect(hoshieAutoCheckEnabled('1'), isTrue);
  });
}
