import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:appflowy_editor/src/editor/editor_component/service/selection/mobile_selection_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import '../../../test_helper.dart';

const _toolbarKey = Key('mobile floating toolbar');

void main() {
  group('MobileFloatingToolbar after dragging a selection handle', () {
    late EditorState editorState;
    late EditorScrollController scrollController;

    Future<void> buildEditor(WidgetTester tester) async {
      editorState = EditorState(
        document: Document(
          root: pageNode(children: [paragraphNode(text: 'Hello World!')]),
        ),
      )..disableSealTimer = true;
      scrollController = EditorScrollController(editorState: editorState);
      addTearDown(() async {
        editorState.dispose();
        scrollController.dispose();
      });

      await tester.buildAndPump(
        Provider<EditorState>.value(
          value: editorState,
          child: Provider<EditorScrollController>.value(
            value: scrollController,
            child: MobileFloatingToolbar(
              editorState: editorState,
              editorScrollController: scrollController,
              floatingToolbarHeight: 32,
              toolbarBuilder: (_, anchor, closeToolbar) =>
                  const SizedBox(key: _toolbarKey, width: 20, height: 20),
              child: MobileSelectionServiceWidget(
                key: editorState.service.selectionServiceKey,
                showMagnifier: false,
                showSelectionHandles: false,
                child: AppFlowyEditor(
                  editorState: editorState,
                  editorScrollController: scrollController,
                  editorStyle: const EditorStyle.mobile(),
                  disableSelectionService: true,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets(
      'the toolbar shows again after the handle drag ends',
      (tester) async {
        await buildEditor(tester);

        final selectionService = editorState.service.selectionService;

        selectionService.updateSelection(
          Selection.single(path: [0], startOffset: 0, endOffset: 5),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(_toolbarKey), findsOneWidget);

        selectionService.onPanStart(
          DragStartDetails(globalPosition: const Offset(120, 100)),
          MobileSelectionDragMode.rightSelectionHandle,
        );
        // onPanUpdate updates the selection with the drag mode in the extra
        // info, which hides the toolbar while the handle is dragged.
        selectionService.updateSelection(
          Selection.single(path: [0], startOffset: 0, endOffset: 11),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(_toolbarKey), findsNothing);

        selectionService.onPanEnd(
          DragEndDetails(),
          MobileSelectionDragMode.rightSelectionHandle,
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(_toolbarKey),
          findsOneWidget,
          reason: 'releasing a selection handle must not leave the user '
              'without the floating toolbar to copy the selection',
        );
      },
    );
  });
}
