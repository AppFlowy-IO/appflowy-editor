import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:appflowy_editor/src/editor/editor_component/service/selection/mobile_selection_service.dart';
import 'package:appflowy_editor/src/editor/editor_component/service/scroll/desktop_scroll_service.dart';
import 'package:appflowy_editor/src/editor/editor_component/service/scroll/mobile_scroll_service.dart';
import 'package:appflowy_editor/src/editor/toolbar/mobile/utils/keyboard_height_observer.dart';
import 'package:appflowy_editor/src/editor/util/platform_extension.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

class ScrollServiceWidget extends StatefulWidget {
  const ScrollServiceWidget({
    super.key,
    required this.editorScrollController,
    required this.child,
  });

  final EditorScrollController editorScrollController;

  final Widget child;

  @override
  State<ScrollServiceWidget> createState() => _ScrollServiceWidgetState();
}

class _ScrollServiceWidgetState extends State<ScrollServiceWidget>
    implements AppFlowyScrollService {
  final _forwardKey =
      GlobalKey(debugLabel: 'forward_to_platform_scroll_service');
  late AppFlowyScrollService forward =
      _forwardKey.currentState as AppFlowyScrollService;

  late EditorState editorState = context.read<EditorState>();

  @override
  late ScrollController scrollController = ScrollController();

  Selection? lastSelection;
  double? _viewportDimension;

  @override
  void initState() {
    super.initState();
    editorState.selectionNotifier.addListener(_onSelectionChanged);
  }

  @override
  void dispose() {
    scrollController.dispose();
    editorState.selectionNotifier.removeListener(_onSelectionChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Provider.value(
      value: widget.editorScrollController,
      child: NotificationListener<ScrollMetricsNotification>(
        onNotification: _onScrollMetricsChanged,
        child: Builder(
          builder: (context) {
            if (PlatformExtension.isDesktopOrWeb) {
              return _buildDesktopScrollService(context);
            } else if (PlatformExtension.isMobile) {
              return _buildMobileScrollService(context);
            }
            throw UnimplementedError();
          },
        ),
      ),
    );
  }

  Widget _buildDesktopScrollService(
    BuildContext context,
  ) {
    return DesktopScrollService(
      key: _forwardKey,
      child: widget.child,
    );
  }

  Widget _buildMobileScrollService(
    BuildContext context,
  ) {
    return MobileScrollService(
      key: _forwardKey,
      child: widget.child,
    );
  }

  bool _onScrollMetricsChanged(ScrollMetricsNotification notification) {
    if (notification.context !=
        editorState.scrollableState?.notificationContext) {
      return false;
    }
    final previous = _viewportDimension;
    _viewportDimension = notification.metrics.viewportDimension;
    final selection = editorState.selection;
    final keyboard = editorState.service.keyboardService;
    if (previous != null &&
        previous != _viewportDimension &&
        selection != null &&
        selection.isCollapsed &&
        View.of(context).viewInsets.bottom > 0 &&
        keyboard is KeyboardServiceWidgetState &&
        keyboard.textInputService.attached) {
      // Flutter emits this after layout. Rotation can move a focused paragraph
      // behind the keyboard without changing the document or its selection.
      _revealSelection(selection);
    }
    return false;
  }

  void _onSelectionChanged() {
    // should auto scroll after the cursor or selection updated.
    final selection = editorState.selection;
    final reason = editorState.selectionUpdateReason;
    // Remote transactions rebase the local selection so it stays valid, but
    // they must not make this client follow that selection in the viewport.
    if (selection == null ||
        reason == SelectionUpdateReason.remote ||
        reason == SelectionUpdateReason.selectAll) {
      return;
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (PlatformExtension.isMobile &&
          KeyboardHeightObserver.currentKeyboardHeight == 0) {
        // Wait for the keyboard before measuring the caret and visible viewport.
        Future.delayed(
          const Duration(milliseconds: 250),
          () => _revealSelection(selection),
        );
      } else {
        _revealSelection(selection);
      }
    });
  }

  void _revealSelection(Selection selection) {
    if (!mounted ||
        editorState.disableAutoScroll ||
        editorState.selection != selection ||
        editorState.selectionUpdateReason == SelectionUpdateReason.remote ||
        editorState.selectionUpdateReason == SelectionUpdateReason.selectAll) {
      return;
    }

    // Selection services own scrolling while a pointer or handle is dragged.
    final isDragging = PlatformExtension.isMobile
        ? isMobileSelectionDragging(editorState.selectionExtraInfo)
        : editorState.autoScroller?.scrolling ?? false;
    if (isDragging) {
      return;
    }

    final selectionRects = editorState.selectionRects();
    if (selectionRects.isEmpty) {
      return;
    }
    final previousSelection = lastSelection;
    lastSelection = selection;
    // Follow the leading edge when moving up within the same long block.
    final followStart = selection.isForward &&
        previousSelection?.isSingle == true &&
        previousSelection!.start.path.equals(selection.start.path);
    final rect = followStart ? selectionRects.first : selectionRects.last;
    editorState.autoScroller?.revealCaret(
      rect.centerRight,
      edgeOffset: editorState.autoScrollEdgeOffset,
    );
  }

  @override
  void disable() => forward.disable();

  @override
  double get dy => forward.dy;

  @override
  void enable() => forward.enable();

  @override
  double get maxScrollExtent => forward.maxScrollExtent;

  @override
  double get minScrollExtent => forward.minScrollExtent;

  @override
  double? get onePageHeight => forward.onePageHeight;

  @override
  int? get page => forward.page;

  @override
  void scrollTo(
    double dy, {
    Duration duration = const Duration(milliseconds: 150),
  }) =>
      forward.scrollTo(dy, duration: duration);

  @override
  void jumpTo(int index) => forward.jumpTo(index);

  @override
  void jumpToTop() {
    forward.jumpToTop();
  }

  @override
  void jumpToBottom() {
    forward.jumpToBottom();
  }

  @override
  void startAutoScroll(
    Offset offset, {
    double edgeOffset = 100,
    AxisDirection? direction,
    Duration? duration,
  }) {
    forward.startAutoScroll(
      offset,
      edgeOffset: edgeOffset,
      direction: direction,
      duration: duration,
    );
  }

  @override
  void stopAutoScroll() => forward.stopAutoScroll();

  @override
  void goBallistic(double velocity) => forward.goBallistic(velocity);
}
