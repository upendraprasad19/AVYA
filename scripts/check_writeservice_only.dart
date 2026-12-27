// scripts/check_writeservice_only.dart
//
// Gate: 49
//
// Gate (E.13 — Audit 2026-05-16 framework deliverable):
// All writes to workoutBox / nutritionBox / healthBox must go through the
// canonical WriteService for that domain.
//
// Allowed-writers list (per E.13 spec + docs/architecture/sync.md SoT registry):
//   - WorkoutWriteService  (sole writer for workoutBox)
//   - NutritionWriteService (sole writer for nutritionBox)
//   - HealthWriteService   (sole writer for healthBox — built in E.7)
//   - WorkoutScheduleService (E.6 transitional — refactor target; flagged
//                             but allowed until E.6 lands)
//   - HiveService          (boot / clearAllData)
//   - SyncService          (restore from cloud)
//   - UserConfigMigrator   (one-shot configBox → userBox migration)
//   - ExlogKeyMigrator     (one-shot exlog_* key canonicalization)
//   - HiveFieldRenameMigrator (one-shot field-rename migration)
//
// Detection: source-grep `<box>.put(` / `<box>.delete(` in lib/ where
// `<box>` is workoutBox / nutritionBox / healthBox. The owning class
// (resolved by walking backwards to `class <Name>`) must be in the
// allowed list; otherwise the line is flagged as a violation.
//
// Exit 0 = pass.
// Exit 1 = fail.
//
// Usage: dart run scripts/check_writeservice_only.dart

import 'dart:io';

const allowedClasses = <String>{
  'WorkoutWriteService',
  'NutritionWriteService',
  'HealthWriteService',
  'WorkoutScheduleService', // E.6 transitional — refactor target
  // Tech-debt audit 2026-05-20 / A2 (B5 D13-D17, closes-diagnose d882ca) split
  // the 1970-LOC `WorkoutScheduleService` into three canonical owners. Each
  // remains a sole writer for its slice of the workout-schedule domain:
  //   - TemplateService            — assignTemplateToDate / unschedule /
  //                                   cleanSyncTemplateSchedule. Owns the
  //                                   `schedule_<date>` rows for template-
  //                                   scheduled days.
  //   - WorkoutScheduleReadService — plan-generation orchestration +
  //                                   calendar queries. Owns the
  //                                   `current_plan` summary blob and
  //                                   `phase_started_at` write on first plan
  //                                   generation.
  // Both are referenced by the train_provider + screens via the
  // workoutScheduleReadServiceProvider singleton-deprecation path; their
  // writes participate in the same syncWorkoutData fan-out + telemetry pair
  // as WorkoutScheduleService did pre-split.
  'TemplateService',
  'WorkoutScheduleReadService',
  'HiveService',
  'SyncService',
  'UserConfigMigrator',
  'ExlogKeyMigrator',
  'HiveFieldRenameMigrator',
  'LoggingTypeRepairMigrator', // existing one-shot
  // Restore-completeness heal (diagnose a7d3f1) — re-applies the cloud
  // plan_json snapshot to `schedule_*` rows when a fresh-install restore left a
  // planned day content-less. Writes schedule_* directly like the SyncService
  // restore methods (shares mergeScheduleEntry); a legitimate restore writer.
  'PlanIntegrityReconciler',
  // day-swapper + sync-load Task 23 (diagnose b6e1c8) — one-time per-user
  // repair of schedule_<date> hybrid rows. Writes schedule_* directly, same
  // shape as every other one-shot *_migrator.dart above.
  'ScheduleHybridRepairMigrator',
  // d4b8e1 Batch 0b (diagnose c3e9a4) — one-time per-user strip of the customs
  // lever L2 auto-appended to future planned days. Its row writes go through
  // WorkoutWriteService.upsertScheduled; the only direct put is its own
  // workoutBox latch flag.
  'L2CustomAppendRepairMigrator',
};

