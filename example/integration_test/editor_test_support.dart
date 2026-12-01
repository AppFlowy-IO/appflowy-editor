import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

const editorLocalizations = [
  GlobalMaterialLocalizations.delegate,
  GlobalWidgetsLocalizations.delegate,
  GlobalCupertinoLocalizations.delegate,
  AppFlowyEditorLocalizations.delegate,
];

Future<KeyboardServiceWidgetState> mountEditor(
  WidgetTester tester,
  EditorState editor, {
  Locale locale = const Locale('en'),
}) async {
  await tester.pumpWidget(
    MaterialApp(
      locale: locale,
      supportedLocales: [locale],
      localizationsDelegates: editorLocalizations,
      home: Scaffold(
        body: Padding(
          padding: const EdgeInsets.all(24),
          child: AppFlowyEditor(editorState: editor),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  final pending = editor.updateSelectionWithReason(
    Selection.single(path: [0], startOffset: 0),
    reason: SelectionUpdateReason.uiEvent,
  );
  await tester.pump();
  await pending;
  final keyboard =
      editor.service.keyboardService! as KeyboardServiceWidgetState;
  expect(keyboard.textInputService.attached, isTrue);
  return keyboard;
}

// The Editor's non-delta connection sends a leading sentinel space to the IME.
Future<void> replayEditingValue(
  WidgetTester tester,
  KeyboardServiceWidgetState keyboard,
  String text, {
  TextRange composing = TextRange.empty,
}) async {
  keyboard.textInputService.updateEditingValue(
    TextEditingValue(
      text: ' $text',
      selection: TextSelection.collapsed(offset: text.length + 1),
      composing: composing.isValid
          ? TextRange(start: composing.start + 1, end: composing.end + 1)
          : TextRange.empty,
    ),
  );
  await tester.pumpAndSettle();
}
