---
reviewed_at: 2026-12-05T16:17:05+05:30
staged_against: ml-food-share (PR 437, head 155f15a2c; CI green on that head) vs main
blast_radius: platform
reviewer: two fresh-context Sonnet seats (1: app logic, the rule, both writer calls, the sheet, the review screen and the Dart tests; 2: the SQL draft and its rehearsal, the Edge Function source, the docs, board and registry)
lens_set: [writer_reader_drift, guard_without_its_mirror, blast_radius_mismatch, unawaited_no_error_sink, function_exception_swallow, secrets_in_tree, source_grep_test_blindness, test_passes_for_wrong_reason]
findings_count: 8
verdict: accepted
verdict_note: no P0, no P1, no P2; eight findings (four per seat), every code, test and record finding folded in the fold commit, the two engaged-switch residuals ledgered verified_clean (V5, V6) in docs/audit/2026-12-05_custom_food_ml_share.closure.yaml.
---

# Code Review (B-pass) - share an ml custom food (programme step 6e part 1, OI-590)

Two seats on the committed head `155f15a2c`, after CI was green on it. Neither seat edited the repo.

## Seat 1 (app logic)

No P0, P1 or P2. Verified clean: the rule has no ml term and refuses only an ml row whose unit would not reach the cloud; the edit call judges the merged row; the review label reads the unit only when the key is present; the sheet Switch and notice follow the rule.

- **P3-1 (guard_without_its_mirror, real):** the plan said only the EDIT call passes `unitSent`, but the sheet's Switch is enabled for ml now, so an engaged-switch CREATE of an ml choice IS reachable and was shared as grams (the stored row has no unit key). **Folded:** the create call judges `{...fields, 'weight_unit': normalizeCustomFoodUnit(servingUnit)}` with `unitSent: unitOn`; the old "equivalent by construction" test was flipped to expect not shared and a g-create cell added; mutants Y13 (drop `unitSent`) and Y14 (judge the keyless fields) red.
- **P3-2:** an engaged-switch edit of a stored, shared ml food silently withdraws it. **Ledgered `verified_clean` (V5):** debug-only rollback switch, safe direction.
- **P3-3:** the unit flag is read in two places (writer, push projection), so a flip between save and push can differ. **Ledgered `verified_clean` (V6):** debug-only, the push sends the stored unit.
- **P3-4:** the wiring pin was presence-only and did not tie the computed subtitle to the rendered `Text` or the item map to the fetched row. **Folded:** two more assertions (the `subtitle` variable is what `Text` draws; the community list spreads `...f` before `'kind': 'food'`); mutants Y15 and Y16 red (Y16 survived until the regex was anchored on the community list: the file holds a second `...f` spread).

## Seat 2 (SQL draft, Edge Function source, docs)

No P0 or P1. Verified clean: the draft equals the 4c draft outside the removed ml term; the Edge Function select adds only `weight_unit` and leaves auth, the caller exclusion, the limit and the user_id-free projection alone; the registry and naming rows describe the code.

- **Minor-1:** a stale OI-588 progress line still said the approval guard had a "unit not ml" term. **Folded.**
- **Minor-2:** the 4c diagnose (`a2d7c5`) still described the removed ml term. **Folded** (a note naming step 6e).
- **Minor-3:** foods approved before OI-620 is fixed (ml or g) are locked but never copied, and `promoteFoods` reads `approved = true` as already promoted, so the OI-620 fix must also handle them. **Folded** into OI-590 and OI-620 text.
- **Minor-4:** the rehearsal failed once in four runs ("relation does not exist": `pg_isready` answered before the image's init restart). **Folded:** the wait loop now sleeps past the restart and requires a real query; the rehearsal passes (39 checks).

## Founder-owned (not defects of this step)

The deploy of `get-community-review-items` (before any APK from this branch); Part 2 (the live column and backfill, the promotion copy, the coach read, the `promote-community-item` and `ai-proxy` deploys); the live apply of the 4c guard migration; the device checks; OI-620, OI-621.

## Founder triage notes

None yet.

## Tuning entry
- **2026-12-05** - blast-radius platform - 8 findings; 0 false_alarm; tuning: none to the skill; one trap recorded: a plan's "equivalent by construction, so one call site needs no guard" claim was argued from the writer's rows alone and became false once a sibling surface (the sheet's Switch) made the case reachable: for every call site a plan exempts, ask which UI change makes the exemption reachable, and a source-grep regex for a spread or call must be anchored on the surrounding context (a second identical spread in the same file kept the wiring mutant green).
