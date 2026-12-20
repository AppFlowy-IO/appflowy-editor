import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:appflowy_editor/src/editor/editor_component/service/ime/delta_input_on_floating_cursor_update.dart';
import 'package:appflowy_editor/src/editor/util/platform_extension.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import 'ime/delta_input_impl.dart';

// handle software keyboard and hardware keyboard
class KeyboardServiceWidget extends StatefulWidget {
  const KeyboardServiceWidget({
    super.key,
    this.commandShortcutEvents = const [],
    this.characterShortcutEvents = const [],
    this.focusNode,
    this.contentInsertionConfiguration,
    required this.child,
  });

  final ContentInsertionConfiguration? contentInsertionConfiguration;
  final FocusNode? focusNode;
  final List<CommandShortcutEvent> commandShortcutEvents;
  final List<CharacterShortcutEvent> characterShortcutEvents;
  final Widget child;

  /// Whether this editor currently owns an attached platform input connection.
  static bool hasAttachedInput(EditorState editorState) {
    final keyboard = editorState.service.keyboardService;

    return keyboard is KeyboardServiceWidgetState &&
        keyboard.textInputService.attached;
  }

  @override
  State<KeyboardServiceWidget> createState() => KeyboardServiceWidgetState();
}

class KeyboardServiceWidgetState extends State<KeyboardServiceWidget>
    implements AppFlowyKeyboardService {
  late final SelectionGestureInterceptor interceptor;
  late final EditorState editorState = context.read<EditorState>();
  late final NonDeltaTextInputService textInputService;
  KeyEventResult Function(KeyEvent)? selectionMenuKeyHandler;
  late final FocusNode focusNode;

  final List<AppFlowyKeyboardServiceInterceptor> interceptors = [];
  // The document owns the composing node.
  // ignore: dispose_fields
  Node? _composingNode;

  _BlockComposition? _blockComposition;

  // An IME can cancel by restoring the original platform value. Inserting
  // that string literally would flatten distinct blocks into one paragraph.
  bool _restoreCancelledBlocks(TextEditingDelta delta) {
    if (!delta.composing.isCollapsed) {
      final selection = editorState.selection;
      if (selection != null && !selection.isSingle) {
        final nodes = editorState.getNodesInSelection(selection.normalized);
        _blockComposition = _BlockComposition(delta.oldText, nodes);
      }

      return false;
    }

    final original = _blockComposition;
    _blockComposition = null;
    if (original == null) return false;
    final restored = delta.apply(TextEditingValue(text: delta.oldText));

    if (restored.text != original.text) return false;

    return editorState.undoManager.cancelBlockComposition(
      caret: original.caretFor(restored.selection),
    );
  }

  TextRange? composingRangeFor(Node node) => identical(node, _composingNode)
      ? textInputService.composingTextRange
      : null;

  void _onComposingRangeChanged(TextRange? range) {
    if (editorState.isDisposed) {
      return;
    }
    final previousNode = _composingNode;
    final selection = editorState.selection;
    _composingNode = range != null &&
            range.isValid &&
            !range.isCollapsed &&
            selection != null &&
            selection.isSingle
        ? editorState.getNodeAtPath(selection.start.path)
        : null;
    if (!identical(previousNode, _composingNode)) {
      previousNode?.notify();
    }
    _composingNode?.notify();
  }

  // previous selection
  Selection? previousSelection;

  // use for hardware keyboard only
  bool enableKeyboardShortcuts = true;

  @override
  void initState() {
    super.initState();

    editorState.selectionNotifier.addListener(_onSelectionChanged);

    interceptor = SelectionGestureInterceptor(
      key: 'keyboard',
      canTap: (details) {
        focusNode.requestFocus();
        closeKeyboard();

        return true;
      },
    );
    editorState.service.selectionService
        .registerGestureInterceptor(interceptor);

    textInputService = buildTextInputService();

    focusNode = widget.focusNode ?? FocusNode(debugLabel: 'keyboard service');
    focusNode.addListener(_onFocusChanged);

    keepEditorFocusNotifier.addListener(_onKeepEditorFocusChanged);
  }

  @override
  void dispose() {
    _composingNode = null;
    editorState.undoManager.finishComposition();
    textInputService.close();
    editorState.selectionNotifier.removeListener(_onSelectionChanged);
    editorState.service.selectionService.unregisterGestureInterceptor(
      'keyboard',
    );
    focusNode.removeListener(_onFocusChanged);
    if (widget.focusNode == null) {
      focusNode.dispose();
    }
    keepEditorFocusNotifier.removeListener(_onKeepEditorFocusChanged);
    super.dispose();
  }

  @override
  void disable({
    bool showCursor = false,
    UnfocusDisposition disposition = UnfocusDisposition.previouslyFocusedChild,
  }) {
    focusNode.unfocus(disposition: disposition);
  }

  @override
  void enable() {
    focusNode.requestFocus();
  }

  @override
  void enableShortcuts() {
    enableKeyboardShortcuts = true;
  }

  @override
  void disableShortcuts() {
    enableKeyboardShortcuts = false;
  }

  @override
  void closeKeyboard() {
    _blockComposition = null;
    editorState.undoManager.finishComposition();
    textInputService.close();
  }

  // Used in mobile only
  @override
  void enableKeyBoard(Selection selection) {
    _attachTextInputService(selection);
  }

  @override
  Widget build(BuildContext context) {
    Widget child = widget.child;
    // if there is no command shortcut event, we don't need to handle hardware keyboard.
    // like in read-only mode.
    if (widget.commandShortcutEvents.isNotEmpty) {
      // the Focus widget is used to handle hardware keyboard.
      child = Focus(
        focusNode: focusNode,
        onKeyEvent: _onKeyEvent,
        child: child,
      );
    }

    // ignore the default behavior of the space key on web
    if (kIsWeb) {
      child = Shortcuts(
        shortcuts: {
          LogicalKeySet(LogicalKeyboardKey.space):
              const DoNothingAndStopPropagationIntent(),
        },
        child: child,
      );
    }

    return child;
  }

  @override
  void registerInterceptor(AppFlowyKeyboardServiceInterceptor interceptor) {
    interceptors.add(interceptor);
  }

  @override
  void unregisterInterceptor(AppFlowyKeyboardServiceInterceptor interceptor) {
    interceptors.remove(interceptor);
  }

  /// handle hardware keyboard
  KeyEventResult _onKeyEvent(FocusNode node, KeyEvent event) {
    final menuHandler = selectionMenuKeyHandler;
    if (menuHandler != null) {
      return menuHandler(event);
    }

    if (!enableKeyboardShortcuts) {
      return KeyEventResult.ignored;
    }

    final composing = textInputService.composingTextRange;
    if (composing != null && composing.isValid && !composing.isCollapsed) {
      return KeyEventResult.skipRemainingHandlers;
    }

    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }

    for (final shortcutEvent in widget.commandShortcutEvents) {
      // check if the shortcut event can respond to the raw key event
      if (shortcutEvent.canRespondToRawKeyEvent(event)) {
        final result = shortcutEvent.handler(editorState);
        if (result == KeyEventResult.handled) {
          AppFlowyEditorLog.keyboard.debug(
            'keyboard service - handled by command shortcut event: $shortcutEvent',
          );

          return KeyEventResult.handled;
        } else if (result == KeyEventResult.skipRemainingHandlers) {
          AppFlowyEditorLog.keyboard.debug(
            'keyboard service - skip by command shortcut event: $shortcutEvent',
          );

          return KeyEventResult.skipRemainingHandlers;
        }
        continue;
      }
    }

    return KeyEventResult.ignored;
  }

  void _onSelectionChanged() {
    final doNotAttach = editorState
        .selectionExtraInfo?[selectionExtraInfoDoNotAttachTextService];
    if (doNotAttach == true) {
      return;
    }

    // attach the delta text input service if needed
    final selection = editorState.selection;

    if (selection == null) {
      closeKeyboard();
    } else {
      _syncComposingNode(selection);
      // For the deletion, we should attach the text input service immediately.
      _attachTextInputService(selection);
      _scheduleCaretUpdate();

      if (editorState.selectionUpdateReason == SelectionUpdateReason.uiEvent) {
        focusNode.requestFocus();
        AppFlowyEditorLog.editor.debug('keyboard service - request focus');
      } else {
        AppFlowyEditorLog.editor.debug(
          'keyboard service - selection changed: $selection',
        );
      }
    }

    previousSelection = selection;
  }

  void _syncComposingNode(Selection selection) {
    final range = textInputService.composingTextRange;
    if (range == null || !range.isValid || range.isCollapsed) {
      return;
    }

    // A replacement across blocks only has a composing node after
    // the transaction has merged the selection into one paragraph.
    if (_composingNode == null && selection.isSingle) {
      _onComposingRangeChanged(range);
    } else if (!selection.isSingle ||
        !identical(
          _composingNode,
          editorState.getNodeAtPath(selection.start.path),
        )) {
      // Range offsets are local to a block. A move to another block must
      // allow its editing value to reach the IME.
      textInputService.clearComposingTextRange();
    } else if (editorState.selectionUpdateReason ==
        SelectionUpdateReason.remote) {
      textInputService
          .rebaseComposition(_composingNode?.delta?.toPlainText() ?? '');
    }
  }

  void _attachTextInputService(Selection selection) {
    final textEditingValue = _getCurrentTextEditingValue(selection);
    AppFlowyEditorLog.editor.debug(
      'keyboard service - attach text input service: $textEditingValue',
    );
    if (textEditingValue != null) {
      textInputService.attach(
        textEditingValue,
        TextInputConfiguration(
          viewId: View.of(context).viewId,
          inputType: TextInputType.multiline,
          textCapitalization: TextCapitalization.sentences,
          inputAction: TextInputAction.newline,
          keyboardAppearance: Theme.of(context).brightness,
          allowedMimeTypes:
              widget.contentInsertionConfiguration?.allowedMimeTypes ?? [],
        ),
      );
    }
  }

  // This function is used to get the current text editing value of the editor
  // based on the given selection.
  TextEditingValue? _getCurrentTextEditingValue(Selection selection) {
    // The IME sees one string in document order, even for a backward drag.
    final range = selection.normalized;
    final nodes = editorState.getNodesInSelection(range);
    final editableNodes = nodes.where((node) => node.delta != null);

    // if the selection is inline and the selection is updated by ui event,
    // we should clear the composing range on Android.
    final shouldClearComposingRange =
        editorState.selectionType == SelectionType.inline &&
            editorState.selectionUpdateReason == SelectionUpdateReason.uiEvent;

    if (PlatformExtension.isAndroid && shouldClearComposingRange) {
      textInputService.clearComposingTextRange();
    }

    // Get the composing text range.
    final composingTextRange =
        textInputService.composingTextRange ?? TextRange.empty;
    if (editableNodes.isEmpty) return null;

    // Positions in the document are local to their blocks. Count every
    // preceding UTF-16 code unit and newline in the platform selection.
    final text =
        editableNodes.map((node) => node.delta!.toPlainText()).join('\n');
    final start = nodes.first.delta == null ? 0 : range.start.offset;
    final last = nodes.last.delta;
    final end = last == null
        ? text.length
        : text.length - last.length + range.end.offset;

    return TextEditingValue(
      text: text,
      selection: TextSelection(baseOffset: start, extentOffset: end),
      composing: composingTextRange,
    );
  }

  void _onFocusChanged() {
    AppFlowyEditorLog.editor.debug(
      'keyboard service - focus changed: ${focusNode.hasFocus}}',
    );

    /// On web, we don't need to close the keyboard when the focus is lost.
    if (kIsWeb) {
      return;
    }

    // clear the selection when the focus is lost.
    if (!focusNode.hasFocus) {
      if (keepEditorFocusNotifier.shouldKeepFocus) {
        return;
      }

      final children =
          WidgetsBinding.instance.focusManager.primaryFocus?.children;
      if (children != null && !children.contains(focusNode)) {
        editorState.selection = null;
      }
      closeKeyboard();
    }
  }

  void _onKeepEditorFocusChanged() {
    AppFlowyEditorLog.editor.debug(
      'keyboard service - on keep editor focus changed: ${keepEditorFocusNotifier.value}}',
    );

    if (!keepEditorFocusNotifier.shouldKeepFocus) {
      focusNode.requestFocus();
    }
  }

  bool _caretUpdateScheduled = false;

  void _scheduleCaretUpdate() {
    if (_caretUpdateScheduled) {
      return;
    }
    // Transactions publish the selection before the paragraph lays out the
    // new text. Read the latest selection and caret together after layout.
    _caretUpdateScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _caretUpdateScheduled = false;
      if (mounted && !editorState.isDisposed && textInputService.attached) {
        _updateCaretPosition(editorState.selection);
      }
    });
  }

  void _updateCaretPosition(Selection? selection) {
    if (selection == null || !selection.isCollapsed) {
      return;
    }
    final node = editorState.getNodeAtPath(selection.start.path);
    if (node == null) {
      return;
    }
    final renderBox = node.renderBox;
    final selectable = node.selectable;
    if (renderBox != null && selectable != null) {
      final size = renderBox.size;
      final transform = renderBox.getTransformTo(null);
      final rect = selectable.getCursorRectInPosition(
        selection.end,
        shiftWithBaseOffset: true,
      );
      if (rect != null) {
        textInputService.updateCaretPosition(size, transform, rect);
      }
    }
  }

  List<CharacterShortcutEvent> get _characterShortcutEvents =>
      textInputService.selectionMenuInputObserver == null
          ? widget.characterShortcutEvents
          : const [];

  NonDeltaTextInputService buildTextInputService() {
    return NonDeltaTextInputService(
      onComposingRangeChanged: _onComposingRangeChanged,
      onInsert: (insertion) async {
        for (final interceptor in interceptors) {
          final result = await interceptor.interceptInsert(
            insertion,
            editorState,
            _characterShortcutEvents,
          );
          if (result) {
            AppFlowyEditorLog.input.info(
              'keyboard service onInsert - intercepted by interceptor: $interceptor',
            );

            return false;
          }
        }

        if (_restoreCancelledBlocks(insertion)) return true;
        await onInsert(
          insertion,
          editorState,
          _characterShortcutEvents,
        );

        return true;
      },
      onDelete: (deletion) async {
        for (final interceptor in interceptors) {
          final result = await interceptor.interceptDelete(
            deletion,
            editorState,
          );
          if (result) {
            AppFlowyEditorLog.input.info(
              'keyboard service onDelete - intercepted by interceptor: $interceptor',
            );

            return false;
          }
        }

        if (_restoreCancelledBlocks(deletion)) return true;
        await onDelete(
          deletion,
          editorState,
        );

        return true;
      },
      onReplace: (replacement) async {
        for (final interceptor in interceptors) {
          final result = await interceptor.interceptReplace(
            replacement,
            editorState,
            _characterShortcutEvents,
          );
          if (result) {
            AppFlowyEditorLog.input.info(
              'keyboard service onReplace - intercepted by interceptor: $interceptor',
            );

            return false;
          }
        }

        if (_restoreCancelledBlocks(replacement)) return true;
        await onReplace(
          replacement,
          editorState,
          _characterShortcutEvents,
        );

        return true;
      },
      onNonTextUpdate: (nonTextUpdate) async {
        for (final interceptor in interceptors) {
          final result = await interceptor.interceptNonTextUpdate(
            nonTextUpdate,
            editorState,
            _characterShortcutEvents,
          );
          if (result) {
            AppFlowyEditorLog.input.info(
              'keyboard service onNonTextUpdate - intercepted by interceptor: $interceptor',
            );

            return false;
          }
        }

        if (nonTextUpdate.composing.isCollapsed) {
          _blockComposition = null;
        }
        await onNonTextUpdate(
          nonTextUpdate,
          editorState,
          _characterShortcutEvents,
        );

        return true;
      },
      onPerformAction: (action) async {
        for (final interceptor in interceptors) {
          final result = await interceptor.interceptPerformAction(
            action,
            editorState,
          );
          if (result) {
            AppFlowyEditorLog.input.info(
              'keyboard service onPerformAction - intercepted by interceptor: $interceptor',
            );

            return;
          }
        }

        await onPerformAction(
          action,
          editorState,
        );
      },
      onFloatingCursor: (point) async {
        for (final interceptor in interceptors) {
          final result = await interceptor.interceptFloatingCursor(
            point,
            editorState,
          );
          if (result) {
            AppFlowyEditorLog.input.info(
              'keyboard service onFloatingCursor - intercepted by interceptor: $interceptor',
            );

            return;
          }
        }

        await onFloatingCursorUpdate(
          point,
          editorState,
        );
      },
      contentInsertionConfiguration: widget.contentInsertionConfiguration,
    );
  }
}

// Save positions before the merge removes the selected nodes. Newlines in
// the platform string can also be soft breaks inside a single block.
class _BlockComposition {
  _BlockComposition(this.text, Iterable<Node> nodes)
      : _ends = [
          for (final node in nodes)
            if (node.delta != null)
              Position(path: node.path, offset: node.delta!.length),
        ];

  final String text;
  final List<Position> _ends;

  // An IME can cancel with a caret instead of reselecting the original range.
  Position? caretFor(TextSelection selection) {
    if (!selection.isValid || !selection.isCollapsed) return null;
    var offset = selection.start;
    for (final end in _ends) {
      if (offset <= end.offset) return end.copyWith(offset: offset);
      offset -= end.offset + 1; // Newline between blocks.
    }

    return null;
  }
}
