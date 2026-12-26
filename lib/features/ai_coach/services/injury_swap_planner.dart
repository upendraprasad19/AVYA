import 'package:icanbefitter/core/utils/exercise_name_identity.dart';
import 'package:icanbefitter/core/utils/injury_vocab.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/train/repositories/workout_repository.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/core_list_selector.dart' show CoreListSelector;
import 'package:icanbefitter/shared/repositories/plan_engine/equipment_capability.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/injury_substitutes.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/plan_generator.dart' show PlanGenerator;
import 'package:icanbefitter/shared/repositories/plan_engine/training_history_analyzer.dart';

import '../../../core/services/auto_appended_custom.dart' show isLibraryRow;
import '../../../core/services/hive_service.dart';
import '../../../shared/repositories/exercise_repository.dart';
import '../../../shared/repositories/user_repository.dart';

/// One planned swap for a single date.
class InjurySwap {
  final String date; // YYYY-MM-DD
  final String fromId;
  final String fromName;
  final String toId;
  final String toName;

  const InjurySwap({
    required this.date,
    required this.fromId,
    required this.fromName,
    required this.toId,
    required this.toName,
  });
}

/// An affected exercise the planner found no substitute for. It stays in the
/// plan, so the preview names it.
class InjuryUnplaced {
  final String date; // YYYY-MM-DD
  final String exerciseName;

  const InjuryUnplaced({required this.date, required this.exerciseName});
}

/// What [InjurySwapPlanner.plan] would change, and what it could not.
class InjuryPlan {
  final List<InjurySwap> swaps;
  final List<InjuryUnplaced> unplaced;

  const InjuryPlan({required this.swaps, required this.unplaced});
}

/// Plans exercise swaps for a `modify_workout_for_injury` intent.
///
/// Reads scheduled workouts (Hive workoutBox) + exercise library
/// (Hive exerciseBox). An exercise leaves the plan when it loads the affected
/// body part or the library tags it unsafe for it; a substitute does neither.
///
/// The APP picks the substitute here, so equipment and level are checked HERE
/// and nowhere downstream: the swap write accepts any exercise a user asks for.
///
/// Two-phase contract with the dispatcher:
///   1. [InjuryModifyDiff] calls [plan] then [cacheSwaps] in initState.
///   2. On user Confirm, the dispatcher reads [getCachedSwaps] and executes.
///   3. [clearCache] is called after execution (success or fail).
class InjurySwapPlanner {
  InjurySwapPlanner._();
  static final InjurySwapPlanner instance = InjurySwapPlanner._();

  final Map<String, List<InjurySwap>> _cache = {};

  /// Compute the list of swaps required to modify the next [daysAhead] days.
  /// Both lists are empty only when no upcoming exercise hits the body part.
  Future<InjuryPlan> plan({
    required String bodyPart,
    required String severity,
    required int daysAhead,
  }) async {
    final swaps = <InjurySwap>[];
    final unplaced = <InjuryUnplaced>[];
    final today = DateTime.now();
    final affectedMuscles = _affectedMusclesForBodyPart(bodyPart);
    if (affectedMuscles.isEmpty) {
      return InjuryPlan(swaps: swaps, unplaced: unplaced);
    }
    final capability = TrainingHistoryAnalyzer.resolveCapabilityFromProfile();
    // The library's own injury tags, by the rule the plan is built with
    // (OI-403): the part's token decides what leaves the plan, and a substitute
    // is safe for the injuries already in the profile too.
    final token = InjuryVocab.coachPartToken(bodyPart);
    final profile = UserRepository.instance.getProfile();
    final injuries = {
      ?token,
      ...InjuryVocab.normalize(InjuryVocab.fromProfile(profile?['injuries'])),
    };
    final experience = profile?['fitness_experience']?.toString() ?? 'beginner';

    for (var i = 0; i < daysAhead; i++) {
      final d = today.add(Duration(days: i));
      final dateStr = istDateStr(d);
      final raw = HiveService.instance.workoutBox.get('schedule_$dateStr');
      if (raw is! Map) continue;
      if (raw['status'] == 'completed') continue;
      // C2 review-fix (e8f4a3): a terminal (moved/dropped) row is an audit
      // placeholder — no live workout there to substitute for.
      if (WorkoutRepository.isTerminalScheduleRow(raw['status'] as String?)) {
        continue;
      }

      final exercisesRaw = raw['exercises'];
      if (exercisesRaw is! List) continue;
      // The level the plan of this day was built for: it rises with the phases.
      final phase = raw['phase'];
      final level =
          PlanGenerator.effectiveLevel(experience, phase is num ? phase.toInt() : 1);

      // OI-358: one name per day. Without this, two affected exercises of one
      // category both get the same first match. Per date: a substitute may
      // repeat across days. A swapped-out name stays taken for its day.
      final takenNames = exerciseNameKeysOf(
          exercisesRaw.whereType<Map>().map(exerciseRowName));

      for (final ex in exercisesRaw) {
        if (ex is! Map) continue;
        final exId = (ex['exercise_id'] ?? ex['exercise_name'] ?? '')
            .toString();
        final exName = (ex['exercise_name'] ?? exId).toString();
        if (exId.isEmpty) continue;

        // The library row decides when there is one: a schedule entry can lack
        // its muscles, and never carries the injury tags.
        final libEntry = _resolveLibraryEntry(exId) ?? _libraryRowNamed(exName);
        final judged = libEntry ?? ex;
        if (!_exerciseHitsMuscles(judged, affectedMuscles) &&
            !InjuryVocab.isContraindicated(judged, {?token})) {
          continue;
        }

        final sub = _findSubstitute(
          fromId: exId,
          category: (ex['category'] ?? libEntry?['category'])?.toString(),
          like: judged,
          avoidMuscles: affectedMuscles,
          injuries: injuries,
          level: level,
          takenNames: takenNames,
          capability: capability,
        );
        if (sub == null) {
          unplaced.add(InjuryUnplaced(date: dateStr, exerciseName: exName));
          continue;
        }
        takenNames.add(exerciseNameKey(sub.name));
        swaps.add(InjurySwap(
          date: dateStr,
          fromId: exId,
          fromName: exName,
          toId: sub.id,
          toName: sub.name,
        ));
      }
    }
    return InjuryPlan(swaps: swaps, unplaced: unplaced);
  }

