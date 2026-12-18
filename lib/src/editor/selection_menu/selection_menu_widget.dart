import 'dart:async';
import 'dart:math';

import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:scroll_to_index/scroll_to_index.dart';

typedef SelectionMenuItemHandler = Future<void> Function(
  EditorState editorState,
  SelectionMenuService menuService,
  BuildContext context,
);

typedef SelectionMenuItemNameBuilder = Widget Function(
  String name,
  SelectionMenuStyle style,
  bool isSelected,
);

/// Selection Menu Item
class SelectionMenuItem {
  /// Creates a selection menu entry for inserting a [Node].
  /// [getName] and [iconData] define the appearance within the selection menu.
  ///
  /// The insert position is determined by the result of [replace] and
  /// [insertBefore]
  /// If no values are provided for [replace] and [insertBefore] the node is
  /// inserted after the current selection.
  /// [replace] takes precedence over [insertBefore]
  ///
  /// [updateSelection] can be used to update the selection after the node
  /// has been inserted.
  factory SelectionMenuItem.node({
    required String Function() getName,
    required List<String> keywords,
    required FutureOr<Node> Function(
      EditorState editorState,
      BuildContext context,
    ) nodeBuilder,
    IconData? iconData,
    Widget Function(
      EditorState editorState,
      bool onSelected,
      SelectionMenuStyle style,
    )? iconBuilder,
    SelectionMenuItemNameBuilder? nameBuilder,
    bool Function(EditorState editorState, Node node)? insertBefore,
    bool Function(EditorState editorState, Node node)? insertAfter,
    bool Function(EditorState editorState, Node node)? replace,
    Selection? Function(
      EditorState editorState,
      Path insertPath,
      bool replaced,
      bool insertedBefore,
    )? updateSelection,
  }) {
    // the iconData and iconBuilder are mutually exclusive
    assert(iconData == null || iconBuilder == null);
    assert(iconData != null || iconBuilder != null);

    return SelectionMenuItem(
      getName: getName,
      nameBuilder: nameBuilder,
      icon: (editorState, onSelected, style) {
        if (iconData != null) {
          return Icon(
            iconData,
            color: onSelected
                ? style.selectionMenuItemSelectedIconColor
                : style.selectionMenuItemIconColor,
            size: 18.0,
          );
        } else if (iconBuilder != null) {
          return iconBuilder.call(editorState, onSelected, style);
        }

        return const SizedBox.shrink();
      },
      keywords: keywords,
      handler: (editorState, _, context) async {
        final selection = editorState.selection;
        if (selection == null || !selection.isCollapsed) {
          return;
        }
        final node = editorState.getNodeAtPath(selection.end.path);
        final delta = node?.delta;
        if (node == null || delta == null) {
          return;
        }
        final newNode = await nodeBuilder(editorState, context);
        final transaction = editorState.transaction;
        final bReplace = replace?.call(editorState, node) ?? false;
        final bInsertBefore = insertBefore?.call(editorState, node) ?? false;

        //default insert after
        var path = node.path.next;
        if (bReplace) {
          path = node.path;
        } else if (bInsertBefore) {
          path = node.path;
        }

        transaction
          ..insertNode(path, newNode)
          ..afterSelection = updateSelection?.call(
                editorState,
                path,
                bReplace,
                bInsertBefore,
              ) ??
              selection;

        if (bReplace) {
          transaction.deleteNode(node);
        }

        await editorState.apply(transaction);

        insertAfter?.call(editorState, newNode);
      },
    );
  }

  SelectionMenuItem({
    required String Function() getName,
    required this.icon,
    required this.keywords,
    required SelectionMenuItemHandler handler,
    this.nameBuilder,
    this.deleteKeywords = false,
    this.deleteSlash = true,
  }) : _getName = getName {
    this.handler = (editorState, menuService, context) async {
      try {
        if (deleteSlash || deleteKeywords) {
          await _deleteSlash(editorState);
        }
      } catch (e) {
        AppFlowyEditorLog.ui.debug('Error deleting slash or keywords: $e');
      }

      if (context.mounted) {
        await handler(editorState, menuService, context);
      }
      onSelected?.call();
    };
  }

  final String Function() _getName;
  final Widget Function(
    EditorState editorState,
    bool onSelected,
    SelectionMenuStyle style,
  ) icon;
  final SelectionMenuItemNameBuilder? nameBuilder;

