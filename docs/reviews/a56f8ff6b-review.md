---
reviewed_at: 2026-12-11T19:57:30+05:30
staged_against: a56f8ff6b
blast_radius: platform
reviewer: claude-sonnet-via-skill (four context-blind seats: A the function, B the device code, C test strength by mutation, D records)
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror, missing_input, asserted_fixture_value]
findings_count: 28
verdict: accepted
verdict_note: PR 501 (OI-674), committed diff origin/main...a56f8ff6b, CI green on that head before dispatch. Every finding is accepted and fixed on the branch, false_alarm with the reason, or pre-existing and listed for an OI. Triage by the author; the founder has not read this file.
---

# Code Review - a56f8ff6b (PR 501, streak freeze: the server decides)

No P0 or P1. No finding showed a wrong spend, credit or refund in the function.

## Seat A - the function (test/sql)

### Finding 1 - P2 - guard_without_its_mirror
- **file:line:** test/sql/streak_settle_draft.sql (step 4 refund loop; step 11 completions builder)
- **claim:** `to_timestamp` raises on a number outside timestamp range; `jsonb_typeof = 'number'` was the only guard. The refund loop revisits every ledger date on every call, so one bad `arranged_at_ms` in a day row wedges the account. Reproduced.
- **verification:** harness S42a, S42b, S42c; mutants m61, m62, m63
- **status:** accepted - fixed (a stamp outside 1970..2100 is no stamp)

### Finding 2 - P2 - guard_without_its_mirror
- **file:line:** test/sql/streak_settle_draft.sql (step 2 lapse clamp)
- **claim:** the lag guard counted a subscription row of any status, so a cancelled or refunded row with a future end date held the clamp back until then. Reproduced.
- **verification:** harness S43a, S43b, S43c; mutants m64, m65
- **status:** accepted - fixed (active / expired rows by their end, any row by its creation); plan 2.1 step 2 states it

### Finding 3 - P2 - asserted_fixture_value (harness gap)
- **claim:** the `v_changed` clauses for the stamp, the grant flag, the gap date and the ledger were unpinned (every case that changed them also changed the stock).
- **verification:** harness S44a to S44e; mutants m66 to m69
- **status:** accepted - fixed

### Finding 4 - P3 - asserted_fixture_value (harness gaps)
- **claim:** S25b used a day 363 back for "today - 365"; gap bounds, the gap's own Monday, `local_newer` as a string, refund for off / dropped, refund order and the pass-2 labels had no case; S23's "no row" check was a tautology.
- **verification:** harness S25b, S25c, S45a to S45c, S46a to S46c, S23; mutants m70 to m78
- **status:** accepted - fixed

### Finding 5 - P3 - blast_radius_mismatch
- **claim:** a full rollback (dropping the function) is unsafe once the device code has shipped; the switch is the rollback after that point.
- **status:** accepted - no code change; stated in the PR body and the apply steps

## Seat B - the device code (lib)

### Finding 6 - P2 - guard_without_its_mirror
- **file:line:** lib/core/services/streak_settle.dart request / _guardsPass; lib/core/services/streak_progress_service.dart refillIfNewWeek
- **claim:** no restore gate: a fresh device's empty-handed Monday call credits and stamps the new week; last week's miss, sent after the restore, is then unfundable. The plan had dropped the old path's wait.
- **verification:** test R1, R1b; mutants e02, e03
- **status:** accepted - fixed, then redesigned by finding 25. Changes plan step 1 of the run; the plan says why

### Finding 7 - P2 - guard_without_its_mirror (dropped once-only request)
- **file:line:** lib/core/services/streak_settle.dart request / _loop / resetForUser
- **claim:** a request raised for the next user while the previous user's call was out was folded into a run that ended without reading it.
- **verification:** test R2; mutants e04, e05, e06, e07
- **status:** accepted - fixed (generation counter)

