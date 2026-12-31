import 'package:flutter/material.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/shared/widgets/sheet_handle.dart';

/// Below this room a sheet lets the bar scroll with its content.
const double kPinnedSheetBarMinHeight = 200;

/// The top of a bottom sheet a person can type into: the drag handle and a
/// visible way out.
///
/// The close button gives the caller what a swipe down gives it: the route is
/// popped with no result, through `maybePop`, so a `PopScope` is honoured.
/// Place it outside the sheet's scroll view so it cannot scroll away.
class SheetTopBar extends StatelessWidget {
  const SheetTopBar({
    super.key,
    this.busy = false,
    this.background,
    this.handle = true,
  });

  /// Painted behind the bar where content can pass under it, or where the
  /// sheet itself is transparent.
  final Color? background;

  /// False for a sheet that cannot be dragged.
  final bool handle;

  /// A save is in flight: the close button is off until it has finished.
  final bool busy;

  @override
  Widget build(BuildContext context) => Container(
        height: 44,
        color: background,
        child: Stack(
          children: [
            if (handle)
              const Align(
                alignment: Alignment.topCenter,
                child: SheetHandle(),
              ),
            Align(
              alignment: Alignment.centerRight,
              child: IconButton(
                onPressed: busy ? null : () => Navigator.maybePop(context),
                tooltip: 'Close',
                padding: EdgeInsets.zero,
                constraints:
                    const BoxConstraints.tightFor(width: 44, height: 44),
                icon: const Icon(Icons.close, size: 22),
                color: AppColors.textDim,
                disabledColor: AppColors.line2,
              ),
            ),
          ],
        ),
      );
}

/// A sheet whose fixed rows can be taller than the room left (small phone,
/// large text, keyboard up) keeps its layout at [minHeight] and scrolls as a
/// whole. With room to spare it lays out as if this were not there. The
/// structure never changes, so a focused field keeps its focus.
class ScrollWhenShort extends StatelessWidget {
  const ScrollWhenShort({
    super.key,
    required this.minHeight,
    required this.child,
  });

  final double minHeight;
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, box) => SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight:
                  box.maxHeight < minHeight ? minHeight : box.maxHeight,
            ),
            child: child,
          ),
        ),
      );
}

/// A sheet's content under the bar: the bar stays put, and by default the
/// content scrolls when it is taller than the room, so a sheet never
/// overflows.
class SheetFrame extends StatelessWidget {
  const SheetFrame({
    super.key,
    required this.child,
    this.busy = false,
    this.scrolls = true,
    this.background,
    this.handle = true,
  });

  final Widget child;
  final bool busy;

  /// False for content with its own list, or its own scroll above actions
  /// that stay in view.
  final bool scrolls;
  final Color? background;
  final bool handle;

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SheetTopBar(busy: busy, background: background, handle: handle),
          Flexible(
            child: scrolls ? SingleChildScrollView(child: child) : child,
          ),
        ],
      );
}

/// The bar pinned at the top of a sheet's own sliver list, so that dragging
/// the list still expands the sheet.
class SheetBarHeader extends SliverPersistentHeaderDelegate {
  const SheetBarHeader({required this.background});

  final Color background;

  @override
  double get minExtent => 44;

  @override
  double get maxExtent => 44;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlaps) =>
      SheetTopBar(background: background);

  @override
  bool shouldRebuild(SheetBarHeader oldDelegate) =>
      oldDelegate.background != background;
}
