---
bug_id: a7c3d1
date: 2026-12-07
batch: web-obs-home-preparing
tier: l_fix
status: fixed
blast_radius: account
symptom: >
  Founder web observation 1 of 2026-12-07 (OI-646): right after a web login as a PRO user whose phase had ended, Home showed REST DAY with
  "WK 1 PHASE 5" in its header while the Workout tab said it was generating; a moment later Home showed the workout by itself.
concept: >
  The phase advance (the plan window, the day rows and the phase counter, written in that order) and the Home readers of today's row and of the
  header's week and phase. While the advance generates, the three stored values disagree, and Home had no way to know an advance was running.
sot_registry_entry: phase_build_running_signal
writers:
  - { file: lib/shared/services/pro_phase_advance.dart, method: "_runAdvanceWith (raises the per-user phase-build count after its guards, lowers it in a finally after the commit)", line: 278 }
  - { file: lib/core/services/workout_schedule_read_service.dart, method: "generateAndSchedule (plan_start / plan_end first, then the rows, then the bounded plan push); unchanged", line: 254 }
  - { file: lib/shared/services/pro_phase_advance.dart, method: "commitPhaseAdvance (current_phase, written last); unchanged", line: 278 }
readers:
  - { file: lib/features/home/screens/home_screen.dart, method_or_widget: "_buildTodayRow (the today slot; drew a null row as a rest day once the new window was written)", line: 831 }
  - { file: lib/features/home/screens/home_screen.dart, method_or_widget: "the header eyebrow (WK n from weekIdentityProvider, PHASE p from getProgress)", line: 384 }
  - { file: lib/features/home/providers/home_provider.dart, method_or_widget: "TodayWorkoutNotifier.build (read today's row once; watched only the auth token)", line: 557 }
  - { file: lib/features/home/providers/home_provider.dart, method_or_widget: "CalendarWeekNotifier.build, AiInsightNotifier.build", line: 82 }
  - { file: lib/features/train/providers/train_provider.dart, method_or_widget: "CurrentPlanNotifier.build (re-reads when a build ends)", line: 955 }
  - { file: lib/features/train/providers/phase_build_running_provider.dart, method_or_widget: "phaseBuildRunningProvider (new: the bridge, current user only)", line: 20 }
hive_key_prefix: "none added; the readers read schedule_<date>, plan_start_date, plan_end_date and user_progress.current_phase as before"
hive_key_formula: "n/a: the signal is in memory only (a per-user count and a tick), never stored"
sync_methods: [none changed]
restore_methods: [none changed]
cloud_table: "none read or written by this change"
cloud_columns: "user_progress.current_phase and the last stored plan window were READ once, live, to confirm the sequence (one row, no write)"
contract_test_path: test/contracts/phase_build_running_signal_test.dart
related_bugs: [a4e2d9, d9b3e7]
recurrence: >
  A recurrence on a second reader. d9b3e7 (2026-10-16) built the post-restore advance, and its code review (finding 1) found that a reader drawing
  from the plan window while the advance holds it mid-write does the wrong thing; the fix then was for Train's plan repair only (it waits on
  phaseAdvanceInFlight). Home was not given the knowledge. a4e2d9 gave Home the one-tap card for a PRO user whose phase is expired, which covers
  the time BEFORE the window is written and nothing after it. Known-good fix of the class applied: the reader asks whether an advance is running
  before it believes the window. Bug-class entry 2.197 added to the debugging skill.
ist_handling:
  - { file: lib/features/home/services/home_today_slot.dart, line: 1, fn: "no date is computed; the readers keep their own date reads" }
