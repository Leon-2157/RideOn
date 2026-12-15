import 'package:flutter/material.dart';

/// Universal floating bottom sheet over maps that can be minimized or expanded
/// by tapping or swiping vertically on the top grey drag handle bar.
class CollapsibleMapSheet extends StatefulWidget {
  final Widget child;
  final Widget collapsedChild;
  final Color? backgroundColor;
  final EdgeInsetsGeometry expandedPadding;
  final EdgeInsetsGeometry collapsedPadding;
  final double maxExpandedHeightFactor;
  final Color handleColor;
  final bool useSafeAreaBottom;
  final bool scrollableExpanded;
  final bool initialCollapsed;
  final List<BoxShadow>? boxShadow;

  const CollapsibleMapSheet({
    super.key,
    required this.child,
    required this.collapsedChild,
    this.backgroundColor,
    this.expandedPadding = const EdgeInsets.fromLTRB(16, 0, 16, 20),
    this.collapsedPadding = const EdgeInsets.fromLTRB(16, 0, 16, 16),
    this.maxExpandedHeightFactor = 0.75,
    this.handleColor = const Color(0xFF828282),
    this.useSafeAreaBottom = true,
    this.scrollableExpanded = true,
    this.initialCollapsed = false,
    this.boxShadow,
  });

  @override
  State<CollapsibleMapSheet> createState() => _CollapsibleMapSheetState();
}

class _CollapsibleMapSheetState extends State<CollapsibleMapSheet> {
  late bool _isCollapsed;
  double _dragDelta = 0.0;

  @override
  void initState() {
    super.initState();
    _isCollapsed = widget.initialCollapsed;
  }

  void _toggleCollapsed() {
    setState(() => _isCollapsed = !_isCollapsed);
  }

  void _setCollapsed(bool collapsed) {
    if (_isCollapsed != collapsed) {
      setState(() => _isCollapsed = collapsed);
    }
  }

  void _onVerticalDragStart(DragStartDetails details) {
    _dragDelta = 0.0;
  }

  void _onVerticalDragUpdate(DragUpdateDetails details) {
    _dragDelta += details.delta.dy;
  }

  void _onVerticalDragEnd(DragEndDetails details) {
    final velocity = details.primaryVelocity ?? 0.0;
    if (velocity > 150 || _dragDelta > 24) {
      _setCollapsed(true);
    } else if (velocity < -150 || _dragDelta < -24) {
      _setCollapsed(false);
    }
    _dragDelta = 0.0;
  }

  @override
  Widget build(BuildContext context) {
    final screenHeight = MediaQuery.of(context).size.height;
    final bgColor =
        widget.backgroundColor ?? const Color(0xFFC6BCFF).withValues(alpha: 0.85);

    Widget expandedBody = Padding(
      padding: widget.expandedPadding,
      child: widget.child,
    );

    if (widget.scrollableExpanded) {
      expandedBody = Flexible(
        child: SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          child: expandedBody,
        ),
      );
    }

    Widget sheetContent = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Interactive Drag Handle Bar (tap or swipe down/up)
        GestureDetector(
          key: const Key('collapsible_map_sheet_handle'),
          behavior: HitTestBehavior.opaque,
          onTap: _toggleCollapsed,
          onVerticalDragStart: _onVerticalDragStart,
          onVerticalDragUpdate: _onVerticalDragUpdate,
          onVerticalDragEnd: _onVerticalDragEnd,
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 12),
            alignment: Alignment.center,
            child: Container(
              width: 44,
              height: 4.5,
              decoration: BoxDecoration(
                color: widget.handleColor,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          ),
        ),
        if (_isCollapsed)
          Padding(
            padding: widget.collapsedPadding,
            child: widget.collapsedChild,
          )
        else
          expandedBody,
      ],
    );

    if (widget.useSafeAreaBottom) {
      sheetContent = SafeArea(
        top: false,
        child: sheetContent,
      );
    }

    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      child: AnimatedSize(
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
        alignment: Alignment.bottomCenter,
        child: Container(
          constraints: BoxConstraints(
            maxHeight: screenHeight * widget.maxExpandedHeightFactor,
          ),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            boxShadow: widget.boxShadow ??
                const [
                  BoxShadow(
                    color: Color(0x1A000000),
                    blurRadius: 16,
                    offset: Offset(0, -4),
                  ),
                ],
          ),
          child: sheetContent,
        ),
      ),
    );
  }
}

