// From example:
// flutter test integration_test/macos_chinese_ime_arrow_keys_test.dart -d macos
// Add --dart-define=MACOS_CHINESE_IME_LIVE=true for system Pinyin input.
// In live mode, wait for CJK4207 READY, then type wo de and commit 我的.

import 'dart:io';

import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'macOS editing commands resume after Chinese IME commit',
    (tester) async {
      final editor = EditorState.blank(withInitialText: false);
      editor.document.root
        ..insert(paragraphNode(text: '上方段落'))
        ..insert(paragraphNode())
        ..insert(paragraphNode(text: '下方段落'));
      addTearDown(editor.dispose);
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
            AppFlowyEditorLocalizations.delegate,
          ],
          home: Scaffold(
            appBar: AppBar(title: const Text('macOS Chinese IME · #4207')),
            body: Padding(
              padding: const EdgeInsets.all(24),
              child: AppFlowyEditor(editorState: editor),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final selectionUpdate = editor.updateSelectionWithReason(
        Selection.collapsed(Position(path: [1])),
        reason: SelectionUpdateReason.uiEvent,
      );
      await tester.pump();
      await selectionUpdate;

      final keyboard =
          editor.service.keyboardService! as KeyboardServiceWidgetState;
      final input = keyboard.textInputService;
      expect(input.attached, isTrue);
      String text() => editor.getNodeAtPath([1])!.delta!.toPlainText();
      List<String> paragraphs() => editor.document.root.children
          .map((node) => node.delta!.toPlainText())
          .toList();
      bool isComposing() {
        final range = input.composingTextRange;
        return range != null && range.isValid && !range.isCollapsed;
      }

      void log(String phase) {
        final caret = editor.selection?.end;
        debugPrint(
          'CJK4207 $phase paragraphs=${paragraphs()} '
          'composing=${input.composingTextRange} '
          'caret=${caret?.path}:${caret?.offset}',
        );
      }

      if (const bool.fromEnvironment('MACOS_CHINESE_IME_LIVE')) {
        debugPrint(
          'CJK4207 READY: type wo de and commit 我的 with system Pinyin',
        );
        final timer = Stopwatch()..start();
        var sawComposition = false;
        while (timer.elapsed < const Duration(seconds: 60)) {
          await tester.pump(const Duration(milliseconds: 30));
          if (!sawComposition && isComposing()) {
            sawComposition = true;
            log('live preedit');
          }
          if (sawComposition && !isComposing() && text() == '我的') {
            break;
          }
        }
        expect(sawComposition, isTrue);
      } else {
        input.updateEditingValue(
          const TextEditingValue(
            text: ' wo dex',
            selection: TextSelection.collapsed(offset: 7),
            composing: TextRange(start: 1, end: 7),
          ),
        );
        await tester.pumpAndSettle();
        log('replayed preedit');
        expect(isComposing(), isTrue);
        expect(text(), 'wo dex');
        final composingSelection = editor.selection;
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
        await tester.pumpAndSettle();
        expect(editor.selection, composingSelection);

        await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
        await tester.pumpAndSettle();
        expect(editor.selection, composingSelection);
        expect(paragraphs(), ['上方段落', 'wo dex', '下方段落']);

        // The OS IME handles Backspace and returns the shortened preedit.
        input.updateEditingValue(
          const TextEditingValue(
            text: ' wo de',
            selection: TextSelection.collapsed(offset: 6),
            composing: TextRange(start: 1, end: 6),
          ),
        );
        await tester.pumpAndSettle();
        log('IME backspace');
        expect(text(), 'wo de');
        expect(isComposing(), isTrue);

        final confirmationSelection = editor.selection;
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        log('Enter during composition');
        expect(editor.selection, confirmationSelection);
        expect(paragraphs(), ['上方段落', 'wo de', '下方段落']);
        expect(isComposing(), isTrue);

        input.updateEditingValue(
          const TextEditingValue(
            text: ' 我的',
            selection: TextSelection.collapsed(offset: 3),
          ),
        );
        await tester.pumpAndSettle();
      }

      log('committed');
      expect(text(), '我的');
      expect(isComposing(), isFalse);
      expect(editor.selection, Selection.single(path: [1], startOffset: 2));

      Future<void> press(
        LogicalKeyboardKey key,
        List<int> path,
        int? offset,
      ) async {
        await tester.sendKeyEvent(key);
        await tester.pumpAndSettle();
        log(key.debugName ?? 'key');
        expect(editor.selection?.end.path, path);
        expect(editor.selection?.isCollapsed, isTrue);
        if (offset != null) {
          expect(editor.selection?.end.offset, offset);
        }
      }

      await press(LogicalKeyboardKey.arrowLeft, [1], 1);
      await press(LogicalKeyboardKey.arrowRight, [1], 2);
      await press(LogicalKeyboardKey.arrowUp, [0], null);
      await press(LogicalKeyboardKey.arrowDown, [1], null);
      expect(paragraphs(), ['上方段落', '我的', '下方段落']);

      await press(LogicalKeyboardKey.arrowLeft, [1], 1);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      // Outside composition, macOS sends a newline through text input.
      input.updateEditingValue(
        const TextEditingValue(
          text: ' 我\n的',
          selection: TextSelection.collapsed(offset: 3),
        ),
      );
      await tester.pumpAndSettle();
      log('Enter newline after commit');
      expect(paragraphs(), ['上方段落', '我', '的', '下方段落']);
      expect(editor.selection, Selection.single(path: [2], startOffset: 0));

      await press(LogicalKeyboardKey.backspace, [1], 1);
      expect(paragraphs(), ['上方段落', '我的', '下方段落']);

      await press(LogicalKeyboardKey.delete, [1], 1);
      expect(paragraphs(), ['上方段落', '我', '下方段落']);
      expect(isComposing(), isFalse);

      await press(LogicalKeyboardKey.backspace, [1], 0);
      expect(paragraphs(), ['上方段落', '', '下方段落']);
      debugPrint(
        'CJK4207 PASS: arrows, Enter, Delete and Backspace after commit',
      );
    },
    skip: !Platform.isMacOS,
    timeout: const Timeout(Duration(seconds: 90)),
  );
}
