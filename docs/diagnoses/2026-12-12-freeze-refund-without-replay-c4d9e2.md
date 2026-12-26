---
bug_id: c4d9e2
date: 2026-12-12
batch: freeze-refund-replay
tier: l_fix
status: fixed
blast_radius: catastrophic
symptom: >
  Founder, 2026-12-12, web: "I'm seeing streak freeze as 2 instead of 1." At the first settle on the new build (OI-674) the function
  refunded TWO spends on his account: 2026-12-10 (correct: spent this week for a day completed on the phone) and 2026-09-16 (wrong:
  the day was completed, but in the weeks after it the account missed workouts with no freeze left, 11-23, 11-28 and 12-02 to 12-05,
  so a freeze that had not been wrongly spent in September would have been used there). Count 0 -> 2; the correct count is 1.
  Founder's rule: "any refund which was supposed to happen was supposed to be consumed also last week".
concept: >
  Bug class 2.205 (new): a correction that RETURNS a consumed unit without replaying what the account's later history would have done
  with it. The refund step asked only "was this spend wrong?" and never "would the unit still exist today?". It had no age limit, so
  the first run over an old ledger paid for every old wrong spend at once. Fix shape: a returned unit is paid only while the books of
  its week are open (this week or last week), and only when no later closed-week day would have consumed it (a workout missed
  without cover).
sot_registry_entry: streak_freeze_server_settle
writers:
  - { file: supabase/migrations/207_streak_settle.sql, method: "_settle_streak_freezes_at step 4, the refund loop (the defect: no age bound, no replay); superseded by the replay file", line: 228 }
  - { file: supabase/migrations/209_streak_settle_refund_replay.sql, method: "_settle_streak_freezes_at (207's body plus the age bound and the replay in step 4); reviewed as the draft test/sql/streak_refund_replay_draft.sql, applied live 2026-12-13 00:18 IST", line: 21 }
readers:
  - { file: lib/core/services/streak_progress_service.dart, method_or_widget: "replaceFreezeKeysFromCloud / adoptServerRow (the device caches the answer; no refund rule on the device)", line: 560 }
  - { file: lib/core/services/streak_progress_service.dart, method_or_widget: "FreezeLedger (reads refund:<date> markers)", line: 764 }
hive_key_prefix: n/a
hive_key_formula: "n/a: server rule only; the device's cached freeze keys in userBox['progress'] are replaced by the answer as before."
sync_methods: [settle_streak_freezes]
restore_methods: [n/a]
cloud_table: user_progress
cloud_columns: "no column changes; streak_freezes_available and streak_freezes_used_dates are written by the same function under the new rule."
contract_test_path: test/contracts/streak_refund_replay_body_diff_test.dart
related_bugs: [7e4b1d]
recurrence: >
  Not a recurrence of an earlier diagnosed bug: the rule was new in migration 207 (7e4b1d, one day old). It IS a recurrence of a review
  failure: the deep review of PR 501 raised exactly this ("a refund is paid for a completion at any time", finding H-10 of
  docs/audit/2026-12-11-hermes-streak-freeze-server-settle.md) and it was closed as by design on the strength of a harness case
  (S12c) that pins the completion WINDOW, not the age of the spend. A "by design" closure was accepted without asking what the
  design does to an account with months of history.
ist_handling: >
  The age bound and the replay range are IST dates derived from the function's own clock: this week's Monday (date_trunc('week') of
  the IST date), last week's Monday = that minus 7, the range D+1 .. Monday-1. The week row read is the one whose week_start equals
  last week's Monday (the key every writer sends, DaySwapRules.mondayOf).
