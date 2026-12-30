// scripts/check_hive_map_field_drift.dart
//
// Gate: 19
//
// Gate 19 — Hive Map field-key drift detector (Theme G, closes-diagnose
// 2026-05-22 ec4d27 sibling + the durable mitigation for the 10th
// writer/reader drift caught this batch).
//
// THE CLASS WE'RE CATCHING
// ------------------------
// Writer puts a literal map into Hive under a key prefixed `concept_*`:
//
//   await box.put('exlog_${date}_$hash', {
//     'exercise_name': name,
//     'set_number': sets.length,
//     'weight_kg': weight,
//     ...
//   });
//
// Reader later does `map['field_name']` on a value pulled out of the
// same prefix:
//
//   for (final raw in box.values) {
//     if (raw is! Map) continue;
//     final log = Map<String, dynamic>.from(raw);
//     final sets = log['sets_completed'] as int?;   // ← BUG
//   }
//
// The writer field is `set_number`. The reader field is `sets_completed`.
// Both pass type checks. Source-grep tests for each side pass. The bug
// is silent. 10 instances of this class since APK Test #6.
//
// WHAT THIS GATE DOES (v1, regex-based)
// -------------------------------------
// For each KNOWN concept prefix (canonical writers identified in the
// SoT registry), maintain an expected EMIT set of field names. Scan
// the codebase for `['field_name']` accesses on variables that LOOK
// LIKE they came from the corresponding Hive map (i.e. variable
// names matching `log` / `entry` / `raw` / `m` / `record` / `value`
// followed by `Map<String, dynamic>.from(...)` patterns).
//
// Any read field NOT in the expected EMIT set for the corresponding
// prefix is flagged as a DRIFT CANDIDATE.
//
// BASELINE
// --------
// `backups/gate19_drift_baseline.txt` grandfathers all candidates
// present on landing-day commit. NEW occurrences (not in baseline)
// hard-fail. Per-file granularity. Refresh the baseline with
// `--update-baseline` after closing a true drift in a separate commit.
//
// PER-CONCEPT EMIT FIELD MAP
// --------------------------
// Source of truth is THIS FILE for v1 (we maintain it by hand pinning
// only canonical writers). The SoT registry `hive.emit_fields` schema
// extension proposed in the Theme G spec is a follow-up — landing the
// detector + baseline first lets us catch regressions immediately
// while the schema work proceeds independently.

import 'dart:io';

