import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:appflowy_editor/src/editor/util/platform_extension.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../infra/testable_editor.dart';

void main() async {
  group('delta input insert - widget test', () {
    testWidgets(
      'retains the first Japanese clause when the composing range advances',
      (tester) async {
        final editor = tester.editor..addEmptyParagraph();
        await editor.startTesting();
        await editor.updateSelection(Selection.collapsed(Position(path: [0])));

        Future<void> sendEditingValue(String text, TextRange composing) async {
          final input = tester.testTextInput;
          input.log.clear();
          input.updateEditingValue(
            TextEditingValue(
              text: ' $text',
              selection: TextSelection.collapsed(offset: text.length + 1),
              composing: composing,
            ),
          );
          await tester.pumpAndSettle();
          expect(editor.nodeAtPath([0])!.delta!.toPlainText(), text);
          expect(
            input.log
                .where((call) => call.method == 'TextInput.setEditingState'),
            isEmpty,
            reason: 'The editor must preserve the composing range from macOS.',
          );
        }

        await sendEditingValue(
          'ごはんたべたい',
          const TextRange(start: 1, end: 8),
        );
        await sendEditingValue(
          'ご飯たべたい',
          const TextRange(start: 3, end: 7),
        );
        await sendEditingValue(
          'ご飯食べたい',
          const TextRange(start: 3, end: 7),
        );
        await sendEditingValue('ご飯食べたい', TextRange.empty);
      },
      skip: !PlatformExtension.isMacOS,
    );

    testWidgets('underlines only the active composing text until commit',
        (tester) async {
      final editor = tester.editor..addParagraph(initialText: 'AB');
      await editor.startTesting();
      await editor.updateSelection(Selection.single(path: [0], startOffset: 1));

      final underline = find.byWidgetPredicate(
        (widget) =>
            widget is CustomPaint &&
            widget.foregroundPainter != null &&
            widget.child is RichText,
      );
      expect(underline, findsNothing);

      final input = editor.ime.imeInput;
      await input.apply([
        const TextEditingDeltaInsertion(
          oldText: ' AB',
          textInserted: 'あいう',
          insertionOffset: 2,
          selection: TextSelection.collapsed(offset: 5),
          composing: TextRange(start: 2, end: 5),
        ),
      ]);
      await tester.pumpAndSettle();
      expect(underline, findsOneWidget);
      final paragraph = tester.renderObject<RenderParagraph>(
        find.descendant(of: underline, matching: find.byType(RichText)),
      );
      final composingBox = paragraph
          .getBoxesForSelection(
            const TextSelection(baseOffset: 1, extentOffset: 4),
          )
          .single;
      final y = composingBox.bottom - 0.5;
      expect(
        underline,
        paints
          ..line(
            p1: Offset(composingBox.left, y),
            p2: Offset(composingBox.right, y),
          ),
      );

      final delta = editor.nodeAtPath([0])!.delta!;
      expect(
        delta.whereType<TextInsert>().any(
              (insert) =>
                  insert.attributes?[AppFlowyRichTextKeys.underline] == true,
            ),
        isFalse,
      );
      await input.apply([
        const TextEditingDeltaNonTextUpdate(
          oldText: ' AあいうB',
          selection: TextSelection.collapsed(offset: 5),
          composing: TextRange.empty,
        ),
      ]);
      await tester.pumpAndSettle();
      expect(underline, findsNothing);
      expect(delta.toPlainText(), 'AあいうB');
      expect(editor.nodeAtPath([0])!.delta, delta);

      await input.apply([
        const TextEditingDeltaNonTextUpdate(
          oldText: ' AあいうB',
          selection: TextSelection.collapsed(offset: 5),
          composing: TextRange(start: 2, end: 5),
        ),
      ]);
      await tester.pumpAndSettle();
      expect(underline, findsOneWidget);

      input.close();
      await tester.pumpAndSettle();
      expect(underline, findsNothing);
      await editor.dispose();
    });

    const text = 'Welcome to AppFlowy Editor 🔥!';

    // Before
    // |Welcome| to AppFlowy Editor 🔥!
    // After
    // |a| to AppFlowy Editor 🔥!
    testWidgets('replace a text in non-collapsed selection', (tester) async {
      final editor = tester.editor
        ..addParagraph(
          initialText: text,
        );
      await editor.startTesting();

      final selection = Selection.single(
        path: [0],
        startOffset: 0,
        endOffset: 'Welcome'.length,
      );
      await editor.updateSelection(selection);
      await editor.ime.typeText('a');

      expect(
        editor.selection,
        Selection.collapsed(Position(path: [0], offset: 1)),
      );
      expect(
        editor.nodeAtPath([0])!.delta!.toPlainText(),
        'a to AppFlowy Editor 🔥!',
      );

      await editor.dispose();
    });

    // Before
    // Welcome| to AppFlowy Editor 🔥!
    // Welcome to AppFlowy Editor 🔥!
    // Welcome| to AppFlowy Editor 🔥!
    // After
    // Welcomea to AppFlowy Editor 🔥!
    testWidgets('replace a text in multi-line selection', (tester) async {
      final editor = tester.editor
        ..addParagraphs(
          3,
          initialText: text,
        );
      await editor.startTesting();

      const welcomeLength = 'Welcome'.length;
      final selection = Selection(
        start: Position(path: [0], offset: welcomeLength),
        end: Position(path: [2], offset: welcomeLength),
      );
      await editor.updateSelection(selection);

      await editor.ime.typeText('a');

      expect(
        editor.selection,
        Selection.collapsed(Position(path: [0], offset: welcomeLength + 1)),
      );
      expect(
        editor.nodeAtPath([0])!.delta!.toPlainText(),
        'Welcomea to AppFlowy Editor 🔥!',
      );

      await editor.dispose();
    });
    // fcitx5 on Linux reports the selection at the start of the preedit while
    // the composing range spans the whole preedit. The second character has to
    // be appended to the preedit, not prepended to it.
    testWidgets('appends composing text at the reported insertion offset',
        (tester) async {
      final editor = tester.editor..addEmptyParagraph();
      await editor.startTesting();
      await editor.updateSelection(Selection.collapsed(Position(path: [0])));

      final imeInput = editor.ime.imeInput;
      // preedit "这":  text = " 这", composing = [1, 2], caret at 1
      await imeInput.apply([
        const TextEditingDeltaInsertion(
          oldText: ' ',
          textInserted: '这',
          insertionOffset: 1,
          selection: TextSelection.collapsed(offset: 1),
          composing: TextRange(start: 1, end: 2),
        ),
      ]);
      await tester.pumpAndSettle();
      expect(editor.nodeAtPath([0])!.delta!.toPlainText(), '这');

      // preedit "这是": text = " 这是", composing = [1, 3], caret still at 1
      await imeInput.apply([
        const TextEditingDeltaInsertion(
          oldText: ' 这',
          textInserted: '是',
          insertionOffset: 2,
          selection: TextSelection.collapsed(offset: 1),
          composing: TextRange(start: 1, end: 3),
        ),
      ]);
      await tester.pumpAndSettle();

      expect(editor.nodeAtPath([0])!.delta!.toPlainText(), '这是');
      await editor.dispose();
    });

    testWidgets('resumes hardware shortcuts when composition ends in place',
        (tester) async {
      final editor = tester.editor..addParagraph(initialText: '删');
      await editor.startTesting();
      await editor.updateSelection(Selection.single(path: [0], startOffset: 1));

      final imeInput = editor.ime.imeInput;
      await imeInput.apply([
        const TextEditingDeltaInsertion(
          oldText: ' 删',
          textInserted: '除',
          insertionOffset: 2,
          selection: TextSelection.collapsed(offset: 3),
          composing: TextRange(start: 2, end: 3),
        ),
      ]);
      await tester.pumpAndSettle();

      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      expect(editor.nodeAtPath([0])!.delta!.toPlainText(), '删除');

      imeInput.clearComposingTextRange();
      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      await tester.pumpAndSettle();
      expect(editor.nodeAtPath([0])!.delta!.toPlainText(), '删');
      await editor.dispose();
    });
  });
}