### Finding 8 - P3 - guard_without_its_mirror
- **claim:** the adoption sink did not re-check the mode after the call returned.
- **verification:** test R3; mutants e08, e09
- **status:** accepted - fixed

### Finding 9 - P3 - guard_without_its_mirror
- **claim:** after 5 chained runs the stored digest said nothing was owed for dates never sent.
- **verification:** test R4; mutants e10 to e13
- **status:** accepted - fixed

### Finding 10 - P3 - unawaited_no_error_sink
- **claim:** a rejected state-write future was not caught.
- **status:** accepted - fixed (catchError); no test, a Hive put cannot be made to reject from a test

### Finding 11 - P3 - writer_reader_drift
- **claim:** the "a freeze was used" notice came only from this call's `spent_now`, so a spend whose answer was lost never showed.
- **verification:** test R6, R6b, R6c; mutants e14 to e19
- **status:** accepted - fixed (the notice follows the ledger)

### Finding 12 - P3 - function_exception_swallow
- **claim:** a failure's telemetry carried only the exception type. The seat also suggested treating a missing function as `disabled`.
- **status:** accepted for the detail (the PostgREST code is logged); false_alarm for the fall back: a missing function is a failure and never selects local spending (recorded decision, wire test W3). The PR is not merged before the migration is live

### Finding 13 - P3 - writer_reader_drift (registry)
- **claim:** three registry ranges wrong (resetFreezesAfterGap, compileDailySnapshot, _restoreSavedDietPlan).
- **status:** accepted - the first two fixed; the third starts one blank line early, carried over, left

### Finding 14 - P3 - efficiency
- **claim:** the tick moved on every ok answer; the walk runs three times per request.
- **verification:** test R9; mutants e20, e21, e22
- **status:** accepted for the tick; the walk count is unchanged (a year of rows, measured in ms; no evidence of jank)

### Finding 15 - P3 - note
- **claim:** a refund the cap holds back polls every 15 minutes until the week ends.
- **status:** false_alarm - bounded, by design (plan section 10)

## Seat C - test strength by mutation