const _expectedEmitFields = <String, Set<String>>{
  // exlog_* writer: WorkoutWriteService.logExercise
  // (lib/core/services/workout_write_service.dart:166)
  'exlog': {
    'exercise_name', 'date', 'set_number', 'reps_completed', 'weight_kg',
    'volume_kg', 'logging_type', 'workout_log_id',
    'duration_seconds', 'distance_km', 'sets', 'warm_up_sets',
    'source', 'updated_at_ms', 'created_at', 'id', 'notes',
    // W3.3 (Batch 11-A): forward-only library exercise id — emitted by
    // logExercise (STICKY), read by ProgressionResolver for id-keyed history.
    'exercise_id',
    // Legacy fields accepted in dual-name fallback (Test #6 transition):
    'sets_completed', 'sets_detail',
    // EditLogExerciseRow.fromLog accepts these:
    'duration_sec', 'volume',
    // Restore writers stamp these:
    'is_swapped', 'original_date',
    // Coach workout parity 1c (C1b): the sticky Hive-local chat marker,
    // written by logExercise / moveExerciseLogs / ExlogKeyMigrator and read
    // by Active Workout's chat snapshot (chat_logged_exercises.dart).
    'coach_logged',
  },
  // nlog_* writer: NutritionWriteService.logMeal
  'nlog': {
    'food_name', 'meal_type', 'date', 'calories', 'protein_g',
    'carbs_g', 'fat_g', 'fiber_g', 'servings', 'serving_unit',
    'logged_at_ms', 'source', 'id', 'cloud_id',
    'updated_at_ms', 'created_at', 'notes',
    // saveMealPreset writes:
    'meal_name', 'items',
    // Cart auditor + scan meal output:
    'image_url', 'analysis_type',
    // Conversational tool dispatcher:
    'kcal',
    // Restore-path legacy field names (Test #6 dual-name fallback):
    'name', 'calories_kcal',
    // logMeal stamps the chosen (occurrence) key into both `id` and
    // `log_key`; NlogKeyMigrator re-stamps both and records `migrated_from`
    // (OI-493 Landing B, diagnose 4cb58f: an interrupted run re-reads it).
    'log_key', 'migrated_from',
    // OI-348 Landing 1a-ii (a6c4e2): logMeal emits `logged_at` (ISO) and the
    // stable `entry_id`; saved-meal rows carry `is_saved_meal`; every item map
    // carries `quantity_g`. First read by the slot sync engine.
    'logged_at', 'entry_id', 'is_saved_meal', 'quantity_g',
  },
  // schedule_* writer: WorkoutScheduleService → WorkoutWriteService.upsertScheduled
  'schedule': {
    // `phase` stamped at generation (F-B 2026-06-05) — bucketPastRows groups by it.
    'date', 'phase', 'week', 'day_of_week', 'type', 'workout_day_index',
    'workout_name', 'workout_focus', 'exercises', 'warmup',
    'cooldown', 'finisher', 'week_character', 'status',
    'completed_at', 'is_swapped', 'original_date', 'source',
    'updated_at_ms', 'workout_log_id', 'id',
    // Per-exercise nested map fields (inside `exercises`):
    'name', 'sets', 'reps', 'rest_sec', 'logging_type', 'order',
    'movement_pattern', 'suitable_for', 'equipment_needed',
    // SwapService.swapExercise stamps the replacement exercise map with the
    // swap marker + the name it replaced (LEVER 6 demotion source).
    'swapped_via', 'swapped_from',
    // Free-tier "Hold the Line": WorkoutScheduleWriteService.holdWeek stamps
    // both on every copied row (:287-288). Emitted since the hold-mechanic
    // batch; first READ by the hold-display batch's
    // WorkoutScheduleReadService.holdWeeks / holdOrdinalForDate /
    // holdWeekSessionProgress — which is why the gate only fires now.
    // `is_hold` is Hive+plan_json only (deliberately kept out of the
    // scheduled_workouts cloud push field-set so it cannot 400).
    'is_hold', 'hold_ordinal',
    // Reschedule terminal rows (C2, e8f4a3): _executeRescheduleWeek re-stamps
    // the SOURCE row in place via upsertScheduled instead of raw-deleting it.
    // Read back by the terminal-row contract test; 'moved'/'dropped' statuses
    // are skipped by WorkoutRepository.isInvisibleToStreak (c1a9d4).
    'moved_to', 'moved_via', 'moved_at', 'dropped_via', 'dropped_at',
    // day-swapper-sync-load: WorkoutWriteService.upsertScheduled (:643) stamps
    // arranged_at_ms on any rewrite of a date that already carries it (unless
    // the source is daySwap, which sets it itself, or restore, which copies
    // it); DaySwapRules also sets it directly on a swap (day_swap_rules.dart:151).
    // First READ by PlanIntegrityReconciler.snapshotArrangementWinsKeys (T21,
    // spec sec 5.7 L3) — which is why the gate only fires now.
    'arranged_at_ms',
    // OI-252 (f4a8c2): the cloud `template_id` FK, carried into the Hive
    // schedule map so a restore/reconcile pass can resolve the referenced
    // template's identity (incl. detecting a deleted one) without a second
    // live query. Emitted by WorkoutWriteService.upsertScheduled and by the
    // restore paths' merged-map write (sync_workout.dart).
    'template_id',
    // OI-456 piece A: PlannedExercise.toMap emits `rep_range` (models.dart:241) and
    // SwapService.swapExerciseInDay now carries the incoming row's `rep_range` onto the
    // replacement, so the time estimate derives the same archetype as the stamped rest.
    'rep_range',
  },
  // wlog_* writer: WorkoutWriteService.markCompleted (workout summary row).
  // f1c8e4: markCompleted stamps type:'workout_log' + completed_at (ISO) +
  // completed_at_ms + duration_seconds + optional rpe — count/history readers
  // filter on `type` and read `completed_at`; extend the emit set to match.
  'wlog': {
    'type', 'date', 'completed_at', 'completed_at_ms', 'started_at',
    'workout_name', 'workout_focus', 'workout_log_id', 'sets_completed',
    'total_volume_kg', 'duration_minutes', 'duration_seconds', 'rpe',
    'exercises', 'id', 'updated_at_ms', 'created_at', 'source',
    // Legacy alternate names:
    'set_number', 'total_sets',
  },
};

