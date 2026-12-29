import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hoshie/cloud_limits.dart';
import 'package:hoshie/main.dart' show CloudPage, CloudRateForm, cloudRunner;
import 'package:sqflite/sqflite.dart';

class _SettingsDb extends Fake implements Database {}

void main() {
  testWidgets('保存 HTTP 开关后更新地址标签并保留已输入的地址', (tester) async {
    final previous = databaseFactoryOrNull;
    databaseFactoryOrNull = databaseFactorySqflitePlugin;
    addTearDown(() => databaseFactoryOrNull = previous);
    var http = 0;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('com.tekartik.sqflite'),
      (call) async {
        switch (call.method) {
          case 'getDatabasesPath':
            return Directory.systemTemp.path;
          case 'openDatabase':
            return {'id': 1};
          case 'query':
            if (call.arguments['sql'].startsWith('PRAGMA')) {
              return [{'name': 'allow_http'}];
            }
            return [
              {
                'enabled': 1,
                'short_limit': 10,
                'long_limit': 90,
                'allow_http': http,
              },
            ];
          case 'insert':
            http = call.arguments['arguments'].last as int;
            return 1;
        }
        return null;
      },
    );
    await tester.binding.setSurfaceSize(const Size(560, 1500));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(home: CloudPage(_SettingsDb(), Directory.systemTemp)),
    );
    await tester.pumpAndSettle();
    Future<void> toggle() async {
      await tester.tap(find.text('高级设置'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('cloud-allow-http')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
    }

    expect(find.text('现有目录地址（HTTPS）'), findsOneWidget);
    const url = 'https://example.invalid/dav/';
    await tester.enterText(find.byKey(const ValueKey('WebDAV-url')), url);
    await toggle();
    expect(find.text('现有目录地址'), findsOneWidget);
    expect(find.text(url), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, 'S3'));
    await tester.pumpAndSettle();
    expect(find.text('Endpoint'), findsOneWidget);
    await toggle();
    expect(find.text('Endpoint (HTTPS)'), findsOneWidget);

    cloudRunner.config = {
      'kind': 'WebDAV',
      'url': url,
      'folder': 'hoshie-app-data',
      'minutes': '30',
      'user': 'test',
    };
    addTearDown(() => cloudRunner.config = null);
    await tester.pumpWidget(
      MaterialApp(home: CloudPage(_SettingsDb(), Directory.systemTemp)),
    );
    await tester.pumpAndSettle();
    for (final label in ['现有目录地址（HTTPS）', '现有目录地址']) {
      await tester.tap(find.text('编辑连接'));
      await tester.pumpAndSettle();
      expect(find.text(label), findsOneWidget);
      expect(find.text(url), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      if (http == 0) await toggle();
    }
  });

  test('Fresh and existing installations start with limits enabled', () {
    final r = CloudRate.fromRow(null);
    expect(r.allowHttp, isFalse);
    expect([r.enabled, r.one, r.ten], [true, 10, 90]);
    final off = CloudRate.fromRow({
      'enabled': 0,
      'short_limit': 13,
      'long_limit': 150,
    });
    expect([off.enabled, off.one, off.ten], [false, 13, 150]);
    expect(off.allowHttp, isFalse);
    expect(CloudRate.fromRow({
      'enabled': 0,
      'short_limit': 13,
      'long_limit': 150,
      'allow_http': 1,
    }).allowHttp, isTrue);
    expect(cloudWaitMs(List.filled(300, 0), 1, rate: off), 0);
  });
  test('Both windows apply, including the maximum settings', () {
    for (final rate in [
      const CloudRate(one: 30, ten: 250),
      const CloudRate(one: 1, ten: 1),
      const CloudRate(one: 15, ten: 7),
    ]) {
      final times = <int>[];
      var now = 0;
      for (var i = 0; i < 600; i++) {
        now += cloudWaitMs(times, now, rate: rate);
        if (i >= rate.one) {
          expect(now - times[i - rate.one], greaterThanOrEqualTo(1000));
        }
        if (i >= rate.ten) {
          expect(now - times[i - rate.ten], greaterThanOrEqualTo(10000));
        }
        times.add(now);
      }
    }
  });
  test('Custom limits and out of range values', () {
    const rate = CloudRate(one: 30, ten: 250);
    expect(cloudWaitMs(List.filled(29, 0), 0, rate: rate), 0);
    expect(cloudWaitMs(List.filled(30, 0), 0, rate: rate), 1000);
    expect(cloudWaitMs(List.filled(250, 0), 9999, rate: rate), 1);
    for (final r in [
      const CloudRate(one: 0),
      const CloudRate(one: 31),
      const CloudRate(ten: 0),
      const CloudRate(ten: 251),
    ]) {
      expect(() => cloudWaitMs([], 0, rate: r), throwsArgumentError);
    }
  });
  testWidgets('Reject excessive values and allow saving the maxima', (
    tester,
  ) async {
    CloudRate? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push<void>(
                MaterialPageRoute<void>(
                  builder: (_) => CloudRateForm(
                    initial: const CloudRate(),
                    save: (r) async {
                      result = r;
                    },
                  ),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    final fields = find.byType(TextField);
    final save = find.descendant(
      of: find.byType(AppBar),
      matching: find.byType(TextButton),
    );
    expect(
      tester.widget<SwitchListTile>(find.byType(SwitchListTile).first).value,
      isTrue,
    );
    final http = find.byKey(const ValueKey('cloud-allow-http'));
    expect(tester.widget<SwitchListTile>(http).value, isFalse);
    await tester.tap(http);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(http).value, isTrue);
    await tester.enterText(fields.first, '31');
    await tester.pump();
    expect(tester.widget<TextButton>(save).onPressed, isNull);
    await tester.enterText(fields.first, '30');
    await tester.enterText(fields.last, '251');
    await tester.pump();
    expect(tester.widget<TextButton>(save).onPressed, isNull);
    await tester.enterText(fields.last, '250');
    await tester.pump();
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect([result!.one, result!.ten], [30, 250]);
    expect(result!.allowHttp, isTrue);
  });

  testWidgets('HTTP 开关独立于限速，恢复默认值时关闭', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: CloudRateForm(
        initial: const CloudRate(enabled: false, allowHttp: true),
        save: (_) async {},
      ),
    ));
    final http = find.byKey(const ValueKey('cloud-allow-http'));
    expect(tester.widget<SwitchListTile>(http).value, isTrue);
    expect(tester.widget<SwitchListTile>(http).onChanged, isNotNull);
    final reset = find.text('恢复默认值');
    await tester.ensureVisible(reset);
    await tester.tap(reset);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(http).value, isFalse);
  });
}
