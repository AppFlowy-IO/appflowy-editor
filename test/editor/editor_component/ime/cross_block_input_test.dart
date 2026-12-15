import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../new/infra/testable_editor.dart';

void main() {
  for (final reverse in [false, true]) {
    testWidgets('IME range covers all selected blocks (reverse: $reverse)',
        (tester) async {
      final editor = tester.editor
        ..addParagraph(initialText: '🍵旧')
        ..addParagraph(initialText: '中')
        ..addParagraph(initialText: '稿後');
      await editor.startTesting();
      final start = Position(path: [0], offset: '🍵'.length);
      final end = Position(path: [2], offset: 1);
      await editor.updateSelection(
        reverse
            ? Selection(start: end, end: start)
            : Selection(start: start, end: end),
      );
      final client = editor.ime.imeInput as TextInputClient;
      final value = client.currentTextEditingValue!;
      expect(value.selection.textInside(value.text), '旧\n中\n稿');
      expect(value.selection.textBefore(value.text), endsWith('🍵'));
      expect(value.selection.textAfter(value.text), '後');
      await editor.dispose();
    });
  }

  for (final (left, right, reading, word) in [
    ('ABC', 'DEF', 'とうきょう', '東京'),
    ('AB', 'CFG', '서', '서울'),
    // The preedit can start with the same character as the selection.
    ('前東', '旧稿後', '東', '東京'),
    ('前は', 'は後', 'はい', '俳句'),
    ('AB', 'CFG', 'pin', '拼音'),
    ('AB', 'CFG', '會', '會'),
    ('🍵A', 'B後', '', '直接'),
  ]) {
    testWidgets('one undo restores the blocks replaced by $word',
        (tester) async {
      final editor = tester.editor
        ..addParagraph(initialText: left)
        ..addParagraph(initialText: right);
      await editor.startTesting();
      final selection = Selection(
        start: Position(path: [0], offset: left.length - 1),
        end: Position(path: [1], offset: 1),
      );
      await editor.updateSelection(selection);
      final client = editor.ime.imeInput as TextInputClient;
      final state = editor.editorState;
      List<String> lines() => state.document.root.children
          .map((n) => n.delta!.toPlainText())
          .toList();

      Future<void> update(String text, {bool marked = false}) async {
        final value = client.currentTextEditingValue!;
        final range =
            value.composing.isValid ? value.composing : value.selection;
        final end = range.start + text.length;
        client.updateEditingValue(
          TextEditingValue(
            text: value.text.replaceRange(range.start, range.end, text),
            selection: TextSelection.collapsed(offset: end),
            composing: marked
                ? TextRange(start: range.start, end: end)
                : TextRange.empty,
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pumpAndSettle();
      }

      if (reading.isNotEmpty) {
        await update(reading, marked: true);
        await tester.pump(const Duration(seconds: 2));
      }
      await update(word);
      final expected =
          left.substring(0, left.length - 1) + word + right.substring(1);
      expect(lines(), [expected]);
      expect(state.selection?.start.offset, left.length - 1 + word.length);
      state.undoManager.undo();
      await tester.pumpAndSettle();
      expect(lines(), [left, right]);
      expect(state.selection, selection);
      state.undoManager.redo();
      await tester.pumpAndSettle();
      expect(lines(), [expected]);
      await editor.dispose();
    });
  }
}
