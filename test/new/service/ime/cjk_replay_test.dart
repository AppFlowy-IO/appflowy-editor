import 'dart:async';

import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:appflowy_editor/src/editor/editor_component/service/ime/non_delta_input_service.dart';
import 'package:appflowy_editor/src/editor/util/platform_extension.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../infra/cjk_recording.dart';
import '../../infra/testable_editor.dart';

void main() {
  if (CjkRecording.enabled) {
    setUpAll(CjkRecording.loadFonts);
  }

  _compositionTests();
  _remoteCompositionTests();
  _menuTests();
  _underlineTests();
  _wordCountTests();
  _selectionTimingTest();
  _compositionTransitions();
  _menuTransitions();
  _insertionAndMenuBoundaries();
}

void _remoteCompositionTests() {
  final platformOwnsComposition =
      PlatformExtension.isWindows || PlatformExtension.isLinux;

  for (final commit in [true, false]) {
    _replay(
      commit ? 'remote-commit' : 'remote-cancel',
      'Remote prefix before IME ${commit ? "commit" : "cancel"}',
      'Only the local marked text can be replaced.',
      (r) async {
        await r.edit('明天开回', start: 2);
        final native = r.input.currentTextEditingValue!;
        final messages = r.tester.testTextInput.log..clear();
        final state = r.editor.editorState;
        final remote = state.transaction..insertText(r.node, 0, '乙云图｜');
        await state.apply(remote, isRemote: true);
        // The host restores the caret after applying the remote transaction.
        state.selection = Selection.single(path: [0], startOffset: 8);
        await r.tester.pumpAndSettle();
        final local = r.input.currentTextEditingValue!;
        expect(local.text, ' 乙云图｜明天开回');
        expect(local.composing, const TextRange(start: 7, end: 9));
        final updates = messages.where(
          (call) => call.method == 'TextInput.setEditingState',
        );
        expect(updates.isEmpty, platformOwnsComposition);
        final sent = updates.isEmpty
            ? native
            : TextEditingValue.fromJSON(
                Map<String, dynamic>.from(updates.last.arguments as Map),
              );
        expect(
          r.keyboard.composingRangeFor(r.node),
          const TextRange(start: 6, end: 8),
        );
        final next = sent.text.replaceRange(
          sent.composing.start,
          sent.composing.end,
          commit ? '开会' : '',
        );
        await r.edit(next.substring(1));
        expect(r.text, commit ? '乙云图｜明天开会' : '乙云图｜明天');
        expect(r.marked, isFalse);
        expect(r.input.currentTextEditingValue!.text, ' ${r.text}');
        if (platformOwnsComposition) {
          expect(r.tester.testTextInput.editingState!['text'], ' ${r.text}');
        }
      },
      initial: '明天',
      offset: 2,
    );
  }

  _replay(
    'remote-overlap',
    'Remote deletion in the marked text',
    'Stop marking the region when a remote edit changes its content.',
    (r) async {
      await r.edit('明日当協', start: 2);
      final state = r.editor.editorState;
      final remote = state.transaction..deleteText(r.node, 2, 1);
      await state.apply(remote, isRemote: true);
      state.selection = Selection.single(path: [0], startOffset: 3);
      await r.tester.pumpAndSettle();
      expect(r.keyboard.composingRangeFor(r.node), isNull);
      expect(r.input.currentTextEditingValue!.composing, TextRange.empty);
      expect(r.text, '明日協');
    },
    initial: '明日',
    offset: 2,
  );

  _replay(
    'remote-suffix',
    'Remote insertion immediately after the marked text',
    'The suffix stays outside the marked region.',
    (r) async {
      await r.edit('오늘회의', start: 2);
      final state = r.editor.editorState;
      await state.apply(
        state.transaction..insertText(r.node, 4, '🧭'),
        isRemote: true,
      );
      await r.tester.pumpAndSettle();
      expect(r.input.currentTextEditingValue!.text, ' 오늘회의🧭');
      expect(
        r.input.currentTextEditingValue!.composing,
        const TextRange(start: 3, end: 5),
      );
      final suffix = platformOwnsComposition ? '' : '🧭';
      await r.edit('오늘회의중$suffix', start: 2, end: 5, caret: 5);
      expect(r.text, '오늘회의중🧭');
      await r.edit('오늘회의 중$suffix', caret: 6);
      expect(r.text, '오늘회의 중🧭');
      expect(r.marked, isFalse);
    },
    initial: '오늘',
    offset: 2,
  );
}

