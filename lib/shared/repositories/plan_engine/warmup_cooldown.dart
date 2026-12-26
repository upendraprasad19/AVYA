import 'package:flutter/foundation.dart' show visibleForTesting;

import 'equipment_capability.dart';
import 'models.dart';
import 'plan_engine_flags.dart';
import 'session_budget.dart';
import 'superset_pairer.dart';

/// Stage 7: Attaches warm-up and cool-down to every workout day.
///
/// Extracted from V2 _WarmupCooldownSelector — logic is identical (plus the
/// U3 injury filter, a1f6c3 sibling — see [_moveInjuries]).
class WarmupCooldownSelector {
  /// U3 (warmup/cooldown injury filter): the injury tokens each FIXED warmup/
  /// cooldown/cardio move loads (canonical InjuryVocab vocabulary).
  ///
  /// - MAIN-pick-selectable moves (Push Up, Band Pull Apart, Baithak) use
  ///   their EXACT library `injury_contraindications`, so a move is never dropped
  ///   from warmup while the main plan keeps it (Push Up is dropped for a shoulder
  ///   injury in both — the library tags it wrist + shoulder since v14).
  /// - Warmup/cooldown/cardio-ONLY moves use conservative exercise-science tags.
  ///   The library used to UNDER-tag them (most were `injury_contraindications:
  ///   []` despite clearly loading an area); the v14 injury re-check (founder
  ///   2026-10-23) tagged those rows to match this map.
  ///
  /// EVERY key below now equals the library row's tags, pinned for all 26 by
  /// `warmup_library_injury_mirror_test.dart`. The main-move library under-tagging
  /// that used to be left to "a separate library-audit batch" was closed by v14.
  static const _moveInjuries = <String, Set<String>>{
    // main-pick-selectable → library injury_contraindications (verified)
    'Push Up': {'wrist', 'shoulder'},
    'Band Pull Apart': <String>{},
    'Baithak (Hindu Squat)': {'hip', 'knee'},
    // warmup/cooldown/cardio-only → conservative
    'Arm Circles': <String>{}, // low-load end-range mobility / rehab, not loading
    'Torso Twists': {'lower_back'},
    'Wall Push Up': {'shoulder', 'wrist', 'elbow'},
    'Wrist Circles': {'wrist'},
    'Neck Rotations': {'neck'},
    'Dead Hang': {'shoulder', 'wrist', 'elbow'},
    'High Knees': {'knee', 'hip', 'ankle'},
    'Leg Swings': {'hip', 'hamstring'},
    'Hip Circles': {'hip'},
    'Jumping Jacks': {'knee', 'ankle', 'hip'}, // impact; overhead swing is low-load (cf Arm Circles)
    'Spot Jogging': {'knee', 'ankle'},
    'Jump Rope': {'knee', 'ankle', 'wrist', 'hip'},
    'Cycling (Stationary)': <String>{}, // low-impact
    'Running (Treadmill)': {'knee', 'ankle', 'hip'},
    'Slow Walking': <String>{}, // universally-safe cooldown / floor anchor
    'Chest Doorway Stretch': {'shoulder'},
    'Cross-body Shoulder Stretch': {'shoulder'},
    'Overhead Stretch': {'shoulder'},
    'Standing Toe Touch': {'lower_back', 'hamstring'},
    'Standing Lateral Stretch': {'lower_back'},
    'Standing Quad Stretch': {'knee', 'ankle'},
    'Deep Breathing': <String>{}, // universally-safe anchor
    // dead durationMap entries (never emitted today) — mapped for the drift guard
    'Ankle Circles': {'ankle'}, // Batch C2b: E211 Ankle Rotations left; G1368 Ankle Circles replaces it
  };

  /// Moves of plans made before 4 November 2026 (a PRO plan runs up to twelve weeks): no plan gets them any more, the
  /// stored days still hold them (OI-770). No library row carries them, so they stand apart from [_moveInjuries].
  static const _formerMoves = <String, Set<String>>{
    'Side Bend Stretch': {'lower_back'},
    'Wrist Rotations': {'wrist'},
  };

