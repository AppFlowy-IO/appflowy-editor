import 'dart:io';

import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'editor_test_support.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Chinese IME filters the desktop slash menu and selects a result',
    (tester) async {
      final editor = EditorState.blank();
      addTearDown(editor.dispose);
      final keyboard = await mountEditor(
        tester,
        editor,
        locale: const Locale('zh', 'CN'),
      );
      final menu = find.byType(SelectionMenuWidget);
      await replayEditingValue(tester, keyboard, '/');
      expect(menu, findsOneWidget);
      expect(find.text('文本'), findsOneWidget);

      await replayEditingValue(
        tester,
        keyboard,
        '/b',
        composing: const TextRange(start: 1, end: 2),
      );
      expect(menu, findsOneWidget);
      expect(find.text('文本'), findsNothing);
      expect(find.byType(SelectionMenuItemWidget), findsWidgets);
      await replayEditingValue(
        tester,
        keyboard,
        '/biaoti',
        composing: const TextRange(start: 1, end: 7),
      );
      expect(menu, findsOneWidget);
      expect(find.byType(SelectionMenuItemWidget), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(menu, findsOneWidget);

      await replayEditingValue(tester, keyboard, '/标题');
      expect(find.text('一级标题'), findsOneWidget);
      expect(find.text('二级标题'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(menu, findsNothing);
      final node = editor.getNodeAtPath([0])!;
      expect(node.type, HeadingBlockKeys.type);
      expect(node.delta!.toPlainText(), isEmpty);
      debugPrint('CJK1039 PASS: preedit filtered, 标题 committed and selected');
    },
    skip: !Platform.isMacOS,
  );
}