void _insertionAndMenuBoundaries() {
  _replay(
    '31',
    'Repeated text with a bold insertion',
    'Keep ababab with only the inserted ba in bold at offsets 1–3.',
    (r) async {
      r.editor.editorState.updateToggledStyle(AppFlowyRichTextKeys.bold, true);
      await r.step('Enable bold between a and bab');
      await r.edit('ababab', caret: 3);
      final runs = r.node.delta!.toJson();
      await r.step(
        'Insert ba at offset 1',
        detail: 'Text    ${r.text}\nCaret    ${r.editor.selection!.end.offset}',
      );
      expect(runs, [
        {'insert': 'a'},
        {
          'insert': 'ba',
          'attributes': {AppFlowyRichTextKeys.bold: true},
        },
        {'insert': 'bab'},
      ]);
      expect(r.editor.selection!.end.offset, 3);
    },
    initial: 'abab',
    offset: 1,
  );

  for (final move in [true, false]) {
    _replay(
      move ? '32' : '33',
      move
          ? 'Leave the block before the menu opens'
          : 'Erase the slash before the menu opens',
      'Keep the menu closed and release both keyboard and input handlers.',
      (r) async {
        r.tester.testTextInput.enterText(' /');
        await r.tester.idle();
        expect(r.text, '/');
        // No frame between typing the slash and invalidating the query.
        if (move) {
          r.editor.editorState.selectionService.updateSelection(
            Selection.single(path: [1], startOffset: 1),
          );
        } else {
          r.tester.testTextInput.enterText(' ');
        }
        await r.tester.pumpAndSettle();
        final open = find.byType(SelectionMenuWidget).evaluate().isNotEmpty;
        await r.step(
          move
              ? 'Type / then move to block 2 in the same frame'
              : 'Type / then erase it in the same frame',
          detail:
              'Key handler    ${r.keyboard.selectionMenuKeyHandler == null ? "Released" : "Attached"}',
        );
        expect(r.text, move ? '/' : '');
        expect(
          r.editor.selection,
          Selection.single(path: [move ? 1 : 0], startOffset: move ? 1 : 0),
        );
        expect(open, isFalse);
        expect(r.keyboard.selectionMenuKeyHandler, isNull);
        expect(r.input.selectionMenuInputObserver, isNull);
      },
      next: move ? 'AB' : null,
    );
  }
}

void _compositionTests() {
  _replay(
    '01',
    'Rejected composition',
    'No underline after rejection. Backspace leaves B.',
    (r) async {
      final interceptor = _RejectInsert();
      r.keyboard.registerInterceptor(interceptor);
      try {
        await r.edit('AnB', caret: 2, start: 1, end: 2);
      } finally {
        r.keyboard.unregisterInterceptor(interceptor);
      }
      await r.step('Reject the insertion of n between A and B');
      expect(r.text, 'AB');
      final marked = r.marked;
      await r.key(LogicalKeyboardKey.backspace);
      expect((r.text, marked), ('B', false));
    },
    initial: 'AB',
    offset: 1,
  );

  _replay(
    '02',
    'Commit with the caret at the start',
    'A这是B with the caret after 是 at offset 3.',
    (r) async {
      await r.edit('A这B', caret: 1, start: 1, end: 2);
      await r.step('Compose 这 with the caret on its left');
      expect(r.text, 'A这B');
      expect(r.editor.selection!.start.offset, 1);
      await r.edit('A这是B', caret: 3);
      await r.step('Commit 这是 in one update');
      expect(r.text, 'A这是B');
      expect(r.editor.selection!.end.offset, 3);
      expect(r.marked, isFalse);
    },
    initial: 'AB',
    offset: 1,
  );

  _replay(
    '03',
    'Extend a selected composition',
    'A这是B keeps both surrounding letters and the original 这.',
    (r) async {
      await r.edit('A这B', caret: 1, selectionEnd: 2, start: 1, end: 2);
      await r.step('Compose 这 and select it');
      expect(r.text, 'A这B');
      expect(r.editor.selection!.isCollapsed, isFalse);
      await r.edit('A这是B', caret: 3, start: 1, end: 3);
      await r.step('Extend the composing text to 这是');
      expect(r.text, 'A这是B');
      expect(r.editor.selection!.end.offset, 3);
    },
    initial: 'AB',
    offset: 1,
  );

  _replay(
    '04',
    'Commit with a collapsed range',
    'The underline clears. Backspace deletes 你.',
    (r) async {
      await r.edit('ni', start: 0);
      await r.step('Compose ni');
      await r.edit('你', start: 1, end: 1);
      await r.step('Replace ni with 你 and collapse the range at 1');
      expect(r.text, '你');
      final marked = r.marked;
      await r.key(LogicalKeyboardKey.backspace);
      expect((r.text, marked), ('', false));
    },
  );

  _replay(
    '08',
    'Platform closes the input connection',
    'The keyboard detaches and the composing underline clears.',
    (r) async {
      await r.edit('ni', start: 0);
      await r.step('Compose ni');
      expect(r.marked, isTrue);
      r.tester.testTextInput.closeConnection();
      await r.tester.pumpAndSettle();
      await r.step('Send a platform disconnect');
      expect(r.input.attached, isFalse);
      expect(r.marked, isFalse);
      expect(r.keyboard.composingRangeFor(r.node), isNull);
    },
  );
}

