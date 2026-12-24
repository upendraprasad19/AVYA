// The day TODAY'S MEALS shows and what that day holds
// (docs/plans/meal-history-by-day.md). Only that section follows it: the ring,
// the water and every log button stay on today, which is why this is not
// `selectedDateProvider`.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/services/nutrition_write_service.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart'
    show restoreCompletedTickProvider;

import '../repositories/nutrition_repository.dart';
import '../services/nutrition_history.dart' show dayKeyOf, parseDayKey;
import '../services/past_meals.dart';
import 'nutrition_history_provider.dart' show dayTargetFor, kHistoryMaxDays;
import 'nutrition_provider.dart';

/// Every day with a meal, for the calendar's dots and the end of the arrows.
final mealDaysProvider = Provider<MealDays>((ref) {
  final token = ref.watch(authUserIdTokenProvider); // c4055a — rebuild on auth change
  // '<anon>' = no session to read (sign-out / account-swap window).
  if (token == '<anon>') return (firstDay: null, logged: const <String>{});
  // A restore; a meal logged, changed or removed, and the day rollover.
  ref.watch(restoreCompletedTickProvider);
  ref.watch(dailyNutritionProvider);
  return mealDaysOf(
      NutritionRepository.instance.nutritionRows(), istTodayStr(),
      maxDays: kHistoryMaxDays);
});

/// One past day by its IST key.
final pastDayProvider =
    Provider.autoDispose.family<PastDay, String>((ref, dayKey) {
  final token = ref.watch(authUserIdTokenProvider); // c4055a — rebuild on auth change
  final todayKey = istTodayStr();
  if (token == '<anon>') {
    return buildPastDay(
        dayKey: dayKey, todayKey: todayKey, rows: const [], target: null);
  }
  ref.watch(restoreCompletedTickProvider);
  ref.watch(dailyNutritionProvider);
  ref.watch(macroTargetsProvider);
  final repo = NutritionRepository.instance;
  return buildPastDay(
    dayKey: dayKey,
    todayKey: todayKey,
    rows: repo.loggedRowsForDay(dayKey),
    target: dayTargetFor(dayKey, repo.recordedTargets()),
  );
});

/// The day shown; null = today (so it needs no update at midnight). Another
/// account, or none, starts on today again.
class MealsViewDayNotifier extends Notifier<String?> {
  @override
  String? build() {
    ref.watch(authUserIdTokenProvider); // c4055a — rebuild on auth change
    return null;
  }

  void today() => state = null;

  void step(int days) {
    final from = parseDayKey(state ?? istTodayStr());
    if (from != null) show(dayKeyOf(from.add(Duration(days: days))));
  }

  /// [dayKey], kept between the first day with a meal and today.
  void show(String dayKey) {
    if (parseDayKey(dayKey) == null) return;
    final today = istTodayStr();
    final first = ref.read(mealDaysProvider).firstDay ?? today;
    final day = dayKey.compareTo(first) < 0 ? first : dayKey;
    state = day.compareTo(today) >= 0 ? null : day;
  }
}

final mealsViewDayProvider =
    NotifierProvider<MealsViewDayNotifier, String?>(MealsViewDayNotifier.new);

/// LOG AGAIN TODAY and its UNDO as the page calls them.
typedef MealRelogger = ({
  Future<({WriteResult result, RelogReceipt? receipt})> Function(
      {required List<String> logKeys}) relog,
  Future<int> Function(RelogReceipt receipt) undo,
});

/// The writer's two methods. The weekly chart is not in the writer's own
/// refresh list (`app.dart`), so it is refreshed here, with this provider's
/// `ref`: that outlives the page.
final mealReloggerProvider = Provider<MealRelogger>((ref) {
  final writer = NutritionWriteService.instance;
  void refreshWeek() {
    if (ref.mounted) ref.invalidate(weeklyNutritionProvider);
  }

  return (
    relog: ({required logKeys}) async {
      final done = await writer.relogMeals(logKeys: logKeys);
      if (done.result.success) refreshWeek();
      return done;
    },
    undo: (receipt) async {
      final removed = await writer.undoRelog(receipt);
      if (removed > 0) refreshWeek();
      return removed;
    },
  );
});
