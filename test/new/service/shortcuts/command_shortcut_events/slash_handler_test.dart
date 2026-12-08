import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../infra/testable_editor.dart';

void main() async {
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
  });

  group('slash_handler.dart', () {
    testWidgets('Filters during IME composition and after Chinese commit',
        (tester) async {
      final editor = tester.editor;
      editor.addParagraphs(1, initialText: '');
      await editor.startTesting(locale: const Locale('zh', 'CN'));
      await editor.updateSelection(Selection.single(path: [0], startOffset: 0));
      tester.testTextInput.log.clear();
      await _typeSlash(tester);

      expect(
        tester.testTextInput.log.where(
          (call) =>
              call.method == 'TextInput.setClient' ||
              call.method == 'TextInput.clearClient',
        ),
        isEmpty,
      );
      String paragraphText() =>
          editor.editorState.getNodeAtPath([0])!.delta!.toPlainText();
      Finder menuLabel(String label) => find.descendant(
            of: find.byType(SelectionMenuItemWidget),
            matching: find.text(label),
          );

      expect(paragraphText(), '/');
      expect(find.byType(SelectionMenuWidget), findsOneWidget);
      expect(menuLabel('文本'), findsOneWidget);

      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: ' /b',
          selection: TextSelection.collapsed(offset: 3),
          composing: TextRange(start: 2, end: 3),
        ),
      );
      await tester.pumpAndSettle();
      expect(paragraphText(), '/b');
      expect(menuLabel('文本'), findsNothing);
      expect(find.byType(SelectionMenuItemWidget), findsWidgets);

      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: ' /biaoti',
          selection: TextSelection.collapsed(offset: 8),
          composing: TextRange(start: 2, end: 8),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(SelectionMenuItemWidget), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(paragraphText(), '/biaoti');
      expect(find.byType(SelectionMenuWidget), findsOneWidget);

      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: ' /标题',
          selection: TextSelection.collapsed(offset: 4),
          composing: TextRange(start: 2, end: 4),
        ),
      );
      await tester.pumpAndSettle();
      expect(paragraphText(), '/标题');
      expect(menuLabel('文本'), findsNothing);
      expect(menuLabel('一级标题'), findsOneWidget);

      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: ' /标题',
          selection: TextSelection.collapsed(offset: 4),
        ),
      );
      await tester.pumpAndSettle();
      expect(paragraphText(), '/标题');
      expect(menuLabel('文本'), findsNothing);
      expect(menuLabel('一级标题'), findsOneWidget);
      expect(menuLabel('二级标题'), findsOneWidget);

      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: ' /一级标题',
          selection: TextSelection.collapsed(offset: 6),
        ),
      );
      await tester.pumpAndSettle();
      expect(paragraphText(), '/一级标题');
      expect(menuLabel('一级标题'), findsOneWidget);
      expect(menuLabel('二级标题'), findsNothing);

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byType(SelectionMenuWidget), findsNothing);
      expect(
        editor.editorState.getNodeAtPath([0])!.type,
        HeadingBlockKeys.type,
      );
      expect(paragraphText(), isEmpty);
    });

    testWidgets('Filters English text and closes when backspacing past /',
        (tester) async {
      final editor = tester.editor;
      editor.addParagraphs(1, initialText: '');
      await editor.startTesting();
      await editor.updateSelection(Selection.single(path: [0], startOffset: 0));
      await _typeSlash(tester);

      tester.testTextInput.enterText(' /h1');
      await tester.pumpAndSettle();
      final node = editor.editorState.getNodeAtPath([0])!;
      expect(node.delta!.toPlainText(), '/h1');
      expect(find.text('H1'), findsOneWidget);
      expect(find.text('H2'), findsNothing);

      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      await tester.pumpAndSettle();
      expect(node.delta!.toPlainText(), '/h');
      expect(find.text('H2'), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      await tester.pumpAndSettle();
      expect(node.delta!.toPlainText(), '/');

      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      await tester.pumpAndSettle();
      expect(node.delta!.toPlainText(), isEmpty);
      expect(find.byType(SelectionMenuWidget), findsNothing);
    });

    testWidgets('Presses / to trigger selection menu in 0 index',
        (tester) async {
      const text = 'Welcome to Appflowy 😁';
      const lines = 3;
      final editor = tester.editor;
      editor.addParagraphs(lines, initialText: text);

      await editor.startTesting();
      await editor.updateSelection(Selection.single(path: [1], startOffset: 0));
      await _typeSlash(tester);
      await tester.pumpAndSettle(const Duration(milliseconds: 1000));

      expect(
        find.byType(SelectionMenuWidget, skipOffstage: false),
        findsOneWidget,
      );

      for (final item in singleColumnVisibleMenuItems) {
        expect(find.text(item.name), findsOneWidget);
      }

      await tester.tapAt(Offset.zero);
      await tester.pumpAndSettle(const Duration(milliseconds: 200));
      expect(
        find.byType(SelectionMenuItemWidget, skipOffstage: false),
        findsNothing,
      );
    });

    testWidgets('Presses / to trigger selection menu in not 0 index',
        (tester) async {
      const text = 'Welcome to Appflowy 😁';
      const lines = 3;
      final editor = tester.editor;
      editor.addParagraphs(lines, initialText: text);

      await editor.startTesting();
      await editor.updateSelection(Selection.single(path: [1], startOffset: 5));
      await _typeSlash(tester);

      await tester.pumpAndSettle(const Duration(milliseconds: 1000));

      expect(
        find.byType(SelectionMenuWidget, skipOffstage: false),
        findsOneWidget,
      );

      for (final item in singleColumnVisibleMenuItems) {
        expect(find.text(item.name), findsOneWidget);
      }

      await tester.tapAt(Offset.zero);
      await tester.pumpAndSettle(const Duration(milliseconds: 200));

      expect(
        find.byType(SelectionMenuItemWidget, skipOffstage: false),
        findsNothing,
      );
    });
  });
}

Future<void> _typeSlash(WidgetTester tester) async {
  final input = tester.testTextInput;
  final value = TextEditingValue.fromJSON(input.editingState!);
  input.updateEditingValue(
    TextEditingValue(
      text: value.text
          .replaceRange(value.selection.start, value.selection.end, '/'),
      selection: TextSelection.collapsed(offset: value.selection.start + 1),
    ),
  );
  await tester.pumpAndSettle();
}