  /// True when [name] loads any of the user's [injuries] (already lowercased).
  static bool _moveIsContra(String name, Set<String> injuries) {
    if (injuries.isEmpty) return false;
    final contra = _moveInjuries[name] ?? _formerMoves[name];
    if (contra == null || contra.isEmpty) return false;
    return contra.any(injuries.contains);
  }

  /// Every fixed move name that CAN be emitted (cardio + dynamic warmup +
  /// cooldown). Drift-guard surface: a move added to a list without a
  /// [_moveInjuries] entry would silently bypass the injury filter.
  ///
  /// ⚠ Keep this in sync with the emit sites in [attach]: if a NEW emittable
  /// move-list (a whole new source, not just a new entry in the existing
  /// `_bodyweightCardio`/`_gymCardio`/`_dynamicWarmup`/`_cooldownStretches`) is
  /// ever added, add it here too or the drift-guard test goes blind to it.
  @visibleForTesting
  static Set<String> get allFixedMoves => {
        ..._bodyweightCardio,
        ..._gymCardio,
        'Slow Walking',
        for (final tierMap in _dynamicWarmup.values)
          for (final list in tierMap.values) ...list,
        for (final list in _cooldownStretches.values) ...list,
      };

  /// The move names that carry an injury-token mapping.
  @visibleForTesting
  static Set<String> get mappedMoves => _moveInjuries.keys.toSet();

  /// The full move → injury-token map. Exposed for the value-agreement drift test:
  /// the presence-only [mappedMoves] guard cannot catch a VALUE mismatch between a
  /// main-pick-overlap move's hard-coded tags here and its library
  /// `injury_contraindications` (Batch 13-B — the mirror-drift gap Round-1 flagged).
  @visibleForTesting
  static Map<String, Set<String>> get moveInjuries => _moveInjuries;

  /// Moves that exist BOTH here AND as selectable library exercises — their
  /// [_moveInjuries] tags MUST equal the library `injury_contraindications` for the
  /// same name, or the warmup filters differently from the main plan.
  @visibleForTesting
  static const mainCascadeOverlapMoves = <String>[
    'Push Up',
    'Band Pull Apart',
    'Baithak (Hindu Squat)',
  ];

  /// General cardio options (bodyweight — always available).
  static const _bodyweightCardio = ['Spot Jogging', 'Jumping Jacks'];

  /// Additional cardio options when user has gym equipment.
  static const _gymCardio = ['Jump Rope', 'Cycling (Stationary)', 'Running (Treadmill)'];

  /// Dynamic warm-up exercises per dayType, by experience tier.
  static const _dynamicWarmup = <String, Map<String, List<String>>>{
    'push': {
      'beginner': ['Arm Circles', 'Torso Twists', 'Wall Push Up'],
      'advanced': ['Arm Circles', 'Push Up', 'Band Pull Apart'],
    },
    'pull': {
      'beginner': ['Arm Circles', 'Wrist Circles', 'Neck Rotations'],
      'advanced': ['Arm Circles', 'Dead Hang', 'Neck Rotations'],
    },
    'legs': {
      'beginner': ['High Knees', 'Leg Swings', 'Hip Circles'],
      'advanced': ['High Knees', 'Baithak (Hindu Squat)', 'Leg Swings'],
    },
    'upper': {
      'beginner': ['Arm Circles', 'Torso Twists', 'Wrist Circles'],
      'advanced': ['Arm Circles', 'Push Up', 'Dead Hang'],
    },
    'full_body': {
      'beginner': ['Jumping Jacks', 'Arm Circles', 'Hip Circles'],
      'advanced': ['High Knees', 'Push Up', 'Baithak (Hindu Squat)'],
    },
    'shoulders_arms': {
      'beginner': ['Arm Circles', 'Wrist Circles', 'Neck Rotations'],
      'advanced': ['Arm Circles', 'Wrist Circles', 'Band Pull Apart'],
    },
  };