  String get name => _getName();

  /// Customizes keywords for item.
  ///
  /// The keywords are used to quickly retrieve items.
  final List<String> keywords;

  List<String> get allKeywords {
    final label = name.toLowerCase();
    return [
      ...keywords,
      label,
      // Localized labels such as "제목 1" should also match "/제목1".
      if (label.contains(' ')) label.replaceAll(' ', ''),
    ];
  }

  late final SelectionMenuItemHandler handler;

  VoidCallback? onSelected;

  bool deleteSlash;
  bool deleteKeywords;

  Future<void> _deleteSlash(EditorState editorState) async {
    final selection = editorState.selection;
    if (selection == null || !selection.isCollapsed) {
      return;
    }
    final node = editorState.getNodeAtPath(selection.end.path);
    final delta = node?.delta;
    if (node == null || delta == null) {
      return;
    }
    final end = selection.start.offset;
    int deletedIndex = 0;

    if (deleteKeywords) {
      deletedIndex = 0;
    } else if (deleteSlash) {
      deletedIndex = delta.toPlainText().substring(0, end).lastIndexOf('/');
    }

    // delete all the texts after '/' along with '/'
    final transaction = editorState.transaction
      ..deleteText(
        node,
        deletedIndex,
        end - deletedIndex,
      );

    await editorState.apply(transaction);
  }
}

class SelectionMenuStyle {
  const SelectionMenuStyle({
    required this.selectionMenuBackgroundColor,
    required this.selectionMenuItemTextColor,
    required this.selectionMenuItemIconColor,
    required this.selectionMenuItemSelectedTextColor,
    required this.selectionMenuItemSelectedIconColor,
    required this.selectionMenuItemSelectedColor,
    required this.selectionMenuUnselectedLabelColor,
    required this.selectionMenuDividerColor,
    required this.selectionMenuLinkBorderColor,
    required this.selectionMenuInvalidLinkColor,
    required this.selectionMenuButtonColor,
    required this.selectionMenuButtonTextColor,
    required this.selectionMenuButtonIconColor,
    required this.selectionMenuButtonBorderColor,
    required this.selectionMenuTabIndicatorColor,
  });

  static const light = SelectionMenuStyle(
    selectionMenuBackgroundColor: Color(0xFFFFFFFF),
    selectionMenuItemTextColor: Color(0xFF333333),
    selectionMenuItemIconColor: Color(0xFF333333),
    selectionMenuItemSelectedTextColor: Color.fromARGB(255, 56, 91, 247),
    selectionMenuItemSelectedIconColor: Color.fromARGB(255, 56, 91, 247),
    selectionMenuItemSelectedColor: Color(0xFFE0F8FF),
    selectionMenuUnselectedLabelColor: Color(0xFF333333),
    selectionMenuDividerColor: Color(0xFF00BCF0),
    selectionMenuLinkBorderColor: Color(0xFF00BCF0),
    selectionMenuInvalidLinkColor: Color(0xFFE53935),
    selectionMenuButtonColor: Color(0xFF00BCF0),
    selectionMenuButtonTextColor: Color(0xFF333333),
    selectionMenuButtonIconColor: Color(0xFF333333),
    selectionMenuButtonBorderColor: Color(0xFF00BCF0),
    selectionMenuTabIndicatorColor: Color(0xFF00BCF0),
  );

  static const dark = SelectionMenuStyle(
    selectionMenuBackgroundColor: Color(0xFF282E3A),
    selectionMenuItemTextColor: Color(0xFFBBC3CD),
    selectionMenuItemIconColor: Color(0xFFBBC3CD),
    selectionMenuItemSelectedTextColor: Color(0xFF131720),
    selectionMenuItemSelectedIconColor: Color(0xFF131720),
    selectionMenuItemSelectedColor: Color(0xFF00BCF0),
    selectionMenuUnselectedLabelColor: Color(0xFFBBC3CD),
    selectionMenuDividerColor: Color(0xFF3A3F44),
    selectionMenuLinkBorderColor: Color(0xFF3A3F44),
    selectionMenuInvalidLinkColor: Color(0xFFE53935),
    selectionMenuButtonColor: Color(0xFF00BCF0),
    selectionMenuButtonTextColor: Color(0xFFFFFFFF),
    selectionMenuButtonIconColor: Color(0xFFFFFFFF),
    selectionMenuButtonBorderColor: Color(0xFF00BCF0),
    selectionMenuTabIndicatorColor: Color(0xFF00BCF0),
  );

