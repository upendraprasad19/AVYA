---
reviewed_at: 2026-12-21T06:00:46+05:30
staged_against: 8f6b652bf
blast_radius: account
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror]
findings_count: 7
verdict: accepted
verdict_note: the seat reported no P0 and no P1; accepted by the author (not by the founder personally) under the founder's 2026-12-16 delegation, all seven findings terminal
---

# Code Review - 8f6b652bf (AS1c session changes, the store on the device, OI-717)

No P0 and no P1. The save is unchanged where the plan says so; the account-switch cases hold; 18 new mutants were run (15 red, 3 survived: one equivalent, two unpinned); they are in the report `as1cs/review_cr.md`.

## Finding 1 - P2 - writer_reader_drift
- **file:line:** docs/sot_registry.yaml:24183, :6091, :6143
- **claim:** three line cites of `train_provider.dart` that the author shifted are off by one: `2630-2835` (the save, `_persistCompletionWrites`; its last line `state = state.copyWith(isComplete: true, ...)` is now line 2836), `2998-3011` (`TemplatesNotifier.saveTemplate`; the method is lines 2999-3012) and `2974-2996` (`TemplatesNotifier.build`; the class line is 2975, the range ends at 2997). The cites were shifted through the hunks of an earlier state of the file and the file grew by one line before the final commit.
- **verification:** mapping every cite of the five changed files from `f728cc8bb` to `HEAD` by a line diff gives 96 old cites; all agree except these three (`sed -n 2975p lib/features/train/providers/train_provider.dart` is `class TemplatesNotifier`; `sed -n 2999p` is `Future<void> saveTemplate`). `dart run scripts/check_sot_registry_parity.dart` passes, so it does not catch an off-by-one.
- **suggested-fix:** set the three ranges to `2630-2836`, `2999-3012` and `2975-2997`.
- **status:** fixed (author) - the three ranges set; all 66 numbered cites of the five changed files re-derived from `f728cc8bb` through the diff hunks by a second script: 0 mismatches.

## Finding 2 - P3 - blast_radius_mismatch
- **file:line:** docs/plans/athlete-state-as1c-session-changes.md:156 (Build), docs/audit/closed_issues.md (OI-717 Outcome: "50 mutants ... every one red")
- **claim:** the mutation log kept as evidence (`as1cs/mutate.log`) lists 49 mutants and ends `DONE mutants=49 not_red=0`; `mutate.py` has 50 entries, the 50th (F08, the `write_failed` helper returning the entry unchanged) was added after the log was written and has no recorded result.
- **verification:** `grep -c "RED" mutate.log` is 49; `grep -n F08 mutate.py` finds it, `grep -l F08 *.log` finds nothing. This review ran the same mutation (CR-M19): red (`builders key, planned and final entries hold the facts exactly`).
- **suggested-fix:** re-run the driver once so the log carries all 50, or write "49 in the log plus F08 re-run" in the plan and the board entry.
- **status:** fixed (author) - the whole driver re-run on the fixed code in one log (`as1cs/mutate_final.log`: `DONE mutants=55 not_red=0`, F08 included); the plan and the OI-717 entry state that count.

## Finding 3 - P3 - blast_radius_mismatch
- **file:line:** docs/plans/athlete-state-as1c-session-changes.md:5
- **claim:** "Two review rounds ... (11 + 14 findings)" does not match the reports: round 1 has 12 (seat A) + 14 (seat B) findings and round 2 has 12.
- **verification:** `grep -cE "^R[0-9][AB]?-[0-9]+ \(P" review_r1_A.md review_r1_B.md review_r2.md` gives 12, 14, 12.
- **suggested-fix:** state the counts of the reports, or drop the numbers.
- **status:** fixed (author) - the plan states 12 + 14 findings in round 1 and 12 in round 2.

## Finding 4 - P3 - writer_reader_drift
- **file:line:** lib/features/train/services/session_changes.dart:200-215 (`withSession`)
- **claim:** when the stored value already holds two readable sessions with the same `id`, the replace branch fires for both (no `replaced` guard), so the result holds two copies of the new session. Not reachable from this writer; reachable once OI-718 restores sessions.
- **verification:** probe in the scratch copy: stored `[a, a]`, add `a` gives `sessions.length == 2`.
- **suggested-fix:** after the first match, drop later sessions with the same id (or keep the first only) and add a T1 case.
- **status:** fixed (author) - `withSession` drops a second stored copy of the added id; T1 `two stored copies of the added id become one`; mutant W16 red.

