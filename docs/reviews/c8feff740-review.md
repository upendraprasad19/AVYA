---
reviewed_at: 2026-12-24T15:58:00+05:30
staged_against: c8feff740
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, guard_without_its_mirror, asserted_fixture_value, blast_radius_mismatch, missing_input]
findings_count: 10
verdict: accepted
verdict_note: accepted by the author under the founder's delegation. 0 P0, 0 P1, 1 P2, 4 P3; the code is sound in every cell and mutant I tried; the findings are documents that say more than the diff does, and a parity claim wider than the two readers
---

# Code Review (B-pass) - AS6d-2, the app's half of the day the goal last changed (c8feff740, PR 643)

Read-only on the worktree; every test and mutant ran in my own copy of the tree. Dart tests ran through `capped_test.sh`, the one Deno test through `deno test`.

## Finding 1 - P2 - writer_reader_drift (documents state a server reader that is not in the diff)
- **file:line:** docs/sot_registry.yaml:24342 ("The server reads it in progress-review (goalChangeDay)") and :24374 ("read by progress-review (serverSafety)"); docs/architecture/athlete-state.md:81 ("The server reads the day in one place, the safety check of the Progress Review"); docs/audit/open_issues.md:4934 (OI-306: "the Progress Review's safety check reads the day").
- **claim:** at c8feff740 nothing on the server reads the column. `supabase/functions/progress-review/index.ts:52-65` (`serverSafety`) selects no `goal_changed_at` and calls `reviewSafetyFlags(profile, weighIns, today)` with no day; `grep -rn goalChangeDay supabase/functions` finds only the definition and its test. The plan (section 2, "Order") says the read is a later commit after the apply. The four statements are in the present tense, in the SoT registry (which the gates and the next reader trust) and on the board.
- **fix:** say "will read (the commit after the apply)" in all four places, or move those sentences into the commit that adds the read.

## Finding 2 - P3 - blast_radius_mismatch (a count in a nested CLAUDE.md that the diff made false)
- **file:line:** lib/features/profile/CLAUDE.md:43 ("read in exactly four product files (the service, the coach's goal switch, the snapshot reader, the switch of the calorie card)").
- **claim:** the same row now adds `goalStampPushEntry` / `mergeGoalStamp` behind the same flag, and the contract test lists SIX reading files (`goal_change_stamp_writer_to_reader_test.dart:459-474`: bootstrapper 1, sync_profile 2, snapshot 1, tool_dispatcher 1, burn_correction_flag 1, profile_write_service 1). Plan section 5 itself says "the flag's readers grow by two files".
- **fix:** "six product files" and name the two.

## Finding 3 - P3 - asserted_fixture_value (parity claim wider than the two readers)
- **file:line:** docs/architecture/coach-one-rule.md (`fn:progress-review` row: "read alike but for a text without a zone"); supabase/functions/_shared/testdata/capture_review_safety_fixture.ts `DAYS`.
- **claim:** I ran 47 texts through the app's `goalChangeDayKey` and the server's `goalChangeDay` (script in my copy). They differ on 13, none a zoneless text. Dart reads, JS says null: `...T18:30:00+05` (hour-only zone), `2026-12-31T23:59:60Z` and `...+00:00` (leap second, Dart gives 2027-01-01), `2026-12-24T25:00:00Z` (Dart 2026-12-25), `2026-13-01T10:00:00Z` (Dart 2027-01-01), `20261224T183000Z` (Dart 2026-12-25), `2026-12-24T18Z`, `...+24:00`, `...+99:99` (Dart 2026-12-20). JS reads, Dart says null: lower-case `2026-12-24t18:30:00z`, `Dec 24 2026 18:30:00 GMT`, `2026/12/24 18:30:00Z` (JS 2026-12-25). `...,5Z`: Dart reads, JS null. Postgres never writes any of these, so no user is hit; but the document states ONE difference and there are more, and the 15-row `days` list holds none of them, so the parity test cannot notice a change in either parser on them. Near-midnight IST, microseconds, `+05:30`, year 0001/9998/9999, a space for the T, upper-case Z: identical in both (no diff).
- **fix:** reword to "for the texts Postgres writes"; add a few of the above to `DAYS` as expected-null rows only if the Dart reader is hardened first (the Dart reader is the looser one), otherwise state them in the fixture's script.

## Finding 4 - P3 - guard_without_its_mirror (the sign-in flag is pinned by text only)
- **file:line:** lib/core/services/auth_session_bootstrapper.dart:911 (`goalStampOn: GoalChangeStampFlag.enabled`).
- **claim:** mutant 7 (`goalStampOn: true`) is noticed ONLY by the source pin in `goal_change_stamp_writer_to_reader_test.dart:472` (2 pins red); `bootstrapper_profile_merge_recompute_test` and the sync end-to-end test stay green, because they call `mergeCloudProfileWithTargets` directly with an argument. The plan-review record (docs/plan-reviews/as6d2-goal-stamp-sync.md) says the sign-in-flag mutant "has its test": it has a presence test, not a behavioural one. Repo rule 21 accepts presence for a call site that cannot be run, so this is a wording point on the record, not a gap in the rule.
- **fix:** say "a source pin" in the record, or drive `hydrateFromCloud` once with the flag off and a cloud stamp.

