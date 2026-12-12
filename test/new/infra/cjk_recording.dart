import 'dart:io';
import 'dart:ui' as ui;

import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'testable_editor.dart';

/// Optional visual evidence for a widget replay. A capture reads the existing
/// root layer so it includes the menu overlay without pumping an extra frame.
class CjkRecording {
  CjkRecording(this.tester, this.editor, this.id, this.title, this.expected);

  static const _frames = String.fromEnvironment('CJK_FRAMES');

  static bool get enabled => _frames.isNotEmpty;
  static const _root = 'build/cjk';

  static Future<void> loadFonts() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    for (final entry in const {
      'Roboto': 'NotoSansCJKsc-Regular.otf',
      'Hana': 'HanaMinB.ttf',
    }.entries) {
      final font = await File('$_root/fonts/${entry.value}').readAsBytes();
      await ui.loadFontFromList(font, fontFamily: entry.key);
    }
  }

  // Keep the normal test font unless recording. Hana covers Extension C.
  final style = const EditorStyle.desktop(
    textStyleConfiguration: TextStyleConfiguration(
      text: TextStyle(
        fontFamily: 'Roboto',
        fontFamilyFallback: ['Hana'],
        fontSize: 16,
        color: Colors.black,
      ),
    ),
  );

  final WidgetTester tester;
  final TestableEditor editor;
  final String id;
  final String title;
  final String expected;
  int _index = 0;
  String _action = '';
  String? _detail;
  bool _hasShownMenu = false;

  Future<void> capture(String action, String? detail) async {
    _action = action;
    _detail = detail;
    await _save(null);
  }

  Future<void> finish({required bool passed}) => _save(passed);

  Future<void> _save(bool? passed) async {
    final menu = find.byType(SelectionMenuWidget).evaluate().isNotEmpty;
    final layer = tester.binding.renderViews.single.debugLayer! as OffsetLayer;
    final ratio = tester.view.devicePixelRatio;
    // Fit the root menu or both paragraphs into the 800px preview.
    final crop = menu
        ? const Rect.fromLTWH(75, 0, 400, 355)
        : editor.documentRootLen > 1
            ? const Rect.fromLTWH(80, 0, 320, 92)
            : const Rect.fromLTWH(85, 0, 200, 50);
    _hasShownMenu |= menu;
    final observed = _observed(menu);
    final frame = (++_index).toString().padLeft(2, '0');
    final path = '$_frames/$id/$frame.png';

    await tester.runAsync(() async {
      final source = await layer.toImage(
        Rect.fromLTWH(
          crop.left * ratio,
          0,
          crop.width * ratio,
          crop.height * ratio,
        ),
        pixelRatio: 800 / crop.width / ratio,
      );
      try {
        final picture = _compose(source, observed, menu, passed);
        try {
          await _writeFrame(picture, File(path));
        } finally {
          picture.dispose();
        }
      } finally {
        source.dispose();
      }
    });
  }

  Future<void> _writeFrame(ui.Picture picture, File file) async {
    final image = await picture.toImage(1440, 900);
    try {
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await file.parent.create(recursive: true);
      await file.writeAsBytes(bytes!.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  }

  String _observed(bool menu) {
    final keyboard = tester
        .state<KeyboardServiceWidgetState>(find.byType(KeyboardServiceWidget));
    final input = keyboard.textInputService;
    final nodes = editor.document.root.children;
    final marked = <String>[];
    for (final node in nodes) {
      final range = keyboard.composingRangeFor(node);
      if (range != null) {
        marked.add(
          'Block ${node.path.last + 1}, offsets ${range.start}–${range.end}',
        );
      }
    }
    final selection = editor.selection;
    String position(Position p) => '${p.path.last + 1}.${p.offset}';
    final caret = selection == null
        ? 'None'
        : selection.isCollapsed
            ? 'Block ${selection.end.path.last + 1}, offset ${selection.end.offset}'
            : '${position(selection.start)} to ${position(selection.end)}';

    return [
      if (_detail != null) _detail!,
      if (_hasShownMenu) 'Menu    ${menu ? "Open" : "Closed"}',
      if (_detail == null || menu) 'Caret    $caret',
      if (_detail == null)
        'Marked    ${marked.isEmpty ? "None" : marked.join(", ")}',
      if (!menu && _detail == null)
        'Input    ${input.attached ? "Attached" : "Detached"}',
      if (nodes.first.type == HeadingBlockKeys.type)
        'Block length    ${nodes.first.delta?.length}',
    ].join('\n');
  }

  ui.Picture _compose(
    ui.Image source,
    String observed,
    bool menu,
    bool? passed,
  ) {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    const white = Color(0xFFF8FAFF);
    const muted = Color(0xFFA6B8CE);
    const teal = Color(0xFF5AE1C4);
    const panel = Color(0xFF18263B);
    void text(
      String value,
      double x,
      double y,
      double size,
      Color color, {
      double width = 460,
    }) {
      final painter = TextPainter(
        text: TextSpan(
          text: value,
          style: TextStyle(
            fontFamily: 'Roboto',
            fontFamilyFallback: const ['Hana'],
            fontSize: size,
            color: color,
            height: 1.38,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: width);
      painter.paint(canvas, Offset(x, y));
      painter.dispose();
    }

    canvas.drawColor(const Color(0xFF0D1727), BlendMode.src);
    final os = Platform.operatingSystem.toUpperCase();
    text(
      'APPFLOWY   /   CJK    $id   ·   $os   /   FLUTTER WIDGET REPLAY',
      48,
      24,
      19,
      teal,
      width: 1250,
    );
    text(title, 46, 61, 42, white, width: 1330);
    final panelBounds =
        RRect.fromLTRBR(48, 146, 848, 856, const Radius.circular(18));
    canvas.drawRRect(panelBounds, Paint()..color = panel);
    canvas.save();
    canvas.clipRRect(panelBounds);
    canvas.drawImage(source, const Offset(48, 146), Paint());
    canvas.restore();
    if (!menu) {
      text('DOCUMENT', 84, 386, 20, muted);
      final blocks = editor.document.root.children;
      for (final (i, node) in blocks.indexed) {
        final content = node.delta?.toPlainText() ?? '';
        final y = 443.0 + 136 * i;
        text('${i + 1}   /   ${node.type.toUpperCase()}', 84, y, 18, teal);
        text(
          content.isEmpty ? '(empty)' : content,
          84,
          y + 32,
          39,
          white,
          width: 710,
        );
      }
      text(
        'Editor above   ·   Document values below',
        84,
        792,
        20,
        muted,
        width: 700,
      );
    }
    text('ACTION', 903, 157, 20, teal);
    text(_action, 902, 202, 30, white);
    text('OBSERVED', 903, 360, 20, muted);
    text(observed, 902, 405, 25, white, width: 510);
    text('EXPECTED', 903, 603, 20, muted);
    text(expected, 902, 649, 26, white, width: 490);
    final status = passed == null
        ? 'STEP  $_index'
        : passed
            ? 'PASS'
            : 'FAIL';
    final color = passed == false ? const Color(0xFFFF927F) : teal;
    text(status, 902, 806, 26, color);

    return recorder.endRecording();
  }
}
