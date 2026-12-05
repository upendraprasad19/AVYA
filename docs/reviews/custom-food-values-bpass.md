---
reviewed_at: 2026-12-04T03:52:45+05:30
staged_against: custom-food-values (PR 424, head 560722b71) vs main
blast_radius: platform
reviewer: two fresh-context Sonnet seats (A: client code, writer, projection, sheet, readers; B: Edge Function, tests, registry, docs, live SQL)
lens_set: [writer_reader_drift, guard_without_its_mirror, function_exception_swallow, unawaited_no_error_sink, secrets_in_tree, blast_radius_mismatch]
findings_count: 10
verdict: accepted
verdict_note: no P0; one P1-by-claim (a false ground-truth sentence about a live trigger, corrected and its fix scoped into step 4c); every defect folded in the same batch with its own mutant; findings_count is seat A's 5 plus seat B's 5
---

# Code Review (B-pass) - custom food values per serving and unknown values (programme step 6a, OI-558 item 2)

Two fresh Sonnet seats reviewed PR 424 at `560722b71`, told to find bugs, not validate. Each finding was checked by
me against the code or the live database before acting (CLAUDE.md 4.2: no deferrals).

## Seat A (client code) - 0 P0, 0 P1, 0 P2, 3 P3, 1 process, 1 unverified

- **A1 P3 guard_without_its_mirror - `customFoodValueKnown` was not "exactly `macro()`'s test".** It read numbers
  through `_numOrNull`, so a numeric String counted as known while `freePickItem.macro()` (`p is num`) reads 0 for it:
  the diet chart would offer the food and count 0 silently. FIXED: `customFoodValueKnown` tests `is num`; the test now
  asserts a String is NOT known and that the serving number still makes it known. Mutant (back to `_numOrNull`): red.
- **A2 P3 - `hiddenOwnFoodCount` ignored `excludeIds`.** A food already in the plan with an unknown macro was counted
  as hidden. FIXED: the function takes `excludeIds`, the screen passes `others.toSet()`. Mutants (parameter ignored; the
  screen drops it): both red.
- **A3 P3 - a restored row holding a null re-pushes an explicit null** (the restore records no `SyncSkipIndex`
  fingerprint). Checked: true, and the mechanism is the same one that already re-pushes a stale non-null value over
  another device's change; the window is small and a null is not a new class. Recorded as `verified_clean` with that
  reasoning in the closure ledger, not changed.
- **A4 process** - the plan's records were absent from the tree: written in this commit (plan-review record, closure
  ledger, this file). `open_issues.md` modified in the worktree: intended (OI-558 item 2 note, OI-588 scope).
- **A5 unverified UX** - a dirty field can become clean while the weight is typed digit by digit (the seed-text rule).
  No data is wrong at any moment (equal text, equal stored value); a later weight edit re-derives it. By design and
  pinned by the sheet test; `verified_clean`.

## Seat B (EF, tests, registry, docs) - 0 P0, 1 P1-by-claim, 4 P3

- **B1 P1-by-claim, P2 by effect - a live trigger approves foods with no guard.** The plan and the diagnose said "no
  live trigger uses `auto_approve_community_item()`, so the cron is the only approval path". FALSE. I re-ran
  `pg_trigger` joined to `pg_proc` live (project `dedsavbjuwgarrhphgnl`, 2026-12-04): `trg_auto_approve_community`
  (AFTER INSERT on `community_reviews`) is enabled and sets `user_custom_foods.approved = true` on the 10th approve
  vote, with no `submitted_to_db` or null check; the cron's `source.approved === true` skip then fires first, so the
  W4 guard covers only a row the trigger did not flip. The same finding was already on the board (OI at
  `open_issues.md` ~983). FIXED in this batch: the plan paragraph, the diagnose tier 6 and impact, the EF docstring
  and OI-588 are corrected and OI-588 now owns the trigger guard (a migration of a SECURITY DEFINER function:
  catastrophic tier, needs the founder's own go to apply; it ships with step 4c, the step that owns the approval
  state). The client rule and the cron guard are not claimed to cover that path.
- **B2 P3 - stale cites.** Seven diagnose front-matter `line:` values and four registry ranges (`search_mode_body`,
  wrong BEFORE this batch and carried forward by the mechanical shift) plus the text cites `1212` / `1292`. FIXED by
  hand against the files; parity gate passes.
- **B3 P3 - stale test name and a mutant that cannot differ.** The EDIT test claimed "6 -> 0 withdraws" and asserted
  only 0 -> 0: the 6 -> 0 assertion was added. The Search test header listed "snackbar captured from the sheet's
  own context" as a reddening mutant; production already uses the list context, inside the sheet, so it cannot differ:
  the header now says the rule is guarded by `use_build_context_synchronously`, not a mutant.
- **B4 P3 - `foods_skipped` is only in the HTTP response; the docstring said "mirrors `customFoodShareable`".**
  FIXED: a function-log line when `skipped > 0` (no change to the shared `logCronEnd`), and the comment now says the
  EF is stricter (per-100 g columns only), the safe direction.
- **B5 P3 unverified - the mutation counts rest on a scratchpad harness.** True and now stated in the diagnose as
  self-attested with the harness uncommitted; the three new mutants of this fold are in `mutate6a_c.py` (A1, A2, A3 red).

## Founder triage notes

None yet (the founder's own go is needed only for the `promote-community-item` deploy and, in step 4c, the trigger migration).

## Tuning entry

- **2026-12-04** - blast-radius platform - 10 findings counted (5 seat A, 5 seat B), 0 false_alarm; tuning: a NEGATIVE live claim ("no trigger uses X") must be checked by joining `pg_trigger` to `pg_proc` on the FUNCTION name, not by trigger or table name, and be re-run at B-pass time; the claim sat in a plan that passed three review rounds and was repeated in the diagnose. Also: a helper documented as "exactly X's test" needs a test with an input where the two tests could differ (a numeric String).
