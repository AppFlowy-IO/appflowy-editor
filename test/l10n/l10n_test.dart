import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import '../new/infra/testable_editor.dart';

void main() async {
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
  });

  group('l10n.dart', () {
    for (final locale in [const Locale('ko'), const Locale('ko', 'KR')]) {
      testWidgets('loads Korean editor messages for $locale', (tester) async {
        final delegate = AppFlowyEditorLocalizations.delegate;
        expect(delegate.isSupported(locale), isTrue);

        final editor = tester.editor..addEmptyParagraph();
        await editor.startTesting(locale: locale);
        expect(AppFlowyEditorLocalizations.current.bold, '굵게');
        expect(AppFlowyEditorLocalizations.current.text, '텍스트');
        expect(
          AppFlowyEditorLocalizations.current.heading1,
          locale.countryCode == 'KR' ? '제목 1' : '제목1',
        );
      });
    }

    for (final locale
        in AppFlowyEditorLocalizations.delegate.supportedLocales) {
      testWidgets('test localization', (tester) async {
        final editor = tester.editor..addEmptyParagraph();
        await editor.startTesting(locale: locale);
      });
    }
  });
}
