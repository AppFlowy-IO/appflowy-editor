import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:markdown/markdown.dart' as md;

class MarkdownTodoListParserV2 extends CustomMarkdownParser {
  const MarkdownTodoListParserV2();

  @override
  List<Node> transform(
    md.Node element,
    List<CustomMarkdownParser> parsers, {
    MarkdownListType listType = MarkdownListType.unknown,
    int? startNumber,
  }) {
    if (element is! md.Element) {
      return [];
    }

    if (element.tag != 'li' ||
        element.attributes['class'] != 'task-list-item') {
      return [];
    }

    final children = element.children;
    if (children == null || children.isEmpty) {
      return [];
    }

    // In loose lists, Markdown wraps the checkbox and label in a paragraph.
    // Unwrap only that paragraph so nested lists remain siblings of the label.
    final first = children.first;
    final content = first is md.Element && first.tag == 'p'
        ? [...?first.children, ...children.skip(1)]
        : children;
    final checkbox = content.firstOrNull;
    if (checkbox is! md.Element || checkbox.tag != 'input') {
      return [];
    }

    final last = content.last;
    final hasNestedList =
        last is md.Element && (last.tag == 'ul' || last.tag == 'ol');

    return [
      todoListNode(
        checked: checkbox.attributes['checked'] == 'true',
        delta: DeltaMarkdownDecoder().convertNodes(
          content.sublist(1, hasNestedList ? content.length - 1 : null),
        ),
        children: hasNestedList ? parseElementChildren([last], parsers) : null,
      ),
    ];
  }
}