  void cacheSwaps(String intentId, List<InjurySwap> swaps) {
    _cache[intentId] = swaps;
  }

  List<InjurySwap>? getCachedSwaps(String intentId) => _cache[intentId];

  void clearCache(String intentId) => _cache.remove(intentId);

  // ---- helpers ----

  /// Map a top-level body part to the muscle / category names that the
  /// exercise library uses. Lower-cased substring matching is used downstream.
  Set<String> _affectedMusclesForBodyPart(String bodyPart) {
    switch (bodyPart) {
      case 'shoulder':
        return {'shoulder', 'rear delt', 'front delt', 'lateral delt', 'rotator cuff', 'delt'};
      case 'elbow':
        return {'biceps', 'triceps', 'forearm'};
      case 'wrist':
        return {'forearm', 'wrist'};
      case 'lower_back':
        return {'lower back', 'erector', 'spinal erector'};
      case 'upper_back':
        return {'upper back', 'trap', 'lat', 'rhomboid'};
      case 'knee':
        return {'quad', 'hamstring', 'knee'};
      case 'ankle':
        return {'calf', 'calves', 'ankle'};
      case 'hip':
        return {'hip', 'glute', 'hip flexor'};
      case 'neck':
        return {'neck', 'trap'};
      case 'chest':
        return {'chest', 'pec'};
      case 'hamstring':
        return {'hamstring'};
      case 'quad':
        return {'quad', 'quadricep'};
      case 'calf':
        return {'calf', 'calves'};
      default:
        return {};
    }
  }

  /// Returns true if the exercise (schedule entry OR library entry) loads
  /// any of the [affectedMuscles] (case-insensitive substring match).
  bool _exerciseHitsMuscles(Map ex, Set<String> affectedMuscles) {
    final muscles = <String>[];
    final pm = ex['primary_muscles'];
    if (pm is List) {
      muscles.addAll(pm.map((e) => e.toString().toLowerCase()));
    }
    final sm = ex['secondary_muscles'];
    if (sm is List) {
      muscles.addAll(sm.map((e) => e.toString().toLowerCase()));
    }
    final mg = ex['muscle_group'];
    if (mg is String) muscles.add(mg.toLowerCase());
    final cat = ex['category'];
    if (cat is String) muscles.add(cat.toLowerCase());
    final tf = ex['target_focus'];
    if (tf is String) muscles.add(tf.toLowerCase());

    for (final affected in affectedMuscles) {
      if (muscles.any((m) => m.contains(affected))) return true;
    }
    return false;
  }

  Map? _resolveLibraryEntry(String id) {
    final lib = HiveService.instance.exerciseBox.get(id);
    if (lib is Map && isLibraryRow(lib)) return lib;
    // The user's own custom beats its community copy, which never updates
    // (the same rule as swap_service.dart, diagnose e7c4a1).
    final cust = HiveService.instance.customBox.get(id);
    if (cust is Map) return cust;
    // Custom items keyed differently — scan for inner id match.
    for (final k in HiveService.instance.customBox.keys) {
      final v = HiveService.instance.customBox.get(k);
      if (v is Map && v['id'] == id) return v;
    }
    return lib is Map ? lib : null;
  }

  /// The library row called [name], for a planned row whose id the library no
  /// longer has; a retired name leads to the row that lists it as an alias.
  Map? _libraryRowNamed(String name) {
    Map? found;
    ExerciseRepository.instance.hasExactNameWhere(name, (row) {
      if (!isLibraryRow(row)) return false;
      found = row;
      return true;
    });
    return found;
  }

