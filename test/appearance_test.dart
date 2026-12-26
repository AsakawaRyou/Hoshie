import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hoshie/appearance.dart';
import 'package:hoshie/main.dart'
    show
        StylePage,
        Palette,
        hoshieTheme,
        tagColors,
        OrderSortMenu,
        GroupMode,
        OrderGroupMenu,
        DeadlineText;
import 'package:hoshie/store.dart';
import 'package:sqflite/sqflite.dart' show Database, Transaction;

class _StyleDb extends Fake implements Database, Transaction {
  final settings = <String, int>{};
  @override
  dynamic noSuchMethod(Invocation call) {
    final args = call.positionalArguments;
    switch (call.memberName) {
      case #transaction:
        return Function.apply(args.first as Function, [this]);
      case #insert:
        final row = args[1] as RowData;
        settings[row['key'] as String] = row['value'] as int;
        return Future<int>.value(1);
      case #delete:
        settings.remove((call.namedArguments[#whereArgs] as List).single);
        return Future<int>.value(1);
      case #query:
        final key = (call.namedArguments[#whereArgs] as List?)?.first;
        return Future<List<RowData>>.value([
          if (args.first == 'settings' && settings.containsKey(key))
            {'key': key, 'value': settings[key]},
          if (args.first == 'prefs')
            {'id': 1, 'unit': 'CNY', 'seed': 0xffab1234},
        ]);
    }
    return super.noSuchMethod(call);
  }
}

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('交稿安排与约稿列表在黑白主题下保留日期提醒颜色 $brightness', (tester) async {
      addTearDown(() => monochrome = false);
      final now = DateTime.now();
      Future<List<Color?>> colors(bool mono) async {
        monochrome = mono;
        await tester.pumpWidget(
          MaterialApp(
            theme: hoshieTheme(brightness),
            home: Scaffold(
              body: Column(
                children: [
                  for (final brief in [true, false])
                    for (final days in [-1, 0, 3, 4, 7])
                      DeadlineText({
                        'due': dateKey(
                          DateTime(now.year, now.month, now.day + days),
                        ),
                      }, brief: brief),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        return tester
            .widgetList<Text>(
              find.descendant(
                of: find.byType(DeadlineText),
                matching: find.byType(Text),
              ),
            )
            .map((text) => text.style?.color)
            .toList();
      }

      final material = await colors(false);
      expect(material.toSet(), hasLength(3));
      expect(await colors(true), material);
    });
    test('黑白主题保留标签颜色，界面保持灰阶 $brightness', () {
      monochrome = true;
      addTearDown(() => monochrome = false);
      final theme = hoshieTheme(brightness);
      final colors = theme.colorScheme;
      expect(
        colors.surface,
        brightness == Brightness.light ? Colors.white : Colors.black,
      );
      expect(
        colors.onSurface,
        brightness == Brightness.light ? Colors.black : Colors.white,
      );
      expect(colors.onPrimary, colors.surface);
      final tag = tagColors(0xff2266ee, brightness);
      expect(tag.$1.b, greaterThan(tag.$1.r));
      expect(tag.$2.b, greaterThan(tag.$2.r));
      for (final color in [
        colors.primary,
        colors.secondary,
        colors.tertiary,
        colors.error,
        colors.surfaceContainerLow,
        colors.surfaceContainer,
        colors.onSurfaceVariant,
        colors.secondaryContainer,
        colors.onSecondaryContainer,
      ]) {
        expect(color.r, closeTo(color.g, .001));
        expect(color.g, closeTo(color.b, .001));
      }
      expect(colors.secondaryContainer, isNot(colors.onSecondaryContainer));
      expect(theme.navigationBarTheme.indicatorColor, Colors.transparent);
      expect(theme.floatingActionButtonTheme.shape, isA<CircleBorder>());
      expect(
        theme.navigationBarTheme.iconTheme!.resolve({
          WidgetState.selected,
        })!.color,
        colors.onSurface,
      );
    });
  }

  for (final mono in [false, true]) {
    test('底栏选中项加粗 mono=$mono', () {
      final style = hoshieTheme(
        Brightness.light,
        previewMonochrome: mono,
      ).navigationBarTheme.labelTextStyle!;
      expect(
        style.resolve({WidgetState.selected})!.fontWeight,
        FontWeight.bold,
      );
      expect(style.resolve({})!.fontWeight, isNot(FontWeight.bold));
    });
    testWidgets('约稿分组菜单图标、选中项与切换 mono=$mono', (tester) async {
      monochrome = mono;
      addTearDown(() => monochrome = false);
      await tester.binding.setSurfaceSize(const Size(320, 520));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      GroupMode? choice;
      await tester.pumpWidget(
        MaterialApp(
          theme: hoshieTheme(mono ? Brightness.dark : Brightness.light),
          home: Scaffold(
            body: OrderGroupMenu(
              current: GroupMode.platform,
              onSelected: (value) => choice = value,
            ),
          ),
        ),
      );
      await tester.tap(find.text('按平台'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.check_rounded), findsOneWidget);
      expect(find.byIcon(Icons.brush_outlined), findsOneWidget);
      expect(find.byType(PopupMenuDivider), findsOneWidget);
      await tester.tap(find.text('按画师'));
      await tester.pumpAndSettle();
      expect(choice, GroupMode.artist);
      expect(tester.takeException(), isNull);
    });
    testWidgets('小屏日期排序菜单分组、选中和切换 mono=$mono', (tester) async {
      monochrome = mono;
      addTearDown(() => monochrome = false);
      await tester.binding.setSurfaceSize(const Size(320, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      int? choice;
      await tester.pumpWidget(
        MaterialApp(
          theme: hoshieTheme(mono ? Brightness.dark : Brightness.light),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(1.5)),
            child: child!,
          ),
          home: Scaffold(
            body: Align(
              alignment: Alignment.topRight,
              child: OrderSortMenu(
                current: 1,
                onSelected: (index) => choice = index,
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byIcon(Icons.sort));
      await tester.pumpAndSettle();
      expect(find.byType(PopupMenuDivider), findsOneWidget);
      expect(find.byIcon(Icons.check_rounded), findsOneWidget);
      expect(find.byIcon(Icons.arrow_downward_rounded), findsNWidgets(2));
      await tester.tap(find.text('下单日期 · 从旧到新'));
      await tester.pumpAndSettle();
      expect(choice, 2);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('默认 MD3，黑白和深浅色可独立预览保存，重启后恢复并保留主题色', (tester) async {
    final db = _StyleDb();
    await loadConfig(db);
    expect(monochrome, isFalse);
    var mode = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.push<void>(
                context,
                MaterialPageRoute(
                  builder: (_) => StylePage(db, mode, (v) => mode = v),
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    Future<void> tap(String label) async {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    await tap('Open');
    expect(find.byType(Palette), findsOneWidget);
    await tap('极简黑白');
    await tap('暗色');
    expect(monochrome, isFalse);
    expect(find.byType(Palette), findsNothing);
    final preview = Theme.of(tester.element(find.text('显示模式')));
    expect(preview.colorScheme.surface, Colors.black);
    await tap('保存');
    expect(mode, 2);
    expect(db.settings, {'monochrome': 1, 'theme': 2});
    monochrome = false;
    await loadConfig(db);
    expect(monochrome, isTrue);
    expect(seed, 0xffab1234);
    await tap('Open');
    await tap('Material Design 3');
    expect(tester.widget<Palette>(find.byType(Palette)).value, 0xffab1234);
    await tap('保存');
    expect(mode, 2);
    expect(db.settings, {'theme': 2});
    expect(monochrome, isFalse);
  });

  for (final brightness in Brightness.values) {
    testWidgets('极简黑白主题放弃修改使用红色 $brightness', (tester) async {
      monochrome = true;
      addTearDown(() => monochrome = false);
      await tester.pumpWidget(
        MaterialApp(
          theme: hoshieTheme(brightness),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.push<void>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => StylePage(_StyleDb(), 0, (_) {}),
                  ),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      final preview = brightness == Brightness.light
          ? Brightness.dark
          : Brightness.light;
      await tester.tap(find.text(preview == Brightness.dark ? '暗色' : '浅色'));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(
        Theme.of(tester.element(find.byType(AlertDialog))).brightness,
        preview,
      );
      final discard = tester.widget<TextButton>(
        find.widgetWithText(TextButton, '不保存离开'),
      );
      expect(
        discard.style!.foregroundColor!.resolve({}),
        appearanceColors(preview, seed, false).error,
      );
      await tester.tap(find.text('继续编辑'));
      await tester.pumpAndSettle();
      expect(find.byType(StylePage), findsOneWidget);
    });
  }

  testWidgets('小屏大字号能预览两种主题', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(2)),
              child: SizedBox(
                width: 256,
                child: ThemeStylePicker(
                  mono: true,
                  seed: defaultSeed,
                  onChange: (_) {},
                ),
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.text('极简黑白'), findsOneWidget);
    expect(find.text('Material Design 3'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  for (final width in [288.0, 328.0, 380.0]) {
    for (final scale in [1.0, 1.5, 2.0]) {
      testWidgets('外观选项 width=$width scale=$scale', (tester) async {
        int mode = 0;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Center(
                child: MediaQuery(
                  data: MediaQueryData(textScaler: TextScaler.linear(scale)),
                  child: SizedBox(
                    width: width,
                    child: StatefulBuilder(
                      builder: (context, update) => AppearancePicker(
                        mode: mode,
                        onChange: (n) => update(() => mode = n),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        for (final i in [2, 1, 0]) {
          final label = find.text(AppearancePicker.labels[i]);
          await tester.tap(label);
          await tester.pumpAndSettle();
          expect(mode, i);
          expect(tester.widget<Text>(find.text('跟随系统')).maxLines, 1);
          expect(tester.takeException(), isNull);
        }
      });
    }
  }
}
