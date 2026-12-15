import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'editor_test_support.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  Future<void> checkRedo(
    WidgetTester tester,
    EditorState editor,
    String expected,
  ) async {
    editor.undoManager.redo();
    await tester.pumpAndSettle();
    // The mobile scroll service waits for keyboard geometry after selection.
    await tester.pump(const Duration(milliseconds: 250));
    expect(editor.document.first!.delta!.toPlainText(), expected);
  }

  // Run on iOS or Android to exercise the native mobile input path.
  for (final (reading, candidate) in [('にほん', '日本'), ('회의', '회의')]) {
    testWidgets('one undo removes the entire conversion to $candidate',
        (tester) async {
      final editor = EditorState.blank();
      addTearDown(editor.dispose);
      final keyboard = await mountEditor(tester, editor);
      for (final text in [reading[0], reading]) {
        await replayEditingValue(
          tester,
          keyboard,
          text,
          composing: TextRange(start: 0, end: text.length),
        );
        await tester.pump(editor.minHistoryItemDuration);
        expect(editor.document.first!.delta!.toPlainText(), text);
      }
      await replayEditingValue(tester, keyboard, candidate);
      editor.undoManager.undo();
      await tester.pumpAndSettle();
      expect(editor.document.first!.delta!.toPlainText(), isEmpty);
      await checkRedo(tester, editor, candidate);
    });
  }

  testWidgets('cancelling a paused composition preserves redo', (tester) async {
    final editor = EditorState.blank();
    addTearDown(editor.dispose);
    final keyboard = await mountEditor(tester, editor);
    await replayEditingValue(tester, keyboard, '朝');
    editor.undoManager.undo();
    await tester.pumpAndSettle();
    await replayEditingValue(
      tester,
      keyboard,
      'zhong',
      composing: const TextRange(start: 0, end: 5),
    );
    await tester.pump(editor.minHistoryItemDuration);
    expect(editor.document.first!.delta!.toPlainText(), 'zhong');
    await replayEditingValue(tester, keyboard, '');
    expect(editor.document.first!.delta!.toPlainText(), isEmpty);
    await checkRedo(tester, editor, '朝');
  });
}
