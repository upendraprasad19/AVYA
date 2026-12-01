---
reviewed_at: 2026-12-01T11:56:30+05:30
branch: coach-parity-l3b
review_type: b-pass
staged_against: 12f1c6e9
blast_radius: platform
reviewer: claude-sonnet-via-agent (three fresh context-blind seats on main...12f1c6e9, the CI-green head of PR #376; one delta seat on the fold commit)
lens_set: [writer_reader_drift, guard_without_its_mirror, asserted_fixture_value, test_passes_for_wrong_reason, ist_date_handling, registry_range, record]
findings_count: 17
verdict: pending
verdict_note: set after the delta seat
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

Pending: a fresh Sonnet seat on the fold commit.

## Tuning entry
- **2026-12-01** - blast-radius platform - 17 findings; 0 false_alarm; tuning: the seat on the shared rules found the
  app copies the landing had not moved (Profile steps, the Diet chart's fiber, the provider's meal groups), so a
  "one rule" landing should brief a seat to grep every reader of the concept's raw key, not only the call sites the
  diff touched; new: keep each seat's report on disk (the scratchpad) as it arrives, because a compaction lost the
  three reports and this file had to be written from the fold notes.
