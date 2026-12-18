import 'dart:io';

import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'editor_test_support.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  for (final locale in [const Locale('ko'), const Locale('ko', 'KR')]) {
    testWidgets(
      'the desktop slash menu is localized for $locale',
      (tester) async {
        final editor = EditorState.blank();
        addTearDown(editor.dispose);
        final keyboard = await mountEditor(tester, editor, locale: locale);
        await replayEditingValue(tester, keyboard, '/');

        final menu = find.byType(SelectionMenuWidget);
        expect(menu, findsOneWidget);
        expect(
          find.descendant(of: menu, matching: find.text('텍스트')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: menu,
            matching: find.text(locale.countryCode == 'KR' ? '제목 1' : '제목1'),
          ),
          findsOneWidget,
        );
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(menu, findsNothing);
        debugPrint('CJK1127 PASS: $locale displays Korean slash menu labels');
      },
      skip: !Platform.isMacOS,
    );
  }
}
