// A change of the profile that changes the plan, made from a card (first month
// 3c "From now on", 3d "Work around it"): what Edit Profile's Save and its
// "Reschedule" do for the same field.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/constants/equipment_defaults.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/workout_schedule_service.dart';
import 'package:icanbefitter/core/utils/injury_vocab.dart';
import 'package:icanbefitter/features/train/providers/workout_surface_invalidation.dart';
import 'package:icanbefitter/features/train/services/chosen_training_days.dart';
import 'package:icanbefitter/shared/repositories/user_repository.dart';

import '../providers/profile_provider.dart' show userProfileProvider;

Future<void> _last = Future.value();

/// Stores what [change] makes of the profile (null: it is that already) and
/// builds the plan again from [from] on. One at a time: Home can show two cards
/// that end here, and the second must see what the first stored. [locks]: fields
/// the coach may not change by itself afterwards. False when it did not work, and
/// the profile is then what it was: a second try does it all again. [providers]
/// outlives the card.
Future<bool> changePlanProfile(
  ProviderContainer providers,
  Map<String, dynamic>? Function(Map<String, dynamic> profile) change, {
  required DateTime from,
  List<String> locks = const [],
}) {
  final owner = HiveUserSession.currentOwnerFullId;
  final run = _last.then((_) async {
    // Somebody else's boxes by now.
    if (HiveUserSession.currentOwnerFullId != owner) return false;
    try {
      return await _change(providers, change,
          from: from, locks: locks, owner: owner);
    } catch (e, st) {
      unawaited(
          ErrorTelemetry.recordNonFatal(e, st, reason: 'plan_change_card'));
      return false;
    }
  });
  _last = run;
  return run;
}

Future<bool> _change(
  ProviderContainer providers,
  Map<String, dynamic>? Function(Map<String, dynamic> profile) change, {
  required DateTime from,
  required List<String> locks,
  required String? owner,
}) async {
  final users = UserRepository.instance;
  final before = users.getProfile() ?? const <String, dynamic>{};
  final updates = change(before);
  if (updates == null) return true;
  try {
    await users.updateProfileFields(updates);
    final schedule = WorkoutScheduleService.instance;
    if (schedule.hasPlan()) {
      final profile = users.getProfile() ?? const <String, dynamic>{};
      final perWeek = profile['days_per_week'];
      final days = perWeek is num ? perWeek.toInt() : 4;
      final phase = users.getProgress()?['current_phase'];
      await schedule.generateAndScheduleFromDate(
        goal: profile['primary_goal'] as String? ?? 'general_fitness',
        equipment: equipmentAccessOf(profile),
        daysPerWeek: days,
        fromDate: from,
        experienceLevel:
            profile['fitness_experience'] as String? ?? 'intermediate',
        phase: phase is num ? phase.toInt() : 1,
        preferredDays: chosenTrainingDays(days),
        injuries: InjuryVocab.fromProfile(profile['injuries']),
      );
    }
    if (locks.isNotEmpty) {
      unawaited(UserRepository.lockCoachExtractionFields(locks));
    }
    unawaited(SyncService.instance.pushSnapshot());
    return true;
  } catch (e, st) {
    unawaited(ErrorTelemetry.recordNonFatal(e, st, reason: 'plan_change_card'));
    if (HiveUserSession.currentOwnerFullId != owner) return false;
    // Only the profile: the generator runs before the first row is touched, so
    // a plan that could not be made left the old one.
    try {
      await users.updateProfileFields(
          {for (final key in updates.keys) key: before[key]});
    } catch (e, st) {
      unawaited(
          ErrorTelemetry.recordNonFatal(e, st, reason: 'plan_change_undo'));
    }
    return false;
  } finally {
    providers.invalidate(userProfileProvider);
    invalidateWorkoutSurfaces(providers.invalidate, source: 'plan_change');
  }
}
