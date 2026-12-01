---
reviewed_at: 2026-12-01T11:56:30+05:30
branch: coach-parity-l3b
review_type: b-pass
staged_against: 12f1c6e9
blast_radius: platform
reviewer: claude-sonnet-via-agent (three fresh context-blind seats on main...12f1c6e9, the CI-green head of PR #376; one delta seat on the fold commit)
lens_set: [writer_reader_drift, guard_without_its_mirror, asserted_fixture_value, test_passes_for_wrong_reason, ist_date_handling, registry_range, record]
findings_count: 21
verdict: accepted
verdict_note: no P0/P1; 17 findings from three seats and 4 from the delta seat on a52c8cbd, every one closed or verified clean; the delta seat's two surviving mutants are red after the test-only fold
---

# B-pass review - coach/app one rule, Landing 3b (the coach is told the numbers the app shows)

Scope: PR #376 at `12f1c6e9` (CI green). Plan `docs/plans/coach-parity-l3b.md`; record
`docs/plan-reviews/coach-parity-l3b.md`; closure `docs/audit/coach-parity-l3b.closure.yaml`; diagnose `c7d4e2`.

Seats (all fresh, context-blind Sonnet; each brief quoted the recorded decisions, listed the author's own 33 mutants
so the seat aimed elsewhere, and carried an exhaustive command list: file reads, read-only git, named test files, no
scripts, no network, no database). Seats A and B mutated in their own detached worktrees (`bpass-l3b-a`,
`bpass-l3b-b`); seat C mutated the three folded app readers in `bpass-l3b-c`.
- **Seat A (the snapshot builder).** PR dates, the trim keep set, the supplements PRO input, the meal label field.
- **Seat B (the shared rules under `lib/core/utils/`).** Edges of the slot, week, weight, fiber, steps and freezes
  rules, and the app copies still holding their own rule. Six of its mutants survived.
- **Seat C (the folded readers, citations and records).** The weight sheet, the stat snapshot, the docs.

The seats' full reports were not kept on disk (they came back before a context compaction); the findings below are
as recorded when they were folded, and every outcome is re-measured in this file.

No P0 or P1.

## Findings

| # | Sev | Lens | Finding | Outcome |
|---|---|---|---|---|
| A1 | P2 | asserted_fixture_value | a PR date with a single-digit month and day was never asserted (padding untested) | fixed: a PR on 2026-01-01; mutant F18 red |
| A2 | P2 | test_passes_for_wrong_reason | `targets_are_default` in the trim keep set had no test | fixed: an over-budget snapshot keeps the flag; mutant F19 EQUIVALENT (the trim stops once the biggest field is under 60 chars, a bool is never cut); the entry kept as a guard and pinned as presence (re-run red) |
| A3 | P2 | test_passes_for_wrong_reason | is the supplements rule's PRO input pinned (`pro: true`)? | verified clean: `diet_supplements_writer_to_reader_test.dart`, the not-PRO row, goes red |
| A4 | P2 | writer_reader_drift | `mealCardSlotOf` reads `meal_type_label` first; no writer stores it | fixed in code: the rule reads `meal_type` alone; mutant F01 red |
| A5 | P3 | record | a note on how the server merges a dropped key | verified clean: no change (the keep-set comment already says it) |
| B1 | P2 | guard_without_its_mirror | the slot rule's edges (case, `snacks`, `mid_morning`, empty, non-String) unpinned | fixed: `test/core/coach_parity_shared_rules_test.dart`; F01 red |
| B2 | P2 | ist_date_handling | `stripWeek` across Sunday 23:59 / Monday 00:00 IST and a month end unpinned | fixed: two cases; F16 and F17 red |
| B3 | P2 | asserted_fixture_value | a weight of 0 and a row with no date never seeded | fixed: both seeded; F08, F09 red |
| B4 | P2 | guard_without_its_mirror | a decimal fiber target, step count, freeze stock or weight dropped or thrown by `as int` / `as num?` casts | fixed in code: `is num` guards; F03, F06, F07, F10, F11 red |
| B5 | P2 | writer_reader_drift | the Profile biometric tile kept its own step loop, a legacy-key fallback and the device clock | fixed in code: `todayStepLogOf` on `nowWall()`; F04, F05 red |
| B6 | P2 | writer_reader_drift | the Diet chart kept two copies of the fiber default | fixed in code: `fiberTargetOf`; measured, nothing writes `fiber_grams`, so the copies agreed on every real profile: presence pin, F12 red |
| B7 | P2 | writer_reader_drift | the Nutrition provider grouped meals by its own rule (`Lunch`, `mid_morning` differ from the card and the coach) | fixed in code: the provider calls `mealCardSlotOf`; parity test; F02 red |
| C1 | P2 | test_passes_for_wrong_reason | the weight sheet's "LAST:" line and the stat snapshot's `weight_kg` had source pins only | fixed: `test/home/weight_last_readers_test.dart` renders the sheet and reads the snapshot seam; F13, F14, F15 red |
| C2 | P3 | record | ai_coach CLAUDE.md said "every day from `nowWall()`" | fixed: names the day-keyed numbers that do |
| C3 | P3 | registry_range | `docs/snapshot_contract.yaml` `writer_line` of `targets_are_default` (73) and `streak_freezes_max` (134) wrong | fixed, wider: all 55 `writer_line` values had drifted (no gate reads them); recomputed from the builder and the header says so |
| C4 | P3 | record | home CLAUDE.md `weight_logs` wording (which rows count, which snapshot writers read it) | fixed |
| C5 | P3 | record | the `weight_entries` concept's `behavioral_test_path` was a weaker test | fixed: `test/home/weight_last_readers_test.dart`; the stat snapshot added as a reader |

Also updated with the folds: nutrition CLAUDE.md (the slot rule, the provider and the Diet chart as readers),
`docs/sot_registry.yaml` (`today_steps` + the Profile reader, `meal_card_slot` + the provider reader,
`weight_entries`), the registry ranges remapped from the head.

## Mutants after the folds

19 mutants (F01-F19) plus seat A's supplements question, each applied once (marker count 1), run against the named
test files under Asia/Kolkata, the file restored. Table in the diagnose doc `c7d4e2`, section "B-pass folds". All red
except F19 (equivalent, explained above).

## Delta seat

A fresh Sonnet seat reviewed the fold commit a52c8cbd (`git diff 12f1c6e9..a52c8cbd -- lib test`) in a detached
worktree (`bpass-l3b-d`). Baseline 51/51 green in its tree. No P0 or P1. Its report is kept at
`scratchpad/l3b/bpass_d_report.md` for this session. Its mutants (marker count 1, sha256 restored each time): the
provider mapping `snack` to dinner (1 red), the strip's `isToday` inverted (4), `todayStepLogOf` 0 for no row (2), the
same-day tie-break reversed (2), `.toLowerCase()` removed from the slot rule (2); two survived (D1, D2).

| # | Sev | Lens | Finding | Outcome |
|---|---|---|---|---|
| D1 | P2 | test_passes_for_wrong_reason | today's step row with a non-number count reading as 0 instead of "no data" survived | fixed: a String count pins `todayStepLogOf` null and `todayStepsOf` 0; mutant D01 red |
| D2 | P2 | guard_without_its_mirror | the weight sheet's profile fallback (`current_weight_kg` only when there is no weigh-in) untested: a profile weight overriding the latest weigh-in survived | fixed: a weigh-in beside a profile weight wins; no weigh-in shows the profile weight with no date; mutant D02 red |
| D3 | P3 | writer_reader_drift | the streak walk (`workout_repository.dart` `_calculateStreak`) and `StreakFreezeClampMigrator` read the stock with `?? 0` while the shown rule defaults to 1 | verified clean: they are the stock's consumer and repairer, not display readers, and every stock writer counts "nothing stored" as 0 (diagnose b3d8f9). "Nothing stored" lasts only until the first weekly credit, which fires once the restore settles (`streak_freezes_last_refill` null is due); before that the walk spends nothing (decay waits for the settled restore, and settle-then-credit holds this week's misses for the credit while earlier ones are unfundable). The stock column is an integer, so the casts never meet a decimal |
| D4 | P3 | record | the Diet chart's fiber read rounds where it truncated (27.5 -> 28, was 27) | verified clean: nothing writes `fiber_grams` (every profile reads 30); noted in the diagnose doc |

The D1 / D2 fold is tests only, so no second delta seat.

## Tuning entry
- **2026-12-01** - blast-radius platform - 17 findings; 0 false_alarm; tuning: the seat on the shared rules found the
  app copies the landing had not moved (Profile steps, the Diet chart's fiber, the provider's meal groups), so a
  "one rule" landing should brief a seat to grep every reader of the concept's raw key, not only the call sites the
  diff touched; new: keep each seat's report on disk (the scratchpad) as it arrives, because a compaction lost the
  three reports and this file had to be written from the fold notes.
