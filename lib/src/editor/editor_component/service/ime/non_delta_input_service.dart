import 'dart:async';
import 'dart:math';

import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:appflowy_editor/src/editor/editor_component/service/ime/text_diff.dart';
import 'package:appflowy_editor/src/editor/editor_component/service/ime/text_input_service.dart';
import 'package:appflowy_editor/src/editor/util/platform_extension.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show StringCharacters;

// string from flutter callback
const String _deleteBackwardSelectorName = 'deleteBackward:';

class NonDeltaTextInputService extends TextInputService with TextInputClient {
  NonDeltaTextInputService({
    required super.onInsert,
    required super.onDelete,
    required super.onReplace,
    required super.onNonTextUpdate,
    required super.onPerformAction,
    this.onComposingRangeChanged,
    super.contentInsertionConfiguration,
    super.onFloatingCursor,
  });

  void Function(TextEditingDelta)? selectionMenuInputObserver;
  bool isApplyingSelectionMenuInput = false;

  final ValueChanged<TextRange?>? onComposingRangeChanged;
  TextRange? _composingTextRange;
  String? _cancelledComposingText;

  // Windows and Linux keep the original surrounding text until preedit
  // ends. Remember their value only while it differs from the editor.
  TextEditingValue? _platformComposition;

  bool get _platformOwnsComposition =>
      attached && (PlatformExtension.isWindows || PlatformExtension.isLinux);

  @override
  TextRange? get composingTextRange => _composingTextRange;

  set composingTextRange(TextRange? range) {
    if (_composingTextRange == range) {
      return;
    }
    _composingTextRange = range;
    onComposingRangeChanged?.call(range);
  }

  @override
  bool get attached => _textInputConnection?.attached ?? false;

  // Added in Flutter 3.44 (TextInputClient.onFocusReceived).
  // Returning `attached` signals that focus was handled whenever an IME
  // connection is active. Default implementation returns false.
  @override
  bool onFocusReceived() => attached;

  @override
  AutofillScope? get currentAutofillScope => throw UnimplementedError();

  @override
  TextEditingValue? get currentTextEditingValue => _currentTextEditingValue;

  TextEditingValue? _currentTextEditingValue;

  set currentTextEditingValue(TextEditingValue? newValue) {
    _currentTextEditingValue = newValue;
  }

  TextInputConnection? _textInputConnection;

  late final String debounceKey = 'updateEditingValue-$hashCode';

  // when using gesture to move cursor on mobile, the floating cursor will be visible
  bool _isFloatingCursorVisible = false;

  @override
  Future<bool> apply(List<TextEditingDelta> deltas) async {
    final formattedDeltas = deltas.map((e) => e.format()).toList();
    bool willApply = true;
    for (final delta in formattedDeltas) {
      final previousRange = composingTextRange;
      final editingValue = currentTextEditingValue;
      // The IME can commit a prefix and move the start of the range. Keeping
      // the old start would underline that prefix or turn a commit back into
      // an active composition.
      final range = delta.composing;
      composingTextRange =
          range.isValid && !range.isCollapsed ? range : TextRange.empty;
      final menuObserver = selectionMenuInputObserver;
      isApplyingSelectionMenuInput = menuObserver != null;
      try {
        final applied = switch (delta) {
          TextEditingDeltaInsertion() => await onInsert(delta),
          TextEditingDeltaDeletion() => await onDelete(delta),
          TextEditingDeltaReplacement() => await onReplace(delta),
          TextEditingDeltaNonTextUpdate() => await onNonTextUpdate(delta),
          _ => true,
        };
        if (!applied) {
          // An interceptor may have awaited a newer edit or a disconnect.
          if (identical(currentTextEditingValue, editingValue)) {
            composingTextRange = previousRange;
          }
          willApply = false;
        } else if (menuObserver == selectionMenuInputObserver) {
          menuObserver?.call(delta);
        }
      } finally {
        isApplyingSelectionMenuInput = false;
      }
    }

    return willApply;
  }

