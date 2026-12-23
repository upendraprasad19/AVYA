// Batch 9 (W2.7) — phase-boundary volume titration.
//
// At a genuine FRESH phase advance, nudge each MAJOR MUSCLE GROUP's weekly
// direct-set volume by ±1, clamped by the session set budget's band and ledger
// (the weekly band, the per-session cap and the floor of 1), from
// phase-N evidence:
//   • per-GROUP e1RM trend (reuses the W2.4 e1RM scan construction + the shared
//     `sessionMaxE1rm`) — the per-muscle performance signal;
//   • GLOBAL readiness soreness (W2.3) — a SYSTEMIC damper, not a per-muscle
//     input (soreness is a single daily axis, `readiness.dart`), governing the
//     +1 direction ONLY.
//
// SAFE polarity: −1 (pull volume back) fires on demonstrated e1RM DECLINE alone;
// +1 (add volume) requires POSITIVE recovery evidence (enough readiness rows AND
// not systemically sore).
// The +1 also needs readiness to be ON: with `disable_readiness` set (collection
// stopped) old rows no longer count (`_recovered`, generator step 4 T4, the mirror of
// `PlateauScan`'s own readiness gate).
//
// Generator step 4 (OI-53, 2026-11-16, plan
// docs/plans/2026-11-16-generator-step4-titration-plateau.md): LIVE. Two seams:
//   • the kill switch `disable_volume_titration` → `resolveDeltas` returns `{}`.
//   • the ORCHESTRATOR only calls this when the caller opts in (a fresh advance,
//     `pins == null`) — coach-regen / edit-profile / previews / hotel / onboarding
//     never do → untouched.
// `applyToWeeks` keeps 2A's lead-first rule (T1: a +1 never takes a non-focus row past
// its day's lead + 1) and d65's trim order (T2: a -1 takes the most sets first, never
// below 2, the lead only when R2 still holds).
// AS5c-2 (dark): a group the user agreed to plan a set less for gets one set less
// than the answer above, never under -1 (`_withAcceptedSteps`).
// Empty deltas → `applyToWeeks` returns the SAME list reference → byte-identical.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/core/utils/readiness.dart';
import 'package:icanbefitter/features/train/services/volume_step_accepts.dart';
import 'package:icanbefitter/shared/repositories/exercise_repository.dart';

import 'budget_muscle_groups.dart';
import 'e1rm_history.dart';
import 'models.dart';
import 'muscle_groups.dart';
import 'plan_engine_flags.dart';
import 'plateau_scan.dart';
import 'sequencing_engine.dart';
import 'session_budget.dart';

class VolumeTitration {
  VolumeTitration._();

  /// Trailing IST-day window of `exlog_*` / `readiness_*` counted as CURRENT
  /// evidence (a phase is 28 days; the advance fires at the boundary). Mirrors
  /// `DeloadE1rmScan`'s 35-day recency bound.
  static const int _windowDays = 35;

  /// Minimum readiness check-ins in the window before a +1 bump is trusted.
  static const int _minReadinessSample = 3;

  /// Per-major-group set deltas (∈ {-1, +1}) for the NEXT phase, or `const {}`
  /// when the flag is OFF / phase < 2 / no evidence. Crash-safe (never throws).
  static Map<String, int> resolveDeltas({required int phase}) {
    try {
      if (!PlanEngineFlags.volumeTitrationEnabled || phase < 2) return const {};

      final cutoff =
          istDateStr(nowWall().subtract(const Duration(days: _windowDays)));

      // ── per-EXERCISE e1RM trend over the window (shared builder) ──
      // exerciseName -> (istDate -> max Epley e1RM that day). Batch 12-A extracted
      // this loop to `e1rm_history.dart` (ONE loop for deload + titration + plateau
      // — the #1 writer/reader-drift class; byte-identical to the old inline loop).
      final wbox = HiveService.instance.workoutBox;
      final byExercise = buildE1rmByDate(wbox, cutoff: cutoff);

      // Aggregate exercise → major GROUP trend. A group `dropped` if ANY of its
      // evaluable exercises' latest dated session < its prior; `hasEvidence` if
      // it has ≥1 evaluable exercise (≥2 dated sessions).
      final repo = ExerciseRepository.instance;
      final groupDropped = <String>{};
      final groupHasEvidence = <String>{};
      byExercise.forEach((name, dated) {
        if (dated.length < 2) return; // need ≥2 dated sessions
        final row = repo.getByExactName(name);
        if (row == null) return; // custom / absent → no group mapping
        final groups = _groupsForRow(row);
        if (groups.isEmpty) return;
        // top-2 most-recent DISTINCT dates (YYYY-MM-DD lexical desc)
        final dates = dated.keys.toList()..sort((a, b) => b.compareTo(a));
        final declining = dated[dates[0]]! < dated[dates[1]]!;
        for (final g in groups) {
          groupHasEvidence.add(g);
          if (declining) groupDropped.add(g);
        }
      });

      // ── global readiness recovery evidence (POSITIVE-evidence for +1) ──
      final recovered = _recovered(cutoff);

      // ── decision per group (sorted keys → deterministic) ──
      final deltas = <String, int>{};
      final groups = groupHasEvidence.toList()..sort();
      for (final g in groups) {
        if (groupDropped.contains(g)) {
          deltas[g] = -1; // demonstrated decline → trim (safe; no readiness needed)
        } else if (recovered) {
          deltas[g] = 1; // held/gained AND positively recovered → add
        }
        // else held-but-not-recovered / insufficient readiness → hold (omit)
      }
      return _withAcceptedSteps(deltas, phase);
    } catch (_) {
      return const {};
    }
  }

