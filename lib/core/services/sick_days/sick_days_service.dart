/// Starts, extends and ends sick days, and keeps the schedule's rows as
/// [SickDaysStore] says (first month 3b, plan
/// docs/plans/2026-12-29-first-month-3b-sick-days.md).
library;

import '../../utils/ist_date.dart';
import '../day_swap/day_swap_rules.dart';
import '../hive_service.dart';
import '../no_gym/no_gym_rules.dart';
import '../no_gym/no_gym_service.dart';
import '../swap_service.dart';
import '../workout_write_service.dart';
import 'sick_days_rules.dart';
import 'sick_days_store.dart';

/// What Home shows. [today] counts when the days cover it.
typedef SickSpan = ({String last, int daysLeft, bool todayProtected});

class SickDaysService {
  SickDaysService._();
  static final SickDaysService instance = SickDaysService._();

  SickDaysStore get _store => SickDaysStore.instance;

  Future<bool>? _running;
  bool _again = false;

  Map<String, dynamic>? _row(String date) {
    final raw = HiveService.instance.workoutBox.get('schedule_$date');
    return raw is Map ? Map<String, dynamic>.from(raw) : null;
  }

  /// The sick days that hold today, null when today is none. [daysLeft] is 0 on
  /// the last one.
  SickSpan? current() {
    final days = _store.all();
    final today = istTodayStr();
    bool stands(String d) => days[d] != null && !days[d]!.ended;
    if (!stands(today)) return null;
    var last = today, left = 0;
    while (stands(DaySwapRules.addDays(last, 1))) {
      last = DaySwapRules.addDays(last, 1);
      left++;
    }
    return (
      last: last,
      daysLeft: left,
      todayProtected: days[today]!.isProtected,
    );
  }

  /// The days one tap would add, each protected or not: today and the next two,
  /// or, while sick, the three after the last.
  Map<String, bool> next({required bool isPro}) {
    final span = current();
    final from = span == null
        ? istTodayStr()
        : DaySwapRules.addDays(span.last, 1);
    final days = [
      for (var i = 0; i < kSickSpanDays; i++) DaySwapRules.addDays(from, i),
    ].where((d) => _row(d)?['status'] != 'completed').toList();
    return protectedSickDays(
      days,
      used: [
        for (final e in _store.all().entries)
          if (e.value.isProtected && !e.value.ended) e.key,
      ],
      limit: sickProtectedLimit(isPro: isPro),
    );
  }

  /// "I'm sick" and "3 more days".
  Future<void> add({required bool isPro}) async {
    final days = _store.all();
    for (final e in next(isPro: isPro).entries) {
      // An ended day's row is back, or [reconcile] below reads it as it stands.
      days[e.key] = SickDay(
        isProtected: e.value,
        original: days[e.key]?.original,
      );
    }
    _store.change(days);
    await reconcile();
  }

  /// "I'm better": today's and every later sick day ends.
  Future<void> better() async {
    final today = istTodayStr();
    _store.change({
      for (final e in _store.all().entries)
        e.key: e.key.compareTo(today) < 0 ? e.value : e.value.asEnded(),
    });
    await reconcile();
  }

  /// Makes the rows from today on what the store says, the days without a gym
  /// included. Safe to run at any time
  /// and again; a call during a run makes it go round once more. True when a
  /// row changed.
  Future<bool> reconcile() {
    if (_running != null) {
      _again = true;
      return _running!;
    }
    return _running = _run();
  }

  Future<bool> _run() async {
    var wrote = false, standing = false;
    await null; // `_running` is set before the end below can clear it
    try {
      do {
        _again = false;
        final today = istTodayStr();
        for (final date in _store.all().keys.toList()..sort()) {
          if (date.compareTo(today) < 0) continue;
          standing = true;
          if (await _bring(date)) wrote = true;
        }
        // A sick day that ended has its own workout back: a day without a gym
        // makes it a bodyweight one again.
        if (await NoGymService.instance.bring()) wrote = true;
        if (NoGymService.instance.current() != null) standing = true;
      } while (_again);
      // Also when nothing changed: the last push may have been offline, and the
      // server reminds by these rows.
      if (standing || wrote) SwapService.pushPlan();
      return wrote;
    } finally {
      _running = null;
    }
  }

  /// One date. The write service reads the row under its lock and asks for the
  /// row to store, null for none.
  Future<bool> _bring(String date) async {
    Map<String, dynamic>? written;
    final result = await WorkoutWriteService.instance.rewriteScheduled(
      date: DaySwapRules.utcDate(date),
      build: (live) => written = _rowFor(date, live),
    );
    return result.success && written != null;
  }

  Map<String, dynamic>? _rowFor(String date, Map<String, dynamic>? live) {
    final day = _store.all()[date];
    // Switched off, only what was ended is still put back.
    if (day != null && !day.ended && !SickDaysStore.enabled) return null;
    if (day == null || live == null || live['status'] == 'completed') {
      return null;
    }
    if (day.ended) {
      if (!isSickRow(live)) return null; // back already, or never sick
      final original = day.original;
      return day.isProtected && original != null
          ? {...original, 'date': date}
          : ({...live}..remove('reason'));
    }
    if (!day.isProtected) {
      return isSickRow(live) ? null : {...live, 'reason': kSickReason};
    }
    if (isSickRestRow(live)) return null;
    if (isSickRow(live) && DaySwapRules.isRest(live)) {
      // A late cloud status landed on the sick row: it holds no workout.
      return sickRestRow(live);
    }
    _keep(date, day, live);
    return sickRestRow(live);
  }

  void _keep(String date, SickDay day, Map<String, dynamic> row) {
    final original = {...row};
    if (isSickRow(original)) original.remove('reason');
    _store.change({..._store.all(), date: day.withOriginal(original)});
  }

  /// [row] as its day was planned, for whoever copies a past day into a later
  /// week: not the rest of a sick day, nor the bodyweight workout of a day
  /// without a gym. Any other row comes back as it is.
  Map<String, dynamic> asPlanned(Map<String, dynamic> row) {
    final day = _notSick(row);
    return gymRow(day) ?? day;
  }

  Map<String, dynamic> _notSick(Map<String, dynamic> row) {
    if (!isSickRow(row)) return row;
    final original = _store.all()[row['date']]?.original;
    return isSickRestRow(row) && original != null
        ? {...original, 'date': row['date']}
        : ({...row}..remove('reason'));
  }

  /// [WorkoutWriteService.upsertScheduled] asks before it stores [entry] on
  /// [date]. `row`: what to store instead; `refused`: nothing may be stored.
  ({Map<String, dynamic>? row, bool refused}) onWrite(
    String date,
    Map<String, dynamic> entry, {
    required bool rebuild,
  }) {
    const asIs = (row: null, refused: false);
    if (entry['status'] == 'completed' ||
        date.compareTo(istTodayStr()) < 0 ||
        !SickDaysStore.enabled) {
      return asIs;
    }
    final day = _store.on(date);
    if (day == null) return asIs;
    if (!day.isProtected) {
      return (row: {...entry, 'reason': kSickReason}, refused: false);
    }
    // The sick row itself, changed (a skip), is no plan for the day either.
    if (!rebuild || isSickRow(entry)) return (row: null, refused: true);
    _keep(date, day, {...entry, 'date': date});
    return (row: sickRestRow({...entry, 'date': date}), refused: false);
  }
}