  @override
  void attach(
    TextEditingValue textEditingValue,
    TextInputConfiguration configuration,
  ) {
    final formattedValue = textEditingValue.format();

    // On Windows and Linux, the IME (e.g. Korean / other CJK) owns the editing
    // state while a composing region is active. Pushing `setEditingState` back
    // to the engine mid-composition cancels/forks the composition and corrupts
    // the text (jamo get scrambled / duplicated). The text input connection is
    // already attached at this point, so we simply skip re-attaching while a
    // composition is in progress and let the IME drive the state.
    final composing = composingTextRange;
    final isComposing =
        composing != null && composing.isValid && !composing.isCollapsed;
    if (isComposing && _platformOwnsComposition) {
      AppFlowyEditorLog.input.debug(
        'skip attaching the text editing value during a composition',
      );

      return;
    }

    if (!formattedValue.isValid() ||
        (attached && currentTextEditingValue == formattedValue)) {
      return;
    }

    if (!attached) {
      _textInputConnection = TextInput.attach(
        this,
        configuration,
      );
    }

    Debounce.cancel(debounceKey);
    _platformComposition = null;

    _textInputConnection!
      ..setEditingState(formattedValue)
      ..show();

    currentTextEditingValue = formattedValue;

    AppFlowyEditorLog.input.debug(
      'attach text editing value: $textEditingValue',
    );
  }

  @override
  void updateEditingValue(TextEditingValue value) {
    value = _normalizeComposingSelection(value);

    final cancelledText = _cancelledComposingText;
    _cancelledComposingText = null;
    final current = currentTextEditingValue;
    final platform = _platformComposition;
    if (platform != null && current != null) {
      final rebased = _applyPlatformComposition(platform, current, value);
      if (rebased == null) {
        // The IME changed text outside its marked range. Request a fresh
        // edit against the document instead of replacing a peer's text.
        _platformComposition = null;
        _textInputConnection?.setEditingState(current);

        return;
      }
      if (rebased.composing.isCollapsed) {
        _platformComposition = null;
        _textInputConnection?.setEditingState(rebased);
      } else {
        _platformComposition = value;
      }
      value = rebased;
    }
    if (value.text == cancelledText &&
        value.composing.isCollapsed &&
        current != null &&
        current.text != value.text) {
      // A pointer selection can replace the block before the IME confirms
      // the old slash query. Keep the new block and its selection.
      _textInputConnection?.setEditingState(current);

      return;
    }

    if (current == value) {
      return;
    }

    if (PlatformExtension.isIOS && _isFloatingCursorVisible) {
      // on iOS, when using gesture to move cursor, this function will be called
      // which may cause the unneeded delta being applied
      // so we ignore the updateEditingValue event when the floating cursor is visible
      AppFlowyEditorLog.editor.debug(
        'ignore updateEditingValue event when the floating cursor is visible',
      );

      return;
    }

    final deltas = getTextEditingDeltas(current, value);
    // On mobile, the IME will send a lot of updateEditingValue events, so we
    // need to debounce it to combine them together.
    Debounce.debounce(
      debounceKey,
      PlatformExtension.isMobile
          ? const Duration(milliseconds: 10)
          : Duration.zero,
      () async {
        final oldValue = currentTextEditingValue;
        currentTextEditingValue = value;
        final willApply = await apply(deltas);
        if (!willApply && identical(currentTextEditingValue, value)) {
          currentTextEditingValue = oldValue;
          if (oldValue != null) {
            _platformComposition = null;
            _textInputConnection?.setEditingState(oldValue);
          }
        }
      },
    );
  }

  @override
  void close() {
    keepEditorFocusNotifier.reset();
    _textInputConnection?.close();
    _resetConnection();
  }

