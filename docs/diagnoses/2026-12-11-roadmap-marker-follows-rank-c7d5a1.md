---
bug_id: c7d5a1
date: 2026-12-11
batch: roadmap-you-are-here
status: fixed
tier: m_fix
blast_radius: feature
related_bugs: [d214ed]
recurrence: "Same marker, same screen as d214ed (OI-447), which recorded the clock mismatch as a decision for review (the marker uses PROGRAM weeks while the ladder labels are weeks of SERVICE). The founder, shown the result on a real account, chose the other rule. Not a recurrence of a defect that was fixed wrongly: the first rule was the founder's choice at the time; this reverses it."
symptom: |
  Founder, 2026-12-11, web app, PRO account "Upendra": the Roadmap read WK 9/12, Deployment 02 (right: cloud user_progress phase 6, week 9) and put `YOU ARE HERE · PROGRAM WEEK 21` BELOW the Petty Officer row, while the account's rank is Leading Seaman (cloud user_profile.current_rank_code = LS since 2026-09-30; streak 4 days; Petty Officer needs a 30-day streak, 12 weeks since signup and 2 deployments).
concept: roadmap_rank_marker
sot_registry_entry: rank_monotonic_current_code (reader row added: PhaseRoadmapScreen.build)
writers:
  - { file: lib/core/services/rank_service.dart, method_or_widget: "evaluateAndPromote writes profile.current_rank_code (Hive + cloud); unchanged", line: 75 }
readers:
  - { file: lib/features/train/screens/phase_roadmap_screen.dart, method_or_widget: "PhaseRoadmapScreen.build: getCurrentRank().entry.code and getNextRank() (guarded) -> RoadmapBody", line: 165 }
  - { file: lib/features/train/screens/phase_roadmap_screen.dart, method_or_widget: "roadmapMarkerAfterRow / RoadmapBody placement of _YouAreHere", line: 42 }
hive_key_prefix: none
hive_key_formula: "not applicable: display only, no new key"
sync_methods: []
restore_methods: []
cloud_table: none
cloud_columns: [current_rank_code]
contract_test_path: test/features/train/phase_roadmap_shell_test.dart
ist_handling: []
provider_invalidations: []
telemetry_op_types:
  success: []
  failure: [phase_roadmap_next_tag]
cross_account_guard: "Not applicable: pure display of values the app already reads for the Profile rank chip (getCurrentRank)."
forbidden_patterns_checked:
  - { pattern: "roadmapLadderMarkerIndex / roadmapAbsoluteWeek / PROGRAM WEEK / HOLDING AFTER / getCurrentWeekNumber in phase_roadmap_screen.dart", absent: true }
proposed_fix: |
  The marker follows the rank held. `roadmapMarkerAfterRow(code)` names the row the marker goes after (null = before SD1 for Seaman 2nd Class, which has no row; an unknown, empty or wrongly cased code reads as SD2, like getCurrentRank). The row after the held rank carries `NEXT · N DAYS TO GO` (the rank detail sheet's own wording, the chip's own number `nextRankEta` through RankInfo.daysUntilEligible) or `NEXT RANK`. The screen passes `getCurrentRank().entry.code`, never the raw profile string, and reads getNextRank (which has NO try/catch and walks Hive and the streak) through `roadmapSafeNextTag`, which reports a throw to ErrorTelemetry and drops the tag, so a failing read never turns the Roadmap red. The week-based helpers (`roadmapAbsoluteWeek`, `roadmapLadderMarkerIndex`, the PROGRAM WEEK / HOLDING caption) and the `weekInPhase` read are deleted; the header WK n/12 and the highlighted phase block still show the training week.
  B-pass (2026-12-11) folded: the guard takes the `RankInfo?` so no next rank is no tag (never NEXT RANK at the top); a profile-provider watch was tried and removed (see plan section 6); tests now cover all 11 ranks (one marker each, tag on the next row) and a getNextRank that throws (non-numeric deployments_complete) with the marker still shown.
  Stated consequences (plan section 6): a marker above the highlighted phase block is expected for ranks earned earlier in the deployment; a first-deployment user now sees a marker; the next-row number ignores gates other than weeks and streak (as the chip and the sheet do); a failed getCurrentRank read shows SD2 (as the chip does).
