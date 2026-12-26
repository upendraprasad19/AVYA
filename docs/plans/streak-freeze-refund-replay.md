# Streak freeze: a refund is paid only if the freeze could not have been used since

Status: PLAN v3 (2026-12-12): review rounds 1 and 2 folded in (section 7). Nothing built, nothing live.
Parent: OI-674, `docs/plans/streak-freeze-spend-integrity.md`, migration `207_streak_settle.sql` (applied, immutable).

## 1. What happened (measured, founder account, read-only, 2026-12-12)

At the first settle on the new build the function refunded TWO spends: 2026-12-10 and 2026-09-16. Count 0 -> 2.

- 2026-12-10: spent this week on a day completed on the phone. Nothing happened since that could have used the freeze. Correct.
- 2026-09-16: completed that day, so the spend was wrong. But in the week 2026-11-30 the account missed workouts on 12-02, 12-03,
  12-04 and 12-05 with no freeze left (cloud `user_schedule_weeks`: `type: workout`, `status: planned`, no completion row), and before
  that on 11-23 and 11-28. A freeze that had not been wrongly spent in September would have been spent on one of those days. Giving
  it back today creates a freeze that the account's own history had already consumed. The founder's rule (2026-12-12): "any refund
  which was supposed to happen was supposed to be consumed also last week". Correct count: 1.

## 2. Writers and readers