  void _resetConnection() {
    Debounce.cancel(debounceKey);
    _textInputConnection = null;
    _platformComposition = null;
    _cancelledComposingText = null;
    currentTextEditingValue = null;
    composingTextRange = null;
  }

  @override
  void updateCaretPosition(Size size, Matrix4 transform, Rect rect) {
    _textInputConnection
      ?..setEditableSizeAndTransform(size, transform)
      ..setCaretRect(rect)
      ..setComposingRect(rect);
  }

  @override
  void clearComposingTextRange() {
    _platformComposition = null;
    composingTextRange = TextRange.empty;
  }

  /// Remote snapshots replace whole blocks. Keep the IME on the same local
  /// text, even when the host restores the caret in a separate notification.
  void rebaseComposition(String text) {
    final previous = currentTextEditingValue?.unformat();
    if (previous == null || previous.text == text) {
      return;
    }

    final range = previous.composing;
    if (!previous.isComposingRangeValid || range.isCollapsed) {
      clearComposingTextRange();

      return;
    }

    // Track offsets in the original text. Insertions on either boundary
    // belong to the collaborator. An edit inside the range invalidates it.
    final before = Delta()..insert(previous.text);
    final changes = before.diff(Delta()..insert(text));
    var index = 0;
    var shift = 0;
    for (final change in changes) {
      if (index >= range.end) break;
      switch (change) {
        case TextRetain():
          index += change.length;

        case TextInsert():
          if (index > range.start) {
            clearComposingTextRange();

            return;
          }
          shift += change.length;

        case TextDelete():
          index += change.length;
          if (index > range.start) {
            clearComposingTextRange();

            return;
          }
          shift -= change.length;
      }
    }
    final moved = range.shift(shift);
    if (_platformOwnsComposition) {
      _platformComposition ??= currentTextEditingValue;
      currentTextEditingValue = previous
          .copyWith(
            text: text,
            composing: moved,
            selection: previous.selection.shift(shift),
          )
          .format();
    }
    composingTextRange = moved;
  }

  // Take only the candidate from the native buffer. The editor owns the
  // surrounding text, including any subsequent remote changes on either side.
  TextEditingValue? _applyPlatformComposition(
    TextEditingValue platform,
    TextEditingValue editor,
    TextEditingValue next,
  ) {
    if (!platform.isComposingRangeValid ||
        !editor.isComposingRangeValid ||
        (!next.composing.isCollapsed && !next.isComposingRangeValid)) {
      return null;
    }
    final mark = platform.composing;
    final prefix = mark.textBefore(platform.text);
    final suffix = mark.textAfter(platform.text);
    final end = next.text.length - suffix.length;
    if (end < mark.start ||
        !next.text.startsWith(prefix) ||
        !next.text.endsWith(suffix)) {
      return null;
    }
    final target = editor.composing;
    final shift = target.start - mark.start;

    return next.copyWith(
      text: editor.text.replaceRange(
        target.start,
        target.end,
        next.text.substring(mark.start, end),
      ),
      composing: next.composing.shift(shift),
      selection: next.selection.shift(shift),
    );
  }

  /// Ignore a late confirmation of the query consumed by a menu command.
  void cancelComposingText() {
    if (composingTextRange?.isCollapsed == false) {
      _cancelledComposingText = currentTextEditingValue?.text;
      clearComposingTextRange();
    }
  }

  @override
  void connectionClosed() {
    if (attached) {
      _textInputConnection!.connectionClosedReceived();
    }
    _resetConnection();
  }

  @override
  void insertTextPlaceholder(Size size) {}

  @override
  Future<void> performAction(TextInputAction action) async {
    AppFlowyEditorLog.editor.debug('performAction: $action');

    return onPerformAction(action);
  }

  @override
  void performPrivateCommand(String action, Map<String, dynamic> data) {
    AppFlowyEditorLog.editor.debug('performPrivateCommand: $action, $data');
  }

  @override
  void removeTextPlaceholder() {}