## Finding 5 - P3 - function_exception_swallow
- **file:line:** lib/features/train/services/session_changes.dart:176-194 (`readSessions`), :205 (`Map<String, dynamic>.from(e)`)
- **claim:** an entry whose Map has a non-String key passes `isReadableSession` but `Map<String, dynamic>.from` throws a `TypeError`; `readSessions` catches it for the WHOLE value and returns no sessions (one bad entry hides every good one, against the doc "an entry that is not readable is skipped"), and `withSession` throws, so the writer returns `session_changes_write_failed:_TypeError` for that day for good.
- **verification:** probe: stored `[{... 7: 1}, good]` gives `readSessions` length 0 and `withSession` throws `_TypeError`.
- **suggested-fix:** make `isReadableSession` require every key to be a String (or convert per entry inside its own try), add a T1 case; the cloud restore of OI-718 is the first way such a value can arrive.
- **status:** fixed (author) - `isReadableSession` needs String keys only, so such an entry is carried and hides nothing; the same fault at the top level (a non-String key made `withSession` throw) is closed too; T1 `a non-String key: ...`; mutants W17 and W18 red.

## Finding 6 - P3 - guard_without_its_mirror
- **file:line:** lib/features/train/services/session_changes.dart:118-124 (`storedVersionOf`), test/contracts/session_changes_writer_behavioral_test.dart (newer-version case)
- **claim:** the newer-version guard is pinned only for an int `v: 2`. Mutant CR-M2 (`v is int` instead of `v is num`) survives all four test files, so a stored `v: 2.0` (a JSON number can arrive as a double) being rewritten is unpinned. Mutant CR-M13 (`int.tryParse(setsText.trim())`) also survives: a padded `sets` text is unpinned (harmless: the app's own parse does not trim, so ' 3' stores null while 3 rows are shown).
- **verification:** `as1cs/cr_mut.log` and `cr_mut2.log`.
- **suggested-fix:** add `v: 2.0` and `v: 1.5` cases to T3 (and ' 3' to T1 if the null is intended).
- **status:** fixed (author) for the version: `v: 2.0` is in T1, mutant W15 red. false_alarm for the `sets` half: Dart's `int.tryParse` ignores surrounding white space, so ' 3 ' is stored as 3 (now asserted in T1), and CR-M13 is an equivalent mutant.

## Finding 7 - P3 - guard_without_its_mirror
- **file:line:** test/contracts/session_changes_walks_and_scans_test.dart ("only the writer and the save touch the store", "every ExerciseData constructor call")
- **claim:** both scans are substring or file-list scans: a reader that builds the key from pieces (`'session' + '_changes_'`) or calls `sessionChangesKey(` without importing the rule file by its literal path escapes the first; a new `ExerciseData(` in a third file escapes the second (only `train_provider.dart` and `swap_sheets.dart` are read; `grep` finds no other call today). No behavioural test catches either.
- **verification:** reading the scans; `grep -rnP "(?<![A-Za-z0-9_])ExerciseData\(" lib` outside those two files finds none.
- **suggested-fix:** also match `sessionChangesKey(` and `SessionChanges` identifiers in the first scan; derive the constructor scan over all of `lib/`.
- **status:** fixed (author) - the constructor scan walks every file of `lib/`; the store scan also matches `sessionChangesKey(` and `withSession(`. A key assembled from pieces cannot be seen by a text scan: stated beside the test.

## Founder triage notes
Triaged by the author, not by the founder personally, under the founder's 2026-12-16 delegation; the status line of each finding says what was done. The seat did not finish its mutant CR-M3 (the record on a lock of its own); the author did: T3 `the record waits for a markCompleted of the same day (one date lock)`, mutant W14 red.

## Tuning entry
- **2026-12-21** - blast-radius account - 7 findings; 0 false_alarm; tuning: none (the line-cite check by a diff of old and new lines found the three stale cites that the registry parity gate cannot see).
