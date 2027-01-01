// TODAY'S MEALS with the days before it (docs/plans/meal-history-by-day.md):
// the title with its arrows and calendar, then today's own card or a past day.
// Only this section follows the chosen day; the rest of the page is today.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/spacing.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/core/utils/single_flight.dart';
import 'package:icanbefitter/shared/widgets/error_state.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

import '../providers/meals_by_day_provider.dart';
import '../providers/nutrition_provider.dart';
import '../services/past_meals.dart';
import 'history/history_common.dart' show groupedInt;
import 'meal_day_picker_sheet.dart';
import 'past_meal_card.dart';

class MealsByDaySection extends ConsumerStatefulWidget {
  const MealsByDaySection({super.key, required this.today});

  /// What the section shows on today.
  final Widget today;

  @override
  ConsumerState<MealsByDaySection> createState() => _MealsByDaySectionState();
}

class _MealsByDaySectionState extends ConsumerState<MealsByDaySection> {
  /// The slot of the opened meal of a past day.
  String? _open;

  /// This section's own bar while it is on screen, kept with the messenger that
  /// shows it: a section scrolled away and back is a new State, the bar is not.
  /// The next one takes it away first, or the bars would queue past the undo
  /// window; the bar of a deleted meal is left alone.
  static final _barOnScreen =
      Expando<ScaffoldFeatureController<SnackBar, SnackBarClosedReason>>();

