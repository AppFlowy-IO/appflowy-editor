import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:appflowy_editor/src/editor/util/platform_extension.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../infra/testable_editor.dart';

void main() {
  testWidgets(
    'macOS keeps only the next Japanese clause marked after conversion',
    (tester) async {
      final editor = tester.editor..addEmptyParagraph();
      await editor.startTesting();
      await editor.updateSelection(Selection.collapsed(Position(path: [0])));

      Future<void> compose(String text, int start) async {
        // The native text input buffer has a leading space for backspace.
        final buffer = ' $text';
        tester.testTextInput.log.clear();
        tester.testTextInput.updateEditingValue(
          TextEditingValue(
            text: buffer,
            selection: TextSelection.collapsed(offset: buffer.length),
            composing: TextRange(start: start + 1, end: buffer.length),
          ),
        );
        await tester.pumpAndSettle();
        expect(editor.nodeAtPath([0])?.delta?.toPlainText(), text);
        expect(
          editor.ime.imeInput.composingTextRange,
          TextRange(start: start, end: text.length),
          reason: 'The confirmed clause must stay outside the marked range.',
        );
        expect(
          tester.testTextInput.log.map((call) => call.method),
          isNot(contains('TextInput.setEditingState')),
        );
      }

      await compose('ごはんたべたい', 0);
      await compose('ご飯たべたい', 'ご飯'.length);
      await compose('ご飯食べたい', 'ご飯'.length);
      tester.testTextInput.enterText(' ご飯食べたい');
      await tester.pumpAndSettle();
      expect(editor.ime.imeInput.composingTextRange, TextRange.empty);
      expect(editor.nodeAtPath([0])?.delta?.toPlainText(), 'ご飯食べたい');
      await editor.dispose();
    },
    skip: !PlatformExtension.isMacOS,
  );
}
