import 'package:icanbefitter/core/utils/exercise_name_identity.dart';
import 'package:icanbefitter/core/utils/injury_vocab.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/train/repositories/workout_repository.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/core_list_selector.dart' show CoreListSelector;
import 'package:icanbefitter/shared/repositories/plan_engine/equipment_capability.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/injury_substitutes.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/training_history_analyzer.dart';

import '../../../core/services/auto_appended_custom.dart' show isLibraryRow;
import '../../../core/services/hive_service.dart';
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
    final level = profile?['fitness_experience']?.toString() ?? 'beginner';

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
  /// longer has.
  Map? _libraryRowNamed(String name) {
    final wanted = exerciseNameKey(name);
    for (final row in HiveService.instance.exerciseBox.values) {
      if (row is Map &&
          isLibraryRow(row) &&
          exerciseNameKey((row['name'] ?? '').toString()) == wanted) {
        return row;
      }
    }
    return null;
  }

  Set<String> _patternsOf(Map row) {
    final p = row['movement_pattern'];
    return {if (p is List) ...p.map((e) => e.toString()) else if (p is String) p};
  }

  /// Mobility, cardio, prehab or strength. Lifts, jumps and skills are strength.
  String _kindOf(Map row) => switch (row['discipline']) {
        'mobility' || 'yoga' => 'mobility',
        'prehab' => 'prehab',
        'cardio' => 'cardio',
        _ => row['category'] == 'cardio' ? 'cardio' : 'strength',
      };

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
  /// says it is safe. Best = first what the plan may give this [level], then
  /// what is of the same kind as [like], the one that leaves (strength for
  /// strength), then the same movement, then the substitutes curated for the
  /// injury ([InjurySubstitutes]), then what is counted in the same unit, then
  /// the library's order.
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
    final patterns = _patternsOf(like);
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
      final rank = (CoreListSelector.isCoreAtOrEasier(row, level) ? 0 : 8000) +
          (_kindOf(row) == kind ? 0 : 4000) +
          (_patternsOf(row).any(patterns.contains) ? 0 : 2000) +
          (curatedAt < 0 ? 999 : curatedAt) * 2 +
          (row['logging_type'] == like['logging_type'] ? 0 : 1);
      if (best == null || rank < bestRank) {
        best = (id: id, name: name);
        bestRank = rank;
      }
    }
    return best;
  }
}