void _menuTests() {
  _replay(
    '05',
    'Choose a heading during composition',
    'One empty heading with a valid caret at offset 0.',
    (r) async {
      await r.openMenu();
      await r.edit('/标题', start: 1);
      await r.step('Compose 标题');
      await r.tester.tap(find.text('一级标题'));
      await r.tester.pumpAndSettle();
      await r.step('Click the first heading');
      await r.edit('/标题');
      await r.step('Deliver the delayed IME confirmation');
      expect(r.editor.documentRootLen, 1);
      expect(r.node.type, HeadingBlockKeys.type);
      expect(r.text, isEmpty);
      expect(r.editor.selection, Selection.single(path: [0], startOffset: 0));
      expect(r.marked, isFalse);
    },
    locale: const Locale('zh', 'CN'),
  );

  _replay(
    '06',
    'First query before the menu opens',
    'The first b filters the menu immediately. 文本 is hidden.',
    (r) async {
      r.tester.testTextInput.enterText(' /');
      // Flush the slash transaction without building the overlay yet.
      await r.tester.idle();
      expect(r.text, '/');
      await r.edit('/b', start: 1);
      final visible = find.text('文本').evaluate().isNotEmpty;
      await r.step(
        'Send / and composing b before the next frame',
        detail: visible ? '文本 is visible' : '文本 is hidden',
      );
      expect(r.text, '/b');
      expect(find.byType(SelectionMenuItemWidget), findsWidgets);
      expect(visible, isFalse);
    },
    locale: const Locale('zh', 'CN'),
  );

  _replay(
    '07',
    'Move to another block after Backspace',
    'The menu closes when the selection leaves the first block.',
    (r) async {
      await r.openMenu();
      await r.edit('/h1');
      await r.step('Search for h1');
      await r.key(LogicalKeyboardKey.backspace);
      expect(r.text, '/h');
      expect(find.byType(SelectionMenuWidget), findsOneWidget);
      await r.moveToSecondBlock(1);
      expect(r.editor.selection, Selection.single(path: [1], startOffset: 1));
      expect(find.byType(SelectionMenuWidget), findsNothing);
    },
    next: 'AB',
  );

  _replay(
    '15',
    'Cancel a candidate with matches visible',
    'Keys leave the match untouched. Cancel restores the list. Escape closes it.',
    (r) async {
      await r.openMenu();
      await r.edit('/标题', caret: 1, start: 1);
      await r.step('Compose 标题 with a visible heading result');
      expect(find.text('一级标题'), findsOneWidget);
      expect(find.text('文本'), findsNothing);
      for (final key in [
        LogicalKeyboardKey.arrowDown,
        LogicalKeyboardKey.enter,
        LogicalKeyboardKey.escape,
        LogicalKeyboardKey.backspace,
      ]) {
        expect(await r.key(key), isFalse);
        final selected = r.tester
            .widgetList<SelectionMenuItemWidget>(
              find.byType(SelectionMenuItemWidget),
            )
            .singleWhere((item) => item.isSelected);
        expect(selected.item.name, '一级标题');
        expect(r.text, '/标题');
        expect(find.byType(SelectionMenuWidget), findsOneWidget);
      }
      await r.edit('/');
      await r.step('Cancel composition and restore all results');
      expect(find.text('文本'), findsOneWidget);
      expect(r.marked, isFalse);
      await r.key(LogicalKeyboardKey.escape);
      expect(find.byType(SelectionMenuWidget), findsNothing);
      expect(r.keyboard.selectionMenuKeyHandler, isNull);
      expect(r.input.selectionMenuInputObserver, isNull);
    },
    locale: const Locale('zh', 'CN'),
  );
}

