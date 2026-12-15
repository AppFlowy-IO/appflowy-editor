import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:appflowy_editor/src/editor/editor_component/service/ime/delta_input_impl.dart';
import 'package:appflowy_editor/src/editor/editor_component/service/ime/text_diff.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late EditorState state;

  setUp(() {
    state = EditorState(
      document: Document(root: pageNode(children: [paragraphNode()])),
    )..selection = Selection.collapsed(Position(path: [0]));
    addTearDown(state.dispose);
  });

  String text() => state.document.first!.delta!.toPlainText();

  Future<void> edit(String value, {int? composingFrom}) async {
    final oldValue = TextEditingValue(
      text: text(),
      selection: TextSelection(
        baseOffset: state.selection!.start.offset,
        extentOffset: state.selection!.end.offset,
      ),
    );
    final newValue = TextEditingValue(
      text: value,
      selection: TextSelection.collapsed(offset: value.length),
      composing: composingFrom == null
          ? TextRange.empty
          : TextRange(start: composingFrom, end: value.length),
    );
    final delta = getTextEditingDeltas(oldValue, newValue).single;
    switch (delta) {
      case TextEditingDeltaInsertion():
        await onInsert(delta, state, []);

      case TextEditingDeltaReplacement():
        await onReplace(delta, state, []);

      case TextEditingDeltaDeletion():
        await onDelete(delta, state);

      case TextEditingDeltaNonTextUpdate():
        await onNonTextUpdate(delta, state, []);
    }
    expect(text(), value);
  }

  testWidgets('a conversion spans pauses but excludes surrounding typing',
      (tester) async {
    const prefix = '前🦊';
    await edit(prefix);
    for (final spelling in ['に', 'にほ', 'にほん']) {
      await edit('$prefix$spelling', composingFrom: prefix.length);
      await tester.pump(state.minHistoryItemDuration);
    }
    await edit('$prefix日本');
    await edit('$prefix日本!');
    await tester.pump(state.minHistoryItemDuration);
    state.undoManager.undo();
    expect(text(), '$prefix日本');
    state.undoManager.undo();
    expect(text(), prefix);
    expect(state.selection!.start.offset, prefix.length);
    state.undoManager.redo();
    expect(text(), '$prefix日本');
    expect(state.selection!.start.offset, prefix.length + 2);
    state.undoManager.redo();
    expect(text(), '$prefix日本!');
  });

  for (final (reading, candidate) in [
    ('zhong', '中'),
    ('にほん', '日本'),
    ('ㄇㄠ', '貓'),
    ('회의', '회의'),
  ]) {
    testWidgets('undo restores the selected text after converting $reading',
        (tester) async {
      const prefix = '前🦊 ';
      const original = '$prefix舊📌';
      await edit(original);
      await tester.pump(state.minHistoryItemDuration);
      final selection = Selection.single(
        path: [0],
        startOffset: prefix.length,
        endOffset: original.length,
      );
      state.selection = selection;
      await edit(prefix + reading[0], composingFrom: prefix.length);
      await tester.pump(state.minHistoryItemDuration);
      await edit(prefix + reading, composingFrom: prefix.length);
      await tester.pump(state.minHistoryItemDuration);
      await edit(prefix + candidate);

      state.undoManager.undo();
      expect(text(), original);
      expect(state.selection, selection);
      state.undoManager.redo();
      expect(text(), prefix + candidate);
      expect(state.selection!.start.offset, text().length);
    });
  }

  testWidgets('unmarking unchanged text ends the composition', (tester) async {
    await edit('ㅎ', composingFrom: 0);
    await tester.pump(state.minHistoryItemDuration);
    await edit('한', composingFrom: 0);
    await edit('한');
    await edit('한!');
    await tester.pump(state.minHistoryItemDuration);
    state.undoManager.undo();
    expect(text(), '한');
    state.undoManager.undo();
    expect(text(), isEmpty);
    state.undoManager.redo();
    expect(text(), '한');
  });

  testWidgets('cancelling marked text preserves undo and redo', (tester) async {
    await edit('A');
    await tester.pump(state.minHistoryItemDuration);
    await edit('AB');
    await tester.pump(state.minHistoryItemDuration);
    state.undoManager.undo();
    expect(text(), 'A');
    await edit('Ani', composingFrom: 1);
    await tester.pump(state.minHistoryItemDuration);
    await edit('An', composingFrom: 1);
    await edit('A');
    expect(state.undoManager.undoStack.length, 1);
    state.undoManager.redo();
    expect(text(), 'AB');
  });

  testWidgets('consecutive conversions undo one at a time', (tester) async {
    await edit('ni', composingFrom: 0);
    await edit('你');
    await edit('你hao', composingFrom: 1);
    await edit('你好');
    state.undoManager.undo();
    expect(text(), '你');
    state.undoManager.undo();
    expect(text(), isEmpty);
    state.undoManager.redo();
    expect(text(), '你');
    state.undoManager.redo();
    expect(text(), '你好');
  });

  testWidgets('plain typing still follows the normal history timer',
      (tester) async {
    await edit('a');
    await edit('ab');
    await tester.pump(state.minHistoryItemDuration);
    await edit('abc');
    await tester.pump(state.minHistoryItemDuration);
    state.undoManager.undo();
    expect(text(), 'ab');
    state.undoManager.undo();
    expect(text(), isEmpty);
  });

  for (final (action, reading, candidate) in [
    ('converting a reading', 'にほん', '日本'),
    ('expanding a reading', 'し', '仕事'),
    ('cancelling a reading', 'ni', ''),
  ]) {
    testWidgets('keep toggled inline code after $action', (tester) async {
      await edit('前 ');
      state.updateToggledStyle(AppFlowyRichTextKeys.code, true);
      await edit('前 $reading', composingFrom: 2);
      await edit('前 $candidate');
      await edit('前 ${candidate}x');
      await tester.pump(state.minHistoryItemDuration);

      expect(state.document.first!.delta!.toJson(), [
        {'insert': '前 '},
        {
          'insert': '${candidate}x',
          'attributes': {'code': true},
        },
      ]);
      state.selection = Selection.collapsed(Position(path: [0]));
      expect(state.toggledStyle, isEmpty);
    });
  }

  testWidgets('a second conversion keeps code after a candidate preview',
      (tester) async {
    state.updateToggledStyle(AppFlowyRichTextKeys.code, true);
    await edit('zhong', composingFrom: 0);
    await edit('中', composingFrom: 0);
    await edit('中');
    await edit('中wen', composingFrom: 1);
    await edit('中文');

    expect(state.document.first!.delta!.toJson(), [
      {
        'insert': '中文',
        'attributes': {'code': true},
      },
    ]);
  });

  testWidgets('conversion keeps code alongside inherited formatting',
      (tester) async {
    state.updateToggledStyle(AppFlowyRichTextKeys.bold, true);
    await edit('前 ');
    state.updateToggledStyle(AppFlowyRichTextKeys.code, true);
    await edit('前 nihao', composingFrom: 2);
    await edit('前 你好');
    await edit('前 你好x');
    await tester.pump(state.minHistoryItemDuration);

    expect(state.document.first!.delta!.toJson(), [
      {
        'insert': '前 ',
        'attributes': {'bold': true},
      },
      {
        'insert': '你好x',
        'attributes': {'bold': true, 'code': true},
      },
    ]);
  });
}
