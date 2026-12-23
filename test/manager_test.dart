import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hoshie/main.dart'
    show CurrencyManager, ProfileHeader, hoshieRepository;
import 'package:hoshie/store.dart';
import 'package:sqflite/sqflite.dart' show Database;

class _PreferencesDb extends Fake implements Database {
  String? saved;
  @override
  dynamic noSuchMethod(Invocation call) {
    if (call.memberName == #update &&
        call.positionalArguments.first == 'prefs') {
      saved = (call.positionalArguments[1] as Map)['unit'] as String;
      return Future<int>.value(1);
    }
    return super.noSuchMethod(call);
  }
}

void main() {
  testWidgets('Currency management keeps selection and sorting on one screen', (
    tester,
  ) async {
    final db = _PreferencesDb();
    final before = unit;
    addTearDown(() {
      unit = before;
    });
    unit = 'CNY';
    await tester.pumpWidget(MaterialApp(home: CurrencyManager(db)));
    await tester.pumpAndSettle();
    expect(find.byType(FloatingActionButton), findsOneWidget);
    expect(find.byType(ReorderableListView), findsOneWidget);
    await tester.tap(find.text('JPY'));
    await tester.pumpAndSettle();
    expect(find.text('CNY → JPY'), findsOneWidget);
    expect(db.saved, isNull);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(unit, 'CNY');
    expect(db.saved, isNull);
    await tester.tap(find.text('CNY'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    await tester.tap(find.text('JPY'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(db.saved, isNull);
    expect(unit, 'CNY');
    await tester.tap(find.text('JPY'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确认切换'));
    await tester.pumpAndSettle();
    expect(db.saved, 'JPY');
    expect(unit, 'JPY');
    expect(find.byType(CurrencyManager), findsOneWidget);
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    expect(find.byType(TextFormField), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Nickname starts by the top of the avatar', (tester) async {
    bool tapped = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 300,
              child: ProfileHeader(
                Directory('.'),
                'Eirlys',
                '',
                () => tapped = true,
              ),
            ),
          ),
        ),
      ),
    );
    final avatarRect = tester.getRect(find.byType(CircleAvatar));
    final labelRect = tester.getRect(
      find.byKey(const ValueKey('profile-name')),
    );
    expect(labelRect.left, closeTo(avatarRect.right + 14, 0.5));
    expect(labelRect.top, closeTo(avatarRect.top, 0.5));
    await tester.tap(find.text('Eirlys'));
    await tester.pumpAndSettle();
    expect(tapped, isTrue);
    expect(tester.takeException(), isNull);
  });
  test('Repository destination', () {
    expect(hoshieRepository, 'https://github.com/AsakawaRyou/Hoshie');
  });
}