## Finding 5 - P3 - missing_input (a migration number cited before it exists)
- **file:line:** lib/core/services/sync/sync_profile.dart:278 ("migration 223"), docs/architecture/sync.md, docs/naming_conventions.md, docs/sot_registry.yaml, the plan.
- **claim:** `ls supabase/migrations` ends at 222; the file is a draft without a number, and the plan says the number comes from `mint_migration.sh` at the apply. If the mint gives another number, a code comment and four documents are wrong, and the comment edit that corrected "220" to "222" in the same hunk shows the class.
- **fix:** write "the migration `user_profile_goal_changed_at`" until it has a number, or renumber in the apply commit (state that in the plan's section 2).

## Notes that are not findings
- **B1 identity holds before the column exists.** OFF: the push entry is behind `if (GoalChangeStampFlag.enabled)`, and `nowWall()` sits inside it. Both merges call `mergeGoalStamp(..., stampOn: false)`: the key ends as `existing`'s word for word, or absent, which is what the old merge gave while the cloud row has no such column. After the column holds a stamp from another phone, an OFF phone no longer copies it (the old code did and the coach's snapshot would hand the raw text over); that is the purpose of the argument, and it is a difference from 4d11098d0 the plan states in section 5.
- **B4 settles.** The cloud's stamp can go BACK when a phone that has not reloaded pushes (the push has no "never earlier" guard); the phone that holds the later one pushes it again at its next push and the other takes it at its next start. On the web (dart2js) a 6-digit fraction is cut to milliseconds, so a web phone sends 456 microseconds less than a native phone's value; the two never compare as different on the web side and never cross a day. No loop that writes the profile at every start exists in any order I traced (see result lines).

## Checked and clean (reviewer evidence)
- The 50-cell table (five stored states x five incoming x goal same/changed, run on the real `withGoalChangeStamp`, `mergeGoalStamp` with the flag on and off): every cell equals the plan's section 3; no true day lost, none invented; `mergeGoalStamp` never changes a stamp's text unless the cloud's instant is later.
- Push: `goalStampPushEntry` sends `utcInstantStamp(at)` only, so no stored text can reach PostgREST in a form Postgres refuses; not sent: no stamp, not a string, empty, 10 characters or fewer, unreadable, year outside 1 to 9998 after `toUtc`, more than a day after now, no zone. `_syncUserProfile` is the only builder of the row from the stored profile; the other `user_profile` writers (`syncOnboardingToSupabase` and its replay, `updateSupabaseProfileField` for avatar and banner, rank, healer) use their own field lists.
- SQL draft: one nullable `timestamptz`, no default, `lock_timeout` as 222, rollback is a plain `DROP COLUMN`; `restore_bundle()` (219) selects `*` from the row and `restore-user-snapshot` does `select("*")`; no trigger or view on `user_profile` lists columns (only `trg_onboarding_required_fields`, migration 112).
- sot_registry: 49 of 49 shifted `line_range` / `line` entries checked by content (old start and end line text equals new start and end line text); 0 mismatch.

## Triage (the author, under the founder's delegation of 2026-12-16)
1. **Fixed by order.** The commit after the apply holds the server's read, so the four sentences are true in the merged state.
2. **Fixed.** `lib/features/profile/CLAUDE.md` says six files and names the two.
3. **Fixed.** The row of `coach-one-rule.md` and the plan say that texts neither the column nor the app writes can differ, with examples. The fixture keeps the texts that are written.
4. **Fixed in words.** The record says "pinned in the source by two tests". The flag itself is deleted by the next landing.
5. **Settled.** The number is 223, minted before and applied under it.

## Second seat (the commit with the server's read, and the merge of main)
Sound: 0 P0, 0 P1, 2 P2, 3 P3. Its own copy, the uncommitted change on top of e5dc8ae9d. The merge: nothing of either side lost, all 26 line ranges of `sync_service.dart` right; the ledger's hash, byte count and md5 are the file's; 48 columns.

6. **P2, fixed.** The new test did not notice the day cut one too early, or the UTC day for the IST day. A weigh-in of the day before and weights where it matters were added; both breaks are red now, as are one day too late, today three days off, the fourth argument dropped, the column not selected.
7. **P2, not so.** "The draft is still beside the migration" was the reviewer's copy: the commit renames it (`git ls-tree` of the commit holds no draft).
8. **P3, fixed.** This file's verdict.
9. **P3, fixed.** The plan's sentence that the server hands in no day.
10. **P3, fixed.** A goal changed today has its own test: steady loss stays flagged, because the two latest weigh-ins say it without the trend. Without that second path the test is red.