- Writer: `supabase/migrations/207_streak_settle.sql`, function `_settle_streak_freezes_at`, step 4 (the refund loop, lines 228-279):
  for every plain ledger date before today without a `refund:` marker it pays a refund when the cloud holds the day as completed
  (inside the day's window), moved away in time, or rescued into a later day of the same week (current week only), while the count
  is below the cap. No other condition. The deep review raised "a refund is paid for a completion at any time" (finding H-10) and it
  was closed as by design; that closure was wrong.
- Readers: the device caches the answer (`StreakProgressService.replaceFreezeKeysFromCloud`); `FreezeLedger`
  (`streak_progress_service.dart:764`) reads `refund:<date>` markers. No device rule changes: the device never decides a refund in
  server mode.
- Later steps of the SAME call that matter: step 7-9 judge the candidates the device sends, newest first. A missed day of the
  CURRENT week (on or after the credited Monday) is spent from the stock, so a freeze refunded in step 4 is re-used at once on a
  later miss of this week. A missed day BEFORE the credited Monday is `unfundable` (the horizon: a closed week stays as it was).
  So the only refunds that survive wrongly are those where the freeze would have been used in a CLOSED week.

## 3. The rule (v3)

A refund puts the freeze back as if it had never been spent. So it is paid only while the account's books for that day are still
open, and only if the freeze could not have been used since:

> A wrong spend for day D is refunded only when (a) D is in this week or last week, and (b) no workout day after D and before this
> week's Monday was missed without cover.
>
> A missed day that the same call judges and can still fund (a candidate, not behind the stamp) is not such a day: the passes charge
> it against the refunded freeze (added by the code review of PR 508; before it the refund was denied and that day answered `no_stock`).

Order inside step 4, for one ledger date D that passed an existing "owed" test: (1) age: `D >= v_monday - 7`, else skip (final, no
marker); (2) cap room (`v_avail < v_cap`), else stop as today (stays owed, no marker); (3) the replay; (4) pay and write the marker.

- **Why a week bound and why this one.** Both review rounds ended at the same place: a replay over months needs the cloud to hold
  every week since D, and the manifest does not promise that (a week with no rows is never listed; a restore that failed drops a
  week), which gives either permanent denials or a freeze that appears months later when old data arrives: the founder's complaint
  again. Proof that a day was completed arrives late by hours or days (the other device syncs), so the books of a week close when
  the next week ends. `v_monday - 7` is last week's Monday: a wrong spend for last Sunday (made at 00:00 this Monday) and for any day
  of last week is still open; anything older is final.
- Replay range: the days X with D < X < v_monday. With (a) this is at most the rest of LAST week (0 to 6 days); it is empty for a D
  in the current week (so the rescue branch is never affected) and for D = last Sunday.
- Days on or after `v_monday` are not replayed: steps 7-9 judge them with the refunded stock on the first ready call that sends
  them (in the same call when `p_history_ready` is true).
- Evidence: when the range is not empty, last week must be readable (listed in the manifest, a week row inside the size bounds,
  the exact guards of `_streak_cloud_day`). D is itself a day of last week that some device judged, so that week has rows; an
  unreadable last week means "not pushed yet", and the refund waits (no marker) until it is or until D ages out next Monday.
- A day X of the range is "missed without cover" when ALL hold:
  - the week row holds a day object for X (an absent day key is a day with no plan: the device walk ends the chain there without
    spending a freeze, `workout_repository.dart:587-615`, so it is not a consumer);
  - it is a workout day: NOT (`type` in rest/off OR `status` in rest/moved/dropped), the exact `v_not_workout` predicate of step 9;
  - it is not completed: no `workout_schedule_completions` row for X and `status` is not `completed` (step 9's predicate);
  - X is not in the ledger as a plain date (a plain date is cover).
- A denied refund writes NO marker. Inside the open window it is paid by a later call if the evidence changes (a late completion row
  for the missed day). After the window it is final. A paid refund is never taken back.
- Implementation: one query over ONE week row (last week's), with `_streak_cloud_day`'s size and type guards before any day is
  read, so a malformed row denies and never raises. It runs only for a date that is owed, unmarked, young enough and has cap room.

Founder row under the rule: 09-16 is older than last week's Monday (2026-11-30) -> final, not refunded; 12-10 is in the current
week -> refunded. Count 1.

Stated limits (accepted, written down so nobody rediscovers them as bugs):
- A wrong spend whose proof arrives more than one closed week late is never refunded.
- A miss of last week that happened only BECAUSE the freeze had been wrongly spent also denies the refund (the founder's example).
- A closed-week miss denies the refund even where the function would have called that miss `unfundable` had it been sent late.
- The cloud can be behind a device (a newer local week not pushed yet): the replay reads the cloud's rows. Mostly this errs toward
  denial (a completion not pushed looks like a miss); a workout day that exists only on the device cannot deny.
- `status: rest` on a workout-type row is "not a workout" for the server (step 9) and a workout for the device walk: an existing
  difference the replay copies.

Not chosen:
- "Refund only this week's spends": a wrong spend for a Sunday is made at 00:00 on Monday, already the next week.
- A day-count window with no replay: pays a freeze that an uncovered miss inside the window would have used.
- A replay with no age bound (v2) or a longer one (28 days in v1, 8 weeks in review 2): needs complete history the cloud does not
  promise, and lets an old freeze appear when old data arrives.
- Re-spending the refund on the old uncovered miss (repairing the broken streak): changes history the horizon rule leaves closed.

## 4. Build

1. `test/sql/streak_refund_replay_draft.sql` (four-tag header): `CREATE OR REPLACE FUNCTION public._settle_streak_freezes_at(...)`
   with the body of migration 207 plus the cap-first order and the replay query in step 4, and its new DECLAREs.
   `SECURITY DEFINER` and `SET search_path = ''` restated (a replace resets them, migrations CLAUDE.md); signature unchanged so the
   ACL is kept; a self-check block reads `prosecdef`, `proconfig` and `has_function_privilege` for anon / authenticated.
   No other object changes. Rollback: re-run the function text of migration 207.
2. A contract test pins that the draft's function body equals migration 207's body except the added lines (a diff with an exact,
   listed set of inserted lines), so a silent edit elsewhere in the 300-line body cannot ride along.
3. Harness `test/sql/streak_settle_local.sh`: applies 207, then the draft (twice), then runs the existing S cases against the
   REPLACED function. New cases R1.. :
   - the founder's exact ledger and weeks (09-16 not refunded, 12-10 refunded, count 1);
   - a wrong spend last week with no later uncovered miss -> refunded; with one -> not refunded, no marker;
   - a later missed day that IS covered (plain ledger date) does not block; a later rest / moved / dropped day does not block;
     a later day with no cloud row does not block; a later completed day does not block;
   - an uncovered miss in the CURRENT week does not block the refund and is then spent by step 9 in the same call;
   - age: D = v_monday - 7 (last Monday) eligible, D = v_monday - 8 final with a clean history and with a completion row; a
     Sunday spend refunded on Monday (empty range, no week row needed);
   - evidence: last week missing from the manifest / no week row / oversized `days` / oversized or non-array manifest -> not
     refunded, no marker, no error; the week arrives -> refunded on the next call;
   - day shapes: `type` or `status` null, a non-string, a day object without `type` (a workout: step 9's reading), a non-object day;
   - two owed dates with cap room for one: the older is judged first (`ORDER BY`), the replay result of one does not leak to the other;
   - `p_history_ready` false: the refund is paid, nothing judged; the following ready call spends it on this week's miss;
   - a refund paid in the same call as a gap reset (existing behaviour, pinned); cap full: no replay runs, stays owed;
   - the uncovered miss on D+1 and on v_monday-1 (both ends of the range); a miss on D itself or before D does not block.
   Existing S cases whose expectation changes are counted first and listed in the diagnose doc (never loosened silently).
4. Mutation runner: the 82 mutants of the function are re-pointed at the draft (the effective body), plus new ones: replay removed,
   each of the four conditions of "missed without cover" removed or inverted, range bounds off by one at both ends, the age bound removed / off by one day each way / wrong
   direction, the evidence check removed, the `X < v_monday` bound dropped (a current-week miss would deny), the cap check moved after the replay with a side effect, a
   marker written on a denied refund.
5. Device: no code change. THREE readers take migration 207's text by file name and must read the EFFECTIVE function instead:
   `test/contracts/streak_freeze_server_settle_writer_to_reader_test.dart` (first file matching `NNN_streak_settle.sql`),
   `test/sql/streak_settle_mutations.py` (glob `[0-9][0-9][0-9]_streak_settle.sql`) and the harness `DEFAULT_SQL`. The new file is
   named `<N>_streak_settle_refund_replay.sql` (it matches neither pattern by accident); each reader gets an explicit list: 207 for
   the objects it still defines, the new file for `_settle_streak_freezes_at`. A mutant whose anchor exists only in 207's copy of
   the inner function is not counted.
6. Records: new diagnose doc (own id), closure ledger entry reopening H-10, plan-review record, bug-class entry
   ("a refund without a replay of what would have consumed it").

## 5. Live steps (each needs the founder's own go; the database must be healthy)

1. Apply the migration (number minted at apply time), post-apply read of `prosecdef`, `proconfig`, ACL and `md5(prosrc)`.
2. Founder row correction, AFTER step 1 (before it the old rule would pay 09-16 again). One statement, run as the migration role
   (migration 208's guard neutralises it for a client role, silently):

   ```sql
   UPDATE public.user_progress
      SET streak_freezes_available = streak_freezes_available - 1,
          streak_freezes_used_dates = array_remove(streak_freezes_used_dates, 'refund:2026-09-16'),
          streak_progress_version = streak_progress_version + 1
    WHERE user_id = '<founder user id>'
      AND streak_freezes_available >= 1
      AND 'refund:2026-09-16' = ANY (streak_freezes_used_dates)
   RETURNING streak_freezes_available, streak_freezes_used_dates, streak_progress_version;
   ```

   It takes ONE off whatever the count is then (the wrong refund was +1), not "2 to 1": the first draft's guard `= 2` goes
   stale at Monday's credit or at any spend and would then update no row without an error (deep review, seat F, rehearsed).
   Zero rows returned is a failure to look into, never a success. The marker is removed (the ledger must not say a freeze was
   returned that was not); the plain date 2026-09-16 stays and keeps covering that day. Under the new rule 09-16 is final by
   age, so nothing pays it again (rehearsed at 12-12, 12-14 and 12-21). The devices adopt the row at their next settle answer
   (app resume, the 15-minute tick, a reload); no device can push its own copy back. A rollback of step 1 to the function of
   migration 207 would pay 09-16 again, so a rollback is followed by this correction once more.
3. Other accounts: every account is a testing account (CLAUDE.md section 1); rows that settled under the old rule before step 1
   are listed read-only and reported; no automatic correction.

### Done (2026-12-13, founder go "Approved both 1 and 2")

Step 1: minted `mig/209`, the draft copied byte for byte to `supabase/migrations/209_streak_settle_refund_replay.sql`, rehearsed
on that file (174 checks), applied 2026-12-13 00:18 IST. Live read: one definition, `prosecdef` true, empty `search_path`, ACL
`postgres` and `service_role`, `md5(prosrc)` `bedc205ac77695b0e00798c44e027f52` (the file's body). Step 2: the statement above
returned one row: count 2 to 1, `refund:2026-09-16` removed, version 352. Step 3: 45 rows, 2 server-owned, none holds a refund
marker older than last week. The draft file is deleted; the harness and the tests read the migration.

## 6. Base and ordering

Migration 208 (the direct-write guard) is LIVE (applied 2026-12-12 18:44 IST, read back) but its file is in the unmerged PR 505,
so this branch's tree stops at 207. This branch merges `main` after PR 505 lands and before its own review hash is taken; the
harness then applies 207, the new file, 208. The founder row UPDATE of section 5 runs as the migration role, for which the guard's
role condition is false (read from the live trigger definition: `WHEN (CURRENT_USER = ANY (ARRAY['authenticated','anon']))`). The
founder row's stamp was read as 2026-12-07 (credit not due this week), so the call after the correction does not credit.

## 7. Review round 1 (2026-12-12), folded in

- Round 1 replaced v1's 28-day bound by "complete evidence since D" (v2); the read count claim "34" was wrong and is gone.
- Cap before replay. "Re-spent in the same call" corrected to "on the first ready call that sends it".
- A NULL day was "no evidence, never a miss": split into an unreadable WEEK (denies) and an absent DAY inside a readable week (not a miss).
- The three file-name readers named (section 4.5). Existing S cases that change expectation: none found (every refund case is
  dated in the current week of its clock); to be confirmed by the run.
- Device: no path asks forever (rescue is current-week only); the kept `refund:2026-09-16` marker is skipped by the device's
  owed scan (a date before this week's Monday).

### Round 2 (2026-12-12)

- P1: a week with no rows is never listed in the manifest, so v2's complete-evidence rule denied for good any spend before an empty
  week. P1: a v2 denial could turn into a payment months later when a week row or a late completion arrived. Both removed with
  their cause: v3 bounds the rule to this week and last week (one week row), instead of adding a second mechanism on top.
- Query safety: reuse `_streak_cloud_day`'s guards verbatim, evidence before any day is read (section 3, implementation).
- Founder row: remove the marker instead of keeping it (section 5).
- Cases and mutants added (section 4.3, 4.4). Stated limit added: the cloud can be behind a device.

### Code review of PR 508 (2026-12-12, four seats)

- **P1 (seat A, reproduced): a missed day that the same call judges blocked the refund.** Free user, stock 0, a wrong spend on
  12-02, a missed 12-04 sent as a candidate for the first time: the refund was denied and 12-04 answered `no_stock`, so the streak
  broke on the very day the freeze was owed to. Migration 207's rule refunded and then spent on that day. Fixed in the rule: a
  missed day that is a candidate of this call and not behind the stamp (`unfundable`) is not a blocker; the passes charge it
  against the refunded stock. A miss nobody judges (not a candidate, or behind the stamp, or a call that is not ready) still
  blocks. Cases R19 to R22, mutants r25 to r27. This also makes last week agree with this week (R14).
- Seat C asked to block the replay while a `local_newer` candidate lies after the spend. Not taken: with the rule above a
  candidate is charged by the pass, now or on the call that judges it, so the books stay even in both directions.
- **Stated limit (seats A, B, C): a denied refund is final once the week rolls.** A refund that is blocked or unreadable is asked
  again on every call (no marker). When the date falls out of "this week or last week" it is final, with no record. The reachable
  loss: a completion of last week that is still not in the cloud by the Monday after (a phone offline over the weekend).
  The spend stays, the count is one lower; nothing else is affected.
- Test gaps closed: the two size bounds of the replay's read (R24, R25, r29, r30), a Saturday spend with a missed Sunday (R23,
  r28), an older listed week must not stand in for last week (R26, r31). `WHILE v_x < v_monday` widened to `<=` or to today is an
  equivalent mutant: the row read is last week's and holds no key of this week. Removing `EXIT` is a speed difference only.
- The body-diff test proves that nothing outside the refund step changed. It says nothing about what the replay block does;
  that is the harness's job (stated in the test's header).
- Old-rule text in `docs/plans/streak-freeze-spend-integrity.md` gets a pointer to this plan; the services guide row and the
  registry row change in the apply commit, when the rule is live.

### Deep review (2026-12-12, three seats): `docs/audit/2026-12-12-hermes-streak-refund-replay.md`

No P0 or P1. The correction statement of section 5 was rewritten (it takes one off the count, whatever it is). Cases R30 to R33,
mutants r34 and r35, device test C-R. OI-681 filed (the day-swap "freeze is back" sentence never shows in server mode).

## 8. Open points (answered by the rounds)

- Is the week-level evidence test right at both ends (D's own week, the week before `v_monday`), and can a normal account fail it
  for a recent date (a week row not pushed yet for last week)?
- Does a plain ledger date that was itself refunded count as cover (it was completed, so it is not a miss anyway)?
- Cost: the replay runs only for a date that already passed an "owed" test and is unrefunded and eligible; one set query per such
  date per call. Is there a path where it runs on every call for a long time (a denied date is re-judged on every call for up to 365 days)?
- Any reader on the device that assumes an old wrong spend is eventually refunded (`_rescueOwed`, the notice count)?