  /// Static stretch cool-down exercises per dayType.
  static const _cooldownStretches = <String, List<String>>{
    'push': ['Chest Doorway Stretch', 'Cross-body Shoulder Stretch', 'Overhead Stretch'],
    'pull': ['Standing Toe Touch', 'Cross-body Shoulder Stretch', 'Standing Lateral Stretch'],
    'legs': ['Standing Quad Stretch', 'Standing Toe Touch', 'Standing Lateral Stretch'],
    'upper': ['Chest Doorway Stretch', 'Standing Toe Touch', 'Cross-body Shoulder Stretch'],
    'full_body': ['Standing Toe Touch', 'Standing Quad Stretch', 'Chest Doorway Stretch'],
    'shoulders_arms': ['Cross-body Shoulder Stretch', 'Overhead Stretch', 'Deep Breathing'],
  };


  /// ⑦ OI-89: what each warm-up / cool-down move actually requires.
  ///
  /// Before this batch `equipmentNeeded` was set ZERO times in this file, so
  /// every PlannedExercise it built left the field null. A capability oracle
  /// reading that field was therefore BLIND to warm-ups, and a fail-closed
  /// predicate applied naively would have deleted every warm-up on every tier.
  /// Populating it is the precondition for filtering, not an afterthought.
  ///
  /// Anything absent is plain bodyweight — the overwhelming majority. Only the
  /// four below need something, and three of them were reaching bodyweight users.
  static const _moveEquipment = <String, List<String>>{
    'Dead Hang': ['pull-up bar'],          // outside the baseline (decision 6)
    'Band Pull Apart': ['resistance band'], // a purchase (decision 5)
    'Chest Doorway Stretch': ['doorway'],   // baseline, but EXCLUDABLE (decision 8)
    'Wall Push Up': ['wall'],               // baseline and un-excludable
    'Jump Rope': ['jump rope'],
    'Cycling (Stationary)': ['cardio machine'],
    'Running (Treadmill)': ['cardio machine'],
  };

  /// Every move name this selector can emit — the input set for the coverage
  /// test, so a move added to any map without an equipment decision is caught.
  @visibleForTesting
  static List<String> get allMoveNames => <String>{
        ..._bodyweightCardio,
        ..._gymCardio,
        for (final byTier in _dynamicWarmup.values)
          for (final names in byTier.values) ...names,
        for (final names in _cooldownStretches.values) ...names,
      }.toList();

  /// The equipment [move] requires. Never empty: `canPerform` fails CLOSED on an
  /// empty requirement, so an unlisted move must resolve to `bodyweight`, not `[]`.
  static List<String> equipmentForMove(String move) =>
      _moveEquipment[move] ?? const ['bodyweight'];

  /// Whether [move] is performable with [capability]. Null capability = OFF.
  static bool _canDo(String move, Set<String>? capability) =>
      capability == null ||
      EquipmentCapability.canPerform(equipmentForMove(move), capability);

