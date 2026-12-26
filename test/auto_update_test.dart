import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hoshie/main.dart'
    show Home, SettingsPage, hoshieAutoCheckEnabled;
import 'package:sqflite/sqflite.dart' show Database;

class _Db extends Fake implements Database {}

void main() {
  testWidgets('Android 检查更新页在名称上方居中显示应用图标', (tester) async {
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
      'android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png',
    );
    expect(tester.getCenter(image).dx, tester.getCenter(title).dx);
    expect(
      tester.getBottomLeft(image).dy,
      lessThan(tester.getTopLeft(title).dy),
    );
  });

  test('New installations and unset preferences default to on', () {
    expect(hoshieAutoCheckEnabled(null), isTrue);
  });
  test('Remember explicit choices across upgrades', () {
    expect(hoshieAutoCheckEnabled('0'), isFalse);
    expect(hoshieAutoCheckEnabled('1'), isTrue);
  });
}
