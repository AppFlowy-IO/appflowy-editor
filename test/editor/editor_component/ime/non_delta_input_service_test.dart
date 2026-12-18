import 'dart:async';

import 'package:appflowy_editor/src/editor/editor_component/service/ime/non_delta_input_service.dart';
import 'package:appflowy_editor/src/editor/util/platform_extension.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('NonDeltaTextInputService', () {
    test('preserves the mobile IME range when a new syllable starts', () async {
      final service = NonDeltaTextInputService(
        onInsert: (_) async => true,
        onDelete: (_) async => true,
        onReplace: (_) async => true,
        onNonTextUpdate: (_) async => true,
        onPerformAction: (_) async {},
      );
      await service.apply([
        const TextEditingDeltaInsertion(
          oldText: ' ',
          textInserted: '반',
          insertionOffset: 1,
          selection: TextSelection.collapsed(offset: 2),
          composing: TextRange(start: 1, end: 2),
        ),
      ]);
      expect(service.composingTextRange, const TextRange(start: 0, end: 1));

      await service.apply([
        const TextEditingDeltaInsertion(
          oldText: ' 반',
          textInserted: 'ㄱ',
          insertionOffset: 2,
          selection: TextSelection.collapsed(offset: 3),
          composing: TextRange(start: 2, end: 3),
        ),
      ]);
      expect(service.composingTextRange, const TextRange(start: 1, end: 2));

      await service.apply([
        const TextEditingDeltaNonTextUpdate(
          oldText: ' 반ㄱ',
          selection: TextSelection.collapsed(offset: 3),
          composing: TextRange.empty,
        ),
      ]);
      expect(service.composingTextRange, TextRange.empty);
    });

    testWidgets('sends the unshifted caret rect for marked text',
        (tester) async {
      final service = NonDeltaTextInputService(
        onInsert: (_) async => true,
        onDelete: (_) async => true,
        onReplace: (_) async => true,
        onNonTextUpdate: (_) async => true,
        onPerformAction: (_) async {},
      );
      addTearDown(service.close);
      service.attach(
        const TextEditingValue(selection: TextSelection.collapsed(offset: 0)),
        const TextInputConfiguration(),
      );
      const caret = Rect.fromLTWH(12, 20, 2, 18);
      service.updateCaretPosition(
        const Size(120, 90),
        Matrix4.identity(),
        caret,
      );

      final markedRect = tester.testTextInput.log.lastWhere(
        (call) => call.method == 'TextInput.setMarkedTextRect',
      );
      expect(markedRect.arguments, {
        'x': caret.left,
        'y': caret.top,
        'width': caret.width,
        'height': caret.height,
      });
    });

    testWidgets(
      'does not push the editing state while composing',
      (tester) async {
        final service = NonDeltaTextInputService(
          onInsert: (_) async => true,
          onDelete: (_) async => true,
          onReplace: (_) async => true,
          onNonTextUpdate: (_) async => true,
          onPerformAction: (_) async {},
        );
        addTearDown(service.close);

        // The editor sends the document text, the service adds the leading space.
        service.attach(
          const TextEditingValue(selection: TextSelection.collapsed(offset: 0)),
          const TextInputConfiguration(),
        );

        // The IME reports a preedit, the composition is now active.
        service.updateEditingValue(
          const TextEditingValue(
            text: ' ni',
            selection: TextSelection.collapsed(offset: 3),
            composing: TextRange(start: 1, end: 3),
          ),
        );
        await tester.pumpAndSettle();
        expect(service.composingTextRange, const TextRange(start: 0, end: 2));

        int setEditingStateCalls() => tester.testTextInput.log
            .where((call) => call.method == 'TextInput.setEditingState')
            .length;

        // The document and the editing value disagree, e.g. because the IME
        // keeps the preedit out of the editing value.
        final callsBefore = setEditingStateCalls();
        service.attach(
          const TextEditingValue(
            text: '你好',
            selection: TextSelection.collapsed(offset: 2),
            composing: TextRange(start: 0, end: 2),
          ),
          const TextInputConfiguration(),
        );
        expect(
          setEditingStateCalls(),
          callsBefore,
          reason: 'the editing state must not be pushed during a composition',
        );

        // Once the composition is over, the editing state is pushed again.
        service.clearComposingTextRange();
        service.attach(
          const TextEditingValue(
            text: '你好',
            selection: TextSelection.collapsed(offset: 2),
          ),
          const TextInputConfiguration(),
        );
        expect(setEditingStateCalls(), greaterThan(callsBefore));
      },
      skip: !(PlatformExtension.isWindows || PlatformExtension.isLinux),
    );

    for (final approved in [true, false]) {
      testWidgets(
        'marked Backspace without reattaching a client (accepted: $approved)',
        (tester) async {
          const before = TextEditingValue(
            text: ' 前서울後',
            selection: TextSelection.collapsed(offset: 4),
            composing: TextRange(start: 2, end: 4),
          );
          final service = NonDeltaTextInputService(
            onInsert: (_) async => true,
            onDelete: (_) async => approved,
            onReplace: (_) async => true,
            onNonTextUpdate: (_) async => true,
            onPerformAction: (_) async {},
          )
            ..currentTextEditingValue = before
            ..composingTextRange = const TextRange(start: 1, end: 3);
          addTearDown(service.close);
          service.performSelector('deleteBackward:');
          await tester.pump();
          const after = TextEditingValue(
            text: ' 前서後',
            selection: TextSelection.collapsed(offset: 3),
            composing: TextRange(start: 2, end: 3),
          );
          expect(service.currentTextEditingValue, approved ? after : before);
          expect(
            service.composingTextRange,
            TextRange(start: 1, end: approved ? 2 : 3),
          );
        },
      );
    }

    test('actions', () {
      bool onInsert = false,
          onDelete = false,
          onReplace = false,
          onNonTextUpdate = false,
          onPerformAction = false;

      final inputService = NonDeltaTextInputService(
        onInsert: (_) async => onInsert = true,
        onDelete: (_) async => onDelete = true,
        onReplace: (_) async => onReplace = true,
        onNonTextUpdate: (_) async => onNonTextUpdate = true,
        onPerformAction: (_) async => onPerformAction = true,
      );

      expect(inputService.attached, false);

      expect(
        () => inputService.currentAutofillScope,
        throwsA(isA<UnimplementedError>()),
      );

      // Insert
      const insertion = TextEditingDeltaInsertion(
        oldText: 'oldText',
        textInserted: 'textInserted',
        insertionOffset: 0,
        selection: TextSelection(baseOffset: 0, extentOffset: 0),
        composing: TextRange(start: 0, end: 0),
      );

      inputService.apply([insertion]);
      expect(onInsert, true);

      // Delete
      const deletion = TextEditingDeltaDeletion(
        oldText: 'oldText',
        deletedRange: TextRange(start: 0, end: 1),
        selection: TextSelection(baseOffset: 0, extentOffset: 0),
        composing: TextRange(start: 0, end: 0),
      );

      inputService.apply([deletion]);
      expect(onDelete, true);

      // Replace
      const replace = TextEditingDeltaReplacement(
        oldText: 'oldText',
        replacementText: 'replacementText',
        replacedRange: TextRange(start: 0, end: 1),
        selection: TextSelection(baseOffset: 0, extentOffset: 0),
        composing: TextRange(start: 0, end: 0),
      );

      inputService.apply([replace]);
      expect(onReplace, true);

      // Non-text Update
      const nonTextUpdate = TextEditingDeltaNonTextUpdate(
        oldText: 'oldText',
        selection: TextSelection(baseOffset: 0, extentOffset: 0),
        composing: TextRange(start: 0, end: 0),
      );

      inputService.apply([nonTextUpdate]);
      expect(onNonTextUpdate, true);

      // Perform action
      inputService.performAction(TextInputAction.newline);
      expect(onPerformAction, true);
    });

    test('content insertion configuration is handled', () {
      final completer = Completer<bool>();
      final config = ContentInsertionConfiguration(
        allowedMimeTypes: ['mimeType'],
        onContentInserted: (value) => completer.complete(true),
      );
      final inputService = NonDeltaTextInputService(
        onInsert: (_) async => true,
        onDelete: (_) async => true,
        onReplace: (_) async => true,
        onNonTextUpdate: (_) async => true,
        onPerformAction: (_) async {},
        contentInsertionConfiguration: config,
      );

      inputService.insertContent(
        const KeyboardInsertedContent(
          mimeType: 'mimeType',
          uri: 'uri',
        ),
      );

      expect(completer.future, completion(true));
    });

    test('Delta insertion format', () {
      const insertion = TextEditingDeltaInsertion(
        oldText: '',
        textInserted: 'A',
        insertionOffset: 0,
        selection: TextSelection.collapsed(offset: 1),
        composing: TextRange(start: 0, end: 1),
      );
      final formatInsertion = insertion.format();
      assert(formatInsertion.selection == insertion.selection);
      assert(formatInsertion.composing == insertion.composing);

      const insertion2 = TextEditingDeltaInsertion(
        oldText: ' ',
        textInserted: 'A',
        insertionOffset: 1,
        selection: TextSelection.collapsed(offset: 2),
        composing: TextRange.empty,
      );

      final formatInsertion2 = insertion2.format();
      assert(formatInsertion2.insertionOffset == 0);
      assert(
        formatInsertion2.selection == const TextSelection.collapsed(offset: 1),
      );

      const insertion3 = TextEditingDeltaInsertion(
        oldText: ' A',
        textInserted: 'B',
        insertionOffset: 2,
        selection: TextSelection.collapsed(offset: 3),
        composing: TextRange.empty,
      );

      final formatInsertion3 = insertion3.format();
      assert(formatInsertion3.insertionOffset == 1);

      assert(
        formatInsertion3.selection == const TextSelection.collapsed(offset: 2),
      );
    });
  });

  testWidgets('Delta insertion format with deletion', (tester) async {
    TextEditingValue value =
        const TextEditingValue(selection: TextSelection.collapsed(offset: 0));
    const space = ' ';
    final inputService = NonDeltaTextInputService(
      onInsert: (v) async {
        value = v.apply(value);

        return true;
      },
      onDelete: (v) async {
        value = v.apply(value);

        return true;
      },
      onReplace: (v) async {
        value = v.apply(value);

        return true;
      },
      onNonTextUpdate: (v) async {
        value = v.apply(value);

        return true;
      },
      onPerformAction: (_) async {},
    );
    inputService.attach(value, const TextInputConfiguration());
    await inputService.apply(
      const [
        TextEditingDeltaInsertion(
          oldText: '',
          textInserted: space,
          insertionOffset: 0,
          selection: TextSelection.collapsed(offset: 1),
          composing: TextRange.empty,
        ),
      ],
    );
    assert(value.text == space);
    await inputService.apply(
      [
        TextEditingDeltaDeletion(
          oldText: value.text,
          deletedRange: const TextRange(start: 0, end: 1),
          selection: const TextSelection.collapsed(offset: 0),
          composing: TextRange.empty,
        ),
      ],
    );
    assert(value.text == '');
    await inputService.apply(
      [
        TextEditingDeltaInsertion(
          oldText: value.text,
          textInserted: 'A' * 100,
          insertionOffset: 0,
          selection: const TextSelection.collapsed(offset: 100),
          composing: TextRange.empty,
        ),
      ],
    );
    assert(value.text == 'A' * 100);
    inputService.currentTextEditingValue = value;
    final currentSelection = inputService.currentTextEditingValue?.selection;
    assert(currentSelection?.baseOffset == 100);
  });
}