  @override
  void showAutocorrectionPromptRect(int start, int end) {}

  @override
  void showToolbar() {}

  @override
  void updateFloatingCursor(RawFloatingCursorPoint point) {
    switch (point.state) {
      case FloatingCursorDragState.Start:
        _isFloatingCursorVisible = true;
        break;

      case FloatingCursorDragState.Update:
        _isFloatingCursorVisible = true;
        break;

      case FloatingCursorDragState.End:
        _isFloatingCursorVisible = false;
        break;
    }

    onFloatingCursor?.call(point);
  }

  @override
  void didChangeInputControl(
    TextInputControl? oldControl,
    TextInputControl? newControl,
  ) {}

  @override
  void performSelector(String selectorName) {
    AppFlowyEditorLog.editor.debug('performSelector: $selectorName');

    final value = currentTextEditingValue;
    if (value == null) {
      return;
    }

    if (selectorName == _deleteBackwardSelectorName) {
      // macOS can send a selector without a corresponding editing value.
      // Update the marked range too, or confirmation consumes the character
      // immediately following it.
      if (value.isComposingRangeValid && !value.composing.isCollapsed) {
        unawaited(_deleteFromComposition(value));

        return;
      }
      final currentTextEditingValue = value.unformat();
      final oldText = currentTextEditingValue.text;
      final selection = currentTextEditingValue.selection;
      final deleteRange = selection.isCollapsed
          ? TextRange(
              start: selection.start - 1,
              end: selection.end,
            )
          : selection;
      final deleteSelection = TextSelection(
        baseOffset: selection.baseOffset - 1,
        extentOffset: selection.extentOffset - 1,
      );

      if (!deleteRange.isValid) {
        return;
      }

      // valid the result
      onDelete(
        TextEditingDeltaDeletion(
          oldText: oldText,
          deletedRange: deleteRange,
          selection: deleteSelection,
          composing: TextRange.empty,
        ),
      );
    }
  }

  Future<void> _deleteFromComposition(TextEditingValue value) async {
    final selection = value.selection;
    final range = value.composing;
    if (selection.start < range.start ||
        selection.end > range.end ||
        selection.end == range.start) {
      return;
    }
    final end = selection.end;
    final start = selection.isCollapsed
        ? end - value.text.substring(range.start, end).characters.last.length
        : selection.start;
    final newEnd = range.end - (end - start);
    final deletion = TextEditingDeltaDeletion(
      oldText: value.text,
      deletedRange: TextRange(start: start, end: end),
      selection: TextSelection.collapsed(offset: start),
      composing: newEnd == range.start
          ? TextRange.empty
          : TextRange(start: range.start, end: newEnd),
    );
    final applied = await apply([deletion]);
    // Windows and Linux skip reattaching while the IME owns the text.
    // Keep the next diff in sync without overwriting a newer platform edit.
    if (applied && identical(currentTextEditingValue, value)) {
      currentTextEditingValue = deletion.apply(value);
    }
  }

  @override
  void insertContent(KeyboardInsertedContent content) {
    assert(
      contentInsertionConfiguration?.allowedMimeTypes
              .contains(content.mimeType) ??
          false,
    );
    contentInsertionConfiguration?.onContentInserted.call(content);
  }

  // Some Windows IMEs report a leading caret for each new Korean jamo.
  // Normalize it before diffing so successive syllables remain in order.
  TextEditingValue _normalizeComposingSelection(TextEditingValue value) {
    if (!PlatformExtension.isWindows) {
      return value;
    }
    final composing = value.composing;
    final selection = value.selection;
    if (composing.isValid &&
        !composing.isCollapsed &&
        selection.isCollapsed &&
        selection.baseOffset == composing.start) {
      return value.copyWith(
        selection: TextSelection.collapsed(offset: composing.end),
      );
    }

    return value;
  }
}

const String _whitespace = ' ';
const int _len = _whitespace.length;