  /// Attach warm-up and cool-down to every WorkoutDay in every WeekPlan.
  static List<WeekPlan> attach(
    List<WeekPlan> weeks,
    String effectiveExp,
    List<String> equipmentList, {
    List<String> injuries = const [],
    bool? hasGymEquipmentOverride, // ⑥ C2 (WU-2) — generateV4 passes the flag-gated signal; null → old predicate
    // ⑦ OI-89: the user's capability set, or null for "do not enforce".
    Set<String>? capability,
    // B2 (session set budget, Ruling 3): scales the cardio lead-in and the cool-down
    // walk with the session's minutes (60 s at 30 min ... 300 s at 90 min). null →
    // the fixed 300 s: `generateV4` always passes a budget, but a template or custom
    // day (`template_service`) has no session minutes and keeps 300 s.
    SessionBudgetContext? budget,
  }) {
    final isAdvanced = effectiveExp != 'beginner';
    final walkSeconds =
        budget == null ? 300 : SessionBudget.warmCoolItemSeconds(budget.minutes);
    // ⑥ C2 — on the GENERATED path `equipmentList` is item tokens (never 'gym'/'full')
    // so the old predicate is always-false; generateV4 passes the resolved override.
    // A null override (template_service + tier-string test callers) keeps the old
    // predicate → byte-identical.
    final hasGymEquipment = hasGymEquipmentOverride ??
        equipmentList.any(
            (e) => e.toLowerCase().contains('gym') || e.toLowerCase().contains('full'));

    // U3: DROP warmup/cooldown/cardio moves that load a user's injury (canonical
    // InjuryVocab tokens; drop-not-substitute). injuries arrive already normalized
    // from the caller. Default-empty injuries OR the kill-switch → verbatim
    // pre-U3 behavior.
    final injSet = injuries.map((e) => e.toLowerCase()).toSet();
    final filterOn =
        injSet.isNotEmpty && PlanEngineFlags.warmupInjuryFilterEnabled;

    final cardioPool = [..._bodyweightCardio];
    if (hasGymEquipment) cardioPool.addAll(_gymCardio);
    // FLOOR: keep a universally-safe cardio lead-in (Slow Walking) so the warmup
    // is never emptied even when every listed cardio option loads the injury
    // (e.g. a knee-injured bodyweight user — Spot Jogging + Jumping Jacks both drop).
    // ⑦ OI-89: drop what the user cannot perform, alongside the injury drop and
    // under the SAME floor. `Jump Rope` lives in _gymCardio, but a cheap purchase
    // is not gym equipment — hasGymEquipment was never the right signal for it.
    final safeCardio = cardioPool
        .where((c) => !(filterOn && _moveIsContra(c, injSet)))
        .where((c) => _canDo(c, capability))
        .toList();
    final cardioLead =
        safeCardio.isNotEmpty ? safeCardio : const ['Slow Walking'];

    return weeks.map((week) {
      final days = week.workoutDays.asMap().entries.map((entry) {
        final dayIndex = entry.key;
        final day = entry.value;
        final dayType = SupersetPairer.inferDayType(day);

        // --- WARM-UP ---
        final warmup = <PlannedExercise>[];

        final cardioName = cardioLead[dayIndex % cardioLead.length];
        warmup.add(_timedExercise(cardioName, '$walkSeconds', 'warmup'));

        final tier = isAdvanced ? 'advanced' : 'beginner';
        final dynamicMap = _dynamicWarmup[dayType] ?? _dynamicWarmup['upper']!;
        final dynamicList = dynamicMap[tier] ?? dynamicMap['beginner']!;
        // ⑦ OI-89: Dead Hang (pull-up bar) and Band Pull Apart (resistance band)
        // both live in the ADVANCED lists and both reached bodyweight users.
        final safeDynamic = dynamicList
            .where((n) => !(filterOn && _moveIsContra(n, injSet)))
            .where((n) => _canDo(n, capability))
            .toList();
        for (final name in safeDynamic) {
          warmup.add(_warmupExercise(name));
        }
        // FLOOR: if filtering emptied the dynamic warmup (multi-injury), keep a
        // universally-safe mobility anchor so it is never just cardio-then-nothing.
        if (safeDynamic.isEmpty) {
          warmup.add(_timedExercise('Deep Breathing', '60', 'warmup'));
        }

        // --- COOL-DOWN ---
        final cooldown = <PlannedExercise>[];

        // Slow Walking is unconditionally prepended → the cooldown floor always
        // holds (it is universally-safe, never dropped).
        cooldown.add(_timedExercise('Slow Walking', '$walkSeconds', 'cooldown'));

        final stretches = _cooldownStretches[dayType] ?? _cooldownStretches['upper']!;
        // ⑦ OI-89: Chest Doorway Stretch needs a doorway, which is baseline but
        // EXCLUDABLE — a user who ticked "no doorway" must not be given it.
        final safeStretches = stretches
            .where((n) => !(filterOn && _moveIsContra(n, injSet)))
            .where((n) => _canDo(n, capability))
            .toList();
        for (final name in safeStretches) {
          cooldown.add(_timedExercise(name, '30', 'cooldown'));
        }

        return WorkoutDay(
          dayNumber: day.dayNumber,
          name: day.name,
          focus: day.focus,
          exercises: day.exercises,
          warmup: warmup,
          cooldown: cooldown,
          finisher: day.finisher,
        );
      }).toList();

      return WeekPlan(
        weekNumber: week.weekNumber,
        weekInPhase: week.weekInPhase,
        overloadNotes: week.overloadNotes,
        weekCharacter: week.weekCharacter,
        workoutDays: days,
      );
    }).toList();
  }

