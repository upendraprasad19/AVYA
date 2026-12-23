import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/utils/detraining.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';

import '../user_repository.dart';
import 'asked_reps_reader.dart';
import 'next_load.dart';
import 'plan_engine_flags.dart';

/// Stage 0: Reads exercise logs from Hive for Phase 2+ to suggest starting weights.
///
/// Called before plan generation to provide log-aware progression.
///
/// 2026-05-31 — AUTOREGULATED load (replaces the old flat "+5kg lower / +2.5kg
/// upper on the 4-week max"). For each exercise we read the MOST RECENT logged
/// session's top set (across full history, not a 4-week window — so an exercise
/// that reappears after a gap still progresses from where the user left off),
/// then decide progress / hold / back-off from how that session went:
///   - reps >= 10 (hit the hypertrophy range with room to spare) → PROGRESS
///     (+5kg lower / +2.5kg upper).
///   - 5 <= reps < 10 → HOLD (consolidate the current load before adding).
///   - reps < 5 (grinded it out) → small BACK-OFF to rebuild quality.
/// est-1RM (Epley: w·(1+reps/30)) is a safety ceiling — we never prescribe a
/// starting weight above the user's estimated single-rep max. This is what lets
/// a user keep progressing realistically across the open-ended post-phase-12
/// deployment cycles all the way to Lieutenant.
///
/// AS5a-1a: the per-lift rule itself is the pure [nextLoad] in
/// `next_load.dart`; this class finds the sessions, reads the switches, the
/// profile and the clock, and calls it.
class ProgressionResolver {
  /// Resolve suggested starting weights from last phase's exercise logs.
  ///
  /// Returns a map of exerciseName → suggested weight (kg).
  /// Only called for phase >= 2.
  static Map<String, double> resolve({
    required int phase,
    required List<String> exerciseNames,
    Map<String, String?> repRanges = const {},
    // W3.3 (Batch 11-A): plan exerciseName → library exercise_id, for the
    // INCLUSIVE id-OR-name match (flag-gated; empty/OFF → name-only).
    Map<String, String?> exerciseIds = const {},
  }) {
    if (phase <= 1) return {};

    final weights = <String, double>{};

    try {
      final workoutBox = HiveService.instance.workoutBox;
      final graded = PlanEngineFlags.gradedProgressionEnabled;
      // W3.3 (Batch 11-A): the id-keyed inclusive-match READER switch.
      final idMatch = PlanEngineFlags.exerciseIdHistoryEnabled;

      // Per exercise, the MOST RECENT logged session's top set (full history,
      // no 4-week window — an exercise reappearing after a gap still progresses
      // from where the user left off). SOLE source of base/est1rm/⑦a-decay.
      final lastSession = <String, _Session>{};
      // OI-730: the plan's own reps, and the days with a loaded lift.
      final prescribed = PlanEngineFlags.prescribedRepsProgressEnabled;
      final loggedDays = <DateTime>{};
      // W3.3 (Batch 11-A): parallel id-keyed index (only non-empty ids) for the
      // INCLUSIVE id-OR-name match. Null when the flag is OFF → name-only (byte-identical).
      final lastSessionById = idMatch ? <String, _Session>{} : null;

      // W2.1 (graded ON-only, ADDITIVE): all sessions per exercise → the top-2
      // distinct calendar days feed the 2-consecutive back-off gate. NEVER feeds
      // base/est1rm, so flag-OFF stays byte-identical + ⑦a is untouched.
      final allByExercise = graded ? <String, List<LoggedTopSet>>{} : null;
      // W3.3: parallel id-keyed graded index (graded ∧ idMatch only).
      final allById = (graded && idMatch) ? <String, List<LoggedTopSet>>{} : null;

      for (final key in workoutBox.keys) {
        final keyStr = key.toString();
        if (!keyStr.startsWith('exlog_')) continue;

        final log = workoutBox.get(key);
        if (log is! Map) continue;

        final dateStr = log['date'] as String?;
        if (dateStr == null) continue;
        final date = DateTime.tryParse(dateStr);
        if (date == null) continue;

        final name = log['exercise_name'] as String?;
        if (name == null) continue;

        final top = topSetOf(log, date);
        if (top == null) continue;

        final _Session row = (top: top, dateStr: dateStr, log: log);
        loggedDays.add(DateTime(date.year, date.month, date.day));
        final existing = lastSession[name];
        if (existing == null || date.isAfter(existing.top.date)) {
          lastSession[name] = row; // verbatim first-seen tie-break, UNCHANGED
        }
        if (allByExercise != null) {
          (allByExercise[name] ??= <LoggedTopSet>[]).add(top);
        }
        // W3.3 (Batch 11-A): mirror into the id-keyed indices (only non-empty ids).
        final logId = log['exercise_id'] as String?;
        if (logId != null && logId.isNotEmpty) {
          if (lastSessionById != null) {
            final exId = lastSessionById[logId];
            if (exId == null || date.isAfter(exId.top.date)) lastSessionById[logId] = row;
          }
          if (allById != null) {
            (allById[logId] ??= <LoggedTopSet>[]).add(top);
          }
        }
      }

      // W2.1 (graded ON-only): read the profile ONCE (not per-exercise) for the
      // beginner auto-linear window — RAW `fitness_experience` (NOT effectiveExp,
      // which widens at phase≥3, silently closing the window) + training-age from
      // `onboarding_completed_at`. `DateTime.tryParse` (NOT parse): a null/malformed
      // ts ⇒ not-linear (realistically null on restored phase-2+ profiles).
      final beginnerLinear = graded && beginnerLinearNow();
      // AS5a-1b: the founder's beginner rule, read once per call.
      final beginnerNeedsReps = PlanEngineFlags.learnedNextLoadEnabled;

      // Match exercise names from the new plan to logged history + autoregulate.
      for (final exerciseName in exerciseNames) {
        // W3.3 (Batch 11-A): INCLUSIVE id-OR-name match — the MORE-RECENT of the
        // id-matched + name-matched most-recent session (so a pre-flag name-log +
        // a post-flag id-log both count, no split-history loss). Flag-OFF →
        // lastSessionById null → byId null → name-only (byte-identical).
        final byName = lastSession[exerciseName];
        final planId = lastSessionById == null ? null : exerciseIds[exerciseName];
        final byId =
            (lastSessionById != null && planId != null && planId.isNotEmpty)
                ? lastSessionById[planId]
                : null;
        final last = byId == null
            ? byName
            : (byName == null
                ? byId
                : (byId.top.date.isAfter(byName.top.date) ? byId : byName));
        if (last == null) continue;

        weights[exerciseName] = nextLoad(
          exerciseName: exerciseName,
          last: last.top,
          // W3.3 (Batch 11-A): union name-matched + id-matched sessions (the
          // graded rule's top-2-DISTINCT-days de-dup collapses any overlap).
          // Empty when not graded: only the graded rule reads them.
          sessions: [
            ...(allByExercise?[exerciseName] ?? const <LoggedTopSet>[]),
            if (allById != null && planId != null && planId.isNotEmpty)
              ...(allById[planId] ?? const <LoggedTopSet>[]),
          ],
          repRange: repRanges[exerciseName],
          beginnerLinear: beginnerLinear,
          beginnerNeedsReps: beginnerNeedsReps,
          graded: graded,
          // ⑦(a) detraining decay (Batch 3b-i): a user resuming after a
          // training gap restarts lighter.
          decayFactor: PlanEngineFlags.detrainingDecayEnabled &&
                  !(prescribed && _leftOutByThePlan(last.top.date, loggedDays))
              ? detrainingFactorSince(last.dateStr)
              : 1.0,
          askedReps: prescribed ? askedRepsOf(last.log) : null,
        ).weight;
      }
    } catch (e, st) {
      // H-42 (audit-2026-05-11) — silent failure here means the plan
      // generator silently falls back to the default starting weight
      // for every exercise. Surface the error remotely so we can spot
      // Hive corruption / schema drift before it tanks user plans.
      debugPrint('[ProgressionResolver] Error reading Hive logs: $e');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'progression_resolver_hive_read'));
    }

    return weights;
  }

  /// Whether the profile is in the beginner window today. OWN try/catch (W2.1 F6,
  /// matching the flag getter): getProfile() reads the GuardedBox-wrapped
  /// userBox, which can throw on a session-state desync, and a stored value of
  /// another type fails its cast. Left un-guarded the throw would empty the
  /// WHOLE progression map; localized, it only closes the beginner window.
  /// nowWall() (the clock seam), NOT raw DateTime.now(): training-age is a "how
  /// long since onboarding" read, so the dev-panel time-travel + year-sim harness
  /// must fast-forward it in one place (ist_date.dart :59-64).
  static bool beginnerLinearNow() {
    try {
      return beginnerLinearOf(UserRepository.instance.getProfile(), nowWall());
    } catch (_) {
      return false;
    }
  }

  /// OI-730: the lift's gap is the plan's, not the user's. In plans of up to 5
  /// days the weeks alternate, so a lift of weeks 1 and 3 is 9 to 14 days old
  /// when the next phase is built; 17 leaves room to open the app a few days
  /// late. The user did train: loaded lifts on 2 different days of the last 7.
  static bool _leftOutByThePlan(DateTime last, Set<DateTime> loggedDays) {
    final today = DateTime.tryParse(istTodayStr());
    if (today == null) return false;
    int gap(DateTime d) =>
        today.difference(DateTime(d.year, d.month, d.day)).inDays;
    final lift = gap(last);
    if (lift < 8 || lift > 17) return false;
    return loggedDays.where((d) => gap(d) <= 7).length >= 2;
  }

  /// ⑦(a) detraining decay factor by the IST day-gap since [dateStr] (the raw
  /// `exlog_*` date-only string, already written via `istDateStr`). Reduce-only:
  /// ≤7d → 1.0 · 8–21d → 0.925 (−7.5%) · 22–35d → 0.825 (−17.5%) · >35d → 0.5.
  /// Returns 1.0 (no decay) when the date is missing/unparseable (safe default).
  static double detrainingFactorSince(String? dateStr) {
    if (dateStr == null) return 1.0;
    final last = DateTime.tryParse(dateStr);
    // istTodayStr() is a date-only IST string; parsing both date-only makes the
    // device time-zone cancel — do NOT re-zone `dateStr` (it is ALREADY IST;
    // re-zoning double-shifts east-of-IST devices — Test #11.1 class).
    final today = DateTime.tryParse(istTodayStr());
    if (last == null || today == null) return 1.0;
    final gapDays = today.difference(last).inDays;
    // Shared band table (⑦b reuses it from an int gap) — one copy, #1 bug class.
    return detrainingFactorForGap(gapDays);
  }
}

/// One logged session's top set, its row and its RAW `exlog_*` `date` string (already an
/// IST date-only value written via `istDateStr`). The string is used for the
/// ⑦(a) gap so we NEVER re-zone an already-IST date (which would double-shift
/// east-of-IST devices — Test #11.1 class).
typedef _Session = ({LoggedTopSet top, String dateStr, Map log});
