import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:appflowy_editor/src/editor/editor_component/service/ime/non_delta_input_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../infra/testable_editor.dart';

/// Mirrors the GTK `GtkIMContext` -> `flutter::TextInputModel` flow of the
/// Linux embedder (`shell/platform/linux/fl_text_input_handler.cc`).
///
/// The editor receives the whole editing value (preedit included) on every
/// keystroke, the preedit is marked as the composing region and the commit
/// replaces the preedit with the candidate text.
class LinuxIme {
  LinuxIme(this._text, this._selection);

  String _text;
  TextSelection _selection;
  TextRange _composingRange = TextRange.empty;
  bool _composing = false;

  String get text => _text;

  TextRange get composingRange => _composingRange;

  void preeditStart() {
    _composing = true;
    _composingRange = TextRange.collapsed(_selection.start);
  }

  /// [preedit] is the preedit string, [cursorOffset] the caret offset inside
  /// the preedit string.
  void preeditChanged(String preedit, {int? cursorOffset}) {
    var cursor = cursorOffset ?? preedit.length;
    cursor += _composing ? _composingRange.start : _selection.start;

    final deleteRange =
        _composingRange.isCollapsed ? _selection : _composingRange;
    _text = _text.replaceRange(
      deleteRange.start,
      deleteRange.end,
      preedit,
    );
    _composingRange = TextRange(
      start: _composingRange.start,
      end: _composingRange.start + preedit.length,
    );
    _selection = TextSelection.collapsed(offset: cursor);
  }

  void commit(String text) {
    if (!_selection.isCollapsed) {
      _text = _text.replaceRange(_selection.start, _selection.end, '');
      _selection = TextSelection.collapsed(offset: _selection.start);
    }
    if (_composing) {
      _text = _text.replaceRange(
        _composingRange.start,
        _composingRange.end,
        '',
      );
      _selection = TextSelection.collapsed(offset: _composingRange.start);
      _composingRange = TextRange(
        start: _composingRange.start,
        end: _composingRange.start + text.length,
      );
    }
    final position = _selection.start;
    _text = _text.replaceRange(position, position, text);
    _selection = TextSelection.collapsed(offset: position + text.length);

    // CommitComposing()
    if (!_composingRange.isCollapsed) {
      _composingRange = TextRange.collapsed(_composingRange.end);
    }
  }

  void preeditEnd() {
    _composing = false;
    _composingRange = TextRange.collapsed(0);
  }

  TextEditingValue get value => TextEditingValue(
        text: _text,
        selection: _selection,
        composing:
            _composingRange.isCollapsed ? TextRange.empty : _composingRange,
      );
}

void main() {
  group('linux IME', () {
    Future<LinuxIme> startIme(TestableEditor editor) async {
      final service = editor.ime.imeInput as NonDeltaTextInputService;
      final value = service.currentTextEditingValue!;

      return LinuxIme(value.text, value.selection);
    }

    Future<void> send(
      WidgetTester tester,
      TestableEditor editor,
      LinuxIme ime,
    ) async {
      tester.testTextInput.updateEditingValue(ime.value);
      await tester.pumpAndSettle();
    }

    testWidgets('commits a pinyin candidate', (tester) async {
      final editor = tester.editor..addEmptyParagraph();
      await editor.startTesting();
      await editor.updateSelection(Selection.collapsed(Position(path: [0])));

      final ime = await startIme(editor);
      expect(ime.text, ' ');

      ime.preeditStart();
      ime.preeditChanged('n');
      await send(tester, editor, ime);
      expect(editor.nodeAtPath([0])!.delta!.toPlainText(), 'n');

      ime.preeditChanged('ni');
      await send(tester, editor, ime);
      expect(editor.nodeAtPath([0])!.delta!.toPlainText(), 'ni');

      ime.commit('你好');
      await send(tester, editor, ime);
      expect(editor.nodeAtPath([0])!.delta!.toPlainText(), '你好');
      expect(
        editor.selection,
        Selection.collapsed(Position(path: [0], offset: 2)),
      );

      ime.preeditEnd();
      await send(tester, editor, ime);
      expect(editor.nodeAtPath([0])!.delta!.toPlainText(), '你好');

      await editor.dispose();
    });

    testWidgets('commits a candidate in the middle of a paragraph',
        (tester) async {
      final editor = tester.editor..addParagraph(initialText: 'ab');
      await editor.startTesting();
      await editor.updateSelection(
        Selection.single(path: [0], startOffset: 1),
      );

      final ime = await startIme(editor);
      expect(ime.text, ' ab');

      ime.preeditStart();
      ime.preeditChanged('ni');
      await send(tester, editor, ime);
      expect(editor.nodeAtPath([0])!.delta!.toPlainText(), 'anib');

      ime.commit('你好');
      await send(tester, editor, ime);
      expect(editor.nodeAtPath([0])!.delta!.toPlainText(), 'a你好b');

      await editor.dispose();
    });

    testWidgets('commits several words in a row', (tester) async {
      final editor = tester.editor..addEmptyParagraph();
      await editor.startTesting();
      await editor.updateSelection(Selection.collapsed(Position(path: [0])));

      final ime = await startIme(editor);

      ime.preeditStart();
      ime.preeditChanged('ni');
      await send(tester, editor, ime);
      ime.commit('你好');
      await send(tester, editor, ime);
      expect(editor.nodeAtPath([0])!.delta!.toPlainText(), '你好');

      ime.preeditStart();
      ime.preeditChanged('shi');
      await send(tester, editor, ime);
      ime.commit('世界');
      await send(tester, editor, ime);
      expect(editor.nodeAtPath([0])!.delta!.toPlainText(), '你好世界');

      await editor.dispose();
    });
  });
}
