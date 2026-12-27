import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hoshie/main.dart'
    show
        customReminders,
        selectedReminders,
        ReminderPage,
        documents,
        hoshieTheme;
import 'package:hoshie/store.dart';

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('极简黑白提醒日期勾选标记与背景反色 $brightness', (tester) async {
      final previous = monochrome;
      monochrome = true;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      addTearDown(() {
        monochrome = previous;
        messenger.setMockMethodCallHandler(documents, null);
      });
      messenger.setMockMethodCallHandler(
        documents,
        (_) async => {
          'enabled': true,
          'allowed': true,
          'start': true,
          'due': true,
          'startLeads': [1],
          'leads': [14],
          'customLeads': [14],
        },
      );
      final theme = hoshieTheme(brightness);
      await tester.pumpWidget(
        MaterialApp(theme: theme, home: const ReminderPage()),
      );
      await tester.pumpAndSettle();
      for (final key in ['start-lead-1', 'lead-14']) {
        final chip = tester.widget<InputChip>(find.byKey(ValueKey(key)));
        expect(chip.selected, isTrue);
        expect(
          chip.checkmarkColor,
          brightness == Brightness.light ? Colors.white : Colors.black,
        );
        expect(
          chip.checkmarkColor,
          isNot(theme.colorScheme.secondaryContainer),
        );
      }
    });
  }

  test('保留原来的提醒日期，去重并按天数排序', () {
    expect(selectedReminders(null), [0]);
    expect(selectedReminders({'lead': 3}), [3]);
    expect(
      selectedReminders({
        'leads': [7, 0, 3, 7, 1],
      }),
      [0, 1, 3, 7],
    );
    expect(
      selectedReminders({
        'leads': [99, 2, 14, 2, 3650],
      }),
      [2, 14, 99, 3650],
    );
    expect(
      selectedReminders({
        'leads': [-1, 3651, '3'],
      }),
      [0],
    );
    expect(
      customReminders({
        'leads': [0, 7, 14],
        'customLeads': [2, 7, 14, 99],
      }),
      [2, 14, 99],
    );
  });
  test('仅更新内置平台的旧默认色', () {
    const rows = [
      (9, '米画师', 0xffe86c45, 0xfffe6c78),
      (10, '画加', 0xff6a67e9, 0xff08bfd3),
      (11, 'Skeb', 0xff20b79d, 0xff30b195),
      (12, 'Skeb', 0xff20b79d, 0xff30b195),
      (13, 'VGen', 0xff8bbc49, 0xffc2f755),
      (14, 'VGen', 0xff8bbc49, 0xffc2f755),
    ];
    for (final (id, name, oldColor, color) in rows) {
      final RowData row = {
        'category': 'platform',
        'id': id,
        'name': name,
        'tint': oldColor,
      };
      expect(platforms[name], color);
      expect(updatedPlatformTint(row), color);
      expect(updatedPlatformTint({...row, 'tint': 0xff123456}), isNull);
      expect(updatedPlatformTint({...row, 'id': 99}), isNull);
    }
  });
  testWidgets('Reminder filters send all selected days to Android', (
    tester,
  ) async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var days = <int>[0];
    var starts = <int>[1];
    var custom = <int>[];
    messenger.setMockMethodCallHandler(documents, (call) async {
      final values = call.arguments as Map;
      if (values.containsKey('startLeads')) {
        starts = List<int>.from(values['startLeads'] as List);
      }
      if (values.containsKey('leads')) {
        days = List<int>.from(values['leads'] as List);
      }
      if (values.containsKey('customLeads')) {
        custom = List<int>.from(values['customLeads'] as List);
      }
      return <String, Object>{
        'customLeads': custom,
        'enabled': true,
        'start': true,
        'due': true,
        'allowed': true,
        'minutes': 540,
        'leads': days,
        'startLeads': starts,
        'startCustom': <int>[],
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(documents, null));
    await tester.pumpWidget(const MaterialApp(home: ReminderPage()));
    await tester.pumpAndSettle();
    Future<void> toggle(int day) async {
      final chip = find.byKey(ValueKey('lead-$day'));
      await tester.ensureVisible(chip);
      await tester.pumpAndSettle();
      await tester.tap(chip);
      await tester.pumpAndSettle();
    }

    await toggle(3);
    expect(days, [0, 3]);
    await toggle(7);
    expect(days, [0, 3, 7]);
    await toggle(0);
    expect(days, [3, 7]);
    Future<void> press(String key) async {
      final target = find.byKey(ValueKey(key));
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    expect(starts, [1]);
    await press('start-lead-7');
    expect(starts, [1, 7]);
    expect(days, [3, 7]);
    await press('add-lead');
    const input = ValueKey('lead-input');
    await tester.enterText(find.byKey(input), '0');
    await press('save-lead');
    expect(days, [3, 7]);
    await tester.enterText(find.byKey(input), '14');
    await press('save-lead');
    expect(days, [3, 7, 14]);
    expect(custom, [14]);
    final lead = find.byKey(const ValueKey('lead-14'));
    await toggle(14);
    expect(days, [3, 7]);
    expect(custom, [14]);
    expect(tester.widget<InputChip>(lead).selected, isFalse);
    await toggle(14);
    expect(days, [3, 7, 14]);
    tester.widget<InputChip>(lead).onDeleted!();
    await tester.pumpAndSettle();
    expect(custom, isEmpty);
    expect(starts, [1, 7]);
    expect(days, [3, 7]);
    expect(tester.takeException(), isNull);
  });
}
