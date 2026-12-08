// Run on Android with a Korean 2-Bulsik keyboard configured:
// flutter test integration_test/korean_ime_test.dart -d <device> \
//   --dart-define=RUN_KOREAN_IME_TEST=true
// After CJK755 READY, use the system soft keyboard to tap ㅎ and ㅏ
// four times. This test deliberately leaves Flutter's mock text input off.

import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Android Korean IME preserves composition across four syllables',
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
            appBar: AppBar(title: const Text('Korean IME · #755')),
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
      final node = editor.getNodeAtPath([0])!;
      final selectionUpdate = editor.updateSelectionWithReason(
        Selection.collapsed(Position(path: [0])),
        reason: SelectionUpdateReason.uiEvent,
      );
      await tester.pump();
      await selectionUpdate;
      await SystemChannels.textInput.invokeMethod<void>('TextInput.show');
      final keyboard =
          editor.service.keyboardService! as KeyboardServiceWidgetState;
      expect(keyboard.textInputService.attached, isTrue);
      debugPrint('CJK755 READY: tap ㅎ then ㅏ four times on the Korean IME');

      const expected = ['하', '하하', '하하하', '하하하하'];
      final observed = <String>[];
      String? previousSnapshot;
      final timer = Stopwatch()..start();
      while (timer.elapsed < const Duration(seconds: 60)) {
        await tester.pump(const Duration(milliseconds: 30));
        final text = node.delta!.toPlainText();
        final range = keyboard.textInputService.composingTextRange;
        final snapshot = 'text="$text" composing=$range';
        if (snapshot != previousSnapshot) {
          debugPrint('CJK755 $snapshot');
          previousSnapshot = snapshot;
        }
        if (observed.length < expected.length &&
            text == expected[observed.length] &&
            range != null &&
            range.isValid &&
            !range.isCollapsed) {
          expect(range.isNormalized, isTrue);
          expect(range.end, text.length);
          observed.add(text);
        }
        if (observed.length == expected.length) {
          break;
        }
      }

      expect(
        observed,
        expected,
        reason: 'Each syllable must compose in order.',
      );
      expect(node.delta!.toPlainText(), '하하하하');
      debugPrint('CJK755 PASS: four syllables composed to 하하하하');
    },
    skip: !const bool.fromEnvironment('RUN_KOREAN_IME_TEST'),
    timeout: const Timeout(Duration(seconds: 85)),
  );
}
