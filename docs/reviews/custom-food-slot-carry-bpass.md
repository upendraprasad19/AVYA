---
reviewed_at: 2026-12-05T10:54:00+05:30
staged_against: custom-food-slot-carry (PR 434, head 5d5b241f0; CI green on that head) vs main
blast_radius: platform
reviewer: two fresh-context Sonnet seats (A: mechanism, every writer and reader of the marker, the guards and their mirrors, ping-pong on every path, the upgrade; B: the tests, the docker script, the truth of every doc claim, the process)
lens_set: [writer_reader_drift, guard_without_its_mirror, blast_radius_mismatch, unawaited_no_error_sink, secrets_in_tree, source_grep_test_blindness, test_passes_for_wrong_reason]
findings_count: 11
verdict: accepted
verdict_note: no P0, no P1; three P2 (one false claim, the same missing records twice) and eight P3; every code, test or doc defect folded in the fold commit with its own test or check, the rest are stated limits recorded in the diagnose doc; findings_count is seat A's 3 plus seat B's 8 (the records finding counted once per seat)
---

# Code Review (B-pass) - the slot sync carries a logged entry's unknown marker (programme step 6d-ii, OI-587)

Two seats on the committed head `5d5b241f0` (the merge of `main` into the branch; the code is in `0eb2334d6`), after CI was green on it. Neither seat edited the repo.

## Seat A (mechanism)

No code defect. Verified clean by reading and by running the two sync test files: sender and receiver sign the same text on every path (pull, take-cloud, conflict, re-baseline, snapshot restore, a legacy row, an item skipped as non-Map, equal item names, a zero-item entry, junk `u` / `ui`); an unmarked row's payload and signature are unchanged; the upgrade (a marked 6d-i row pushed once) cannot loop or overwrite a newer foreign edit (rule 4 compares `logged_at`, and the row's own is unchanged); nothing outside slot sync changes behaviour; the RPC stores `entries` verbatim.

- **P2-1 (false claim, docs only):** the diagnose, two nested rows and OI-587 say "ledgered" while the closure ledger, the plan-review record and this file were not in the PR. **Folded:** all three are in the fold commit.
- **P3-1:** a re-baseline interrupted before the upgrade leaves an old-algorithm `inflight_sigs` value, so a marked row is classed `keptAsIs` (a stale classification; nothing lost, the normal sync pushes it). **Folded:** a sentence in the diagnose `impact_analysis` (3).
- **P3-2:** the tier comments in `docs/blast_radius.yaml` and `blast_radius_sync_engine_platform_test.dart` still said the rules file is platform only for `nutritionMergedSlotRow`. **Folded:** comment text updated, tier unchanged.

## Seat B (tests, docs, process)

No P0 or P1. Verified clean: the counts (23 tests then, 7 pure tests, 26 mutants), the signature literal `c34d210e-...` recomputed independently, the registry cites by anchor (+12 shift), migration 181 cites, the convergence test's second `Random` stream leaves the main stream unchanged, the docker script (8 PASS, no container left, a mutant copy of 181 fails 3), every new test pins a distinct mutant, no Gate-DEU phrase in the added Markdown, `dart analyze` 0 warnings and 0 errors on all changed `.dart` files.

- **P2-1 (false claim):** the diagnose said a device check was added to the programme's end list; it was not. **Folded:** the "Steps 6d-i and 6d-ii" bullet in `docs/plans/2026-12-01-signout-foodlog-followups.md`.
- **P2-2:** the three records were missing (same as seat A P2-1). **Folded.**
- **P3-1:** P5's `else` branch was dead: the harness clock is virtual and deterministic, so p always won and the "winner whole" claim was exercised in one direction only. **Folded:** P5 split into P5a (the marker edit wins) and P5b (`advanceClock` makes the quantity edit win: the whole row, marker gone, on both devices).
- **P3-2:** four front-matter cites off by a few lines. **Folded** (61, 92, 83, 41).
- **P3-3:** "184 tests" named no file set. **Folded:** the 13 files are named.
- **P3-4:** the docker script checked only `ui` in the state read while its label said both keys, an items label that said "no marker column" while counting rows, a fixed container name. **Folded:** both keys are required, the label says what is checked, the name carries the shell pid.
- **P3-5:** the plan put P10 in the contract file. **Folded:** it lives in the new sync test file.
- **P3-6:** `use_null_aware_elements` infos in new test code. **Not changed, recorded `verified_clean`:** the repo-wide `if (x != null) key: x` style (35 existing hits in `lib/core/services` alone); pre-push runs `--no-fatal-infos`.

## Founder triage notes
None yet.

## Tuning entry
- **2026-12-05** - blast-radius platform - 11 findings; 0 false_alarm; tuning: none to the skill; a test written for a position or ordering mutant must put the discriminating element where the mutant and the correct code DIFFER (the author's own mutation run found a shuffled two-entry test that marked only the entry that sorts first, so a slot-global index equalled the per-entry one), and a test that reads "who wins" off a virtual clock must DECIDE the winner (`advanceClock`), not read it back, or one branch of its `if` is dead.