### Finding 16 - P2 - asserted_fixture_value
- **claim:** 170 new single-point mutants against the first build's tests: 92 red, 76 survived, 2 not applied. No survivor was a product defect. Highest: the push and the candidates could fingerprint differently (K06), no pin on the Home wiring (H01, H02, HS01, HS02, SY01), a same-length ledger (P31).
- **verification:** group `B-pass seat C` and `B-pass owner change mid-write` in test/contracts/streak_settle_behavioral_test.dart; W1b, W2c, W5 in test/sync/streak_settle_wire_test.dart; test/contracts/streak_settle_wiring_test.dart. Each proven by its own mutant (table in the implementer's hand-back; two re-run by the coordinator: the StreakNotifier watch, the push fingerprint)
- **status:** accepted - fixed. Equivalent, with reasons: W07, D04, S37, S51, S65, S72, S74, W09, W12, W13, W17. Not reachable from a test: the old push's post-conflict retry in server mode (source-pinned)

### Finding 17 - P3 - asserted_fixture_value (vacuous lines)
- **claim:** D16 compared a constant with itself; "the list is bounded" compared a literal with a constant; the names test matched comments; `_sqlFile()` ignored a letter-suffixed migration number; W2 had no positive control.
- **status:** accepted - fixed

### Finding 18 - P3 - not telemetry-observable
- **claim:** S60 (one event per outcome change) has no test.
- **status:** false_alarm - a telemetry-only effect; no seam, and none added for it

## Seat D - records

### Finding 19 - P2 - writer_reader_drift (registry)
- **claim:** the resetFreezesAfterGap range covered 122 lines of new code; the settleRescueRefunds range covered the extracted rescueRefundsOwed.
- **status:** accepted - fixed (525-546, 151-201)

### Finding 20 - P2 - asserted_fixture_value
- **claim:** three documents said 88 harness checks; the file had 93.
- **status:** accepted - fixed (111 now)

### Finding 21 - P2 - asserted_fixture_value
- **file:line:** test/train/streak_anchor_test.dart
- **claim:** "no freeze consumed before onboarding" held in server mode whatever the anchor did.
- **verification:** the file selects the old path; test R10 pins the anchor for the candidates
- **status:** accepted - fixed

### Finding 22 - P3 - records
- **claim:** the diagnose doc stated the spending tab as fact while the OI left it open; the 2.203 index row was out of order; the names test and the wiring test were not cited in the registry; "68 files" was not reproducible.
- **status:** accepted - fixed (the tab is by elimination, said so in both; the count's grep is named)

### Finding 23 - P3 - writer_reader_drift (registry, PRE-EXISTING)
- **claim:** older ranges in sync_service.dart, workout_repository.dart and sync_workout.dart start mid-comment or mid-body; four prose cites in registry notes are stale.
- **status:** accepted in part - eight ranges in the files this change touches are re-cited to signature and closing brace (sync_service 1443, 2293-2517, 238-304, 3173-3225; workout_repository 403-436, 505-704, 742-790, 1860-1869). The sync_workout.dart mid-body ranges and the four prose cites are on main unchanged and are not this change's: for an OI on the founder's go (minting pushes a ref)

### Finding 24 - P3 - no finding
- **claim:** Edge Functions and integration tests: no caller of update_streak_progress, no reader that needs the two new columns.
- **status:** verified clean

## Delta round - the fix round itself (06dfd730a against a56f8ff6b, one fresh seat, read-only)

### Finding 25 - P2 - guard_without_its_mirror (the fix was worse for the mirror case)
- **file:line:** lib/core/services/streak_settle.dart _guardsPass / historyReady (as of 06dfd730a)
- **claim:** the restore gate of finding 6 stopped every call while the marker was unset, including what never needed device history: a new user who buys PRO in the first session got no grant until the next start; refunds, the lapse clamp and the gap reset stopped in any session whose restore did not settle; nothing re-asked.
- **verification:** tests R1, R1b, R1c, R1d; harness S47a to S47d, S21k; mutants m79 to m82, g01 to g06
- **status:** accepted - the fix was redesigned: the device always calls and sends `p_history_ready`; when false it names no day and the function judges none and gives no weekly credit, and still grants, clamps, refunds and resets a gap

### Finding 26 - P3 - dropped once-only request
- **claim:** an answer dropped after the server applied it left no owed marker.
- **status:** false_alarm after the redesign - the only same-session drop left is a mode change (the old bodies own the cache then); an owner or session change is a new session

### Finding 27 - P3 - writer_reader_drift
- **claim:** the ledger-difference notice of finding 11 would announce another device's spends on a long-lived second device.
- **verification:** tests R6, R6b, R6d; mutants g07 to g13
- **status:** accepted - replaced: only the dates of this device's own unanswered call are counted

### Finding 28 - P3 - records
- **claim:** the new capCandidates sat between settleCandidates and its doc comment.
- **status:** accepted - fixed

The delta seat checked and found nothing on: the stamp bound's boundaries, the subscription statuses actually written (active, expired, cancelled only), the generation counter's every post-await statement, a permanent retry loop on the run limit, the tick, the PostgrestException import.

## Founder triage notes

## Tuning entry
- **2026-12-11** - blast-radius platform - 28 findings; 4 false_alarm; tuning: none to the lenses. The delta seat on the fix round found the round's most important defect (a guard added for one finding stopped the mirror case), so a fix round that adds guards gets its own fresh seat, as lens 6 says. Two notes for the next author: a seat that mutates should be told the fix round's own mutants are owed too (three of the fix round's first-run survivors were found only because the author mutated the fixes), and the records seat's instruction to recompute every count from the files caught a count the author had copied from memory (88 for 93).
