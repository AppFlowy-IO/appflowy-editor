import 'dart:math';

import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:appflowy_editor/src/flutter/overlay.dart';
import 'package:flutter/material.dart' hide Overlay, OverlayEntry;
import 'package:provider/provider.dart';

// workaround for the issue:
// the popover will grab the focus even if it's inside the editor
// setup a global value to indicate whether the focus should be grabbed
// increase the value when the popover is opened
// decrease the value when the popover is closed
// only grab the focus when the value is 0
// the operation must be paired
KeepEditorFocusNotifier keepEditorFocusNotifier = KeepEditorFocusNotifier();

/// The default value of the auto scroll edge offset on mobile
/// The editor will scroll when the cursor is close to the edge of the screen
const double appFlowyEditorAutoScrollEdgeOffset = 220.0;

/// The size of the auto scroll proxy rect that is used while a selection
/// handle is being dragged on mobile.
///
/// The proxy rect is a square centered on the pointer, so the pointer only has
/// to be within half of this value - 40 pixels - of the top or the bottom edge
/// of the visible area before the document starts to scroll.
///
/// The edge of the visible area is not necessarily the edge of the viewport:
/// the viewport of the editor may extend behind the system status bar or
/// behind the app bar of the host application. See
/// [AppFlowyEditor.autoScrollTopInset].
///
/// This is deliberately much smaller than [appFlowyEditorAutoScrollEdgeOffset],
/// which is used to scroll the selection into a comfortable reading position
/// and therefore describes a margin instead of a trigger threshold.
const double appFlowyEditorAutoScrollDragEdgeOffset = 80.0;

class AppFlowyEditor extends StatefulWidget {
  AppFlowyEditor({
    super.key,
    required this.editorState,
    Map<String, BlockComponentBuilder>? blockComponentBuilders,
    List<CharacterShortcutEvent>? characterShortcutEvents,
    List<CommandShortcutEvent>? commandShortcutEvents,
    this.contextMenuBuilder,
    this.contentInsertionConfiguration,
    this.editable = true,
    this.autoFocus = false,
    this.focusedSelection,
    this.shrinkWrap = false,
    this.showMagnifier = true,
    this.editorScrollController,
    this.editorStyle = const EditorStyle.desktop(),
    this.header,
    this.footer,
    this.focusNode,
    this.enableAutoComplete = false,
    this.enableSpellChecker = false,
    this.spellCheckConfiguration = const AppFlowySpellCheckConfiguration(),
    this.autoCompleteTextProvider,
    this.dropTargetStyle,
    this.disableSelectionService = false,
    this.disableKeyboardService = false,
    this.disableScrollService = false,
    this.disableAutoScroll = false,
    this.autoScrollEdgeOffset = appFlowyEditorAutoScrollEdgeOffset,
    this.autoScrollTopInset = 0.0,
    this.documentRules = const [],
    this.blockWrapper,
  })  : blockComponentBuilders =
            blockComponentBuilders ?? standardBlockComponentBuilderMap,
        characterShortcutEvents =
            characterShortcutEvents ?? standardCharacterShortcutEvents,
        commandShortcutEvents =
            commandShortcutEvents ?? standardCommandShortcutEvents;

  final EditorState editorState;

  final EditorStyle editorStyle;

  /// Block component builders
  ///
  /// Pass the [standardBlockComponentBuilderMap] as well
  ///   if you simply want to extend it with a new one.
  ///
  /// For example, if you want to add a new block component:
  ///
  /// ```dart
  /// AppFlowyEditor(
  ///   blockComponentBuilders: {
  ///     ...standardBlockComponentBuilderMap,
  ///     'my_block_component': MyBlockComponentBuilder(),
  ///   },
  /// );
  /// ```
  ///
  /// Also, you can override the standard block component:
  ///
  /// ```dart
  /// AppFlowyEditor(
  ///   blockComponentBuilders: {
  ///     ...standardBlockComponentBuilderMap,
  ///     'paragraph': MyParagraphBlockComponentBuilder(),
  ///   },
  /// );
  /// ```
  final Map<String, BlockComponentBuilder> blockComponentBuilders;

  /// Character event handlers
  ///
  /// Pass the [standardCharacterShortcutEvents] as well
  ///   if you simply want to extend it with a new one.
  ///
  /// For example, if you want to add a new character shortcut event:
  ///
  /// ```dart
  /// AppFlowyEditor(
  ///  characterShortcutEvents: [
  ///   ...standardCharacterShortcutEvents,
  ///   [YOUR_SHORTCUT_EVENT],
  ///  ],
  /// );
  /// ```
  final List<CharacterShortcutEvent> characterShortcutEvents;

