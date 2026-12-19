---
bug_id: a2d7e4
date: 2026-12-04
batch: coach-parity-l4e-ii-a2-ii-a
status: fixed
blast_radius: platform
symptom: >
  Found by audit (OI-538, the coach/app one-rule initiative), not reported by a user. Three device surfaces stated a
  weight change by rules of their own. The coach's weight alert (PatternDetector._weightTrendAlert, the high-severity
  coach notice) took getWeightHistory(days: 14) and printed newest minus oldest with toStringAsFixed (half-even on the
  binary value, so a raw 1.04 fired while saying "1.0kg", and "in 14 days" whatever the two days were). The nudge
  signal (TrainingHistoryAnalyzer.bodyweightTrendSignal) scanned weight_* keys itself, placed rows by device-local
  instant (DateTime.tryParse) and counted a future-dated row. The Progress Comparison screen printed its own text
  ("+0.0 kg" for zero, an ASCII hyphen). Nutrition History, the coach's getProgressSummary and the weekly report state
  the change by the one rule (4e2a6c).
concept: >
  A second derivation of what the app already decides (the initiative's class). The shared rule gains the pieces the
  device needs: roundChange, WeightChange.fromKey (the day a change is measured from), weightChangeLine and
  deviceWeighIns (the one weigh-in list, weightEntriesOf through weighIns). The alert, the signal's list and the
  comparison text read them.
sot_registry_entry: >
  weight_change_rule (readers added: the weight alert, the nudge signal, the comparison view); weight_entries (readers
  added: the device weigh-in list, the weight alert, the nudge signal); weight_logs (the weight-history reader row
  repointed to the snapshot builder, its one caller until 4e-ii-a2-ii-b; the analyzer's allow row removed);
  weekly_report_data (the analyzer's allow row removed); bodyweight_trend_nudge (notes).
writers:
  - { file: lib/core/services/health_write_service.dart, method: "logWeight — weight_<istDate>, one per IST day", line: 165 }
readers:
  - { file: lib/core/utils/weight_change.dart, method: "deviceWeighIns — the device weigh-in list", line: 36 }
  - { file: lib/features/ai_coach/services/pattern_detector.dart, method: "_weightTrendAlert — the rule over 28 IST days", line: 243 }
  - { file: lib/shared/repositories/plan_engine/training_history_analyzer.dart, method: "bodyweightTrendSignal — IST day windows", line: 429 }
  - { file: lib/features/profile/screens/progress_comparison_screen.dart, method: "weightDeltaView — the Weight line", line: 528 }
hive_key_prefix: weight_ (read only; no key or value change).
hive_key_formula: unchanged.
sync_methods: none changed.
restore_methods: none changed.
cloud_table: none read on the device paths (weight_logs untouched).
cloud_columns: none changed.
contract_test_path: test/contracts/bodyweight_trend_nudge_test.dart
related_bugs: [4e2a6c, c7d4e2, d4c7a1]
recurrence: >
  The initiative's class ("a coach or server value must use the app's own rule"; founder standing rule 2026-11-30), the
  device half of 4e2a6c, not a recurrence of a fixed bug. c7d4e2 put the snapshot's latest weight on weightEntriesOf;
  d4c7a1 is the clock-rot class the new tests avoid (the clock pinned to a PAST instant inside each new test only).
  Known-good fix (4e2a6c): one rule, one fixture both languages run, every reader through it.
ist_handling: >
  Every window is IST day keys from nowWall(): the alert's lookback (today-27) and period (today-13..today), the
  signal's [today-27, today] and [today-55, today-28]. The old signal compared device-local instants from
  DateTime.now(). No new date key.
cross_account_guard: >
  Reads only HiveService.instance.healthBox (the user-scoped wrapper), as before. No write.
provider_invalidations: none (no new writer).
telemetry_op_types: >
  None new. The signal keeps its catch (training_history_analyzer_bodyweight_trend); the alert's throw lands in
  _tryAdd as before.
forbidden_patterns_checked: >
  A threshold on the raw change while the text shows the rounded one (fires on roundChange); a signed zero in the text
  or the colour sign (through an int); a future-dated weigh-in counted (dropped); a weight_* key scan outside the one
  list (gone from the analyzer); DateTime.now() in a day window (nowWall); a non-finite weight reaching roundChange
  (deviceWeighIns drops it). No user id or score in the repo (public).
proposed_fix: >
  (0) weight_change.dart: roundChange, fromKey, weightChangeLine, deviceWeighIns; the TS fromKey; the fixture written by
  an in-tree generator (capture_weight_change_fixture.ts) that a Deno test compares to the committed file. (B) the alert
  on the rule over 28 IST days, firing on the rounded change, words "Weight <line>. ..."; it no longer calls
  getWeightHistory. (C) the signal on deviceWeighIns and IST day windows (its metric unchanged). (D) weightDeltaView for
  the comparison's Weight line. (F) registry and doc rows.
regression_test_planned: >
  test/contracts/bodyweight_trend_nudge_test.dart (17 new: 16 in the one-rule group, the alert's edges, the rounded threshold both goals, the
  dedup with a prior-window row, the signal's windows, a same-day pair, an unreadable and a future date, the
  two midnight-straddle cases, plus the getWeightHistory pin); test/profile/weight_delta_view_test.dart (4, with a
  scoped source pin);
  test/contracts/weight_change_rule_parity_test.dart (fromKey, roundChange, weightChangeLine, deviceWeighIns);
  supabase/functions/_shared/weight_change_test.ts (fromKey, generator equals fixture).
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "Alert, signal and comparison moved onto the shared rule; flutter analyze clean; targeted tests green; mutants below." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "Every read goes through weightEntriesOf over healthBox.toMap(); the tests seed date-only weight_<day> rows as the writer stores them." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "No server read on these paths." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "No data change." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "No migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: verified, evidence: "_shared/weight_change.ts gains fromKey only (additive, no server reader); no deploy, stated." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "No cron reads these paths." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "None touched." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "None touched." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "None touched." }
  - { tier: 11, name: external_services, status: verified, evidence: "Gemini reads the alert's coach notice (_getCoachNotices, non-low, take 5): new words, same meaning." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "The fixture (now with fromKey) is run by the Dart rule and the TS port; generator equals file." }
impact_analysis: >
  Platform tier (training_history_analyzer.dart). The coach notice says the change Nutrition History would say over the
  same days, with the day it is measured from. Release behaviour reaches phones with the next app build. No server
  change in effect. Rollback: revert the merge.
---

# The device states weight change by the one rule (OI-538 Landing 4e-ii-a2-ii-a)

## What was wrong
See the symptom. In one line: the weight alert, the nudge signal and the comparison screen each had a weight rule of
their own, while Nutrition History, the coach tool and the weekly report share one.

## The fix
- `lib/core/utils/weight_change.dart`: `roundChange` (the app's rounding, extracted from `weightChangeText`, output
  unchanged); `WeightChange.fromKey`; `weightChangeLine` ("<text> since <fromKey>"); `deviceWeighIns`.
- `_shared/weight_change.ts`: `fromKey` (additive; nothing on the server reads it, so no deploy).
- `_shared/testdata/capture_weight_change_fixture.ts`: writes the fixture (`buildFixture()`, `JSON.stringify(out, null,
  1)`); its cases are the scratchpad generator's, one for one, plus `fromKey` (a script compared old and new: equal
  apart from the 11 `fromKey` values and the `_comment`).
- `_weightTrendAlert`: weigh-ins on or after today-27 (`kWeightAlertLookbackDays = 28`), `weightChangeOver` over
  today-13..today, fires on `roundChange` (`lose_fat` > 1.0, `build_muscle` < -1.0); coachNotice "Weight <line>.
  Opposite of ... goal.", userMessage "Weight <line>. Review calories and activity." / "... You may need to eat more.".
  It returns early for any other goal (it could not fire for one before either).
- `bodyweightTrendSignal`: `deviceWeighIns`, IST days [today-27, today] and [today-55, today-28], a day
  after today dropped; `now` is handed in by the detector (B-pass A-F2).
- `weightDeltaView` (`progress_comparison_screen.dart`): `(weightChangeText(kg), roundChange(kg))`, null through.

## Stated
- The alert can now fire on a slower trend (an anchor up to 27 days back: about 0.26 kg a week against about 0.5), and
  the nudge's dedup on the alert's outcome then hides the nudge more often.
- The comparison text: an exact or rounded zero reads "0.0 kg" (was "+0.0 kg" / "-0.0 kg") with a neutral colour; a
  negative change uses U+2212 (was an ASCII hyphen); a .x5 case follows the app's rounding (0.15 -> "+0.2 kg").
  `weightDeltaKg` stays the snapshot-to-snapshot difference (a different quantity).
- The signal: for date-only rows (every production writer) the day ranges are the old ones on an IST device; a row
  with a time part is placed by its day, not its instant; a future-dated row no longer counts; `weightEntriesOf` reads
  any `weight_log` / `weight_kg` row (the old scan read only `weight_` keys); device-local became IST.
- Same day: a date-only and a timed row of one day sort date-only first in `weightEntriesOf` (the timed row wins
  whatever its write time); production writers are date-only.
- The comparison screen is a `weight_change_rule` reader, not a `weight_entries` reader (it formats a difference of
  two stored snapshots, which `stat_snapshot_service` already reads through `latestWeightKg`), so it is listed under
  the rule only.
- `getWeightHistory` keeps one caller, the snapshot's `weight_trend` branch (`ai_snapshot_builder.dart`
  `enrichContextForQuery`); it and the method go in 4e-ii-a2-ii-b.

## Mutations
19 mutants (`a2a_mut.py`: each applied by an exact single-occurrence replace and confirmed applied, the file restored
from a copy and compared byte for byte). Every one is red by an assertion (failures counted in the summary; no load or
compile failure):
- **Alert:** lookback 28 -> 29 (1 red); the lookback `>=` -> `>` (2); the raw change instead of the rounded one, for
  `lose_fat` (1) and for `build_muscle` (1); the old "in 14 days" words (6); the period start today-13 -> today-14
  (1; it SURVIVED the first run, which had no test of a weigh-in on today-14 that must be the anchor; the test "today-14
  is the anchor, not inside" was added and the mutant re-run red).
- **Nudge:** the dedup line removed (2: the prior-window DEDUP test and the old one).
- **Signal:** the future-day drop removed (1); the recent window 27 -> 28 (1); the prior window 55 -> 56 (1).
- **Rule (Dart):** `weightChangeLine` naming `anchorKey` (1); the no-anchor `fromKey` as the last inside (6);
  `deviceWeighIns` keeping a non-finite weight (1); `roundChange` truncating (5).
- **Comparison:** the old inline text restored (1, the scoped pin); the raw sign (1); `weightDeltaView`'s sign raw (2).
- **TS / fixture:** the no-anchor `fromKey` as the last inside (6 Deno tests); a hand edit of one `fromKey` in the
  committed fixture (2: its case and the generator-equals-fixture test).

## B-pass fold (3 seats, no P0/P1; review `docs/reviews/l4e2a2iia-device-weight-bpass.md`, ledger `docs/audit/coach-parity-l4e2a2iia-bpass.closure.yaml`)
- A-F2: `analyze()` reads the clock once (`weightNow`) and hands it to the alert and the nudge, and the nudge hands it to
  `bodyweightTrendSignal(now:)`, so a run that straddles IST midnight judges the pair at one instant. Two tests with a
  clock that moves past midnight after its first read.
- B-F3 / C-F5: `weighIns` itself drops a non-finite weight (as the TS port does), so Nutrition History's list and the
  device list agree; `deviceWeighIns` lost its own filter. Not reachable today: the weight sheet's input formatter
  takes digits only and the coach's weight comes through JSON, which cannot carry NaN.
- B-F2: `roundChange` returns 0.0 for any zero (dart2js `round()` can give -0 on the web; the VM cannot, so its
  mutant is equivalent on the VM, stated).
- B-F1: the comparison pin matches the two exact lines with comment lines stripped.
- C-F2 / C-F3: the test and mutant counts above are corrected; C-F4 the a2-i naming row; C-F6 a stale test comment;
  C-F7 the `weight_change_rule` row in `supabase/functions/CLAUDE.md`.
- A-F1 (the notice gives the start day, not the latest weigh-in's day) and A-F3 (four old tests seed device-local
  instants): answered in the ledger, no change.

Fold mutants (same runner, exact single replace, restored and compared): the alert reading its own clock (1 red), the
nudge reading its own clock (2), the signal not handed `now` (SURVIVED first; the test "the nudge signal reads the same
day" was added, then 1 red), `weighIns` keeping a non-finite weight (2), the comparison's old inline text (1), a
commented-out call plus an inline formatter (1); `roundChange` keeping -0: SURVIVED, equivalent on the VM (stated).
