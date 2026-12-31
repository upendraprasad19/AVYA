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
