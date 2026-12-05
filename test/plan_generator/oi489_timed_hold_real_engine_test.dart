// Unit 1B-F, Task 1 (docs/plans/2026-11-10-generator-1bf-flip.md, Ruling 5): OI-489's "Done when" on the real
// engine and the real library. At 30 minutes the allocator used to spend the day's library timed rows first, so a
// later compound that would give the week its first Chest (or Hamstrings) credit was dropped for time alone. With
// Ruling 5 a timed hold ranked after it gives way. Each key is `goal|days|level|tier|minutes|phase`.
//
// Mutated per rule 21: on main's allocator (no eviction) every expectation below is red; with guard (e) reverted to
// prototype H2 (`!bringsMajor` dropped) only the focus pin is red.
//
// Ruling 5c (found in Task 2 by session_set_budget_gate_test once every goal ran on the core-list pool): the empty-day
// guard's forced lead may take a later hold's time. `lose_fat` / `general_fitness|4|advanced|bodyweight|30|1`: the Upper
// Pull day held four holds and Sliding Lat Pull in 32.6 minutes (main's allocator gives the same day); with 5c,
// Single Arm Isometric Lat Pull gives way and the day is 29.6 minutes. Mutated: the guard's call removed, red.
@Timeout(Duration(minutes: 10))
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:icanbefitter/core/services/hive_service.dart';


import 'package:icanbefitter/shared/repositories/plan_engine/budget_muscle_groups.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/cardio_finisher.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/models.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/plan_generator.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/session_budget.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/session_set_allocator.dart';

import '../helpers/budget_invariant_oracle.dart';
import '../helpers/injury_floor_sweep_lib.dart';
import '../helpers/library_media_codex_v32.dart';

/// Sets credited to [group] in each week of [phase] (weeks 1-4), by each exercise's own primary muscles.
List<int> weeklySets(Phase phase, String group) => [
      for (final w in phase.weekPlans)
        w.workoutDays
            .expand((d) => d.exercises)
            .where((e) => BudgetMuscleGroups.creditedOf([for (final m in e.primaryMuscles ?? const []) '$m'],
                    quadPrimaryCreditsGlutes: true)
                .contains(group))
            .fold(0, (a, e) => a + e.sets),
    ];

Phase gen(String goal, int phase, {List<String> focus = const [], int days = 3}) => PlanGenerator.instance.generateV4(
      goal: goal,
      equipment: 'bodyweight',
      daysPerWeek: days,
      phase: phase,
      experienceLevel: 'advanced',
      injuries: const [],
      bodyFocus: focus,
      sessionDuration: 30,
      previousWeights: const {},
    );