// Files whose top-level scope is OK (e.g. extension files / part files
// that extend an allowed class).
const allowedFilePathFragments = <String>[
  'lib/core/services/workout_write_service.dart',
  'lib/core/services/nutrition_write_service.dart',
  'lib/core/services/health_write_service.dart',
  'lib/core/services/hive_service.dart',
  'lib/core/services/user_config_migrator.dart',
  'lib/core/services/exlog_key_migrator.dart',
  'lib/core/services/hive_field_rename_migrator.dart',
  'lib/core/services/logging_type_repair_migrator.dart',
  'lib/core/services/schedule_hybrid_repair_migrator.dart',
  'lib/core/services/workout_schedule_service.dart',
  // SyncService is part-split.
  'lib/core/services/sync_service.dart',
  'lib/core/services/sync/',
  // Debug-only year-simulation harness (kDebugMode-gated, release-inert).
  // resetJourney wipes Hive keys (streaks/steps_today/steps_date) + writes a
  // raw step_log row to re-baseline a clean journey; it is a test/QA driver,
  // not a production write path. Added 2026-05-31 with the year-sim harness.
  'lib/features/dev/',
];

// Known pre-existing violations slated for remediation in audit phases
// E.5 / E.6 / E.7. Documented in docs/audit/2026-05-16/e13-discovered-violations.md.
// Each entry is `<relPath>:<class>:<box>.<op>`. When the corresponding
// remediation lands, REMOVE the entry from this allowlist — the script
// will then catch any regression.
const knownViolations = <String>{
  // a4c7d1 (2026-09-22): AuthSessionBootstrapper._healMismatchedExerciseLogs
  // is a one-time boot healer that fixes persisted exlog_* rows with format
  // mismatches (e.g., from mid-workout swaps). It bypasses WorkoutWriteService
  // because it's a remedial operation, not a normal user-initiated write.
  'lib/core/services/auth_session_bootstrapper.dart:AuthSessionBootstrapper:workoutBox.put',
  // E.7 — HealthWriteService build-out
  'lib/core/services/health_sync_service.dart:HealthSyncService:healthBox.put',
  'lib/features/ai_coach/services/conversational_log_handler.dart:ConversationalLogHandler:healthBox.put',
  // E.6 — WorkoutScheduleService refactor
  'lib/features/train/providers/train_provider.dart:ActiveWorkoutNotifier:workoutBox.put',
  // Coach workout parity 1a (OI-379): the weekly `streaks` row moved out of
  // ActiveWorkoutNotifier into the shared completion step, unchanged.
  'lib/features/train/services/workout_completion_bookkeeping.dart:WorkoutCompletionBookkeeping:healthBox.put',
  'lib/features/train/providers/train_provider.dart:TemplatesNotifier:workoutBox.put',
  // OI-252 (2026-09-27): TemplatesNotifier.deleteTemplate's own
  // workoutBox.delete was REMOVED — it now routes through
  // WorkoutWriteService.instance.deleteTemplate(templateId), so this
  // entry's violation no longer occurs. Left out deliberately (not just
  // left in as dead weight): an orphaned allowlist entry is the same
  // stale-doc-rot class as a stale file:line citation.
  'lib/features/train/repositories/workout_repository.dart:WorkoutRepository:workoutBox.put',
  'lib/features/train/screens/active_workout_screen.dart:ActiveWorkoutScreen:workoutBox.put',
  // E.7-adjacent — ActiveWorkoutPersistence is a legitimate single-purpose
  // writer for `active_workout_session`; pending registry addition.
  'lib/features/train/services/active_workout_persistence.dart:ActiveWorkoutPersistence:workoutBox.put',
  'lib/features/train/services/active_workout_persistence.dart:ActiveWorkoutPersistence:workoutBox.delete',
  // 2026-12-27 (closes-diagnose 6f2d9a): UnfinishedWorkoutStore is the sole
  // writer of its two phone-only keys, `unfinished_workout` and
  // `unfinished_workout_missed` (docs/sot_registry.yaml, unfinished_workout).
  // It never writes history or a schedule row: a finished workout still goes
  // through WorkoutWriteService.
  'lib/core/services/unfinished_workout_store.dart:UnfinishedWorkoutStore:workoutBox.put',
  'lib/core/services/unfinished_workout_store.dart:UnfinishedWorkoutStore:workoutBox.delete',
  // 2026-05-27 (gate-cleanup batch, closes-diagnose `<gate-cleanup>`):
  // WarmupCooldownSection writes a per-day checkbox state cache at key
  // `warmup_checks_<ist-date>_<exercise-slug>` to survive scroll / reopen.
  // The key prefix `warmup_checks_` is intentionally NOT in the SoT
  // registry — it's pure widget UI state, not a domain mutation. The
  // matching read at `_loadChecks` lives in the same widget. Forcing this
  // through a WriteService would over-engineer a localStorage cache.
  'lib/features/train/screens/active_workout/warmup_cooldown_section.dart:<top-level>:workoutBox.put',
};

