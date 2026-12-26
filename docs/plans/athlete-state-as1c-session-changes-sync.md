# AS1c session changes: the cloud copy (OI-718)

**Status:** v3.1, CONVERGED; the founder's go given and the table applied 2026-12-21 (the confirming pass on v3: `converged`, no P0 to P2, four P3 notes folded here). **Branch / worktree:** `as1c-session-changes-sync` (base `main` `bbbe896cd`). **Programme:** Captain's Log (design `docs/superpowers/specs/2026-12-19-athlete-state-personalisation-design.md` §5 AS1c). **Tier:** L (schema and sync), blast radius platform. **Execution mode:** inline, one worktree.

**Founder answer OQ-AS1 (2026-12-20): YES.** What the user changed in a session survives a reinstall. The store on the device is OI-717 (merged, PR 585). This plan adds its table, its push and its restore, and nothing that reads the facts. Starting point: "Carried to the OI-718 plan" in `docs/plans/athlete-state-as1c-session-changes.md`; the table at the end of this plan answers each carried item.

## Facts (read 2026-12-21 at `bbbe896cd`)

- **F1 (the store).** `workoutBox['session_changes_<istdate>'] = {type, v: 1, sessions: [...]}`; shape and reads in `lib/features/train/services/session_changes.dart` (pure); one writer, `WorkoutWriteService.recordSessionChanges` (`workout_write_service.dart:800`), under the date lock with an owner check, refusing a newer `v`. It fires no sync today. The save calls it after `markCompleted` succeeded; `markCompleted` has already fired `syncWorkoutData()`, so the pass it started can read the box before the record is there.
- **F2 (the push fan-out).** `syncWorkoutData` (`sync/sync_workout.dart:30`) goes through `SyncCoalescer`: a trigger during a pass sets a dirty flag and one more pass runs. `syncWorkoutDataNow` (:44) awaits `_syncWorkoutTemplates`, then a `Future.wait` of five helpers. `weeklyFullSync` (`sync_service.dart:1602`) has its own helper list. `SyncRetryController` re-runs the sweep after an outage-shaped push failure whose op type starts with `upsert_`, `sync_` or `restore_sync_`.
- **F3 (the skip index).** Every push of a history row goes through `SyncSkipIndex.pushIfChanged` under a `SyncSkipDomain` (Gate G1). The enum carries index key, kill switch, op type and box; `clearAll` walks `values`, so a new entry is reset by the sync epoch and the sim reset without more code.
- **F4 (readiness, the precedent).** A table outside the single-call bundle: push `sync/sync_health.dart:74`, fetch :120, restore :132 (local wins), restore steps at `sync_service.dart:2106` (`restoreFromCloud`), :2435 (legacy step B) and :2670 (single-call step B, before its success return). Its read on the single-call path starts before the Edge Function call through `RestoreReadinessPrefetch` (`sync/restore_readiness_prefetch.dart`), because a serial read there cost 2.8 s on a measured walk. That class is generic: it takes the read and the callbacks.
- **F5 (paging).** `_fetchAllRows` (`sync_service.dart:3518`) pages by 1,000 with `orderBy` plus `tieBreak`; the last tie-break must be unique per user.
- **F6 (no-op updates).** Migration 149 puts Postgres' built-in `suppress_redundant_updates_trigger()` on 19 synced tables; migration 192's two tables use their own touch trigger because a launch pull reads `updated_at`. `test/contracts/sync_noop_trigger_tables_test.dart` fails until a new synced table is classified.
- **F7 (live, read-only, 2026-12-21).** `public.user_session_changes` does not exist. `user_schedule_weeks` references `public.users(id)` on delete cascade, and `public.users` references `auth.users(id)` on delete cascade, so account deletion removes the rows. Next migration number: 216.
- **F8 (gates before the apply).** `scripts/check_schema_column_refs.dart` fails on `.from('<table>')` when the table is not in `backups/live_schema_columns.json`. So the client push cannot be committed before the live apply. A migration file cannot be committed before its apply either (`supabase/migrations/CLAUDE.md`, the DRAFT rule).
- **F9 (size).** One session of 7 exercises is about 2 KB of JSON (planned about 75 bytes an entry, final about 200). 250 sessions a year is about 0.5 MB, one page of the restore read.
- **F10 (the streak marker).** `kStreakCriticalRestoreOpTypes` is an exact list; a failed `restore_session_changes` does not hold the streak marker open, which is right: the streak walk does not read this store.
- **F11 (where a restore can be retried).** `restoreFromCloud` has one caller, `_restoreIfNeeded` (`sync_service.dart:1918`), itself called only by `checkAndSync` (:1292), which the splash screen starts at a cold launch (`splash_screen.dart:333`) unless its late tail was skipped (12 s ceiling, unmounted, routed to a gate). `checkAndSync` itself cannot run under the unit harness (:1889), so a step that needs a test has its own seam (`restoreIfNeededForTest`). A failed restore op is reported and never run again: once the device holds a workout log, launches take the lightweight branch.
- **F12 (jsonb refuses some text).** Measured on Postgres 17.6: a string with U+0000, or with an unpaired surrogate, is refused. Dart's `jsonEncode` writes both as `\u` escapes.

