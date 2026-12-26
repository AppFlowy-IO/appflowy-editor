import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:appflowy_editor/src/editor/editor_component/service/selection/mobile_selection_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import '../../../test_helper.dart';

void main() {
  testWidgets(
    'iOS long press inside a selection keeps the list items available to Copy',
    (tester) async {
      final editor = EditorState(
        document: Document.blank()
          ..insert(
            [0],
            [
              headingNode(level: 1, text: 'Tasks'),
              bulletedListNode(text: 'Read'),
              bulletedListNode(text: 'Draft'),
              numberedListNode(delta: Delta()..insert('Review')),
              numberedListNode(delta: Delta()..insert('Send')),
            ],
          ),
      );
      final controller = EditorScrollController(editorState: editor);
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = call.arguments['text'] as String;
          }

          return null;
        },
      );
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        controller.dispose();
        editor.dispose();
      });

      // Mount the mobile selection service explicitly on desktop test hosts.
      await tester.buildAndPump(
        MultiProvider(
          providers: [
            Provider.value(value: editor),
            Provider.value(value: controller),
          ],
          child: MobileFloatingToolbar(
            editorState: editor,
            editorScrollController: controller,
            floatingToolbarHeight: 40,
            toolbarBuilder: (_, anchor, close) => Positioned(
              top: anchor.dy - 40,
              left: anchor.dx,
              child: Material(
                child: TextButton(
                  onPressed: () {
                    copyCommand.handler(editor);
                    close();
                  },
                  child: const Text('Copy'),
                ),
              ),
            ),
            child: MobileSelectionServiceWidget(
              key: editor.service.selectionServiceKey,
              child: AppFlowyEditor(
                editorState: editor,
                editorScrollController: controller,
                disableSelectionService: true,
                editorStyle: const EditorStyle.mobile(),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final range = Selection(
        start: Position(path: [1]),
        end: Position(path: [3], offset: 6),
      );
      final service = editor.service.selectionService;
      service.updateSelection(range);
      await tester.pumpAndSettle();
      expect(find.text('Copy'), findsOneWidget);
      final point = service.selectionRects[1].center;

      await tester.longPressAt(point);
      await tester.pumpAndSettle();
      expect(
        editor.selection,
        range,
        reason: 'Long press cleared the selected list items',
      );
      await tester.tap(find.text('Copy'));
      await tester.pumpAndSettle();
      expect(copied, 'Read\nDraft\nReview');
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
    retry: 0,
  );
}
