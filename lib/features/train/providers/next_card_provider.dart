// The session the finish screen's next-workout card names (first month 1d).

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_result.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_rules.dart';
import 'package:icanbefitter/core/services/service_providers.dart';
import 'package:icanbefitter/core/services/sick_days/sick_days_rules.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart'
    show CalendarDayStatus, calendarDayStatusOf, nextSessionProvider, todayWorkoutProvider;

import '../services/next_card.dart';
import '../widgets/day_swap_row_trailing.dart' show daySwapTrainUiEnabled;
import 'day_swap_provider.dart';

typedef NextCard = ({DateTime date, String name, String focus, int days});

/// Today when today still stands planned (a session finished after midnight or
/// resumed from an earlier day is saved there, not on today), else Home's next
/// session. Null when none stands in the coming two weeks.
final nextCardProvider = Provider.autoDispose<NextCard?>((ref) {
  if (ref.watch(authUserIdTokenProvider) == '<anon>') return null;
  ref.watch(todayWorkoutProvider);
  final next = ref.watch(nextSessionProvider);
  final schedule = ref.read(workoutScheduleReadServiceProvider);
  final today = istMidnight(nowWall());
  final todayRow = schedule.getScheduleForDate(today);
  final todayName = todayRow?['workout_name'];
  final ({DateTime date, String name})? session =
      calendarDayStatusOf(todayRow, isPast: false, isToday: true) ==
                  CalendarDayStatus.planned &&
              !isSickRow(todayRow) &&
              todayName is String &&
              todayName.trim().isNotEmpty
          ? (date: today, name: todayName.trim())
          : next;
  if (session == null) return null;
  final focus = schedule.getScheduleForDate(session.date)?['workout_focus'];
  return (
    date: session.date,
    name: session.name,
    focus: focus is String ? focus.trim() : '',
    days: daysAhead(today, session.date),
  );
});

typedef MoveTarget = ({String date, RestRunWarning? warning});

/// Whether the workout on [date] can still be moved from the card: it is a
/// workout (not a rest day), the engine holds no lock on it and it is not past.
bool isMovableSource(List<DaySwapDayState> week, String date) {
  final state = week.where((d) => d.date == date).firstOrNull;
  return state != null &&
      state.lock == null &&
      !DaySwapRules.isRest(state.row) &&
      date.compareTo(istTodayStr()) >= 0;
}

/// The rest days of the source's own week the engine would move it to. Empty
/// hides Move day.
final moveDayTargetsProvider =
    Provider.autoDispose.family<List<MoveTarget>, String>((ref, source) {
  if (!daySwapTrainUiEnabled()) return const [];
  final weekStart = DaySwapRules.mondayOf(source);
  final week = ref.watch(daySwapWeekProvider(weekStart));
  // A swap made elsewhere spends the week's allowance: ask again then.
  ref.watch(daySwapAllowanceProvider(weekStart));
  if (!isMovableSource(week, source)) return const [];
  final controller = ref.read(daySwapControllerProvider);
  final targets = <MoveTarget>[];
  for (final day in week) {
    if (day.date == source || !DaySwapRules.isRest(day.row)) continue;
    final preview = controller.preview(source, day.date,
        origin: DaySwapOrigin.finishCard);
    if (preview.refusal != null) continue;
    targets.add((date: day.date, warning: preview.warning));
  }
  return targets;
});
