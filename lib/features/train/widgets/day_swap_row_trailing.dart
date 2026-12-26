// lib/features/train/widgets/day_swap_row_trailing.dart
//
// The Train week-list row's day-swap controls (spec §6.1): the ⇅ affordance
// that opens the shared picker (Task 24) and the small gold ⇄ "moved" mark
// drawn beside the workout name ([DaySwapMovedMark], founder 2026-12-16: the
// same mark as Home's calendar cell, so a long name or a TODAY chip can never
// squeeze the name away, diagnose 5d2f8a). Self-contained — reads its own DaySwapDayState via
// daySwapWeekProvider — so week_rows.dart (a `part of screen.dart` file
// with no imports of its own) only needs `screen.dart` to import THIS
// widget, not every day_swap/* type individually.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:icanbefitter/core/services/day_swap/day_swap_copy.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_result.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_rules.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/theme/colors.dart';

import '../providers/day_swap_provider.dart';
import 'swap_picker_sheet.dart';

/// True unless the Train-UI kill switch (spec §11
/// `disable_day_swap_train_ui`) is set. Shared by all three day-swap Train
/// widgets in this directory.
bool daySwapTrainUiEnabled() =>
    HiveService.instance.configBox.get('disable_day_swap_train_ui') != true;

/// The ⇄ mark beside a Train row's workout name. Reads the row's RAW
/// `is_swapped` (the Home calendar's rule, `weekly_calendar.dart`): a moved day
/// keeps the mark after it is completed. Display of past state, so the kill
/// switch `disable_day_swap_train_ui` never hides it.
class DaySwapMovedMark extends ConsumerWidget {
  const DaySwapMovedMark({super.key, required this.date});

  /// IST date `YYYY-MM-DD` of this row.
  final String date;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final week = ref.watch(daySwapWeekProvider(DaySwapRules.mondayOf(date)));
    final row = week.where((d) => d.date == date).firstOrNull?.row;
    if (row == null || row['is_swapped'] != true) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(left: 6),
      child: Semantics(
        label: 'Moved',
        child: Icon(
          Icons.swap_horiz,
          key: ValueKey('train_moved_mark_$date'),
          size: 14,
          color: AppColors.accent,
        ),
      ),
    );
  }
}

/// The workout name plus its ⇄ mark, the Train row's flexible cell. The mark
/// keeps its width and the name ellipsizes before it. A cell narrower than
/// [kMinNameCellWidth] (a long IN PROGRESS chip beside a moved day on a narrow
/// phone, or a large text scale) draws nothing: the mark cannot shrink, so a
/// narrower Row would overflow. [date] is null for a day with no calendar date.
class DaySwapNameCell extends StatelessWidget {
  const DaySwapNameCell(
      {super.key, required this.name, required this.style, this.date});

  /// Narrowest cell that can hold the 14 dp mark and its 6 dp gap.
  static const double kMinNameCellWidth = 24;

  final String name;
  final TextStyle style;
  final String? date;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      if (c.maxWidth < kMinNameCellWidth) return const SizedBox.shrink();
      return Row(children: [
        Flexible(
          child: Text(name,
              style: style, maxLines: 2, overflow: TextOverflow.ellipsis),
        ),
        if (date != null) DaySwapMovedMark(date: date!),
      ]);
    });
  }
}

/// The ⇅ button, exactly 32 dp, or nothing for a day that cannot move (and with
/// the kill switch set). No placeholder: a row with no ⇅ has nothing to line up,
/// and a reserved empty slot took 32 dp from the name and tipped the 360 dp
/// IN PROGRESS row of `train_logged_so_far_behavioral_test.dart` into overflow.
class DaySwapRowTrailing extends ConsumerWidget {
  const DaySwapRowTrailing({super.key, required this.date});

  /// IST date `YYYY-MM-DD` of this row.
  final String date;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final weekStart = DaySwapRules.mondayOf(date);
    final week = ref.watch(daySwapWeekProvider(weekStart));
    final state = week.firstWhere((d) => d.date == date,
        orElse: () => DaySwapDayState(
            date: date,
            row: null,
            lock: DaySwapRefusal.noRow,
            isMoved: false,
            title: ''));
    final enabled = daySwapTrainUiEnabled();

    if (!(enabled && state.movable)) return const SizedBox.shrink();
    return Semantics(
      label: DaySwapCopy.swapSemanticsLabel(date),
      button: true,
      // Exactly 32 dp: the IconButton alone measured 34 dp, which broke the
      // column of ⇅ icons.
      child: SizedBox(
        width: 32,
        height: 32,
        child: IconButton(
          icon: const Icon(Icons.swap_vert, size: 18, color: AppColors.accent),
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
          onPressed: () => SwapPickerSheet.show(context,
              sourceDate: date, origin: DaySwapOrigin.trainPicker),
        ),
      ),
    );
  }
}
