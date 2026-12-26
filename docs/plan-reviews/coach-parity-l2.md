---
branch: coach-parity-l2
plan: docs/plans/2026-11-30-coach-parity-l2a-truthful-results.md
blast_radius: account
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/coach-parity-l2a-bpass.md
---

# Plan Review — Coach/app one rule, Landing 2a: a coach action never reports more than it did (OI-538, OI-536)

- **Scope of this merge:** the coach's six list-applying actions (reschedule week, hotel workout, regenerate plan,
  switch goal, schedule template, modify for injury) count a change as done only when its write succeeded, record
  every offered change that was not made with a reason, and show it (confirm sheet message, amber "Applied in part"
  pill). Two data-loss paths closed (a reshuffle whose new-day write fails; removing a template when the restore
  fails). `assignTemplateToDate`, `swapExerciseInDay` and `shortenDay` report a failed write; the last two refuse a
  moved / dropped row. Both Train template routes show every refusal in one wording. The three coach previews stop
  saying "replaces" for a workout that had moved. Client only: no Edge Function, no migration, no deploy.
- **Not in this merge:** Landing 2b (coach multi-day templates as one set in Train), Landing 3 (what the coach is
  told, which is the open half of OI-536), Landing 4. Found and filed, not fixed here: OI-543 (app-side schedule
  writes that drop the result), OI-544 (`assignTemplateToDate` takes a local-midnight date on all three routes).
- **Recorded decision kept:** `d6b9c7` (a rebuild, hotel workout or template replaces a `moved` / `dropped` row on
  purpose). The board item that first read "moved days never overwritten" was retitled with the reason and an
  invitation to the founder to overrule.
- **Founder decisions:** the standing instruction of 2026-11-30 (run the board autonomously; pushes, merges and
  deploys for this work authorised) and ruling (c), coach and app follow one rule.
- **Blast radius:** `account`, measured with `scripts/blast_radius_from_diff.dart` over the 42 changed paths (the
  plan expected `platform`). The B-pass is run regardless (section 4.3: self-initiated at `account` and above).
- **Execution mode (decided at batch start):** inline, one worktree, one writer.
- **Plan rounds:** 2 context-blind Sonnet rounds, round 2 on the post-round-1 plan.
  - Round 1: NOT converged. 2 P1 (all six tools are destructive and never render the inline card, so the plan's
    "card line" was not a real surface, and the only standing sign was a one-line pill hidden after 2 minutes;
    `execute` skips the refresh / sync / stamp tail on a failure result, and the plan turned changed states into
    failures), 9 P2 (a second data-loss writer, `unscheduleTemplateFromDate`; the local-midnight date parse; an
    undefined entry shape for a two-day reason; an unspecified source sweep; missing pinned tests; a drop of a
    missing row counted; the empty-regen contract; a false reuse of `no_schedule`), 4 P3. Every finding was checked
    against the code before folding (plan section 10).
  - Round 2: CONVERGED. No P0 / P1; 7 P2 and 4 P3, all on decisions round 1 had added (a UTC-midnight instant
    shifts `assignTemplateToDate`'s week number west of UTC, so that writer was taken out of the date change and
    filed as OI-544; the kept pill needed a bound; a double count; zero applied reading as applied; status and note
    in one state write; missing tests). It verified the round-1 folds against the code and raised nothing on the
    writer table, the data-loss fixes or the reader list (plan section 11). The folds narrow or bound mechanisms and
    add tests; none adds a writer or a reader, so no third round.
- **Commit type:** `fix`, two diagnose docs (`7c2e91` cited by `closes-diagnose:`; `b3d5f8` validated by hand, the
  commit-msg hook validates the first id only).

## Ground truth verified (this session, 2026-11-30)

- Every `upsertScheduled(` call site in `lib/` classified by reading it (plan section 1): 11 in scope, the rest
  listed with the reason; the same list was rebuilt independently by both reviewers and matches.
- All six tools carry `confirmationClass: "destructive"` in `supabase/functions/_shared/tools/{workout,plan}/*.ts`;
  `chat_area.dart` sends a destructive intent to the tile, never to `ToolConfirmCard`.
- `grep -rn partial_errors lib/ supabase/functions/`: six producers, no reader. The tool result is not sent to the
  server.
- Live data (Landing 1, SELECT only, same day): `scheduled_workouts.status` holds only `completed`, `planned`,
  `rest`; no `moved` / `dropped` row exists for any account, and the app is not in a store.

## Build-time evidence

- `flutter analyze --no-fatal-infos` (whole project): 0 errors, 0 warnings.
- 76 existing test files that reference a touched file were run before any new test was written: 1204 passed, 5
  failed, each one a pin on behaviour the plan changes on purpose; all 5 repointed to the decided behaviour, none
  loosened (diagnose `7c2e91`, `regression_test_planned`).
- New tests: 9 files (`coach_apply_write_result_behavioral`, `swap_shorten_write_result`,
  `template_assign_write_result`, `upsert_scheduled_result_not_dropped`, `coach_preview_terminal_row`,
  `tool_outcome`, `pending_intent_outcome_note`, `intent_outcome_surfaces`, and four cases added to
  `dispatched_card_filter`).
- **Mutations (rule 21):** 50 mutants, one at a time, each confirmed applied (marker count 1), none a compile
  error, every one red, the tree byte-clean afterwards. Tables: the two diagnose docs. Mirror-side mutants included
  (the failure rule widened both ways, the backup rule broken both ways, the pill lifetime cut short and removed).
- Stated limits: the two Train screens' own collecting code is pinned by presence only (their wording function is
  behaviorally tested); the "one state write" claim rests on a provider-listener assertion, not on a mutant.

## What the founder checks on a device (after the next APK)

Plan section 9: a reshuffle with one target day completed before APPLY (message + amber pill naming the day); Train
SCHEDULE on a completed day and a free day together (one line each); a hotel workout over a day the coach had moved
earlier (no "replaces").

## B-pass
ACCEPTED (`docs/reviews/coach-parity-l2a-bpass.md`): four fresh context-blind Sonnet seats on the CI-green head
`d33fa266` (three mutating seats one after another on disjoint file lists, one read-only seat on the repointed
tests), then one delta seat on the folds, because the folds change product code. No P0/P1. Twenty findings
from the four seats (9 P2, 11 P3): eighteen fixed, two closed as verified with the reason. One of the P2s was a
real edge case (a throw after a reschedule's rows were written was reported as "nothing moved"); the rest were
tests that could not catch a named regression. The delta seat raised five more (2 P2, 3 P3): three fixed, one
false alarm (the test it reported missing exists in the other behavioural file), one equivalent mutant. The one
that mattered was a consequence of the first fold: the date helper now returns null for a day that does not
exist, and four dispatcher callers fell back to "now", so a reshuffle onto `2026-02-30` would have written under
today's key; reschedule now lists that move as not made before any write, and log set refuses the date. All 25
are terminal in `docs/audit/coach-parity-l2a-bpass.closure.yaml`. 39 fold mutants, all red. The delta folds
narrow a fallback, bound a sweep and pin a sentence; they add no writer and no reader, so no second delta seat.