  /// OI-770: the stored day [row] as a user with [injuries] (`InjuryVocab` tokens) is shown it. A move of its
  /// `warmup` or `cooldown` that loads one of them is left out, by the rule [attach] has, so a day planned before the
  /// injury was reported follows the profile without a write. Slow Walking takes the place of a cardio lead-in that
  /// goes, for the same time, and Deep Breathing stands where nothing else is left. The row itself comes back when
  /// there is nothing to change.
  static Map<K, dynamic> shownDay<K>(Map<K, dynamic> row, Set<String> injuries) {
    if (injuries.isEmpty || !PlanEngineFlags.warmupInjuryFilterEnabled) return row;
    final warmup = _shownMoves(row['warmup'], injuries, leadIn: true);
    final cooldown = _shownMoves(row['cooldown'], injuries, leadIn: false);
    if (warmup == null && cooldown == null) return row;
    return {
      ...row,
      if (warmup != null) 'warmup' as K: warmup,
      if (cooldown != null) 'cooldown' as K: cooldown,
    };
  }

  /// The moves of [raw] that load none of [injuries], or null when every one may stay.
  static List<dynamic>? _shownMoves(Object? raw, Set<String> injuries, {required bool leadIn}) {
    if (raw is! List) return null;
    bool loads(Object? e) {
      if (e is! Map) return false;
      final name = e['exercise_name'] ?? e['name'];
      return name is String && _moveIsContra(name.trim(), injuries);
    }

    if (!raw.any(loads)) return null;
    final out = <dynamic>[];
    for (var i = 0; i < raw.length; i++) {
      final e = raw[i];
      if (!loads(e)) {
        out.add(e);
      } else if (leadIn && i == 0) {
        out.add(_timedExercise('Slow Walking', '${SessionBudget.timedItemSeconds(e as Map)}', 'warmup').toMap());
      }
    }
    if (out.length < (leadIn ? 2 : 1)) {
      out.add(_timedExercise('Deep Breathing', '60', leadIn ? 'warmup' : 'cooldown').toMap());
    }
    return out;
  }

  static PlannedExercise _timedExercise(String name, String duration, String category) {
    return PlannedExercise(
      exerciseId: name,
      exerciseName: name,
      loggingType: 'timed',
      sets: 1,
      reps: '${duration}s',
      restSeconds: 0,
      category: category,
      equipmentNeeded: equipmentForMove(name), // ⑦ OI-89: was null
    );
  }

  static PlannedExercise _warmupExercise(String name) {
    const activationExercises = {
      'Push Up', 'Wall Push Up', 'Baithak (Hindu Squat)', 'Band Pull Apart',
    };
    if (activationExercises.contains(name)) {
      return PlannedExercise(
        exerciseId: name,
        exerciseName: name,
        loggingType: 'bodyweight_reps',
        sets: 1,
        reps: '10',
        restSeconds: 0,
        category: 'warmup',
        equipmentNeeded: equipmentForMove(name), // ⑦ OI-89: was null
      );
    }

    if (name == 'Dead Hang') {
      return _timedExercise(name, '30', 'warmup');
    }

    const durationMap = <String, String>{
      'Arm Circles': '60',
      'Neck Rotations': '30',
      'Torso Twists': '60',
      'Hip Circles': '60',
      'Leg Swings': '60',
      'Wrist Circles': '30',
      'Ankle Circles': '30',
      'Jumping Jacks': '60',
      'High Knees': '60',
      'Spot Jogging': '60',
    };
    final dur = durationMap[name] ?? '60';
    return _timedExercise(name, dur, 'warmup');
  }
}
