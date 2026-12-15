import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'editor_test_support.dart';

Future<void> verifyWordCount(
  WidgetTester tester, {
  required String text,
  required int wordCount,
  required int selectedLength,
  required int selectedWordCount,
}) async {
  final editor = EditorState.blank();
  addTearDown(editor.dispose);
  final keyboard = await mountEditor(tester, editor);
  final counter = WordCountService(editorState: editor)..register();
  addTearDown(counter.dispose);
  expect(counter.documentCounters, const Counters());

  await replayEditingValue(tester, keyboard, text);
  await tester.pumpAndSettle(const Duration(milliseconds: 400));

  expect(editor.getNodeAtPath([0])!.delta!.toPlainText(), text);
  expect(
    counter.documentCounters,
    Counters(wordCount: wordCount, charCount: text.length),
  );

  final range = editor.updateSelectionWithReason(
    Selection.single(path: [0], startOffset: 0, endOffset: selectedLength),
    reason: SelectionUpdateReason.uiEvent,
  );
  await tester.pump();
  await range;
  await tester.pumpAndSettle(const Duration(milliseconds: 400));
  expect(
    counter.selectionCounters,
    Counters(wordCount: selectedWordCount, charCount: selectedLength),
  );
  debugPrint('CJK773 PASS: document=$wordCount selection=$selectedWordCount');
}