  final Color selectionMenuBackgroundColor;
  final Color selectionMenuItemTextColor;
  final Color selectionMenuItemIconColor;
  final Color selectionMenuItemSelectedTextColor;
  final Color selectionMenuItemSelectedIconColor;
  final Color selectionMenuItemSelectedColor;
  final Color selectionMenuUnselectedLabelColor;
  final Color selectionMenuDividerColor;
  final Color selectionMenuLinkBorderColor;
  final Color selectionMenuInvalidLinkColor;
  final Color selectionMenuButtonColor;
  final Color selectionMenuButtonTextColor;
  final Color selectionMenuButtonIconColor;
  final Color selectionMenuButtonBorderColor;
  final Color selectionMenuTabIndicatorColor;
}

class SelectionMenuWidget extends StatefulWidget {
  const SelectionMenuWidget({
    super.key,
    required this.items,
    required this.maxItemInRow,
    required this.editorState,
    required this.menuService,
    required this.onExit,
    this.onSelectionUpdate,
    this.queryStart,
    this.onInputAttached,
    required this.selectionMenuStyle,
    required this.itemCountFilter,
    required this.deleteSlashByDefault,
    this.singleColumn = false,
    this.nameBuilder,
  });

  final List<SelectionMenuItem> items;
  final int itemCountFilter;
  final int maxItemInRow;

  final SelectionMenuService menuService;
  final EditorState editorState;

  final VoidCallback? onSelectionUpdate;
  final VoidCallback onExit;
  final Position? queryStart;
  final ValueChanged<VoidCallback>? onInputAttached;

  final SelectionMenuStyle selectionMenuStyle;

  final bool deleteSlashByDefault;
  final bool singleColumn;

  final SelectionMenuItemNameBuilder? nameBuilder;

  @override
  State<SelectionMenuWidget> createState() => _SelectionMenuWidgetState();
}

class _SelectionMenuWidgetState extends State<SelectionMenuWidget> {
  // Flutter manages the keyboard service widget state.
  // ignore: dispose_fields
  KeyboardServiceWidgetState? _keyboardService;
  Position? _queryStart;

  TextRange? get _composingRange {
    final range = _keyboardService?.textInputService.composingTextRange;

    return range != null && range.isValid && !range.isCollapsed ? range : null;
  }

  int _selectedIndex = 0;
  bool _executingCommand = false;
  List<SelectionMenuItem> _showingItems = [];
  AutoScrollController? _scrollController;

  int _searchCounter = 0;

  String _keyword = '';
  bool _showingComposingMatches = false;

  void _filterItems(String query, {required bool isComposing}) {
    final committedQueryChanged = !isComposing && query != _keyword;
    if (committedQueryChanged) {
      if (query.length < _keyword.length && _searchCounter > 0) {
        _searchCounter--;
      }
      _keyword = query;
    }
    _showingComposingMatches = isComposing;

    // Search items according to the keyword, and calculate the length of
    //  the longest keyword, which is used to dismiss the selection_service.
    final normalizedQuery = query.toLowerCase();
    var maxKeywordLength = 0;
    final items = widget.items
        .where(
          (item) => item.allKeywords.any((keyword) {
            final value = keyword.contains(normalizedQuery);
            if (value) {
              maxKeywordLength = max(maxKeywordLength, keyword.length);
            }

            return value;
          }),
        )
        .toList(growable: false);

    AppFlowyEditorLog.ui.debug('$items');

    if (committedQueryChanged &&
        query.length >= maxKeywordLength + 2 &&
        !(widget.deleteSlashByDefault && _searchCounter < 2)) {
      return widget.onExit();
    }
    setState(() {
      _showingItems = items;
      if (_selectedIndex >= items.length) {
        _selectedIndex = 0;
      }
    });

    if (committedQueryChanged) {
      _searchCounter = items.isEmpty ? _searchCounter + 1 : 0;
    }
  }