/// File paths to scan (relative to repo root). Limited to high-risk
/// reader surfaces — providers + repositories + screens + services.
const _readerScanPaths = <String>[
  'lib/features',
  'lib/shared/repositories',
  'lib/core/services',
];

/// Files to skip (writers themselves + canonical aggregators that
/// legitimately use the full emit set as part of their writer contract).
const _skipFiles = <String>[
  'lib/core/services/workout_write_service.dart',
  'lib/core/services/nutrition_write_service.dart',
  'lib/core/services/health_write_service.dart',
  'lib/core/services/workout_schedule_write_service.dart',
  // Debug-only year-simulation harness (kDebugMode-gated, release-inert). It
  // references many Hive prefixes (for reset) and reads profile/progress/
  // schedule maps, which the prefix heuristic mis-attributes to exlog_* drift.
  // Not a production reader of canonical maps. Added 2026-05-31.
  'lib/features/dev/simulation_service.dart',
];

void main(List<String> args) {
  final updateBaseline = args.contains('--update-baseline');
  final warnOnly = args.contains('--warn-only');

  final baselineFile = File('backups/gate19_drift_baseline.txt');
  final baseline = <String>{};
  if (baselineFile.existsSync()) {
    baseline.addAll(baselineFile
        .readAsLinesSync()
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty && !l.startsWith('#')));
  }

  final candidates = <String>{};

  for (final scanRoot in _readerScanPaths) {
    final dir = Directory(scanRoot);
    if (!dir.existsSync()) continue;
    final dartFiles = dir
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .where((f) {
      final normalized = f.path.replaceAll('\\', '/');
      return !_skipFiles.any((s) => normalized.endsWith(s));
    });

    for (final file in dartFiles) {
      final content = file.readAsStringSync();
      // Strip line + block comments so the comment containing the
      // pre-fix pattern doesn't flag.
      final stripped = content
          .replaceAll(RegExp(r'/\*[\s\S]*?\*/'), '')
          .replaceAll(RegExp(r'//[^\n]*'), '');

      for (final entry in _expectedEmitFields.entries) {
        final prefix = entry.key;
        final expected = entry.value;
        // Heuristic for "this file reads from the `prefix_*` Hive map":
        //   - Contains a `keyStr.startsWith('${prefix}_')` predicate
        //     (the canonical exlog walk-back pattern from
        //     loadAllExercisePRs / graduation_provider), OR
        //   - Contains a `box.get('${prefix}_...')` literal that maps
        //     to the same prefix.
        final looksLikePrefixReader =
            RegExp("startsWith\\('${prefix}_'\\)").hasMatch(stripped) ||
                RegExp("box\\.get\\('${prefix}_").hasMatch(stripped) ||
                RegExp("'${prefix}_'").hasMatch(stripped);
        if (!looksLikePrefixReader) continue;

        // Extract every `['field']` literal access in the file.
        final accessPattern = RegExp(r"\['([a-z_][a-z0-9_]*)'\]");
        final reads = accessPattern.allMatches(stripped).map((m) =>
            m.group(1)!).toSet();

        // Drift candidates = reads MINUS expected set.
        for (final read in reads) {
          if (expected.contains(read)) continue;
          // Skip common non-Hive accesses that often look like map reads
          // (provider state, JSON request bodies, response data, etc.)
          // — heuristically these are short fields we already vetted.
          if (_alwaysOk.contains(read)) continue;
          final candidate =
              '${file.path.replaceAll('\\', '/')} :: ${prefix}_* :: $read';
          candidates.add(candidate);
        }
      }
    }
  }

  if (updateBaseline) {
    baselineFile.parent.createSync(recursive: true);
    final sorted = candidates.toList()..sort();
    baselineFile.writeAsStringSync(
      '# Gate 19 — Hive Map field-key drift baseline\n'
      '# Auto-generated by scripts/check_hive_map_field_drift.dart --update-baseline.\n'
      '# Grandfathered entries below — NEW occurrences hard-fail the gate.\n'
      '# Refresh after closing a true drift in a separate commit.\n'
      '#\n'
      '# Format: <file_path> :: <prefix>_* :: <field_name>\n'
      '\n${sorted.join('\n')}\n',
    );
    stdout.writeln(
        '[Gate 19] BASELINE UPDATED: ${sorted.length} drift candidates recorded.');
    exit(0);
  }

  // Diff against baseline.
  final novel = candidates.where((c) => !baseline.contains(c)).toList()
    ..sort();
  if (novel.isEmpty) {
    stdout.writeln('[Gate 19] PASS: '
        '${candidates.length} drift candidates (all in baseline).');
    exit(0);
  }

  stderr.writeln('[Gate 19] FAIL: ${novel.length} NEW drift candidate(s):');
  for (final n in novel.take(20)) {
    stderr.writeln('  - $n');
  }
  if (novel.length > 20) {
    stderr.writeln('  ... and ${novel.length - 20} more');
  }
  stderr.writeln(
      '\n  Each line is a `[\'field_name\']` access in a file that reads a '
      'Hive map with the prefix, where `field_name` is NOT in the\n'
      '  canonical writer\'s emit set. Either:\n'
      '    (a) The field IS in the writer\'s emit set — extend \n'
      '        `_expectedEmitFields` in scripts/check_hive_map_field_drift.dart.\n'
      '    (b) The field is legitimately unrelated to the Hive map — add \n'
      '        to `_alwaysOk` set, OR explicitly clone the map and rename \n'
      '        the variable to avoid heuristic match.\n'
      '    (c) THIS IS REAL DRIFT — fix the reader to use the canonical \n'
      '        field name (or extend the writer\'s emit set).\n'
      '\n  After closing a true drift, run with --update-baseline.\n'
      '\n  See lib/features/train/CLAUDE.md `feedback_writer_reader_field_'
      'drift_recurring.md` for the bug class history.');

  exit(warnOnly ? 0 : 1);
}

