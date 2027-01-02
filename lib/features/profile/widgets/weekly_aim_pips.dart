import 'package:flutter/material.dart';
import 'package:icanbefitter/core/theme/colors.dart';

/// One mark per day asked for, the days there are in gold.
class WeeklyAimPips extends StatelessWidget {
  const WeeklyAimPips({super.key, required this.have, required this.goal});

  final int have;
  final int goal;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          for (var i = 0; i < goal; i++)
            Expanded(
              child: Container(
                height: 4,
                margin: EdgeInsets.only(right: i == goal - 1 ? 0 : 4),
                color: i < have ? AppColors.accent : AppColors.line2,
              ),
            ),
        ],
      );
}
