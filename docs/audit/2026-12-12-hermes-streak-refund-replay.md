---
staged_against: freeze-refund-replay
reviewed_at: 2026-12-12T22:00:00+05:30
blast_radius: catastrophic
verdict: accepted
verdict_note: no P0, no P1; six findings, all closed in the commit that added this report or filed (the sentence under the title said so from the start; this header gives the merge gate its line-anchored field)
reviewer: sonnet seats (founder rule, never Opus), context-blind, read-only
---

# Deep review (Hermes pass) - the streak freeze refund replay (PR 508, OI-674)

Date: 2026-12-12. Subject: `test/sql/streak_refund_replay_draft.sql` at `c505d5c87` (the draft that replaces
`_settle_streak_freezes_at`; SECURITY DEFINER, so the merge is graded catastrophic by content), the live steps of
`docs/plans/streak-freeze-refund-replay.md` section 5, and the unchanged device code that reads the answer.
Three context-blind Sonnet seats, read-only in the worktree, each with its own archive copy and container. The first code review
(four seats) is `docs/reviews/freeze-refund-replay-508-review.md`.

**Verdict: accepted.** No P0, no P1. Six findings, all closed in the commit that adds this report or filed.

## Seat E - the changed rule (lenses: guard without its mirror, state across calls)

- The predicate added by the fix round is clause for clause the negation of the pass's `unfundable` test (`v_stamp` does not change
  between step 4 and step 6). Probed with a NULL stamp, a future stamp, a stamp inside last week, on and next to the candidate.
- Every way a candidate ends a call uncharged although it did not block (`after_unknown`, `no_stock` after a newer day took the
  freeze, a gap reset in the same call) was run against migration 207's function as well: identical output. No sequence gives more
  than one freeze per wrong spend.
- A client that crafts the candidate list gains nothing it could not get by editing its own week row, which the old rule already
  paid in full.
- **E-1 (P2, test gap):** `v_x < v_stamp` to `<=` and the dropped `v_stamp <= v_monday` clause survived. Closed: R32, R33, r34, r35.
- **E-2 (equivalent):** the loop widened to Monday (last week's row holds no key of this week); `v_stamp IS NOT NULL` is redundant
  (a NULL stamp falls through to the same result). No change.

## Seat F - the live steps (lenses: migration apply and rollback, data correction, blast radius)

Rehearsed on a copy of the founder's row (count 2, both markers, stamp 12-07) at 12-12, 12-14 and 12-21.

- After the apply alone the row does not change: the marker stays, so does the count. The correction is needed.
- After the correction the September date is never paid again under the new rule. Under a rollback to migration 207's function it
  is paid again at the first call, so a rollback is followed by the correction once more (the plan says so).
- Migration 208's guard lets the correction through for the migration role and neutralises it, silently, for a client role.
- The devices adopt the corrected row at their next settle answer; none can push its own copy back in server mode.
- **F-1 (P2):** the planned guard `streak_freezes_available = 2` goes stale at Monday's credit or at a spend; the statement would
  then update no row and report nothing. Closed in the plan: the statement takes one off whatever the count is, is guarded by the
  marker and `>= 1`, and returns the row; zero rows is a failure.
- **F-2 (P3):** the plan named the statement in words only. Closed: the exact SQL is in the plan.

## Seat G - what the user sees (lenses: client to server contract, visible state, two devices)

- Traced R19, R20, R22, R3 and R27 through `adoptServerRow`, the streak walk and the notice: the count, the streak and the notice
  follow the answer; the notice stays between 0 and its carried value; no device asks in a loop; an old spend that stays is shown
  nowhere as "a freeze used on a day you trained".
- A stale device drops the removed marker and the old count at its next answer (every cloud-to-device write replaces in server mode).
- No user-facing string and no coach text promises a refund for a late log.
- **G-1 (P3, pinned):** two later misses that are both candidates: the refund is paid, the newest day takes the freeze, the older one
  has no stock. The count equals the no-refund outcome; the freeze moves to the newest miss, which is how the passes have always
  allocated (newest first). Pinned as R30.
- **G-2 (P2, test gap):** the reachable mirror (the device sends only the newest miss, an older one nobody judges) had no case.
  Closed: R31 (denied, as a replay requires).
- **G-3 (P2, test gap):** no device test fed an answer that refunds and spends at once. Closed: test C-R in
  `test/contracts/streak_settle_behavioral_test.dart` (mutated: dropping the refund from the notice arithmetic reddens it).
- **G-4 (P3, not this change's):** in server mode the day-swap sentence "Your Streak Freeze is back." can never show
  (`settleRescueRefunds` returns 0). Verified in the code; filed as OI-681.
- **G-5 (P3, note):** outside server mode (device switch off, an old APK) the old union merge could re-add a removed marker locally;
  its pushes are refused by migration 208 while the row is server-owned. The old path's removal is OI-678.

## State after this pass

Harness 174 checks; 34 replay mutants (r01 to r35, no r08), all red; the device test file and the two contract tests green.
