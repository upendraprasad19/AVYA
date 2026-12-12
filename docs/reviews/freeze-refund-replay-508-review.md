---
reviewed_at: 2026-12-12T21:15:00+05:30
staged_against: freeze-refund-replay b08c041a9 (PR 508, CI green on 5482968a)
blast_radius: catastrophic
reviewer: claude-sonnet-via-skill (four context-blind seats A, B, C, D; read-only, own copies and containers)
lens_set: [writer_reader_drift, blast_radius_mismatch, guard_without_its_mirror, unawaited_no_error_sink]
findings_count: 14
verdict: accepted
verdict_note: one P1 in the rule, fixed in the fix round; the changed lines were read by delta seat E of the deep review (no P0 or P1)
---

# Code review - the streak freeze refund replay (PR 508, OI-674)

Subject: `test/sql/streak_refund_replay_draft.sql` (a draft that replaces the inner function of migration 207; NOT applied), its
harness cases and mutants, and the two contract tests. Plan `docs/plans/streak-freeze-refund-replay.md`, diagnose `c4d9e2`.

## Finding 1 - P1 - guard_without_its_mirror (seat A, reproduced with a case)
- **file:line:** test/sql/streak_refund_replay_draft.sql, the miss test of the replay block
- **claim:** a missed day of last week that THIS call judges as a candidate blocked the refund, and the pass then answered
  `no_stock` for it. Free user, stock 0, wrong spend 12-02, missed 12-04 sent for the first time: the streak broke on the day the
  freeze was owed to. Migration 207 refunded and spent. This-week misses (R14) already behaved the other way.
- **fix:** a candidate of this call that is not behind the stamp is not a blocker. Cases R19, R20, R21, R22; mutants r25, r26, r27.
- **status:** fixed

## Finding 2 - P2 - test gap (seats A, B, D): the two size bounds of the replay's read
- **claim:** raising or removing `pg_column_size` on `w.days` or `pl.weeks` left every case green.
- **fix:** R24, R25; mutants r29, r30. **status:** fixed

## Finding 3 - P2 - test gap (seats A, D): a Saturday spend with a missed Sunday
- **claim:** `v_d < v_monday - 1` changed to `- 2` survived. **fix:** R23; mutant r28. **status:** fixed

## Finding 4 - P2 - test gap (seat A): an older listed week standing in for last week
- **claim:** `week_start = v_monday - 7` changed to `>= v_monday - 14` survived. **fix:** R26; mutant r31. **status:** fixed

## Finding 5 - P2 - test for the wrong reason (seat D): R1 did not test the age bound
- **claim:** with the age bound removed R1 stayed green (last week's planned workout blocked the September spend anyway).
- **fix:** R27 (a readable, clean last week); r01 now reddens R13 and R27. **status:** fixed

## Finding 6 - P2 - test gap (seat D): a cap change inside the refund branch
- **claim:** `v_cap := 3;` inserted in the refund branch survived the harness and the body-diff test (no R case had a refund and
  the weekly credit in one call). **fix:** R28; mutant r32. **status:** fixed

## Finding 7 - P2 - test gap (seat D): the user filter of the completion lookup was killed by case order only
- **fix:** R29 seeds another user's completion on purpose; mutant r33. **status:** fixed

## Finding 8 - P2 - silent fallback (seat D)
- **file:line:** test/contracts/streak_freeze_server_settle_writer_to_reader_test.dart `_withEffectiveInnerFunction`
- **claim:** with no replay file the test read migration 207's old body and passed. **fix:** it throws; a new test pins that the
  text read holds the age bound; the body-diff test fails when a migration defines the function under a name no test reads.
- **status:** fixed

## Finding 9 - P2 - the body-diff test says nothing about the replay block itself (seats B, D)
- **status:** no_change_needed. By design: it proves nothing outside the refund step changed; the block is the harness's job. Said
  in the test's header.

## Finding 10 - P2 - writer_reader_drift (seat C): no `local_newer` protection in the replay
- **claim:** the replay reads the cloud row only and can pay or deny on a stale row.
- **status:** no_change_needed for the suggested block. With finding 1 fixed a candidate is charged by the pass (now or on the call
  that judges it), so a refund paid ahead of an unpushed miss is charged back by that miss. The deny direction is finding 11.

## Finding 11 - P3 - a denied refund is final once the week rolls (seats A, B, C)
- **claim:** a completion of last week that has not reached the cloud by the Monday after loses its refund for good, silently.
- **status:** no_change_needed. The stated price of closing a week's books; written into the plan as a limit.

## Finding 12 - P2 - docs state the old rule (seat C)
- **claim:** `docs/plans/streak-freeze-spend-integrity.md` says "any week" / "owed until paid"; `lib/core/services/CLAUDE.md` and
  the registry row say "refund" with no bound.
- **status:** fixed for the plan (a superseded note at its top). The guide row and the registry row describe the LIVE rule and
  change in the apply commit.

## Finding 13 - P3 - a refund and a gap reset in one call (seat A)
- **status:** no_change_needed. Migration 207's behaviour, unchanged: a gap reset zeroes the stock whatever was refunded.

## Finding 14 - equivalent mutants (seats A, D)
- `WHILE v_x < v_monday` widened to `<=` or to today (last week's row holds no key of this week), `EXIT` removed, the loop started
  at `v_d`, the cap test moved after the replay, `v_week := NULL` removed, the `jsonb_typeof(pl.weeks)` guard alone.
- **status:** no_change_needed

## Checked and clean
- Seat B: the body differs from migration 207 only in the refund step; signature, ACL and owner carry over; at most one row is read
  (primary keys); the guards equal `_streak_cloud_day`'s; safe to run twice; a user editing own rows gains nothing the old rule did
  not already pay.
- Seat C: every day type and status the app writes is classified the same way by the replay, by the main pass and by the device's
  streak walk; no device reader loops or shows a wrong message on a denied refund; the coach states no refund rule.

## Delta on the fix round
The lines the fix round added were read by seat E of the deep review (`docs/audit/2026-12-12-hermes-streak-refund-replay.md`): the
new predicate is exactly the negation of the pass's `unfundable` test; no sequence of calls creates a freeze that migration 207's
rule did not also give; two more boundary cases (R32, R33) and mutants (r34, r35) came out of it.

## Founder triage notes
None needed: no finding asks for a product decision.

## Tuning entry
- **2026-12-12** - blast-radius catastrophic - 14 findings; 5 no_change_needed; tuning: a rule that DENIES something because of a
  later event must be read against the same call's later steps. Seat A found the P1 by asking "is the blocking day one this call is
  about to pay for?", which no fixture with an empty candidate list can show; every R case of the first build sent `[]`.
