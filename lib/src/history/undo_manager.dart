import 'dart:collection';
import 'dart:ui' show TextRange;

import 'package:appflowy_editor/src/core/document/path.dart';
import 'package:appflowy_editor/src/core/location/position.dart';
import 'package:appflowy_editor/src/core/location/selection.dart';
import 'package:appflowy_editor/src/core/transform/operation.dart';
import 'package:appflowy_editor/src/core/transform/transaction.dart';
import 'package:appflowy_editor/src/editor/block_component/base_component_keys.dart';
import 'package:appflowy_editor/src/editor_state.dart';
import 'package:appflowy_editor/src/infra/log.dart';
import 'package:collection/collection.dart';

/// Describes the origin of a transaction for undo/redo recording.
enum TransactionSource {
  /// A normal user edit. Records to undo stack and clears redo stack
  /// when branching (new edit after undo).
  userEdit,

  /// An undo operation. Records to redo stack.
  undo,

  /// A redo operation. Records to undo stack without clearing redo stack.
  redo,

  /// Not recorded in either stack (e.g. remote or in-memory updates).
  none,
}

/// A [HistoryItem] contains list of operations committed by users.
/// If a [HistoryItem] is not sealed, operations can be added sequentially.
/// Otherwise, the operations should be added to a new [HistoryItem].
final class HistoryItem extends LinkedListEntry<HistoryItem> {
  HistoryItem();
  final List<Operation> operations = [];
  Selection? beforeSelection;
  Selection? afterSelection;
  bool _sealed = false;

  /// Seal the history item.
  /// When an item is sealed, no more operations can be added
  /// to the item.
  ///
  /// The caller should create a new [HistoryItem].
  void seal() {
    _sealed = true;
  }

  bool get sealed => _sealed;

  void add(Operation op) {
    operations.add(op);
  }

  void addAll(Iterable<Operation> iterable) {
    operations.addAll(iterable);
  }

  /// Create a new [Transaction] by inverting the operations.
  Transaction toTransaction(EditorState state) {
    final builder = Transaction(document: state.document);
    for (var i = operations.length - 1; i >= 0; i--) {
      final operation = operations[i];
      final inverted = operation.invert();
      builder.add(inverted, transform: false);
    }
    builder.afterSelection = beforeSelection;
    builder.beforeSelection = afterSelection;

    return builder;
  }
}

class FixedSizeStack {
  FixedSizeStack(this.maxSize);
  final _list = LinkedList<HistoryItem>();
  final int maxSize;

  void push(HistoryItem stackItem) {
    if (_list.length >= maxSize) {
      _list.remove(_list.first);
    }
    _list.add(stackItem);
  }

  HistoryItem? pop() {
    if (_list.isEmpty) {
      return null;
    }
    final last = _list.last;

    _list.remove(last);

    return last;
  }

  void clear() {
    _list.clear();
  }

  HistoryItem get last => _list.last;

  bool get isEmpty => _list.isEmpty;

  bool get isNonEmpty => _list.isNotEmpty;

  int get length => _list.length;
}

class UndoManager {
  UndoManager([int stackSize = 20])
      : undoStack = FixedSizeStack(stackSize),
        redoStack = FixedSizeStack(stackSize);
  final FixedSizeStack undoStack;
  final FixedSizeStack redoStack;
  EditorState? state;
  ({HistoryItem item, UpdateOperation? update})? _composition;

  /// Record a transaction into the appropriate stack based on [source].
  ///
  /// Returns the [HistoryItem] that was created or updated, or null
  /// for uncommitted input or [TransactionSource.none].
  HistoryItem? record(
    Transaction transaction,
    TransactionSource source, {
    TextRange? composing,
  }) {
    switch (source) {
      case TransactionSource.userEdit:
        if (composing != null &&
            (_composition != null || !composing.isCollapsed)) {
          // Replacing a selection across blocks first merges the blocks.
          // Keep that structural edit with the conversion, even if typing
          // pauses long enough to seal an ordinary undo item.
          if (!composing.isCollapsed &&
              transaction.beforeSelection?.isSingle == false) {
            finishComposition();
            final item = HistoryItem()
              ..addAll(transaction.operations)
              ..beforeSelection = transaction.beforeSelection
              ..afterSelection = transaction.afterSelection;
            _composition = (item: item, update: null);

            return null;
          }
          final op = transaction.operations.singleOrNull;
          if (op is UpdateOperation &&
              op.attributes.keys.singleOrNull == blockComponentDelta) {
            return _recordComposition(transaction, op, composing);
          }
        }
        finishComposition();
        return _recordUserEdit(transaction);

      case TransactionSource.undo:
        return _recordFromUndo(transaction);

      case TransactionSource.redo:
        return _recordFromRedo(transaction);

      case TransactionSource.none:
        return null;
    }
  }

