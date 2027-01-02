import 'package:flutter/material.dart';
import 'package:icanbefitter/core/theme/colors.dart';

/// The short bar at the top middle of a bottom sheet, on a line of its own.
class SheetHandle extends StatelessWidget {
  const SheetHandle({super.key, this.top = 10});

  /// The space above it; 0 where the sheet has its own padding.
  final double top;

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(top: top),
        child: Center(
          heightFactor: 1,
          child: Container(
            width: 36,
            height: 4,
            decoration: BoxDecoration(
              color: AppColors.line2,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ),
      );
}
