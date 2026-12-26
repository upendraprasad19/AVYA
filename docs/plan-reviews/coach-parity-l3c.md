---
branch: coach-parity-l3c
plan: docs/plans/2026-12-01-coach-parity-l3c-recent-actions.md
blast_radius: platform
review_rounds: 6
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/coach-parity-l3c-bpass.md
---

# Plan Review — Coach/app one rule, Landing 3c: the coach is told what its last plan changes really did (OI-538, OI-536)

- **Scope of this merge:** after the user taps APPLY on a list-applying coach card (reschedule, hotel plan, plan
  rebuild, goal switch, scheduled templates, injury change) or dismisses one, the outcome is recorded on the device
  (`CoachActionLog`, `coachBox['recent_coach_actions']`) and sent in the chat snapshot as `recent_actions` (result,
  the card's own executed line, the pill's own words for the days left out, the error). Both proxies append a short
  prompt addendum only when the snapshot carries entries (switch `DISABLE_COACH_RECENT_ACTIONS_RULE`). Found on the
  way and fixed: an empty reshuffle or hotel plan (APPLY is enabled on an empty preview) made the card say "Week
  reshuffled" / "Hotel plan generated" over an apply that changed nothing; the dispatcher now flags that result and
  the card says "No changes were made" (one rule for the card and the coach).
- **Not in this merge:** `swap_workout_days` and `shorten_workout` (no done-list shape; plan section 5), Landing 3d
  (server manual and tool texts), Landing 4 (server jobs, rank block, cadence, OI-550).
- **Founder decisions:** the standing instruction of 2026-11-30 (run the board autonomously; pushes, merges and
  deploys authorised) and ruling (c), coach and app follow one rule.
- **Blast radius:** `platform` (`scripts/blast_radius_from_diff.dart` over the changed paths; see the commit). Edge
  Function deploys of `ai-proxy` and `ai-media-proxy` follow the merge (rollback payloads first, boot check after).
  Deployed 2026-12-01 13:48 IST: `ai-proxy` v118, `ai-media-proxy` v40 (live versions read back from the project).
- **Execution mode (decided at batch start):** inline, one worktree, one writer.
- **Plan rounds:** 6 context-blind Sonnet rounds, each on the plan after the previous round's folds (fold tables in
  plan section 9).
  - Round 1: two P0 (the daily push would have carried the key; the trim set and size), five P1 (eviction by routine
    cards, the replay path, the prompt, registration, a dispatcher fake in the test), seven P2.
  - Round 2: no P0; four P1 (result shapes, the trim test, a conditional addendum, reject / retry), six P2.
  - Round 3: no P0; two P1 (the owner accessor, the addendum's own switch), four P2, a nit.
  - Round 4: no P0; three P1 (an `origin` field lost in `copyWith`, the owner after a completed switch, the result
    vocabulary), three P2, a nit.
  - Round 5: "close to converged": one P1 (`nothing_changed` was wrong for a goal switch and an injury that saved a
    token: both changed state; now `applied` with the card's line, agreement test d), seven P2.
  - Round 6 (narrow delta): "no further round needed after these folds": one P1 (where `executedMessageFor` moves:
    a new `services/executed_message.dart`, re-exported by the card), four P2 (an empty, gap-free success is real for
    four types; the build measures the card's same claim; registration rule; residue; the server switch's scope).
- **Commit type:** `fix`, diagnose doc `a7e3c9` (cited by `closes-diagnose:`).

## Ground truth verified (this session, 2026-12-01)

- The empty, gap-free success is reachable (plan section 10): the reschedule and hotel previews render "nothing to
  move" / "No days to plan" and APPLY stays enabled (`tool_confirm_sheet.dart`, disabled only while executing); the
  handler then settles an empty list as a success. Measured end to end in test d3 (real handlers).
- `snapshot_json` reaches both proxies as a JSON object (`AiService._compactContext` returns a Map; four
  `'snapshot_json': compact` sites), so `hasRecentActions` reads it directly.
- The addendum's target sentence: both write-claim rules carry `say: "Not in my data yet.` exactly once
  (`write_claim_prompt.ts` 176 / 184); the plan's "overrides the last line" was wrong (the last line is "Say
  something is logged only when ... shows it"), caught by the new Deno test on its first run and reworded to name
  the sentence it replaces.
- `HiveService.coachBox` is `coachBoxGuarded.rawBox` (`hive_service.dart:283`), so both refuse a write during an
  auth / Hive disagreement: the plan's "write through `coachBox.put`" mutant is equivalent (recorded, not counted).

## Build-time evidence

- New tests: `test/contracts/coach_recent_actions_writer_to_reader_test.dart` (cases a to s on real Hive, the real
  notifier, dispatcher and handlers), seven Deno cases in `supabase/functions/_shared/write_claim_prompt_test.ts`
  (switch reader, shape check, gating, text, the app's six result names, the assembly order in both proxies).
- **Mutations (rule 21):** see diagnose `a7e3c9`.

## What the founder checks on a device (after the next APK and the proxy deploys)

1. Schedule a template on a completed day plus a free day, then ask "did that work?": the coach names the day left
   out and why.
2. Dismiss a reschedule card, then ask: the coach says it was not applied.
3. Clear the conversation, then ask: the coach does not mention it.
4. Ask the coach to reshuffle a week with no workouts and tap APPLY: the card says "No changes were made".

## B-pass

Three seats on `698b97be`: 15 findings (no P0/P1), all folded or verified clean (`docs/reviews/coach-parity-l3c-bpass.md`,
closure `docs/audit/coach-parity-l3c-bpass.closure.yaml`, mutants in diagnose `a7e3c9`). Delta seat on the fold commit `fa5647e1`:
two P3s, one test-only fold (`5574b32a`). Verdict ACCEPTED.
