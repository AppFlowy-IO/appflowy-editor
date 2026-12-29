import 'dart:convert';

import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:appflowy_editor/src/editor/block_component/table_block_component/table_col_border.dart';
import 'package:flutter/widgets.dart' show Container;
import 'package:flutter_test/flutter_test.dart';

import '../../infra/testable_editor.dart';

void main() {
  for (final height in <num?>[42, 42.5, null]) {
    testWidgets('renders table borders with colsHeight $height',
        (tester) async {
      final table = TableNode.fromList([
        ['cell'],
      ]);
      if (height != null) {
        table.node.updateAttributes({TableBlockKeys.colsHeight: height});
      }
      final document = Document.blank()..root.insert(table.node);
      final decoded = Document.fromJson(jsonDecode(jsonEncode(document)));
      final editor = TestableEditor(tester: tester)
        ..initializeWithDocument(decoded);

      // Read the initial layout before the table recalculates row heights.
      tester.binding.addPostFrameCallback((_) {
        for (final resizable in [false, true]) {
          final border = find.byWidgetPredicate(
            (widget) =>
                widget is TableColBorder && widget.resizable == resizable,
          );
          expect(border, findsOneWidget);
          if (height == null) {
            final container = tester.widget<Container>(
              find.descendant(of: border, matching: find.byType(Container)),
            );
            expect(container.constraints?.hasTightHeight, isNot(true));
          } else {
            expect(tester.getSize(border).height, height);
          }
        }
      });
      await editor.startTesting();
      await editor.dispose();
    });
  }
}
