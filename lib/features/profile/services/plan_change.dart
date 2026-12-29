// A change of the profile that changes the plan, made from a card (first month
// 3c "From now on", 3d "Work around it"): what Edit Profile's Save and its
// "Reschedule" do for the same field.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/constants/equipment_defaults.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/workout_schedule_service.dart';
import 'package:icanbefitter/core/utils/injury_vocab.dart';
import 'package:icanbefitter/features/train/providers/workout_surface_invalidation.dart';
import 'package:icanbefitter/features/train/services/chosen_training_days.dart';
import 'package:icanbefitter/shared/repositories/user_repository.dart';

import '../providers/profile_provider.dart' show userProfileProvider;

/// Stores [updates] and builds the plan again from [from] on. [locks]: fields
/// the coach may not change by itself afterwards. False when it did not work, and
/// the profile is then what it was: a second try does it all again. [providers]
/// outlives the card.
Future<bool> changePlanProfile(
  ProviderContainer providers,
  Map<String, dynamic> updates, {
  required DateTime from,
  List<String> locks = const [],
}) async {
  final users = UserRepository.instance;
  final before = users.getProfile() ?? const <String, dynamic>{};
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