cross_account_guard: >
  The signal is keyed by the user the advance runs for (the ensure's expectedUid, else the Hive owner read ONCE before the generation) and the
  provider answers only for the current owner behind the auth token ('<anon>' is false). A build still running for the account that signed out is
  never "preparing" for the next account; the finally lowers the key it raised whatever the owner is by then (test: the declined-commit case).
provider_invalidations: >
  phaseBuildRunningProvider invalidates itself from the tick. todayWorkoutProvider, calendarWeekProvider and aiInsightProvider watch it (both
  edges). currentPlanProvider listens for true -> false only and invalidates itself (weekIdentityProvider, Train's list and Profile follow it).
telemetry_op_types: "None added."
forbidden_patterns_checked: >
  No setState for shared state (a provider); no raw Hive read from a widget; the signal is never raised or ticked during a widget build (every
  caller reaches the raise from a service callback or after an await); no new kill switch (disable_pro_phase_ensure turns the provider false for
  every reader); Home starts no build; no stored value, key, sync or server change; copy checked against the Wardroom voice (no paid tier named).
proposed_fix: >
  Plan docs/plans/web-obs-home-preparing-phase.md (v4; rounds 1 to 3 not converged, round 4 converged with nine binding amendments, section 9).
  CAUSE, MEASURED. The advance writes the plan window first, then the day rows, awaits the plan push (bounded at 20 s) and commits current_phase
  LAST. From the window write on, isPhaseExpired() is false, so Home's expired-phase card no longer applies and a null (or stale null) today row is
  drawn as a rest day; the header prints the NEW window's week beside the OLD phase number. A live read of user_progress on 2026-12-07 found the
  account at current_phase 6 whose last stored window was 2026-11-09 to 2026-12-06: phase 5 ended on Sunday, phase 6 was built on Monday morning,
  and "WK 1 PHASE 5" is exactly that stretch. The behavioural test reproduces it: held at the plan push, the window is the new one, its rows exist
  and current_phase is still the old number.
  FIX. (1) A per-user count of advances that are generating, raised in _runAdvanceWith after its two guards and lowered in a finally (one body for
  the splash pass, the card tap and the post-restore ensure), with a tick. (2) phaseBuildRunningProvider bridges it for the current user.
  (3) Home: the pure homeTodaySlot puts "a build is running" before every other rule; HomePhaseSlotCard draws the PRO card with a new preparing
  state (one PhaseGeneratingCard call for both PRO states, so the card's State survives the build starting or ending); the header prints NEXT PHASE
  while building; today's row, the calendar week and the insight re-read on both edges. (4) currentPlanProvider re-reads when a build ends.
  NOT CHANGED, AND FILED (OI-647): the Train tab during a build; a build that throws after the window write (new with this fix: Train's repair then
  starts at the end of the failed build instead of at the next unrelated rebuild); a declined commit; Home during an unsettled restore; the unlocked
  plan repair. With the real services two advance bodies cannot both pass the guards (measured: a second ensure started in the same turn answers
  deferredRestoreIncomplete, because the first body's window write is already in the box); the count is kept as the guard for that case and is
  tested on a schedule that keeps answering "expired".
regression_test_planned: >
  test/contracts/phase_build_running_signal_test.dart (the real advance on real Hive and the real generator, held at the plan push: the founder's
  state reproduced; not PRO / not expired never raise; a throw, a not-generated return and a declined commit all lower it; two overlapping bodies;
  another account reads false); test/home/home_today_provider_phase_build_test.dart (7 cases through a ProviderContainer);
  test/contracts/home_today_slot_test.dart (the two truth tables and the call-site pins, presence only);
  test/home/home_phase_slot_card_test.dart; test/features/train/phase_generating_card_preparing_test.dart;
  test/contracts/pro_phase_expiry_surface_test.dart and test/home/header_layout_test.dart (pins repointed, not loosened).
  MUTATION PROOF (rule 21, self-attested): 24 mutants, each applied once by exact-text replacement that asserts one match, run against its test
  file(s), the file restored; all red, none a compile error (every run reported passing tests beside the red ones). Red tests per mutant: the
  signal never raised 5; raised before the guards 5; no finally (not lowered on a throw) 5; a bool instead of a count 1; keyed by one constant 5; the
  finally re-reading the owner 1; lowered only after a successful commit 2; homeTodaySlot ignoring building 1; building only when expired 1;
  todayWorkoutProvider not watching 1; the calendar provider not watching 1; the insight not watching 1; the plan provider's listener removed 1;
  that listener firing on the true edge too 1; the provider ignoring the kill switch 1; the provider's tick listener not removed 1; the provider
  not keyed by the current user 5; the header helper ignoring building 1; the card tappable while preparing 1; the preparing copy missing 1; the
  slot card building a different widget for preparing 1; the slot card giving a free user the PRO card 1; the today-slot call site passing
  building false 1; the header call site passing building false 1. NOT claimed (equivalent mutants): the listener condition weakened to
  "next == false" (the provider never emits false to false), and a map key left at count 0 (covered instead by the debugNoPhaseBuildLeft
  assertions).
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "the signal, the provider, Home's slot, header and three providers, the plan provider's listener; whole-project flutter analyze: no warning, no error." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "no key added; phase_build_running_signal_test.dart reads the real window, rows and current_phase mid-build." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "client only." }
  - { tier: 4, name: postgres_data, status: verified, evidence: "one live read of user_progress (current_phase 6, last window 2026-11-09..2026-12-06) confirmed the sequence; no write." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "no migration." }
  - { tier: 6, name: edge_function_deploy, status: not_applicable, evidence: "no Edge Function touched." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "none." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "none." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "none." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "none." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "none." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "the coach snapshot's progress.week_label calls homeWeekSegment directly and is unchanged; the header's NEXT PHASE is display only (noted in OI-647)." }
impact_analysis: >
  A PRO user whose phase has ended, on opening the app or logging in: Home's today card reads "Preparing your next phase, Officer." and the header
  NEXT PHASE until the build ends (a few seconds; up to about 20 s on a slow network, because the signal is held to the commit), then the new day,
  with no tap. If the build fails before the window is written, the one-tap card is back. Free users and PRO users with no build running see no
  change (homeTodaySlot is the old rule row for row when no build runs). The Train tab is unchanged. disable_pro_phase_ensure returns every reader
  to the old behaviour. Reaches the web app with the next web deploy and phones with the next APK. Rollback: revert the commit; nothing stored.
---

# Home showed a rest day and "WK 1 PHASE 5" while the next phase was being built (OI-646)

## Writer / reader map

Writer: the phase advance, `_runAdvanceWith` (`lib/shared/services/pro_phase_advance.dart`), one body behind the splash pass, the one-tap card and
the post-restore ensure. It writes the plan window, then the rows, awaits the plan push, then commits `current_phase`.

Readers on Home: `_buildTodayRow` (today's slot), the header eyebrow, `todayWorkoutProvider`, `calendarWeekProvider`, `aiInsightProvider`. None of
them knew an advance was running.

## Cause

Between the window write and the commit the three stored values disagree. `isPhaseExpired()` is already false, so the expired-phase card does not
apply; today's row is not written yet, or the provider still holds the null it read earlier; the header prints the new week beside the old phase.

## Fix

A per-user phase-build signal, read by Home: the today slot and the header say the next phase is being prepared, and the providers re-read when
the build starts and ends. Train is not changed.

## What stays open

OI-647 lists, with traces: Train during a build, a build that throws after the window write, a declined commit, Home during an unsettled restore,
the unlocked plan repair.
