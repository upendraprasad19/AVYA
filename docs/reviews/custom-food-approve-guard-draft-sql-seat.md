---
reviewed_at: 2026-12-05T20:38:32+05:30
staged_against: custom-food-approve-guard (branch off main 0608d4f62), the DRAFT test/sql/custom_food_approve_guard_security_definer_draft.sql, not yet a migration
blast_radius: catastrophic
reviewer: one fresh-context Sonnet seat, read-only, live SELECTs on dedsavbjuwgarrhphgnl (the SQL-only B-pass seat of plan docs/plans/custom-food-lock.md section 2.6)
lens_set: [writer_reader_drift, guard_without_its_mirror, blast_radius_mismatch, test_passes_for_wrong_reason]
findings_count: 7
verdict: accepted
verdict_note: no P0, no P1; seven findings (four P2, three P3), none a false alarm; this file reviews the DRAFT before the founder's go to apply, and is not the review of the migration commit (that one is named for the hash of its own staged diff)
---

# Code Review (B-pass, SQL seat) - the community-approval guard draft (programme step 4c, OI-588)

One seat on the draft, after the author re-ran the local rehearsal (every case green). The seat did not run the harness, wrote nothing, and issued SELECT statements only. Its report was treated as data: every claim that changed the work was checked first.

## Finding 1 - P2 - test_passes_for_wrong_reason
- **file:line:** test/sql/custom_food_approve_guard_local.sh (the fixtures, before the fold)
- **claim:** every fixture food had positive values, so a guard written `fat_per_100g > 0` instead of `IS NOT NULL` passed all cases, and a real food with a known 0 (water, oil, a zero-carb food) would never be approved.
- **verification:** mutated the draft once each way (`fat_per_100g > 0`, `calories_per_100g > 0`), match count 1 each; before the fold neither reddened a case; after the fold the known-zero case reddens for both and the 0-fat case for the fat mutant.
- **status:** fixed. Two cases added (all four values 0; a 0 fat).

## Finding 2 - P2 - writer_reader_drift
- **file:line:** test/sql/custom_food_approve_guard_local.sh:69 (the fixture of `community_reviews`)
- **claim:** the fixture declares `reviewer_id NOT NULL`; live it is nullable with `FOREIGN KEY ... ON DELETE SET NULL`, and UNIQUE treats NULLs as distinct, so the approve rows of a deleted account still count toward 10.
- **verification:** read live by me: `attnotnull = false`, the FK definition as stated.
- **status:** fixed. The fixture column is nullable and a case pins that ten NULL-reviewer approve rows still approve (unchanged by the draft). A mutant that counts only non-null reviewers reddens it.

## Finding 3 - P2 - test_passes_for_wrong_reason
- **claim:** dropping `approved IS NOT TRUE` altogether reddens no behavioural case: re-setting `approved = true` is suppressed by the redundant-update trigger. Only the whole-text pin test sees it.
- **status:** stated, not changed. It is a no-op in effect, so there is nothing for a behavioural case to observe; a comment in the harness says so.

## Finding 4 - P2 - blast_radius_mismatch
- **claim:** a trigger-approved food is never copied to `food_database`: `promoteFoods` reads `approved === true` as already promoted. With the ml term dropped, an approved ml food also never reaches the library even after step 6e part 2.
- **status:** already filed (OI-620, and OI-590 part 2). Not a defect of the draft; no change.

## Finding 5 - P2 - blast_radius_mismatch
- **claim:** an owner can PATCH `approved` over RLS (`update_own`), bypassing the guard.
- **status:** already filed (OI-619, own plan, catastrophic). The guard does not close approval by itself; the OI says so.

## Finding 6 - P3 - docs drift
- **claim:** plan section 2.6 still lists the ml term and calls the draft the twin of `isPromotableFood`.
- **verification:** read the plan line.
- **status:** fixed in the plan, with this round added to its review log.

## Finding 7 - P3
- **claim:** the harness header check proves the tag is present, not that its value is true.
- **status:** stated. The values were read by hand by the seat and by the author; no script can check them.

## Checked and clean
The live function text equals the rollback block byte for byte; owner `postgres`, SECURITY DEFINER, `search_path=public` and ACL `{postgres=X/postgres,service_role=X/postgres}` are kept by `CREATE OR REPLACE`; one trigger, unchanged, and no other trigger on `community_reviews`; NULL semantics of every predicate; the exercise branch is unchanged; concurrency is no worse than the old body (a concurrent second UPDATE re-checks `approved IS NOT TRUE`); no other writer of `approved` depends on the old behaviour.

## Founder triage notes
Pending: the founder's go to apply, after this review and the rehearsal.

## Tuning entry
- **2026-12-05** - blast-radius catastrophic - 7 findings; 0 false_alarm; tuning: none for the skill; one fixture lesson recorded in the diagnose doc (a fixture whose every value is positive cannot see a `> 0` guard; a fixture column declared stricter than live hides the deleted-account row).
