---
scope: plan_engine
parent: ../../../../CLAUDE.md
created: 2026-05-18
updated: 2026-12-26
status: active
---

# Plan Engine V4 — Local Rules

> This file is auto-loaded by Claude Code when working under `lib/shared/repositories/plan_engine/`.
> Root CLAUDE.md (../../../../CLAUDE.md) contains process invariants and a pointer index.
> Narrative detail (dated corrections, worked examples, batch provenance) lives in
> `docs/architecture/plan-engine-detail.md`; this file keeps the live contract for each item.

**File:** `lib/shared/repositories/plan_generator.dart`
**Model:** Hybrid — fixed workout structure per combo, dynamic exercises from Hive.
**Do NOT modify `plan_generator.dart` without explicit instruction (root CLAUDE.md §4.4 rule 14).**

## Inputs
- `goal`: build_muscle | lose_fat | general_fitness (selectable since Unit 3B); `strength` and `recompose` are legacy stored values the engine still serves (recompose plans as build_muscle) until `LegacyGoalHealer` moves them
- `equipment`: bodyweight | home_dumbbells | basic_gym | full_gym
- `daysPerWeek`: 3 | 4 | 5 | 6

## Process
1. Select workout split structure (e.g., 4-day muscle = Push/Pull/Legs/Upper)
2. For each day, query Hive exerciseBox:
   ```
   WHERE category = target_category
   AND equipment_needed matches user equipment
   AND suitable_for includes user experience
   ORDER BY exercise_type = 'compound' DESC
   LIMIT 6
   ```
3. Build 4-week phase with progressive overload defaults
4. Output: phase object with weeks, days, exercises, sets, reps, rest

## Output Shape
```dart
Phase {
  int phase;           // 1-12
  String name;         // "Foundation"
  String focus;        // "Movement patterns & baseline strength"
  String weeks;        // "1-4"
  int dailyCalories;
  int proteinGrams;
  List<WorkoutDay> workouts;
}
```

**FREE:** Phase 1 only (4 weeks). **PRO:** Generate every later phase, with no end point (13+ are named "Deployment N" in the blob).

## Rules by topic

The rules of this folder are split: each topic file loads by itself when one of its code files (the `paths:` at its top) is read or edited.
Looking for a concept, or working without that automatic loading: open the file. A NEW code file, or a rule that names one, goes through `test/scripts/rule_topic_files_test.dart`.
A NEW file belongs to no topic yet: read the topic it will belong to BEFORE writing it, its rules for new code included.

| Topic file | Concepts and pitfalls in it |
|---|---|
| `.claude/rules/selection.md` | "Plan generator picks wrong-target exercise"; "Pike Push Up assigned to rear delt slot"; Core-list pool; B soft-avoids A; Generator step 1A; Thin-day top-up; Repeat-content; Injury-substitute preference; Upper-day variety; Cross-phase variety; Custom exercises; Slot capacity rule; Core-list depth |
| `.claude/rules/allocator.md` | "Plan generator returns wrong number of exercises"; Session set budget; Lead-first allocator; 3-exercise day floor; Weekly minimum and the under-60 allowance; Repeat at more minutes; Arm swap under 60 minutes; Exercise count per day |
| `.claude/rules/splits-goal.md` | Quads floor in the 6-day build_muscle split; Quad compound on the B leg day; Balanced week; Training follows the goal; A/B variants |
| `.claude/rules/progression.md` | Progression; Periodization Engine; Triggered deload; Deload "why"; One history loop; Volume titration; ID-keyed history; Plateau escalation |
| `.claude/rules/equipment-injury.md` | "**A bodyweight user is prescribed something needing equipment**"; "**A capability filter empties a slot instead of substituting**"; "**A pattern satisfies the floor invariant and STILL leaves slots empty**"; Safe omission; Injury vocabulary; Equipment exclusion filter |
| `.claude/rules/finishers.md` | Cardio Finisher; Warmup/Cooldown |

