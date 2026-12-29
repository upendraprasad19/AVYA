/// Bodyweight workouts while the user has no gym (first month 3c, plan
/// docs/plans/2026-12-29-first-month-3c-no-gym.md). The period lives beside the
/// sick days ([SickDaysStore.noGym]); the rows follow it.
library;

import '../../utils/ist_date.dart';
import '../day_swap/day_swap_rules.dart';
import '../hive_service.dart';
import '../sick_days/sick_days_rules.dart';
import '../sick_days/sick_days_service.dart';
import '../sick_days/sick_days_store.dart';
import '../workout_write_service.dart';
import 'bodyweight_week.dart';
import 'no_gym_rules.dart';

class NoGymService {
  NoGymService._();
  static final NoGymService instance = NoGymService._();

  /// "3 more days".
  static const int moreDays = 3;
  static const String killSwitch = 'disable_no_gym';
  static const String _prefix = 'schedule_';

  SickDaysStore get _store => SickDaysStore.instance;

  static bool get enabled {
    try {
      return HiveService.instance.configBox.get(killSwitch) != true;
    } catch (_) {
      return true;
    }
  }

  /// The period that is running or about to start.
  NoGym? current() {
    final period = _store.noGym;
    return !enabled ||
            period == null ||
            period.until.compareTo(istTodayStr()) < 0
        ? null
        : period;
  }

  /// No gym on [days] days from [from] on.
  Future<void> start(String from, int days) async {
    _store.changeNoGym(NoGym(
      from: from,
      until: DaySwapRules.addDays(from, days - 1),
      asks: days > 1,
    ));
    await SickDaysService.instance.reconcile();
  }

  /// "3 more days", asked on the last one.
  Future<void> more() async {
    final period = current();
    if (period == null) return;
    _store.changeNoGym(NoGym(
      from: period.from,
      until: DaySwapRules.addDays(period.until, moreDays),
      asks: true,
    ));
    await SickDaysService.instance.reconcile();
  }

  /// "I have a gym again".
  Future<void> gymAgain() async {
    _store.changeNoGym(null);
    await SickDaysService.instance.reconcile();
  }

  /// The rows [start] would change, as they would be. [moved]: the missed
  /// workout that moves to `to` first.
  List<Map<String, dynamic>> preview(
    String from,
    int days, {
    ({String day, String to})? moved,
  }) =>
      [
        for (var i = 0; i < days; i++)
          ?_bodyweight(
            DaySwapRules.addDays(from, i),
            _row(moved?.to == DaySwapRules.addDays(from, i)
                ? moved!.day
                : DaySwapRules.addDays(from, i)),
          ),
      ];

  Map<String, dynamic>? _row(String date) {
    final raw = HiveService.instance.workoutBox.get('$_prefix$date');
    return raw is Map ? Map<String, dynamic>.from(raw) : null;
  }

  Map<String, dynamic>? _bodyweight(String date, Map<String, dynamic>? row) {
    if (row == null || !goesBodyweight(row)) return null;
    final content = _contentFor(row);
    return content == null ? null : {...bodyweightRow(row, content), 'date': date};
  }

  /// Makes the planned rows from today on what the period says: bodyweight
  /// inside it, the gym workout outside. `SickDaysService.reconcile` runs it, on
  /// each change and at every return to the app. True when a row changed.
  Future<bool> bring() async {
    final today = istTodayStr();
    final dates = [
      for (final key in HiveService.instance.workoutBox.keys)
        if (key is String && key.startsWith(_prefix))
          if (key.substring(_prefix.length) case final date
              when date.compareTo(today) >= 0 &&
                  _asItShouldBe(date, _row(date)) != null)
            date,
    ];
    var wrote = false;
    for (final date in dates) {
      Map<String, dynamic>? written;
      final result = await WorkoutWriteService.instance.rewriteScheduled(
        date: DaySwapRules.utcDate(date),
        build: (live) => written = _asItShouldBe(date, live),
      );
      wrote = wrote || result.success && written != null;
    }
    return wrote;
  }

  /// [row] changed to what [date] asks for, null when it is that already.
  Map<String, dynamic>? _asItShouldBe(String date, Map<String, dynamic>? row) {
    if (row == null || row['status'] != 'planned' || isSickRow(row)) return null;
    if (enabled && (_store.noGym?.covers(date) ?? false)) {
      return _bodyweight(date, row);
    }
    return gymRow(row);
  }

  /// [WorkoutWriteService.upsertScheduled] asks before it stores [entry]: a plan
  /// built during the period is a bodyweight one there. Null: store it as it is.
  Map<String, dynamic>? onWrite(String date, Map<String, dynamic> entry) =>
      date.compareTo(istTodayStr()) < 0 ? null : _asItShouldBe(date, entry);

  // ── The bodyweight workouts ────────────────────────────────────

  /// The bodyweight workout for the day [row] is of the week: the same day of
  /// the same split.
  Map<String, dynamic>? _contentFor(Map<String, dynamic> row) {
    final days = BodyweightWeek.instance.days();
    if (days.isEmpty) return null;
    final index = row['workout_day_index'];
    final byName = days.indexWhere(
        (d) => d['workout_name'] == row['workout_name']);
    final day = index is int
        ? index
        : byName >= 0
            ? byName
            : DaySwapRules.utcDate(row['date'] as String).weekday - 1;
    return days[day % days.length];
  }
}
