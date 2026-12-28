---
reviewed_at: 2026-12-28T20:18:08+05:30
staged_against: ff4fbfa5fac708efdaf147d3a7014b16cfdf52ba
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, function_exception_swallow, guard_without_its_mirror, fixture_hides_drift, doc_claims_vs_code]
findings_count: 4
verdict: accepted
---

# Code Review — lost-sets (OI-782), BASE ca785b90c, HEAD ff4fbfa5f

Verdict: no P1, no P2. The rule does what the plan says in the code I read. Four P3 findings. The live numbers of plan section 1 were not checked (no network).

## Finding 1 — P3 — guard_without_its_mirror
- **file:line:** lib/core/services/sync/sync_workout.dart:1315-1318 (the check), test/contracts/restored_log_keeps_its_sets_writer_to_reader_test.dart (all)
- **claim:** the placement "behind the stale re-key block" and the rule under `disable_exlog_restore_dedupe` are not pinned. Break 1: move the whole check in front of the re-key block (`if (keepSets && get(logId)==null && lacksItsSets(...)) { withoutSets++; continue; }`). Break 2: add `dedupe &&` to the check. Both stay green in the contract test (8 tests) and in `exlog_restore_u2_behavioral_test.dart` (17 tests).
- **verification:** both breaks applied in my own copy and run; "All tests passed" each, restored afterwards. The only test with a held log (`a log of this device is not touched`) holds it under the NEW key; no test holds a log under the OLD key (U2 stale key, same `workout_log_id`) while its sets do not come. With break 1 such a device would count a log it holds as left out, fire the event, and (when no set came at all) fail the part, the exact "failed for a device that lacks nothing" that the round-2 answer says is gone. The deleted-log test runs both restore rules but with no summary that lacks sets. The u2 test's new `addMissingSetRows` only fills sets when the table is EMPTY, so a test that names some sets never gets the rest.
- **suggested-fix:** one test: a row at the stale key (`workout_log_id` equal to the cloud's), sets not coming: the row is re-keyed, no event, no failure. One test with `disable_exlog_restore_dedupe` set and a log lacking sets: left out.
- **status:** closed, see Dispositions

## Finding 2 — P3 — doc_claims_vs_code (plan section 2 and review round 2, "comes with the next restore")
- **file:line:** docs/plans/lost-sets.md section 2 ("The next restore brings what is missing"), lib/core/services/sync_service.dart:4133-4166 (`_fetchAllRows`, `maxRows = 50000`)
- **claim:** "comes with the next restore" holds only while the set rows can arrive. Three ways they never do, each leaves the log out for good and, because some other set row came, with NO failure and the marks written: (a) the 50,000-row ceiling of `_fetchAllRows` on `workout_log_sets` (newest first, and set rows outnumber summaries, so the OLDEST logs lose their sets first; only the event `restore_row_ceiling_hit` is sent, then every start leaves them out again); (b) a log whose per-set push fails for good: the summary is upserted first (sync_workout.dart:691), the sets after (705) and the failure leaves the summary in the cloud; (c) a legacy summary pushed from the `sets_completed ?? set_number` shape with no `sets` list (sync_workout.dart:364-367 gives `set_number` above 1 and no set row). When it is the ONLY multi-set log of an account, the throw at 1362 also keeps `restore_exercise_logs` failed, so `own_logs_back_marks.dart` never writes the mark for that part and the Captain's Log and the Progress Review stay closed (`kOwnLogsParts`, line 46).
- **verification:** read; (a) needs more than 50,000 set rows (about 2,000 workouts), so no live account is near it; the plan's measure (71 multi-set summaries, none without set rows) covers (b) and (c) today but I cannot check the live numbers. Before the change the same logs were stored as wrong totals, so this is a trade, not a regression; but the plan says the opposite in section 2.
- **suggested-fix:** one sentence in section 2 and in the rules file naming these three, so the next reader does not take "left out" for "temporary". No code.
- **status:** closed, see Dispositions

## Finding 3 — P3 — writer_reader_drift (PR flag of a push while logs are left out)
- **file:line:** lib/core/services/sync/sync_workout.dart:573-660 (`_syncExerciseLogs`, flags from one snapshot of the local box), 1315-1318
- **claim:** the pushed `is_pr` is computed from the local box only. A left-out log is not in the box, so a lighter new set on the same lift can be pushed `is_pr: true` against a history the device does not hold. The cloud keeps it until the left-out log arrives: then the restore writes a row (`processed > 0`), marks the tracker dirty, the follow-up recomputes, and the payload fingerprint (it holds `is_pr`) differs, so it is pushed again. So the flag heals when the sets come, and stays wrong for good in the cases of finding 2. Before the change the totals row was in the box and counted in the rule (with wrong values), so this is not new in kind.
- **verification:** read only (code path through `prFlagsOf`, `exlogPayloadFingerprint`, `takeFollowUp`); I did not run a probe. Nothing is sent ABOUT a left-out log: no local row exists, `PendingExlogDeletes` and the push loop read the box.
- **suggested-fix:** none needed for the merge; say it in the plan's "What stays". 
- **status:** closed, see Dispositions

## Finding 4 — P3 — doc_claims_vs_code (documents)
- **file:line:** docs/plans/lost-sets.md section 2 ("358 live summaries of 9 accounts, every one with all its set rows") against section 1 and the diagnosis ("71 live summaries of 9 accounts have more than one set", "71 ... 0 without set rows"); docs/sot_registry.yaml concept `restored_log_keeps_its_sets` (`reader_manifest_complete: true`)
- **claim:** (a) two figures stand for "live summaries of 9 accounts" (358 and 71); 264 of the 358 are the collapsed rows of one account with `set_number` 1 and need no set row. The sentence that justifies "there is none" should cite the multi-set figure (71). I cannot check either live. (b) The registry says the reader manifest is complete but lists no reader of the new failure: `OwnLogsBackMarks.record` / `kOwnLogsParts['restore_exercise_logs']` (own_logs_back_marks.dart:46,69) and the follow-up tracker, which the plan names as consumers. (c) The diagnosis's `telemetry_op_types.success: [exlog_left_without_sets]` lists an event that reports a left-out log as a success op; the round-2 table says it was "listed as a failure" and corrected, here it is a "success" list, which is neither.
- **verification:** read all three files.
- **suggested-fix:** cite 71 in section 2; add the marks reader to the registry or set `reader_manifest_complete: false`; move the event to a neutral line.
- **status:** closed, see Dispositions

## Seat notes
E1 The check sits after the stale re-key and after the `get(logId)==null` test. What has run for a log that is then left out: the deleted/queued-delete skips, key and day, the `logMap`, the set join and its rank cut: all pure, no write, no counter, no index (addToExlogIndex is skipped by `continue`), no `processed++`. A stale row that is re-keyed makes `get(logId)` non-null, so the check is not reached: right, but unpinned (finding 1). No harm found.
E2 The throw (1362-1364) comes after `recordConfirmedAll` (fingerprints of the stored rows are kept, once), inside the inner try, so `finally` runs: `markDirty` only when something was written, `exit`, follow-up, event. The outer catch reports `restore_exercise_logs` once; `_reportSyncFailure` also counts `_passGaps` and notes the failure collector, so a push pass that overlaps the restore is not marked confirmed (as for any failed restore). The event is sent from the `finally`, once. Nothing lost, nothing done twice found. Break: the throw before `recordConfirmedAll` stays green (E5).
E3 The follow-up sends rows from the box only; a left-out log has none, so nothing about it is sent. Wrong `is_pr` while a log is missing: finding 3 (heals when the sets come).
E4 Round-2 answers, checked: stored-before-fail ✓ (code); one check behind "this device holds it" ✓ and tested; 17 breaks: the diagnosis's tally adds up (4+6+3+3+1) and the file has the 8 tests it names; "two live rows of one log cannot exist since migration 155" ✓ for live rows (trigger tombstones siblings), but the dedupe-off path has no test (finding 1); the fan-out and single-call tests exist and pass here (`launch_restore_tells_screens_behavioral_test`, `restore_honest_result_test`, 51 and 11 tests green), as do `exlog_restore_fingerprint_l1a3`, `exlog_migrator_keeps_restored_fingerprints`, `restore_legacy_paging`; "An empty read has only the second name" ✓ (no fetch failure is reported for an empty read). "Nothing tries again before the next start" ✓. The claim "runs at every cold start" I did not trace (restoring screen and heal were read only in part).
E5 Five breaks of my own, each applied, run on the contract test, put back (tree clean at the end): B1 `processed++` for a left-out log: GREEN. B2 a throw before `recordConfirmedAll`: GREEN. B3 `dedupe &&` in the check: GREEN (also on u2 test). B4 check moved before the stale re-key: GREEN (also on u2 test). B5 `exlogKeepSetsEnabled` returns false on error (box closed; the doc comment says "stays ON"): GREEN. All five stay green; B4 and B3 are finding 1; B1, B2, B5 are small: B1 only costs an extra follow-up pass, B2 costs one extra push of the stored rows, B5 is a fail-safe direction the comment promises and nothing tests.
E6 Documents: findings 2 and 4. Checked and fine: sot_registry line ranges (1076-1385 matches the function end, the +16 shifts of other entries match the diff), `1-9999` is the usual spelling (826 uses), the rules file row and the CLAUDE.md index line, naming_conventions row, bug class 2.218 (a row in SKILL.md placed between 2.215 and 2.217, order is already irregular there), OI-393 update (consistent with migration 155: a push of `set_number` 1 deletes the sets above it) and OI-782/OI-783 entries. The parity-test comments say the rule is off in those two files: yes, `disable_exlog_keep_sets` is put in their setUp.

## Dispositions (accepted by the author under the founder's delegation of 2026-12-16)
1 fixed: two tests (a row under its old key while no set comes; the older restore rules). 2 fixed in the plan: it says when a log never comes. 3 as with every history that is not whole, and it heals when the sets arrive; said in the plan. 4 fixed: the figures, the registry's reader. The event stays under `success` in the diagnosis: it is no failure, and the template has no third list.

## Tuning entry

- **2026-12-28** - blast-radius platform - 4 findings; 0 false_alarm; tuning: for a guard that is a check placed inside a loop, mutate its POSITION (before/after a neighbouring block) and its dependency on a second kill switch, not only the check itself; and for "left out until it comes", ask what makes it never come (ceiling, permanent push failure, legacy shape).

## Not done
- The live numbers of plan section 1 (264, 71, 358, 9 accounts): no network.
- No probe test for finding 3 (PR flag); read only.
- "Runs at every cold start" not traced to the screen.
- Only 13 of the 14 allowed test runs used; nothing in test/supabase, test/edge_functions, integration_test.
