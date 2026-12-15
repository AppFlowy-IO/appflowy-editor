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

      if (reading.isNotEmpty) {
        await _replaceSelection(tester, client, reading, marked: true);
        await tester.pump(const Duration(seconds: 2));
      }
      await _replaceSelection(tester, client, word);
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

  for (final (reading, expected, word) in [
    ('とうきょう', 'とうきょ', '東京'),
    ('shang hai', 'shang ha', '上海'),
    ('서울', '서', '서'),
    ('前𠮷', '前', '前'),
    ('今日ば', '今日', '今日'),
  ]) {
    testWidgets('deleteBackward during $reading preserves the suffix',
        (tester) async {
      final editor = tester.editor
        ..addParagraph(initialText: 'AB旧')
        ..addParagraph(initialText: '稿EF');
      await editor.startTesting();
      final selection = Selection(
        start: Position(path: [0], offset: 2),
        end: Position(path: [1], offset: 1),
      );
      await editor.updateSelection(selection);
      final state = editor.editorState;
      final client = editor.ime.imeInput as TextInputClient;
      await _replaceSelection(tester, client, reading, marked: true);
      client.performSelector('deleteBackward:');
      await tester.pumpAndSettle();
      final marked = client.currentTextEditingValue!;
      await _replaceSelection(tester, client, word);
      expect(
        state.document.root.children.single.delta!.toPlainText(),
        'AB${word}EF',
      );
      expect(marked.composing.textInside(marked.text), expected);
      state.undoManager.undo();
      await tester.pumpAndSettle();
      expect(state.selection, selection);
      expect(
        state.document.root.children.map((n) => n.delta!.toPlainText()),
        ['AB旧', '稿EF'],
      );
      await editor.dispose();
    });
  }

  testWidgets('removing the final marked character leaves the suffix intact',
      (tester) async {
    final editor = tester.editor..addParagraph(initialText: '前後');
    await editor.startTesting();
    await editor.updateSelection(Selection.single(path: [0], startOffset: 1));
    final client = editor.ime.imeInput as TextInputClient;
    await _replaceSelection(tester, client, '𠮷', marked: true);
    client.performSelector('deleteBackward:');
    await tester.pumpAndSettle();
    expect(client.currentTextEditingValue!.composing, TextRange.empty);
    expect(editor.editorState.undoManager.undoStack.isEmpty, isTrue);
    await _replaceSelection(tester, client, '字');
    expect(editor.editorState.document.first!.delta!.toPlainText(), '前字後');
    await editor.dispose();
  });

  for (final (offset, block, localOffset, result) in [
    (0, 0, 2, ['AB新旧', '中', '稿EF']),
    (2, 1, 0, ['AB旧', '新中', '稿EF']),
    (5, 2, 1, ['AB旧', '中', '稿新EF']),
  ]) {
    testWidgets('typing after cancellation keeps the IME caret in block $block',
        (tester) async {
      final editor = tester.editor
        ..addParagraph(initialText: 'AB旧')
        ..addParagraph(initialText: '中')
        ..addParagraph(initialText: '稿EF');
      await editor.startTesting();
      await editor.updateSelection(
        Selection(
          start: Position(path: [0], offset: 2),
          end: Position(path: [2], offset: 1),
        ),
      );
      final state = editor.editorState;
      final client = editor.ime.imeInput as TextInputClient;
      final original = client.currentTextEditingValue!;
      await _replaceSelection(tester, client, 'shang hai', marked: true);
      client.updateEditingValue(
        original.copyWith(
          selection: TextSelection.collapsed(
            offset: original.selection.start + offset,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pumpAndSettle();
      expect(
        state.selection,
        Selection.single(path: [block], startOffset: localOffset),
      );
      await _replaceSelection(tester, client, '新');
      expect(
        state.document.root.children.map((n) => n.delta!.toPlainText()),
        result,
      );
      await editor.dispose();
    });
  }

  for (final breakOnly in [true, false]) {
    testWidgets(
      'cancelling composition restores rich blocks and history '
      '(break only: $breakOnly)',
      (tester) async {
        final editor = tester.editor
          ..addParagraph(initialText: 'BEFORE')
          ..addNode(
            paragraphNode(
              delta: Delta()
                ..insert('AB旧', attributes: {AppFlowyRichTextKeys.bold: true}),
            ),
          )
          ..addParagraph(initialText: '中')
          ..addParagraph(initialText: '稿後');
        await editor.startTesting();
        final state = editor.editorState;
        final history = state.undoManager;
        final client = editor.ime.imeInput as TextInputClient;

        // A cancelled conversion must leave the previous redo available.
        await editor.updateSelection(Selection.collapsed(Position(path: [0])));
        await state.apply(
          state.transaction
            ..insertText(state.document.root.children.first, 0, '!'),
        );
        history.undo();
        await tester.pumpAndSettle();
        expect(history.redoStack.length, 1);
        final document = state.document.toJson();
        final selection = breakOnly
            ? Selection(
                start: Position(path: [1], offset: 3),
                end: Position(path: [2]),
              )
            : Selection(
                start: Position(path: [3], offset: 1),
                end: Position(path: [1], offset: 2),
              );
        await editor.updateSelection(selection);
        final original = client.currentTextEditingValue!;
        final reading = breakOnly ? 'shang hai' : 'とう';
        await _replaceSelection(tester, client, reading, marked: true);
        await tester.pump(const Duration(seconds: 2));
        expect(state.document.root.children.length, breakOnly ? 3 : 2);
        client.updateEditingValue(original);
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pumpAndSettle();
        expect(state.document.toJson(), document);
        expect(state.selection, selection);
        expect(history.undoStack.isEmpty, isTrue);
        expect(history.redoStack.length, 1);
        history.redo();
        await tester.pumpAndSettle();
        expect(
          state.document.root.children.first.delta!.toPlainText(),
          '!BEFORE',
        );
        await editor.dispose();
      },
    );
  }
}

Future<void> _replaceSelection(
  WidgetTester tester,
  TextInputClient client,
  String text, {
  bool marked = false,
}) async {
  final value = client.currentTextEditingValue!;
  final range = value.composing.isValid ? value.composing : value.selection;
  final end = range.start + text.length;
  client.updateEditingValue(
    TextEditingValue(
      text: value.text.replaceRange(range.start, range.end, text),
      selection: TextSelection.collapsed(offset: end),
      composing:
          marked ? TextRange(start: range.start, end: end) : TextRange.empty,
    ),
  );
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pumpAndSettle();
}
