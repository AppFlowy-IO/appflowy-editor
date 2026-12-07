import 'dart:async';

import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../new/infra/testable_editor.dart';
import '../../../test_helper.dart';

void main() {
  Future<void> settleSelection(WidgetTester tester) async {
    // Mobile waits for keyboard geometry before revealing the selection.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
  }

  Future<EditorState> focusParagraphInPortrait(WidgetTester tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 640);
    tester.view.viewInsets = const FakeViewPadding(bottom: 240);
    addTearDown(tester.view.reset);

    final state = EditorState(
      document:
          Document(root: pageNode(children: [paragraphNode(text: 'Note')])),
    );
    await tester.buildAndPump(
      AppFlowyEditor(
        editorState: state,
        autoFocus: true,
        autoScrollTopInset: 44,
        header: const SizedBox(height: 160),
        footer: const SizedBox(height: 400),
      ),
    );
    await settleSelection(tester);
    expect(state.selection, isNotNull);
    expect(state.selectionRects().single.top, greaterThan(95));

    return state;
  }

  Future<void> rotateWithKeyboardOpen(WidgetTester tester) async {
    tester.view.physicalSize = const Size(640, 360);
    tester.view.viewInsets = const FakeViewPadding(bottom: 265);
    await tester.pump();
    await tester.pump();
  }

  testWidgets('rotation reveals the focused caret before the next key',
      (tester) async {
    final state = await focusParagraphInPortrait(tester);
    final selection = state.selection;
    await rotateWithKeyboardOpen(tester);
    final caret = state.selectionRects().single;
    expect(caret.top, greaterThanOrEqualTo(44));
    expect(caret.bottom, lessThanOrEqualTo(95));
    expect(state.selection, selection);
    await settleSelection(tester);
  });

  testWidgets('rotation does not follow the caret of a detached input client',
      (tester) async {
    final state = await focusParagraphInPortrait(tester);
    state.service.keyboardService!.closeKeyboard();
    await rotateWithKeyboardOpen(tester);
    expect(state.selectionRects().single.top, greaterThan(95));
    await settleSelection(tester);
  });

  testWidgets('rotation does not follow a remotely rebased selection',
      (tester) async {
    final state = await focusParagraphInPortrait(tester);
    unawaited(
      state.updateSelectionWithReason(
        Selection.collapsed(Position(path: [0], offset: 2)),
        reason: SelectionUpdateReason.remote,
      ),
    );
    await rotateWithKeyboardOpen(tester);
    expect(state.selectionRects().single.top, greaterThan(95));
    await settleSelection(tester);
  });

  testWidgets(
      'editing a focused paragraph after rotation settles with the keyboard open',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 640);
    tester.view.viewInsets = const FakeViewPadding(bottom: 240);
    addTearDown(tester.view.reset);

    final paragraph = paragraphNode(text: 'Note');
    final state =
        EditorState(document: Document(root: pageNode(children: [paragraph])));
    await tester.buildAndPump(
      AppFlowyEditor(
        editorState: state,
        autoFocus: true,
        header: const SizedBox(height: 30),
        footer: const SizedBox(height: 400),
      ),
    );
    expect(state.autoScrollEdgeOffset, appFlowyEditorAutoScrollEdgeOffset);
    state.selectionService
        .updateSelection(Selection.collapsed(Position(path: [0], offset: 4)));
    await settleSelection(tester);
    final offsets = <double>[];
    state.addScrollViewScrolledListener(() {
      offsets.add(state.scrollableState!.position.pixels);
      // Break an oscillation so this regression fails without hanging the test process.
      if (offsets.length >= 64) {
        state.autoScroller!.stopAutoScroll();
      }
    });
    tester.view.physicalSize = const Size(640, 360);
    tester.view.viewInsets = const FakeViewPadding(bottom: 265);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final ime = MockIMEInput(editorState: state, tester: tester);
    await ime.insertText(' ');
    await settleSelection(tester);
    expect(paragraph.delta!.toPlainText(), 'Note ');
    expect(
      offsets.length,
      lessThanOrEqualTo(2),
      reason: 'Scroll offsets: ${offsets.take(12).toList()}',
    );
    expect(state.selectionRects().single.center.dy, inInclusiveRange(0, 95));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'a far-offscreen caret is brought into view in one selection update',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(640, 640);
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(tester.view.reset);

    final state = EditorState(document: Document.blank(withInitialText: true));
    await tester.buildAndPump(
      AppFlowyEditor(
        editorState: state,
        shrinkWrap: true,
        header: const SizedBox(height: 440),
        footer: const SizedBox(height: 400),
      ),
    );
    state.selectionService
        .updateSelection(Selection.collapsed(Position(path: [0])));
    expect(state.selectionRects().single.center.dy, greaterThan(340));
    await settleSelection(tester);
    expect(state.selectionRects().single.center.dy, inInclusiveRange(0, 340));
  });

  testWidgets('a keyboard covering the editor leaves the scroll position alone',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(640, 360);
    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    addTearDown(tester.view.reset);

    final state = EditorState(document: Document.blank(withInitialText: true));
    await tester.buildAndPump(
      AppFlowyEditor(
        editorState: state,
        shrinkWrap: true,
        autoScrollTopInset: 90,
        footer: const SizedBox(height: 400),
      ),
    );
    var movements = 0;
    state.addScrollViewScrolledListener(() {
      if (++movements >= 64) {
        state.autoScroller!.stopAutoScroll();
      }
    });
    state.selectionService
        .updateSelection(Selection.collapsed(Position(path: [0])));
    await settleSelection(tester);
    expect(movements, 0);
    expect(state.scrollableState!.position.pixels, 0);
  });

  testWidgets('editors with automatic scrolling disabled keep their position',
      (tester) async {
    final state = EditorState(document: Document.blank(withInitialText: true));
    await tester.buildAndPump(
      AppFlowyEditor(
        editorState: state,
        shrinkWrap: true,
        disableAutoScroll: true,
        header: const SizedBox(height: 800),
        footer: const SizedBox(height: 400),
      ),
    );
    state.selectionService
        .updateSelection(Selection.collapsed(Position(path: [0])));
    await settleSelection(tester);
    expect(state.scrollableState!.position.pixels, 0);
  });
}