## V4 Pipeline (MuscleSlot Architecture)

**Key change:** CSpec (category-based) replaced by MuscleSlot (muscle-level targeting).

Items marked (D) have full narrative in `docs/architecture/plan-engine-detail.md`.

Pipeline stages (0 and 5 stand in `.claude/rules/progression.md`, what is under 3 in `selection.md`, 7 and 8 in `finishers.md`):
1. **Split Resolver** → `MuscleSlotDay[]` with granular muscle slots per day (8-10 P1-P5 slots per day, ordered by priority)
2. **Volume Filter** → keeps every split slot (the fixed-count `targetCount` table was deleted by the B2 flip, 2026-11-02); only the deload rule remains (priority-1 slots). The session set budget decides how many slots a day has time for
3. **Exercise Selector** → the core-list pool, then the thin-day top-up (the pool never crosses movement patterns; the top-up does)
4. **Sequencing Engine** → Orders by priority, then compound-first
6. **Superset Pairer** → Unchanged

**Runtime / phase-boundary features** (contract only; full narrative per feature in the detail doc):

- **Switch-off recordings (library v30, 2026-11-28).** The switch-off fixtures and digests named in `.claude/rules/*.md` are now recorded from the current tree with each switch set. Equality with the older commits they cite was last proven at seed 29 and now rests on the engine code being unchanged.
- Common to all of the feature bullets in `.claude/rules/*.md` EXCEPT the session set budget: behavioral tests are the proof (the mirror scorecard was deleted with the cascade, Unit 1B-F); flag-off/`null` inputs are byte-identical. The budget has no OFF path. `WarmupCooldownSelector.attach` keeps a nullable `budget` ONLY for `template_service` (a template or custom day has no session minutes and keeps the fixed 300 s lead-in/walk).

**Movement patterns (11):** horizontal_push, vertical_push, horizontal_pull, vertical_pull, knee_dominant, hip_dominant, core, elbow_flexion, elbow_extension, shoulder_isolation, hip_isolation

**Verification tools:**
- `test/plan_generator/core_list_pool_gate_test.dart` — the real `generateV4` over the 1,010 golden personas (998 plus 12 exclude-everything) and 26 scorecard personas: hard zeros (equipment `canPerform`, level, retired / skill rows, no empty day, drop cap); `WRITE_CORE_LIST_REPORT=1` writes `core_list_pool_report.md`.
- `test/plan_generator/plan_audit/plan_audit_dump_test.dart` — the 2,304-plan suitability audit (`PLAN_AUDIT_OUT=<dir>`).

## Common pitfalls

Full pitfall bodies (D): `docs/architecture/plan-engine-detail.md`.

| Pitfall | How to avoid | Source |
|---|---|---|
| **A mirror is green while production is not** | History: the scorecard ran through mirrors (`CascadeTracer`, `QueryV4Mirror`), deleted by Unit 1B-F. The gates now run the real `generateV4`; do not add a mirror back. | OI-89 |

## Tests pinning the rules here

- `test/plan_generator/core_list_pool_gate_test.dart` — the 1,010 golden and 26 scorecard personas through the real `generateV4` (see Verification tools).
- `test/plan_engine_v4/` — granular pipeline-stage tests (split resolver, volume filter, exercise selector, periodization, superset pairer).
- `test/plan_generator/generator_golden_test.dart` — pins the goal × equipment × daysPerWeek input contract.

## See also

- `lib/features/train/CLAUDE.md` — generated plan is consumed by Train screen + Active Workout.
- `lib/features/onboarding/CLAUDE.md` — initial plan generated on Plan-screen tap.
- `docs/reference/exercise-library.md` — exercise_library Hive box schema (movement_pattern, suitable_for, equipment_needed, is_foundational).
- Detail: docs/architecture/plan-engine-detail.md — moved-out narratives (dated corrections, worked examples, batch provenance) for every (D) item above.