/// Fields that are common across many non-Hive contexts (provider state,
/// JSON request bodies, response bodies). These get suppressed so the
/// gate noise stays low. NOT a license to drift — extend with care.
const _alwaysOk = <String>{
  // Provider state + UI render:
  'value', 'label', 'icon', 'title', 'subtitle', 'message', 'error',
  'isLoading', 'error_class', 'status', 'data', 'items', 'result',
  // OI-252 (f4a8c2): `deleted_at` is a `workout_templates` CLOUD ROW / embed
  // field (read off `tmpl['deleted_at']` inside the template-embed map, or
  // off the cloud row map while iterating `_restoreWorkoutTemplates`), never
  // an exlog_/schedule_/wlog_ Hive map field. The heuristic flags it under
  // all three prefixes anyway because it scans `['field']` accesses
  // FILE-WIDE (sync_workout.dart contains readers for every prefix) rather
  // than scoped to the specific map instance being read.
  'deleted_at',
  // OI-771 (6d2f94): `template_mark` is a field of a `schedule_` row, written by TemplateService.assignTemplateToDate and
  // by `_restoreScheduledWorkouts`, which reads it. In the `schedule` set alone it is not enough: the scan is file-wide,
  // and sync_workout.dart reads the other prefixes too.
  'template_mark',
  // Unit 3C (f3c9a6): `profile_injury_added` is a key of a coach TOOL RESULT's `data` map (ToolExecutionResult.data,
  // read by `profileInjuryAdded` and the confirm card), never a schedule_ / exlog_ / wlog_ Hive field. tool_dispatcher.dart
  // also reads schedule_ rows, so the file-wide heuristic flags it.
  'profile_injury_added',
  // L1a-2 U4 (c6a9d3): `deleted_at_ms` / `empty_pass` are fields of a `PendingExlogDeletes`
  // QUEUE ENTRY (userBox['pending_exlog_deletes'], read off `entry[...]` in
  // `_drainPendingExlogDeletes`), never an exlog_/schedule_/wlog_ Hive map
  // field; the heuristic flags it FILE-WIDE under all three prefixes.
  'deleted_at_ms', 'empty_pass',
  // Slice D (b7d3e5): the weekly-streak marker, a key of userBox['progress'],
  // read in train_provider.dart where exlog_ maps are also read.
  'last_counted_week_key',
  // d7a3e5 (Piece B): `last_workout_date` is a key of userBox['progress'] (read
  // in ai_snapshot_builder.dart `_getPlanStatus`, where exlog_/nlog_/wlog_ maps
  // are also read) and `reason` is the schedule row's placeholder tag
  // (`pre_onboarding`) read by `lapseFacts`; neither is a field of the map the
  // file-wide heuristic matched them against.
  'last_workout_date', 'reason',
  // JSON request/response bodies for Edge Functions:
  // restore-user-snapshot (C3) bundle ENVELOPE — read off the EF JSON response
  // (data['schema_version'] / data['tables']), NOT off any exlog_/wlog_ Hive map.
  'schema_version', 'tables',
  'text', 'image', 'image_url', 'type', 'meal_name', 'analysis_type',
  'kcal', 'protein', 'carbs', 'fat', 'fiber', 'quantity', 'name',
  'meal_type',
  // Common non-Hive map shapes:
  'id', 'created_at', 'updated_at', 'user_id', 'date',
  // Subscription / billing:
  'plan', 'expires_at', 'is_pro',
  // user_progress map (read by phaseForDate — NOT a schedule_* field; Obs 1):
  'current_phase',
  // user_progress map — read by _persistCurrentStreakDays (reckon decay persist,
  // OBS-8b e9d4b7); NOT an exlog/schedule/wlog field. The prefix heuristic
  // mis-attributes it because workout_repository also walks those prefixes for
  // the streak/PR calc.
  'current_streak_days',
  // Profile canonical TARGET fields — read by the AI snapshot's daily_targets +
  // daily_calorie_target (f3c8d1) from userBox['profile'], NOT from exlog/nlog/
  // wlog rows. The prefix heuristic mis-attributes them because ai_snapshot_builder
  // also reads those prefixes for PRs / meals / logs.
  'daily_calories', 'protein_grams', 'carb_grams', 'carbs_grams', 'fat_grams',
  // Diet plan Unit 3a — `diet_strategy` is a canonical userBox['profile'] field
  // read by the AI snapshot (_dietStrategyTargets) to apply the strategy to
  // daily_targets. NOT an exlog_/nlog_/wlog_ field; same mis-attribution as the
  // target fields above.
  'diet_strategy',
  // Profile injuries field (U4 a1f6c3) — read via InjuryVocab.fromProfile(
  // profile['injuries']) / merged['injuries'] in the generation entry points to
  // thread contraindications into the plan engine. NOT a schedule_*/exlog_*
  // field; the prefix heuristic mis-attributes it because train_provider +
  // hotel_workout_planner also handle those Hive maps.
  'injuries',
  // W2.1 (graded_progression, Batch 3b-ii) — `fitness_experience` +
  // `onboarding_completed_at` are canonical userBox['profile'] fields, read by
  // ProgressionResolver.resolve() via UserRepository.getProfile() for the beginner
  // auto-linear window. NOT exlog_* fields (no exlog writer emits them); the prefix
  // heuristic mis-attributes them because progression_resolver also reads exlog_*
  // rows for the weight scan.
  'fitness_experience', 'onboarding_completed_at',
  // ⑤ (physique_focus_bringup, Batch 4) — `physique_focus` is a canonical
  // userBox['profile'] field, read by TrainingHistoryAnalyzer.physiqueFocusMuscles()
  // for the body-focus +1-set bring-up. NOT an exlog_*/schedule_* field (no such
  // writer emits it); the prefix heuristic mis-attributes it because
  // training_history_analyzer also reads exlog_* rows (weakMuscles).
  'physique_focus',
  // `body_fat_source` (migration 239) is a canonical userBox['profile'] field,
  // read by the profile push in sync_service.dart, which also handles the
  // exlog_ / wlog_ maps; no workout writer emits it.
  'body_fat_source',
  // ⑥ slice C1 (equipment_exclusions activation) — a canonical userBox['profile']
  // field read by TrainingHistoryAnalyzer.resolveEquipmentExclusions() for the
  // item-level equipment exclusion filter. NOT an exlog_*/schedule_* field (no such
  // writer emits it); the prefix heuristic mis-attributes it because
  // training_history_analyzer also reads exlog_* rows (weakMuscles).
  'equipment_exclusions',
  // ⑦ OI-89 (equipment capability floor) — a canonical userBox['profile'] field
  // read by TrainingHistoryAnalyzer.resolveCapability() for the bodyweight
  // capability set. NOT an exlog_*/schedule_* field (no such writer emits it);
  // the prefix heuristic mis-attributes it because training_history_analyzer
  // also reads exlog_* rows (weakMuscles). Exactly the equipment_exclusions
  // shape directly above.
  'equipment_owned',
  // ⑦ OI-89 — a canonical userBox['profile'] field read by
  // TrainingHistoryAnalyzer.resolveCapabilityFromProfile(), which the
  // hand-pick lists and InjurySwapPlanner call because they have no
  // generateV4 caller to pass tier down from. NOT an
  // exlog_*/schedule_* field; same heuristic mis-attribution as the two above.
  'equipment_access',
  // plan-row / bundle-shape fields — read by the week-row restore
  // (`_restoreScheduleWeeks`, OI-530; `user_progress.plan_json` until Landing C)
  // and PlanIntegrityReconciler (`scheduleWeeksBundle`), NOT from a
  // `schedule_*` entry. The prefix heuristic mis-attributes them because both
  // files also read `schedule_*` keys (diagnose a7d3f1).
  'plan_start_date', 'plan_end_date', 'plan_json', 'schedules',
  // AI-coach ToolIntent payload field — `intent.payload['goal']` in
  // tool_dispatcher._executeRegeneratePlanBlock's FitnessGoals.isKnown guard.
  // NOT a schedule_*/exlog/nlog/wlog Hive field (no emit set carries `goal` —
  // the goal lives on the profile / plan_json). The prefix heuristic
  // mis-attributes it because the same file also reads `schedule_*` keys
  // (B-pass b7c8040 / diagnose a4f7e1).
  'goal',
  // Unit 2D (OI-453, diagnose a7d2f4) — `session_minutes` is a field of the user-scoped
  // `last_phase_profile` map (written and read by generateAndSchedule / repeatMinutesRose in
  // workout_schedule_read_service.dart), NOT of a `schedule_*` entry. The prefix heuristic
  // mis-attributes it because the same file reads `schedule_*` keys. Like every entry here the
  // allowance is NAME-global (B-pass seat A, finding 3): on 2026-11-15 the name is a map key in lib/ only
  // in that file; a `schedule_*` / exlog / nlog / wlog field ever named `session_minutes` must take
  // this entry out.
  'session_minutes',
  // Exercise-library / template-exercise canonical prescription DEFAULTS —
  // read on the `ex` exercise sub-object in _syncWorkoutTemplates (F17,
  // audit-fixwave) as a fallback when the builder's saved map omits sets/reps,
  // so the cloud `template_exercises` row carries prescribed_* instead of NULL.
  // NOT fields of the schedule_*/exlog_* Hive maps (those emit `sets`/`reps`,
  // never `default_*`); the prefix heuristic mis-attributes them because
  // sync_workout.dart also walks those prefixes for the schedule/log sync.
  'default_sets', 'default_reps', 'default_duration_seconds', 'default_duration_secs', 'default_rest_secs',
  // custom-picker-fix (B-pass F2, 2026-09-17) — `default_duration_seconds`
  // is the Hive-CANONICAL duration key on the exercise-definition map
  // (emitted by CreateCustomExerciseSheet._save AND
  // WorkoutRepository.createCustomExercise), read by
  // parseTimedDurationSecs (train_provider.dart) as a fallback after the
  // cloud-named `default_duration_secs`. NOT an exlog_*/schedule_* field
  // (exlog duration lives on wlog_* top-level / per-set keys); the prefix
  // heuristic mis-attributes it because train_provider.dart also reads
  // exlog_* rows. Sibling of `default_sets`/`default_reps` directly above.
  // Unit 3 (coach-memory-snapshot) — snapshot OUTPUT key names in
  // ai_snapshot_builder.proactiveTrimKeys + the enrich re-add branches. These
  // are health-domain SERIES keys of the snapshot MAP (populated by _getSleep7d
  // / _getStepHistory / _getWater7d), NOT fields of the exlog_/nlog_/wlog_ Hive
  // maps. The prefix heuristic mis-attributes them because the same file also
  // reads those log prefixes for PRs / meals / logs.
  'sleep_7d', 'step_history_7d', 'water_7d',
  // Unit 1 (coach-completion-tap-card) — `swapped_from` is a field of the
  // PER-EXERCISE sub-map inside `schedule_<date>['exercises']` (it IS in the
  // `schedule` emit set, line ~103). loggedPlannedExerciseCount (1b; was
  // ai_snapshot_builder._plannedExerciseHasLog) reads `ex['swapped_from']` on that
  // exercise sub-object, NOT on an exlog_/nlog_/wlog_ row. The prefix heuristic
  // mis-attributes it to exlog/nlog/wlog because ai_snapshot_builder also walks
  // those prefixes for the PR / meals / logs snapshot. (Sibling `exercise_name`
  // is already grandfathered in the baseline for the same reader.)
  'swapped_from',
  // Unit 1 (coach-completion-tap-card) — `resolved_at` is a field of the
  // LOCAL-ONLY `completion_prompt_<date>` coachBox action row (kind-tagged;
  // written by CompletionPromptStore.write (1b; was in tool_dispatcher), read
  // back by CompletionPromptStore.resolve + ChatHistoryNotifier.build). Not a
  // `schedule_*` field. The prefix heuristic mis-attributes it because
  // tool_dispatcher.dart also reads `schedule_<date>` keys in
  // _maybeCompleteScheduledDay. Sibling completion_prompt fields (kind /
  // planned_count / logged_count) already suppressed via emit set / this list.
  'resolved_at',
  // Unit 3b (cross-device-progress-lock, e6b9c4) — `streak_progress_version`
  // is a canonical userBox['progress'] field (the whole-row optimistic-lock
  // counter shared by `update_streak_progress` / `update_user_progress_snapshot`),
  // read/written by `SyncService._stampProgressVersion` (sync_service.dart:2158)
  // off `box.get('progress')`. NOT an exlog_*/wlog_* field (neither emit set
  // carries it); the prefix heuristic mis-attributes it because sync_service.dart
  // also walks those prefixes elsewhere for restore/sync — same mechanism as
  // `current_streak_days`/`current_phase` above.
  'streak_progress_version',
  // OI-166 Unit 2 (d7f3b2) — `week_plans` is a field of the LOCAL `current_plan`
  // Hive blob (workoutBox['current_plan']['week_plans']), read/written by both
  // WorkoutScheduleReadService.generateAndScheduleFromDate's blob splice and
  // tool_dispatcher.dart's two commit-site splices (_executeRegeneratePlanBlock
  // / _executeSwitchGoal). NOT a `schedule_*` row field (no `schedule_*` emit
  // set carries it — schedule_* rows are per-day, current_plan is the whole-
  // phase summary blob); the prefix heuristic mis-attributes it in
  // tool_dispatcher.dart because the same file also reads `schedule_<date>`
  // keys in the write loop immediately above each splice.
  'week_plans',
  // e2b8a4 (2026-09-19) — `wake_up_time` / `preferred_workout_time` are
  // canonical userBox['profile'] fields (written by edit_profile_screen.dart's
  // save at :1857-1858, read back at :257/:270), read off
  // `UserRepository.instance.getProfile()` by
  // ai_snapshot_builder._getInductionAndMusterKeys() so the coach snapshot
  // reflects the freshest profile value instead of a stale muster-only
  // coachBox mirror (see that method's own header comment). NOT exlog_*/
  // nlog_*/wlog_* fields (no such writer emits either); the prefix heuristic
  // mis-attributes them because ai_snapshot_builder.dart also reads those
  // log prefixes elsewhere for the PR/meals/logs snapshot.
  'wake_up_time', 'preferred_workout_time',
  // OI-230/231 (a8f3e2, 2026-09-22) — `code` / `binding_constraint` were
  // fields of the LOCAL `next` map built by
  // ai_snapshot_builder._getNextRankFromLadder() from `kRankLadder` /
  // `kRankGates` (compile-time constants, never Hive) and read back by
  // `_getEtaNextPromotion()`. OI-538 Landing 4b-ii-a removed both methods
  // (the rank keys come from `RankService.nextRankView`, a typed object), so
  // nothing reads these two keys off a map today; the entries stay so a
  // reintroduced local rank map is not mis-attributed to a Hive writer. NOT exlog_*/nlog_*/wlog_* fields (no such
  // writer emits either); the prefix heuristic mis-attributes them because
  // ai_snapshot_builder.dart also reads those log prefixes elsewhere for the
  // PR/meals/logs snapshot.
  'code', 'binding_constraint',
  // OI-538 Landing 4b-ii-a B-pass (seat B F3) — `current_plan_summary` /
  // `weekly_sessions` are keys of the SNAPSHOT map that
  // AiSnapshotBuilder.capKeptSessionExercises reads back after building it
  // (Landing 3a's kept-set size rule), never fields of a Hive log row. NOT
  // exlog_*/nlog_*/wlog_* fields; the prefix heuristic mis-attributes them
  // because ai_snapshot_builder.dart also reads those log prefixes elsewhere.
  'current_plan_summary', 'weekly_sessions',
  // Day-swapper + sync-load Task 20 (a9d3f6, 2026-09-28) — `sync_epoch` is a
  // cloud `user_progress.sync_epoch` COLUMN, read off the REST response row
  // in `SyncService._applySyncEpochFromRestoreRow` (the resync lever, spec
  // §5.10 rule 3) and stripped from the `cloud` map in
  // `sync/sync_profile.dart`'s `_restoreUserProgress` before the progress
  // merge. NOT an exlog_*/wlog_* Hive-map field (neither emit set carries
  // it); the prefix heuristic mis-attributes it because sync_service.dart
  // also walks those prefixes elsewhere for restore/sync — same mechanism as
  // `streak_progress_version` above.
  'sync_epoch',
  // OI-348 Landing 1a-ii (a6c4e2, 2026-11-23) — nutrition slot sync. These are
  // fields of the engine's OWN bookkeeping maps in nutritionBox, never of an
  // nlog_* row: the slot ledger shard (`nslot_ledger_<date>`: `rev`, `ts`, `e`,
  // `ua`, `o` = the note of sent signatures, OI-740), the pull cursor (`rows`,
  // `tombs`, `_k`) and the meta map
  // (`rebaselined`, `full`, `inflight_sigs`, `inflight_since`).
  // nutrition_slot_engine.dart and sync_service.dart also walk nlog_*/exlog_*/
  // wlog_* keys, so the prefix heuristic mis-attributes them. Their writer and
  // reader are the same engine and are pinned by test/sync/nutrition_slot_*.
  'rev', 'ts', 'e', 'ua', 'o', 'rows', 'tombs', '_k',
  'rebaselined', 'full', 'inflight_sigs', 'inflight_since',
  // Same batch: user_data_export.dart walks nlog_* keys (only meal rows are
  // exported), and these are keys of the EXPORT JSON it builds
  // (`data['nutrition_logs']`, ...), not fields of a Hive row.
  'health_logs', 'nutrition_logs', 'nutrition_logs_count', 'workout_logs',
};
