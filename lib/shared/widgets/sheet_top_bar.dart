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
  const SheetTopBar({super.key, this.busy = false});

  /// A save is in flight: the close button is off until it has finished.
  final bool busy;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 44,
        child: Stack(
          children: [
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
