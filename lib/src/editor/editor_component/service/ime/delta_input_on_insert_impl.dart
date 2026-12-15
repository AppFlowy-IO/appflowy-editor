import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:appflowy_editor/src/editor/editor_component/service/ime/character_shortcut_event_helper.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:universal_platform/universal_platform.dart';

Future<void> onInsert(
  TextEditingDeltaInsertion insertion,
  EditorState editorState,
  List<CharacterShortcutEvent> characterShortcutEvents,
) async {
  AppFlowyEditorLog.input.debug('onInsert: $insertion');

  final textInserted = insertion.textInserted;

  /// On mobile devices, the "/" is context-sensitive,which means it can't be
  /// recognized as a standalone character. This requires special handling.
  final isMobileSlash =
      UniversalPlatform.isMobile && insertion.textInserted == '/';

  // In France, the backtick key is used to toggle a character style.
  // We should prevent the execution of character shortcut events when the
  // composing range is not collapsed.
  if (insertion.composing.isCollapsed || isMobileSlash) {
    // execute character shortcut events
    final execution = await executeCharacterShortcutEvent(
      editorState,
      textInserted,
      characterShortcutEvents,
    );

    if (execution) {
      editorState.sliceUpcomingAttributes = false;

      return;
    }
  }

  var selection = editorState.selection;
  if (selection == null) {
    return;
  }

  // A single-block insertion preserves all old text. The IME may select
  // the preedit or leave the caret at its start, even on the commit update.
  var insertOffset = insertion.insertionOffset;
  if (!selection.isSingle) {
    await editorState.deleteSelection(selection);
    selection = editorState.selection;
    if (selection == null || !selection.isCollapsed) {
      return;
    }
    insertOffset = selection.startIndex;
  }

  final node = editorState.getNodeAtPath(selection.start.path);
  if (node == null) {
    return;
  }
  assert(node.delta != null);

  if (kDebugMode) {
    // verify the toggled keys are supported.
    assert(
      editorState.toggledStyle.keys.every(
        (element) => AppFlowyRichTextKeys.supportToggled.contains(element),
      ),
    );
  }

  final afterSelection = Selection(
    start: Position(
      path: node.path,
      offset: insertion.selection.baseOffset,
    ),
    end: Position(
      path: node.path,
      offset: insertion.selection.extentOffset,
    ),
  );

  final toggledStyle = Map<String, dynamic>.of(editorState.toggledStyle);
  final transaction = editorState.transaction
    ..insertText(
      node,
      insertOffset,
      textInserted,
      toggledAttributes: toggledStyle,
      sliceAttributes: editorState.sliceUpcomingAttributes,
    )
    ..afterSelection = afterSelection;
  await editorState.apply(
    transaction,
    options: ApplyOptions(composing: insertion.composing),
  );

  _keepToggledStylesThatSlicingEnds(editorState, toggledStyle, afterSelection);
}

/// Re-applies the toggled styles that slicing does not carry to the next
/// character.
///
/// Applying the insertion moved the caret, which clears the toggled style.
/// The next character still inherits bold and the other fully sliced styles
/// from the character before it, but slicing ends partially sliced styles,
/// such as inline code, at the end of their range. Without this, a toggled
/// code style would apply only to the first character typed after it.
void _keepToggledStylesThatSlicingEnds(
  EditorState editorState,
  Map<String, dynamic> toggledStyle,
  Selection afterSelection,
) {
  if (editorState.selection != afterSelection) {
    return;
  }

  for (final MapEntry(:key, :value) in toggledStyle.entries) {
    if (AppFlowyRichTextKeys.partialSliced.contains(key)) {
      editorState.updateToggledStyle(key, value);
    }
  }
}
