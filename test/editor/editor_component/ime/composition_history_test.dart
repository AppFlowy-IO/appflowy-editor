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
      selection: TextSelection.collapsed(offset: state.selection!.start.offset),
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
}