void _underlineTests() {
  _replay(
    '09',
    'Same composing range in a new block',
    'Only wo in the second block is underlined.',
    (r) async {
      await r.edit('ni', start: 0);
      await r.step('Compose ni in block 1');
      await r.moveToSecondBlock(0);
      await r.edit('wo12', caret: 2, start: 0, end: 2);
      final second = r.editor.nodeAtPath([1])!;
      await r.step('Compose wo at the same offsets in block 2');
      expect(second.delta!.toPlainText(), 'wo12');
      expect(r.keyboard.composingRangeFor(r.node), isNull);
      expect(
        r.keyboard.composingRangeFor(second),
        const TextRange(start: 0, end: 2),
      );
      expect(_underline, findsOneWidget);
    },
    next: '12',
  );

  _replay(
    '10',
    'Compose across a paragraph selection',
    'A你D in one block. Only 你 is marked until confirmation.',
    (r) async {
      await r.editor.updateSelection(
        Selection(
          start: Position(path: [0], offset: 1),
          end: Position(path: [1], offset: 1),
        ),
      );
      await r.step('Select from B through C across two blocks');
      await r.edit('A你D', caret: 2, start: 1, end: 2);
      await r.step('Replace the selection with composing 你');
      expect(r.text, 'A你D');
      expect(r.editor.documentRootLen, 1);
      final range = r.keyboard.composingRangeFor(r.node);
      final marked = r.marked;
      await r.edit('A你D', caret: 2);
      await r.step(
        'Confirm 你',
        detail:
            'Before commit    ${marked ? "Marked" : "Unmarked"}\nAfter commit    ${r.marked ? "Marked" : "Unmarked"}',
      );
      expect(range, const TextRange(start: 1, end: 2));
      expect(marked, isTrue);
      expect(r.marked, isFalse);
    },
    initial: 'AB',
    next: 'CD',
  );
}

void _wordCountTests() {
  for (final (id, name, sample, expected) in const [
    ('11', 'Halfwidth full stop', '東京｡大阪', 4),
    ('12', 'Halfwidth middle dot', 'ｱ･ｲ', 2),
    ('13', 'Adjacent Extension C ideographs', '\u{2A700}\u{2A701}', 2),
    ('14', 'Decomposed kana', 'か\u3099', 1),
    ('17', 'Precomposed kana', 'が', 1),
    ('23', 'Ideographic zero in a year', '二〇二六年', 5),
    ('24', 'Halfwidth kana with a voicing mark', 'ﾊﾟﾝ', 2),
    ('25', 'Fullwidth kana control', 'パン', 2),
  ]) {
    _replay(
      id,
      name,
      'Document and selection should each count $expected ${expected == 1 ? "word" : "words"}.',
      (r) async {
        final service = WordCountService(
          editorState: r.editor.editorState,
          debounceDuration: Duration.zero,
        )..register();
        addTearDown(service.dispose);
        final codes = sample.runes
            .map((n) => 'U+${n.toRadixString(16).toUpperCase()}')
            .join(' ');
        final document = service.documentCounters.wordCount;
        await r.step(
          'Count the document',
          detail: '$codes\nDocument   $document',
        );
        await r.editor.updateSelection(
          Selection.single(path: [0], startOffset: 0, endOffset: sample.length),
        );
        final selected = service.selectionCounters.wordCount;
        await r.step(
          'Select the entire sample and count again',
          detail: '$codes\nDocument   $document     Selection   $selected',
        );
        expect((document, selected), (expected, expected));
      },
      initial: sample,
    );
  }

  _replay(
    '26',
    'Mixed selection across two paragraphs',
    'Eight document words. Select 世界 and 東京 for four, then clear the count.',
    (r) async {
      final service = WordCountService(
        editorState: r.editor.editorState,
        debounceDuration: Duration.zero,
      )..register();
      addTearDown(service.dispose);
      final doc = service.documentCounters.wordCount;
      await r.editor.updateSelection(
        Selection(
          start: Position(path: [0], offset: 3),
          end: Position(path: [1], offset: 2),
        ),
      );
      final selected = service.selectionCounters.wordCount;
      await r.step(
        'Select the last two and first two ideographs',
        detail: 'Document   $doc\nSelection   $selected',
      );
      await r.editor
          .updateSelection(Selection.single(path: [1], startOffset: 2));
      final cleared = service.selectionCounters.wordCount;
      await r.step(
        'Collapse the selection',
        detail:
            'Document   $doc\nSelected   $selected     Collapsed   $cleared',
      );
      expect((doc, selected, cleared), (8, 4, 0));
    },
    initial: 'Hi你世界',
    next: '東京にGo',
  );
}

