import 'dart:io';

import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'editor_test_support.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'macOS Japanese conversion preserves both clauses',
    (tester) async {
      final editor = EditorState.blank();
      addTearDown(editor.dispose);
      final keyboard = await mountEditor(tester, editor);
      final input = keyboard.textInputService;

      Future<void> check(String text, TextRange composing) async {
        await replayEditingValue(tester, keyboard, text, composing: composing);
        expect(editor.getNodeAtPath([0])!.delta!.toPlainText(), text);
        expect(input.composingTextRange, composing);
        debugPrint('CJK8180 text="$text" composing=$composing');
      }

      await check('ごはんたべたい', const TextRange(start: 0, end: 7));
      await check('ご飯たべたい', const TextRange(start: 2, end: 6));
      await check('ご飯食べたい', const TextRange(start: 2, end: 6));
      await check('ご飯食べたい', TextRange.empty);
      debugPrint('CJK8180 PASS: both converted clauses survived commit');
    },
    skip: !Platform.isMacOS,
  );
}