## Tuning entry
- **2026-12-24** - blast-radius platform - 10 findings in two seats; 1 false_alarm (a copy that kept a renamed file); tuning: none (an old/new parser comparison on a list of 47 texts found what a clean-fixture parity test cannot; the document-vs-diff check found four present-tense claims about a commit that is not there yet).

## Seat notes
**Result lines**
- B1 OK: flag OFF, push, both merges, the snapshot and the stored profile are byte-identical to 4d11098d0 while the cloud row has no `goal_changed_at`; no call runs before the flag except `nowWall()` and `mergeGoalStamp(stampOn:false)`, which only restate `existing`'s key; after another phone stored a stamp, an OFF phone drops it by design (note above). No key added to the push when OFF.
- B2 OK: no stored value makes the server refuse the row (the entry is re-formatted from the parsed instant); silently not sent: none, non-string, empty, <=10 characters, unreadable, outside years 1 to 9998, more than a day ahead, no zone. One place builds the row for `user_profile` from the stored profile; the other upserts use field lists of their own.
- B3 OK: 50 cells run, 0 differ from section 3. Known and documented: stored `none` + incoming unsound + no goal change keeps the unsound text in `withGoalChangeStamp` (rule 3) but the merge removes it; no writer can reach it.
- B4 OK with notes: A/B both on, one old or OFF, offline change, wrong clock within a day: converges to the later instant; cloud may step back for one push cycle; documented limit 1 (reload before push) is the only way a true day is lost.
- B5 FINDING 3: 13 of 47 texts differ, none the documented zoneless one; midnight IST, microseconds, `+05:30`, year 0001/9998/9999, space for T, upper-case Z agree. Set-aside of a day after today: both compare the IST day text with `>` at the caller's `today`; same rule; no caller on the app side yet.
- B6 OK: types, lock, comment, rollback fine; an old app after the column is unaffected (it neither sends nor strips it; it copies the cloud's stamp into its profile on restore, its writer never pushes it); no column list found in migrations or functions that would miss or break (see clean list). FINDING 5 on the number.
- B7: 12 mutants, all applied (one occurrence each), 11 caught by a behavioural or parity test, 1 by a source pin only. M1 `isAfter` -> `!isBefore` in `_laterStamp`: sync e2e 2 red, rule test 1 red. M2 delete the "keep existing word for word" branch of `mergeGoalStamp`: sync e2e 4 red, bootstrapper test 1 red. M3 drop the zone test in `goalStampPushEntry`: sync e2e 1 red. M4 drop the day-ahead test in `_soundInstantOf`: sync 2 red, rule 1 red. M5 remove the flag gate on the push: sync 1 red, rule 2 red (the OFF identity test stays green). M6 `stampOn: true` in `_restoreUserProfile`: sync 1 red, rule 2 red. M7 `goalStampOn: true` in the bootstrapper: only 2 source pins in the rule test red (Finding 4). M8 drop the "later instant" clause in `withGoalChangeStamp`: sync 1 red, rule 1 red. M9 `mergeGoalStamp` ignores `stampOn`: sync 1 red, bootstrapper 1 red. M10 Dart `> 0` -> `> 1000` in `reviewSafetyFlags`: parity 1 red. M11 TS `since > today` -> `since > "9999"`: Deno 1 red. M12 delete the `mergeGoalStamp` call in `_restoreUserProfile`: sync 4 red, rule 2 red. No mutant went unnoticed.
- B8: FINDING 1 (four present-tense server-read claims), FINDING 2 ("exactly four"), FINDING 3 (the parity sentence), FINDING 5; the plan-review record's "has its test" is Finding 4. The 49 `line_range` / `line` shifts of docs/sot_registry.yaml are all right (checked all 49, not ten). Other documents of the diff (plan, athlete-state rule row, sync.md, database-schema.md, naming, snapshot_contract, ship-dark row, blast_radius, OI-256 evidence about `_pushOwedFirst` carrying workouts and meals only and the reload coming before the push at `sync_service.dart:1565-1571`): no further false statement found.

**Not done**
- No run of the whole test folders, `flutter analyze`, the Deno suite beyond `review_safety_test.ts`, any gate script (`check_schema_column_refs`, sot gates) or CI.
- No device, no web build: the dart2js millisecond truncation (B4 note) is from the language's rule, not from a run.
- No live read of the database, so "no trigger or view lists the columns" is from the migration files and functions in the tree, not from `pg_trigger` / `pg_views`.
- B3 used one `now` (2026-12-24T10:00Z) and five fixed states; the exact-day-ahead boundary (a day, a day plus a second) was not re-run by me (the rule test covers it; M4 reddens it).
- The `reviewSafetyFlags` day-after-today rule was run only through the repo's own parity fixture and my two mutants, not with extra inputs.