void _selectionTimingTest() {
  _replay(
    '16',
    'Selection completion timing',
    'Only uiEvent waits for a frame. All updates finish after the frame.',
    (r) async {
      for (final reason in SelectionUpdateReason.values) {
        var completed = false;
        final state = r.editor.editorState;
        final update =
            state.updateSelectionWithReason(state.selection, reason: reason);
        unawaited(
          update.then((_) {
            completed = true;
          }),
        );
        await r.tester.idle();
        final before = completed;
        await r.tester.pump();
        final after = completed;
        await r.step(
          'Update selection with ${reason.name}',
          detail:
              'Before frame   ${before ? "done" : "pending"}\nAfter frame   ${after ? "done" : "pending"}',
        );
        expect(
          before,
          reason != SelectionUpdateReason.uiEvent,
          reason: reason.name,
        );
        expect(after, isTrue, reason: reason.name);
      }
    },
    initial: 'AppFlowy',
    offset: 3,
  );
}

class _RejectCommit extends AppFlowyKeyboardServiceInterceptor {
  @override
  Future<bool> interceptReplace(
    TextEditingDeltaReplacement replacement,
    EditorState editorState,
    List<CharacterShortcutEvent> characterShortcutEvents,
  ) async =>
      true;
}

void _compositionTransitions() {
  _replay(
    '18',
    'Rejected candidate confirmation',
    'Keep ni marked. The editor leaves Backspace to the IME.',
    (r) async {
      await r.edit('ni', start: 0);
      await r.step('Compose ni');
      expect(r.marked, isTrue);
      final interceptor = _RejectCommit();
      r.keyboard.registerInterceptor(interceptor);
      try {
        await r.edit('你');
      } finally {
        r.keyboard.unregisterInterceptor(interceptor);
      }
      await r.step('Reject the replacement of ni with 你');
      expect(r.text, 'ni');
      final marked = r.marked;
      await r.key(LogicalKeyboardKey.backspace);
      expect((r.text, marked), ('ni', true));
    },
  );

  _replay(
    '19',
    'Cancel between two letters',
    'Keep AB, clear the underline and let Right move the caret to offset 2.',
    (r) async {
      await r.edit('AshiB', start: 1, end: 4, caret: 1);
      await r.step('Compose shi with the caret on the left');
      expect(r.marked, isTrue);
      await r.edit('AB', caret: 1);
      await r.step('Cancel and remove only the composing text');
      expect(r.editor.selection!.end.offset, 1);
      expect(r.marked, isFalse);
      await r.key(LogicalKeyboardKey.arrowRight);
      expect(r.text, 'AB');
      expect(r.editor.selection!.end.offset, 2);
    },
    initial: 'AB',
    offset: 1,
  );

  _replay(
    '20',
    'Confirm part of a candidate',
    'Only hao stays marked after confirming 你. The final text is 你好.',
    (r) async {
      await r.edit('nihao', start: 0);
      await r.step('Compose nihao');
      await r.edit('你hao', start: 1);
      final range = r.input.composingTextRange;
      await r.step('Confirm 你 and keep composing hao');
      expect(r.text, '你hao');
      await r.edit('你好');
      await r.step(
        'Confirm the remaining text',
        detail:
            'Interim range   ${range?.start}–${range?.end}\nFinal text   ${r.text}',
      );
      expect(r.text, '你好');
      expect(r.marked, isFalse);
      expect(range, const TextRange(start: 1, end: 4));
    },
  );

  _replay(
    '21',
    'Candidate rectangle after typing',
    'The marked rectangle tracks the rendered caret within half a pixel.',
    (r) async {
      final log = r.tester.testTextInput.log;
      log.clear();
      await r.edit('ni', start: 0);
      await r.step('Compose ni');
      await r.edit('nihao', start: 0);
      final caret = r.node.selectable!.getCursorRectInPosition(
        r.editor.selection!.end,
        shiftWithBaseOffset: true,
      )!;
      final message =
          log.lastWhere((call) => call.method == 'TextInput.setMarkedTextRect');
      final x = message.arguments['x'] as double;
      final y = message.arguments['y'] as double;
      await r.step(
        'Extend to nihao and compare positions after layout',
        detail:
            'Sent x   ${x.toStringAsFixed(1)}\nCaret x   ${caret.left.toStringAsFixed(1)}',
      );
      expect(x, closeTo(caret.left, 0.5));
      expect(y, closeTo(caret.top, 0.5));
    },
  );

  _replay(
    '30',
    'Replace a candidate with a literal slash',
    'Only / is marked. No slash menu opens during composition.',
    (r) async {
      await r.edit('ni', start: 0);
      await r.step('Compose ni');
      await r.edit('/', start: 0);
      await r.step(
        'Replace ni with / while still composing',
        detail: 'Document    ${r.text}',
      );
      expect(r.text, '/');
      expect(r.marked, isTrue);
      expect(find.byType(SelectionMenuWidget), findsNothing);
    },
  );
}