void main() {
  SweepHarness.install();

  for (final phase in const [2, 3]) {
    test('build_muscle|3|advanced|bodyweight|30|$phase holds Chest sets in weeks 2 and 4', () {
      final chest = weeklySets(gen('build_muscle', phase), 'Chest');
      expect(chest[1], greaterThan(0), reason: 'week 2: $chest');
      expect(chest[3], greaterThan(0), reason: 'week 4: $chest');
    });
  }

  for (final goal in const ['lose_fat', 'general_fitness']) {
    test('$goal|3|advanced|bodyweight|30|1 holds Hamstrings sets in weeks 1-4', () {
      final ham = weeklySets(gen(goal, 1), 'Hamstrings');
      for (var w = 0; w < 4; w++) {
        expect(ham[w], greaterThan(0), reason: 'week ${w + 1}: $ham');
      }
    });
  }

  test('focus pin: build_muscle|3|advanced|bodyweight|30|2 with body focus Core holds Chest sets in weeks 2 and 4', () {
    final chest = weeklySets(gen('build_muscle', 2, focus: const ['core']), 'Chest');
    expect(chest[1], greaterThan(0), reason: 'week 2: $chest');
    expect(chest[3], greaterThan(0), reason: 'week 4: $chest');
  });

  for (final goal in const ['lose_fat', 'general_fitness']) {
    test('Ruling 5c: $goal|4|advanced|bodyweight|30|1 keeps every day of weeks 1-4 inside 30 + 2 minutes (a count-forced day: + 5; 2C-b: + the 285 s allowance instead)', () async {
      final rowsById = {
        for (final r in (jsonDecode(File('assets/data/exercise_library.json').readAsStringSync()) as List)
            .cast<Map<String, dynamic>>())
          r['id'] as String: r,
      };
      // Unit 3C (diagnose f3c9a6): this pins Ruling 5c (OI-489) at exact minutes, so it runs with the finisher built but
      // its time not reserved (`CardioFinisher.debugReserve`). With the finisher, days 0 and 2 give 240 s to the mini HIIT
      // (d76) and the count floor seats the Upper Pull day (cardio_finisher_reservation_behavioral_test owns that).
      CardioFinisher.debugReserve = false;
      addTearDown(() => CardioFinisher.debugReserve = true);
      // Library v32 (docs/plans/2026-12-05-media-codex-v32.md) took E282 Doorway Isometric Curl, a timed hold, out of every
      // automatic pick; it was the hold that put this Upper Pull day over its minutes, and no plan of the 30 / 45-minute grid
      // exercises Ruling 5c without it (measured: the guard removed changes 0 of 1,152 plans). So this case runs on the v31
      // rows of E282 / E283 / E254 (`beforeV32`), put into this test's own box and restored after: the rule is pinned on the
      // world that found it.
      final box = Hive.box(HiveService.exerciseBoxName);
      final current = {for (final id in pickEligibilityRowIdsV32) id: Map<String, dynamic>.from(box.get(id) as Map)};
      // Registered before the puts: a put that throws part way still restores the v32 rows for the rest of the file.
      addTearDown(() async {
        for (final e in current.entries) {
          await box.put(e.key, e.value);
        }
      });
      for (final e in current.entries) {
        await box.put(e.key, beforeV32(e.value));
      }
      SessionSetAllocator.debugLastStats = null;
      final p = gen(goal, 1, days: 4);
      final stats = SessionSetAllocator.debugLastStats!;
      // Precondition (round-3 review): the world that triggers Ruling 5c is really in place, so a later library change
      // cannot make this case quietly vacuous again (the exact-minutes pin alone went vacuous once, plan K13).
      for (final w in p.weekPlans.where((w) => w.weekInPhase <= 3)) {
        final upperPull = w.workoutDays.firstWhere((d) => d.name == 'Upper Pull');
        expect(upperPull.exercises.map((e) => e.exerciseName), contains('Doorway Isometric Curl'),
            reason: 'precondition: week ${w.weekInPhase} Upper Pull holds E282, the timed hold that puts it over its minutes');
      }
      // Unit 2C-b (S4, the shared oracle's allowance excuse): sized with the under-60 allowance, a day may run
      // `SessionBudget.allowanceSeconds` past 30 + 2 INSTEAD of the forcing bound (d42: never stacked).
      final allowanceMin =
          SessionSetAllocator.debugLastAllowance! ? SessionBudget.allowanceSeconds / 60 : 0.0;
      final forced = <String>[];
      final over = <String, double>{};
      for (final w in p.weekPlans) {
        for (var i = 0; i < w.workoutDays.length; i++) {
          final d = w.workoutDays[i];
          final minutes = SessionBudget.estimateDaySecondsFromPlanDay(d.toMap(), rowsById,
                  finisher: const [] /* the finisher is priced apart (reserved: false): no screen shows one here */) /
              60;
          // Unit 2A (2026-11-13): a day the count floor force-seated (pass A2, `countForced` of the variant the week
          // reads: B in weeks 2 and 4) may be up to `maxForcedOverSeconds` over, the accepted overrun (founder d26 /
          // d28): Lower Body is 32.9 minutes in weeks 1-3 (both goals) since its lead is seated at 3 (pinned below).
          // Every other day keeps 30 + 2.
          final variant = w.weekInPhase.isEven ? 'B' : 'A';
          final isForced = stats[variant]!.countForced.containsKey(i);
          if (isForced) forced.add('week ${w.weekInPhase} ${d.name}');
          if (minutes > 32) over['week ${w.weekInPhase} ${d.name}'] = (minutes * 10).roundToDouble() / 10;
          // Unit 2B (the shared oracle): plus the overrun of the day's `overClock` floor seats (d33, no bound).
          final floorClock = BudgetInvariantOracle.floorOverClockSeconds(stats[variant], i);
          final limit = 32 +
              (allowanceMin > 0 ? allowanceMin : (isForced ? SessionBudget.maxForcedOverSeconds / 60 : 0)) +
              floorClock / 60;
          expect(minutes, lessThanOrEqualTo(limit), reason: 'week ${w.weekNumber} ${d.name}: ${minutes.toStringAsFixed(1)}');
        }
      }
      // The Ruling 5c day itself (Upper Pull) is never excused.
      expect(forced.where((f) => f.contains('Pull')), isEmpty, reason: 'forced: $forced');
      // The excuse is used by exactly these days, at exactly these minutes (B review, seat 2 finding 3). Unit 2C-b: the
      // plan is sized with the 285 s allowance, so every day of weeks 1-3 runs past 32 minutes, by at most 35.3 (the
      // Ruling 5c day, Upper Pull, at 34.5: inside 30 + 2 + the allowance, never count-forced). Pre-2C-b: Lower Body
      // 32.9 in weeks 1-3.
      expect(
          over,
          <String, double>{
            'week 1 Upper Push': 32.4, 'week 1 Lower Body': 35.3, 'week 1 Upper Pull': 34.5,
            'week 1 Full Body + Core': 33.0, 'week 2 Upper Push': 34.1, 'week 2 Lower Body': 35.3,
            'week 2 Upper Pull': 34.5, 'week 2 Full Body + Core': 34.7, 'week 3 Upper Push': 32.4,
            'week 3 Lower Body': 35.3, 'week 3 Upper Pull': 34.5, 'week 3 Full Body + Core': 33.0,
          },
          reason: goal);
    });
  }
}