  /// The words of [row]'s list [field], in small letters.
  Set<String> _wordsOf(Map row, String field) {
    final v = row[field];
    return {
      if (v is List) ...v.map((e) => e.toString().toLowerCase())
      else if (v is String) v.toLowerCase()
    };
  }

  /// Mobility, cardio, prehab or strength. Lifts, jumps and skills are strength.
  String _kindOf(Map row) => switch (row['discipline']) {
        'mobility' || 'yoga' => 'mobility',
        'prehab' => 'prehab',
        'cardio' => 'cardio',
        _ => row['category'] == 'cardio' ? 'cardio' : 'strength',
      };

  /// How much [row] asks of the whole body, 1 to 5; an unmarked row counts as 3.
  num _demandOf(Map row) =>
      switch (row['cns_demand']) { final num n => n, _ => 3 };

  /// The best exercise of the app's own library that:
  ///   - is NOT [fromId]
  ///   - matches [category] (if provided)
  ///   - does NOT load any of [avoidMuscles]
  ///   - is not tagged unsafe for any of [injuries]
  ///   - the user's equipment covers ([capability]; null means no rule)
  ///   - is no skill, no olympic lift, no jump, no conditioning drill and no
  ///     jogging on the spot: nobody with an injury is handed a Front Lever or
  ///     a Power Clean, and no bad knee Mountain Climbers
  ///
  /// A community copy is never offered: it carries no injury tags, so nothing
  /// says it is safe. Best = the first of these in which two rows differ:
  ///   1. of the same kind as [like], the one that leaves (strength for strength)
  ///   2. a lift the plan may give this [level] (the core lists hold lifts only)
  ///   3. the same movement
  ///   4. a muscle the leaving one trains first
  ///   5. no heavy lift (`cns_demand` 4 or 5) for a lighter one
  ///   6. the substitutes curated for the injury, in their order
  ///      ([InjurySubstitutes])
  ///   7. compound for compound, isolation for isolation
  ///   8. counted in the same unit
  ///   9. the library's order
  ({String id, String name})? _findSubstitute({
    required String fromId,
    required String? category,
    required Map like,
    required Set<String> avoidMuscles,
    required Set<String> injuries,
    required String level,
    required Set<String> takenNames,
    required Set<String>? capability,
  }) {
    final box = HiveService.instance.exerciseBox;
    final wantedCat = category?.toLowerCase();
    final curated = InjurySubstitutes.preferredFor(injuries.toList());
    final kind = _kindOf(like);
    final patterns = _wordsOf(like, 'movement_pattern');
    final muscles = _wordsOf(like, 'primary_muscles');
    final types = _wordsOf(like, 'exercise_type');
    final demand = _demandOf(like);
    int unless(bool met, int cost) => met ? 0 : cost;
    ({String id, String name})? best;
    var bestRank = -1;
    for (final key in box.keys) {
      final raw = box.get(key);
      if (raw is! Map || !isLibraryRow(raw)) continue;
      final row = Map<String, dynamic>.from(raw);
      final id = (row['id'] ?? key).toString();
      if (id == fromId) continue;
      final cat = row['category']?.toString().toLowerCase();
      if (wantedCat != null && cat != null && cat != wantedCat) continue;
      if (_exerciseHitsMuscles(row, avoidMuscles)) continue;
      if (InjuryVocab.isContraindicated(row, injuries)) continue;
      final discipline = row['discipline'];
      if (const {'calisthenics_skill', 'olympic', 'conditioning'}
              .contains(discipline) ||
          (discipline == 'cardio' && cat == 'warmup') ||
          CoreListSelector.isJumpRow(row)) {
        continue;
      }
      if (capability != null &&
          !EquipmentCapability.canOfferInPicker(
              row['equipment_needed'], capability,
              isCustom: false)) {
        continue;
      }
      final name = (row['name'] ?? id).toString();
      if (takenNames.contains(exerciseNameKey(name))) continue;

      final curatedAt = curated.indexOf(name.toLowerCase());
      final rowKind = _kindOf(row);
      // Each step costs more than all the steps after it together.
      final rank = unless(rowKind == kind, 64000) +
          unless(
              rowKind != 'strength' ||
                  CoreListSelector.isCoreAtOrEasier(row, level),
              32000) +
          unless(_wordsOf(row, 'movement_pattern').any(patterns.contains), 16000) +
          unless(_wordsOf(row, 'primary_muscles').any(muscles.contains), 8000) +
          unless(_demandOf(row) < 4 || _demandOf(row) <= demand, 4000) +
          (curatedAt < 0 ? 999 : curatedAt) * 4 +
          unless(_wordsOf(row, 'exercise_type').any(types.contains), 2) +
          unless(row['logging_type'] == like['logging_type'], 1);
      if (best == null || rank < bestRank) {
        best = (id: id, name: name);
        bestRank = rank;
      }
    }
    return best;
  }
}
