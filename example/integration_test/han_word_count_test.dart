import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'word_count_test_support.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'editor counts Han characters after editing and selection',
    (tester) async {
      await verifyWordCount(
        tester,
        text: '你好，世界！abc',
        wordCount: 5,
        selectedLength: 3,
        selectedWordCount: 2,
      );
    },
    skip: !Platform.isMacOS,
  );
}