## Design

### D1. The table (`supabase/migrations/216_user_session_changes.sql`, applied 2026-12-21 10:10 IST; reviewed as a draft under `test/sql/`)

One row per session, not per day: two devices that both trained on one day hold different ids, so their rows never overwrite each other.

```
CREATE TABLE public.user_session_changes (
  user_id       uuid        NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  id            uuid        NOT NULL,
  session_date  date        NOT NULL,
  shape_version smallint    NOT NULL,
  payload       jsonb       NOT NULL,
  created_at    timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, id),
  CONSTRAINT user_session_changes_shape_version_check CHECK (shape_version >= 1),
  CONSTRAINT user_session_changes_payload_check CHECK (
    jsonb_typeof(payload) = 'object'
    AND (payload->>'id') IS NOT DISTINCT FROM id::text),
  CONSTRAINT user_session_changes_payload_size_check CHECK (octet_length(payload::text) <= 65536)
);
```

- `payload` is the session map of OI-717 D1, verbatim. `session_date` is the date in the Hive key (it is not in the session). `shape_version` is the day value's `v`, which would otherwise be lost.
- `IS NOT DISTINCT FROM`: with `=`, a payload with no `id` gives NULL and a CHECK passes on NULL.
- `created_at` is the server's receipt time. The client never sends it. No `updated_at`: nothing reads one, and without it the built-in no-op trigger works.
- `trg_suppress_redundant_updates` BEFORE UPDATE with the built-in function (F6). The upsert is a plain `DO UPDATE`, not `ignoreDuplicates`: a local replacement of the same id would otherwise be recorded as sent while the cloud kept the old row.
- Row security on; own-row policies for select, insert and update to `authenticated`, each `(SELECT auth.uid()) = user_id` (update with USING and WITH CHECK); no delete policy. `REVOKE ALL` from PUBLIC, anon and authenticated, then `GRANT SELECT, INSERT, UPDATE` to authenticated: an allow-list, so MAINTAIN (Postgres 17, in the live default grants per migration 160) goes too.
- Four-tag header; the whole body in ONE `DO` block that starts with `SET LOCAL lock_timeout = '5s'` (the FK briefly locks `public.users`; the block keeps the cap however the file is applied, migration 203's rule). A plain `CREATE TABLE`: an existing table of this name is an error, never accepted, so the only self-check left is what the file does not decide itself, the privileges of anon and authenticated (all 8) under the project's default grants. The rollback is commented. The file name is `user_session_changes`; neither name nor text contains `rls` or the words security + definer (each rates the file catastrophic).
- No second index: every read filters on `user_id`, the primary key's first column.

### D2. The push

- `SyncSkipDomain.sessionChanges('sync_session_changes_payload_hash_index', 'disable_session_changes_hash_skip', 'upsert_session_changes', SyncSkipBox.workout)`; row key = the session id.
- `_syncSessionChanges(userId)` in `sync/sync_workout.dart`: over a snapshot of the keys that start with `kSessionChangesPrefix`, take the date (must match `yyyy-MM-dd`), skip a value that is not version 1, and for each session of `readSessions` build the row with the pure `sessionChangesRow(userId:, istDate:, session:)` (new, in `session_changes.dart`) and upsert it (`onConflict: 'user_id,id'`) inside `pushIfChanged`, fingerprint of that row. `commit(liveKeys:)` at the end.
- **Text and size.** In the pushed COPY, `sessionChangesRow` replaces U+0000 and every unpaired surrogate, in keys and strings, by U+FFFD (checked by code unit on the strings, never on the encoded text): `jsonb` refuses them (F12), the session would fail on every pass, and a name with one odd character is worth more than no session. The fingerprint is of the pushed row, so this never loops. (Session keys are fixed names, so no two keys can become equal.) It returns a refusal reason instead of a row, and nothing is sent, when the id is not a lower-case uuid (`id`), the date is not a real `yyyy-MM-dd` (`date`, one shared check with the restore), encoding throws or a number is not finite or prints with an exponent (`encode`: `jsonb` prints 5e-324 as 333 bytes; the store holds integers only) or the encoded session is over 32,000 bytes (`size`, over 100 exercises; `jsonb::text` adds at most one space per separator, so at most half again, under the server's 65,536). The event `session_changes_not_pushed` with the reason is logged once per session id per app run; the row stays on the device.
- The upsert has no `.select()`: an identical re-send returns no rows (the no-op trigger).
- Fan-out: one more entry in the `Future.wait` of `syncWorkoutDataNow` and of `weeklyFullSync` (`sync_session_changes`), plus `pushSessionChangesForSyncDomain()`.
- `recordSessionChanges` fires `unawaited(SyncService.instance.syncWorkoutData())` after its put (F1, F2): the pass in flight gets one trailing pass.

### D3. The restore: owed until it succeeded once

Round 1 showed that a failed read would never be tried again (B-4), and that a kill switch set during the one restore would skip it for good (A-7). Round 2 showed that a call inside the sign-in restore buys little (nothing reads the store yet) and reaches into eight test files and three pinned code blocks (C-2, C-3, C-7). So the restore is ONE op with ONE call site, OWED until it has succeeded:

- **Marker** `workoutBox['cloud_restored_session_changes'] = 1`, the shape version it restored (`kSessionChangesVersion`), in the per-user box, so a sign-out or an account switch takes it away with the data. Absent, or lower than this build's version, means owed: a later build that reads version 2 rows restores once more (C-6).
- `restoreSessionChangesIfOwed(userId)` (`@visibleForTesting` name, as `restoreIfNeededForTest`): returns at once when the marker is current, the switch of D4 is on or the simulation runs; else `ensureFreshToken()`, read, merge, and set the marker only when the read completed, no day failed, and the owner is still `userId` (checked right before the put, no await between). A newer-version day and skipped rows count as done.
- **The call site:** `checkAndSync`, right after `_restoreIfNeeded`, through `_safeRestoreOp('session_changes', ...)`, UNAWAITED: a slow or failing read must not hold back the sweep, the onboarding replay or the snapshot at every launch (C-1). A reinstalled device therefore has its sessions at its next launch after the sign-in, a failed read is tried at each launch, and a device that updates to this build restores once. A new account pays one empty read, once.
- An expired token cannot read as "no rows": anon has no privilege on the table, so the answer is an error and the marker stays unset.
- `_fetchSessionChangesRows(userId)`: `_fetchAllRows('user_session_changes', userId, orderBy: 'session_date', tieBreak: ['id'])`, no `since`. (`disable_restore_paging_fix` drops the tie-break, as for every table; harmless under 1,000 rows.)
- Rows are validated by the pure `restoredSessionOf(row)` (`shape_version` is 1, `session_date` is a real `yyyy-MM-dd`, `payload` is a readable session whose `id` equals the row's) and grouped by that date STRING. A row that fails is skipped; one event `session_changes_restore_skipped` with the count. Skipped rows do not keep the restore owed.
- **Second writer** `WorkoutWriteService.mergeRestoredSessionChanges({istDate, sessions, expectedOwner})`: the date lock of that day, the owner check, the newer-version refusal (which counts as merged: a later build owns that day). It takes the IST date as a string and never a `DateTime`: a parsed date turned back with `istDateStr` is the day before on a device ahead of IST (A-2). It stores the pure `withRestoredSessions(stored, incoming)`:
  - a session whose id the device holds is left exactly as it is;
  - an absent one is added, newest first, only while the day holds fewer than 10: **a restore never evicts a session the device holds** (A-3; it may be unsent). Two incoming rows of one id add one (D-1);
  - no put when nothing was added. It returns the ids it added. It fires no sync.
- The fingerprints of the ADDED sessions only are recorded with `SyncSkipIndex.recordConfirmedAll`, from the stored session through the same `sessionChangesRow`; their content is the cloud's. A held session is never recorded, so one that differs from the cloud is pushed (B-3, A-1). Not when the hash-skip switch is on; a throw is reported and costs extra pushes. A push pass that commits during the restore can drop fresh fingerprints: one extra push of an identical row, which the server drops.
- Cloud rows beyond the 10 of a day stay in the cloud. No delete is sent.
- Failure: `_reportSyncFailure(opType: 'restore_session_changes')`, never thrown.
- `pushSessionChangesForSyncDomain()` (the public push entry every synced table has, used by its tests) and a no-argument `restoreSessionChangesForSyncDomain()` (opens the session, then runs the owed op) are called by `WorkoutsSyncDomain`, like their siblings. It is dormant today; without them, flipping its flag would silently drop this table (A-11).
- No Edge Function change and no bundle `schema_version` change.

### D4. The kill switch

`disable_session_changes_sync` (configBox, `SyncFlags.sessionChangesSyncEnabled`, a throwing read keeps it ON): stops the push and the restore. The store on the device is unaffected, and switching it back off restores at the next launch (the marker is still absent). Default ON, as for the other synced tables: nothing in the app reads the data yet, so a wrong copy shows nowhere. The switch is on the device, so it cannot stop an installed build from the server; before launch that is acceptable.

### D5. Simulation reset

`SimulationService.clearJourneyLocalState` adds `session_changes_` to its `workoutBox` prefixes, so a re-drive does not push the previous journey's sessions.

### D6. Limits, stated

- After a reinstall the sessions come back at the next app launch, not during the sign-in. A step that shows them right after a sign-in (AS5, AS6) can call the same op there.
- A second device that stays signed in does not receive the first device's sessions until it restores, exactly like readiness and the workout logs.
- Every push pass computes the fingerprint of every stored session, as the exercise logs do.
- A session that is deleted or edited has no path: the app has none (OI-717 D6).
- The restore reads the whole history (F9). When a reader with a window exists (AS5, AS6) it can bound this read.
- `shape_version` 2 rows are skipped by this build and never overwritten by it. A version 2 that adds DAY-level fields has no column for them; it brings its own.

## Tests (first, red before the code)

Files: `test/features/train/session_changes_test.dart` (pure additions), new `test/sync/session_changes_sync_test.dart` (the stub-server harness), new `test/contracts/sync_session_changes_payload_hash_index_writer_to_reader_test.dart`, new `test/contracts/user_session_changes_migration_test.dart`, new `test/sql/user_session_changes_local.sh`, and the pins in T9.

- **T1 pure.** `sessionChangesRow` (exact keys, no `created_at`; the date; each refusal: a non-uuid id, an upper-case id, 2026-02-30, an unencodable value, 5e-324, NaN, one byte over the size; accepted: exactly the size, an emoji, a literal backslash-u0000 text unchanged; U+0000, a lone high and a lone low surrogate, in a value and in a key, become U+FFFD and the stored session is not touched). `restoredSessionOf` (wrong version, wrong id, no id, payload not a map, unreadable payload, an impossible date). `withRestoredSessions` (adds absent; a held session with other content is untouched; two incoming of one id; a full day adds nothing; 8 held and 5 incoming adds the newest 2; an unreadable local entry is carried; nothing added returns the value unchanged).
- **T2 push.** `expectSkipContract` for the domain (push, skip, edit, retry, switch), live-schema keys only, `on_conflict=user_id,id` on the request; `weeklyFullSync` itself, run, pushes a session; two sessions of one day are two rows; a version 2 day sends nothing; an unsendable session is reported once and its neighbour is sent.
- **T3 trigger.** `recordSessionChanges` with the real sync fires a pass that sends the new row, also when a pass was already running (the first request is held). This replaces OI-717's "fires no sync" test.
- **T4 round trip.** Push from box A, serve the captured rows to an empty box B: the stored values are equal, and the next pass from B sends nothing.
- **T5 the restore is owed.** Through the op itself: owed, it brings the sessions back and sets the marker; current, it sends no read; a lower marker version restores again; a failed read, a day that failed, or an owner change during the read leaves the marker unset, and the next run restores; a newer-version day and skipped rows set it; the kill switch leaves it owed. The one call site is pinned in the source: after `_restoreIfNeeded`, unawaited, wrapped.
- **T6 merge under the lock.** A record made while the merge waits is kept; an owner change before the merge writes nothing; a newer local version is untouched; a held session that differs from the cloud is pushed by the next pass; the day key is the row's date string. More than 1,000 rows are read once each, in a stable order (`restore_legacy_paging_behavioral_test`).
- **T7 bad rows.** One malformed row, one version 2 row and one good row: the good one lands, one event says 2.
- **T8 kill switch.** On: no write, no read on any path, the record still stored.
- **T9 pins that move.** `sync_fanout_contract_test` (seven helpers), `sync_template_before_schedule_order_test`, `sync_skip_index_test`, `sync_retry_controller_test`, `restore_completeness_test` (the owed op and its call site), `sync_service_public_api_snapshot_test` (the new public methods), `sync_write_structure_lib_test` (29 tables), `sync_noop_trigger_tables_test` (a new class: the built-in trigger from its own migration), `session_changes_walks_and_scans_test` (the scan is split: the store's own functions and prefix only in the writer, the save and `sync/sync_workout.dart`; the words `session_changes` also in `sync_skip_index`, `sync_flags`, `sync_service`, `simulation_service` and the sync domain file, listed by name), the sim reset test, a store-key test for D5.
- **T10 migration.** Source pins that read the draft or the numbered file, exactly one of which exists (FK target, primary key, `IS NOT DISTINCT FROM`, no delete policy) and the local docker rehearsal: apply once with no transaction around it; a second apply is refused; it gives up on a held lock after 5 s and leaves nothing; as user 1 insert, re-send (row unchanged), replace; user 2 sees and writes nothing of user 1's; anon refused; authenticated cannot delete or truncate; each check refuses its bad row; deleting the user removes the rows.

**Mutants (each applied, confirmed, run, one log):** client: the owner check, the lock and the version refusal of the second writer; a held session overwritten; the never-evict rule; newest first inverted; the id, version and date checks of `restoredSessionOf`; each refusal and each replacement of `sessionChangesRow`; `liveKeys`; the recording removed, and recording held ids too; `tieBreak` removed; `onConflict` changed; each of the two push fan-out entries and the restore call site removed, awaited; the marker set on failure, never set, set without the owner check; the sync fire removed; each leg of the kill switch; D5. SQL: each policy, each revoke, each check (including `=` for `IS NOT DISTINCT FROM`), the cascade, the trigger.

## Sequence

1. Plan review round 1 (done). The draft SQL and its rehearsal are written (`test/sql/user_session_changes_local.sh`: 23 mutants, all red).
2. Plan review round 2, and a separate code review of the draft SQL (an applied file cannot be changed, B-5): accepted, six P3, all answered in the draft; the same seat re-reads the changed file.
3. Commit 1 (docs, draft SQL, rehearsal script): this plan, the OI-310 line, OI-722 (a CI finding from the previous landing; it has no other branch).
4. The founder's go for the live apply, in plain words. Then: reserve the number, copy the draft (`cmp`), rehearse the file, apply, verify read-only, commit file + ledger entry + schema snapshot together, delete the draft. The table is empty and unused until step 6 lands.
5. Tests, then the client code (F8 is why it comes after 4); mutants; the wide local run; gates.
6. PR, `land_pr --ci-only`, code review of the whole, fixes, land.

## Registry and docs

SoT: `session_changes_store` gains the second writer, the push reader, cloud, sync and restore methods; new concept `sync_session_changes_payload_hash_index`. `docs/naming_conventions.md` (key row, table, switches, events), `docs/architecture/sync.md`, `docs/architecture/database.md`, `docs/architecture/athlete-state.md`, `lib/core/services/CLAUDE.md`, `lib/features/train/CLAUDE.md` where they say "device-only". `docs/audit/open_issues.md`: OI-718 closed and archived; OI-310's "Blocked on" line corrected (its code half shipped in PR 119; what remains there is the founder's). The context budget re-measured.

## Rollback

Client: `disable_session_changes_sync`, or revert the merge. Server: `DROP TABLE public.user_session_changes;` as a new numbered migration with its ledger entry and schema snapshot, never an edit of the applied file, once no installed build pushes to it (before that, pushes fail and are reported, the device keeps its store).

## Carried items, answered

| Carried | Where |
|---|---|
| Key, FK, cascade | D1 |
| Row security, checks, size cap with a client behaviour | D1, D2 |
| Touch trigger or `ignoreDuplicates` | D1: neither; the built-in no-op trigger |
| Migration conventions, draft process | D1, Sequence |
| Skip domain, both fan-outs, pinned tests | D2, T9 |
| Sync fired after the record | D2, T3 |
| Restore on every path, second writer, lock, validation, skip index | D3 (one owed op), T4 to T7 |
| `kNotSweptOpTypes` | not needed: the forcing test exempts `restore_*` reads, as for readiness (A-10) |
| Completeness test, cap after a restore | D3, T1, T9 |
| `*ForSyncDomain`, no bundle change | D2, D3 |
| Gate G1, Gate 42, budget | D2, Registry |
| A token-change reset never loses a recorded session | the record is in Hive before any sync; the restore only adds (D3) |
| Kill switch | D4 |
| OI-310 | Registry and docs |
| Founder's go | Sequence 3 |

## Review log

**Round 1 (2026-12-21, two context-blind seats on v1; reports in the session scratchpad `as1cy/review_r1_A.md`, `review_r1_B.md`).** Both `needs-changes`, no P0, no P1. All facts confirmed.

| Finding | Answer in v2 |
|---|---|
| A-1 / B-3 (P2) fingerprints of held sessions hide a difference | only ADDED sessions are recorded |
| A-2 (P2) a `DateTime` puts a restored day on the wrong key | the second writer takes the IST string |
| A-3 (P2) a restore into a full day evicts a held session | never evicts |
| A-5 (P2) pins not named | T9 |
| A-6 (P2) paging, `on_conflict`, `weeklyFullSync` untested | T2, T6, mutants |
| B-1 (P2) MAINTAIN kept | allow-list grant; the self-check covers 8 privileges |
| B-2 / A-9 (P2) text jsonb refuses; the size margin argued | F12; refusal reasons; the exact upper bound |
| B-4 / A-7 (P2) a failed restore is never repaired | D3 rewritten: owed until it succeeded |
| B-5 (P2) SQL reviewed after its apply | Sequence 2 |
| A-4 (P3) concurrent commit | stated in D3 |
| A-8 (P3) one id under two dates | not reachable: an id is minted per session and saved once; a cloud row has one date. No change |
| A-10 (P3) `kNotSweptOpTypes` | dropped |
| A-11 (P3) domain forwarders unwired; per-pass cost | wired; cost stated in D6 |
| B-6, B-7, B-8, B-9 (P3) | D1, T10, D4 + Rollback, D6 |
| B minor: OI-722 in commit 1 | named in Sequence 3 |

**Round 2 (2026-12-21, one fresh seat on v2, `as1cy/review_r2.md`).** `needs-changes`, no P0, no P1; every round 1 answer confirmed, two of them incomplete.

| Finding | Answer in v3 |
|---|---|
| C-1 (P2) the owed read, awaited, could hold back every launch | unawaited; `ensureFreshToken` first |
| C-2, C-3, C-7.1 (P2) the sign-in call site: no handle for tests, three pinned blocks, little gain | removed; limit stated in D6 |
| C-4 (P3) Gate 21 needs the name `restoreSessionChanges...` | kept |
| C-5 (P2) the text refusal had no algorithm and dropped a session | replaced by U+FFFD in the pushed copy; `date` and `encode` refusals |
| C-6 (P3) marker version, missing marker tests | D3, T5 |
| C-7.2 the domain wiring can wait | kept: two lines, and the flag flip would otherwise lose the table without a sign |
| C-7.3 the exact size bound | a flat 32,000 bytes |
| C-7.4 a narrower sync after the record | kept as the established pattern (its own "optional") |
| C-9 (P3) F11 | corrected |

**Confirming pass (2026-12-21, the round 2 seat on v3, `as1cy/review_r3.md`).** `converged`: C-1 to C-9 closed, no new false sentence, no risk to existing data or the launch path. Four P3 notes folded into v3.1.

**Code review of the draft SQL (2026-12-21, one seat, `as1cy/review_sql.md`): `accepted`, no P0 to P2, six P3.** F1 (a look-alike table would pass the self-check), F2 (the lock cap outside a transaction) and F5 (the self-check text depended on `search_path`): the file is now one block with a plain `CREATE TABLE`, and the text comparisons are gone. F3 (exponent-form numbers break the size bound): part of the `encode` refusal in D2. F4 (`.select()` after the upsert): D2. F6 (missing mutants): trigger timing, the default and the lock cap added. **Delta review of the changed file (`as1cy/review_sql_delta.md`): `accepted`**, F1, F2 and F5 closed, two P3: G1 (the flat limit alone does not close F3) and G2 (a comment), both fixed.

**Code review of the client (2026-12-21, two seats on `fbefbb935`; findings and answers in `docs/reviews/fbefbb935-review.md`).** No P0 and no path that loses a record or mixes two accounts. What changed after it:

- The restore's owner check also compares `HiveUserSession.sessionOpenGeneration`, so a switch to another account and back during a read of several pages leaves the restore owed.
- The push checks the account before each read of the box: after a refused write the pass is not aborted, and the box of the previous account is closed.
- `_isRealDay` refuses year 0, which a Postgres `date` cannot hold.
- `weeklyFullSync` takes its user from `_liveUserId` (in production the same value as before), which the plan had not named.
- New tests for guarantees that had none: the Hive half of the owner check, the token refresh before the read, the kill switch when its read throws, the day as a string, the shape of the date, no write when nothing was added, the wired sync domain, and a count of the store's mentions per file.