  @override
  Widget build(BuildContext context) {
    final todayKey = istTodayStr();
    final viewed = ref.watch(mealsViewDayProvider);
    // Every day starts closed, the same one a second time too.
    ref.listen(mealsViewDayProvider, (_, _) => setState(() => _open = null));
    final day =
        viewed == null || viewed.compareTo(todayKey) >= 0 ? null : viewed;
    // A read that fails costs the arrows, never today's own card.
    final days = _read(() => ref.watch(mealDaysProvider)) ??
        (firstDay: null, logged: const <String>{});
    final first = days.firstDay ?? todayKey;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _title(day, first, todayKey, days),
        Padding(
          padding:
              const EdgeInsets.symmetric(horizontal: AppSpacing.screenPadding),
          child: day == null ? widget.today : _pastDay(day),
        ),
      ],
    );
  }

  T? _read<T>(T Function() read) {
    try {
      return read();
    } catch (e) {
      final text = '$e';
      unawaited(ErrorTelemetry.logEvent('nutrition_meals_tab_build_failed',
          message: 'past day: '
              '${text.length > 400 ? text.substring(0, 400) : text}'));
      return null;
    }
  }

  Widget _title(String? day, String first, String todayKey, MealDays days) {
    final view = ref.read(mealsViewDayProvider.notifier);
    final shown = day ?? todayKey;
    final hasPast = first.compareTo(todayKey) < 0;
    return Padding(
      padding: const EdgeInsets.only(left: AppSpacing.gutter, right: 10),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              container: true, // else it reads out what is beside it as well
              header: true,
              liveRegion: true,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  mealsDayTitle(shown, todayKey),
                  style: AppTypography.mono.copyWith(
                    color:
                        day == null ? AppColors.textMute : AppColors.textPrimary,
                  ),
                ),
              ),
            ),
          ),
          _button('Day before', Icons.chevron_left,
              shown.compareTo(first) > 0 ? () => view.step(-1) : null),
          _button(
              'Pick a day',
              Icons.calendar_today_outlined,
              hasPast
                  ? () async {
                      final picked = await showMealDayPicker(context,
                          days: days, shown: shown, today: todayKey);
                      if (picked != null && mounted) view.show(picked);
                    }
                  : null,
              size: 18),
          _button('Day after', Icons.chevron_right,
              day == null ? null : () => view.step(1)),
        ],
      ),
    );
  }

  Widget _button(String tooltip, IconData icon, VoidCallback? onPressed,
          {double size = 24}) =>
      IconButton(
        tooltip: tooltip,
        icon: Icon(icon, size: size),
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints.tightFor(width: 44, height: 44),
        color: AppColors.accent,
        disabledColor: AppColors.textGhost,
        onPressed: onPressed,
      );

  Widget _pastDay(String dayKey) {
    final day = _read(() => ref.watch(pastDayProvider(dayKey)));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (day == null)
          ErrorState(
            title: 'Failed to load this day',
            onRetry: () => ref.invalidate(dailyNutritionProvider),
          )
        else if (day.isEmpty)
          Container(
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(vertical: 26, horizontal: 14),
            decoration: BoxDecoration(
              color: AppColors.card,
              border: Border.all(color: AppColors.line2),
              borderRadius: BorderRadius.circular(AppRadius.card),
            ),
            child: Text('Nothing logged on this day.',
                style: AppTypography.body.copyWith(color: AppColors.textDim)),
          )
        else ...[
          _dayLine(day),
          const SizedBox(height: 10),
          for (final s in day.slots) ...[
            PastMealCard(
              key: ValueKey('past_${s.slot}'),
              slot: s,
              open: _open == s.slot,
              onToggle: () =>
                  setState(() => _open = _open == s.slot ? null : s.slot),
              onRelog: () => _logAgain(dayKey, s),
            ),
            if (s != day.slots.last) const SizedBox(height: 6),
          ],
        ],
        const SizedBox(height: 10),
        WardButton(
          label: 'BACK TO TODAY',
          variant: WardButtonVariant.ghost,
          onPressed: ref.read(mealsViewDayProvider.notifier).today,
        ),
      ],
    );
  }

  /// `1,715 of 2,000 kcal · 105 of 140 g protein`, or what was logged alone.
  Widget _dayLine(PastDay d) {
    final strong = AppTypography.body.copyWith(fontWeight: FontWeight.w600);
    String of(int? target) => target == null ? '' : ' of ${groupedInt(target)}';
    return Text.rich(
      TextSpan(
        style: AppTypography.body.copyWith(color: AppColors.textDim),
        children: [
          TextSpan(text: groupedInt(d.kcal), style: strong),
          TextSpan(text: '${of(d.targetKcal)} kcal · '),
          TextSpan(text: '${d.protein}', style: strong),
          TextSpan(
              text: '${of(d.targetProtein)} g protein'
                  '${d.targetKcal == null ? ' logged' : ''}'),
        ],
      ),
    );
  }

  Future<void> _logAgain(String dayKey, PastSlot slot) async {
    // Taken before the await: `ref` throws once the page is gone.
    final messenger = ScaffoldMessenger.of(context);
    final relogger = ref.read(mealReloggerProvider);
    final view = ref.read(mealsViewDayProvider.notifier);
    final done = await SingleFlight.run('relog|$dayKey|${slot.slot}',
        () => relogger.relog(logKeys: slot.relogKeys));
    // Null: the first tap is still saving; it decides. Not `mounted`: scrolled
    // away meanwhile, the meal is saved all the same and needs its UNDO.
    if (done == null) return;
    final receipt = done.receipt;
    if (!done.result.success || receipt == null) {
      _say(messenger, 'Could not add this meal. Please try again.');
      return;
    }
    view.today();
    _say(messenger,
        "Added to today's ${slot.slot == 'snack' ? 'snacks' : slot.slot}",
        undo: () => unawaited(relogger.undo(receipt)));
  }

  static void _say(ScaffoldMessengerState messenger, String text,
      {VoidCallback? undo}) {
    if (_barOnScreen[messenger] != null) messenger.hideCurrentSnackBar();
    late final ScaffoldFeatureController<SnackBar, SnackBarClosedReason> bar;
    bar = messenger.showSnackBar(SnackBar(
      backgroundColor: AppColors.card,
      duration: Duration(seconds: undo == null ? 4 : 10),
      persist: false, // OI-676: an action bar ignores its duration otherwise
      onVisible: () => _barOnScreen[messenger] = bar,
      content: Text(text,
          style: AppTypography.body.copyWith(fontWeight: FontWeight.w600)),
      action: undo == null
          ? null
          : SnackBarAction(
              label: 'UNDO', textColor: AppColors.accent, onPressed: undo),
    ));
    unawaited(bar.closed.then((_) {
      if (identical(_barOnScreen[messenger], bar)) {
        _barOnScreen[messenger] = null;
      }
    }));
  }
}

/// Takes the page back to today's meals when it goes out of sight: another tab
/// (the shell keeps the hidden ones and turns `TickerMode` off) or a page on
/// top. A bottom sheet does not. It wraps the whole list, because a section
/// scrolled away is disposed and could not see it.
class MealsDayResetWhenHidden extends ConsumerStatefulWidget {
  const MealsDayResetWhenHidden({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<MealsDayResetWhenHidden> createState() =>
      _MealsDayResetWhenHiddenState();
}

class _MealsDayResetWhenHiddenState
    extends ConsumerState<MealsDayResetWhenHidden> {
  bool _visible = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final visible = TickerMode.valuesOf(context).enabled;
    if (_visible && !visible) {
      // A provider must not change while the tree is building.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_visible) ref.read(mealsViewDayProvider.notifier).today();
      });
    }
    _visible = visible;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