void _menuTransitions() {
  _replay(
    '22',
    'Korean search with no matches',
    'Show 결과 없음, then recover and insert 제목1.',
    (r) async {
      await r.openMenu();
      await r.edit('/ㅈ', start: 1);
      final label = AppFlowyEditorLocalizations.current.noFindResult;
      final localized = find.text(label).evaluate().isNotEmpty;
      await r.step('Compose the initial consonant ㅈ');
      expect(find.byType(SelectionMenuItemWidget), findsNothing);
      await r.edit('/제목1', start: 1);
      await r.step('Complete the Korean heading query');
      expect(find.text('제목1'), findsOneWidget);
      await r.edit('/제목1');
      await r.tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await r.tester.pumpAndSettle();
      await r.step(
        'Confirm and choose the heading',
        detail: 'Empty results in Korean    ${localized ? "Yes" : "No"}',
      );
      expect(r.node.type, HeadingBlockKeys.type);
      expect(r.node.attributes[HeadingBlockKeys.level], 1);
      expect(r.text, isEmpty);
      expect(localized, isTrue, reason: 'Expected $label');
    },
    locale: const Locale('ko', 'KR'),
  );

  _replay(
    '27',
    'Enter immediately after Escape',
    'The dismissed menu cannot run a heading command. Keep /h1.',
    (r) async {
      await r.openMenu();
      await r.edit('/h1');
      await r.step('Filter to heading 1');
      expect(find.byType(SelectionMenuItemWidget), findsOneWidget);
      await r.tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await r.tester.idle();
      await r.tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await r.tester.pumpAndSettle();
      await r.step('Send Escape and Enter before the next frame');
      expect(find.byType(SelectionMenuWidget), findsNothing);
      expect(r.node.type, ParagraphBlockKeys.type);
      expect(r.text, '/h1');
    },
  );

  _replay(
    '28',
    'Confirm a pending command twice',
    'The selected command runs only once while it is pending.',
    (r) async {
      final pending = Completer<void>();
      var calls = 0;
      final item = SelectionMenuItem(
        getName: () => 'Async command',
        icon: (_, __, ___) => const SizedBox.shrink(),
        keywords: const ['async'],
        handler: (_, __, ___) async {
          calls++;
          await pending.future;
        },
      );
      await customSlashCommand([item]).handler(r.editor.editorState);
      await r.tester.pumpAndSettle();
      await r.step('Open a menu with one async command');
      try {
        for (var i = 1; i <= 2; i++) {
          await r.tester.sendKeyEvent(LogicalKeyboardKey.enter);
          await r.tester.pumpAndSettle();
          await r.step(
            'Press Enter ($i of 2)',
            detail: 'Invocations    $calls',
          );
        }
      } finally {
        pending.complete();
        await r.tester.pumpAndSettle();
      }
      await r.step(
        'Allow the command to finish',
        detail: 'Invocations    $calls',
      );
      expect(calls, 1);
      expect(find.byType(SelectionMenuWidget), findsNothing);
    },
  );

  _replay(
    '29',
    'Recover after three unmatched updates',
    'Select the only remaining heading and resume typing in it.',
    (r) async {
      await r.openMenu();
      await r.key(LogicalKeyboardKey.arrowDown);
      for (final query in ['/xz', '/xzz', '/xzzz']) {
        await r.edit(query, start: 1);
        await r.step('Compose $query');
        expect(find.byType(SelectionMenuWidget), findsOneWidget);
        expect(find.byType(SelectionMenuItemWidget), findsNothing);
      }
      await r.edit('/h1');
      await r.step('Commit a single matching command');
      expect(find.byType(SelectionMenuItemWidget), findsOneWidget);
      await r.key(LogicalKeyboardKey.enter);
      expect(find.byType(SelectionMenuWidget), findsNothing);
      expect(r.keyboard.focusNode.hasFocus, isTrue);
      expect(r.input.attached, isTrue);
      await r.edit('Title');
      await r.step('Type into the new heading');
      expect(r.node.type, HeadingBlockKeys.type);
      expect(r.node.attributes[HeadingBlockKeys.level], 1);
      expect(r.text, 'Title');
    },
  );
}

