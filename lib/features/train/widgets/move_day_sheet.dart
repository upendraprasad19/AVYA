// The finish screen's "Move day" sheet (first month 1d): the rest days of the
// week the next workout can move to. The day-swap engine decides and writes.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_allowance.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_copy.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_result.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_rules.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/spacing.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart'
    show subscriptionInfoProvider;
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';
import 'package:icanbefitter/shared/widgets/sheet_top_bar.dart';

import '../providers/day_swap_provider.dart';
import '../providers/next_card_provider.dart';
import '../services/next_card.dart';
import 'swap_picker_sheet.dart' show buildDaySwapToast;

class MoveDaySheet extends ConsumerStatefulWidget {
  const MoveDaySheet({super.key, required this.source, required this.name});

  /// IST date of the workout being moved, and its name.
  final String source;
  final String name;

  static Future<void> show(
    BuildContext context, {
    required String source,
    required String name,
  }) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.card,
    useSafeArea: true,
    builder: (_) => MoveDaySheet(source: source, name: name),
  );

  @override
  ConsumerState<MoveDaySheet> createState() => _MoveDaySheetState();
}

class _MoveDaySheetState extends ConsumerState<MoveDaySheet> {
  /// The days as they stood when the sheet opened, so a refusal stays
  /// readable beside the day that was tapped.
  late final List<MoveTarget> _targets;
  late final DayAllowance _allowance;
  bool _moving = false;
  String? _error;

  String get _weekStart => DaySwapRules.mondayOf(widget.source);

  @override
  void initState() {
    super.initState();
    _targets = ref.read(moveDayTargetsProvider(widget.source));
    _allowance = ref.read(daySwapAllowanceProvider(_weekStart));
  }

  @override
  Widget build(BuildContext context) {
    final week = ref.watch(daySwapWeekProvider(_weekStart));
    final open = isMovableSource(week, widget.source);
    final currentWeek = DaySwapRules.mondayOf(istTodayStr());
    // Not dismissed while the move writes: a tap on Keep must not look like
    // it cancelled a move that then happens.
    return PopScope(
      canPop: !_moving,
      child: SafeArea(
        child: SheetFrame(
          busy: _moving,
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.gutter),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (open) ...[
                  Text('Move ${widget.name}', style: AppTypography.h3),
                  const SizedBox(height: 4),
                  Text('Which day suits you?', style: AppTypography.body),
                  const SizedBox(height: 4),
                  Text(
                    moveDayCostLine(_allowance, currentWeekStart: currentWeek),
                    style: AppTypography.bodySm.copyWith(
                      color: AppColors.textDim,
                    ),
                  ),
                  const SizedBox(height: 12),
                  for (final target in _targets) _day(target),
                ],
                if (_error != null) ...[
                  Text(
                    _error!,
                    textAlign: TextAlign.center,
                    style: AppTypography.bodySm.copyWith(
                      color: AppColors.bad,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                WardButton(
                  label: 'Keep ${DaySwapCopy.weekdayLong(widget.source)}',
                  variant: WardButtonVariant.ghost,
                  onPressed: _moving ? null : () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _day(MoveTarget target) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: InkWell(
      onTap: () => _move(target.date),
      child: Container(
        constraints: const BoxConstraints(minHeight: 48),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: AppColors.bgRaise,
          borderRadius: BorderRadius.circular(AppRadius.sharp),
          border: Border.all(color: AppColors.line2),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              moveDayLabel(DateTime.parse(target.date)),
              style: AppTypography.body.copyWith(fontWeight: FontWeight.w700),
            ),
            if (target.warning != null)
              Text(
                DaySwapCopy.restRunWarningLine(target.warning!),
                style: AppTypography.bodySm.copyWith(color: AppColors.warn),
              ),
          ],
        ),
      ),
    ),
  );

  Future<void> _move(String date) async {
    if (_moving) return;
    final week = ref.read(daySwapWeekProvider(_weekStart));
    if (!isMovableSource(week, widget.source)) {
      // The day changed under the open sheet (midnight, a sync).
      setState(() => _error = 'This workout can no longer be moved.');
      return;
    }
    final before = {for (final d in week) d.date: d};
    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      _moving = true;
      _error = null;
    });
    final result = await ref
        .read(daySwapControllerProvider)
        .swap(
          dateA: widget.source,
          dateB: date,
          origin: DaySwapOrigin.finishCard,
        );
    if (result is DaySwapDone) {
      final currentWeek = DaySwapRules.mondayOf(istTodayStr());
      // A sheet dragged away is still mounted while it slides out: pop only
      // while it is the top route, never the screen below it.
      if (mounted && (ModalRoute.of(context)?.isCurrent ?? false)) {
        Navigator.of(context).pop();
      }
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          buildDaySwapToast(
            title: DaySwapCopy.toastTitle(widget.source, date),
            body: DaySwapCopy.toastBody(
              subject: DaySwapCopy.toastSubject(
                before[widget.source]!,
                before[date]!,
              ),
              today: istTodayStr(),
              after: result.allowanceAfter,
              currentWeekStart: currentWeek,
            ),
          ),
        );
      return;
    }
    if (!mounted) return;
    final isPro = ref.read(subscriptionInfoProvider).isPro;
    setState(() {
      _moving = false;
      _error = DaySwapCopy.errorFor(
        result,
        isPro: isPro,
        limit: isPro ? DaySwapAllowance.proLimit : DaySwapAllowance.freeLimit,
      );
    });
  }
}