  /// Stands in for the decision log, so a test can make it throw.
  @visibleForTesting
  static Set<String> Function()? debugAcceptedSteps;

  /// AS5c-2: one set less than [deltas] says for each group the user agreed to
  /// it for (`acceptedVolumeSteps`), never under -1. A stalled group has no entry
  /// here and gets its +1 from the plateau rule after this, so its normal answer
  /// is +1 too. A +1 becomes a 0 that stays in the map: the plateau rule adds only
  /// to a group that has no entry, and `applyToWeeks` skips a 0. No accept: the
  /// same map.
  static Map<String, int> _withAcceptedSteps(
      Map<String, int> deltas, int phase) {
    try {
      final accepted = debugAcceptedSteps?.call() ?? acceptedVolumeSteps();
      if (accepted.isEmpty) return deltas;
      final stalled = PlateauScan.plateauedGroups(phase: phase);
      for (final g in accepted) {
        final normal = deltas[g] ?? (stalled.contains(g) ? 1 : 0);
        deltas[g] = normal > 0 ? 0 : -1;
      }
    } catch (e, st) {
      debugPrint('[VolumeTitration] accepted steps: $e');
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'volume_titration_accepted_steps'));
    }
    return deltas;
  }

  /// True iff there are ≥ [_minReadinessSample] readiness check-ins in the window
  /// AND the user is NOT systemically sore (persistent Beat-up). No rows /
  /// insufficient sample → false (→ no +1; the SAFE default).
  static bool _recovered(String cutoff) {
    try {
      // Step 4 T4: readiness switched off (`disable_readiness`) → old rows are no
      // recovery evidence (the mirror of PlateauScan's gate).
      if (!PlanEngineFlags.readinessEnabled) return false;
      final hbox = HiveService.instance.healthBox;
      var n = 0, beatUp = 0;
      for (final entry in hbox.toMap().entries) {
        if (!entry.key.toString().startsWith('readiness_')) continue;
        final raw = entry.value;
        if (raw is! Map) continue;
        final c = ReadinessCheckin.fromMap(raw);
        if (c.date.isEmpty || c.date.compareTo(cutoff) < 0) continue;
        n++;
        if (c.soreness >= 2) beatUp++;
      }
      if (n < _minReadinessSample) return false;
      // systemic fatigue = persistent Beat-up (≥40% of check-ins, min 2).
      final systemicFatigue = beatUp >= 2 && beatUp >= (0.4 * n).ceil();
      return !systemicFatigue;
    } catch (_) {
      return false;
    }
  }

  /// The distinct major groups a library row's `primary_muscles` map to.
  static Set<String> _groupsForRow(Map row) {
    final out = <String>{};
    final pm = row['primary_muscles'];
    final tokens =
        pm is List ? pm : (pm is String && pm.isNotEmpty ? [pm] : const []);
    for (final t in tokens) {
      final g = muscleGroupOf(t.toString());
      if (g != null) out.add(g);
    }
    return out;
  }

  /// Apply per-group ±1 to the generated weeks (pure). Empty deltas → the SAME
  /// list reference (byte-identical inertness — the literal first statement).
  /// Weeks 0/1/2 (baseline/overreach/peak) adjust the visible `sets`; the deload
  /// week (idx 3) leaves visible sets untouched but adjusts a stashed
  /// `workingSets` symmetrically (so a triggered un-deload restores the TITRATED
  /// peak — F1). Clamp: the group's weekly total stays inside the budget band; one exercise
  /// is adjusted at most once/week (dedup); groups processed in sorted order.
  ///
  /// B2 (session set budget, Ruling 10): with a [budget] the clamp is the budget's
  /// own. The group's MEV is the band's bottom and its MRV the band's top (25 for a
  /// focus group outside a lighter phase); muscles are counted with
  /// `BudgetMuscleGroups`; a +1 must also fit the `BudgetLedger` (session cap, every
  /// co-group's top, the day's time); only budgeted rows are candidates; and a delta
  /// key that is no budget group (`Forearms`) finds no candidate, so it is skipped.
  /// This is the one place a plateau +1 (merged into [deltas] by the caller) is
  /// refused too.
  ///
  /// Generator step 4 (OI-53): a day's LEAD is `SequencingEngine.openerOf` over its
  /// budgeted rows in that week (2A's and `_weekTwoGains`' definition; titration runs
  /// before sequencing, and `openerOf` never reads sets). T1: a +1 on a row that is not
  /// the lead and credits no focus group needs `current(row) <= current(lead)` at that
  /// moment (R5's rule). T2: a -1 takes, among rows at 3 sets or more whose credited
  /// groups stay above the band bottom, the most sets first, ties to the latest day then
  /// the latest slot (d65's order), never below 2; the lead only when, after its -1,
  /// every other non-focus row of its day (budgeted or not, R5's set) is at most the
  /// lead's new sets + 1.
  /// T3: on the deload week a row with no stash is skipped, and a lead with no stash
  /// switches the lead checks off for its day. [leadFirst] null reads
  /// `PlanEngineFlags.leadFirstEnabled`; false switches T1 and T2's lead guard off.
  static List<WeekPlan> applyToWeeks(
      List<WeekPlan> weeks, Map<String, int> deltas,
      {required SessionBudgetContext budget, bool? leadFirst}) {
    if (deltas.isEmpty) return weeks;
    final capToLead = leadFirst ?? PlanEngineFlags.leadFirstEnabled;
    final sortedGroups = deltas.keys.toList()..sort();
    return [
      for (final week in weeks) _titrateWeekBudgeted(week, deltas, sortedGroups, budget, capToLead),
    ];
  }

  static WeekPlan _titrateWeekBudgeted(
    WeekPlan week,
    Map<String, int> deltas,
    List<String> groups,
    SessionBudgetContext budget,
    bool capToLead,
  ) {
    final isDeload = week.weekCharacter == 'deload';
    final dayExercises = [for (final d in week.workoutDays) [...d.exercises]];
    final ledger = BudgetLedger(budget, dayExercises.length);
    final bottom = SessionBudget.weeklyBand(budget.planGoal, budget.level).bottom;

    // The sets this titration reads and writes: the visible sets, or on the deload
    // week the stashed peak-equivalent `workingSets` (a missing stash counts as 0,
    // which skips the group).
    int current(PlannedExercise e) => isDeload ? (e.workingSets ?? 0) : e.sets;
    Set<String> groupsOf(PlannedExercise e) => SessionBudget.isBudgeted(e, budget)
        ? BudgetMuscleGroups.creditedOf(e.primaryMuscles ?? const [],
            quadPrimaryCreditsGlutes: budget.quadPrimaryCreditsGlutes)
        : const <String>{};
    double seconds(PlannedExercise e, int sets) =>
        SessionBudget.plannedExerciseSeconds(e, budget, sets: sets, restSeconds: e.restSeconds);

    for (var di = 0; di < dayExercises.length; di++) {
      for (final e in dayExercises[di]) {
        final sets = current(e);
        // A row that is not budgeted has no groups: only its time is spent.
        ledger.add(di, groupsOf(e), sets, seconds(e, sets));
      }
    }

    bool isFocusRow(PlannedExercise e) => groupsOf(e).any(budget.focusGroups.contains);
    // T3: on the deload week the sets are the stash; a row without one is skipped.
    bool hasSets(PlannedExercise e) => !isDeload || e.workingSets != null;

    // Each day's lead (an index into the day's list, -1: none, or the rule is off). The
    // list positions never move here, and `openerOf` reads type / laterality / demand,
    // never sets, so a ±1 cannot change it.
    final lead = List<int>.filled(dayExercises.length, -1);
    if (capToLead) {
      for (var di = 0; di < dayExercises.length; di++) {
        final opener = SequencingEngine.openerOf(
            [for (final e in dayExercises[di]) if (SessionBudget.isBudgeted(e, budget)) e]);
        if (opener == null) continue;
        final li = dayExercises[di].indexWhere((e) => identical(e, opener));
        // T3: a lead with no stash cannot be compared; its day has no lead checks.
        if (li >= 0 && hasSets(dayExercises[di][li])) lead[di] = li;
      }
    }

    final bumped = <String>{}; // "di:xi" already adjusted this week
    for (final g in groups) {
      final delta = deltas[g]!;
      // A delta of 0 asks for nothing (only `d > 0` / `d < 0` act).
      if (delta == 0) continue;
      final matches = <(int, int)>[];
      for (var di = 0; di < dayExercises.length; di++) {
        for (var xi = 0; xi < dayExercises[di].length; xi++) {
          if (groupsOf(dayExercises[di][xi]).contains(g)) matches.add((di, xi));
        }
      }
      if (matches.isEmpty || ledger.week(g) == 0) continue;

      // T2: the -1's candidates in d65's order (most sets first, ties to the latest day,
      // then the latest slot); the +1 keeps slot order, first that fits.
      final ordered = delta > 0
          ? matches
          : (matches.where((m) => hasSets(dayExercises[m.$1][m.$2])).toList()
            ..sort((a, b) {
              final bySets = current(dayExercises[b.$1][b.$2]).compareTo(current(dayExercises[a.$1][a.$2]));
              if (bySets != 0) return bySets;
              if (a.$1 != b.$1) return b.$1.compareTo(a.$1);
              return b.$2.compareTo(a.$2);
            }));

      for (final (di, xi) in ordered) {
        if (bumped.contains('$di:$xi')) continue;
        final e = dayExercises[di][xi];
        if (!hasSets(e)) continue;
        final cur = current(e);
        final gs = groupsOf(e);
        final l = lead[di];
        if (delta > 0) {
          if (cur >= SessionBudget.maxSetsPerExercise) continue;
          // T1 (R5): a row that is not its day's lead and credits no focus group stays
          // at most the lead's sets + 1, read now (the lead may hold an earlier +1).
          if (l >= 0 && l != xi && !isFocusRow(e) && cur > current(dayExercises[di][l])) continue;
          if (!ledger.fits(di, gs, 1, seconds(e, cur + 1) - seconds(e, cur))) continue;
        } else {
          // T2: never below 2 sets (d65), and no group the exercise credits may go below the
          // band bottom (the mirror of the +1's top check).
          if (cur < 3) continue;
          if (gs.any((x) => ledger.week(x) <= bottom)) continue;
          // The lead only when R2 still holds after its -1: every other row of the day that
          // credits no focus group at most the lead's new sets + 1 (= cur). R5's own set: a row
          // titration never moves (a custom, a timed hold) is still held to the lead + 1 in week 2
          // (`_weekTwoGains` caps its unranked rows too), so it counts here (B-pass seat A F1).
          if (l == xi) {
            var keepsR2 = true;
            for (var oi = 0; oi < dayExercises[di].length; oi++) {
              final o = dayExercises[di][oi];
              if (oi == xi || isFocusRow(o) || !hasSets(o)) continue;
              if (current(o) > cur) {
                keepsR2 = false;
                break;
              }
            }
            if (!keepsR2) continue;
          }
        }
        final next = cur + delta.sign;
        dayExercises[di][xi] =
            isDeload ? e.copyWith(workingSets: next) : e.copyWith(sets: next);
        ledger.add(di, gs, next - cur, seconds(e, next) - seconds(e, cur));
        bumped.add('$di:$xi');
        break;
      }
    }

    return WeekPlan(
      weekNumber: week.weekNumber,
      weekInPhase: week.weekInPhase,
      overloadNotes: week.overloadNotes,
      weekCharacter: week.weekCharacter,
      workoutDays: [
        for (var di = 0; di < week.workoutDays.length; di++)
          _rebuildDay(week.workoutDays[di], dayExercises[di]),
      ],
    );
  }

  static WorkoutDay _rebuildDay(WorkoutDay day, List<PlannedExercise> exercises) {
    return WorkoutDay(
      dayNumber: day.dayNumber,
      name: day.name,
      focus: day.focus,
      exercises: exercises,
      warmup: day.warmup,
      cooldown: day.cooldown,
      finisher: day.finisher,
    );
  }
}
