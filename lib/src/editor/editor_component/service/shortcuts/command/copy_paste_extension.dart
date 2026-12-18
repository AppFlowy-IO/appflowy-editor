import 'dart:async';

import 'package:appflowy_editor/appflowy_editor.dart';

final _listTypes = [
  BulletedListBlockKeys.type,
  TodoListBlockKeys.type,
  NumberedListBlockKeys.type,
];

extension EditorCopyPaste on EditorState {
  Future<void> pasteSingleLineNode(Node insertedNode) async {
    if (insertedNode.type == CodeBlockKeys.type) {
      return pasteCodeBlockNodes([insertedNode]);
    }
    final selection = await deleteSelectionIfNeeded();
    if (selection == null) {
      return;
    }
    final node = getNodeAtPath(selection.start.path);
    final delta = node?.delta;
    if (node == null || delta == null) {
      return;
    }
    final transaction = this.transaction;
    final insertedDelta = insertedNode.delta;
    // if the node is empty paragraph (default), replace it with the inserted node.
    if (delta.isEmpty && node.type == ParagraphBlockKeys.type) {
      final List<Node> combinedChildren = [
        ...insertedNode.children.map((e) => e.deepCopy()),
        // if the original node has children, copy them to the inserted node.
        ...node.children.map((e) => e.deepCopy()),
      ];
      insertedNode = insertedNode.copyWith(children: combinedChildren);
      transaction.insertNode(selection.end.path, insertedNode);
      transaction.deleteNode(node);
      transaction.afterSelection = Selection.collapsed(
        Position(
          path: selection.end.path,
          offset: insertedDelta?.length ?? 0,
        ),
      );
    } else if (insertedDelta != null) {
      // if the node is not empty, insert the delta from inserted node after the selection.
      transaction.insertTextDelta(node, selection.endIndex, insertedDelta);
      if (_listTypes.contains(node.type) && insertedNode.children.isNotEmpty) {
        transaction.insertNodes(node.path + [0], insertedNode.children);
      }
    }
    await apply(transaction);
  }

  Future<void> pasteMultiLineNodes(List<Node> nodes) async {
    assert(nodes.length > 1);

    if (nodes.any((node) => node.type == CodeBlockKeys.type)) {
      return pasteCodeBlockNodes(nodes);
    }
    final selection = await deleteSelectionIfNeeded();
    if (selection == null) {
      return;
    }
    final node = getNodeAtPath(selection.start.path);
    final delta = node?.delta;
    if (node == null || delta == null) {
      return;
    }

    final transaction = this.transaction;

    // check if the first node is a non-delta node,
    //  if so, insert the nodes after the current selection.
    final startWithNonDeltaBlock = nodes.first.delta == null;
    if (startWithNonDeltaBlock) {
      transaction.insertNodes(node.path.next, nodes);
      await apply(transaction);

      return;
    }

    final lastNodeLength = calculateLength(nodes);
    // merge the current selected node delta into the nodes.
    if (delta.isNotEmpty) {
      final firstNode = nodes.first;
      if (firstNode.delta != null) {
        nodes.first.insertDelta(
          delta.slice(0, selection.startIndex),
          insertAfter: false,
        );
      }

      final lastNode = nodes.last;
      if (lastNode.delta != null) {
        nodes.last.insertDelta(
          delta.slice(selection.endIndex),
        );
      }
    }

    if (delta.isEmpty && node.type != ParagraphBlockKeys.type) {
      nodes[0] = nodes.first.copyWith(
        type: node.type,
        attributes: {
          ...node.attributes,
          ...nodes.first.attributes,
        },
      );
    }

    for (final child in node.children) {
      nodes.last.insert(child);
    }

    transaction.insertNodes(selection.end.path, nodes);

    // delete the current node.
    transaction.deleteNode(node);

    final path = calculatePath(selection.start.path, nodes);
    transaction.afterSelection = Selection.collapsed(
      Position(
        path: path,
        offset: lastNodeLength,
      ),
    );

    await apply(transaction);
  }

  /// Inserts code as a block, splitting any text around the insertion point.
  Future<void> pasteCodeBlockNodes(List<Node> nodes) => pasteBlockNodes(nodes);

  /// Preserve block boundaries and the text on either side of the selection.
  Future<void> pasteBlockNodes(List<Node> nodes) async {
    final selection = await deleteSelectionIfNeeded();
    if (selection == null || nodes.isEmpty) return;
    final target = getNodeAtPath(selection.start.path);
    final delta = target?.delta;
    if (target == null || delta == null) return;

    final before = delta.slice(0, selection.startIndex);
    final after = delta.slice(selection.startIndex);
    final keepAfter =
        after.isNotEmpty || (before.isEmpty && target.children.isNotEmpty);
    Node copyText(Delta text, {required bool keepChildren}) => target.copyWith(
          attributes: {
            ...target.attributes,
            blockComponentDelta: text.toJson(),
          },
          children: keepChildren ? null : const [],
        );

    final pasted = nodes.map((node) => node.deepCopy()).toList();
    final replacements = [
      if (before.isNotEmpty) copyText(before, keepChildren: !keepAfter),
      ...pasted,
      if (keepAfter) copyText(after, keepChildren: true),
    ];
    final path = target.path;
    final lastPastedPath = path.nextNPath(
      pasted.length - 1 + (before.isNotEmpty ? 1 : 0),
    );
    final transaction = this.transaction
      ..insertNodes(path, replacements)
      ..deleteNode(target)
      ..afterSelection = Selection.collapsed(
        Position(path: lastPastedPath, offset: pasted.last.delta?.length ?? 0),
      );
    await apply(transaction);
  }

  // delete the selection if it's not collapsed.
  Future<Selection?> deleteSelectionIfNeeded() async {
    final selection = this.selection;
    if (selection == null) {
      return null;
    }

    // delete the selection first.
    if (!selection.isCollapsed) {
      await deleteSelection(selection);
    }

    // fetch selection again.selection = editorState.selection;
    assert(this.selection?.isCollapsed == true);

    return this.selection;
  }

  Path calculatePath(Path start, List<Node> nodes) {
    var path = start;
    for (var i = 0; i < nodes.length; i++) {
      path = path.next;
    }
    path = path.previous;
    if (nodes.last.children.isNotEmpty) {
      return [
        ...path,
        ...calculatePath([0], nodes.last.children.toList()),
      ];
    }

    return path;
  }

  int calculateLength(List<Node> nodes) {
    if (nodes.last.children.isNotEmpty) {
      return calculateLength(nodes.last.children.toList());
    }

    return nodes.last.delta?.length ?? 0;
  }
}

extension on Node {
  void insertDelta(Delta delta, {bool insertAfter = true}) {
    assert(delta.every((element) => element is TextInsert));
    if (this.delta == null) {
      updateAttributes({
        blockComponentDelta: delta.toJson(),
      });
    } else if (insertAfter) {
      updateAttributes(
        {
          blockComponentDelta: this
              .delta!
              .compose(
                Delta()
                  ..retain(this.delta!.length)
                  ..addAll(delta),
              )
              .toJson(),
        },
      );
    } else {
      updateAttributes(
        {
          blockComponentDelta: delta
              .compose(
                Delta()
                  ..retain(delta.length)
                  ..addAll(this.delta!),
              )
              .toJson(),
        },
      );
    }
  }
}
