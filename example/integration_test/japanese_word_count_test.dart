import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'word_count_test_support.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'editor counts kanji and kana after editing and selection',
    (tester) async {
      await verifyWordCount(
        tester,
        text: '日本語を学ぶ。',
        wordCount: 6,
        selectedLength: 5,
        selectedWordCount: 5,
      );
    },
    skip: !Platform.isMacOS,
  );
}
