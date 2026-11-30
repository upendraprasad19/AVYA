---
bug_id: b3d5f8
date: 2026-11-30
batch: coach-parity-l2a
status: fixed
blast_radius: account
symptom: >
  OI-536 (probed 2026-11-29 with a temporary test on the real dispatcher). A
  coach action that applied only part of what its preview offered looked
  fully applied: the confirm sheet closed without a word and the tile became
  a pill reading "Applied: <preview>". The pill itself disappeared 2 minutes
  later. Separately, the three coach previews said "replaces <name>" (or
  "was: <name>") for a day whose workout had already been moved to another
  day by an earlier reschedule.
concept: >
  The dispatcher wrote what went wrong under a result key, partial_errors,
  that nothing in lib/ read. The six list-applying coach tools are all
  destructive, so their result never reaches the inline card; the only
  surfaces are the sheet's snackbar (shown for a failure and two injury cases
  only) and the pill (which reads no result). A day the user completed
  between preview and APPLY was skipped with no record at all.
sot_registry_entry: >
  coach_tool_outcome (new in this batch): writer = the dispatcher's `not_applied`
  key (ToolDispatcher._gap / _settle); readers = tool_outcome.dart and,
  through it, the confirm sheet, PendingToolIntentsNotifier.confirm, the
  applied pill and the visible-intent filter.
writers:
  - { file: lib/features/ai_coach/services/tool_dispatcher.dart, method: "_gap — records one offered change that was not made: developer text in partial_errors, {date, reason, to?} in not_applied", line: 2029 }
  - { file: lib/features/ai_coach/services/tool_dispatcher.dart, method: "_settle — attaches not_applied to a success that changed something", line: 2092 }
  - { file: lib/features/ai_coach/providers/pending_tool_intents_provider.dart, method: "confirm — stores outcomeLabel / outcomeNote with status executed in one state write", line: 88 }
readers:
  - { file: lib/features/ai_coach/services/tool_outcome.dart, method: "toolOutcomeOf / toolOutcomeNote / partialLine / partialPillLabel — the one reader of not_applied and the one place its words live", line: 106 }
  - { file: lib/features/ai_coach/widgets/tool_confirm_sheet.dart, method: "_confirm + announcesResult — one snackbar, with the days left out on a second line", line: 66 }
  - { file: lib/features/ai_coach/widgets/tool_confirm_card.dart, method: "executedMessageFor — '<base> in part · N of M changes had a problem'", line: 489 }
  - { file: lib/features/ai_coach/widgets/intent_terminal_pill.dart, method: "IntentTerminalPill — 'Applied in part: <days>' in the warning colour, two lines (new; replaces the private _buildIntentTerminalPill in destructive_intent.dart)", line: 20 }
  - { file: lib/features/ai_coach/screens/ai_coach/screen.dart, method: "AiCoachScreen.filterVisibleIntents — an executed pill with an outcome note stays kPartialPillVisibleFor (30 min) where a plain one goes after 2", line: 120 }
  - { file: lib/features/ai_coach/services/regenerate_plan_planner.dart, method: "plan — replacing (was :316 at acb0a297)", line: 319 }
  - { file: lib/features/ai_coach/services/hotel_workout_planner.dart, method: "plan — replacing (was :154 at acb0a297)", line: 157 }
  - { file: lib/features/ai_coach/services/schedule_template_planner.dart, method: "plan — willReplace and currentWorkoutName (was :183 at acb0a297)", line: 190 }
hive_key_prefix: schedule_
hive_key_formula: "No stored key is added. The outcome lives in the tool result (not_applied) and in provider state (ToolIntent.outcomeLabel / outcomeNote); the pill's lifetime reads the existing coachBox marker intent_<id>_dispatched_at."
sync_methods: none — nothing new is stored or synced.
restore_methods: none.
cloud_table: none.
cloud_columns: none.
contract_test_path: test/ai_coach/tool_outcome_test.dart
related_bugs: [7c2e91, 5aa251, 8f3d22, d6b9c7, e8f4a3]
recurrence: >
  Writer/reader drift in its plainest form: a writer with no reader
  (partial_errors, produced at six places, read by nothing in lib/). Same
  family as 7c2e91 (this batch), 5aa251 and 8f3d22, where the result existed
  and the screen did not look at it. The preview half recurs e8f4a3 / d6b9c7:
  those fixes taught the dispatcher and the injury planner what a moved /
  dropped row is, and left the three plan previews treating it as a live day.
  Known-good shape applied: ONE pure reader module (tool_outcome.dart) that
  every surface calls, registered as a concept with a behavioral test, so a
  second reader cannot grow its own wording.
