// From example, with a Japanese keyboard enabled on Android:
// flutter test integration_test/japanese_ime_underline_test.dart -d <device> \
//   --dart-define=RUN_JAPANESE_IME_TEST=true
// Wait for CJK945 READY, type あいうえお without immediately confirming it,
// then commit the same text once CJK945 PREEDIT PASS appears.

import 'dart:io';

import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Japanese IME underlines marked text and clears it on commit',
    (tester) async {
      expect(binding.testTextInput.isRegistered, isFalse);
      final editor = EditorState.blank();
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
            appBar: AppBar(title: const Text('Japanese IME · #945')),
            body: Padding(
              padding: const EdgeInsets.all(24),
              child: AppFlowyEditor(
                editorState: editor,
                editorStyle: const EditorStyle.mobile(),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final selection = editor.updateSelectionWithReason(
        Selection.collapsed(Position(path: [0])),
        reason: SelectionUpdateReason.uiEvent,
      );
      await tester.pump();
      await selection;
      await SystemChannels.textInput.invokeMethod<void>('TextInput.show');

      final keyboard =
          editor.service.keyboardService! as KeyboardServiceWidgetState;
      expect(keyboard.textInputService.attached, isTrue);
      final node = editor.getNodeAtPath([0])!;
      final underline = find.byWidgetPredicate(
        (widget) =>
            widget is CustomPaint &&
            widget.foregroundPainter != null &&
            widget.child is RichText,
      );
      expect(underline, findsNothing);

      const expected = 'あいうえお';
      var observedPreedit = false;
      String? previousSnapshot;
      final timer = Stopwatch()..start();
      debugPrint('CJK945 READY: compose $expected with the Japanese keyboard');
      while (timer.elapsed < const Duration(seconds: 75)) {
        await tester.pump(const Duration(milliseconds: 30));
        final text = node.delta!.toPlainText();
        final range = keyboard.textInputService.composingTextRange;
        final snapshot = 'text="$text" composing=$range '
            'underline=${underline.evaluate().isNotEmpty}';
        if (snapshot != previousSnapshot) {
          debugPrint('CJK945 $snapshot');
          previousSnapshot = snapshot;
        }
        if (text != expected) {
          continue;
        }
        if (!observedPreedit && range != null && !range.isCollapsed) {
          expect(range, const TextRange(start: 0, end: expected.length));
          expect(underline, findsOneWidget);
          final paragraph = tester.renderObject<RenderParagraph>(
            find.descendant(of: underline, matching: find.byType(RichText)),
          );
          final boxes = paragraph.getBoxesForSelection(
            const TextSelection(baseOffset: 0, extentOffset: expected.length),
          );
          expect(boxes, isNotEmpty);
          final box = boxes.first;
          final y = box.bottom - 0.5;
          expect(
            underline,
            paints..line(p1: Offset(box.left, y), p2: Offset(box.right, y)),
          );
          observedPreedit = true;
          debugPrint(
            'CJK945 PREEDIT PASS: underline painted; commit $expected',
          );
        }
        if (observedPreedit && (range == null || range.isCollapsed)) {
          break;
        }
      }

      expect(observedPreedit, isTrue);
      expect(node.delta!.toPlainText(), expected);
      expect(keyboard.composingRangeFor(node), isNull);
      expect(underline, findsNothing);
      expect(
        node.delta!.whereType<TextInsert>().any(
              (insert) =>
                  insert.attributes?[AppFlowyRichTextKeys.underline] == true,
            ),
        isFalse,
      );
      debugPrint(
        'CJK945 PASS: commit cleared the underline and kept $expected',
      );
    },
    skip: !Platform.isAndroid ||
        !const bool.fromEnvironment('RUN_JAPANESE_IME_TEST'),
    timeout: const Timeout(Duration(seconds: 100)),
  );
}
