import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../test_helper.dart';

void main() {
  for (final confirm in [LogicalKeyboardKey.space, LogicalKeyboardKey.enter]) {
    final key = confirm == LogicalKeyboardKey.space ? 'Space' : 'Enter';
    for (final atStart in [true, false]) {
      final edge = atStart ? 'start' : 'end';
      testWidgets(
        'Linux Unicode input with $key and the caret at the $edge',
        (tester) async {
          const original = 'test123';
          final document = Document.blank()
            ..insert([0], [paragraphNode(text: original)]);
          final editor = EditorState(document: document);
          addTearDown(() async {
            await tester.pumpWidget(const SizedBox.shrink());
            editor.dispose();
          });
          await tester.buildAndPump(AppFlowyEditor(editorState: editor));
          editor.selection = Selection.collapsed(
            Position(path: [0], offset: original.length),
          );
          await tester.pumpAndSettle();

          String line() => document.root.children.single.delta!.toPlainText();
          final input = tester.testTextInput;
          // The platform buffer can include a leading spacer owned by the IME.
          final prefix = input.editingState!['text'] as String;
          expect(prefix, endsWith(original));

          await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
          await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
          await tester.sendKeyEvent(LogicalKeyboardKey.keyU);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
          await tester.pump();
          expect(line(), original);

          // Fcitx can leave the caret at the start of the preedit while
          // appending each new digit at its end.
          for (final code in ['u', 'u3', 'u30', 'u30a', 'u30ad']) {
            final value = prefix + code;
            input.updateEditingValue(
              TextEditingValue(
                text: value,
                selection: TextSelection.collapsed(
                  offset: atStart ? prefix.length : value.length,
                ),
                composing: TextRange(start: prefix.length, end: value.length),
              ),
            );
            await tester.pumpAndSettle();
            expect(
              line(),
              '$original$code',
              reason: 'Unicode composition changed the order of the digits',
            );
          }

          await tester.sendKeyEvent(confirm);
          input.updateEditingValue(
            TextEditingValue(
              text: '$prefixキ',
              selection: TextSelection.collapsed(offset: prefix.length + 1),
            ),
          );
          await tester.pumpAndSettle();
          expect(line(), '$originalキ');
          expect(editor.selection!.start.offset, original.length + 1);

          await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
          await tester.pumpAndSettle();
          expect(line(), original);
          for (var i = 0; i < original.length; i++) {
            await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
            await tester.pumpAndSettle();
          }
          expect(line(), isEmpty);
        },
        variant: TargetPlatformVariant.only(TargetPlatform.linux),
        retry: 0,
      );
    }
  }
}