ist_handling: >
  not_applied dates are IST day strings written by the dispatcher from the
  schedule's own date strings. dayLabel() builds "Tue 1 Dec" from the three
  numbers alone (DateTime.utc for the weekday), so the text is the same on
  every device and reads no clock.
cross_account_guard: >
  Unchanged. The outcome is held in pendingToolIntentsProvider, whose build()
  watches authUserIdTokenProvider and returns an empty list on an account
  change (c4055a), so one account's pill never shows to another.
provider_invalidations: none added or removed.
telemetry_op_types: tool_dispatch_<type>_partial (new; logged by _settle for a success with gaps).
forbidden_patterns_checked: >
  Dark theme and Wardroom palette only: the amber pill uses AppColors.warn,
  the existing ok / textDim for the other states; AppTypography.bodySm as
  before. No new copy outside tool_outcome.dart and template_assign_copy.dart.
  No PRO gate involved. No setState for shared state (the note is provider
  state).
proposed_fix: >
  (1) Every offered change not made is recorded with a reason code
  (not_applied), including a day completed since the preview. (2)
  tool_outcome.dart turns it into a count and words. (3) The sheet announces a
  result with gaps once, with the days left out; a plain success still says
  nothing. (4) confirm stores the label and the note on the intent in the same
  state write as executed. (5) The pill becomes a public widget and reads
  "Applied in part: <days>" in amber on up to two lines, or "Changed, not
  finished" when nothing in the list was done but something else changed; it
  stays 30 minutes. (6) A failure speaks in the same words ("Could not move
  any workouts. Tue 1 Dec to Wed 2 Dec (already completed)"). (7) The three
  previews treat a moved / dropped row as a new day: no "replaces", no old
  name. The day is still written (recorded decision, d6b9c7).
regression_test_planned: >
  test/ai_coach/tool_outcome_test.dart (pure: counting, words, the six tools
  with and without gaps, a full success byte-identical to before),
  test/ai_coach/pending_intent_outcome_note_test.dart (real notifier and
  dispatcher), test/ai_coach/intent_outcome_surfaces_test.dart (widget: the
  sheet and the pill), test/ai_coach/dispatched_card_filter_test.dart
  (extended: 3, 29 and 31 minutes; a kept pill beside a new intent),
  test/contracts/coach_preview_terminal_row_test.dart (the three real
  planners). MUTATIONS: see the body.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "tool_outcome.dart (new), intent_terminal_pill.dart (new), tool_confirm_sheet.dart, tool_confirm_card.dart, pending_tool_intents_provider.dart, tool_intent.dart, screen.dart, destructive_intent.dart, three planners; analyze: 0 errors, 0 warnings." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "No key added. dispatched_card_filter_test reads the existing intent_<id>_dispatched_at marker for the 2 / 30 minute cut." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "No schema change." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "No server data involved." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "No migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: not_applicable, evidence: "No Edge Function file changed. All six tools are destructive on the server (supabase/functions/_shared/tools/{workout,plan}/*.ts, read 2026-11-30), which is why the sheet and the pill are the surfaces." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "None touched." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "None touched." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "None touched." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "None touched." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "None touched." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "The execution result is not sent to the coach today (unchanged). OI-536 stays open for that half; Landing 3 owns it." }
impact_analysis: >
  What a user sees changes only when an action left something out: a 6-second
  message naming the days and an amber pill for 30 minutes. A full success is
  unchanged (no message, a green pill for 2 minutes). The pill sits where
  every intent tile sits, after the last message, so a later card renders
  beside it; it has no dismiss control and is bounded by time. The outcome is
  provider state: it is gone on app restart, as every executed pill is. The
  coach still does not know what was left out, so finishing the job means
  asking it again (Landing 3 closes that).
---

# A partly applied coach action looked fully applied

Plan and both review rounds: `docs/plans/2026-11-30-coach-parity-l2a-truthful-results.md`. Companion doc for the
write results themselves: `2026-11-30-coach-apply-write-result-ignored-7c2e91.md`.

## What review round 1 corrected

The first plan put the new text on the inline card. Round 1 showed that all six tools are `destructive`
(`chat_area.dart:146-148` sends them to a tile, never to `ToolConfirmCard`), so the card line is reached only through
the sheet's snackbar, and that the pill was a private method on the screen state, one line with an ellipsis, hidden
2 minutes after the action. The fix moved to the two real surfaces, the pill became a public widget with a widget
test, and its lifetime for a partial result became a decision (30 minutes) instead of an accident.

## Counting

A change the preview offered is in exactly one of two lists: the tool's done list or `not_applied`. A reschedule move
that wrote the new day and could not clear the old one is in `not_applied` (as `source_not_cleared`, with both days)
and not in `moves`, so "N of M" never counts a change twice. When nothing in the list was done and the action is a
success only because something else changed, the line does not read as applied: `Old plan days cleared, no new days
saved`, `Goal switched, plan not rebuilt`, `Week not fully reshuffled`; the pill label is `Changed, not finished`.

## Mutations (rule 21)

Same run as the companion doc (2026-11-30, 50 mutants, each applied once with a marker count of 1, none a compile
error, every one red). The ones for this doc:

| # | Mutation | Red |
|---|---|---|
| m29 / m30 | the notifier never stores the note / the label | 1 / 1 (`pending_intent_outcome_note`) |
| m31 | the note's three-entry cap removed | 1 (`tool_outcome`) |
| m32 | a move's text loses its destination day | 4 (`tool_outcome` + `coach_apply_write_result_behavioral`) |
| m33 | zero applied reads as "in part" | 4 (same two files) |
| m34 | `offered` counts only the done list | 15 (`tool_outcome`) |
| m35 | the zero-applied pill label lost | 2 (same two files) |
| m36 | `executedMessageFor` ignores gaps | 9 (`tool_outcome` + `intent_outcome_surfaces`) |
| m37 / m38 | the sheet does not announce gaps / drops the note line | 2 / 2 (`intent_outcome_surfaces`) |
| m39 / m40 / m41 | the pill: one line / ok colour / note not shown | 1 / 1 / 2 (`intent_outcome_surfaces`) |
| m42 / m43 | the filter cuts a partial pill at 2 minutes / never drops it | 3 / 1 (`dispatched_card_filter`) |
| m44 / m45 / m46 | hotel / regenerate / template preview: a terminal row reads as replaced | 1 / 1 / 1 (`coach_preview_terminal_row`) |
| m47 | template preview: a terminal row keeps its old name | 1 (`coach_preview_terminal_row`) |

m42 and m43 are the two directions of the lifetime rule. The one-state-write claim (no frame with a green `Applied`
before the note) is pinned by a provider listener in `pending_intent_outcome_note_test.dart`, not by a mutant: a
second-write version was not built to mutate, so that claim rests on the listener assertion alone.

## B-pass fold (2026-11-30, review `docs/reviews/coach-parity-l2a-bpass.md`)

Three things on this half: the 30-minute rule's key (`outcomeNote`, not the label) is now pinned by a test;
`PendingToolIntentsNotifier.prune()` keeps a partly applied intent, so that sweep cannot end the amber pill
before the screen's filter does; the template preview test asserts that a moved or dropped day is not badged
as skipped (it is still written, decision `d6b9c7`). The fold's mutants are listed in diagnose `7c2e91`
(n27, n28, n29 are this half's).

The delta seat on the folds pointed out that the sweep then kept a noted intent for ever. It is bounded now:
kept until `kToolIntentTtl + kPartialPillVisibleFor` after the intent was created (an intent can be applied
until the first, and its pill shows for the second after that), which is the last moment the filter can still
show it. Both constants live in `models/tool_intent.dart`; `intent_terminal_pill.dart` re-exports the pill's
(mutants n36, n37).