final _underline = find.byWidgetPredicate(
  (widget) =>
      widget is CustomPaint &&
      widget.foregroundPainter != null &&
      widget.child is RichText,
);

class _RejectInsert extends AppFlowyKeyboardServiceInterceptor {
  @override
  Future<bool> interceptInsert(
    TextEditingDeltaInsertion insertion,
    EditorState editorState,
    List<CharacterShortcutEvent> characterShortcutEvents,
  ) async =>
      true;
}

void _replay(
  String id,
  String title,
  String expected,
  Future<void> Function(_Replay) run, {
  String initial = '',
  int offset = 0,
  String? next,
  Locale locale = const Locale('en'),
}) {
  testWidgets('$id $title', (tester) async {
    final editor = tester.editor..addParagraph(initialText: initial);
    if (next != null) {
      editor.addParagraph(initialText: next);
    }
    final recording = CjkRecording.enabled
        ? CjkRecording(tester, editor, id, title, expected)
        : null;
    await editor.startTesting(
      locale: locale,
      desktopStyle: recording?.style,
    );
    await editor
        .updateSelection(Selection.single(path: [0], startOffset: offset));
    final replay = _Replay(tester, editor, recording);
    try {
      await replay.step('Place the caret at offset $offset');
      await run(replay);
      await recording?.finish(passed: true);
    } on TestFailure {
      await recording?.finish(passed: false);
      rethrow;
    } finally {
      // A failing assertion can leave a root overlay listening to selection.
      for (final menu in tester
          .widgetList<SelectionMenuWidget>(find.byType(SelectionMenuWidget))
          .toList()) {
        menu.menuService.dismiss();
      }
      await editor.dispose();
    }
  });
}

class _Replay {
  _Replay(this.tester, this.editor, this.recording);

  final WidgetTester tester;
  final TestableEditor editor;
  final CjkRecording? recording;

  Node get node => editor.nodeAtPath([0])!;

  String get text => node.delta!.toPlainText();

  bool get marked => _underline.evaluate().isNotEmpty;

  KeyboardServiceWidgetState get keyboard => tester
      .state<KeyboardServiceWidgetState>(find.byType(KeyboardServiceWidget));

  NonDeltaTextInputService get input => keyboard.textInputService;

  Future<void> step(String action, {String? detail}) async {
    await recording?.capture(action, detail);
  }

  /// Accept document offsets. The editor sends a sentinel space to the IME.
  Future<void> edit(
    String value, {
    int? caret,
    int? selectionEnd,
    int? start,
    int? end,
  }) async {
    final offset = caret ?? value.length;
    tester.testTextInput.updateEditingValue(
      TextEditingValue(
        text: ' $value',
        selection: TextSelection(
          baseOffset: offset + 1,
          extentOffset: (selectionEnd ?? offset) + 1,
        ),
        composing: start == null
            ? TextRange.empty
            : TextRange(start: start + 1, end: (end ?? value.length) + 1),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<bool> key(LogicalKeyboardKey key) async {
    final handled = await tester.sendKeyEvent(key);
    await tester.pumpAndSettle();
    await step('Press ${key.keyLabel}');

    return handled;
  }

  Future<void> openMenu() async {
    await edit('/');
    await step('Type / to open the slash menu');
    expect(find.byType(SelectionMenuWidget), findsOneWidget);
  }

  Future<void> moveToSecondBlock(int offset) async {
    editor.editorState.selectionService.updateSelection(
      Selection.single(path: [1], startOffset: offset),
    );
    await tester.pumpAndSettle();
    await step('Move the caret to offset $offset in block 2');
  }
}