regression_test_planned: |
  test/features/train/phase_roadmap_deployment_test.dart (RoadmapBody: the founder case LS/phase 6 puts the marker below LS and above PO with the tag on PO; SD2, PO, CPO, Capt, unknown code, hold arm; pure helpers over all 11 codes); test/features/train/phase_roadmap_shell_test.dart (Hive profile rank -> PhaseRoadmapScreen, the writer-to-reader leg); test/contracts/roadmap_marker_follows_rank_pin_test.dart (PRESENCE-ONLY: the week-based machinery is gone, build passes `rank.entry.code` and the guarded tag).
mutation_proof: |
  Rule 21, coordinator mutations run on the real screen file after the fix was committed, each applied (the replace matched once), no compile error, each restored (diff empty): M1 the LS marker removed from its slot (2 tests red); M2 the PO slot read as CPO (2 red); M3 lowercase codes accepted instead of reading as SD2 (4 red); M4 the tag put on the held row instead of the next (3 red); M5 the days arm of roadmapNextTag swapped (2 red); M6 the guard rethrowing (1 red); M7 the screen handing RoadmapBody a fixed rank (the shell test, 2 red); M8 the guard bypassed in build (the presence-only pin, 1 red). After the B-pass: M9 a null next-rank read mapped to NEXT RANK (1 red); M8b the guard bypassed in build, now also caught by the shell test with a throwing getNextRank (1 red); M10 MCPO dropped from the slot set (1 red). The shell test is the behavioural leg (Hive profile -> screen); the pin is presence-only.
impact_analysis: |
  Display only, one screen. Other tests citing the screen (hold_week_identity_behavioral weekIdentityProvider pin, phase_relative_week_label getProgramWeek pin, purchase_surfaces_mode_none, purchase_literal_inventory, rank_widget_migration, phase_roman_single_source) were read and still hold; the SoT registry entries for the screen were re-derived.
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "phase_roadmap_screen.dart; flutter analyze clean; the screen, contract and rank tests green." }
  - { tier: 2, name: "Hive (local state)", status: verified, evidence: "Reads userBox profile.current_rank_code and progress.current_phase through RankService and UserRepository; nothing written." }
  - { tier: 3, name: "Postgres schema", status: not_applicable, evidence: "Not involved." }
  - { tier: 4, name: "Postgres data", status: verified, evidence: "Read-only query 2026-12-11 for the reporting account: user_profile.current_rank_code = LS since 2026-09-30, user_progress phase 6 week 9, current_streak_days 4; kRankGates PO needs streak 30." }
  - { tier: 5, name: "Migrations applied", status: not_applicable, evidence: "No migration." }
  - { tier: 6, name: "Edge Function code vs deploy", status: not_applicable, evidence: "No Edge Function changed." }
  - { tier: 7, name: "Cron jobs", status: not_applicable, evidence: "Not involved." }
  - { tier: 8, name: "RLS policies", status: not_applicable, evidence: "Not involved." }
  - { tier: 9, name: "Storage buckets", status: not_applicable, evidence: "Not involved." }
  - { tier: 10, name: "Secrets / API keys", status: not_applicable, evidence: "Not involved." }
  - { tier: 11, name: "External services", status: not_applicable, evidence: "Not involved." }
  - { tier: 12, name: "Client to server contract", status: not_applicable, evidence: "Display only; no request." }
---

# Roadmap "YOU ARE HERE" past a rank the user has not earned (c7d5a1)

Writer: `RankService.evaluateAndPromote` writes the rank held. Reader before the fix: none on this screen for the marker, which was computed from `current_phase` and the week (`(phase-1)*4 + weekInPhase` = 21) against rows labelled in weeks of service. A rank is earned by its gates (kRankGates), not by the calendar, so a user with a 4-day streak at program week 21 was drawn past Petty Officer. Reader after the fix: `PhaseRoadmapScreen.build` reads the rank through the same function as the Profile chip.

Not device-checked: the founder's web check of the Roadmap on the reporting account (expect `YOU ARE HERE · LEADING SEAMAN` between Leading Seaman and the Strength block, `NEXT · N DAYS TO GO` on Petty Officer).