final boxAccessRegex = RegExp(
  r'\b(workoutBox|nutritionBox|healthBox)\s*\.\s*(put|delete)\s*\(',
);

final classDeclRegex = RegExp(r'^\s*class\s+([A-Z][A-Za-z0-9_]*)');

void main(List<String> args) async {
  final projectRoot = Directory.current.path.replaceAll('\\', '/');
  final libDir = Directory('$projectRoot/lib');
  if (!libDir.existsSync()) {
    stderr.writeln('[check_writeservice_only] ERROR: lib/ not found');
    exit(1);
  }

  final violations = <String>[];

  for (final entity in libDir.listSync(recursive: true)) {
    if (entity is! File || !entity.path.endsWith('.dart')) continue;
    final rel = entity.path
        .replaceAll('\\', '/')
        .replaceFirst('$projectRoot/', '');

    if (_isAllowedFile(rel)) continue;

    final content = entity.readAsStringSync();
    final lines = content.split('\n');

    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      final m = boxAccessRegex.firstMatch(line);
      if (m == null) continue;

      // Skip commented lines.
      final trimmed = line.trimLeft();
      if (trimmed.startsWith('//') || trimmed.startsWith('*')) continue;

      // Resolve owning class by walking up.
      String? owningClass;
      for (var j = i; j >= 0; j--) {
        final cm = classDeclRegex.firstMatch(lines[j]);
        if (cm != null) {
          owningClass = cm.group(1);
          break;
        }
      }

      if (owningClass == null || !allowedClasses.contains(owningClass)) {
        // Check known-violations allowlist before flagging.
        final signature = '$rel:${owningClass ?? "<top-level>"}:'
            '${m.group(1)}.${m.group(2)}';
        if (knownViolations.contains(signature)) {
          continue; // Pre-existing — already documented.
        }
        violations.add(
          '$rel:${i + 1} — ${m.group(1)}.${m.group(2)}(...) '
          'in class `${owningClass ?? "<top-level>"}` (not on allowed-writers list)',
        );
      }
    }
  }

  if (violations.isEmpty) {
    stdout.writeln(
        '[check_writeservice_only] PASS — all workoutBox/nutritionBox/healthBox '
        'put/delete callsites are inside an allowed WriteService.');
    exit(0);
  } else {
    stderr.writeln('\n[check_writeservice_only] FAIL — ${violations.length} '
        'box.put/delete calls outside allowed WriteServices:');
    for (final v in violations.take(30)) {
      stderr.writeln('  $v');
    }
    if (violations.length > 30) {
      stderr.writeln('  ... and ${violations.length - 30} more.');
    }
    stderr.writeln('\n  Fix: route the write through WorkoutWriteService / '
        'NutritionWriteService / HealthWriteService.');
    exit(1);
  }
}

bool _isAllowedFile(String relPath) {
  for (final frag in allowedFilePathFragments) {
    if (relPath.contains(frag)) return true;
  }
  return false;
}