  /// Command event handlers
  ///
  /// Pass the [standardCommandShortcutEvents] as well
  ///   if you simply want to extend it with a new one.
  ///
  /// For example, if you want to add a new command shortcut event:
  ///
  /// ```dart
  /// AppFlowyEditor(
  ///   commandShortcutEvents: [
  ///     ...standardCommandShortcutEvents,
  ///     [YOUR_SHORTCUT_EVENT],
  ///   ],
  /// );
  /// ```
  final List<CommandShortcutEvent> commandShortcutEvents;

  /// The context menu builder.
  ///
  /// It will be shown when the user right click on the editor.
  ///
  /// See the built-in [ContextMenu] implementation.
  ///
  final ContextMenuWidgetBuilder? contextMenuBuilder;

  /// Provide a editorScrollController to control the scroll behavior
  ///
  /// Notes: the shrinkWrap will affect the layout behavior of the editor.
  /// Be carefully to set it as true, it will perform poorly.
  ///
  /// shrinkWrap == true: will use SingleChildView + Column to layout the editor.
  /// shrinkWrap == false: will use ListView to layout the editor.
  final EditorScrollController? editorScrollController;

  /// Set the value to false to disable editing.
  ///
  /// If it's false, the transaction will be ignored in the apply function, and
  ///   you can still use keyboard shortcuts to navigate the editor or select the text.
  ///
  /// If you want to disable the keyboard service, you can set [disableKeyboardService] to true.
  /// If you want to disable the selection service, you can set [disableSelectionService] to true.
  /// If you want to disable the scroll service, you can set [disableScrollService] to true.
  final bool editable;

  /// Set the value to true to focus the editor on the start of the document.
  final bool autoFocus;

  /// Set the value to focus the editor on the specified selection.
  ///
  /// only works when [autoFocus] is true.
  final Selection? focusedSelection;

  final FocusNode? focusNode;

  /// AppFlowy Editor use column as the root widget.
  ///
  /// You can provide a header and/or a footer to the editor.
  final Widget? header;
  final Widget? footer;

  /// if true, the editor will be sized to its contents.
  ///
  /// You should wrap the editor with a sized widget if you set this value to true.
  ///
  /// Notes: Must provide a scrollController when shrinkWrap is true.
  final bool shrinkWrap;

  /// Show the magnifier or not.
  ///
  /// only works on iOS or Android.
  final bool showMagnifier;

  /// If you want to enable the auto complete feature, you must set this value to true
  ///   and provide the [autoCompleteTextProvider].
  final bool enableAutoComplete;

  /// If you want to enable the spell checker feature, you must set this value to true
  final bool enableSpellChecker;

  /// Configuration for spell checking behavior.
  /// Only used when enableSpellChecker is true.
  final AppFlowySpellCheckConfiguration spellCheckConfiguration;

  final AppFlowyAutoCompleteTextProvider? autoCompleteTextProvider;

  /// {@macro flutter.widgets.editableText.contentInsertionConfiguration}
  final ContentInsertionConfiguration? contentInsertionConfiguration;

  /// The style of the drop target.
  ///
  /// Defaults to [AppFlowyDropTargetStyle].
  ///
  /// The drop target is rendered in the [AppFlowyEditor] using the [DesktopSelectionService]
  /// specifically the [renderDropTargetForOffset] method.
  ///
  /// The drop target is a horizontal line that is drawn between the nearest nodes to the [offset].
  ///
  /// Should call [removeDropTarget] to remove the line once the drop action is done.
  ///
  /// only works on desktop.
  ///
  final AppFlowyDropTargetStyle? dropTargetStyle;

  /// Disable the selection gesture
  ///
  /// It will disable the selection service and the context menu.
  final bool disableSelectionService;

  /// Disable the keyboard service
  ///
  /// It will disable all the keyboard shortcuts and the text input.
  final bool disableKeyboardService;

  /// Disable the scroll service
  ///
  /// It will disable the auto scroll feature.
  final bool disableScrollService;

  /// Disable auto scroll
  ///
  final bool disableAutoScroll;

  /// The edge offset of the auto scroll.
  ///
  final double autoScrollEdgeOffset;

  /// The height of the area at the top of the screen that is covered by the
  /// host application and that overlaps the editor.
  ///
  /// A host application may render the editor behind an app bar, in which
  /// case the top of the editor is not visible to the user. Without this
  /// value the auto scroll would only start when the selection handle has
  /// already disappeared behind the app bar.
  ///
  /// The system status bar is not included here, it is handled by the editor.
  final double autoScrollTopInset;

  /// The rules to apply to the document.
  ///
  final List<DocumentRule> documentRules;

  /// Block wrapper
  ///
  /// Wrap the block component with a widget.
  final BlockComponentWrapper? blockWrapper;

