---
branch: custom-food-lock
plan: docs/plans/custom-food-lock.md
blast_radius: platform
review_rounds: 2
mechanical_only: false
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/custom-food-lock-bpass.md
---

# Plan Review - programme step 4c: lock a community-approved custom food (OI-588)

- **Scope of this merge:** the APP half: the writer refuses an edit and a delete of an approved food (`food_locked`, any key of the id), `adoptCloudApprovedFoods` (the restore mirrors the cloud `approved` into a held id, under the writer's lock, owner re-checked inside it, only `approved`, bounded), the push never sends `approved`, the read-only sheet, the switch `disable_custom_food_lock` (five reads, count pinned), the guard migration as a DRAFT with a local-docker rehearsal, the diagnose, the records.
- **Not in this merge:** the live apply of the guard migration (`auto_approve_community_item`). It needs the founder's own go, a SQL-only B-pass seat on the draft first, and its own branch and PR: a migration whose text matches `security definer` is catastrophic by CONTENT (`blast_radius_content_rules_lib.dart`), so that PR carries its own record with `bpass: accepted` and `hermes: accepted`. Also not here: OI-618 (switch removal), OI-619 (owner PATCH under RLS), OI-620 (the promotion cron), OI-621 (stale votes on a re-share), the device check.
- **Founder decisions:** the programme of 2026-12-01; decision 4 ("A community-approved food is locked"). DELETE is locked too: a veto point stated in the report.
- **Blast radius:** platform for this merge (`sync/**` platform, the writer account, the rest feature; a draft under `test/sql/` is feature). The migration commit is catastrophic by content and lands separately.
- **Execution mode (decided at batch start):** inline, one worktree (`custom-food-lock`), fresh Sonnet reviewers.
- **Plan rounds:** round 1 (fresh Sonnet, read-only, live SELECTs): 3 P1 (the migration omitted the ml term, so it was not the server twin of `isPromotableFood`; the migration procedure contradicted the draft-first rule; the tier claim was wrong), 10 P2, 3 P3, all folded in v2. Round 2 on v2: 1 P1 (the migration commit is catastrophic by CONTENT, not by name: own branch, Hermes, a SQL B-pass seat, draft deletion and the `F=` repoint), 6 P2 (unbounded adoption wait, five switch reads not two, dead `_save` / `_confirmAndDelete` guards, an unkeyed name field, the pre-fetched arm untestable with the named harness, an incomplete docs list), 4 P3, all folded in v3. No P0 in either round.
- **Ground truth:** the live function body, ACL, trigger and constraints read by SELECT (three times, by the author and both rounds), the draft diffed against the live text, the id kind at the four restore callers checked against the Hive owner id, every `user_custom_foods` read checked for `approved`.
- **Build-time evidence:** 13 + 17 + 3 + 2 + 4 tests in the new files, five existing files repointed (never loosened), the SQL rehearsal (39 checks on the draft), 34 + 6 Dart mutants and 8 + 4 SQL mutants red (the no-lock adoption mutant and four SQL scoping mutants SURVIVED their first suite and were fixed; the `U7` mutant was first NOT APPLIED), whole-project analyze clean, CI green on `09934afca` including the plan-generator sweeps.
- **B-pass:** two seats on `09934afca`, no P0 or P1, all code and test findings folded (`docs/reviews/custom-food-lock-bpass.md`).
- **Closure:** `docs/audit/2026-12-05_custom_food_lock.closure.yaml` (20 entries; `blocked_on_user`: the migration apply, the delete veto, the device check, OI-621; `upstream_blocked`: OI-618, OI-619, OI-620, the window before a restore, the ml term for step 6e).
