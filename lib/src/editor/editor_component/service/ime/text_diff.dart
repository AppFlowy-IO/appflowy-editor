// https://github.com/singerdmx/flutter-quill/blob/master/lib/src/utils/delta.dart

import 'dart:math' as math;

import 'package:flutter/services.dart';

// Diff between two texts - old text and new text
class Diff {
  Diff(this.start, this.deleted, this.inserted);

  // Start index in old text at which changes begin.
  final int start;

  /// The deleted text
  final String deleted;

  // The inserted text
  final String inserted;

  @override
  String toString() {
    return 'Diff[$start, "$deleted", "$inserted"]';
  }
}

/* Get diff operation between old text and new text */
Diff getDiff(
  String oldText,
  String newText,
  int cursorPosition, {
  bool composing = false,
}) {
  var end = oldText.length;
  final delta = newText.length - end;
  final limit = math.max(0, cursorPosition - delta);

  // A preedit can leave the caret at its start. Otherwise the caret
  // disambiguates repeated characters, which may have different styles.
  if ((composing || cursorPosition < delta) && newText.startsWith(oldText)) {
    return Diff(end, '', newText.substring(end));
  }

  while (end > limit && oldText[end - 1] == newText[end + delta - 1]) {
    end--;
  }

  var start = 0;
  final startLimit = cursorPosition - math.max(0, delta);

  while (start < startLimit && oldText[start] == newText[start]) {
    start++;
  }

  final deleted = (start >= end) ? '' : oldText.substring(start, end);
  final inserted = newText.substring(start, end + delta);

  var i = 0;
  while (
      i < deleted.length && i < inserted.length && deleted[i] == inserted[i]) {
    i++;
  }

  return i != 0
      ? Diff(start + i, deleted.substring(i), inserted.substring(i))
      : Diff(start, deleted, inserted);
}

List<TextEditingDelta> getTextEditingDeltas(
  TextEditingValue? oldValue,
  TextEditingValue newValue,
) {
  if (oldValue == null) {
    return [
      TextEditingDeltaNonTextUpdate(
        oldText: newValue.text,
        selection: newValue.selection,
        composing: newValue.composing,
      ),
    ];
  }
  final currentText = oldValue.text;
  final diff = _editingDiff(oldValue, newValue);
  if (diff.inserted.isNotEmpty && diff.deleted.isEmpty) {
    return [
      TextEditingDeltaInsertion(
        oldText: currentText,
        textInserted: diff.inserted,
        insertionOffset: diff.start,
        selection: newValue.selection,
        composing: newValue.composing,
      ),
    ];
  } else if (diff.inserted.isEmpty && diff.deleted.isNotEmpty) {
    return [
      TextEditingDeltaDeletion(
        oldText: currentText,
        selection: newValue.selection,
        composing: newValue.composing,
        deletedRange: TextRange(
          start: diff.start,
          end: diff.start + diff.deleted.length,
        ),
      ),
    ];
  } else if (diff.inserted.isNotEmpty && diff.deleted.isNotEmpty) {
    return [
      TextEditingDeltaReplacement(
        oldText: currentText,
        selection: newValue.selection,
        composing: newValue.composing,
        replacementText: diff.inserted,
        replacedRange: TextRange(
          start: diff.start,
          end: diff.start + diff.deleted.length,
        ),
      ),
    ];
  } else if (diff.inserted.isEmpty && diff.deleted.isEmpty) {
    return [
      TextEditingDeltaNonTextUpdate(
        oldText: newValue.text,
        selection: newValue.selection,
        composing: newValue.composing,
      ),
    ];
  }
  throw UnsupportedError('Unknown diff: $diff');
}

// A cross-block replacement deletes the entire document selection before
// inserting. A minimal diff would drop a matching prefix from the insertion.
Diff _editingDiff(TextEditingValue before, TextEditingValue after) {
  final range = before.selection;
  if (range.isValid &&
      !range.isCollapsed &&
      range.end <= before.text.length &&
      before.text != after.text &&
      range.textInside(before.text).contains('\n')) {
    final suffix = range.textAfter(before.text);
    final end = after.text.length - suffix.length;
    if (end >= range.start &&
        after.text.startsWith(range.textBefore(before.text)) &&
        after.text.endsWith(suffix)) {
      return Diff(
        range.start,
        range.textInside(before.text),
        after.text.substring(range.start, end),
      );
    }
  }

  return getDiff(
    before.text,
    after.text,
    after.selection.extentOffset,
    composing: !after.composing.isCollapsed,
  );
}
