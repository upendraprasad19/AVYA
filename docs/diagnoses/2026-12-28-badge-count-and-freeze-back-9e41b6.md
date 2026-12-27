---
bug_id: 9e41b6
date: 2026-12-28
batch: badge-count-and-freeze-back
tier: l_fix
status: fixed
blast_radius: platform
symptom: >
  Two things a user reads that do not agree with the rest of the app. The 10 and 50 workout badges can stay locked while Profile and the morning push already state that count (OI-696). And a freeze that comes back after a missed workout was moved to today comes back without a word: "Your Streak Freeze is back." never shows (OI-681).
concept: Two user-visible facts whose reader looks at another source than the rest of the app.
sot_registry_entry: streak_freeze_notice
writers:
  - { file: lib/features/train/services/workout_completion_bookkeeping.dart, method: "afterCompletion (total_workouts_done)", line: 154 }
  - { file: lib/core/services/streak_progress_service.dart, method: "adoptServerRow (streak_freeze_just_back_count)", line: 645 }
readers:
  - { file: lib/core/services/badge_service.dart, method_or_widget: "_checkAll", line: 147 }
  - { file: lib/core/services/streak_progress_service.dart, method_or_widget: "takeFreezeNotice", line: 260 }
  - { file: lib/core/copy/streak_freeze_copy.dart, method_or_widget: "streakFreezeNoticeFromProgress", line: 51 }
  - { file: lib/features/home/screens/home_screen.dart, method_or_widget: "_checkStreakFreezeUsed", line: 271 }
hive_key_prefix: "userBox progress (total_workouts_done, streak_freeze_just_back_count), configBox unlockedBadges, workoutBox wlog_ (read)"
hive_key_formula: "one new local-only field in the progress map"
sync_methods: []
restore_methods: []
cloud_table: null
cloud_columns: []
contract_test_path: test/contracts/streak_settle_behavioral_test.dart
related_bugs: [a5e3c7, 7e4b1d]
recurrence: >
  The notice: next to a5e3c7 (its words and its one clearer are used); 7e4b1d moved the refund to the server and left the sheet's sentence without a source. The badge: a second count of the same thing, found while closing OI-607; not in the index before.
ist_handling: "unchanged: the completed days are the IST dates of the rows."
cross_account_guard: "unchanged: the open boxes; the settle answer is adopted only for its owner."
provider_invalidations: "unchanged: Home listens to freezeCacheTick."
telemetry_op_types: none.
forbidden_patterns_checked: >
  No second total: the badge reads the stored lifetime number the rank rule reads. No second clearer of the notice. The new field is not in any payload of the progress row (sync_profile.dart names its keys).
proposed_fix: >
  The badge takes the larger of the lifetime total and the completed days on this phone. The server's answer, when it gives back more than the notice still held, counts what came back; Home shows it once, where it shows a spent freeze, also after a restart, and not when no freeze is left.
regression_test_planned: >
  test/contracts/badge_every_tile_can_be_earned_behavioral_test.dart (two tests), test/contracts/streak_settle_behavioral_test.dart (C-B, C-B2, C-B3), test/contracts/streak_freeze_notice_copy_test.dart; 18 breaks in a copy, each red.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "five files of lib/." }
  - { tier: 2, name: hive_local_state, status: fixed_in_this_batch, evidence: "real boxes in both tests; the field is cleared with the other three." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "none." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "none." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "none." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: verified, evidence: "morning-alert/message.ts reads total_workouts_done of the snapshot, unchanged." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "none." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "none." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "none." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "none." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "none." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "refunded_now of settle_streak_freezes (209_streak_settle_refund_replay.sql:416) is read as before; the app now also says it." }
impact_analysis: >
  Somebody whose phone holds fewer days than the account gets the badge that the push already spoke of. A freeze that comes back is told once on Home, some seconds after the swap. Nobody loses a badge.
---

# The badge's count, and the freeze that came back

See the front matter and `docs/plans/badge-count-and-freeze-back.md`.
