// The one picker of the usual workout time (first month 2c).

import 'package:flutter/material.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/core/utils/clock_text.dart';
import 'package:icanbefitter/core/utils/workout_times.dart';
import 'package:icanbefitter/shared/widgets/sheet_top_bar.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

/// The picked time as `HH:MM`, null when the list was closed. [stored] (from
/// `clockOf`) marks the nearest choice and is not changed by looking.
Future<String?> pickWorkoutTime(BuildContext context, {String? stored}) {
  final marked = stored == null ? null : nearestTimeChoice(stored);
  return showWardSheet<String>(
    context,
    tall: false,
    builder: (_) => SafeArea(
        child:
            SheetFrame(scrolls: false, child: _TimeList(marked: marked))),
  );
}

/// The times, opened at the marked one (else 6:00 AM).
class _TimeList extends StatefulWidget {
  const _TimeList({required this.marked});

  final String? marked;

  @override
  State<_TimeList> createState() => _TimeListState();
}

class _TimeListState extends State<_TimeList> {
  static const _row = 48.0;
  ScrollController? _controller;

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, box) {
          // Never past the end: a late time would open overscrolled.
          final at = workoutTimeChoices.indexOf(widget.marked ?? '06:00');
          final end = workoutTimeChoices.length * _row - box.maxHeight;
          _controller ??= ScrollController(
              initialScrollOffset: (at * _row).clamp(0, end < 0 ? 0 : end));
          return ListView.builder(
            controller: _controller,
            itemExtent: _row,
            itemCount: workoutTimeChoices.length,
            itemBuilder: (_, i) {
              final choice = workoutTimeChoices[i];
              final on = choice == widget.marked;
              return InkWell(
                onTap: () => Navigator.of(context).pop(choice),
                child: Center(
                  child: Text(
                    clockWords(choice),
                    style: AppTypography.body.copyWith(
                      color: on ? AppColors.accent : AppColors.textPrimary,
                      fontWeight: on ? FontWeight.w700 : FontWeight.w400,
                    ),
                  ),
                ),
              );
            },
          );
        },
      );
}