  // Each text input delta replaces the block's rich text. Keep only the
  // first and last snapshots, even if the typing timer expires between them.
  HistoryItem? _recordComposition(
    Transaction transaction,
    UpdateOperation update,
    TextRange composing,
  ) {
    final previous = _composition?.update;
    if (previous != null && !previous.path.equals(update.path)) {
      finishComposition();
      if (composing.isCollapsed) return _recordUserEdit(transaction);
    }
    final item = _composition?.item ??
        (HistoryItem()..beforeSelection = transaction.beforeSelection);
    item.afterSelection = transaction.afterSelection;
    _composition = (
      item: item,
      update: UpdateOperation(
        update.path,
        update.attributes,
        _composition?.update?.oldAttributes ?? update.oldAttributes,
      ),
    );

    return composing.isCollapsed ? finishComposition() : null;
  }

  HistoryItem? _takeComposition() {
    final pending = _composition;
    _composition = null;
    if (pending == null) return null;

    // Cancellation must preserve the redo branch and the previous undo item.
    final (item: item, update: update) = pending;
    if (update != null &&
        !const DeepCollectionEquality()
            .equals(update.oldAttributes, update.attributes)) {
      item.add(update);
    }

    return item.operations.isEmpty ? null : item;
  }

  /// Restore the actual blocks when the IME returns the original selection.
  /// A cancellation must leave both history stacks untouched.
  bool cancelBlockComposition({Position? caret}) {
    final editor = state;
    if (editor == null ||
        _composition?.item.beforeSelection?.isSingle != false) {
      return false;
    }
    final item = _takeComposition();
    if (item == null) return false;
    final transaction = item.toTransaction(editor);
    if (caret != null) transaction.afterSelection = Selection.collapsed(caret);
    editor.apply(
      transaction,
      options: const ApplyOptions(source: TransactionSource.none),
    );

    return true;
  }

  /// The IME can also unmark text or close without a final text delta.
  HistoryItem? finishComposition() {
    final item = _takeComposition();
    if (item == null) return null;

    if (undoStack.isNonEmpty) undoStack.last.seal();
    redoStack.clear();
    item.seal();
    undoStack.push(item);

    return item;
  }

  /// User edit: add to current unsealed undo item or create a new one.
  /// Clears redo stack when branching (new sealed item means new edit
  /// after a previous undo).
  HistoryItem _recordUserEdit(Transaction transaction) {
    HistoryItem undoItem;
    if (undoStack.isEmpty) {
      undoItem = HistoryItem();
      undoStack.push(undoItem);
    } else {
      final last = undoStack.last;
      if (last.sealed) {
        redoStack.clear();
        undoItem = HistoryItem();
        undoStack.push(undoItem);
      } else {
        undoItem = last;
      }
    }
    undoItem.addAll(transaction.operations);
    if (undoItem.beforeSelection == null &&
        transaction.beforeSelection != null) {
      undoItem.beforeSelection = transaction.beforeSelection;
    }
    undoItem.afterSelection = transaction.afterSelection;

    return undoItem;
  }

  /// Undo operation: push directly to redo stack.
  HistoryItem _recordFromUndo(Transaction transaction) {
    final redoItem = HistoryItem();
    redoItem.addAll(transaction.operations);
    redoItem.beforeSelection = transaction.beforeSelection;
    redoItem.afterSelection = transaction.afterSelection;
    redoStack.push(redoItem);

    return redoItem;
  }

  /// Redo operation: push directly to undo stack, sealed immediately.
  /// Does NOT clear redo stack.
  HistoryItem _recordFromRedo(Transaction transaction) {
    final undoItem = HistoryItem();
    undoItem.addAll(transaction.operations);
    undoItem.beforeSelection = transaction.beforeSelection;
    undoItem.afterSelection = transaction.afterSelection;
    undoItem.seal();
    undoStack.push(undoItem);

    return undoItem;
  }

  @Deprecated('Use record() with TransactionSource instead')
  HistoryItem getUndoHistoryItem() {
    if (undoStack.isEmpty) {
      final item = HistoryItem();
      undoStack.push(item);

      return item;
    }
    final last = undoStack.last;
    if (last.sealed) {
      redoStack.clear();
      final item = HistoryItem();
      undoStack.push(item);

      return item;
    }

    return last;
  }

  void undo() {
    AppFlowyEditorLog.editor.debug('undo');
    final s = state;
    if (s == null) {
      return;
    }
    finishComposition();
    final historyItem = undoStack.pop();
    if (historyItem == null) {
      return;
    }
    final transaction = historyItem.toTransaction(s);
    s.apply(
      transaction,
      options: const ApplyOptions(source: TransactionSource.undo),
    );
  }

  void redo() {
    AppFlowyEditorLog.editor.debug('redo');
    final s = state;
    if (s == null) {
      return;
    }
    finishComposition();
    final historyItem = redoStack.pop();
    if (historyItem == null) {
      return;
    }
    final transaction = historyItem.toTransaction(s);
    s.apply(
      transaction,
      options: const ApplyOptions(source: TransactionSource.redo),
    );
  }

  void forgetRecentUndo() {
    AppFlowyEditorLog.editor.debug('forgetRecentUndo');
    if (state != null) {
      undoStack.pop();
    }
  }
}