cross_account_guard: >
  Unchanged: the function takes the user from auth.uid() in its wrapper; the replay reads only rows of p_uid; the inner function stays
  revoked from anon and authenticated (the migration's self-check block raises otherwise).
provider_invalidations: "none: no device code changes."
telemetry_op_types: "none new."
forbidden_patterns_checked: >
  The applied migration 207 is not edited (the function is replaced by a new file; its body is pinned line by line against 207's by
  streak_refund_replay_body_diff_test.dart); SECURITY DEFINER and the empty search path are restated and self-checked; the signature
  is unchanged so the grants survive; the new week read reuses _streak_cloud_day's size and type guards before any day is read, so a
  malformed row denies and never raises (cases R10, R11, R11b); no second copy of the miss predicate with different lists (the
  replay's lists are step 9's, pinned by mutants r15 to r19).
proposed_fix: >
  Plan docs/plans/streak-freeze-refund-replay.md v3 (two independent review rounds). Step 4 of the function, for a ledger date D that
  passed an existing owed test: (1) D >= this week's Monday - 7, else final; (2) cap room; (3) the replay: when D is before last
  Sunday, last week's row must be readable and no day X with D < X < Monday may be a workout day that is not completed, not covered
  by the ledger and not rest / off / moved / dropped; (4) pay and write the marker. A denied refund writes no marker. Days of the
  current week are not replayed: the passes below spend the refunded freeze on them. v1 (a 28-day bound) and v2 (a replay over all
  history with complete evidence) were dropped by the reviews: the cloud does not promise complete history (a week with no rows is
  never listed), and an old freeze could appear months later when old data arrived.
regression_test_planned: >
  test/sql/streak_settle_local.sh cases R1 to R17 (20 checks; the whole file: 156, every older case unchanged in expectation) on a
  local docker Postgres with migration 207 applied, then the replay file twice; test/contracts/streak_refund_replay_body_diff_test.dart
  (3 tests). MUTATION PROOF (self-attested): the SQL runner test/sql/streak_settle_mutations.py ran 105 mutants against the effective function (23 of them new, r01 to r24, written for the replay): 103 reddened at least one harness case, m55 (inner function left client-callable) is stopped at apply by the replay file's own self-check, m57 is the known equivalent from the first build. Three survived the first run and were closed: m15 (S12c now has a readable last week, so the completion window decides), r24 (new case R18), m55 (reported as killed at apply). The body-diff test was mutated three ways (a changed 207 line, an added line outside the replay block, SECURITY INVOKER in the header): 2, 2 and 3 of its 3 tests reddened (the file had 3 tests then; a fourth, on a redefinition under an unread file name, was added in the code review round). After the code review of PR 508 (one P1: a missed day that the same call judges blocked the refund; fixed, cases R19 to R22) the replay has 32 mutants (r01 to r33, no r08), all red; after the deep review (cases R30 to R33) 34 mutants (r01 to r35, no r08), all red on the final draft; harness 174 checks.
touched_layers_checked:
  - { tier: 1, name: client_code, status: verified, evidence: "no device rule for refunds in server mode (review rounds 1 and 2 read streak_settle.dart, streak_progress_service.dart rescueRefundsOwed, the walk); no client change" }
  - { tier: 3, name: postgres_schema, status: verified, evidence: "no schema change; user_schedule_weeks(user_id, week_start date, days jsonb) primary key and user_workout_plan.weeks read from migration 192 and the live read of 2026-12-12" }
  - { tier: 4, name: postgres_data, status: verified, evidence: "read-only on the founder's rows 2026-12-12: count 2, ledger with refund:2026-09-16 and refund:2026-12-10, completions for both dates, week rows 11-23, 11-30, 12-07 (misses 11-23, 11-28, 11-30, 12-02..12-05), stamp 2026-12-07, yearly subscription active" }
  - { tier: 5, name: migrations_applied, status: fixed_in_this_batch, evidence: "migration 209 applied live 2026-12-13 00:18 IST on the founder's go (HTTP 201); read back: one definition, prosecdef true, search_path empty, ACL postgres and service_role, md5(prosrc) and length equal to the file's body; ledger entry 209. Then the founder row correction on his second go: one row returned, count 2 to 1, the refund:2026-09-16 marker removed, version 352" }
  - { tier: 8, name: rls_policies, status: verified, evidence: "no policy or grant change; the self-check block asserts the inner function is not executable by anon or authenticated" }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "the answer's shape is unchanged (streak_freeze_server_settle_writer_to_reader_test.dart reads the effective function text, 6 tests green)" }
  - { tier: 2, name: hive_local_state, status: not_applicable, evidence: "no local key changes." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: not_applicable, evidence: "no Edge Function changed." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "no cron reads or writes the freeze columns." }
impact_analysis: >
  After the apply a refund exists only for a spend of this week or last week. Old wrong spends in every ledger are final. A wrong
  spend whose proof arrives more than one closed week late is never refunded (accepted). A miss of last week that happened only
  because the freeze had been wrongly spent also denies the refund (the founder's own example). Until the apply, any account's FIRST
  settle on the new build can still pay old refunds (testing accounts only; rows that settled before the apply are listed and
  reported, not corrected automatically). The founder's row is corrected by one guarded UPDATE after the apply (count 2 -> 1, the
  marker refund:2026-09-16 removed), on his own go.
---

# A refund handed back a freeze the account's history had already consumed

## What happened (measured, read-only, 2026-12-12)

The founder's row after the first settle: count 2, ledger `... 2026-12-10, refund:2026-09-16, refund:2026-12-10`. Both dates have a
completion row inside the day's window, so both passed the refund step's only test. Cloud week rows:

| week | missed workout days (planned, no completion) | covered by a freeze |
|---|---|---|
| 2026-11-23 | 11-23, 11-28 | 11-23 |
| 2026-11-30 | 11-30, 12-02, 12-03, 12-04, 12-05 | 11-30 |
| 2026-12-07 | none | (12-10 wrongly, refunded) |

Four days of last week were missed with nothing to cover them. A freeze from September could not have survived that week.

## Why the rule allowed it

Step 4 of `_settle_streak_freezes_at` walks every plain ledger date before today and pays when the day turns out completed, moved
away or rescued, limited only by the cap. It was designed around the case that triggered OI-674 (a spend of yesterday). The first
run over a ledger with fourteen old dates applied it to all of them.

## Why the reviews missed it

The deep review's lens L1 raised it (finding H-10). I closed it as by design, citing harness case S12c. S12c pins that a completion
at 07:00 the next morning is outside the window; it says nothing about the age of the spend. No harness case had a ledger date
older than the clock's current week, so every refund ever exercised was a young one. The closure rested on a test that did not
cover the claim.

## The rule now

See the plan, section 3. In one sentence: a wrong spend is refunded only for this week or last week, and only when no workout day
after it and before this Monday was missed without cover.

## Evidence

- Harness: 156 checks, all pass; cases R1 (the founder's shape), R2 to R8 (what is and is not a later miss), R9 to R11b (evidence:
  unlisted week, no row, malformed manifest, malformed days), R12, R13 (Sunday, the age bound at both edges), R14, R15 (a miss of
  this week takes the refunded freeze), R16 (two dates judged independently), R17 (cap).
- No older case changed its expectation: every refund the harness had exercised was dated in its clock's current week. That is the
  gap this bug lived in.
- Body pin: the replay file's function equals migration 207's, line by line, outside the declarations, the age bound and the
  replay block.
