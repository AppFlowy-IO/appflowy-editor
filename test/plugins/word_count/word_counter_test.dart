import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../new/infra/testable_editor.dart';

void main() async {
  late WordCountService service;

  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
  });

  tearDownAll(() {
    service.dispose();
  });

  group('word_counter_service.dart', () {
    testWidgets('Word and Character count updates', (tester) async {
      const text = 'Welcome to Appflowy!';
      final editor = tester.editor..addParagraphs(3, initialText: text);
      await editor.startTesting();

      service = WordCountService(editorState: editor.editorState)..register();

      expect(service.documentCounters.wordCount, 3 * 3); // 9 Words
      expect(service.documentCounters.charCount, text.length * 3);

      int wordCount = 0;
      int charCount = 0;

      void setCounters() {
        wordCount = service.documentCounters.wordCount;
        charCount = service.documentCounters.charCount;
      }

      service.addListener(setCounters);

      final transaction = editor.editorState.transaction
        ..insertText(
          editor.editorState.getNodeAtPath([0])!,
          text.length,
          text,
        );

      await editor.editorState.apply(transaction);

      await tester.pumpAndSettle(const Duration(milliseconds: 300));

      service.stop();

      await tester.pumpAndSettle(const Duration(milliseconds: 300));

      expect(service.documentCounters.wordCount, 0);
      expect(service.documentCounters.charCount, 0);
      expect(wordCount, 0);
      expect(charCount, 0);

      service.removeListener(setCounters);
    });

    testWidgets('Selection Word and Character count updates', (tester) async {
      const text = 'Welcome to Appflowy!';
      final editor = tester.editor..addParagraphs(3, initialText: text);
      await editor.startTesting();

      service = WordCountService(editorState: editor.editorState)..register();

      expect(service.selectionCounters.wordCount, 0);
      expect(service.selectionCounters.charCount, 0);

      int wordCount = 0;
      int charCount = 0;

      void setCounters() {
        wordCount = service.selectionCounters.wordCount;
        charCount = service.selectionCounters.charCount;
      }

      service.addListener(setCounters);

      await editor.updateSelection(
        Selection(
          start: Position(path: [0]),
          end: Position(path: [0], offset: text.length),
        ),
      );
      await tester.pumpAndSettle();

      expect(service.selectionCounters.wordCount, 3);
      expect(service.selectionCounters.charCount, text.length);
      expect(wordCount, 3);
      expect(charCount, text.length);

      service.stop();

      expect(service.selectionCounters.wordCount, 0);
      expect(service.selectionCounters.charCount, 0);
      expect(wordCount, 0);
      expect(charCount, 0);

      service.removeListener(setCounters);
    });

    testWidgets('Selection Word and Character count on-demand', (tester) async {
      const text = 'Welcome to Appflowy!';
      final editor = tester.editor..addParagraphs(3, initialText: text);
      await editor.startTesting();

      service = WordCountService(editorState: editor.editorState);

      expect(service.documentCounters.wordCount, 0);
      expect(service.documentCounters.charCount, 0);
      expect(service.selectionCounters.wordCount, 0);
      expect(service.selectionCounters.charCount, 0);

      await editor.updateSelection(
        Selection(
          start: Position(path: [0]),
          end: Position(path: [0], offset: text.length),
        ),
      );
      await tester.pumpAndSettle();

      expect(service.selectionCounters.wordCount, 0);
      expect(service.selectionCounters.charCount, 0);

      final odDocCounters = service.getDocumentCounters();
      expect(odDocCounters.wordCount, 3 * 3);
      expect(odDocCounters.charCount, text.length * 3);

      final odSelectionCounters = service.getSelectionCounters();
      expect(odSelectionCounters.wordCount, 3);
      expect(odSelectionCounters.charCount, text.length);
    });

    group('CJK counting', () {
      testWidgets('counts every Chinese character as one word', (tester) async {
        const text = '今天天气不错';
        final editor = tester.editor..addParagraph(initialText: text);
        await editor.startTesting();

        final service = WordCountService(editorState: editor.editorState);
        final counters = service.getDocumentCounters();

        expect(counters.wordCount, 6);
        expect(counters.charCount, 6);

        service.dispose();
        await editor.dispose();
      });

      testWidgets('counts Chinese characters mixed with English words',
          (tester) async {
        const text = 'hello 世界';
        final editor = tester.editor..addParagraph(initialText: text);
        await editor.startTesting();

        final service = WordCountService(editorState: editor.editorState);
        final counters = service.getDocumentCounters();

        // "hello" plus one word per Chinese character.
        expect(counters.wordCount, 3);
        expect(counters.charCount, 8);

        service.dispose();
        await editor.dispose();
      });

      testWidgets('does not count CJK punctuation as a word', (tester) async {
        const text = '你好，世界！';
        final editor = tester.editor..addParagraph(initialText: text);
        await editor.startTesting();

        final service = WordCountService(editorState: editor.editorState);
        final counters = service.getDocumentCounters();

        expect(counters.wordCount, 4);
        expect(counters.charCount, 6);

        service.dispose();
        await editor.dispose();
      });

      testWidgets('keeps counting English text as whitespace separated words',
          (tester) async {
        const text = 'Welcome to Appflowy!';
        final editor = tester.editor..addParagraph(initialText: text);
        await editor.startTesting();

        final service = WordCountService(editorState: editor.editorState);
        final counters = service.getDocumentCounters();

        expect(counters.wordCount, 3);
        expect(counters.charCount, text.length);

        service.dispose();
        await editor.dispose();
      });

      testWidgets('counts Chinese characters in the selection', (tester) async {
        const text = '今天天气不错';
        final editor = tester.editor..addParagraph(initialText: text);
        await editor.startTesting();

        final service = WordCountService(editorState: editor.editorState)
          ..register();

        await editor.updateSelection(
          Selection(
            start: Position(path: [0]),
            end: Position(path: [0], offset: 4),
          ),
        );
        await tester.pumpAndSettle();

        expect(service.selectionCounters.wordCount, 4);
        expect(service.selectionCounters.charCount, 4);

        service.dispose();
        await editor.dispose();
      });

      testWidgets('counts every Japanese character as one word',
          (tester) async {
        const text = 'こんにちは';
        final editor = tester.editor..addParagraph(initialText: text);
        await editor.startTesting();

        final service = WordCountService(editorState: editor.editorState);
        final counters = service.getDocumentCounters();

        expect(counters.wordCount, 5);
        expect(counters.charCount, 5);

        service.dispose();
        await editor.dispose();
      });

      testWidgets('counts Japanese kanji and kana with the same rule',
          (tester) async {
        const text = 'こんにちは世界';
        final editor = tester.editor..addParagraph(initialText: text);
        await editor.startTesting();

        final service = WordCountService(editorState: editor.editorState);
        final counters = service.getDocumentCounters();

        expect(counters.wordCount, 7);
        expect(counters.charCount, 7);

        service.dispose();
        await editor.dispose();
      });

      testWidgets('does not count Japanese punctuation as a word',
          (tester) async {
        const text = '東京に行きます。';
        final editor = tester.editor..addParagraph(initialText: text);
        await editor.startTesting();

        final service = WordCountService(editorState: editor.editorState);
        final counters = service.getDocumentCounters();

        // The ideograph, the kana and the trailing punctuation.
        expect(counters.wordCount, 7);
        expect(counters.charCount, 8);

        service.dispose();
        await editor.dispose();
      });

      testWidgets('counts Japanese characters in the selection',
          (tester) async {
        const text = 'こんにちは世界';
        final editor = tester.editor..addParagraph(initialText: text);
        await editor.startTesting();

        final service = WordCountService(editorState: editor.editorState)
          ..register();

        await editor.updateSelection(
          Selection(
            start: Position(path: [0]),
            end: Position(path: [0], offset: 3),
          ),
        );
        await tester.pumpAndSettle();

        expect(service.selectionCounters.wordCount, 3);
        expect(service.selectionCounters.charCount, 3);

        service.dispose();
        await editor.dispose();
      });

      testWidgets('counts Korean words separated by spaces', (tester) async {
        const text = '안녕하세요 세계';
        final editor = tester.editor..addParagraph(initialText: text);
        await editor.startTesting();

        final service = WordCountService(editorState: editor.editorState);
        final counters = service.getDocumentCounters();

        expect(counters.wordCount, 2);
        expect(counters.charCount, 8);

        service.dispose();
        await editor.dispose();
      });

      testWidgets('counts a Korean sentence as space separated words',
          (tester) async {
        const text = '오늘은 날마가 좋식니다';
        final editor = tester.editor..addParagraph(initialText: text);
        await editor.startTesting();

        final service = WordCountService(editorState: editor.editorState);
        final counters = service.getDocumentCounters();

        expect(counters.wordCount, 3);
        expect(counters.charCount, 12);

        service.dispose();
        await editor.dispose();
      });
    });
  });
}
