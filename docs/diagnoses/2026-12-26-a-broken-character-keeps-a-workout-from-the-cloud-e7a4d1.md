---
bug_id: e7a4d1
date: 2026-12-26
batch: names-safe-to-send (OI-751)
status: fixed
tier: full
blast_radius: platform
symptom: |
  A name or a note that holds U+0000 or half a surrogate pair (a broken emoji) is refused by Postgres in every push, for ever. A workout log, a logged exercise with its sets, a whole template, a planned week, an own exercise or the whole profile row then never reaches the cloud, and the user is not told. On the server the same character in a chat message, or an emoji across the 500 cut of a food text, makes the user's request fail. Shown on a throwaway PostgREST and Postgres 17; not seen live (0 of 10,021 error reports in 30 days).
concept: text_the_database_takes
sot_registry_entry: text_the_database_takes
writers:
  - { file: lib/core/services/workout_write_service.dart, method_or_widget: "logExercise (exercise name, notes)", line: 173 }
  - { file: lib/core/services/workout_write_service.dart, method_or_widget: "markCompleted (workout name)", line: 673 }
  - { file: lib/core/services/workout_write_service.dart, method_or_widget: "upsertScheduled", line: 945 }
  - { file: lib/core/services/workout_write_service.dart, method_or_widget: "regenerateWeek", line: 1491 }
  - { file: lib/core/services/workout_write_service.dart, method_or_widget: "editLog", line: 1559 }
  - { file: lib/core/services/workout_write_service.dart, method_or_widget: "upsertTemplate", line: 1799 }
  - { file: lib/core/services/workout_write_service.dart, method_or_widget: "upsertCustomExercise", line: 1927 }
  - { file: lib/features/train/repositories/workout_repository.dart, method_or_widget: "createCustomExercise", line: 1351 }
  - { file: lib/features/train/repositories/workout_repository.dart, method_or_widget: "createTemplate", line: 1699 }
  - { file: lib/core/services/nutrition_write_service.dart, method_or_widget: "saveMealAsTemplate", line: 917 }
  - { file: lib/core/services/nutrition_write_service.dart, method_or_widget: "saveMealPreset", line: 986 }
  - { file: lib/core/services/nutrition_write_service.dart, method_or_widget: "upsertCustomFood", line: 1237 }
  - { file: lib/features/profile/services/profile_write_service.dart, method_or_widget: "_stamped (every put of a new profile text)", line: 211 }
  - { file: lib/features/ai_coach/providers/ai_coach_provider.dart, method_or_widget: "send", line: 1077 }
  - { file: supabase/functions/ai-proxy/index.ts, method_or_widget: "serve (the request body)", line: 373 }
  - { file: supabase/functions/ai-media-proxy/index.ts, method_or_widget: "handleRequest (the request body)", line: 612 }
readers:
  - { file: lib/core/services/sync/sync_workout.dart, method_or_widget: "syncWorkoutData (workout_logs push)", line: 194 }
  - { file: lib/core/services/sync/sync_workout.dart, method_or_widget: "the push of a logged exercise and its sets", line: 691 }
  - { file: lib/core/services/sync/sync_workout.dart, method_or_widget: "the push of a template and its exercises", line: 1984 }
  - { file: lib/core/services/sync/sync_workout.dart, method_or_widget: "the push of a planned day", line: 2495 }
  - { file: lib/core/services/sync/sync_community.dart, method_or_widget: "_projectCustomExercise", line: 216 }
  - { file: lib/shared/repositories/user_repository.dart, method_or_widget: "syncOnboardingToSupabase through sanitizeForCloud", line: 1532 }
  - { file: lib/core/services/sync/sync_coach.dart, method_or_widget: "the look-ups and the send of a turn the phone kept", line: 473 }
hive_key_prefix: "exlog_, tmpl_, scheduled_, schedule_week_, custom_exercise_, custom_food_, saved_meal_, meal_, profile, inbox rows (unchanged)"
hive_key_formula: "as before, made of the cleaned name: the same key for every name that has nothing to clean"
sync_methods: [syncWorkoutData, syncTemplates, _projectCustomExercise, syncOnboardingToSupabase]
restore_methods: [unchanged]
cloud_table: workout_log_exercises
cloud_columns: [exercise_name, exercise_id]
contract_test_path: test/contracts/names_safe_to_send_behavioral_test.dart
ist_handling: ["none"]
provider_invalidations: ["none"]
telemetry_op_types:
  success: []
  failure: [upsert_custom_exercise, onboarding_sync]