  @override
  State<AppFlowyEditor> createState() => _AppFlowyEditorState();
}

class _AppFlowyEditorState extends State<AppFlowyEditor> {
  Widget? services;

  EditorState get editorState => widget.editorState;

  late EditorScrollController editorScrollController;

  @override
  void initState() {
    super.initState();

    editorScrollController = widget.editorScrollController ??
        EditorScrollController(
          editorState: editorState,
          shrinkWrap: widget.shrinkWrap,
        );

    _updateValues();
    editorState.renderer = _renderer;

    // auto focus
    WidgetsBinding.instance.addPostFrameCallback((timeStamp) {
      _autoFocusIfNeeded();
    });
  }

  @override
  void dispose() {
    // dispose the scroll controller if it's created by the editor
    if (widget.editorScrollController == null) {
      editorScrollController.dispose();
    }

    super.dispose();
  }

  @override
  void didUpdateWidget(covariant AppFlowyEditor oldWidget) {
    super.didUpdateWidget(oldWidget);

    _updateValues();

    if (editorState.service != oldWidget.editorState.service) {
      editorState.renderer = _renderer;
    }

    if (widget.editorScrollController != oldWidget.editorScrollController) {
      editorScrollController = widget.editorScrollController ??
          EditorScrollController(
            editorState: editorState,
            shrinkWrap: widget.shrinkWrap,
          );
    }

    services = null;
  }

  @override
  Widget build(BuildContext context) {
    services ??= _buildServices(context);

    return Provider.value(
      value: editorState,
      child: FocusScope(
        child: Overlay(
          clipBehavior: Clip.none,
          initialEntries: [
            OverlayEntry(
              builder: (context) => services!,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildServices(BuildContext context) {
    Widget child = editorState.renderer.build(
      context,
      editorState.document.root,
      header: widget.header,
      footer: widget.footer,
      wrapper: widget.blockWrapper,
    );

    if (!widget.disableKeyboardService) {
      child = KeyboardServiceWidget(
        key: editorState.service.keyboardServiceKey,
        // disable all the shortcuts when the editor is not editable
        characterShortcutEvents:
            widget.editable ? widget.characterShortcutEvents : [],
        // only allow copy and select all when the editor is not editable
        commandShortcutEvents: widget.commandShortcutEvents,
        focusNode: widget.focusNode,
        contentInsertionConfiguration: widget.contentInsertionConfiguration,
        child: child,
      );
    }

    if (!widget.disableSelectionService) {
      child = SelectionServiceWidget(
        key: editorState.service.selectionServiceKey,
        cursorColor: widget.editorStyle.cursorColor,
        selectionColor: widget.editorStyle.selectionColor,
        showMagnifier: widget.showMagnifier,
        contextMenuBuilder: widget.contextMenuBuilder,
        dropTargetStyle: widget.dropTargetStyle,
        child: child,
      );
    }

    if (!widget.disableScrollService) {
      child = ScrollServiceWidget(
        key: editorState.service.scrollServiceKey,
        editorScrollController: editorScrollController,
        child: child,
      );
    }

    return child;
  }

  void _autoFocusIfNeeded() {
    if (widget.editable && widget.autoFocus) {
      editorState.updateSelectionWithReason(
        widget.focusedSelection ??
            Selection.single(
              path: [0],
              startOffset: 0,
            ),
        reason: SelectionUpdateReason.uiEvent,
      );
    }
  }

  void _updateValues() {
    editorState.editorStyle = widget.editorStyle;
    editorState.editable = widget.editable;
    editorState.showHeader = widget.header != null;
    editorState.showFooter = widget.footer != null;
    editorState.enableAutoComplete = widget.enableAutoComplete;
    editorState.enableSpellChecker = widget.enableSpellChecker;
    editorState.spellCheckConfiguration = widget.spellCheckConfiguration;
    editorState.autoCompleteTextProvider = widget.autoCompleteTextProvider;
    editorState.disableAutoScroll = widget.disableAutoScroll;
    editorState.autoScrollEdgeOffset = widget.autoScrollEdgeOffset;
    editorState.autoScrollTopInset = widget.autoScrollTopInset;
    editorState.documentRules = widget.documentRules;
  }

  BlockComponentRendererService get _renderer => BlockComponentRenderer(
        builders: {...widget.blockComponentBuilders},
      );
}

class KeepEditorFocusNotifier extends ValueNotifier<int> {
  KeepEditorFocusNotifier() : super(0);

  bool get shouldKeepFocus => value > 0;

  @override
  set value(int v) {
    super.value = max(0, v);
  }

  void increase() {
    value++;
  }

  void decrease() {
    value--;
  }

  void reset() {
    value = 0;
  }
}