extension on TextEditingValue {
  bool isValid() {
    if (selection.baseOffset < 0 ||
        selection.extentOffset < 0 ||
        selection.baseOffset > text.length ||
        selection.extentOffset > text.length) {
      return false;
    }

    return true;
  }

  // The IME will not report the backspace button if the cursor is at the beginning of the text.
  // Therefore, we need to add a transparent symbol at the start to ensure that we can capture the backspace event.
  TextEditingValue format() {
    final text = _whitespace + this.text;
    final selection = this.selection >> _len;

    TextRange composing = this.composing >> _len;
    final textLength = text.length;

    // check invalid composing
    if (composing.start > textLength || composing.end > textLength) {
      composing = TextRange.empty;
    }

    return TextEditingValue(
      text: text,
      selection: selection,
      composing: composing,
    );
  }

  TextEditingValue unformat() {
    return TextEditingValue(
      text: text << _len,
      selection: selection << _len,
      composing: composing << _len,
    );
  }
}

extension on TextEditingDelta {
  TextEditingDelta format() {
    if (this is TextEditingDeltaInsertion) {
      return (this as TextEditingDeltaInsertion).format();
    } else if (this is TextEditingDeltaDeletion) {
      return (this as TextEditingDeltaDeletion).format();
    } else if (this is TextEditingDeltaReplacement) {
      return (this as TextEditingDeltaReplacement).format();
    } else if (this is TextEditingDeltaNonTextUpdate) {
      return (this as TextEditingDeltaNonTextUpdate).format();
    }
    throw UnimplementedError();
  }
}

extension TextEditingDeltaInsertionExtension on TextEditingDeltaInsertion {
  TextEditingDeltaInsertion format() {
    final startWithSpace = oldText.startsWith(_whitespace);

    return TextEditingDeltaInsertion(
      oldText: startWithSpace ? oldText << _len : oldText,
      textInserted: textInserted,
      insertionOffset:
          startWithSpace ? insertionOffset - _len : insertionOffset,
      selection: startWithSpace ? selection << _len : selection,
      composing: startWithSpace ? composing << _len : composing,
    );
  }
}

extension on TextEditingDeltaDeletion {
  TextEditingDeltaDeletion format() => TextEditingDeltaDeletion(
        oldText: oldText << _len,
        deletedRange: deletedRange << _len,
        selection: selection << _len,
        composing: composing << _len,
      );
}

extension on TextEditingDeltaReplacement {
  TextEditingDeltaReplacement format() => TextEditingDeltaReplacement(
        oldText: oldText << _len,
        replacementText: replacementText,
        replacedRange: replacedRange << _len,
        selection: selection << _len,
        composing: composing << _len,
      );
}

extension on TextEditingDeltaNonTextUpdate {
  TextEditingDeltaNonTextUpdate format() => TextEditingDeltaNonTextUpdate(
        oldText: oldText << _len,
        selection: selection << _len,
        composing: composing << _len,
      );
}

extension on TextSelection {
  TextSelection operator <<(int shiftAmount) => shift(-shiftAmount);

  TextSelection operator >>(int shiftAmount) => shift(shiftAmount);

  TextSelection shift(int shiftAmount) => TextSelection(
        baseOffset: max(0, baseOffset + shiftAmount),
        extentOffset: max(0, extentOffset + shiftAmount),
      );
}

extension on TextRange {
  TextRange operator <<(int shiftAmount) => shift(-shiftAmount);

  TextRange operator >>(int shiftAmount) => shift(shiftAmount);

  TextRange shift(int shiftAmount) => !isValid
      ? this
      : TextRange(
          start: max(0, start + shiftAmount),
          end: max(0, end + shiftAmount),
        );
}

extension on String {
  String operator <<(int shiftAmount) => shift(shiftAmount);

  String shift(int shiftAmount) {
    if (shiftAmount > length) {
      return '';
    }

    return substring(shiftAmount);
  }
}