  @override
  void initState() {
    super.initState();

    _showingItems = widget.items;
    if (widget.singleColumn) {
      _scrollController = AutoScrollController();
    }

    final keyboardService = widget.editorState.service.keyboardService;
    if (keyboardService is KeyboardServiceWidgetState) {
      _keyboardService = keyboardService;
      _queryStart = widget.queryStart ?? widget.editorState.selection?.end;
      keyboardService.selectionMenuKeyHandler = _onKeyEvent;
      keyboardService.textInputService.selectionMenuInputObserver =
          _onTextInput;
      widget.onInputAttached?.call(_detachInput);
      // A queued edit may have changed the query or even removed the slash.
      // Dismissing the menu notifies editor listeners, so wait until layout ends.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _keyboardService == keyboardService) {
          _updateKeywordFromDocument();
        }
      });
    }
  }

  void _detachInput() {
    final keyboardService = _keyboardService;
    if (keyboardService?.selectionMenuKeyHandler == _onKeyEvent) {
      keyboardService!.selectionMenuKeyHandler = null;
      keyboardService.textInputService.selectionMenuInputObserver = null;
    }
    _keyboardService = null;
  }

  @override
  void dispose() {
    _detachInput();
    _scrollController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: widget.selectionMenuStyle.selectionMenuBackgroundColor,
        boxShadow: [
          BoxShadow(
            blurRadius: 5,
            spreadRadius: 1,
            color: Colors.black.withValues(alpha: 0.1),
          ),
        ],
        borderRadius: BorderRadius.circular(6.0),
      ),
      child: _showingItems.isEmpty
          ? _buildNoResultsWidget(context)
          : _buildResultsWidget(
              context,
              _showingItems,
              widget.itemCountFilter,
              _selectedIndex,
            ),
    );
  }

  void _scrollToSelectedIndex() {
    if (_scrollController == null) {
      return;
    }

    _scrollController?.scrollToIndex(
      _selectedIndex,
      preferPosition: AutoScrollPosition.middle,
    );
  }

  Widget _buildResultsWidget(
    BuildContext buildContext,
    List<SelectionMenuItem> items,
    int itemCountFilter,
    int selectedIndex,
  ) {
    if (widget.singleColumn) {
      final List<Widget> itemWidgets = [];
      for (var i = 0; i < items.length; i++) {
        itemWidgets.add(
          AutoScrollTag(
            key: ValueKey(i),
            index: i,
            controller: _scrollController!,
            child: SelectionMenuItemWidget(
              item: items[i],
              onPressed: (context) => _selectItem(items[i], context),
              isSelected: selectedIndex == i,
              editorState: widget.editorState,
              menuService: widget.menuService,
              selectionMenuStyle: widget.selectionMenuStyle,
            ),
          ),
        );
      }

      return ConstrainedBox(
        constraints: const BoxConstraints(
          maxHeight: 300,
          minWidth: 300,
          maxWidth: 300,
        ),
        child: ListView(
          shrinkWrap: true,
          controller: _scrollController,
          children: itemWidgets,
        ),
      );
    } else {
      final List<Widget> columns = [];
      List<Widget> itemWidgets = [];
      // apply item count filter
      if (itemCountFilter > 0) {
        items = items.take(itemCountFilter).toList();
      }

      for (var i = 0; i < items.length; i++) {
        if (i != 0 && i % (widget.maxItemInRow) == 0) {
          columns.add(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: itemWidgets,
            ),
          );
          itemWidgets = [];
        }
        itemWidgets.add(
          SelectionMenuItemWidget(
            item: items[i],
            onPressed: (context) => _selectItem(items[i], context),
            isSelected: selectedIndex == i,
            editorState: widget.editorState,
            menuService: widget.menuService,
            selectionMenuStyle: widget.selectionMenuStyle,
          ),
        );
      }
      if (itemWidgets.isNotEmpty) {
        columns.add(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: itemWidgets,
          ),
        );
        itemWidgets = [];
      }

      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: columns,
      );
    }
  }

  Widget _buildNoResultsWidget(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(8.0),
      child: SizedBox(
        width: 140,
        child: Material(
          child: Text(
            AppFlowyEditorL10n.current.noFindResult,
            style: const TextStyle(fontSize: 18.0, color: Colors.grey),
            textAlign: TextAlign.center,
          ),
        ),
      ),
    );
  }

  Future<void> _selectItem(SelectionMenuItem item, BuildContext context) async {
    if (_executingCommand) {
      return;
    }
    _executingCommand = true;
    try {
      // Pointer activation is possible while the IME still owns the query.
      if (_composingRange != null) {
        _keyboardService?.textInputService.cancelComposingText();
      }
      await item.handler(widget.editorState, widget.menuService, context);
    } finally {
      _executingCommand = false;
    }
  }

  KeyEventResult _onKeyEvent(KeyEvent event) {
    AppFlowyEditorLog.keyboard.debug('slash command, on key $event');

    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.skipRemainingHandlers;
    }

    final key = event.logicalKey;
    final composing = _composingRange != null;
    if (composing) {
      // Give the platform IME the key before editor navigation can consume it.
      return KeyEventResult.skipRemainingHandlers;
    }

    if (key == LogicalKeyboardKey.enter) {
      if (event is KeyDownEvent && _selectedIndex < _showingItems.length) {
        unawaited(_selectItem(_showingItems[_selectedIndex], context));
      }

      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape) {
      widget.onExit();

      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.backspace) {
      if (_keyword.isEmpty) {
        widget.onExit();
        if (widget.deleteSlashByDefault) {
          backspaceCommand.execute(widget.editorState);
        }
      } else {
        widget.onSelectionUpdate?.call();
        backspaceCommand.execute(widget.editorState);
        _updateKeywordFromDocument();
      }

      return KeyEventResult.handled;
    }
    if (_showingItems.isEmpty) {
      return KeyEventResult.skipRemainingHandlers;
    }

    var newSelectedIndex = _selectedIndex;
    if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
      // When going left, wrap to the end of the previous row
      newSelectedIndex -= widget.maxItemInRow;
      if (newSelectedIndex < 0) {
        // Calculate the last row's starting position
        final lastRowStart = (_showingItems.length - 1) -
            ((_showingItems.length - 1) % widget.maxItemInRow);
        // Move to the same column in the last row
        newSelectedIndex =
            lastRowStart + (_selectedIndex % widget.maxItemInRow);
        if (newSelectedIndex >= _showingItems.length) {
          newSelectedIndex = _showingItems.length - 1;
        }
      }
    } else if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
      // When going right, wrap to the start of the next row
      newSelectedIndex += widget.maxItemInRow;
      if (newSelectedIndex >= _showingItems.length) {
        newSelectedIndex = _selectedIndex % widget.maxItemInRow;
        if (newSelectedIndex >= _showingItems.length) {
          newSelectedIndex = _showingItems.length - 1;
        }
      }
    } else if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
      if (newSelectedIndex > 0) {
        newSelectedIndex -= 1;
      } else {
        // Wrap to the last item
        newSelectedIndex = _showingItems.length - 1;
      }
    } else if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
      if (newSelectedIndex < _showingItems.length - 1) {
        newSelectedIndex += 1;
      } else {
        // Wrap to the first item
        newSelectedIndex = 0;
      }
    } else if (event.logicalKey == LogicalKeyboardKey.tab) {
      newSelectedIndex += 1;
      if (newSelectedIndex >= _showingItems.length) {
        newSelectedIndex = 0;
      }
    }

    if (newSelectedIndex != _selectedIndex) {
      setState(() {
        _selectedIndex = newSelectedIndex.clamp(0, _showingItems.length - 1);
        _scrollToSelectedIndex();
      });

      return KeyEventResult.handled;
    }

    return KeyEventResult.skipRemainingHandlers;
  }

  void _onTextInput(TextEditingDelta delta) {
    if (mounted) {
      _updateKeywordFromDocument();
    }
  }

  void _updateKeywordFromDocument() {
    final editorState = widget.editorState;
    final start = _queryStart;
    final selection = editorState.selection;
    final composing = _composingRange;
    if (start == null ||
        selection == null ||
        !selection.isSingle ||
        (composing == null && !selection.isCollapsed)) {
      widget.onExit();

      return;
    }
    final end = selection.end;
    // Some IMEs place the caret inside the composing range while editing it.
    final queryEnd = max(end.offset, composing?.end ?? end.offset);
    final text = editorState.getNodeAtPath(start.path)?.delta?.toPlainText();
    if (!listEquals(start.path, end.path) ||
        text == null ||
        queryEnd < start.offset ||
        queryEnd > text.length) {
      widget.onExit();

      return;
    }

    final query = text.substring(start.offset, queryEnd);
    if (composing != null || _showingComposingMatches || query != _keyword) {
      _filterItems(query, isComposing: composing != null);
    }
  }
}