cross_account_guard: "n/a: no new read or write; the text is cleaned before each door's own guards"
forbidden_patterns_checked:
  - { pattern: "a key or an id that moves for a name that can be sent today", absent: true }
  - { pattern: "a cloud name that differs from the name on the phone", absent: true }
  - { pattern: "a taken-name check that asks the uncleaned text", absent: true }
proposed_fix: |
  Every door through which a text comes in stores text the database takes (pgSafeText, pgSafeRow of lib/core/utils/pg_text.dart, the rule of OI-741), before a key, an id, a lock or a check sees it. The two questions "is this a name" and "is it taken" are asked of the clean text inside their own rules, so the screens that ask have it too, and the key rules (exerciseNameKey, exlogKey, libraryLoggingTypeOf, customFoodNameKey) clean what they are given: whoever asks with the typed text finds the stored row. A cut of a text that is stored never ends inside an emoji (cutText). The server's port is supabase/functions/_shared/pg_text.ts, with one fixture for both sides; the two coach functions clean the whole request as they read it.
regression_test_planned: |
  test/contracts/names_safe_to_send_behavioral_test.dart (20), test/core/pg_text_test.dart (6), supabase/functions/_shared/pg_text_test.ts (3), cases in coach_chat_refresh_during_send_test.dart, coach_client_key_push_test.dart, coach_client_key_restore_test.dart, compact_context_sanitized_length_test.dart and custom_name_fixture.json. 58 breaks, each one taking a cleaning or a cut away, or trimming first, all make a test fail.
impact_analysis: |
  A clean text comes back as the same object, so a row with nothing to take out keeps its types and its key; pinned by tests. A row that already holds such a character on a phone is not changed: none is known (it would have reported itself at every sync, and 30 days of reports hold none). A saved meal named with spaces only takes the food's name now, where it took the spaces. The app part is live with the merge; the server part with the next deploy of ai-proxy and ai-media-proxy, each with its own go.
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "the doors above; the tests named above pass." }
  - { tier: 2, name: "Hive (local state)", status: fixed_in_this_batch, evidence: "each test reads the stored row back: clean text, the key of the clean name, one row for both forms." }
  - { tier: 3, name: "Postgres schema", status: verified, evidence: "throwaway PostgREST 12.2 and Postgres 17: half a pair is refused with PGRST102, U+0000 with 22P05, in text and in jsonb." }
  - { tier: 4, name: "Postgres data", status: not_applicable, evidence: "the database cannot hold such a text." }
  - { tier: 5, name: "Migrations applied", status: not_applicable, evidence: "none." }
  - { tier: 6, name: "Edge Function code vs deploy", status: deferred, evidence: "ai-proxy and ai-media-proxy are not deployed by this branch: each deploy needs the founder's go." }
  - { tier: 7, name: "Cron jobs", status: not_applicable, evidence: "none." }
  - { tier: 8, name: "RLS policies", status: not_applicable, evidence: "none." }
  - { tier: 9, name: "Storage buckets", status: not_applicable, evidence: "none." }
  - { tier: 10, name: "Secrets / API keys", status: not_applicable, evidence: "none." }
  - { tier: 11, name: "External services", status: not_applicable, evidence: "none." }
  - { tier: 12, name: "Client -> server contract", status: fixed_in_this_batch, evidence: "the pushes send the stored text as it is; the coach functions clean the request as they read it, with the phone's rule (fixture read by both sides; the two lines themselves are pinned by source)." }
recurrence: "The class 'one text the database refuses keeps a whole row or call from being stored', third time: error reports (OI-559), meals and own foods (c741e3), now every other name. This time at the doors, not at one push after the other."
related_bugs: [c741e3]
---

# e7a4d1: a broken character in a name keeps a workout out of the cloud

## What happened
A text can hold a character that no database text can: an invisible zero, or half an emoji that some program cut in two. The phone kept it and sent it as it was. The database refused the row, the phone sent it again at the next sync, and so on. For meals and own foods this was closed the day before (c741e3); every other name still had it.

## Why at the doors
Cleaning only what is sent would make the cloud's name differ from the phone's. The key of a logged exercise is made of its name, so the row would come back under another key and stand there twice. Cleaned at the door, the phone, the key and the cloud have one name.

## What was found on the way
- "Is this name taken?" compared the uncleaned text, so a second "Sled Push" with an invisible character would have passed the screens.
- Some readers asked with the name as it was typed ("how is this exercise counted?", the coach's log card), and did not find the row stored under the clean one. Now the key rules clean what they are given.
- The coach looks its question up in the cloud by the first 500 characters, but the server stores the message whole, so a longer one is never found by its text. Older than this and not part of it: OI-755.
- The issue also named the notes of a weigh-in, a night and a measurement: nothing in the app writes one.
