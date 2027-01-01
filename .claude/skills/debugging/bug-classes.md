# Debugging skill - bug-class bodies (moved verbatim from SKILL.md section 2)

Full `### 2.N` entries, in their original file order (NOT numeric order: grep the id, never read the last entry for the maximum).
Open this file on demand and grep the id (`grep -n "^### 2.53 " bug-classes.md`, with the trailing space so a prefix such as 2.13 does not also match 2.130-2.133); the index table in
`SKILL.md` lists every id with its one-line trigger. **Append new bug classes HERE** and add one
row to the SKILL.md index in the same commit.

## Numbering (read before citing or adding a class)

Ids are UNIQUE and gated by `scripts/check_bug_class_numbers_unique.dart` (pre-commit and CI; OI-167). Next free id:
`dart run scripts/check_bug_class_numbers_unique.dart --next` (on some toolchains `dart run` prints a build banner first: the id is the LAST line of stdout; no Dart: the highest number from
`grep -oE "^### 2\.[0-9]+" bug-classes.md | grep -oE "[0-9]+$" | sort -n | tail -1`, plus one).

Parsing notes for the gate: a class heading must start at column 0 (`### 2.N Title`); a line that starts with up to three spaces, one to six `#` and a number like `2.5` is read as a heading that did not parse, so do not start a prose line that way; a code fence must be closed; a heading or row inside an HTML comment still counts.

**Legacy map.** Until 2026-10-25 nine ids named two classes each. The class in the "kept" column still has the id; the class in the
"moved" column got a new id (its heading and index row end with `(was 2.N; renumbered 2026-10-25)`).

| old id | kept (same id) | moved (new id) |
|---|---|---|
| 2.36 | a `DROP` + `CREATE` on a SECURITY DEFINER function resets its ACL | PostgREST builder is a thenable with no `.catch()` -> 2.125 |
| 2.37 | platform-only native init unguarded by `kIsWeb` | a positive grep cannot see a defect in an ARGUMENT -> 2.126 |
| 2.38 | cross-user read need vs own-only RLS | verify one layer FURTHER than the layer you are looking at -> 2.127 |
| 2.39 | a mutation set built only from "delete the protection" is half a proof | native-only plugin reachable on web -> 2.128 |
| 2.40 | fabricated default persisted into a field a different path consumes | mutation-proving runs in the SHARED worktree -> 2.129 |
| 2.41 | the mutation was ABSORBED | cross-migration NOT-NULL writer drift -> 2.130 |
| 2.53 | a MIRROR harness stops modelling production | the Nth fix to one file, each a WIDER GUESS -> 2.131 |
| 2.54 | a mutation test that passes in BOTH arms proved nothing | an invariant GREEN while the thing it protects is broken -> 2.132 |
| 2.55 | your own "quick checks" are load | a deliberately SCOPED capability wired to an UNSCOPED surface -> 2.133 |

A citation of one of these nine ids in a record this change did not rewrite (a review, a plan review, a closure ledger, the frozen
tuning archive, or any document written before 2026-10-25) may mean either class: read the sentence, then use the dates.
- **2.36-2.41:** the six June 2026 classes (2.36 PostgREST thenable, 2.37 web boot, 2.38 cross-user RLS, 2.39 native plugin on web,
  2.40 fabricated default, 2.41 cross-migration NOT NULL) existed alone until 2026-08-21, so a record dated before 2026-08-21 means
  the June class. Today those are 2.125, 2.37, 2.38, 2.128, 2.40 and 2.130.
- **2.53-2.55:** the 2026-08-27 classes (2.53 Nth fix, 2.54 both arms, 2.55 quick checks) existed alone until 2026-08-28. Today those
  are 2.131, 2.54 and 2.55.
- `docs/diagnoses/2026-06-13-referral-rls-context-d2b9e6.md:80` cites "2.36 (FunctionException not unpacked -> masked errors)", a title
  that matches neither class; dated June 2026 it means the June class, now 2.125.
- `docs/plan-reviews/oi126-training-day-predicate.md:26` cites "debugging skill §2.37 class" in a sentence about wiring no test observed: that is the positive-grep class, now 2.126.
- The OI-89 records of 2026-08-28 (`docs/plan-reviews/oi89-bodyweight-floor.md`, `docs/audit/oi89-bodyweight-floor.closure.yaml`) cite
  "§2.53 and §2.54" and mean the 2026-08-28 pair: 2.53 (kept) and 2.54 (now 2.132).

### 2.1 Writer/reader field drift
- **Telltale:** "Saved but doesn't appear" / "Receipt shows 0 sets" / "AI snapshot misses meals." Hive write path uses field name A; consumer reads field name B (or same name with different semantic — e.g. cumulative-vs-first-set).
- **Root-cause shape:** WriteService rewrite renames field; some consumers updated, others linger on legacy name. OR: field semantics change (per-set → sum) without renaming, so type checks pass but values lie.
- **Fix pattern:** Dual-name reader (`map['new'] ?? map['legacy']`); contract test in `test/contracts/<x>_write_to_read_contract_test.dart` pinning SEMANTICS not just presence; sweep all consumers in same PR.
- **Prior incidents:** Tests #6, #7, #8 (`project_apk_test_8_batch.md`), #12 Theme E (`project_apk_test_12_batch.md`), #15.3 Bugs 1/6/7 (`project_apk_test_15_3_batch.md`). 10th instance landed 2026-05-22 (`project_apk_test_16_2_batch.md`) — graduation `totalSets=0` reader filtered by `log['type'] == 'exercise_log'` (writer never sets `type`) AND read `log['sets_completed']` (canonical writer field is `set_number`). Closes-diagnose 89d56c. See `feedback_writer_reader_field_drift_recurring.md`.
- **Durable mitigation landed in 10th instance batch:** Gate 19 (`scripts/check_hive_map_field_drift.dart`) — for each canonical Hive prefix (`exlog_`, `nlog_`, `schedule_`, `wlog_`), maintains an expected EMIT field set and scans all readers for `['field']` accesses that walk the prefix. Drift candidates not in the EMIT set hard-fail the gate (with `backups/gate19_drift_baseline.txt` grandfathering existing patterns). NEW occurrences caught at pre-commit. The 11th instance — if it happens — will fail the gate before merge.

### 2.2 IST date-key drift
- **Telltale:** Counter resets at midnight UTC instead of midnight IST; receipt for May 5 contains May 4 exercises; row written under "today" appears under "yesterday" between IST 00:00–05:30. Double-shift variant: a row logged from 18:30 IST on appears under TOMORROW, on an IST phone too.
- **Root-cause shape:** Code uses `DateTime.now().toIso8601String().substring(0, 10)` (UTC) or `date.year/.month/.day` (local) instead of `istDateStr(date)`. OR: double-shift by passing `istNow()` (or a value derived from it) into `istDateStr` / `istDateOf` / `istMidnight` or into a WriteService `date:` argument (which calls `istDateStr` itself). `istNow()` is UTC-FLAGGED (instant + 5:30), so `toUtc()` is a no-op and the shift doubles on EVERY host zone, not only off-IST devices.
- **Fix pattern:** Route every date-key helper through `lib/core/utils/ist_date.dart` (client) or `supabase/functions/_shared/ist_date.ts` (Edge). Pass the wall instant (`nowWall()`, or `DateTime.now()`) to `istDateStr` / a WriteService — never `istNow()`; read `istNow()` only for its components. Contract test pins the clock at 18:31 and 23:59 IST and runs under TZ=Asia/Kolkata AND TZ=UTC.
- **Prior incidents:** Test #11 B1+B2+M3 (`project_apk_test_11_batch.md`), Test #11.1 (istDateStr double-shift), Test #12 Task A-1 `formatDateKey` UTC bug (`project_apk_test_12_batch.md`), fe579a (ai_coach_repository `istDateStr(istNow())`), 4f9b2e / OI-494 (food-search `logFood` passed `istNow()` into `logMeal`; coach snapshot week window + step history). See `feedback_use_ist_throughout.md`, `feedback_ist_sweep_gap.md`.
- **Guard (4f9b2e):** `test/contracts/ist_now_double_shift_behavioral_test.dart` test D fails on any `istNow` token in `lib/` outside `ist_date.dart` (calls, tear-offs, prefixed calls), with comments stripped by a string-aware scanner that D0 pins. It was a per-file count first; a count cannot tell a safe use from an unsafe one in the same file, so every use was moved (timestamps: `nowWall().toUtc()`) and the allowlist is empty. Red flag in review: any `istNow()` that is not immediately read for `.year/.month/.day/.weekday/.hour`.

### 2.3 Cross-account Riverpod / Hive cache race
- **Telltale:** After signOut + signUp on same session, Edit Profile shows previous user's data; UI surfaces stale rank/streak/templates from the prior account.
- **Root-cause shape:** Riverpod Notifier `build()` reads Hive once and caches; auth-token re-emits before `HiveUserSession.openForUser(newUid)` awaits complete; provider rebuilds against previous owner's namespaced box.
- **Fix pattern:** Two-layer — (a) `authUserIdTokenProvider` returns `'<anon>'` while authUid disagrees with `HiveUserSession.currentOwnerFullId`; (b) `wrapUserScopedBox` returns `GuardedBox.empty(authUid)` on disagreement. Every user-scoped provider `ref.watch(authUserIdTokenProvider)` as first line of `build()`. Source-grep contract test walks `lib/features/*/providers/` for non-watchers.
  - **Sub-case (b8e3f1, 2026-06-21): owner-NULL-but-authenticated — the THROW (not stale-data) variant.** Layer A's disagreement guard only fires when `hiveOwner != null`. During the sign-out→sign-in gap (owner cleared) or a cold-boot deep-link (openForUser not yet run), owner is NULL while authenticated AND every provider rebuilds on `'<anon>'` — the old code fell through to `throw StateError('HiveUserSession not opened …')` → the rebuild threw → **blank Home** (a crash, not the prior-user's data). Fix: serve `GuardedBox.empty(authUid)` on owner-null too WHEN authenticated; keep the loud throw ONLY when UNAUTHENTICATED (a genuine read-before-openForUser ordering bug). Belt: `app_router._authRedirect` routes authenticated-owner-null → `/restoring` (onboarding-exempt — the `shouldGateOnSessionOpen` predicate) so the empty-serve never mis-routes an onboarded user to `/onboarding`; `RestoringScreen._onContinueAnyway` opens the session before nav (no infinite loop). Kill-switch `configBox['disable_null_owner_serve_empty']` (§4.6, platform-tier). Behavioral test `wrap_user_scoped_box_null_owner_authenticated_test.dart` drives the REAL path via the `debugAuthUidResolverForTests` seam (pure-VM can't init Supabase) — pins serve-empty-when-authed + still-throw-when-unauthed + writes-throw.
- **Prior incidents:** Test #15.3 Bug 5 (`c4055a`), Test #15.4 B1 (`project_apk_test_15_4_batch.md`), null-owner-authenticated b8e3f1 (2026-06-21, OBS-6 blank Home — the throw-not-stale variant).

### 2.4 Partial unique index `ON CONFLICT` trap (two failure modes)
- **Telltale (mode A — 23505):** `PostgrestException 23505 unique_violation` on writes that should be idempotent; orphaned child rows (per-set / per-item) without parents.
- **Telltale (mode B — 42P10):** `PostgrestException 42P10 "there is no unique or exclusion constraint matching the ON CONFLICT specification"` on EVERY write that should use a natural-key arbiter. Zero rows reach cloud silently.
- **Root-cause shape (A):** `upsert(..., onConflict: 'id')` translates to `ON CONFLICT (id) DO UPDATE`. PostgreSQL still evaluates EVERY unique constraint; a different partial UNIQUE trips first → 23505 instead of merge.
- **Root-cause shape (B):** `upsert(..., onConflict: '<natural-key columns>')` targets a partial UNIQUE index (`WHERE col IS NOT NULL AND ...`). PostgreSQL requires the partial predicate to be STATICALLY provable from the row's NOT NULL column constraints. If even one arbiter column is NULLABLE, the planner refuses the partial index as arbiter → 42P10. **Source-grep contract tests miss this because they pin the onConflict string, not the runtime arbiter behavior.**
- **Fix pattern (A):** Switch `onConflict` to the natural-key column list.
- **Fix pattern (B):** Two layers — (1) schema migration: backfill NULL columns with writer-contract-aligned defaults → `ALTER COLUMN ... SET NOT NULL` → `DROP INDEX` partial → `CREATE UNIQUE INDEX` non-partial; (2) client guard: skip the upsert + emit `sync_skipped_null_natural_key` telemetry if any natural-key column is null. Pin via `test/contracts/sync_natural_key_guard_test.dart` AND the **live-arbiter scaffold** at `test/sql/onconflict_live_arbiter.sql` + `scripts/check_onconflict_live_arbiter.dart` which runs `INSERT ... ON CONFLICT` in a rollback transaction against the live schema. Wire into `/build-apk` Gate set after one round of CI green.
- **Class rule (NEW 2026-05-15):** any partial UNIQUE index intended to back `ON CONFLICT` MUST have all arbiter columns `NOT NULL`, OR the index MUST be non-partial. Verify via the live-arbiter scaffold before merging the onConflict change.
- **Prior incidents:** Audit 2026-05-12 P0-A/P0-B (mode A — `project_audit_2026_05_12.md`); APK Test #16 (mode B — `project_apk_test_16_batch.md`, diagnose `76c8f4` + `9f4ab2` + `25e91d`). See `feedback_partial_unique_arbiter_trap.md`.
- **Mode C — a trigger or a mutable key column defeats the arbiter (NEW 2026-10-06, L1a-1):** (C1) a `BEFORE INSERT` trigger that rewrites an ON CONFLICT key column (151 suffixed `exercise_id` on a tombstone-shaped INSERT) runs BEFORE the speculative-insertion arbiter check, so the upsert never conflicts with the row it targets — the delete drain inserted a separate tombstone and the live row stayed live (OI-312, diagnose `bd79b1`). (C2) a natural-key column whose value CHANGES on edit (`set_number` = the set COUNT in `uniq_wle_user_wlog_ex_set`) makes the edit's upsert a fresh INSERT, leaving the old version live (OI-307, diagnose `4b5c38`). **Fix pattern:** do the key-matching work inside the BEFORE INSERT trigger (tombstone the live row at the same key / supersede live siblings) under a per-key `pg_advisory_xact_lock`, and verify with the writer's REAL upsert against an EXISTING row — `test/sql/workout_log_exercises_delete_final_rename_live_verify.sql` C5, `test/sql/wle_single_live_summary_live_verify.sql` N1–N7, prod rolled-back harness `test/sql/wle_single_live_summary_dryrun_harness.sql`.

### 2.5 Edge Function cold-start retry budget
- **Telltale:** "AI is temporarily unavailable" / generic 502/503/504 within seconds of an idle period; works on retry.
- **Root-cause shape:** Supabase Edge Function cold-start can exceed any single-attempt timeout (logged 6-7s execution_time on 2026-05-15 ai-proxy 502s). Client retries at undersized backoff → user sees failure. Direct-HTTP fallbacks (`_directHttpCall`, `_directMediaHttpCall`) often bypass the retry helper entirely.
- **Fix pattern:** `retryColdStart` helper in `lib/core/services/supabase_service.dart` with schedule `[2000, 6000, 12000]` ms (3 retries, ~20s window — bumped from `[1500, 4000]` in APK Test #16 after live evidence). Retry-trigger status set: 502 + 503 + 504 (not 500). Wrap BOTH `client.functions.invoke` callsites AND raw `http.post` direct-HTTP fallbacks via `_retryHttpColdStart` helper. Emit `ErrorTelemetry.logEvent('edge_function_cold_start_retry', ...)` per attempt. 401-recursion guard preserved.
- **Metered functions (a6d2f9, 2026-10-25, recurrence of c7e3b1 H1):** a function that spends a quota unit per call is re-sent by this helper after a gateway 502/503/504 that arrived AFTER the handler ran, so one tap can spend up to four units (the telltale is a lockout that follows a gateway error, not an idle period). Pass `spendsQuotaPerCall: true` to `callFunction`: a flagged call is thrown on the first gateway answer (`retryOn500` stays independent). Never widen or narrow the global retry set for it. Flagged today: `validate-promo`, `consume-day-swap`; the classification of every other call is `docs/audit/oi414-promo-no-gateway-retry.closure.yaml`. Tests `test/contracts/edge_function_cold_start_retry_behavioral_test.dart` (group OI-414), `call_function_spends_quota_per_call_behavioral_test.dart`, `spends_quota_per_call_source_pins_test.dart`.
- **Prior incidents:** Test #15.3 Bug 2 (`7c4e1a`); APK Test #16 (`c01d57` — schedule bump + ai-media-proxy wiring); a6d2f9 (a metered call re-sent after a gateway error).

### 2.6 Vault service-role-key for cron auth
- **Telltale:** Cron jobs send `Authorization: Bearer null` → 401 on every tick; `cron.job_run_details` reports "succeeded" (because `net.http_post` dispatched), but Edge Function gateway logs 401.
- **Root-cause shape:** `private.morning_alert_get_service_key()` reads `vault.decrypted_secrets WHERE name='service_role_key'`; Vault row never populated.
- **Fix pattern:** Dashboard → Settings → Vault → add secret named exactly `service_role_key` with the service_role JWT. New cron jobs MUST resolve via `private.morning_alert_get_service_key()` — never hardcode the anon JWT. Verify via test invocation.
- **Prior incidents:** Audit 2026-05-12 Vault fix (`project_audit_2026_05_12.md`).

### 2.7 Android Auto-Backup leak across accounts
- **Telltale:** Fresh sign-up sees previous user's templates / Hive data / PRO status / renewal date on the same Google account's device.
- **Root-cause shape:** Android Auto Backup default-enabled (no `data_extraction_rules.xml`). Hive `.hive` files in `app_flutter/` get backed up to Google Drive and restored on reinstall.
- **Fix pattern:** `android/app/src/main/res/xml/data_extraction_rules.xml` excludes `app_flutter/`. Splash-time guard: if `userBox['profile']['id']` ≠ `currentUser.id`, wipe Hive + signOut. `isPro()` runs Hive-profile.id vs session.id check on every call. `_downgradeLocally` wipes `_expiresAtKey`/`_planKey`/`localActivationAt`/`_lastVerifiedKey` not just `_isProKey`. All 3 layers required.
- **Prior incidents:** `project_2026-04-24_design_bug_batch.md`.

### 2.8 Migration-record pair gap (`applied_migrations.json`)
- **Telltale:** Pre-commit hook fails or `/build-apk` Gate 14 blocks; migration exists in `supabase/migrations/` but `backups/applied_migrations.json` doesn't list it.
- **Root-cause shape:** Supabase MCP `apply_migration` call not paired with a `backups/applied_migrations.json` update in the same commit.
- **Fix pattern:** Every `apply_migration` MCP call → update `backups/applied_migrations.json` in the SAME commit. Codified by `feedback_migration_apply_record_pair.md`.
- **Prior incidents:** Audit 2026-05-12 migration 061.

### 2.9 Subagent numeric- AND structural-claim hallucination
- **Telltale:** A subagent investigation report cites "30/90-day restore window" / "line 47 has X" / "trigger fires at 23:00 UTC" (numeric) — OR a STRUCTURAL claim like "no writer ever emits `type:'workout'`" / "this field has no producer" / "that branch is dead code / always 0" — but the actual code says otherwise.
- **Root-cause shape:** Subagents trained on prose-summary patterns confabulate numbers (line numbers, day counts, thresholds, constraint names) AND structural facts ("nothing writes X", "this is unreachable") that LOOK plausible but don't match the file. A false **absence** claim is the dangerous one: acting on "no writer emits X" produces a WRONG fix that changes correct behavior (you "fix" a non-bug and break the real path).
- **Fix pattern:** Treat every numeric AND structural claim from a subagent as UNVERIFIED. Numeric → re-read the cited file. "X is never written / never read / is dead" → grep for the PRODUCER yourself before writing a line — one `grep` for the writer call site refutes most false-absence claims in seconds. 3 of 21 Master Audit findings on 2026-05-12 were false alarms by the numeric mechanism; the AI-snapshot fix (f3c8d1, 2026-06-26) nearly shipped a wrong fix on a false structural claim ("`planned_this_week` counts a no-writer `type=='workout'` → always 0") — the writer is `workout_schedule_read_service.dart:160` via `upsertScheduled` (the PUSH/PULL split lives in `workout_name`, not `type`).
- **Backstop ≠ first line:** the `hive_key_contracts` contract test + the reader-manifest/Gate-19 gates CAUGHT the f3c8d1 wrong fix before merge (it took 3 commit attempts) — but the gates are the LAST line. The FIRST line is one grep to verify the structural claim before coding.
- **Prior incidents:** `feedback_mistake_restore_window.md`, `feedback_audit_findings_require_live_verification.md`, `feedback_audit_verifier_cannot_trust_own_subagent.md`; f3c8d1 (AI-snapshot `planned_this_week` — false "no writer emits `type==workout`"; reverted to the canonical count after the gates blocked it).

### 2.11 Repository `box.get(key) → Map` drops Hive key as id (Gate 16 class)
- **Telltale:** Edit sheet fields blank; downstream consumers (delete, sync, diff) get `id=null` despite the row existing in Hive; "saved but can't be edited" / "selected exercise has no id."
- **Root-cause shape:** Repository iterates `box.keys` (or reads a single `box.get(key)`) and returns the value Map without injecting the key as `id` on the returned map. The Hive key IS the identity in this codebase (`exlog_<...>`, `custom_exercise_<uuid>`, `wlog_<date>`, etc.). Restored entries from cloud sync writers (e.g. `sync_community._restoreCustomExercises`) carry NO `id` value field — the id field lives in the cloud row but the local writer keys the box by the same value, expecting readers to extract it from the key.
- **Fix pattern:** After every `final raw = box.get(key)` that returns a Map, do `final m = Map<String, dynamic>.from(raw); m['id'] ??= key;` (preserve any existing id; never overwrite). Or annotate `// gate16-exempt: <reason>` within 8 lines above when stripping is intentional.
- **Class enforcement:** `scripts/check_id_injection_on_get.dart` (Gate 16) — runs on `/build-apk`. Baseline at `backups/id_injection_on_get_baseline.txt` for grandfathered violations; NEW occurrences hard-fail.
- **Prior incidents:** APK Test #15.1 Bug F (founding incident; the WriteService rewrite stopped writing id-as-value-field, downstream filters silently stripped every row); APK Test #16 caught a fresh introduction in A5's swap-picker fix via Gate 16 before merge. See `feedback_id_must_be_injected_on_get.md`.

### 2.12 Rogue Hive key formula bypasses canonical writer
- **Telltale:** Same logical entity (exercise on a date, meal on a date) appears as multiple rows in the local Train/Receipt/Edit UI. Hive key derivation looks correct on the surface; the duplicates have identical name/date but different keys.
- **Root-cause shape:** A canonical SoT writer (e.g. `WorkoutWriteService.exlogKey`) uses a deterministic formula (UUID v5 over `lowercase+trim(name)` + IST date). One or more secondary writers in the codebase bypass it — restore paths, AI-tool dispatchers, legacy code — and use a different formula (`name.hashCode`, `ms+hashCode`, or just `cloud_uuid`). Same exercise produces multiple keys. Reader iterates index → renders all → user sees duplicates.
- **Fix pattern:** (1) Replace every rogue formula with a call to the canonical helper. (2) Bump the relevant migrator (`ExlogKeyMigrator._migrationKey` etc.) to re-key existing local data + merge collisions with the writer's idempotency window. (3) New source-grep build gate that fails if any code outside the SoT helper constructs the prefix-shaped key directly.
- **Class enforcement:** APK Test #16.1 / Theme A added Gate 17 `scripts/check_exlog_key_canonical.dart`. Same pattern extensible to `nlog_*`, `wlog_*`, `coach_*`, `custom_exercise_*`.
- **Prior incidents:** Test #12.8 / Bug #1 (founding — restore writing ms+hashCode keys; partially fixed but secondary writer at workout_repository:1133 also rogue); Test #16.1 (closed all 3 rogue paths). See `feedback_writer_reader_field_drift_recurring.md` (7th instance).
- **Variant: a server-derived key is still a rogue key (OI-503, `d4a7c9`, 2026-11-13).** The coach restore keyed a cloud row by `coach_<server created_at ms>`, believing the server's `created_at` "collapses cloud -> local". The phone mints `coach_<phone ms>` BEFORE the AI call, so the two never match: every phone-sent turn showed twice after a restore, and the restored copy was later pushed back as an `in_app_orphan` echo. Telltale: one cloud row, two local rows, ms keys a few seconds apart. Fix pattern: carry the WRITER's key through the server (`ai_coach_interactions.client_key`) and restore AT it; never push a `cloud_restore` row. Tests `test/sync/coach_client_key_restore_test.dart`, `test/sync/coach_client_key_push_test.dart`.
- **Variant: a forgotten secondary PULL keyed by the cloud id (OI-348 walk A5, `b1d2a8`, 2026-11-22).** The launch pull of a dropped channel (`SyncService._pullNutritionLogs`) put every cloud `nutrition_logs` row of the last 24 h into `nutritionBox` under its cloud UUID with totals and no items, next to the device's own `nlog_` row; every whole-box reader counted both (every meal and the day total twice, phone and web). Telltale: the cloud holds each row once, the screen shows double, and the extra Hive rows have UUID keys and no `items`. Fix pattern: turn the leg off behind a switch (old path kept), then remove the copies once per user with an owner check and a predicate as narrow as the writer's own shape (`isNutritionPullCopy`). When the dropped feature is gone, grep its launch hooks for legs that still WRITE. Tests `test/sync/nutrition_pull_removed_behavioral_test.dart`, `test/contracts/nutrition_pull_copy_cleanup_writer_to_reader_test.dart`.
- **Variant: a lookup window anchored to NOW instead of to the thing it looks for (OI-505, `b7e1f3`, 2026-11-13).** The push's text lookup used `created_at >= now - 5 min`; a turn linked hours later (07:00 turn, synced 12:31) found nothing and uploaded a second, keyed row. Telltale: an `in_app_orphan` row carrying `client_key` hours after its server twin. Fix pattern: anchor the window to the KEY's instant (the writer's own timestamp) and keep the old query as a second step. Companion shapes of the same batch: (1) a `Future.timeout` abandons a future but does not cancel it, so its retry loops keep sending; give the call a budget flag checked before every send (`CoachCallBudget`); (2) classify a `TimeoutException` by TYPE, never by `toString()` (a Duration prints digits such as `0:00:40.140123` that contain `401`); (3) a replay keyed only on a turn key serves a stale answer when the client reuses the Hive key of a completed row for the same text within 60 s: gate the replay on an explicit `client_retry` marker. Tests `test/sync/coach_late_link_test.dart`, `test/ai_coach/coach_chat_timeout_test.dart`, `supabase/functions/_shared/chat_dedup_keyed_test.ts`.

### 2.13 Telemetry sink silently drops past rate limit
- **Telltale:** Server logs show hundreds of telemetry POSTs returning 200 but the storage table has zero new rows. Investigators see "telemetry is working" because of the 200s but actually have no signal. Hidden until someone runs both queries side-by-side.
- **Root-cause shape:** Rate-limited telemetry function returns 200 with `{rate_limited: true}` body (or just `{ok: true}`) without inserting. Client doesn't honor the signal — treats 200 as success and keeps spamming. Limit was set too low for noisy bug days.
- **Fix pattern:** (1) Raise limit but keep finite (2000/day per user is a reasonable starting point). (2) Add priority lanes — `HIGH_PRIORITY_OP_TYPES` set bypasses the limit (crashes, auth failures, SQL state codes, gate violations). LOW ops share the budget. (3) Return distinguishable signal (`next_window_at` ISO timestamp + `priority_lane` field). (4) Client honors signal — set in-memory cooldown, short-circuit LOW POSTs during cooldown, HIGH always POSTs. (5) Twin tests on both sides asserting the same op_type allowlist (drift between client + server is the next-most-likely regression).
- **Class rule:** any rate-limited sink MUST be auditable — log/return enough signal that "is this sink eating data" is answerable by a single SQL query (e.g., counting rate_limited responses vs. inserts in the same window).
- **Prior incidents:** APK Test #16.1 / Theme D (`9d12af` — `log-client-error/index.ts:142-147`, founding incident). See `feedback_observability_silent_drop.md`.

### 2.14 Plaintext secret in tracked-or-nearly-tracked source
- **Telltale:** A `.gitignore` rule for a secret artifact (`*.jks`, `key.properties`, `*.p12`) exists at one level of the repo but not at root — OR the file is "merely untracked" rather than "actively ignored." `git ls-files` returns empty but `git add -A` from a parent dir would include it. Also: credential-shaped literals (`password: 'XYZ'`, `apiKey: 'sk_test_...'`, project-specific marker like `Avya2026`) in tracked source.
- **Root-cause shape:** Defense-in-depth gap. Either `.gitignore` was scoped narrowly (nested only) OR a credential was inlined "temporarily" and never extracted.
- **Fix pattern:** Add the pattern at every level it could be reached (root + nested). Don't remove the nested rule — defense in depth. Verify via `git check-ignore -v <path>` (authoritative, beats grepping `.gitignore` manually). Rotate any inlined credential AND extract to env. Gate: `scripts/check_secrets_gitignored.dart` (Gate 23).
- **Class rule:** "I didn't `git add` it" is not the same as "it's ignored." Always use `git check-ignore -v`.
- **Prior incidents:** Tech-debt audit 2026-05-20 finding I1 — audit subagent flagged as P0 thinking `key.properties` was unprotected; `git check-ignore -v` showed `android/.gitignore:12-14` already covered it. Root-level defense-in-depth added 2026-05-21. **This is also a methodology lesson** — `feedback_audit_findings_require_live_verification.md` applies; the verification subagent should run `git check-ignore -v`, not just `cat .gitignore`.

### 2.15 Stale generated index (INDEX.md, applied_migrations.json, manifest)
- **Telltale:** An auto-generated file has fewer entries than the filesystem says it should. `dart run scripts/build_bug_index.dart` regenerates correctly when invoked manually but the regen-on-commit hook isn't preserving the change. Bug-history grep starts returning false-negatives — "first-instance" claims silently codified.
- **Root-cause shape:** Three sub-classes, decreasing likelihood:
  1. Pre-commit `git add` was bypassed via `--no-verify` reflex (see `feedback_mistake_no_verify_reflex.md`).
  2. One source file has malformed YAML frontmatter and the generator silently skips it (warns to stderr; no failure exit).
  3. A new file doesn't follow the generator's naming convention (e.g. lacks `-<6char-id>.md` suffix).
- **Fix pattern:** Run the regen. If count still mismatches, read stderr for "no parseable frontmatter" warnings; fix missing closing `---`. Then make the drift fail loudly. For the diagnose index that is now structural (A2, merge-conflict-treadmill): `docs/diagnoses/INDEX.md` is a gitignored local build product, `dart run scripts/build_local_indexes.dart` rebuilds it, and the STRICT build (CI, and pre-commit on a staged diagnose doc) refuses a doc it cannot index (no parseable frontmatter, no `date:` or `symptom:`, or a `bug_id:` that is neither the 6-character file-name suffix nor the whole stem). Gate 25 `check_diagnose_index_fresh.dart` was deleted in that landing: there is no committed copy left to go stale. A generated index that stays TRACKED (ADR, incident, gate, handbook) still needs its own freshness gate.
- **Prior incidents:** Tech-debt audit 2026-05-20 finding Doc2 — INDEX had 40 entries while filesystem had 152. Fixed `2026-05-15-swap-picker-custom-miss-a5d29c.md` (missing closing `---`) + renamed `2026-05-16-health-write-service.md` → `...-e7a516.md`. Closes-diagnose: audit closure YAML.

### 2.16 Floating dependency pin
- **Telltale:** `grep -rn '@supabase/supabase-js@\d"' supabase/functions/` returns matches. Sibling Edge Functions resolve the same import to different builds depending on CDN cache state. Cold-starts pick up new minor releases without a code change → silent behavior drift.
- **Root-cause shape:** Dependency pinned at import site instead of central `import_map.json`. Different functions added at different times pick latest-stable-at-the-time. Floating `@N` shapes (no minor/patch) are the worst — any npm/esm push slides resolved version.
- **Fix pattern:** Centralize via `supabase/functions/import_map.json` with bare-specifier aliases. Update import sites to use alias (`from "@supabase/supabase-js"`). Pin to exact `@major.minor.patch`. Gate: `scripts/check_import_map_present.dart` (Gate 27).
- **Prior incidents:** Tech-debt audit 2026-05-20 findings D2/D3 — 4 floating `@2` pins; pinned to `@2.45.4` + introduced `import_map.json` in B1.

### 2.17 Broken intra-doc pointer (§N #M cite to nonexistent section)
- **Telltale:** Markdown table "Source" column or prose sentence cites `CLAUDE.md §N #M` where target section was renumbered, relocated, or deleted in a prior refactor. Agents chase the pointer to a dead end and either re-discover from scratch, ignore the row, or silently mis-apply the rule.
- **Root-cause shape:** Doc-structure refactor (relocation/renumbering/decluttering — e.g. CLAUDE.md Milestone 6 commit `bab14f8`) didn't sweep the citation graph. Refactor was correct at destination; back-pointers got orphaned.
- **Fix pattern:** Build citation index + heading set; assert every cite resolves. Gate: `scripts/check_claude_md_citations.dart` (Gate 26). For relocated entries without a clean target heading, convention is to cite `docs/diagnoses/INDEX.md` or `docs/architecture/<topic>.md` or `docs/playbook/common-pitfalls.md`.
- **Class rule:** Any doc refactor that moves headings MUST be paired with a citation sweep + Gate 26 run.
- **Prior incidents:** Tech-debt audit 2026-05-20 finding Doc6 — 44 broken `§19 #N` cites across 12 nested files + root CLAUDE.md:301-305. Swept to `(relocated 2026-05-18 — see docs/diagnoses/INDEX.md)` or `docs/playbook/common-pitfalls.md` in B1.

### 2.10 Provider-invalidation-after-mutation gaps
- **Telltale:** Write succeeds; UI shows stale value until cold restart; insight card / receipt / calendar week shows pre-mutation state.
- **Root-cause shape:** Hive write path forgets to invalidate one of the canonical provider batch: `currentPlanProvider`, `workoutStatsProvider`, `calendarWeekProvider`, `streakProvider`, `todayWorkoutProvider`, `allExercisePRsProvider`, `aiInsightProvider`, `dietPlanProvider`.
- **Fix pattern:** Pin the batch in `EditWorkoutLogSheet.save` (workout SoT) / equivalent for nutrition. Any new mutation path must invalidate the full canonical set. Source-grep regression test asserts presence.
- **Prior incidents:** Test #2 F5 (`aiInsightProvider`), edit-profile regen, `project_apk_test_2_batch.md`.
- **2026-12-22 instance (diagnose `9c4e7a`, AS5a-0):** `lastPerformanceProvider` (the Train LAST line and the set prefill) was in the coach helper's list (`e2a418`) but in neither in-app copy (`_persistCompletion`, the edit sheet), and as a plain `Provider.family` it watched nothing, so an account change or a restore left it stale too. Red flag: a provider added to ONE copy of a hand-written batch (OI-376); grep every copy, and give a cached box reader the token watch (c4055a) and the restore tick. Put a finish's invalidation in its `finally` so a throw after the rows were written still refreshes. Tests `test/contracts/last_performance_refresh_behavioral_test.dart`, `test/features/train/edit_sheet_last_performance_refresh_test.dart`.

### 2.18 Source-grep contract test stale after refactor — caught only at `flutter test`
- **Telltale:** `flutter test` red after a refactor that preserves behaviour via a shim/forwarder file. Failures cluster on test files reading the now-thin-shim via `File('lib/.../<old_filename>.dart').readAsStringSync()` or `firstWhere((e) => e.key.contains('<old_filename>.dart'))`. The matched substring lands on the shim's "THIN SHIM" comment, not on the assertion's target pattern. Behaviour is preserved by the shim's forwarders; the test is just looking in the wrong place. Failures grow proportional to how many tests pinned the old file path (53 of 2354 in the canonical incident).
- **Root-cause shape:** A B5-style multi-file split refactor moves a class body into N split files + leaves an old-name shim that re-exports + forwards. Tests written when the file was a monofile grep that file path by literal string. The grep still succeeds at finding A file; it lands on the shim's documentation block instead of the code that used to live there.
- **Fix pattern:** Each affected test's `setUpAll` concatenates the shim + the N new home files. Existing `contains(...)` / `firstMatch(...)` assertions pass without changing what they test for. Example:
  ```dart
  // Tech-debt audit 2026-05-20 / A10 split ai_coach_repository.dart
  // (2127 LOC) into a thin shim that forwards to AiSnapshotBuilder /
  // CoachInteractionRepository / CoachMemoryService. Concat shim +
  // new homes so source-grep contract still resolves.
  final paths = const [
    'lib/features/ai_coach/repositories/ai_coach_repository.dart',
    'lib/features/ai_coach/services/ai_snapshot_builder.dart',
    'lib/features/ai_coach/services/coach_memory_service.dart',
    'lib/features/ai_coach/repositories/coach_interaction_repository.dart',
  ];
  aiRepoSrc = paths
      .map((p) => File(p).existsSync() ? File(p).readAsStringSync() : '')
      .join('\n\n');
  ```
- **Class enforcement:** Gate 42 (`scripts/check_sot_behavioral_test_paths.dart`) — WARN-only until the 48-of-54 SoT-concept backlog of missing `behavioral_test_path:` lands. Flipping to FAIL closes this class permanently — a behavioural test reads via the canonical surface, not by file path, so refactor-driven moves don't affect it.
- **Class rule (NEW 2026-05-24):** Any source-grep contract test added today MUST also have a paired `behavioral_test_path:` in `docs/sot_registry.yaml`. Adding 1 source-grep test creates 1 future post-refactor recovery touch-point. The discipline asymmetry favours behavioural tests.
- **Prior incidents:** APK Test #16.2 +31 / 2026-05-24 / closes-diagnose `2b705b` — 53 stale source-grep tests caught zero actual bugs (all false positives), blocked pre-commit hook for hours; recovery cost ~3 hours of mechanical setUpAll re-pointing across 21 test files + `docs/sot_registry.yaml` bulk fix (49 stale `file:line_range` entries). One real Edge Function bug (proactive-coach-promotion `user_profile.full_name` query) surfaced as a side-effect of Gate 18 firing during the recovery — validating the gate-as-continuous-audit model. See `project_apk_test_16_2_recovery_2b705b.md` + `feedback_source_grep_false_confidence.md`.

### 2.36 A `DROP` + `CREATE` on a SECURITY DEFINER function RESETS its ACL — `CREATE OR REPLACE` does not

- **Trigger:** any migration that changes a function's RETURN TYPE. Postgres raises 42P13 on
  `CREATE OR REPLACE` when the `returns table (...)` list changes, so you are FORCED to drop —
  and the drop silently discards the grants.
- **Why the obvious fix is not enough:** Supabase's DEFAULT PRIVILEGES on schema `public`
  re-grant `EXECUTE` to `anon` and `authenticated` at CREATE time. `revoke all ... from public`
  does NOT remove them — PUBLIC and an explicit role grant are different things — so copying the
  grant block from a neighbouring migration leaves the function anon-executable.
  There are **two** `pg_default_acl` entries for functions in `public` (grantors `postgres` and
  `supabase_admin`); check both, not just the one you expect.
- **ORDER IS LOAD-BEARING.** The revoke must come AFTER the last create/drop in the file. A
  revoke hoisted above them is discarded by the later CREATE, and the file still *looks* correct.
- **Live instance:** 2026-08-20, `founder_metrics_engagement` shipped
  `{postgres=X,anon=X,authenticated=X,service_role=X}` to prod for ~3m12s while its two siblings
  carried `{postgres=X,service_role=X}`. Caught by a tier-8 grant check, not by any gate.
- **Verify, always, after ANY replay:**
  ```sql
  select has_function_privilege('anon','public.fn()','execute');           -- expect false
  select has_function_privilege('authenticated','public.fn()','execute');  -- expect false
  ```
  Better: ASSUME the role and execute. A catalog read tells you what the ACL says; role
  assumption tells you what Postgres will actually do.
- **Regression test:** `test/contracts/admin_metrics_functions_role_revoke_test.dart`

### 2.126 A positive grep cannot see a defect in an ARGUMENT (was 2.37; renumbered 2026-10-25)

- **Trigger:** any "surface wiring" test that asserts a file CONTAINS `someProvider`,
  `someFormatter(`, or a call name.
- **The hole:** those tokens survive the defect. `ref.read(weekIdentityProvider).holdOrdinal`
  stays literally present while the call site passes `null`; the grep passes, the feature is
  broken. Measured 2026-08-20: mutating one provider to send `null` left a **4757-test suite
  fully green**, and reverting three more surfaces together also stayed green.
- **Why it recurs:** it is the same blindness as an inverted ternary (§2.31 class), just one
  layer up. Fixing it at the formatter layer and leaving the call-site layer untouched is the
  natural — and wrong — stopping point.
- **Fix:** assert through a real `ProviderContainer` / pumped widget. Where a render genuinely
  cannot be pumped, assert the FORBIDDEN token NEGATIVELY (this file must not read `['week']`)
  and **strip comments first** — an explanatory comment naming the token satisfies a raw-text
  match and silently neuters the check.
- **Regression test:** `test/contracts/hold_week_identity_behavioral_test.dart`

### 2.127 Verify one layer FURTHER than the layer you are looking at (was 2.38; renumbered 2026-10-25)

- **Trigger:** "the RPC returns it", "the endpoint responds 200", "the EF spreads the row", "the
  ACL is correct in the catalog".
- **The hole:** each of those is true at its own layer and says nothing about the next one. Three
  instances in ONE batch, 2026-08-20:
  - columns confirmed live in the RPC response — but `fromJson` is a NAMED-KEY parser, so they
    were dropped at parse and rendered nowhere;
  - an ACL verified live — but the test guarding it had never been mutated, and three
    ACL-resetting spellings passed it;
  - formatters given behavioural tests — but the arguments passed to them had none.
- **Rule of thumb:** name the consumer AFTER the one you just verified, and check it too. If the
  claim is "X reaches the user", the last layer is a rendered widget or a pumped assertion — not
  an HTTP body.

### 2.39 A mutation set built only from "delete the protection" is half a proof

- **Trigger:** a `mutation_proven: true` ledger entry whose evidence is "deleting the check
  reddens N tests".
- **The hole:** that proves the guard sees ABSENCE. It says nothing about whether it sees a
  REORDERING or a RESPELLING of the same protection — and those ship the identical vulnerability.
  Live 2026-08-20: a revoke-presence guard passed a hoisted revoke, a parenless `drop function
  ... public.fn;` and an unqualified `create or replace function fn()`, while falsely reddening
  `from authenticated, anon` (identical, safe SQL).
- **A `checked > 0` counter does not save you** — an existing compliant file keeps the count
  above zero forever while a new non-compliant one goes unscanned.
- **Minimum mutation set for a guard:** delete it · reorder it · respell it (each syntax the DB
  or language actually accepts) · add a NEW unguarded instance beside the guarded one · demote it
  to a comment. The last two are the ones greps fail.

### 2.41 The mutation was ABSORBED — the test is green because something else took the damage

- **Trigger:** you delete a protection, the tests stay green, and the protection looks obviously
  load-bearing when you read it. The instinct is "my mutation was wrong". Usually the TEST is.
- **The shape:** the code under test has a *competing sink* that swallows the mutation before it
  can reach the assertion. Live 2026-08-21 (FOB-3, `b6e1f4`): `'hold'` was added to
  `trimSnapshotToBudget`'s keep set, with a test that bloated the snapshot past budget and
  asserted the hold block came back whole. Dropping `'hold'` from the keep set reddened NOTHING.
  The trimmer shrinks the LARGEST non-kept field each pass, so the two giant bloat fields the
  test used absorbed the entire overage and the ~110-char hold block was never reached. The test
  exercised the trimmer; it never exercised the line it was written for.
- **Why this is worse than no test:** it is the Gate-44 shape sitting INSIDE the guard against
  it, and it reads as coverage in every review and every ledger entry.
- **The fix is always the same:** construct the input so the protected thing is the ONLY thing
  left for the mechanism to take. Here: make the KEPT fields alone exceed the budget, so the loop
  has nothing else to shrink. Then assert the SHAPE precisely (key count, not just "contains") —
  a loose matcher lets a half-degraded value pass.
- **Corollary for §4.4 rule 24 evidence:** "N tests redden" is only meaningful if you RAN it.
  A mutation you reasoned about rather than executed cannot tell you it was absorbed.

### 2.129 Mutation-proving runs in the SHARED worktree, where §4.13's guarantee does not reach (was 2.40; renumbered 2026-10-25)

- **Trigger:** dispatching mutation agents and read-only reviewers at the same time.
- **The hole:** mutation proving edits tracked files in place and restores them seconds later, so
  a concurrent reader sees a tree matching neither HEAD nor any commit. Two reviewers hit this on
  2026-08-20; one states it would have filed a **phantom P0 against clean code** had it sampled
  once and reported.
- **Fix:** run mutations in a dedicated worktree (`sh scripts/new-worktree.sh mutate-<slug>`), and
  state in the review dispatch which tree is being read. A reviewer forced to re-verify every
  finding against `git show HEAD:` is improvising a guarantee the worktree should have given it.
- **Tracked as:** OI-134.

### 2.131 The Nth fix to one file, each a WIDER GUESS at the same heuristic (NEW 2026-08-27) (was 2.53; renumbered 2026-10-25)

- **Trigger:** a test file fails intermittently, you find the previous fix, and your instinct is to
  make that fix's tolerance bigger — more retry rounds, a longer interval, one more key in the tuple.
- **The hole:** the heuristic itself is the bug. `subscription_cqrs_behavioral_test.dart` was fixed
  three times: 20 ms sleep → quiescence sampler (2026-08-10) → converging drain loop in `setUp`
  (`f3c7d2`, 2026-08-25) → and failed again on 2026-08-27. `f3c7d2` **stated the defect correctly**
  in its own docstring — *"a sampler cannot observe a write that has not started"* — and then kept
  the sampler as the synchronisation mechanism for the five writes that followed it. Naming a
  mechanism does not stop you relying on it one line later.
- **What was actually missing:** `isPro()` calls `_downgradeLocally()` **without `await`**
  (`subscription_service.dart:464`), so at `_settle()` entry the five writes need not have started.
  Both earlier fixes reasoned about the ONE fire-and-forget write they already knew about (`:458`)
  and never asked whether the method they trusted was awaited at its call site.
- **Fix:** stop inferring, and wait for a signal the production code already emits.
  `_downgradeLocally` fires `onStateChanged` only AFTER awaiting all five writes — a real
  synchronisation primitive that existed the whole time. Chain the hook (never replace it, or you
  break whoever else installed one) and restore it in a `finally`.
- **Ask, on the second fix and every one after:** *what does this code already emit that means what
  I am trying to infer?* Same shape as "reach for the behavioural test FIRST".
- **Tracked as:** diagnose `a3e9b7`; supersedes `f3c7d2` (flipped `fixed` → `partial`).
- **The silent give-up form (2026-11-29, diagnose `d4f7a2`):** `Dev.settle()` in
  `test/sync/nutrition_slot_harness.dart` ran 200 zero-delay turns and then RETURNED while
  `section.busy` was still true; `main` went red on a tree that had passed its PR. A bounded wait
  must THROW when its bound passes and report the state, never return. Prove it by holding the work
  and releasing it after more turns than the old wait allows (counted in turns, not time); a repeat
  run of the random case proves little. Test: `test/sync/nutrition_slot_harness_settle_test.dart`.

### 2.54 A mutation test that passes in BOTH arms proved nothing (NEW 2026-08-27)

- **Trigger:** proving a fix for a RACE by running it N times under synthetic load, then N times
  with the fix neutered.
- **The hole:** on 2026-08-27 that gave **PASS 5/5 with the fix and PASS 6/6 with it deliberately
  neutered**. The instinct is to read arm A as confirmation. It is not — two green arms mean the
  EXPERIMENT does not discriminate. The original failure needed a 690-file suite at ~4-way isolate
  parallelism plus SDK-lock contention; 8 CPU busy-loops against one file is a different input set.
  This is `feedback_green_check_input_set_width` wearing a mutation-testing costume: the control
  proved the method blind, and without the control the "5/5" would have shipped as proof.
- **Fix — for a race, prove the code path EXECUTES; do not try to lose the race on demand.**
  Instrument the new branch, run once, count activations. Here the restart branch fired **7 times**
  across the file's 12 `_settle()` call sites (the downgrade paths) and stayed silent for the 5
  healthy-row calls — deterministic, 30 seconds, and it proves both that the fix is live and that
  the fallback is intact. **Always run the neutered arm.** An uncontrolled green is unreadable.
- **Tracked as:** diagnose `a3e9b7`.

### 2.55 Your own "quick checks" are load, and can cause the failure you then debug (NEW 2026-08-27)

- **Trigger:** a full suite is running (pre-push, CI-locally, a long background job) and you run
  `dart run scripts/...` to check a tier, a gate, or a dry-run while you wait.
- **The hole:** CLAUDE.md §0 documents that `flutter/bin/dart` is a WRAPPER that takes the SDK
  update lock and **SERIALIZES** concurrent callers — measured 182149 ms → 98447 ms on the hook
  alone. On 2026-08-27 six such calls were issued during a running full suite; the suite then failed
  a load-sensitive test, costing an hour of diagnosis for a defect that was real but would not have
  surfaced then. Sibling of the OI-86 trap (two concurrent `flutter test` runs corrupt Hive state),
  but broader: it is not only `flutter test`, it is ANY dart invocation.
- **Fix:** once you know a suite is running, run nothing against Dart. Reading files is free; use
  the background-task notification rather than polling. If you must know the blast-radius tier,
  compute it BEFORE starting the push.

### 2.19 Monotonic-field demoted by recompute (NEW 2026-05-27)
- **Telltale:** User "loses" an achievement that should be permanent after their current state regresses — rank reverts to floor after streak loss; lifetime workout count drops after weekly cron runs; longest-streak number gets smaller; "personal record" badge disappears. Field names match perfectly across writer + reader (so writer/reader drift §2.1 doesn't apply), but two cloud columns disagree on semantics: one is an append-only event log, the other is a denormalization that gets recomputed and unconditionally overwritten.
- **Root-cause shape:** A field that semantically should only-increase (rank ordinal, lifetime workout count, longest streak, peak weight, badge unlock state, deployment count) has a writer that recomputes from CURRENT state every eval (cron, splash, post-workout fire-and-forget) and `.update()` unconditionally. When current state drops below a previously-passed threshold, the recompute returns a lower value → field gets clobbered → user-visible regression of an earned achievement. The "history" survives only when there's a separate append-only event log table — but the rendered UI typically reads the denorm, not the log.
- **Why it's not §2.1 (writer/reader drift):** Field names + types match exactly. Source-grep contract tests pass. The bug is between TWO writers / sources of truth, not between writer + reader.
- **Fix pattern:** Three layers. (1) Data heal migration — recompute the denorm from the append-only event log (`UPDATE denorm SET col = (SELECT MAX(...) FROM event_log)` with the historical achieved-at timestamp when applicable, not `now()`). (2) Writer guard — read existing value, compare by canonical ordering (ladder ordinal for ranks, numeric `>` for counters), only `.update()` when new > existing. Extract as a pure helper (`shouldPromote(currentCode, qualified)`) so a behavioral test can exercise the guard without a live Supabase round-trip. (3) Mirror to every parallel writer (client + every server cron). Sweep with a c2-style audit subagent — the same anti-pattern often hides in 2-3 sibling functions.
- **Class rule:** Any cloud column whose semantic is "lifetime / peak / highest-ever / longest" MUST be only-increment. Writers MUST guard `if (new > existing)` (or SQL `GREATEST(new, existing)`) — never unconditional `.update()`. Denormalizations of append-only event-log tables MUST also be only-increment; if the event log is the truth, the denorm should reconcile UP toward it, never reset to a recomputed current-state ceiling.
- **Prior incidents:** 2026-05-27 diagnose `3a7b9f` — `user_profile.current_rank_code` demoted SD1 → SD2 on Upendra after streak loss; `rank_promotions` event log row for SD1 survived (UNIQUE arbiter), but the denorm was clobbered. Same batch fast-follow (c2 audit) — `user_progress.total_workouts_done` was recomputed by `weekly-recalc/index.ts` from the last 4 WEEKS of workout_log_exercises and overwritten lifetime — silent decrease every Sunday for users training longer than 4 weeks. Both closed via `shouldPromote`-style guards + heal migration 075. `badge_service.dart:32` verified clean during the c2 sweep (`tryUnlock` already guards `!unlocked.containsKey(id.name)` — correctly monotonic by design). **Display-layer instance 2026-11-26 diagnose `592da4`:** nothing stored was demoted, but the Home PR chart plotted each day's best set under the PR label, so a lighter session drew the "PR" going down. Rule: any line LABELLED as a highest-ever value is its running best (`prRunningBest`), and the current-state values go on their own line. A chart-library step defaults to the MIDDLE (fl_chart `stepDirectionMiddle`), which draws a record before its day: set `stepDirectionForward`. Tests `test/features/home/pr_trend_widgets_test.dart`, `test/contracts/exercise_pr_series_writer_to_reader_test.dart` B11.

### 2.20 Query/select references a column on the wrong table (cross-table drift) (NEW 2026-05-30)
- **Telltale:** PostgREST `42703 column X.Y does not exist` in a `.from('X').select('..., Y, ...')` or `.eq`/`.order` on Y. The field Y genuinely exists — but on a DIFFERENT, adjacent table (e.g. `users.full_name` vs `user_profile`). The catch around the query swallows the error and returns a conservative fallback, so the symptom is a silent behavioral degradation (wrong routing / empty result / "always new user"), not a visible crash. Often the SoT registry's `fields_read:` list for the reader ALSO names Y under table X — the registry encoded the same drift.
- **Why it's a §2.1 sibling:** classic writer/reader drift, but across TWO tables. The reader selects from the wrong table for a field that's legitimately a column elsewhere. Source-grep / pure-unit tests that feed a mock row keyed by Y pass green — the row is hand-built, never round-tripped against the real schema.
- **Root-cause shape:** A refactor that consolidates/moves a query (god-provider extract, widget→service hoist) copies a column list without re-checking which table now backs each column. The destination table is correct for most columns; one or two belong to a sibling (auth-adjacent `users`, a `*_progress`, a `*_preferences` table).
- **Fix pattern:** (1) Live-verify EVERY selected column against `information_schema.columns` for THAT table. (2) Replace the misplaced column with the correct sibling-table column that carries the same semantic on the target table (here: identity-step completion detected via `user_profile.date_of_birth`, not `users.full_name`). (3) Update the SoT `fields_read:` list — the registry was wrong too. (4) Regression test: source-grep the reader's select region asserting the bad column ABSENT + the correct column PRESENT, PLUS update the behavioral classify/decision test to key off the real column (the pure test row must use the real column name so it fails-on-main).
- **Class rule:** Any `.select('col1, col2, ...')` added or refactored MUST have every column live-verified against `information_schema.columns` for the queried table. A field existing *somewhere* in the schema is not proof it exists on THIS table (cross-table drift); a field reading like the right concept is not proof it exists AT ALL (plain wrong-name drift). Cross-check the reader's SoT `fields_read:` against the table's real column set.
- **DURABLE GATE (NEW 2026-05-30, a7c3e1):** `scripts/check_schema_column_refs.dart` now mechanically validates EVERY `.from('<table>').select/eq/gte/lte/gt/lt/neq/like/ilike/order('<col>')` reference in `lib/` against a committed snapshot of the live catalog (`backups/live_schema_columns.json`). Wired into the pre-commit gate loop (auto-discovered by the `scripts/check_*.dart` glob). The wrong-column class — which THREE separate bugs in the 2026-05-30 batch belonged to — can no longer reach `main` silently for the select/filter/order surface. **Regenerate the snapshot in the SAME commit as any migration that adds/drops/renames a column** (regen SQL is in the script header). Known limit: insert()/update()/upsert() map-literal keys are NOT yet validated (multi-line maps / spreads / computed keys) — those stay covered by sync round-trip contract tests; future extension.
- **Meta-lesson — why audits kept missing this class:** every prior "complete audit" was STATIC (code-read + mock-data unit/source-grep tests + targeted one-off schema queries). None cross-checked the column *string literals* in client queries against the real catalog, so a plausible-but-wrong name (`total_steps`, `hours`, `full_name`) sailed through. Mock rows are hand-built with the wrong key, so the test agrees with the bug. The fix for a recurring silent class is a deterministic GATE over the whole surface, not another hand-written test. Also: a defensively-caught query (try/catch returning zeros/fallback) makes a 42703 indistinguishable from "no data" — these are the *highest-value* targets for a schema gate because runtime never complains.
- **Prior incidents:** 2026-05-30 diagnose `e2a4f7` — `AuthSessionBootstrapper.resolveDestination` selected `full_name` from `user_profile` (lives on `users`) → 42703 → catch returned `StartMissionBrief` for every user → fresh-install returning users forced to re-onboard. Masked by the router's local-flag redirect. Regression since `ec01b469` (2026-05-21 A1/A9 extract). **2nd instance of the exact `user_profile.full_name` wrong-table mistake** — 1st was `proactive-coach-promotion` (diagnose 9e1d4c, surfaced 2026-05-24 via Gate 18). The `user_full_name` SoT concept ALREADY documented "user_profile has no full_name column" — but nothing cross-validated other readers' `fields_read:` lists against that constraint. **3rd instance 2026-05-30 diagnose `f4b2c9`** (see §2.22) — the `private.dispatch_proactive_coach_promotion` Postgres trigger referenced `NEW.created_at` (no such column on rank_promotions) AND wrote `client_errors(message, severity)` (real: error_message/error_code). 9e1d4c fixed the Edge Function but missed the trigger function — **when you fix a wrong-column class, grep EVERY surface (client Dart + Edge TS + Postgres trigger/RPC functions) for the same column, not just the one that surfaced.** **4th instance 2026-05-30 diagnose `a7c3e1`** — `StatSnapshotService._compute7dAverages` selected `daily_steps.total_steps` (real: `steps`) AND `sleep_logs.hours` (real: `duration_hrs`); both 42703 → defensive catch → every 7d-average field persisted as 0 on promotion + manual snapshots. Found ONLY by the deterministic schema-ref audit (the live web walk couldn't reach it — promotion snapshots were themselves blocked by f4b2c9). This is the founding case for the durable gate above.

### 2.22 Trigger side-effect exception aborts the triggering write (NEW 2026-05-30)
- **Telltale:** An INSERT/UPDATE that should always succeed fails with an error that names a DIFFERENT table than the one being written (e.g. inserting into `rank_promotions` fails with `column "message" of relation "client_errors" does not exist`). A row the user clearly earned never appears (amar onboarded with ZERO rank_promotions). The error's `CONTEXT:` line names a `PL/pgSQL function ... line N` — that's the trigger, not your statement.
- **Root-cause shape:** A `BEFORE/AFTER INSERT` trigger performs a SIDE EFFECT (telemetry insert, dispatch log, denorm write). The side effect raises (wrong column, NOT NULL violation, FK miss). If the trigger has no handler — or its `WHEN OTHERS` handler RE-RAISES (e.g. the handler's own telemetry insert is equally broken) — the exception propagates out of the trigger and **rolls back the originating statement**. The core write is held hostage by its own best-effort side effect.
- **Fix pattern:** (1) Fix the side-effect's actual defect (correct columns / provide NOT NULL values). (2) Make the side effect UNCONDITIONALLY non-fatal: wrap it in a nested `BEGIN ... EXCEPTION WHEN OTHERS THEN NULL; END;` so even a future breakage of the telemetry can never abort the core write. The invariant: **recording the fact must always win over its notification/telemetry side effect.** (3) Verify with a live rollback-transaction: run the triggering INSERT under the OLD function (expect the abort error) and the NEW function (expect success), both `BEGIN ... ROLLBACK` for zero pollution.
- **Class rule:** Any trigger that does a side-effect write MUST wrap that write so it cannot abort the triggering statement. A `WHEN OTHERS` handler that itself can raise is worse than no handler. AFTER-INSERT triggers are not "fire and forget" — their exceptions are synchronous and transactional.
- **Prior incidents:** 2026-05-30 diagnose `f4b2c9` — `private.dispatch_proactive_coach_promotion` (AFTER INSERT on rank_promotions) failed on `NEW.created_at` then re-failed in its `WHEN OTHERS` handler on `client_errors(message,...)` → every rank_promotions INSERT rolled back → core "Become a Lt" ladder silently broken. Migration 078: correct columns + nested-swallow handler. Live rollback-txn proof. Regression test: `test/contracts/dispatch_proactive_coach_promotion_columns_test.dart`.

### 2.21 User-scoped Hive box read during router redirect / before session open (NEW 2026-05-30)
- **Telltale:** `GoException: Exception during redirect: Bad state: HiveUserSession not opened — cannot wrap user-scoped box "<box>"` → GoRouter renders its error page ("Page Not Found"). Trigger is cold-start / web reload / deep-link / process-death restore onto a route whose `redirect` logic reads a user-scoped box (`coachBox`, `userBox`, …) before `HiveUserSession.openForUser` has run.
- **Why it's a §2.3 sibling:** §2.3 / dc52a4 covered the WRITE/splash side (touching `userBox` pre-`openForUser`). This is the READ side, performed inside a GoRouter `redirect` callback — which runs on the VERY FIRST route resolution, long before `restoring_screen` opens the session. The cross-account `wrapUserScopedBox` guard correctly throws; the caller failed to anticipate the not-open state. A `HiveService.isInitialized` guard is NOT sufficient — initialized ≠ session-open.
- **Root-cause shape:** A redirect/idempotency branch calls a service getter (`InductionService.inductionCompleted`, etc.) that reads a user-scoped box, guarded only by `HiveService.isInitialized`. At cold start the box exists but no user owns it yet → throw escapes the redirect → router error page.
- **Fix pattern:** Short-circuit the user-scoped getter to a safe default (`false` for "completed?"-style guards) when `HiveUserSession.currentOwnerFullId == null`, BEFORE touching the box. Guard at the service getter (defends every caller), not just the one redirect. Behavioral test: with no `openForUser` called, the getter returns the safe default instead of throwing — fails-on-main (throws), passes-with-fix.
- **Class rule:** Any code reachable from a GoRouter `redirect` (or any pre-`/restoring` path) MUST NOT read a user-scoped box without a `HiveUserSession.currentOwnerFullId != null` guard. `isInitialized` is necessary but not sufficient.
- **Prior incidents:** 2026-05-30 diagnose `d5c1b8` — `_authRedirect`'s `isOnCoachInduction` branch read `coachBox` via `InductionService.inductionCompleted`; web reload onto `/#/coach/induction` crashed to GoRouter error page. Same not-open root as dc52a4 (write side). Fixed by guarding `inductionCompleted` + `hasCommitted` on `currentOwnerFullId == null`.

### 2.23 Realtime `.stream()` channelError = table not in the supabase_realtime publication (NEW 2026-05-30)
- **Telltale:** `RealtimeSubscribeException(status: channelError, ...)` on a `_supabase.client.from('<table>').stream(...)` subscription, recurring (not a one-off), with NO "token expired" in the message. A "live cross-device / instant sync" feature silently never delivers and the app falls back to its batch-pull path; nobody notices because the error is caught + logged as a non-fatal.
- **Root-cause shape:** Supabase Realtime "Postgres Changes" only delivers for tables that are MEMBERS of the `supabase_realtime` publication. If the table was never added (publication empty, or table dropped from it), every subscribe channelErrors. Reconnect/retry logic that only special-cases "token expired" never recovers, so it recurs forever. RLS still applies on top (delivery is gated by the table's SELECT policy for `auth.uid()`), and `REPLICA IDENTITY` governs whether OLD values arrive on UPDATE/DELETE (default/PK is enough for INSERT-only consumers).
- **Fix pattern:** `ALTER PUBLICATION supabase_realtime ADD TABLE public.<table>` (migration, with the 4 header tags + applied_migrations.json pairing). Verify `pg_publication_tables` lists it AND that the table has a SELECT RLS policy for the subscribing user. Live-verify by reloading and confirming the recurring `realtime_stream_*` client_errors STOP (compare max(created_at) before/after the migration timestamp — that is the zero-pollution behavioral proof).
- **Class rule:** Any client `.from(X).stream(...)` REQUIRES X ∈ supabase_realtime. Adding a realtime subscription in client code without the matching publication migration is dead config. (Candidate future gate: cross-check every `.stream()` table against `pg_publication_tables`.)
- **Prior incidents:** 2026-05-30 diagnose `e3f1a7` — `supabase_realtime` was EMPTY; `sync_realtime.dart` `.from('weight_logs').stream()` channelError'd 156 times → PRO Telegram→app instant-sync silently dead. Migration 079 added weight_logs; live-verified the errors stopped. Found by AUDIT-2 live web re-drive (console + client_errors), not by any static test.

### 2.24 Edge Function / cron SELECTs columns absent from the live schema → silently inert (NEW 2026-05-31)
- **Telltale:** A server-side cron/EF "runs" (returns 200, pg_cron reports success) but its EFFECT never lands — e.g. a rank cron that never promotes anyone past the floor, a recompute that always writes 0. No error in logs.
- **Root-cause shape:** `const { data } = await supabase.from('t').select('a,b,c')...` where one of a/b/c does NOT exist on the live table → PostgREST 400 → the ignored `error` means `data` is null → every field defaults (`?? 0`) → wrong-but-silent output. The code being deployed + returning 200 is NOT evidence it works; a swallowed 400 is indistinguishable from success.
- **Fix pattern:** verify every server `.select()` column against live `information_schema.columns` / `backups/live_schema_columns.json` before trusting it; never ignore `error` on a server read that feeds logic; ship the column migration in the SAME batch as (or before) the function that reads it. Backfill so existing rows are correct on day one.
- **Class rule:** `check_schema_column_refs.dart` validates CLIENT (`lib/`) column refs but NOT `supabase/functions/`. EF column refs are currently unguarded — candidate gate extension (scan `supabase/functions/**/*.ts` `.from().select()`).
- **Prior incidents:** 2026-05-31 diagnose `b9f4d2` — `evaluate-rank-promotions` SELECTed `current_streak_days, deployments_complete, longest_gap_days, last_workout_date` from `user_progress` (none existed) → server rank cron inert (only ever SD2) for weeks; masked because the client path carried promotions. Migration 081 added + backfilled the columns; client now syncs them. See `feedback_edge_function_selects_nonexistent_columns.md`.

### 2.25 Pause/suppression flag checked at async ENTRY, not at the side-effect SINK (NEW 2026-05-31)
- **Telltale:** A "pause" flag (set before some operation) fails to actually suppress the operation's effect — the effect still happens once, right after the flag was set. E.g. the dev year-sim's PRO grant wiped ~1s after granting despite `pausedForSimulation=true` being set before the grant.
- **Root-cause shape:** The guard sits at the TOP of an async function (`if (paused) return;` in `refreshFromSupabase`). But a call that passed that check BEFORE the flag flipped is still in flight (awaiting a network round-trip); when it resolves, it runs its side effect (`_downgradeLocally`) regardless of the now-true flag. Entry-guards are blind to already-in-flight calls. Boot fired several `unawaited(refreshFromSupabase())` during the ~100s restore (paused=false); one resolved after the sim set paused=true + granted PRO, and wiped it.
- **Fix pattern:** Move the guard to the **side-effect SINK** that every path funnels through (here `_downgradeLocally()` → early-return no-op while paused). A sink-guard is timing-independent (covers in-flight callers) AND covers callers you didn't enumerate (the in-`isPro()` expiry/cross-account downgrade was a third path the entry-guard never touched). Keep the cheap entry-guard too as belt-and-braces.
- **Class rule:** when a mutable flag must suppress a side effect, ask "could a call have passed my guard before the flag was set and still be awaiting its result?" If yes, guard the mutation, not the entry.
- **Prior incidents:** 2026-05-31 diagnose `c7e1a4` — sim PRO grant wiped by an in-flight `refreshFromSupabase`. Fix guards `_downgradeLocally` at `subscription_service.dart:762`. Test `test/contracts/subscription_paused_for_simulation_guard_test.dart`. See `feedback_pause_flag_guard_the_sink.md`.

### 2.26 Remote dependency rot — an exactly-pinned remote URL removed upstream (NEW 2026-05-31)
- **Telltale:** An Edge Function deploy that worked last week now fails with `HTTP 400 — Module not found "https://deno.land/x/<pkg>@<ver>/..."` even though NOTHING local changed. Already-deployed functions keep running (cached bundle) so dashboards stay green — the break only shows on the NEXT deploy of any importer.
- **Root-cause shape:** Distinct from §2.16 (floating pin / version drift). Here the version is pinned *exactly* (`@v3.25.76`), but the third-party registry (`deno.land/x`, raw GitHub, an esm.sh path) **removed or relocated the module**. The pin is honored; the target is gone. `curl` the exact URL → 404. The Supabase Edge bundler resolves the full import graph at deploy time, so one 404 on any transitive remote import aborts the whole deploy with an opaque 400.
- **Fix pattern:** Migrate the importer(s) to a registry-backed, immutable-per-version specifier — `npm:<pkg>@x.y.z` or `jsr:<scope>/<pkg>@x.y.z` — which Supabase Edge (Deno) resolves natively. Fix BOTH layers: every inline `from "https://deno.land/x/..."` AND the canonical `import_map.json` alias (a dead alias is a latent landmine that any future bare-specifier import re-triggers). Verify live: `curl -s -o /dev/null -w "%{http_code}"` the old URL (expect 404) and the new specifier's mirror (e.g. `esm.sh/<pkg>@<ver>` → 200). Redeploy + smoke.
- **Class rule:** prefer `npm:`/`jsr:` over remote URLs for all NEW Edge Function deps. Grep-guard the dead source. When stripping comments in a guard test that scans for URLs, use a colon-lookbehind line-strip (`(?<!:)//`) so it does not eat the `//` inside `https://`.
- **Prior incidents:** 2026-05-31 diagnose `f2d8ae` — `https://deno.land/x/zod@v3.25.76/mod.ts` removed upstream (404); 24 inline `_shared/tools/**` imports + `import_map.json` migrated to `npm:zod@3.25.76`; `ai-proxy` redeploy unblocked (v68). Regression pin `test/contracts/no_denoland_zod_import_test.dart`. See `feedback_mistake_remote_dep_rot.md`.

### 2.27 Missing backoff-retry on a transient upstream call — server gives up on the first blip (NEW 2026-06-01)
- **Telltale:** An AI/coach feature intermittently returns a generic "I had trouble reaching the model" / "temporarily unavailable" — and the SAME request succeeds on a manual retry seconds later. The Edge Function gateway log shows **HTTP 200** (the function returned the apology as a normal body), NOT a timeout. The user (or you) may MIS-FRAME it as a "client timeout."
- **Root-cause shape:** The server→upstream call (Gemini, etc.) tries primary then fallback model **back-to-back with no time spacing**, both on the **same shared API key / project quota**, then throws on total failure; the caller catches and surfaces a generic apology — with **zero backoff-retry**. A single transient 429 / 5xx / empty-candidate that hits the shared quota trips BOTH attempts in ~1-2s. A two-model fallback firing back-to-back is NOT a retry. The apology is generated **server-side** — verify via the gateway 200 + the interactions row (apology text + `tool_calls=null`), which REFUTES a "client timeout" premise.
- **Fix pattern:** Classify each failure `retriable` (429 / 5xx / empty-candidate) vs not (a 25s timeout already spent the budget; a non-429 4xx a retry can't fix; deterministic SAFETY/RECITATION content blocks). Add a **bounded, time-spaced** retry over the attempt list for the retriable bucket ONLY, capped by max-passes + a wall-clock deadline. Happy path stays 1 call. Never retry forever — under a SUSTAINED shared-quota outage extra retries burn quota + degrade real users (so the bound is the safety valve, not the recovery).
- **Class rule:** any server→upstream hop that can return a transient 429/5xx needs a time-spaced, bounded retry for the retriable bucket (pair with the client-side §2.5 `retryColdStart`). And — when a user FRAMES a bug ("it's a client timeout"), verify the premise with tools BEFORE fixing; here the gateway 200 + the interactions row proved server-side give-up, redirecting the fix from the client to `geminiChatWithTools`.
- **Prior incidents:** 2026-06-01 diagnose `d4f1c2` — coach "I had trouble reaching the model" was server-side give-up: `tool-loop.ts` caught a `geminiChatWithTools` throw with zero retry, and `geminiChatWithTools` fired Flash→Flash-Lite back-to-back on the shared `GEMINI_API_KEY`. Fix: bounded backoff-retry (2 passes, 700ms spacing, 20s deadline; `retriable` classification) in `geminiChatWithTools`; `tool-loop.ts` catch unchanged (now the final apology after bounded retries fail). Test `supabase/functions/_shared/gemini_backoff_retry_test.ts` (5 cases). Client analog: §2.5. E2E-pacing caveat in `.claude/skills/e2e-sim-testing/SKILL.md` §5.

### 2.28 Sheet/dialog renders a captured value snapshot instead of watching the provider (NEW 2026-06-05)
- **Telltale:** A bottom sheet / dialog / card shows STALE state after an action that should update it — e.g. the Health Connect card shows "Connect" right after connecting, and only navigating away + back shows "Connected". The provider DID update (the write + `invalidateSelf()` ran); the open surface just never re-read it. "Works after navigate-away-and-back" is the signature tell.
- **Root-cause shape:** The widget received a value snapshot as a constructor param (`SomeCard(data: capturedData)`) computed ONCE when the sheet opened, instead of `ref.watch(someProvider)` inside its build. `invalidateSelf()` rebuilds the provider, but the already-mounted sheet still holds the old immutable snapshot → no rebuild. A fresh mount re-reads, masking it as "works on second look". Often paired with an `unawaited(toggle())` callback so a denied-permission path still flips the UI optimistically.
- **Fix pattern:** Wrap the stale surface in a `Consumer` (or make it a `ConsumerWidget`) and `ref.watch(theProvider)` so `invalidateSelf()` rebuilds it in place. `await` the mutating callback (never `unawaited` it) so a failed/denied write doesn't leave the UI ahead of the truth. Add a widget test that toggles + asserts the new label WITHOUT remounting.
- **Class rule:** if a provider is the source of truth for a surface, the surface MUST `ref.watch` it — never render a value captured at open-time.
- **Prior incidents:** 2026-06-05 diagnose `9a5c3f` — Health-sync sheet rendered a captured `BiometricData` snapshot; `toggleSync` correctly wrote + `invalidateSelf()` but the open sheet never re-read. Fix wraps `BiometricSyncCard` in `Consumer(ref.watch(biometricProvider))` + awaits `toggleSync`. Test `test/contracts/biometric_sync_state_test.dart`. SoT concept `biometric_sync_state`.
- **Prior incidents (2nd, NOT a widget this time: a stored copy of a number) 2026-10-07 diagnose `a5e3c7`:** Home's freeze snackbar printed `streak_freeze_remaining_after_use`, a copy of `streak_freezes_available` taken when the freeze was spent. A Monday refill (run on a background-restore start) or a restore landing before Home showed the notice made it stale: one freeze held, "0 remaining". Fix: the notice reads the LIVE key at show time (the snapshot is only a fallback when the live key is absent) through the pure `streakFreezeNoticeFromProgress`; tests `test/contracts/streak_freeze_notice_copy_test.dart` and `streak_freeze_notice_behavioral_test.dart` ('STALE SNAPSHOT end to end'). The shape generalises past widgets: ANY value stored beside the thing it was copied from ("remaining after use", "count at open") is a snapshot and goes stale; show the source, not the copy.

### 2.29 Overloaded field used as a severity/category proxy → aggregate-query blind spot (NEW 2026-06-07)
- **Telltale:** An aggregate count / alert / report silently under- or over-counts because its WHERE clause filters on a column that is OVERLOADED — one field carrying two meanings (a type AND a severity). The alert looks tuned and fires plausibly, but a whole sub-class is invisible (or inflated). Found by tracing EVERY writer of the filtered column, not by reading the query.
- **Root-cause shape:** A column means different things from different writers. `client_errors.error_code` = the Dart exception class from `ErrorTelemetry.recordNonFatal`, but the literal string `'event'` from `ErrorTelemetry.logEvent` — for EVERY structured event, benign breadcrumb or genuine failure alike (`widget_error_fallback`, `*_failed`, `*_returned_null` all post `error_code='event'`). An alert that excluded `error_code IN ('event','info')` to drop breadcrumb noise therefore also went blind to ~25 call-sites of real `logEvent`-coded failures. Severity actually lived in `op_type` (the naming convention `*_failed` / `*_fallback`), not `error_code`.
- **Fix pattern:** Don't filter an aggregate on an overloaded field as if it were single-purpose. Either (a) re-include the wanted sub-class by the field that DOES carry the real signal (here `OR op_type ~* '(fail|error|crash|fallback|unknown|...|_null)'`), or (b) split the overload at the writer (give the failure path its own code). Validate the predicate against LIVE data — group the excluded bucket by the discriminator and confirm zero misclassification — before trusting it. NAME every writer of the column first (§4.1); the missed writer IS the blind spot.
- **Class rule:** before excluding/including rows by a field in any alert / report / cron aggregate, enumerate ALL writers of that field and confirm it is single-purpose. If two writers assign different meanings, the field is a severity/category PROXY and must not be used as a filter without the real discriminator.
- **Prior incidents:** 2026-06-06 diagnose `f0b9d3` — `alert_client_errors_spike` (migration 086) excluded all `error_code IN ('event','info')` to drop the 81.5% breadcrumb inflation, but `logEvent` stamps `'event'` on genuine failures too → the alert went blind to a crash-storm class. Caught in a founder-prompted pre-push review (NOT my own first sweep). Migration 087 re-includes failure-shaped `op_type`s by regex (validated zero-misclassification on live data); thresholds unchanged. Test `test/contracts/alert_thresholds_sync_test.dart` asserts the `op_type ~*` re-inclusion is present. See `project_alert_threshold_tuning_2026_06_06.md`.

### 2.30 Two cloud representations of one concept drift (table vs snapshot blob) (NEW 2026-06-09)
- **Telltale:** A value looks "missing / expired / never set" but it WAS written — just to a DIFFERENT cloud representation of the same concept than the one the client reads. The client trusts a denormalized SNAPSHOT BLOB while the live per-row TABLE holds the truth (or vice-versa). Symptom: "plan expired" though future workouts exist; the founder says "I DID regenerate" and is right.
- **Root-cause shape:** One concept has two cloud homes that can drift: a live table (`scheduled_workouts`) and a snapshot blob (`user_progress.plan_json` = {plan_start_date, plan_end_date, schedules}). A writer advanced the table (regeneration → 07-05) but the snapshot blob didn't re-persist (its push was 401ing — §2.31), so `plan_end_date` lagged. The client reads the WINDOW from the stale blob (authoritative-by-design via diagnose a7d3f1) → false "expired". A SoT sibling of §2.1 but between two REPRESENTATIONS, not writer↔reader.
- **Fix pattern:** Make the LIVE/materialized representation authoritative for the derived decision, or heal the blob from the table when they disagree. Here `isPhaseExpired()` now consults the materialized `schedule_<date>` rows (pure `isPhaseExpiredFrom`) instead of trusting the stale `plan_end_date` constant. Pair with fixing the blob's persistence (§2.31). NAME every cloud representation of the concept and query EACH before concluding "never written".
- **Class rule:** before asserting a value is missing / expired / never-regenerated, enumerate EVERY cloud representation (live table AND any snapshot blob AND scalar columns) and query each; disagreement = a SoT split, not an absence.
- **Prior incidents:** 2026-06-09 diagnose `a1d4f9` (BUG-A) — `scheduled_workouts`→07-05 vs `plan_json.plan_end_date`→05-24 → false "expired / wrong week / not scheduled" (APK +34 obs 1/5.1/6). Test `test/contracts/plan_expiry_respects_schedule_test.dart`. Memory `feedback_mistake_plan_regen_partial_save.md`. Adjacent same-batch "trust the live/stored thing not the stale derivation" lessons: cache-buster-on-read (BUG-E `b1f3a7`) and orphan-completion-restore (BUG-F `e9b4a2`).

### 2.31 Token freshness inconsistent across Edge Function callers (NEW 2026-06-09)
- **Telltale:** An authed feature intermittently 401s ("Invalid or expired token") while the Edge Function is provably UP (ACTIVE, still logging rows). Some callers work, others 401 — the difference is whether THAT caller refreshed the JWT before invoking.
- **Root-cause shape:** Multiple EF call paths with inconsistent token handling. The canonical helper (`SupabaseService.callFunction`) proactively refreshes (`ensureFreshToken` + hard refresh). Non-canonical paths drift: a web/CORS fallback degrades the Bearer to the ANON key (`... ?? AppConstants.supabaseAnonKey`) → ai-proxy 401; a `sync_service` path calls `functions.invoke` DIRECTLY without refreshing → stale-token 401. A stale token after a long backgrounded period / long restore is the trigger.
- **Fix pattern:** Route EVERY authed EF call through a fresh user token: never anon-fallback an authed endpoint (force-refresh-or-throw-clearly); `await ensureFreshToken()` before any direct `functions.invoke`; refresh before long operations (restore) too. Grep ALL `functions.invoke` + direct-HTTP EF callsites, not just the one that surfaced.
- **Class rule:** any authed Edge Function call MUST send a freshly-refreshed USER token; the anon key is only ever the `apikey` header, NEVER the Bearer for an authed endpoint.
- **Prior incidents:** 2026-06-09 diagnose `d3a1c7` (BUG-C) — ai_service `_directHttpCall`/`_directMediaHttpCall` anon-fallback + `sync_service` daily-snapshot/log-client-error direct invokes → AI "down" (obs 3) + the `push_snapshot` 401 that ENABLED the §2.30 plan_json SoT split. Test `test/contracts/edge_function_token_freshness_test.dart`. BUG-G (`a7f2e9`) extended the refresh to the restore entrypoints. **RECURRED 2026-06-13 (diagnose `c4f1a7`, Obs#9):** the §2.31 prose rule ("grep ALL invoke sites") + that one test STILL missed delete_account_screen (the DPDP delete button "did nothing" on an aged web token) + assess-body-composition + redeem-referral + the video endpoints. Prose did not prevent recurrence → this batch ships the MECHANICAL backstop `scripts/check_authed_invoke_fresh_token.dart` (every raw `functions.invoke` in lib/ must be preceded by `ensureFreshToken`, or route through `callFunction`). Lesson: codifying a class in prose is insufficient — a recurrence-prone class needs a gate.

### 2.32 `REVOKE … FROM <role>` is a no-op while PUBLIC still holds the grant (NEW 2026-06-11)
- **Telltale:** A `SECURITY DEFINER` function in the `public` schema is callable over PostgREST by `anon`/`authenticated` (a privilege-escalation / free-PRO hole). You `REVOKE EXECUTE … FROM anon, authenticated`, `apply_migration` returns success — and the function is STILL anon-executable.
- **Root-cause shape:** PostgreSQL grants `EXECUTE` on every new function to the built-in `PUBLIC` pseudo-role by default; `anon`/`authenticated` INHERIT from PUBLIC. Revoking from the inheriting roles does nothing while PUBLIC still holds the grant — the inherited privilege remains. `apply_migration` success ≠ the privilege actually changed.
- **Fix pattern:** `REVOKE EXECUTE ON FUNCTION … FROM PUBLIC;` then `GRANT EXECUTE … TO <trusted role>` (e.g. `service_role`, or `authenticated` for a guarded client-RPC). VERIFY THE DDL EFFECT LIVE with `has_function_privilege('anon', 'fn(argtypes)', 'EXECUTE')` (and `authenticated`) AFTER apply — never trust the migration's success code. For a SECURITY DEFINER fn that MUST stay client-callable, keep `authenticated` EXECUTE but add an `IF p_user_id <> auth.uid() THEN RAISE` cross-account guard inside.
- **Class rule:** revoking a privilege from a role that INHERITS it (anon/authenticated ⊂ PUBLIC) is a no-op; revoke from PUBLIC + grant to the trusted role, then assert with `has_function_privilege`. Also harden `search_path` (`ALTER FUNCTION … SET search_path = public`) on every SECURITY DEFINER fn.
- **Prior incidents:** 2026-06-11 diagnose `c9b3e2` — migration 090's `REVOKE FROM anon, authenticated` on extend_subscription / redeem_referral_atomic / increment_promo_used_count / trigger fns was a NO-OP (caught by my own `has_function_privilege` check); migration 091 `REVOKE FROM PUBLIC` + `GRANT TO service_role` was the effective fix. Advisor cleared 15/16 anon-exec + all 9 search_path findings. Test `test/contracts/security_definer_revoke_migration_test.dart` + live `test/sql/security_definer_anon_revoke.sql`.

### 2.33 A "replaces X" refactor silently drops a field the readers depend on (NEW 2026-06-12)
- **Telltale:** A count/history/aggregate surface UNDERCOUNTS live data, but the data exists and a reinstall+restore "fixes" it temporarily before it drifts down again. The writer was consolidated ("method B replaces method A") and the new writer omits a field the readers filter on.
- **Root-cause shape:** A refactor routes a write through a different method whose output is *almost* equivalent — but the replaced method stamped a discriminator/identity field (`type`, an ISO timestamp) that the new one doesn't, and NO test pinned that field on the row. Readers filter `type=='workout_log'` (or parse `completed_at`); the new rows lack it → invisible. The RESTORE path still stamps the field, so cloud-round-tripped rows count while live rows don't — masking the bug after a reinstall. This is §2.1 writer/reader drift via *consolidation* rather than rename.
- **Fix pattern:** When a refactor says "replaces method A", DIFF A's emit-field set against the new writer's — every field A stamped that any reader filters/parses MUST survive. Add a behavioral test that drives the new writer and asserts the reader counts it (not just a source-grep). Add a one-shot boot migrator to heal rows already written by the lossy writer. Register a `hive_field_name_*` SoT concept pinning the discriminator field as REQUIRED + extend the field-drift gate's emit set.
- **Class rule:** a writer-consolidation refactor is a writer/reader-drift hazard — pin the discriminator field (the thing readers filter on) with a behavioral test, and verify the live path, not just the restore path (which can mask the drop).
- **Prior incidents:** 2026-06-12 diagnose `f1c8e4` — markCompleted ("replaces saveWorkoutLog") dropped `type:'workout_log'` + `completed_at` from the wlog row → This-Week tile / frequency chart / history / badge total / AI snapshot all undercounted live completions; only the restore path re-tagged them. Sibling `b3f9d1` (the orphan-completion RESTORE synthesize path had the same gap). Tests `markcompleted_wlog_counted_test.dart` + `wlog_type_backfill_migrator_test.dart`. 11th+ instance of the §2.1 class — see `feedback_writer_reader_field_drift_recurring.md`.

### 2.34 Commit-gate hash instability — non-deterministic regen + non-byte-faithful hashing (NEW 2026-06-12)
- **Telltale:** The catastrophic-tier review gate can't be satisfied — the `docs/reviews/<hash>-review.md` file you create with the gate's printed hash still fails to match; or a pre-commit INDEX regen produces a fresh no-op diff every run.
- **Root-cause shape:** (a) An auto-generated artifact embeds a wall-clock timestamp (`Generated: ${DateTime.now()}`) or sorts non-deterministically (unstable sort over a filesystem-ordered list) → its content shifts every run → the staged-diff hash shifts. (b) A "hash the staged diff" helper decodes git's bytes to a String (SystemEncoding/cp1252 on Windows) then hashes `String.codeUnits` (UTF-16) → non-byte-faithful for any non-ASCII (an emoji in a comment) → diverges from `git diff --cached | git hash-object --stdin`.
- **Fix pattern:** (a) Make generated artifacts a PURE FUNCTION of inputs — no timestamps, stable total-order sort (tiebreak by a unique key). (b) Hash RAW BYTES: `Process.run(..., stdoutEncoding: null)` → `List<int>` → feed verbatim to `git hash-object --stdin`. Never round-trip bytes through a String for hashing.
- **Class rule:** anything that feeds a content hash must be byte-deterministic AND byte-faithful; verify by running the generator twice (diff must be empty) and comparing the helper's hash to git's own.
- **Prior incidents:** 2026-06-12 diagnose `f4d1b7` — build_bug_index.dart `Generated:` timestamp (shifted the INDEX hash) + check_code_review_pass_exists.dart `.codeUnits` hash (the ⚠️ emoji in migration 090 broke the gate during the 2026-06-11 security commit, forcing a docs:-split workaround). Test `review_gate_hash_raw_bytes_test.dart`.

### 2.35 Edge Function auth: user JWT passed as the supabaseKey + bare getUser() (NEW 2026-06-13)
- **Telltale:** an authed `verify_jwt=true` Edge Function returns its OWN sanitized 401 ("Invalid or expired token") for a token that is PROVABLY valid in the same instant (the same token returns 200 from `/auth/v1/user` and from other EFs). NOT token expiry — the EF's own auth check rejects every valid token, so the feature is 100% broken for ALL users, silently (looks like "auth required").
- **Root-cause shape:** `createClient(SUPABASE_URL, authHeader.replace("Bearer ", "")).auth.getUser()` — the USER JWT is passed in the `supabaseKey` (apikey) slot, so GoTrue rejects the apikey; AND `getUser()` is called with no token arg. Both wrong. The working EFs use `createClient(URL, SERVICE_ROLE).auth.getUser(token)` (or `createClient(URL, KEY, {global:{headers:{Authorization}}})` + bare `getUser()`).
- **Fix pattern:** `const userClient = createClient(URL, SERVICE_ROLE); const {data} = await userClient.auth.getUser(token);` — userId from `data.user.id` only. Gate `scripts/check_edge_function_auth_pattern.dart` flags `createClient(url, <authHeader/jwt>)`.
- **CRITICAL detection lesson:** the anon-Bearer BOOT-verify (deploy-rollback §6.5) CANNOT catch this — a broken-auth module returns its own 401 to the anon AND to every valid user token, indistinguishable from a correct anon rejection. Verify a `verify_jwt=true` EF with a REAL user token (deploy-rollback §6.7).
- **Prior incidents:** 2026-06-13 diagnose `e8a1c3` — delete-account v1→v4 shipped this; the DPDP §17 erasure was unreachable for ALL users; caught only by the live real-token E2E. Tests `delete_account_auth_pattern_test.dart` + the gate. See `feedback_edge_function_auth_jwt_as_apikey.md`.

### 2.125 PostgREST builder is a thenable with NO .catch() method (NEW 2026-06-13) (was 2.36; renumbered 2026-10-25)
- **Telltale:** a Deno EF `.insert()/.update()/.select()` chained with `.catch(fn)` throws a `TypeError` (`.catch is not a function`) → the catch never runs AND the query may never execute. Often masked behind an earlier bug (delete-account's auth always 401'd, so the audit-insert `.catch` never ran until the auth fix revealed it → 500 AFTER a successful irreversible delete).
- **Root-cause shape:** supabase-js PostgREST filter builders are *thenables* (await-able) but do NOT implement `Promise.catch`. `builder.catch` is `undefined`; `undefined(fn)` throws synchronously.
- **Fix pattern:** `const {error} = await admin.from(...).insert(...); if (error) throw error;` wrapped in a real try/catch. Never `.catch()` on a builder; `.catch()` is valid ONLY on a real Promise (a native `fetch()`).
- **Prior incidents:** 2026-06-13 diagnose `d5b2f8` — delete-account audit insert. Test `delete_account_auth_pattern_test.dart` (d5b2f8 group). See `feedback_postgrest_builder_no_catch.md`.

### 2.37 Platform-only native init unguarded by kIsWeb → web boot crash (NEW 2026-06-13)
- **Telltale:** web boot console: "[main] Firebase/Crashlytics init failed: Null check operator used on a null value" (or similar null-check from a plugin with no web binding). Caught by a try/catch so boot doesn't hard-fail, but the feature's fatal-error routing is left half-wired + the error spams boot telemetry on every web load.
- **Root-cause shape:** `FirebaseCrashlytics.instance.*` (and other mobile-only plugins) have no web platform binding; calling them on web hits a null-check inside the plugin. The init was not gated by `if (!kIsWeb)`.
- **Fix pattern:** wrap the native-only init block in `if (!kIsWeb) { ... }`. Preserves Android/iOS exactly; web cleanly skips a binding it doesn't have.
- **Prior incidents:** 2026-06-13 diagnose `b2e9d3` — main.dart Firebase/Crashlytics. Test `crashlytics_web_guard_test.dart`. **Recurrence 2026-12-02 (OI-540, `d5f1c8`):** five more uses outside `main.dart` behind `!kDebugMode` alone; one printed `Crashlytics clear failed` on every web sign-out. One predicate, `crashlyticsAvailable`, now guards them all and `crashlytics_guard_test.dart` derives the site set (class 2.179).

### 2.38 Cross-user read need vs own-only RLS → must use a scoped service-role EF (NEW 2026-06-13)
- **Telltale:** a feature that needs to read OTHER users' rows (a community review queue, a referral-code lookup, a leaderboard) returns 0 rows / empty / "not recognized" for EVERY user, silently. The table has own-only SELECT RLS (`auth.uid() = user_id`); the read either filters `.neq('user_id', me)` or looks up another user's row.
- **Root-cause shape:** the cross-user read runs under the caller's `authenticated` context — either a client direct `.from()` (no EF at all), OR an EF that baked the user JWT into `global.headers` so PostgREST derives the role from the JWT and runs as `authenticated`. Own-only RLS returns 0 rows → the feature is inert. Auth itself SUCCEEDS; it's the DATA-read role that's wrong (distinct from §2.35 jwt-as-apikey, which is a 401-for-everyone auth break).
- **Fix pattern:** route the cross-user read through a SCOPED service-role Edge Function — pure `createClient(URL, SERVICE_ROLE)` (BYPASSRLS, no global headers) + `getUser(token)` to authenticate the caller — that returns ONLY the needful rows (e.g. `submitted && !approved`), narrow projection, and STRIPS other users' identifiers it doesn't need (anonymize). NEVER relax the table RLS to world-read — that exposes every user's full catalog incl. private rows. If you also tighten a related world-read policy, verify EVERY reader first; server tallies that are SECURITY DEFINER or service-role are BYPASSRLS and unaffected (verify `prosecdef`/the client builder live before asserting "breaks no reader").
- **Prior incidents:** 2026-06-13 `d2b9e6` (referral — EF read the referrer's code under the referee's RLS context via JWT-in-`global.headers`; the alternative client-direct read was equally blocked); 2026-06-13 `c7d4f1` (community-review queue — client read `user_custom_*` cross-user directly; fixed with the new `get-community-review-items` EF + `community_reviews` SELECT world→own tighten, both BYPASSRLS tally readers verified). Tests: `referral_redeem_success_contract_test.dart`, `community_review_rls_context_c7d4f1_test.dart`. See `feedback_edge_function_auth_jwt_as_apikey.md` (sibling class).

### 2.128 Native-only plugin reachable on web → user-triggered dead-end (NEW 2026-06-14) (was 2.39; renumbered 2026-10-25)
- **Telltale:** a web user taps a control (e.g. Health Sync "CONNECT") and it hangs / dead-ends — the action calls a plugin with no web binding (`MissingPluginException`). Distinct from §2.37 (a BOOT-time native-init crash): here it's a USER-triggered action AND the UI entry is still live on web, so the user walks into the dead-end.
- **Root-cause shape:** a native-only plugin (`health`/`Health()`, HealthKit, etc.) instantiated inside a method reachable from a web tap. Boot paths may already be `kIsWeb`-guarded (splash / sync_service) while the user-triggered entry (a profile toggle) is not.
- **Fix pattern — TWO layers:** (1) `if (kIsWeb) return …` at the top of EVERY public method on the native service that touches the plugin (ENUMERATE them — gating 3 of 4 leaves a hole); (2) gate the UI ENTRY too — disable the control on web (`onTap: kIsWeb ? null : …`) with a clear "mobile-only" affordance, so the user can't tap into a now-inert path. The native no-op alone leaves a confusing dead button; the UI gate alone leaves the native call reachable from other entries.
- **Prior incidents:** 2026-06-14 diagnose `d8f3a2` — HealthSyncService (requestPermissions / fetchStepsToday / fetchLatestWeight / syncToHive) + BiometricSyncCard CONNECT. Test `unit3_web_ux_gates_test.dart`. Sibling: §2.37 (Crashlytics web-boot, b2e9d3). Bonus from the same batch: loose `.contains()` keyword matching — `'test template'.contains('LAT')` (tem**plat**e) mis-mapped a quote category; word-bound short keywords (`\bLATS?\b`).

### 2.40 Fabricated default persisted into a field a DIFFERENT path consumes as real input (NEW 2026-06-14)
- **Telltale:** a value the WRITE site fabricates (`x ?? 18.0`, `?? 0`, `?? 'unknown'`) looks harmless because the writer's own code path ignores the field — but a SEPARATE, later reader consumes it as if it were real and silently produces wrong output. The bug is invisible at the write site and only bites at the downstream consumer (often after an edit/recompute). Sibling of writer/reader drift (§2.1), but the drift is a *fabricated default* not a renamed field.
- **Root-cause shape:** onboarding saved `body_fat_percent: bodyFat ?? 18.0` for skip-users. Onboarding's OWN calorie calc never read body-fat (always Mifflin), so the 18.0 was inert there. But `profile_provider.recalculateTargets` DOES read `body_fat_percent` and feeds it into Katch-McArdle on every profile edit → a made-up 18% lean-mass recompute; `body_stats.dart` displayed a fabricated "18%". A "fix" that floors to 0.0 (`_parseDouble` returning 0) just swaps one fabricated value (`18%`) for another (`0%`) — both persist + display.
- **Fix pattern:** (1) STOP fabricating at the write site — forward the raw nullable value; a NULLABLE parse (`_parseDoubleOrNull`), not a 0-flooring one, for optional numerics so a skip SAVES `null`. (2) Make the value's effect EXPLICIT + SHARED — both the preview and the commit feed it through ONE selector (`BmrCalculator.bodyFatForCalc(bf, disabled:)`) so the "do we use it" decision can't drift and is behaviorally testable. (3) HEAL existing rows: a boot migrator nulls the fabricated default, discriminating it from a genuine value (`==18.0 AND body_fat_assessed_at==null`). Cloud-clear FIRST then local when the normal sync omits nulls (§ omit-null/re-hydrate trap). (4) ENUMERATE every consumer of the field before declaring done — the writer's silence about a field ≠ no one reads it.
- **Prior incidents:** 2026-06-14 diagnose `c3f2d8` — onboarding body-fat `?? 18.0` fed `recalculateTargets` Katch. Tests `onboarding_bodyfat_calc_test.dart` + `body_fat_default_heal_test.dart`. Caught only because the plan was reviewed twice (§4.12) — review #1 found the second fabrication site + the synced-null heal hole; the 0.0-display regression was caught at implementation-verify. Related: §2.1 (writer/reader drift), §2.33 (refactor drops a consumed field).

### 2.130 Cross-migration NOT-NULL writer drift (a later migration tightens a column an older writer omits) (NEW 2026-06-16) (was 2.41; renumbered 2026-10-25)
- **Telltale:** an INSERT/RPC that worked (or never ran) starts throwing `23502 null value in column "X" violates not-null constraint` — for X the inserter never supplied. Often surfaces only when a DIFFERENT fix removes a masking layer above it (e.g. an auth fix lets the call finally REACH the failing INSERT). The writer's SQL looks unchanged; what changed is a *later* migration that added `SET NOT NULL` (no default) to a column the writer omits.
- **Root-cause shape:** `redeem_referral_atomic` (migration 038) INSERTed a `referral_trial` row into `subscriptions` providing only `(user_id, plan, status, start_date, end_date)`. Migration 052 (`*_rls_lockdown`) later `SET NOT NULL` on the 3 `razorpay_*` columns and audited only the *then-existing* (all-Razorpay) rows — never reconciling the older 038 writer. Every referral grant 23502'd → the EF 500'd → referral had NEVER succeeded (0 `referral_trial` rows ever). The Unit-1 auth fix (d2b9e6) removed the masking layer (the EF now reached the RPC), exposing it.
- **Fix pattern:** (1) decide whether the column is legitimately optional for THIS writer's row-type — if yes, `DROP NOT NULL` (a referral/promo/trial row has no Razorpay IDs) rather than fabricating a sentinel (a CHECK that requires it only for paid plans is the narrower alternative; prefer DROP when the real writers set it structurally + a payment path already passes `?? null`). (2) When a migration ADDS `SET NOT NULL`, grep EVERY INSERT/upsert/RPC writer of that table for the column FIRST — the audit-existing-rows step does NOT catch a writer that simply never ran. (3) Verify the exact SQLSTATE with a non-persisting live DO-block (`23502` on the named column) before + after. (4) If the gate that's meant to catch this (Gate 52, `check_schema_payload_parity.dart`) only tracks `SET NOT NULL`, teach it to honor `DROP NOT NULL` (ordered SET/DROP resolver) so it doesn't go stale.
- **Prior incidents:** 2026-06-16 diagnose `a1c9f4` — subscriptions `razorpay_*` NOT NULL (mig 052) blocked the referral_trial INSERT (mig 038); fixed by mig 094 DROP NOT NULL + a monotonic-expiry trigger guard (`feedback_monotonic_field_recompute_demotion`, 2nd instance). Tests `referral_trial_subscription_grant_test.dart` + the live arbiter cases. Related: §2.4 (partial-unique/ON-CONFLICT live-arbiter class — same "the DB schema is the silent third writer/reader" family), §2.1 (writer/reader drift).

### 2.42 A periodic CLEAR of a ledger destroys a PERMANENT-protection invariant a reader relies on across the boundary (NEW 2026-06-18)
- **Telltale:** a value that should be remembered for a long horizon is silently forgotten at a periodic reset boundary → a reader that treats the ledger as permanent mis-decides on the far side. Symptom here: a streak protected by a spent freeze BREAKS (or the freeze is re-charged) on the first walk-back AFTER the weekly Monday refill — "streak 1 / freeze 1 after idle days" despite a spent-freeze protection that was meant to be permanent.
- **Root-cause shape:** `StreakProgressService.commitRefill` reset `streak_freeze_used_dates` to `[]` every week (a per-week budget-reset mindset). But a SECOND reader — `_calculateStreak`'s walk-back — had been hardened (5e8a1c) to treat `usedDates.contains(day)` as PERMANENT protection. The weekly clear silently violated that newer invariant: after a refill the prior-week frozen day fell out of the ledger → the walk re-consumed it (double-charge) or, with no freeze left, BROKE the streak. Two readers, two lifetime models (per-week vs permanent), one writer honoring only the older one.
- **Fix pattern:** make the periodic operation a bounded-RETENTION PRUNE, not a CLEAR — keep everything within the reader's actual horizon (here the 365-iteration walk → prune `>365d`, one day WIDER than the walk reach so a relevant entry is never pruned out from under it). DECOUPLE the genuinely-periodic BUDGET (`available` / `last_refill`) from the PERMANENT LEDGER (`used_dates`). Sweep every merge/restore path to the new model (`mergeFreezeProgress` must ALWAYS union, never drop-on-newer-refill). Pin with a behavioral test that a protected day survives a refill.
- **Prior incidents:** 2026-06-18 diagnose `f9d2e7` (D1 — commitRefill prune-not-clear + mergeFreezeProgress always-union; test `streak_decay_reckon_permanent_ledger_test.dart`). Builds on 5e8a1c (the permanent-protection reader the clear violated) + a8f3d1 (the per-week merge assumption this supersedes). Related: §2.1 (writer/reader drift — same family: two consumers disagree on a field's semantic/lifetime), §2.33 ("replaces X" refactor dropping a field readers depend on).

### 2.43 Un-debounced fire-and-forget sync fan-out → free-tier backend collapse (NEW 2026-06-27)
- **Telltale:** a burst of writes (signup onboarding, heavy logging) produces a flood of cloud calls in seconds (telemetry: ~90 `restore_op_done` in 27s from ONE signup — NOTE e5b2a9 (2026-10-01): `restore_op_done` is now logged only for ops ≥ 2 s, so that telltale no longer appears; read `restore_started`/`restore_completed` counts instead; a returning login ~190 ops), the free-tier backend collapses (`statement timeout 57014` + `WORKER_RESOURCE_LIMIT 546`), and a multi-minute TELEMETRY BLACKOUT coincides with the incident (the sink itself went down — see `feedback_backend_collapse_blinds_telemetry`). A downstream symptom (e.g. a stuck-Home skeleton) looks like a UI bug but is the collapse SYMPTOM — the UI renders fine on a healthy backend.
- **Root-cause shape:** every Hive write fires `unawaited(syncDomain())` / `unawaited(pushSnapshot())` un-debounced at ~N call-sites. A signup writes ~28 schedule rows → ~18 `syncWorkoutData` passes → ~90 cloud calls. Cloud cost scales with the NUMBER of calls, not users.
- **Fix pattern:** coalesce at the SINGLE fan-out entry point with an in-flight + dirty **do-while** (`SyncCoalescer`): `if (_inFlight){_dirty=true;return;} else do{_dirty=false;await task();}while(_dirty)` in a try/finally. The do-while (NOT "exactly one trailing pass") drains a write that lands mid-pass — a naive clear-after-pass silently loses it. Carve out the awaited/durability-critical callers to a non-coalesced `*Now()` variant. Reset every coalescer in the user-swap handler (cross-account). Kill-switch each path to verbatim pre-fix behavior. For a per-row idempotent re-upsert (the returning-login tax), add a sync-owned fingerprint index that skips an unchanged row — but NEVER a `completed`/loss-sensitive row (d9b2c5), and store the fingerprint ON CONFIRMED 200 ONLY.
- **Prior incidents:** 2026-06-27 — Unit H (`c4f8d2`, the fan-out coalescer, `sync_coalescer_behavioral_test`), H1b Part A (`b4f7e2`, the scheduled_workouts dirty-filter), H1b Part B1 (`e7c1a9`, the pushSnapshot debounce). Related: §2.13 (telemetry silently drops — same "the sink went quiet" family), `feedback_backend_collapse_blinds_telemetry`, `feedback_mistake_replan_own_pinned_antipattern` (the data-lossy delta-sync version was rejected by review).

### 2.45 Supabase dashboard Site URL overrides client `redirectTo` for email links (NEW 2026-07-22)
- **Telltale:** Forgot-password / magic-link email points to `http://127.0.0.1:<port>` or a wrong domain. The client code passes a correct `redirectTo` to `resetPasswordForEmail` / `signInWithOtp` but the link still uses the wrong base. Even a correct `redirectTo` produces a broken link if the base domain is wrong.
- **Root-cause shape:** The Supabase Cloud Auth dashboard Site URL setting (`Authentication → Settings → Site URL`) is the AUTHORITATIVE base for email-magic-link URLs, NOT the `redirectTo` parameter. The `redirectTo` only supplies the path AFTER the base. The `config.toml` `site_url` in `supabase/config.toml` only applies to local `supabase start` — the cloud dashboard setting is entirely independent and takes precedence in production.
- **Fix pattern:** Two-part: (1) update the Supabase dashboard Site URL from `http://127.0.0.1:3000` (or any wrong domain) to the correct production SPA origin (here: `https://app.icanbefitter.com`); (2) update the `redirectTo` in the client `resetPasswordForEmail` / `signInWithOtp` call to the full correct production path (here: `https://app.icanbefitter.com/reset`). Additionally, for a `PASSWORD_RECOVERY` event that fires DURING `Supabase.initialize()`, parse `Uri.base.fragment` for `type=recovery` BEFORE init — no `onAuthStateChange` subscription can exist in time to catch it.
- **Class rule:** Before touching any Supabase Auth email-link flow, verify the cloud dashboard Site URL via the Supabase dashboard UI. Dashboard config overrides `config.toml` for all cloud environments. If the dashboard says `localhost`, fix the dashboard first, then the code. For in-app recovery handling, `PASSWORD_RECOVERY` fires during init — use a URL fragment check, not an auth-state listener.
- **Prior incidents:** 2026-07-22 diagnose `e9f2a4` — forgot-password email pointing to `http://127.0.0.1:3000/reset`; Supabase dashboard Site URL was the localhost default; no in-app reset route or form existed. Fix added client redirectTo fix + `/reset` route + ResetPasswordScreen + URL fragment detection + dashboard manual step. `feedback_mistake_supabase_site_url_overrides_redirect_to.md`.
- **Later instance:** 2026-10-03 diagnose `fa621a` — the same class on a different hosted setting: `mailer_otp_length` was 8 while the client's code field allowed 6, so a real user could not enter the code that was emailed to them. The generalised rule (a value the client cannot read must not be stated or enforced, and reading the live value comes BEFORE proposing a cause) is §2.85.

### 2.44 In-flight async op + account swap → cross-account write at the SINK; resetting the dispatcher isn't enough (NEW 2026-06-28)
- **Telltale:** after a same-process A→B account swap (sign-out→sign-in, no app restart), user B's local state contains a sliver of user A's data (here: A's `coach_memory` mirrored into B's `coachBox`). Narrow + non-deterministic — needs the swap to complete during one in-flight network round-trip. The owner-guard (GuardedBox) does NOT catch it: it validates session-vs-box-owner, which AGREE post-swap (both B); it is blind to data-PROVENANCE (the in-flight RESPONSE belongs to A).
- **Root-cause shape:** an async op captures the user at entry, `await`s a network call, and on resume writes the RESPONSE to a user-scoped box resolved at write-time. If the swap lands during the `await`, the box resolves to the NEW owner but the response is the OLD owner's. Resetting the DISPATCHER (e.g. reassigning a coalescer in `_onUserChanged`) only cancels OWED/future work — it cannot cancel an already-parked in-flight op.
- **Fix pattern:** re-check identity AT THE SINK, immediately before the side-effect, using a SYNCHRONOUS accessor with NO `await` between the check and the box resolution (so they're atomic w.r.t. the event loop): `if (currentUser?.id != capturedUserIdAtEntry) { skip the write; }`. Confirm the captured baseline comes from the SAME source as the re-check (else a format mismatch false-skips the normal path — verify the entry helper returns `currentUser.id`). This is the SINK-side sibling of §2.25 (guard the side-effect sink, not the async entry).
- **Prior incidents:** 2026-06-28 diagnose `e7c1a9` (B-fix-4 — pushSnapshotNow re-checks `_supabase.currentUser?.id == userId` before the coach_memory mirror; the Hermes concurrency lens caught it after the design's own "B-fix-1 closes the leak" claim proved incomplete; the B-pass false-alarmed it via the compileDailySnapshot angle, missing the response-mirror). Related: §2.3 (cross-account Riverpod/Hive race), §2.25 (pause flag at the sink not the entry), `auth_hive_owner_agreement` SoT.
- **Later incident (2026-10-09, diagnose `d7bae4`, L1a-2 U4):** `_drainPendingExlogDeletes` iterated a COPY of `PendingExlogDeletes`, whose queue key is user-independent (`v5('workout_<date>')` + the exercise name), with no owner check, so an account swap mid-drain let the next account's identical entry be sent under the old user id or removed locally. Sink pattern applied twice: `ownerChangedSince(userId)` immediately before the cloud UPDATE AND before each local `remove` (the local queue write is a sink too), plus a queue re-read right before the UPDATE (passes are not serialised, so a re-log's `cancelFor` can land after the drain took its copy). The first owner check is only observable by switching the account right after the PREVIOUS entry's local remove (a Hive `watch` event on the queue key); a test that flips it during the UPDATE exercises only the second check (mutation M5 survived until that test existed). Test `test/sync/exlog_delete_u4_behavioral_test.dart`.

### 2.46 GoRouter clears URL fragment before any widget can read it (NEW 2026-07-23)
- **Telltale:** Password-recovery email link lands on the web SPA with a hash (`#type=recovery&access_token=...`), but the app routes to `/sign-in` instead of `/reset`. Fragment-parsing code in `SplashScreen._runDeferredInit` (called from `initState`) reads an empty `Uri.base.fragment` — GoRouter already consumed it.
- **Root-cause shape:** GoRouter's `initialLocation: '/splash'` calls `history.replaceState()` during Flutter's widget-tree mounting (inside `runApp()`), which strips the browser URL hash. Any fragment read inside a widget's `initState` (or any callback reachable from `initState`) is already too late — the fragment is gone before `initState` fires. This is NOT the same class as §2.45 (the Supabase dashboard Site URL override); §2.45 covered the LINK GENERATION, while §2.46 covers the IN-APP HANDLING of the resulting redirect. The original §2.45 fix (`b49ed15b`) correctly identified that `PASSWORD_RECOVERY` fires during `Supabase.initialize()` before a subscription can exist, and added a `Uri.base.fragment` check in the right spot relative to Supabase — but in the WRONG spot relative to GoRouter.
- **Fix pattern:** Capture `Uri.base.fragment` in `main()` BEFORE `runApp()` — the fragment is still intact at this point. Parse `access_token` and `refresh_token` from it and stash them on a static holder (`AppRouter`). After `SupabaseService.instance.initialize()`, call `auth.setSession(refreshToken, accessToken: accessToken)` with the stashed tokens (since Supabase couldn't auto-detect them — the hash was already cleared). Remove the now-stale fragment check from `SplashScreen._runDeferredInit` — it was reading empty.
- **Class rule:** Any code that reads browser URL state (fragment, query params) from inside a widget's `initState` or any `initState`-reachable callback is suspect. GoRouter processes the URL during Flutter's mount phase, BEFORE any user widget's `initState`. The only safe detection point is `main()` before `runApp()`. When reviewing fragment-parsing code, ask: "what runs between page load and this check?" — not just "is this before Supabase init?"
- **Prior incidents:** 2026-07-22 diagnose `e9f2a4` — the original password-reset flow implementation added fragment parsing in `SplashScreen._runDeferredInit` (correct relative to Supabase, wrong relative to GoRouter). Both the author and the code-review skill (lens set: writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink — NONE check timing-ordering) missed it. Fixed in 2026-07-23 diagnose `9f5c41`. See `feedback_mistake_go_router_clears_url_fragment_before_widget.md`.

### 2.47 A fix's write is placed before its own precondition is met, and a broad `catch(_){}` swallows the resulting throw (NEW 2026-08-02)

- **Telltale:** a "fix" that adds a Hive/state write inside a `try { ... } catch (_) {}` block, where the write is DELIBERATELY placed before some setup step (session open, box init, auth completion) that hasn't run yet at that call site. Source-grep regression tests pass (the write call IS present, lexically in the right place relative to sibling calls). Live data shows the field it's supposed to populate is STILL 100% null/absent for every row, including rows created long after the fix shipped. The comment next to the `catch` often reads like it anticipated *occasional* failure ("failure here is non-fatal") without anyone verifying the failure was in fact *total* and *permanent*.
- **Root-cause shape:** the write's target (a user-scoped Hive box via `wrapUserScopedBox`, in this instance) has a hard precondition — `HiveUserSession.openForUser` must have run — that is NOT met at the call site chosen. Evaluating the box getter itself throws (`guarded_box.dart:335` `StateError('HiveUserSession not opened...')`) before `.put()` ever executes. Because the write sits inside a defensive `catch (_) {}` (reasonable-looking: "don't let a telemetry-side write block the auth flow"), the throw is silent on every single invocation — not a flaky edge case, a 100%-failure-rate no-op with a green test suite. The existing regression test is pure source-grep (`src.contains(...)`, ordering assertions on string index) — this class of test is structurally incapable of detecting a runtime throw, because it never executes the code, only reads its text.
- **Why the fix's own author missed it:** the write "looks" correct by every static signal — right call, right argument, right lexical position relative to the thing it's supposed to precede. The only way to catch it is to ask "what has to be true for THIS box/state to be writable, and is that true YET at this exact call site?" — a question source-grep can't ask and a human skimming the diff easily skips, especially when the write is guarded by a try/catch that looks like ordinary defensive coding rather than a tell that the author already suspected it might fail.
- **Fix pattern:** move the write to AFTER its precondition is actually satisfied — don't write-then-hope at the earliest convenient call site, write at the earliest call site where the precondition is provably met. If the value needs to be captured earlier (e.g. a UI-only signal like a checkbox tap that has no other durable home), thread it through as a parameter to the point where the precondition holds, rather than writing directly at capture time. Add a REAL behavioral test — open a real (temp-dir) instance of the target store, drive the actual precondition-then-write sequence, and assert the value round-trips; ALSO assert the pre-fix ordering (write attempted before the precondition) reproduces the exact throw, so the test fails-on-revert. A source-grep test can stay as cheap supplementary drift protection but must not be the sole `behavioral_test_path` in `docs/sot_registry.yaml`.
- **Class rule:** any write wrapped in a broad `catch (_) {}` / `catch (e) { debugPrint(...) }` that "shouldn't block the main flow" is a candidate for this class — ask whether the catch is defending against an OCCASIONAL failure (network blip, disk full) or silently absorbing a GUARANTEED one (a precondition that's never met at this call site). When in doubt, temporarily remove the catch in a debug build / test and see if it throws every time.
- **Prior incidents:** 2026-08-02 diagnose `b3f9e7` — the 2026-05-16 fix for `users.terms_accepted_at`/`terms_version` (itself closing `2026-05-16-terms-accepted-at-dpdp`) wrote to `HiveService.instance.userBox` at CREATE ACCOUNT tap time, before `HiveUserSession.openForUser` had ever run for that session. 100% of signups in the 2.5 months since — confirmed via live SQL on the 10 most recent rows, including one from the same day as this diagnosis — landed with NULL consent columns. Nearest existing neighbors: §2.21 (user-scoped box READ before session open — this is the WRITE-side sibling) and §2.25 (guard the sink not the entry — related but distinct: §2.25 is about a mutable flag not suppressing an in-flight call, this is about a write's own precondition never being met at its chosen call site in the first place). Fix relocated the write into `_ensureLocalUser` after `openForUser` + the cross-account clear-guard, added a Google-OAuth/phone-OTP fallback in `AuthSessionBootstrapper.hydrateFromCloud` (neither path had ANY consent write), and replaced the source-grep-only regression test with `test/contracts/terms_acceptance_behavioral_test.dart` (real Hive round-trip, reproduces the exact pre-fix throw). See `feedback_source_grep_false_confidence.md` (same underlying lesson, new concrete instance).

### 2.48 A "single convergence point" comment is trusted instead of verified — the fallback wired into it silently never runs for the one path that needed it most (NEW 2026-08-02)

- **Telltale:** a fix adds a fallback/heal into a method whose OWN doc comment claims it's "the single place every X converges on" (or similar universal-hook framing) — and the fix's own line-level review (5-lens B-pass, unit tests, `flutter analyze`) all pass clean, because every line that exists is individually correct. The gap is invisible to line-level review because nothing is WRONG in the diff — the diff is just never *reached* for one specific caller. Only surfaces when someone actually traces the full call graph for the specific path the fix claims to cover, rather than trusting the target method's own doc comment.
- **Root-cause shape:** the target method (`hydrateFromCloud`, in this instance) genuinely IS the convergence point for SOME callers (email sign-in/sign-up, phone OTP — all of which get a synchronous response object right after their Supabase call and can call the enclosing orchestrator method directly). But a DIFFERENT caller (Google OAuth) uses a fundamentally different control-flow shape — a redirect that returns control to the app on a LATER frame, with its own separate re-entry point (a router redirect → a dedicated "restoring" screen) that was built at a different time by different reasoning and never wired through the same orchestrator method. The doc comment describing "single convergence point" was accurate when written (before OAuth existed, or before anyone checked OAuth specifically) and nobody re-verified it against the current call graph before relying on it for a NEW fallback.
- **Why line-level review can't catch it:** a B-pass / 5-lens code review reads the DIFF — every line added is syntactically and semantically correct Dart, calling a real method with the right arguments. There is no bug IN the diff. The defect is in what's NOT reached, which requires walking the call graph OUTWARD from every caller the fix is meant to cover, not just reading the lines that were written. This is a design/reachability defect, not a code defect — exactly the class of finding a `/code-review` B-pass is not scoped to catch and an independent plan-review round is (`feedback_plan_review_twice.md`: "verify every claim against code + live state, never subagent prose" — including your OWN prior claims from the same session).
- **Fix pattern:** for any "single convergence point" claim, verify it with `grep -rn "<methodName>(" <repo>` and confirm the call-site count and identity match every caller you believe funnels through it — don't take a doc comment's word for it, even one written by a careful prior author, and don't take your OWN earlier reasoning in the same session as verified just because you wrote it confidently. If a caller has a genuinely different control-flow shape (redirect-based re-entry vs. synchronous continuation), it very likely has its OWN separate post-action hook, and any cross-cutting fallback needs to be wired into that hook too — extract the fallback logic into a small, independently-callable public method (not left inline in the "convergence point"), and call it from every real entry, not the one method that looks canonical.
- **Class rule:** when a fix's own narrative uses phrasing like "the single place X happens" / "every path converges here" / "this is the canonical hook" — that phrase is a claim, not a fact, and needs the same live-verification discipline as a schema claim or a line-number citation (§2.9). Treat it as a testable hypothesis: grep for every real call site of the claimed convergence point, and for every caller you intend to cover, trace forward from that caller's own entry to confirm it actually reaches the convergence point (not just that the convergence point exists).
- **Prior incidents:** 2026-08-02 diagnose `b3f9e7`, Part B (Google OAuth / phone-OTP consent fallback). The B-pass code review that ran on the first implementation independently found (while investigating a different question — invocation frequency, ruling out a duplicate-stamp risk) that `hydrateFromCloud` has exactly one call site in the repo and that `RestoringScreen` calls `resolveDestination`, not `hydrateFromCloud` — but characterized it as "pre-existing doc/code drift, unrelated to this diff's own correctness," missing that one more inferential step (which auth methods actually reach `hydrateFromCloud`; is `signInWithGoogle` one of them) shows the fix's own stated purpose unmet for its named urgent case. A dedicated plan-review round (§4.12, context-blind, tasked specifically with verifying design soundness rather than line-level bugs) took that same fact one step further and caught it as blocking. Fix: extracted `AuthSessionBootstrapper.ensureTermsConsentFallback(userId)` as a standalone public method, called from BOTH `hydrateFromCloud`'s else-branch (phone OTP) AND `RestoringScreen`'s returning-user path (`_goHome` fast branch + end of `_ensureOwnershipBeforeHome` — Google OAuth's actual convergence point, confirmed after `HiveUserSession.openForUser`). New regression test asserts `restoring_screen.dart` itself references `ensureTermsConsentFallback` — a presence check, but one that pins the CALL-SITE-EXISTS invariant this class is about (the behavioral logic itself, `shouldStampFallbackTermsConsent`, was already pure-function tested and never the defective part). See `lib/features/auth/CLAUDE.md`'s "Post-auth flow" section and its corrected pitfalls-table row for the narrative-level writeup.

### 2.49 An error fallback picks the DESTRUCTIVE default — "we could not determine X" is returned as a value that positively asserts "X is absent" (NEW 2026-08-10)

- **Telltale:** a `catch` block, or a query whose empty result is ambiguous, returns a **domain value** rather than an "unknown" value — and the domain value it picks happens to be the one whose downstream consequence destroys data. Often carries a comment calling it "the conservative fallback" or "the safe default". Read that comment as a red flag, not a reassurance: ask *conservative for whom*. A default that is safe for a brand-new user is frequently catastrophic for an existing one, and vice versa — a single default cannot be safe for both, which is the tell that the state space is missing a member.
- **Root-cause shape:** three outcomes get collapsed into two. `resolveDestination` (diagnose `c2e9f4`) had: row-present, row-absent, and *could-not-read* — with the third folded into the second, so a failed profile read was reported as the positive fact "this user has no profile" and routed a fully-onboarded account into onboarding, where completing the funnel would overwrite a real profile. **Two entrances, and neither is distinguishable at the call site:** (1) the query THROWS; (2) the query returns **HTTP 200 with zero rows** because own-row-only RLS filtered a stale or not-yet-attached token — `.maybeSingle()` then yields `null`, byte-identical to "no such row". Entrance 2 is the nastier one: no exception, no telemetry, nothing to see.
- **Why review misses it:** the catch block is *present*, it *logs*, and it returns a *valid* value of the right type. Every line is correct. The defect is that the type had too few inhabitants — there was no value meaning "don't know". Type-checking, lints and line-level review are all silent on a missing state.
- **Fix pattern:** add the missing state to the union rather than overloading an existing one. In Dart, a `sealed` class makes this self-enforcing — a new subclass turns every `switch` over it non-exhaustive and **fails to compile** until each caller handles it, so no call site can silently keep the old behaviour. Then, at each call site, pick the *least destructive* action for "unknown" — for a boot/routing decision that usually means **stay put and retry**, not "guess and proceed". Harden the read too (refresh the token first, retry once) so the state is rarer, but never rely on that as the fix. Kill-switch the change (§4.6) and emit telemetry when the unknown branch fires: this class is invisible in production precisely because the failing path produces no signal.
- **Mutation-proof it, or you have not fixed it:** reverting the catch to its old return value *is* the regression, so a test must redden when you do that. On this batch that mutation initially reddened **ZERO** tests — the suite covered the predicate and the branch wiring, but nothing covered the one line whose wrong value is the bug (`feedback_mistake_guard_without_its_mirror`, second instance in the same batch). If the failing path needs live I/O to reach, extract the *decision* into a pure function (`classifyDestination`, `shouldStampFallbackTermsConsent`, `shouldRefuseOnboardingOverwrite` are the house pattern) and mutation-prove that, then pin the I/O wrapper's direction structurally — and state the scope limit in the test rather than implying full coverage.
- **Ask on every ambiguous read:** *which of these two mistakes is unrecoverable?* Route the ambiguity toward the recoverable one. A returning user sent to onboarding can lose months of data; a new user held on a spinner for one more retry loses seconds. Note this asymmetry runs the OTHER way for a guard protecting the commit: there, failing OPEN is correct, because wrongly blocking every new signup beats wrongly allowing one overwrite.
- **Prior incidents:** 2026-08-10 diagnose `c2e9f4` — third instance of the restore→onboarding misroute class (`1bfeed` 2026-05-16, `a3f6d9` 2026-08-03) and the first to survive its predecessor's fix, because `a3f6d9` fixed the *writers* while the *classifier* deciding which writer runs was the broken part. Tests: `test/contracts/local_onboarding_evidence_behavioral_test.dart`. Sibling of §2.47 (a write placed before its precondition) and §2.48 (a convergence-point claim trusted rather than verified) — all three are "the code is present and correct, and still never does the right thing".
- **Recurrence 2026-10-11 (OI-321, `clean-orphan-media`):** the DESTRUCTIVE arm of the class on the server. A per-object PRO recheck kept only `data` from a `.maybeSingle()`; two unexpired active rows (PGRST116) and ANY read failure both left `data` null, read "free", and the next line deleted a Storage object. Also a recurrence of `f2b9d4` (`ai-proxy` `checkPro`, the same missing `.limit(1)`), which a token-only bug-history grep missed. Two additions to the fix pattern: (1) **a shared helper's fail-safe direction belongs to the CALLER**: `isProUser` answers `false` on error, right for notification copy and wrong before a delete, so the fix is a three-state read (`readProState`: pro / free / unknown) and a sweep that acts ONLY on the affirmative; reusing the helper, or the OI's own "read with a limit and test for any", would have fixed the two-row case and left the error case. (2) **escalate by RATIO, not by occurrence**: a `failed` cron row creates a critical alert within the hour, so one unreadable read must not page, yet a run that cannot read most of its inputs must not end `success` either (zero deletions every day, silently); the unknown branch is recorded on `cron_call_log.error_summary` and the log, and the run ends `failed` only when at least five candidates AND a majority were undecided (`isSystematicFailure`, the `weekly-recalc` `errors > processed` idea). Tests: `supabase/functions/clean-orphan-media/logic_test.ts`, `supabase/functions/_shared/subscription_test.ts`, `test/contracts/clean_orphan_media_pro_recheck_test.dart` (a derived sweep over every user-keyed `subscriptions` chain).

### 2.50 A test asserts on a RESPONSE whose author is not the code you are reading (NEW 2026-08-16)

- **Telltale:** an assertion on an HTTP/RPC response body fails with the field simply **absent** (`Actual: <null>`), while the *status-code* assertion beside it passes. The status is right, the shape is wrong. You open the handler, find its error path, and every line you read is accurate — and irrelevant, because that handler never ran.
- **Root-cause shape:** something in front of your code answered. On Supabase that is `verify_jwt: true`: the **gateway** rejects a request with no/invalid `Authorization` header *before* the function body executes, and its error schema is not yours. Live proof, diagnose `c8f4a2`:
  ```
  gateway  → {"code":"UNAUTHORIZED_NO_AUTH_HEADER","message":"Missing authorization header"}
  function → {"error":"...","request_id":"..."}          (redeem-referral/index.ts: the 401 branch and jsonError())
  ```
  Generalises well beyond Supabase — CDNs, WAFs, rate limiters, auth middleware, load balancers and `enforce_https` redirects all answer on your behalf and none share your error contract.
- **Why review misses it:** there is nothing wrong with the code, and nothing wrong with the reading of it. The mistake happens one level up, in *which file you decided to open*. A reviewer handed "here is the function, does the assertion match it?" will confirm your framing — the input-set-width failure applied to a READ rather than a check (`feedback_green_check_input_set_width` #22).
- **The check, and it costs one command:** before reading any source that *might* author a response, `curl` the endpoint and look at the actual bytes. Then read the source that matches what came back. On this batch, one curl settled what two careful source reads had got wrong — and the fix the source reads suggested (`expect(body['error'], isNotNull)`) would have failed for the *same* reason as the original bug.
- **Fix pattern:** assert the property that holds **regardless of who answers** — here, status 401 plus `body['success'] isNot(true)`. Deliberately do NOT pin the intermediary's `code`/`message` strings: that is platform copy you do not control, so pinning it buys nothing and manufactures a false red on any vendor change. Keep the assertion falsifiable — if someone flips `verify_jwt` off and the function starts 200-ing that request, it must still redden.
- **⚠ Do NOT "fix" this by disabling the gateway check.** Turning `verify_jwt` off makes the handler's own 401 reachable and the test green, and re-creates diagnoses `7ad0c4` / `b3f0d9` (gateway auth removed with only a handler-level gate behind it). The test was wrong, not the auth.
- **Consequence worth noting:** once an intermediary rejects everything your handler would reject, the handler's own auth branch becomes near-unreachable from outside and effectively untestable end-to-end. Say so rather than implying coverage.
- **Prior incidents:** 2026-08-16 diagnose `c8f4a2` (`test/edge_functions/redeem_referral_test.dart`), which had never executed in CI because the step above it failed first and Actions halts a job at its first failed step — so check *whether a failing test has ever run* before assuming a regression. Sibling of §2.48 (a claim trusted instead of verified); same session as diagnose `b6e1d4`, where the identical verify-one-hop error appeared on a Hive accessor chain.

### 2.61 Prose that DESCRIBES a state, persisted without the state itself, is undetectably stale (NEW 2026-09-06)

**Bug ID:** `c5a8f3` · **Test:** `test/contracts/deload_reason_staleness_behavioral_test.dart` (deleted 2026-11-02 with the deload "why" feature, train-header-b2; the class stays valid)

A writer persists a human-facing sentence ABOUT some state — an explanation, a
summary, a status line — and stores only the sentence. Nothing can later tell
whether it still describes anything, because there is no machine-checkable fact
beside it to compare against.

**The trigger phrase:** *"we stamp a one-liner explaining X"*. Ask immediately:
what happens to that string when X changes, and what would DETECT it?

Here `deload_reason_phase_<P>` held the reason a week-4 deload was kept or lifted.
Neither the writer nor the reader was wrong in isolation. The drift came from
THREE other paths that rewrite the plan, plus an idempotency flag guaranteeing the
prose is written at most once per phase — which is exactly what makes it unable to
track anything afterwards. Nothing in `lib/` deleted the key. Result: a `DELOAD`
node above "Working week — you've recovered", permanently.

**Fix pattern.** Persist the machine-checkable FACT alongside the prose, and have
the READER re-validate against live state before rendering. Guard at the reader,
not with a deleter per mutating path — there were three, and a fourth added later
would owe one silently with no gate to notice. **And validate against whatever the
DISPLAY reads**: here the strip renders the plan blob while the reason reader
derived its phase from the scheduled rows, so validating against rows would have
let the line contradict the node directly above it.

**Tell:** a `put(key, someString)` whose value was computed from state the key does
not also record.

### 2.62 A DECISION boolean reused as an EXPLANATION (NEW 2026-09-06)

**Bug ID:** `d9e1b4` · **Test:** `test/contracts/deload_reason_test.dart` (deleted 2026-11-02 with the deload "why" feature, train-header-b2; the class stays valid)

A flag is computed to make a safe choice, then reused to choose user-facing copy.
The choice is correct for every reason the flag is false; the sentence is correct
for only one of them.

`notBackstop` was false in THREE worlds — no deload ever recorded, one overdue, a
corrupt future marker. All three should keep the deload, so the decision was right.
The copy was written for "overdue", and the backing key has exactly one writer in
the repo and is never synced or restored — so on a user's FIRST ever evaluation it
is null, and a user in block ONE read *"you're two blocks in."*

**Method.** For every user-facing string selected by a boolean, **enumerate what
else makes that boolean take that value.** If more than one thing does, the copy
needs a distinction the decision did not. The distinguishing input usually already
exists a few lines up — here `markerPhase` was read, used, and discarded.

**Where it hides:** ship-dark flips. This copy had never rendered, so it had never
been reviewed; the flip commit is where every string a flag makes reachable
becomes new code. ⚠ A diagnose-doc sentence — *"no new copy reaches a user"* —
exempted all five branches from two prior review rounds. True of the guard being
added, false of the flip being performed.

**Tell:** a ternary or if-chain over a flag whose name is a negation
(`notX`, `isNotY`, `cannotZ`); such a name almost always covers several worlds.

### 2.51 Moving data out of a wholesale-replaced container into another wholesale-replaced container (NEW 2026-08-26)

- **Telltale:** a setting the user changed on device A is missing after device B syncs — and nothing errored, nothing was overwritten with a *wrong* value, the key is simply **gone**. Both devices "work". The loser is always whichever device wrote second, so it looks intermittent and user-specific.
- **Root-cause shape:** a value is stored as a key inside a container that is REPLACED, not merged, on write — and the writer legitimately holds only PART of the truth. A JSON blob is the obvious case. **A jsonb COLUMN is the non-obvious one**: PostgREST's upsert emits `ON CONFLICT DO UPDATE SET col = EXCLUDED.col`, which is assignment. A partial upsert protects sibling *columns*; it does nothing for the contents of one jsonb column. OI-98 hit this **twice** — once in `snapshot_json`, and again in the dedicated column it was moved to as the fix.
  ```
  device A stores {streak_alerts:false}  -> column = {streak_alerts:false}
  device B stores {weekly_recap:false}   -> column = {weekly_recap:false}   <- A's key deleted
  ```
- **The question that finds it in one line:** *can the writer ever hold fewer keys than the store?* If yes, a wholesale write is a deletion. In this codebase the answer was yes and ordinary — the settings screen seeds its map from `read()` (`{}` on a fresh device) and each toggle adds ONE key, so a one-key map is the normal case, not an edge case.
- **Why review misses it:** the fix *looks* like the textbook remedy — "stop putting authoritative data in a derived blob, give it its own column" — and it is, right up to the write semantics. Two independent review rounds passed the design before a third caught it. **When a batch fixes a named bug CLASS, ask explicitly whether the replacement re-creates that class in its new shape.**
- **The fix shape:** make the write per-key additive. In Postgres that is a merge expression the client cannot express through PostgREST, so it lives in the database — `ON CONFLICT DO UPDATE SET col = COALESCE(existing,'{}'::jsonb) || EXCLUDED.col` behind a `SECURITY INVOKER` RPC keyed on `auth.uid()`. Do **not** "fix" it by padding the client's map to the full key set: that fabricates values the user never chose, which is the same bug pointing the other way (and was rejected in review on this batch).
- **The testing lesson, which is the transferable half:** the suite that missed this was already mutation-proven — it exercised the RESTORE path and the emission, and **nothing asserted the shape of what the client SENDS**. For any batch that changes a cloud write, extract the payload builder as a pure function and assert over it, *including which keys are ABSENT*. Ref: `test/contracts/notification_prefs_round_trip_behavioral_test.dart`, diagnose `e4a1b7`, `feedback_mistake_guard_without_its_mirror` #17/#18.

### 2.52 A call site is deleted for ONE of its consumers while a second consumer, out of sight, still needs it (NEW 2026-08-26)

- **Telltale:** a compile/type error naming an identifier you are certain you removed on purpose — `Cannot find name 'snapshot'` — pointing at a line you never edited, often dozens of lines below your diff. Or, worse, no error at all: in a dynamically-typed or untyped path the second consumer silently reads `undefined`.
- **Root-cause shape:** the deleted call served **two purposes**, and you enumerated its *purpose* rather than its *consumers*. On OI-98 a per-user `user_daily_snapshots` query fed BOTH the notification-preference check (which moved to a shared helper) and the weight/target values the push copy quotes. Replacing the first and deleting the query orphaned the second, 60 lines further down.
- **The check, and it is one grep:** before deleting a binding, grep the file for the **binding name**, not the feature name. `grep -nE "(^|[^.\w])<var>\b" <file>` — every hit is a consumer you own. Do it for every variable the removed block introduced (`snapshot`, `snapErr`, the destructured names), not just the one you were thinking about.
- **Why review misses it:** the diff reads as a clean substitution — a per-user query replaced by a batched helper, strictly better. Nothing in the removed hunk hints that something 60 lines away depended on it, and a reviewer reading the hunk sees only the hunk.
- **⚠ Environment caveat that makes this class expensive here:** there is **no Deno on the dev machine**, so nothing type-checks `supabase/functions/` locally — not `flutter analyze`, not the pre-commit gates (Dart source-greps), not pre-push. The `deno-edge-functions` CI job (`test.yml:120`) is the ONLY type-check, so an EF orphan is invisible until after the push lands. For any Edge Function edit, treat the by-name grep above as mandatory rather than as a nicety, and expect CI to be the authority. Diagnose `e4a1b7`.

### 2.53 A MIRROR harness stops modelling production, so it is green in every world (NEW 2026-08-28)

- **Status (Unit 1B-F, 2026-11-12):** the mirrors this class names (`CascadeTracer`, `QueryV4Mirror`, the scorecard) were deleted with the cascade; the gates now run the real `generateV4` (`core_list_pool_gate_test.dart`, the golden, the CI hard test `r6_removed_runs_*`). The lesson stands for any new harness: do not add a mirror back.

- **Telltale, and it is unmistakable once you look for it:** you toggle the input the
  batch exists to ship, re-run the measurement harness, and the numbers come back
  **byte-identical**. Not close — identical. On OI-89 the 606-persona scorecard
  reported the same equipment figures with `enable_equipment_capability_floor` ON and
  OFF, because `CascadeTracer` + `QueryV4Mirror` (mirrors of the production selector)
  had never modelled capability at all.
- **Root-cause shape:** a mirror drifts from its original **silently**, because nothing
  fails when it does. The repo had already learned half the lesson —
  `universal_pool_mirror_test.dart` pins the pool DATA equal between the two — but
  nothing pinned the mirrors' BEHAVIOUR. The data pin caught a pool edit instantly;
  the behaviour gap survived four review rounds and a full ×2-reviewed plan.
- **The check, one line:** run the harness with the new dependency REMOVED or toggled
  and diff. Identical output ⇒ it cannot see that dependency. Same test as
  `feedback_bad_news_vs_no_news.md` names for its class, which is a hint they share a
  root: *a signal that cannot vary cannot inform.* Cheaper still: **write down the
  number you expect to move BEFORE running.**
- **The fix shape:** when you add a filter to production, add it to every mirror in the
  SAME commit, and thread the same parameter type (`Set<String>?` with null = do not
  enforce) so the two cannot disagree about the off state.
- **Why review misses it:** reviewers read the production diff. The mirror is test
  infrastructure, it was correct when written, and its staleness is invisible in any
  diff that does not touch it. Ref: OI-89, diagnose `f7b2c4`.

### 2.132 An invariant is GREEN while the thing it protects is broken, because it describes the ingredients and not the output (NEW 2026-08-28) (was 2.54; renumbered 2026-10-25)

- **Telltale:** a freshly-written invariant test passes, and the user-visible failure it
  was written to prevent happens anyway. On OI-89, "every movement pattern holds ≥3
  rows performable at the bodyweight baseline and ≥1 at the un-excludable floor" went
  green — and the generator left **331 empty slots**, all bodyweight-tier, in exactly
  the six patterns that had been taken to exactly 3.
- **Root-cause shape:** the invariant is a statement about the **data**; the failure is
  a property of the **consumer running over that data**. Here the generator dedups on
  `pickedNames` across a whole plan, so a 3-row pool is exhausted inside one week, and
  `suitableFor` narrows it further for advanced users (147 of the 331). Both statements
  were true simultaneously — the rows existed and the slots were empty.
- **The check:** assert on the CONSUMER'S OUTPUT, not on the ingredient count. And
  calibrate the threshold against something that already works rather than picking a
  round number: the patterns with no empty slots had 5–6 rows, so 3 was never going to
  be enough, and no amount of re-reading the invariant would have said so.
- **The generalisation worth carrying:** "enough X exist" and "the thing that consumes X
  succeeds" are different claims. Whenever you write a test of the first shape, ask
  what the second one would assert and whether anything asserts it. Ref: OI-89,
  diagnose `f7b2c4`, `feedback_green_check_input_set_width.md` #26/#27.

### 2.133 A deliberately SCOPED capability, wired to an UNSCOPED surface (NEW 2026-08-28) (was 2.55; renumbered 2026-10-25)

- **Telltale:** a user changes a setting, the app confirms it ("Reschedule Workouts?"),
  and nothing observable changes. No error, no warning — the write succeeded, the sync
  succeeded, the regeneration ran.
- **Root-cause shape:** the FEATURE was deliberately scoped (OI-89 confined the equipment
  capability floor to the bodyweight tier — a reviewed, correct decision), and then the
  UI that collects its input was shipped **unscoped**. `tierOwnableItems` returned 13
  chips for a `home_dumbbells` user whose tier the model never reached. Collect-but-ignore.
- **Why BOTH review passes missed it, and this is the transferable half:** the ×2 plan
  review and the B-pass both examined the bodyweight tier — *which is exactly where the
  feature works*. Reviewing the scoped case confirms the scoping; it can never reveal
  that the SURFACE is unscoped. **When a change is deliberately scoped, enumerate where
  its entry points appear and check the COMPLEMENT of the scope.** One line of arithmetic
  (`tierOwnableItems('home_dumbbells')` is non-empty) would have shown it.
- **The second trap, which is why a one-line fix would have failed:** there were TWO
  independent causes and either alone is a no-op. The producer returned `null` above the
  tier, AND the consumer's own tier filter dropped the rows regardless. A fix for one,
  tested against the other still in place, looks correct and does nothing. **Count the
  gates between the input and the effect before believing one edit closes the path.**
- **Third, generalisable beyond this feature:** removing a scope guard can make a
  previously-unreachable branch reachable. `EquipmentVocab.effectiveItems` fails OPEN
  (every canonical token) on an unknown tier — harmless while the bodyweight gate stood
  in front of it, and a barbell-to-a-beginner hazard the moment the gate went. **When
  deleting a guard, ask what the guard was standing in front of.**
- Ref: OI-144, diagnose `a9e3c7`, `feedback_mistake_guard_without_its_mirror` #17.

### 2.56 An inherited environment variable INVERTS a test's assertion instead of misdirecting it (NEW 2026-08-30)

- **Telltale:** a test asserting that a guard REFUSES something starts failing, and the
  guard is working perfectly. Exit codes flip from deny to allow. It reproduces for one
  operator and not in CI, not on a colleague's machine, and not after a reboot — because
  the variable lives in one shell.
- **Root-cause shape:** a parent process hands a spawned child an environment containing a
  variable the child TRUSTS. The child then does the right thing for the environment it
  was given. Three instances so far, all in this repo's own tooling: `GITHUB_EVENT_PATH`
  (`c3f8e1`), `GIT_DIR`/`GIT_WORK_TREE`/`GIT_INDEX_FILE` (`4f2a9e`), and the two operator
  escape hatches `ALLOW_RAW_GIT` / `FOUNDER_APPROVED_NO_VERIFY` (`d81f3c`).
- **The distinction that matters diagnostically — MISDIRECT vs INVERT.** A leaked
  `GIT_DIR` makes the child operate on the wrong repository: loud, weird, obviously
  environmental, and you go looking at the environment quickly. A leaked permission flag
  makes the child *correctly* allow what the test expects it to refuse. Nothing looks
  environmental. The failure message says the safety guard did not fire, so the natural
  reading is "the guard regressed" — and for a guard whose whole job is to block a bypass,
  the remedy that suggests itself is the very bypass it exists to prevent. **Ask which of
  the two shapes you have before believing the failure is about your diff.**
- **Why the earlier fixes did not generalise, which is the transferable half:** the first
  two leaks were both variables set by a MACHINE — git exports its own into every hook,
  Actions exports its own into every job. That set has a manifest; you find it by asking
  *what does the runner export?*, and the completeness of the answer makes it feel like
  the whole job. The third set is written **by a person, on the command line**, and in
  this case specifically at the moment they are about to run the integration merge that
  spawns the gate. **Enumerating an environment means asking BOTH questions: what does the
  machine write, and what does a human write?** The human-written set is smaller and far
  easier to forget precisely because nothing enumerates it for you.
- **Investigation, in one command:** `grep -n "env\[" <the consumer script>`. Enumerate
  what the CONSUMER actually reads before deciding what the producer must strip. In
  `d81f3c` that single grep returned the whole answer (exactly two reads) and also proved
  the consumer had no CI branch — which is what made collapsing two duplicate scrub lists
  into one provably safe rather than merely tidy.
- **Count the seams before believing one edit closes the path.** `d81f3c` had TWO
  independent leaks on one route: the merge-time catalog walk, and the test file's own
  private, narrower copy of the scrub. Either alone reproduces the failure, and the second
  was the likelier route (it fires for anyone running `flutter test` in that shell, with
  the walk nowhere in the picture). Fixing only the first — which is how the task was
  scoped — would have looked correct and left the leak live. Proven by mutation: reverting
  only the delegation, canonical scrub left fixed, still reddened 2 tests.
- **Fix pattern:** scrub at the producer with `includeParentEnvironment: false`, match
  complete variable names by `==` and prefixes by `startsWith` (never widen an exact name
  to a prefix — it silently eats `ALLOW_RAW_GIT_LEGACY`), and where N copies of the list
  exist, COLLAPSE them rather than syncing them. Give the spawn helper an optional
  parent-env parameter: Dart cannot mutate `Platform.environment`, so without that seam
  the leak is unreachable from a test and can only ever be found in production again.
- **Regression test shape:** spawn the real consumer with a synthetic parent env carrying
  the variable and assert the refusal still holds. A test that only passes when the
  variable is absent asserts nothing about the one machine state that matters.
- **2026-10-06, fifth instance (`e6c4a9`) — the leaked variable was the repo's OWN recursion guard, set by its OWN tooling on the very
  process that selected the test.** `scripts/contract_sweep.dart` sets `CONTRACT_SWEEP_NESTED=1` on the nested `flutter test` it
  runs; the test it selects whenever a push touches `docs/sot_registry.yaml` runs the REAL sweep runner against a fixture, which took
  the "nested" branch and skipped: 5 of 7 tests failed on every such push. **A guard variable is a control variable too: whatever a
  tool sets to protect itself from recursion is inherited by every test the tool runs.** The earlier fixes each added names to ONE
  hand-copied list; about 35 spawn tests still kept their own narrower copy of the canonical scrub, and about half of the 126 spawn
  sites inherited the whole parent environment.
- **The structural fix, and what the first attempt at it taught (transferable):** (1) ONE helper (`test/helpers/spawn.dart`) owns BOTH
  halves of a spawn, the clean environment and the failure report (class 2.90), so a future test gets both by routing through it;
  (2) completeness of the control-variable list is DERIVED from what the scripts READ, classified by hand and checked in both
  directions (found ⊆ classified, classified ⊆ found, the STRIPPED set equals what the scrub removes), with floors, a per-arm anchor
  and an allow-list for each read a scan cannot resolve (`test/contracts/spawn_env_manifest_test.dart`); (3) **run the prototype scan on
  the real tree and read what it did NOT find**: the first prototype missed `ANDROID_DEVICE_ID` because an `echo "...; X=1"` line
  looked like an assignment (fix: blank quoted text before matching assignments, treat every default-idiom read as a candidate), and
  the real run of the finished scan found a name the plan had missed, `USDA_API_KEY`, in a Node helper that `git grep` prints only as
  `Binary file .claude/build_food_db_v2.js matches` with no line content (the plan's author read past that line; use `git grep -a`
  or read the file when a census must be complete); (4) the recursion guard moves from "inherited" to "declared" (a test that executes the real pre-push hook or spawns
  the sweep runner must set `CONTRACT_SWEEP_SKIP` or pass `--flutter-bin`), pinned with a detector that requires a REAL declaration:
  a `reason:` string that merely names the variable satisfied the first version, and deleting the real declaration left it green.
- **Two absorbed-mutation shapes this batch measured:** a poisoned-parent regression passes VACUOUSLY if the seam that injects the poison
  is dropped from the call (the poison is then never in the parent): give the test PRECONDITIONS (the poison survives the old filter, the
  helper's environment for the same parent lacks it) and pin that the call passes the seam; and a helper whose `extra:` merge can carry
  a whole-parent map puts every control variable back, so a control variable in `extra` throws unless the scenario names it
  (`allowControl`).
- **Honest limit:** the manifest covers what the repo's own code reads. Variables an external tool reads (git's `HOME` / `~/.gitconfig`,
  `XDG_*`) are not derivable from the repo's sources; `EMAIL` is hand-listed, a scenario that needs the rest pins or removes them.
- Ref: diagnoses `e6c4a9` (2026-10-06), `d81f3c`, `4f2a9e`, `c3f8e1`, `d9e4b1` (concept `git_hook_env_leak`);
  `feedback_mistake_guard_without_its_mirror` #20;
  `test/contracts/git_safety_hook_integration_test.dart`,
  `test/scripts/regression_catalog_lib_test.dart`,
  `test/contracts/spawn_helper_test.dart`, `test/contracts/spawn_env_manifest_test.dart`,
  `test/scripts/contract_sweep_e2e_test.dart` (the poisoned-parent regression).

### 2.57 A citation is checked in ONE direction only — the claim is never verified against what actually happened (NEW 2026-08-30)

- **Telltale:** a commit message (or a diagnose-doc, or an agent's own summary)
  says "closes OI-NN" / "fixes X" / "done", and later — sometimes much
  later — the thing it claims to have finished is still open. No error, no
  test failure, no gate output. The claim simply went unchecked.
- **Root-cause shape:** a validation gate exists, but it only fires when the
  ARTIFACT being closed is touched. `check_closes_oi_cited.dart` enforces
  `status-change => citation` — it demands a citation whenever the board
  moves OPEN to CLOSED — and opens with `if (nothing staged for the board)
  exit(0)`. That guard is correct for what it checks and is also the whole
  gap: a commit that CITES a close without performing the board write
  touches no board file, so the gate never looks. **A one-directional
  contract reads as complete because the other direction was never asked
  for.** Measured across this repo's own history, not assumed: of 65 OIs
  some commit declared closed via `closes-oi:`, 2 disagreed with the board.
- **Two DISTINCT failure shapes hide inside "the citation was wrong," and
  conflating them sends the fix in the wrong direction.**
  - **Zero work performed (OI-150).** The fix shipped, merged, went green on
    every CI job — and the board write was simply never done. An agent then
    asserted "closed" in its own summary on the strength of the merge alone,
    which is the tell: a dense pile of proof about the FIX is not proof about
    the BOARD, even when they share a name. Unambiguous once checked: the
    cited entry is not `CLOSED`, full stop.
  - **Real work, wrong scope (OI-58).** The commit's own body was precise
    about what it did and did not close ("OI-58b … remains OPEN and is not
    claimed here"), and STILL cited the two-part PARENT ticket in its
    trailer. This is not fabrication — genuine, tested, verified work landed
    the very next day — but the citation named a broader entry than what was
    actually closed, and the board's prose describing the other, still-open
    half went uncorrected for 33 days. **The fix for this shape is not
    "trust the commit body's nuance," it is "cite the specific entry the fix
    actually closes."** A citation against a bundled ticket should wait for
    the whole bundle, or the ticket should be split so a partial citation can
    be exact.
- **A downstream document can carry the identical defect independently.** A
  companion per-batch closure ledger (`gate-input-family.closure.yaml`) had
  its own entry for the same sub-problem frozen at `terminal_state:
  upstream_blocked` for 34 days — directly contradicting its OWN file
  header, two lines above the entry, which already said "closed in code."
  One correct sentence and one stale field sat next to each other in the
  same document. **A written justification does not update itself just
  because it is true elsewhere in the file.**
- **Fix pattern:** build the MIRROR gate — `citation => status-change`, not
  only `status-change => citation` — and run it at the point where the whole
  claim is visible at once. For a citation spanning multiple commits (a
  batch that fixes in one commit and closes the board in the next, which
  this repo's own §4.3 recommends), that point is the MERGE, not the
  individual commit: `check_closes_oi_performed.dart` reads `HEAD^1..HEAD^2`
  and checks every `closes-oi:` brought in against the board's state AT
  the merge, matching the placement `check_plan_review_record_exists.dart`
  already uses for the identical reason. Keep the two failure shapes
  SEPARATE in the gate's output — "the board disagrees" (block) versus "the
  board has never heard of this number, likely a renumber or typo" (warn
  only; this board has been renumbered on a branch six times, and blocking
  on a dangling reference trains people to bypass the gate).
- **Mutation lesson layered on top, same batch:** the merge-detection guard's
  first mutation attempt was ABSORBED — every test stayed green with the
  guard removed, because a downstream git call fails for an unrelated reason
  on the same input (`HEAD^2` cannot resolve off any single-parent commit
  regardless of whether the guard ran), and a pre-existing fallback caught it
  with the identical exit code. Confirmed absorbed by manually neutering the
  guard and running the suite BEFORE trusting the green — not skipped past.
  Fixed by asserting on OUTPUT rather than exit code: the real guard exits
  silently by design; the absorbed path prints a message. **Two different
  code paths can produce the same exit code for different reasons, and exit
  code alone cannot tell you which one ran.**
- Ref: OI-150, OI-58, diagnose `e2c481` (concept `closes_oi_citation_unverified`);
  `feedback_mistake_unverified_done_claims.md` — harness memory ONLY, not
  committed to this repo's `memory/` (verified: only
  `feedback_worktree_per_session.md` is), the identical trap rule 21 already
  flags for `feedback_source_grep_false_confidence.md` — don't burn a search
  on it here;
  `test/scripts/oi_closure_lib_test.dart`,
  `test/scripts/closes_oi_performed_e2e_test.dart`.

### 2.58 N providers read ONE store independently; the invalidation list forgets one, so two screens visibly disagree about the same key (NEW 2026-09-02)

- **Telltale:** two surfaces render the SAME underlying field differently in the
  same session — Home shows "UPENDRA", the Profile tab shows "User", Edit
  Profile is blank. Reading the code makes it look impossible: all three read
  `userBox['profile']['full_name']`. **"One screen is right and another is
  wrong about the same key" is not a read bug — it is a staleness bug**, and
  the question to ask is not *what does each read* but *when did each last
  read, and what made it re-read*.
- **Root-cause shape:** an async hydration (cloud restore) lands AFTER first
  paint. A returning user takes the background-restore branch
  (`restoring_screen.dart` `_goHome`, `isReturning` true) and reaches /home
  while the restore is still in flight, so every provider built in that window
  caches a pre-hydration snapshot. Recovery is wired as a
  **hand-maintained list of consumers to invalidate** — and the list omitted
  `userProfileProvider`, which four screens depend on. Home listed the three
  providers it renders, healed, and looked correct; everything reading the
  omitted one served the pre-restore map for the rest of the session.
- **Why it survives review:** the omission is invisible in the diff (nothing is
  wrong with any line), invisible to the type system, and invisible to a
  targeted test. It is only visible by asking "who else reads this?" — and an
  enumeration from memory will miss one. Use a SEARCH: `grep -rn
  "getProfile()" lib/`. This batch's author enumerated three readers, wrote
  "nothing exposed is left unfixed", and had missed a fourth
  (`profileCompletenessProvider`) that rendered a permanently wrong completeness
  percentage on the same screen as the wrong name.
- **Diagnostic that settles it in one query, when a probe exists:** compare the
  probe's timestamp against the hydration's. Here `restore_started`
  19:23:23.492 → probe `rawName=<null>` 19:23:27.267 → `restore_step_done`
  19:23:31.194: **the read beat the restore by 3.8 s.** A symptom probe that
  reports only "the value was absent" CANNOT distinguish "the fetch failed"
  from "the read was early" — do not read it as evidence for either. Add the
  discriminator (an in-flight flag / tick value) rather than reasoning about it.
- **Fix pattern — shorten the list rather than lengthen it.** Make the derived
  readers actually DERIVE from one source provider (`ref.watch(theSource)`), so
  invalidating the source cascades and two screens cannot hold different
  answers. Then register the recovery hook where the lifecycle already lives
  (a shared mixin), not per-screen: a per-screen list is a thing to remember,
  and a forgotten entry in such a list IS this bug.
- ⚠ **The companion trap, and it bit this very fix (see also the code-review
  skill's lens 6 "trigger provenance"):** moving that listener into the shared
  mixin made every tab's existing invalidation set fire from a NEW trigger.
  One of them (`aiBreakdownProvider`) has an observer that reads its
  non-null→null transition as "the user committed or cancelled" and pops the
  Log Food sheet — correct for a retry TAP, false for a background tick, which
  would have discarded a just-generated AI analysis silently. **A provider set
  assembled under "safe when the user taps retry" is not validated for "safe
  when anything fires it."** Split the seam (`invalidateOnBackgroundRestore`
  defaulting to `invalidateOnRetry`) instead of widening the set. Before
  wiring an automatic trigger to an existing set, run `grep -rn "ref\.listen\b\|ref\.listenManual\b" lib/`
  and ask of each hit: does this observer infer USER INTENT from a change?
- ⚠ **A controller is not a provider.** A `TextEditingController` seeded once in
  `initState` cannot heal when the provider later does; and if a validator
  refuses the empty value (`_save()` here rejects a blank name), the user is
  locked out of saving anything until they navigate away and back. Re-seed via
  `ref.listenManual`, guarded by an explicit "user edited" flag — inferring
  untouched from `text == seeded` cannot see a user who retyped the same string.
- **Prior incidents:** diagnose `b3c9d4` (2026-09-02) — this one, fixed by
  deriving 4 providers from `userProfileProvider` + moving the tick listener
  into `HiveTabScaffoldMixin`. Predecessor `d4e9a2` (2026-08-30) misdiagnosed
  the SAME symptom as a token/RLS retry failure and shipped a fix that was
  deployed and never executed — its telemetry stayed silent for three days
  because the live restore path (`path=singlecall`) bypasses the helper it
  patched. **Absence of a new fix's telemetry is a signal, not silence.**
  Tests `test/contracts/profile_provider_single_source_test.dart`,
  `test/contracts/background_restore_test.dart`. SoT concept `user_full_name`.
  **4th/5th incidents (2026-09-28, diagnoses `9c8958`/`bae4dd`) — same class,
  DIFFERENT trigger and discovery path**: not a restore-timing race, a plain
  omission from `DayRolloverObserver._doRolloverWithRef`'s ~24-provider
  hand-maintained invalidation list. `streakFreezeProvider` and
  `weeklyNutritionProvider` were BOTH absent entirely — founder observed the
  streak-freeze case directly ("had to close the app and restart it"); the
  weekly-nutrition case was found by the founder's own follow-up request to
  audit the app for "possible areas where we might have missed" this exact
  class, confirming the "who else reads this Hive value, and does rollover
  reach them" question generalizes as a systematic audit, not just a
  post-review grep. Two OTHER candidates the audit fork flagged
  (`WeightHistoryNotifier`, `UserStatsNotifier`) were independently verified
  and ruled OUT before being counted — a multi-agent survey's finding is a
  hypothesis, not a fact (see `feedback_audit_findings_require_live_verification.md`).
  Tests `test/contracts/day_rollover_provider_invalidation_behavioral_test.dart`
  (Test D/E).
  **6th incident (2026-10-03, diagnose `c7e3a9`) — the insight derived from a
  `ref.read`, so a day swap refreshed the Today card but not the insight
  sentence on the same screen.** 21 writers invalidate `todayWorkoutProvider`;
  only 7 files also invalidate `aiInsightProvider`. Fixed by DERIVING
  (`ref.watch(todayWorkoutProvider)`), not by adding a list entry. Red flag:
  a `Notifier.build` that `ref.read`s a row some OTHER provider already
  exposes is a forgotten-list bug waiting for its next writer. Test
  `test/contracts/ai_insight_follows_today_row_test.dart`.

### 2.59 A gating read discards its `error`, so the FAILURE path grants access instead of denying it (NEW 2026-09-03)

- **Telltale:** a paid-feature gate that "works" in every test and every manual
  check, because every test and every manual check has a HEALTHY database. The
  defect only appears when a query fails — and when it does, the user gets
  MORE access, not less. Symptom in the wild is usually a cost anomaly or a
  free user holding a PRO artifact, never an error report, because the grant
  path is silent by construction.
- **Root-cause shape:** `const { count } = await supabase…` with no `error`
  binding. supabase-js **RESOLVES** on a PostgREST failure (it does not reject
  — `feedback_postgrest_builder_no_catch.md`), so `count` is `null`, and a
  downstream `(count ?? 0) === 0` reads that null as "zero rows so far", which
  is exactly the permissive branch. The outer `try/catch` cannot see it either.
  Real instance (`e4d1b7`): `isFirstReport` went TRUE on a failed count, the
  `!hasPro && !isFirstReport` gate did not fire, and a FREE user received an
  unbounded Gemini 2.5 **Pro** report.
- **The mirror question, which is where these are actually found:** the guard
  is usually ALREADY PRESENT on a sibling query in the same function. In
  `e4d1b7` the subscription query eleven lines above destructured
  `error: subError` and used it. **Grep the enclosing function for the other
  `await`s before concluding the author did not know the pattern** — they did;
  they applied it to one of two reads.
- **Second half, and it is the half that gets missed:** find the read's
  **WRITER** too. If the writer's result is also discarded, a silent insert
  failure pins the counter at its permissive value FOREVER, so fixing the
  reader alone leaves the gate open. Same instance: the sole
  `channel='weekly_report'` insert discarded its result.
- **Fix shape:** destructure `error`; on error take the DENYING branch; log
  with an identifier so the denial is attributable. State the compound case in
  the diagnose-doc — if BOTH reads fail, a legitimate paying user is now
  denied, which is the correct trade but is a real cost and must be written
  down rather than discovered later.
- **Where else to look:** `grep -rn "const { count" supabase/functions/ | grep -v error`
  and the same for `{ data }`. Tracked as OI-157's neighbourhood; the wider
  rate-limit matrix (lens L29) is the systematic version of this question.
- **Regression test:** `test/contracts/weekly_report_pro_gate_writer_to_reader_test.dart`
  (pins the fail-closed ternary AND the writer's destructure).

### 2.60 A validator SKIPS its real check when a field is unparseable, and reports PASS (NEW 2026-09-03)

- **Telltale:** a citation, path, or symbol is flat wrong, and a gate that
  exists precisely to verify that field ran over it and said **PASS**. Reading
  the gate's source shows nothing broken — because nothing IS broken; the
  value simply never entered the branch that checks anything.
- **Root-cause shape:** the validator has a "skip what I cannot parse" arm.
  `check_sot_registry_parity.dart` verifies a `method:` field ONLY when it
  parses as a bare identifier or dotted path; anything else is treated as
  prose and the symbol check is **silently skipped**, leaving only
  file-exists + line-in-range. Real instance (B-pass `db5584050b6b` Finding 1):
  a `writers:` entry cited `migrations/052:82-85` — a **comment block**, in a
  file containing no `INSERT` at all — and passed, because
  `"subscriptions table — payment path inserts rows"` is prose. Both legs the
  gate DID check were trivially true of a comment.
- **Why it survives review:** the field looks checked. A reviewer sees a gate
  named for exactly this, sees it green, and moves on. The PASS from "verified"
  and the PASS from "skipped" are byte-identical.
- **How to detect:** for any citation living in a gated field, ask **"could
  this gate's PARSER read this value?"** — not "did the gate pass". Cheap test:
  put a deliberately absurd value in the same field shape and see whether the
  gate notices. If it still passes, the field is unchecked in practice.
- **Sibling instances in this repo, same shape:** Gate 33's allowlist maps a
  filename to a free-text reason nobody parses, which is how six gates ended up
  wired into no runner at all (OI-155); and OI-100's `prior_art_checked:` must
  reference a verified artifact rather than free text.
- **Fix shape (for the citation, not the gate):** name the real writers by
  `file:line` per §4.1 and re-grep them. Fixing the GATE — making an
  unparseable value a FAILURE rather than a skip — is a separate, wider change
  with its own blast radius; file it rather than bundling it.

### 2.63 A test bounded by something it does not control — no explicit budget, and a local run that SKIPS while reporting green (NEW 2026-09-07)

- **Telltale:** CI fails with a bare
  `TimeoutException after 0:00:30.000000: Test timed out after 30 seconds`
  naming **no function, no URL and no elapsed time** — and the same job passed
  on the previous runs. Then the obvious next move, running the file locally,
  reports `+1: All tests passed` and you conclude the fix works.
- **Root-cause shape, part 1 — the missing budget.** Dart's default per-test
  timeout is **30 s**, chosen for unit tests. A file making LIVE network calls
  (an Edge Function, a model generation) inherits that default silently, and
  the HTTP client underneath usually has **no timeout at all** — so a slow call
  consumes the test budget and the harness, not the caller, reports the
  failure. The harness knows nothing about which call was slow, so it cannot
  say. **A timeout that reports nothing is NO NEWS**, indistinguishable from
  every other hang (see the bad-news-vs-no-news class).
- **The fix is TWO budgets and their ORDER, not either number.** Give the HTTP
  call an explicit `.timeout()` whose `onTimeout` **throws** a message naming
  the function, the budget and the elapsed wait; give the file an `@Timeout`
  that is LARGER. If the test budget is smaller it wins the race and you are
  back to a message that names nothing. ⚠ Make `onTimeout` throw rather than
  synthesise a 5xx `Response` — a fake status makes an
  `expect(status, anyOf(200, 429))` fail with a number the service never sent,
  which reads as a server bug and sends the next reader to the wrong system.
- ⚠ **Check for a per-test timeout argument after adding a file-level
  `@Timeout`.** A per-test value takes PRECEDENCE and silently keeps the old
  budget — CLAUDE.md §4.9 records this costing a full cycle on a file that had
  ALREADY been "fixed" for this class.
- **Root-cause shape, part 2 — the green run that ran nothing.** Files under
  `test/edge_functions/` open with a credential gate:
  `if (!SupabaseTestHelper.hasCredentials) { test('SKIPPED: …', () {}); return; }`.
  `SUPABASE_TEST_EMAIL` / `SUPABASE_TEST_PASSWORD` are **CI-only secrets** and
  are NOT in the local `.env`, so the whole file collapses to that one
  placeholder. Adding `--dart-define-from-file=.env` does not help — the env
  lacks those two keys — so the second run looks like confirmation of the
  first. **READ THE COUNT, NOT THE COLOUR:** `+1` from a file holding two dozen
  tests is a skip, not a pass.
- **How to verify anyway, at zero cost:** reproduce the call shape in a
  throwaway probe pointed at a **black-hole address** (`10.255.255.1:9`). Every
  call takes the timeout path, no packet reaches the real service, and no
  shared-account quota is consumed. Mutate it once — delete the `onTimeout`
  detail and confirm the assertion reddens — then **DELETE the probe**. Keeping
  it would ship a test that duplicates the shape instead of exercising the real
  file: protection in appearance only.
- **Real instance:** diagnose `a7c3e9` (2026-09-07). `main` red at `493d230b`;
  `ai_proxy_test.dart` T19, a one-sentence chat. Every other CI job passed,
  including the Deno type-check and the 5406-test unit suite.
- **Regression test:** none possible in-repo for the wiring itself — the file
  cannot run outside CI. That limitation is recorded in the diagnose-doc rather
  than papered over, which is the honest form of this row.

### 2.64 Measuring a failure's frequency against a sink the failure never reaches (NEW 2026-09-10)

- **Telltale:** you are about to answer *"how often does X actually happen?"* with a
  query — `select count(*) … where code = 'X'` — and you have not yet opened the
  code path that would WRITE that row. The query returns **0**, you report
  "not happening in practice", and the finding gets downgraded.
- **Root-cause shape:** a **handled** exception is invisible to telemetry. The
  handler catches it, converts it into a user-facing string, and returns — no
  `logEvent`, no `recordNonFatal`, nothing. Meanwhile the file DOES contain
  telemetry calls, often many, which is what makes this survive review: you grep
  the file, see `logEvent(...)` a dozen times, and assume coverage.
  ⚠ **The generic catch is the specific trap.** A dispatcher-level
  `catch (e) { logEvent('..._unexpected_failure') }` reads like a backstop that
  catches everything. It does the opposite: it fires **only** for errors no
  handler caught, so every *well-handled* error — precisely the ones with named,
  greppable codes — is the set it can never see. Better error handling produces
  worse observability, which is why nobody suspects it.
- **Worked instance (OI-187 — filed as OI-178, renumbered twice after `origin/main` collisions; see its board provenance bullet — `swapExercise`):** `tool_dispatcher.dart:283-284`
  catches `SwapExerciseException` → `ToolExecutionResult.failure(msg)`, no
  telemetry. The multi-swap site `:598-599` only appends to a local `errors`
  list. The generic `logEvent('tool_dispatch_..._unexpected_failure')` at
  `:227-235` sits in `dispatch()`'s defensive catch and never sees a handled
  one. And `ai_coach_interactions` — the table the check named — holds chat
  history + `channel='app_event'` rows (`app_events_service.dart:60`), **not tool
  outcomes**. So `exercise_not_found` reaches no sink at all, and the count
  would have been 0 no matter how often users hit it.
- **Fix pattern — three steps, in this order:**
  1. **Before querying, trace the write.** Name the file:line that INSERTS the
     row you are about to count. If you cannot name it, the query is not a
     measurement.
  2. **Confirm the table holds that KIND of record.** A table named for the
     feature is not automatically the table for the feature's errors.
  3. **If no sink exists, say "unmeasurable", not "zero"** — and make adding the
     telemetry part of the same commit as the fix, or the prevalence question
     stays permanently unanswerable.
- **Class rule:** *a count of zero from a sink the event cannot reach is not
  evidence of absence.* Same family as §2.13 (sink drops past rate limit) but
  strictly worse: 2.13 loses rows under load, this one never had a row to lose.
  Memory: `feedback_bad_news_vs_no_news.md`, `feedback_observability_silent_drop.md`.
- **Prior incidents:** OI-187 (2026-09-10; filed as OI-178) — caught **before** the query ran, only
  because the sink was traced first; the board entry had already been committed
  telling a future reader to run it, and needed correcting in `5f8d6930`.

### 2.65 A shared helper's own swallow-without-rethrow defeats EVERY caller's identical defensive catch, for one specific failure mode (NEW 2026-09-16)

- **Telltale:** three separate call sites all wrap the same shared method
  (`AuthNotifier.signOut()`) in an identical `try { await x(); } catch (e) {
  ...defensive cleanup... }` block, each one modeled correctly on the last —
  and the defensive cleanup still doesn't run for a specific real-world
  failure. Reading any ONE call site looks fine; the gap is inside the
  SHARED method all three depend on.
- **Root-cause shape:** the shared method's own internal error handling
  swallows a failure completely (logs it, does not rethrow) as a *deliberate*
  design choice — here, so that a third-party SDK throwing mid-teardown
  can't abort the rest of a Hive/Supabase sign-out sequence. That design
  choice is CORRECT for its own purpose and simultaneously means the method
  can **never surface** that failure to any caller, for ANY reason,
  including a genuine timeout of the whole sequence. Every caller's
  try/catch — copied correctly from an established, working precedent — is
  therefore defending against a case that provably cannot reach it.
- **Worked instance (OI-208, diagnose `d4a8f6`):** `AuthNotifier._teardown()`
  wraps each of its three steps in its OWN try/catch (swallow + log, no
  rethrow), and `_performSignOut`'s own try/catch around
  `_teardown().timeout(signOutTimeout)` ALSO swallows without rethrowing. So
  `signOut()` returns NORMALLY whether teardown fully succeeds, partially
  fails, or times out. Three call sites (`confirm_email_screen.dart`,
  `settings_screen.dart`, `perform_sign_out.dart`) each wrap `signOut()` in
  try/catch specifically to call `releaseDeviceSessionIdentity()` on
  failure — a real, working pattern for the narrow case where something
  OUTSIDE `_teardown()` throws (e.g. a post-teardown state write after the
  notifier is disposed). None of the three can react to a `_teardown()`
  TIMEOUT specifically, because nothing throws for a timeout either — found
  only by a B-pass tracing the actual code path a diagnose-doc's `symptom:`
  field had described from plausible-sounding prose rather than verified
  code, which surfaced that the doc's OWN claimed mechanism ("any step in
  `_teardown()` throws") was itself impossible.
- **Fix pattern:** do not add a fourth copy of the same defensive catch
  somewhere else — it inherits the identical blind spot. The shared method
  needs to change its OWN contract: either rethrow (breaking every caller
  that currently relies on swallow-on-purpose) or expose a distinguishable
  "did this actually complete" signal the caller can check regardless of
  whether an exception occurred. That is a change to the shared contract
  every caller depends on, not a per-call-site fix — filed as its own OI
  rather than folded into whichever call site happened to surface it.
- **Applied (OI-208 piece C2, diagnose `d9c4f1`, 2026-12-03):** the shared
  contract changed. `AuthNotifier.signOut()` returns a `SignOutOutcome`
  (`completed`, `recovered`, `unrecovered`, `superseded`, `notSignedOut`),
  decided by one pure classifier from what is TRUE afterwards (is the departing
  user still authenticated, did the OI-526 gate skip a step, did a ceiling or a
  throw happen), not from whether anything threw. The signal is re-read from the
  session, never inferred from the exception path: gotrue removes the session
  only INSIDE `auth.signOut()`, so a ceiling BEFORE that step leaves the user
  signed in while a wedged network call leaves the session gone. A bounded
  wait that ABANDONS work (2.180) needs a bounded RECOVERY gated by the same
  supersession rule, and a notice whose words stay true whatever the abandoned
  work does next. The derived sweep `signout_callers_use_outcome_test.dart`
  makes a caller that drops the outcome fail the build.
- **Class rule:** *a defensive catch block, however many times correctly
  copied, cannot exceed the exception vocabulary of the method it wraps.*
  Before trusting N identical try/catch guards around one shared call,
  trace that shared call's OWN internal exception handling and ask what
  failure modes it can and cannot ever let escape.
- **Prior incidents:** OI-51 (e7b3c5, 2026-07-27 — original device-identity
  release gap) → an undocumented `settings_screen.dart` round-2 (comment:
  "the DERIVED gate found this site — no reviewer did, and neither did I")
  → this instance (3rd recurrence of the base gap, in new code) → OI-208
  (the timeout residual, found while fixing the 3rd recurrence; fixed by C2,
  `d9c4f1`, see "Applied" above). See `docs/reviews/a558ff1b978b-review.md`
  for the B-pass that found it.

### 2.66 A NEW site reaches for the "more correct" IST helper where it actually needed to MATCH an existing raw-UTC site instead (NEW 2026-09-16)

- **Telltale:** two call sites are meant to agree on "the same window" (the
  same `now - N days` cutoff), one pre-existing and one just-added. The new
  one uses `istDateStr()` — this repo's own mandated, gate-enforced IST
  helper (`check_local_date_key_drift.dart`) — while the pre-existing one
  uses a raw-UTC `.toISOString().split('T')[0]` for the identical instant.
  Both look individually correct; neither the author nor the gate catches
  the mismatch, because the gate's job is "did you use an IST helper
  somewhere plausible", not "do these two cutoffs describe the same day".
- **Root-cause shape:** `istDateStr()` and a raw-UTC `.toISOString()` split
  only disagree in a roughly 5.5-hour daily window (UTC 18:30–24:00, when
  IST has already rolled to the next calendar date) — so the bug is
  correct >77% of the time, invisible to a quick manual check, and untested
  by any fixture that stubs the date query away entirely (as this repo's
  own Supabase-client stubs commonly do). This is the SAME general shape as
  §2.53, §2.131, §2.54, §2.132, §2.63 and §2.65 (bad-news-vs-no-news family; the old numbers 2.53 and 2.54 each named two classes, so both are listed) but a distinct
  mechanism: not an overloaded sentinel or a swallowed exception, but two
  independently-"correct" TIMEZONE CONVENTIONS applied to what the code
  believed was one shared concept.
- **Worked instance (diagnose `e5c9b2`, cron-ai-removal batch):** a
  schedule-existence probe added to `future-prediction/index.ts` (itself a
  same-day fix, diagnose `9c3d7a`, for a DIFFERENT bug) used `istDateStr()`
  to compute a 4-week cutoff meant to mirror `_shared/rank_engine.ts`'s
  `completionRateOverWindow`, which has always used a raw-UTC cutoff for
  the same window. Caught only because a SECOND independent review round
  was dispatched specifically to re-check the FIRST round's own fix (per
  CLAUDE.md §4.12 point 1) — a single review pass, or trusting the fix's
  own "matches the file's existing IST pattern" justification (which was
  true of a same-file precedent with nothing to disagree with, and false of
  the actual cross-file target), would have missed it.
- **Fix pattern:** when a new site must agree with an EXISTING site's
  cutoff/date-key convention, don't independently re-derive "the correct"
  version — extract the existing site's exact computation into a shared,
  named, exported function and call THAT from both places. A shared
  function neither site can silently drift from is stronger than two call
  sites that happen to compute the same thing today. Before trusting an
  IST-vs-raw-UTC choice at a new site, ask specifically: *is there an
  EXISTING site this one must produce byte-identical dates with, and if so,
  which convention does THAT site use* — never assume "the IST helper" is
  the safe default without checking what it needs to agree with.
- **Prior incidents:** none yet on this exact mechanism; filed as a new
  class distinct from `feedback_ist_sweep_gap.md` (which covers a single
  site missing IST entirely, not two sites disagreeing on convention).

### 2.67 A fail-closed capability/policy filter applied to a population that structurally cannot carry the data it checks against (NEW 2026-09-17)
- **Telltale:** after a safety flag flips ON, a whole class of user-authored items (customs, templates) vanishes from pickers/lists — while log/receipt views still show them (those readers don't filter). Search finds nothing even though the item exists locally and in cloud.
- **Root-cause shape:** a predicate designed for unreadable data ("empty means WE DO NOT KNOW, deny") is correct for its named population but silent about a second population whose WRITER stores the empty shape BY DESIGN — the filter's own doc comment named the other population, so review read it as covered. The policy drift (predicate semantics vs writer data shape) is invisible until the flag defaults ON, then hits every user at once.
- **Fix pattern:** exemption at the READ site keyed on PROVENANCE FROM LIST MEMBERSHIP (the caller filtered a typed source), never row content — restored/cloud rows structurally lack the discriminator field the row-shape check wants (round-1 P0: the per-row `is_custom` check would have missed the exact reported row, which arrived via restore). Then GREP the predicate's every call site for sibling seams the diff didn't touch (the UI fix alone left the AI-executor path refusing what the picker offered — B-pass F4). File the data-half root-cause fix as its own OI rather than bundling a migration.
- **Worked instance (diagnose `e7b2d4`, custom-picker-fix batch):** `EquipmentCapability.canPerform` fails closed on `[]` (by design, OI-89); `create_custom_exercise_sheet.dart` stores `[]` for every custom; the moment `enable_equipment_capability_floor` defaulted ON, every user-authored custom exercise disappeared from swap/+Add/template pickers. Companion lesson: a sibling TWIN-NAME field (`default_duration_secs` cloud vs `default_duration_seconds` Hive) coexisted harmlessly until the batch added an EDIT path — the edit forked the row and two readers disagreed (see 2.1's rename-lingering shape; fix = converge on edit + read both keys).
- **Variant (a6f3d9, 2026-11-26): the filter fails closed on a value the CALLER broke.** The coach Swap sheet passed `equipment_needed?.toString()`; the library stores a list, so the rule got the text "[dumbbells]", read nothing and hid EVERY built-in exercise for 2 months. Both tests of the sheet passed: one seeded plain text, one seeded no profile (rule off). Check: a fail-closed filter needs one test with the REAL stored shape and the rule ON, asserting something IS offered. Test: `test/contracts/coach_swap_picker_equipment_behavioral_test.dart`.

### 2.68 A display classifier GUESSES from a free-text name when the authoritative category sits in a box one read away (NEW 2026-09-17)
- **Telltale:** a category-tagged DISPLAY surface (quote/tagline/color/filter chip) shows a category that contradicts the item's own data — "glute work" quote on a push day — and the founder saw it twice before it was diagnosed, because the misclassification is deterministic. Keyword-patching the classifier fixes the two reported names and silently leaves dozens of other mislabeled rows (a whole-library sweep under the patch-draft showed 24+).
- **Root-cause shape:** the display classifier was written BEFORE the ground-truth store existed (or before it was trusted) and kept voting on name substrings/keywords after — names disagree with reality ("Hanging Leg Raise" is core; "Dumbbell Fly" is chest). A tie in the per-item vote then resolves by map insertion order, which makes the WRONG side win silently. The app already reads the same ground truth elsewhere (`train_provider.dart:369-382`), so the drift is a missed-reuse bug, not a missing-data bug.
- **Fix pattern:** resolve from the authoritative row (exact-name lookup → row's category field), keyword/name heuristics demoted to the FALLBACK FLOOR for rows the box does not hold — and write the floor as an explicit try/catch so contexts without the box keep pre-fix behavior. Pin the lookup with a WHOLE-DATASET sweep test (every seeded row resolves to its own category) — that is the class-killer, not per-instance assertions. Two mutations, one per protection leg: neuter the lookup (reddens the sweep + per-exercise assertions) AND revert the vote wiring (reddens the vote assertion); a single mutation cannot prove both legs (the sweep stayed green under the wiring mutation — read the actual failures, do not predict them).
- **Worked instance (diagnose `b7e1f4`, 2026-09-17):** receipt-quote category voted per-exercise via name keywords; "Hanging Leg Raise"→legs (`\bLEGS?\b`), "Dumbbell Fly"→general (no keyword) → 1-1 tie → legs → "Glute work. Powerhouse confirmed." on Push + Core. Fix: `QuotePicker.categoryForExercise` reads `ExerciseRepository.getByExactName`'s `category` (lowercased — custom rows store capitalized values), keyword classifier unchanged as floor. Companion process lesson: the first-drafted fix (more keyword rules) was written+tested BEFORE the founder asked "are we resolving votes from the muscles they target?" — the design question that changes the DATA SOURCE must be surfaced before any artifact is written (see `feedback_observation_workflow.md` 2026-09-17).

### 2.69 A widget-test `pump()` sequence structurally cannot observe the gap between first build and a deferred `initState` post-frame callback (NEW 2026-09-20)
- **Telltale:** a real, plausible one-frame flicker/staleness risk exists in a widget whose `initState` defers a provider write via `addPostFrameCallback` (required — writing to a provider synchronously inside `initState` throws), but every widget test written to catch it stays green even after the fix is reverted — a mutation that reddens ZERO tests, which per CLAUDE.md §4.4 rule 21 disqualifies the test as proof rather than confirming coverage.
- **Root-cause shape:** `TestWidgetsFlutterBinding` resolves every `addPostFrameCallback` scheduled during a widget's `initState` **within the same `pumpWidget()` call**, before it returns. There is no standard `tester.pump()` / `pumpAndSettle()` sequence that can land between "first build with stale state" and "deferred callback has landed" — the race window that exists in a real rendering pipeline (~16ms) collapses to zero ticks inside this harness. Any fix whose only test asserts post-callback state is asserting the SAME state a no-op fix would also produce.
- **Fix pattern:** there isn't a variant of this fix that a standard `flutter test` widget test can validate. The two real options are `tester.runAsync()` with an actual `Future.delayed` gap forcing a real event-loop turn between frames, or an integration/golden test against a live rendering pipeline. If neither is worth the cost for the risk's severity, the correct call is to NOT ship the fix at all — reverting both the fix and its non-discriminating test — and document the residual as examined-and-rejected rather than leaving a code change with no real proof behind it.
- **Prior incidents:** `food-logging-observations` batch, 2026-09-20 (diagnose `e1c5b8`) — a `LogFoodSheet` header-flicker fix (`_initialSlot`/`_providerSeeded` fallback fields) was drafted, its mutation-proof reddened zero of the widget tests written for it, and both the fix and the test were reverted per rule 21 rather than shipped unverified. See `docs/plan-reviews/claude-food-logging-observations-126ab3.md`'s "Residual, stated rather than hidden" section for the full reasoning trail.

### 2.70 A new unconditional shared-box read inside a ubiquitous session-open path crashes under the test worker's stale HiveService singleton (NEW 2026-09-20)
- **Telltale:** a merge-commit's regression-catalog walk (or any full-suite run) fails a large, seemingly unrelated batch of contract tests with `HiveError: Box not found. Did you forget to call Hive.openBox()?` or `StateError: HiveService.init() must be called before accessing boxes` — both stack traces bottoming out at the SAME new line in `HiveUserSession._openForUserLocked` (or any similarly ubiquitous method). The failing tests span multiple unrelated files/concepts, which reads like environmental flakiness (see §2.x git_hook_env_leak class) but reproduces standalone with ZERO simulated hook environment — that standalone reproduction is what rules out the env-leak class and confirms this one instead.
- **Root-cause shape:** `HiveService.init()` (`lib/core/services/hive_service.dart`) guards on a process-wide singleton flag (`_initialized`) that never resets to `false`. Many test FILES share a single Dart test worker/isolate, each with its own `setUp`/`tearDown` calling `HiveService.instance.init()` + `HiveUserSession.openForUser(...)` and then genuinely closing + deleting every Hive box in `tearDown` (`Hive.close()` + `Hive.deleteFromDisk()`). Only the FIRST file's `init()` call actually opens the shared boxes — every LATER file's call is a silent no-op against the already-true flag, so the shared box (e.g. `configBox`) is gone from the underlying Hive package's own registry while `HiveService`'s own `_initialized`-gated `StateError` check still thinks everything is fine. Any code that adds the FIRST unconditional read of a shared box (`configBox`/`migrationBox`/`exerciseBox`/`foodBox`/`syncBox`) from inside a method every test's shared setup helper calls (like `HiveUserSession.openForUser`) is the first thing to ever expose this latent fragility — it has nothing to do with what that new code actually does.
- **Fix pattern:** wrap the new shared-box read in a try/catch mirroring this file's OWN established pattern for exactly this hazard (`_migrateLegacySharedBoxes`'s `migrationBox` read) — log + `ErrorTelemetry.recordNonFatal` + fall through to the SAFE DEFAULT for whatever the flag controls. Do not expand scope into fixing `HiveService.init()`'s singleton assumption itself unless the fix's own blast radius is deliberately widened for that — it is a test-harness-wide change (would touch every shared setup helper) with its own separate review, not a one-line mutation-proven fix. File the residual explicitly rather than silently accepting it (§4.2).
- **Worked instance (diagnose `a8f3c6`, 2026-09-20):** `food-logging-observations` batch's own Task-8b B-pass fix (diagnose `f4c8b1`) added the first unconditional `HiveService.instance.configBox.get('disable_parallel_hive_box_open')` read inside `_openForUserLocked`. A merge-commit regression-catalog walk then failed 32 assertions across 3 unrelated contract test files, all tracing to that one line. Reproduced standalone (no simulated git-hook env) with a bare `flutter test test/contracts/nutrition_log_retag_writer_to_reader_test.dart` — 1 pass / 6 fail, ruling out the git_hook_env_leak class before proposing a fix. Fixed by mirroring the sibling `migrationBox` try/catch pattern a few lines above; mutation-proven (revert reddens the new test with the exact original stack trace).

### 2.71 A blind wholesale-replace upsert into a shared jsonb blob silently destroys sibling writers' keys — 2nd instance, same table, different key (NEW 2026-09-21)
- **Telltale:** a cron/scheduled job reports SUCCESS (HTTP 200, no error anywhere in its own logs) and writes a specific key into a shared jsonb column, but a LATER reader — another cron, or a delivery poller — finds that exact key NULL/absent, also with no error. Reads like "the writer silently no-op'd", but the writer actually succeeded; something ELSE erased its work afterward. `cron_call_log`/`cron.job_run_details` showing clean success on the writing job is a strong tell that the bug is downstream of the write, not in it.
- **Root-cause shape:** a jsonb-column blob is written by MULTIPLE independent callers, each owning a DIFFERENT subset of keys (e.g. one cron owns `morning_alert`, the client-facing writer owns everything Hive-observable, another cron owns `future_prediction`). One of those writers does a wholesale `UPDATE ... SET col = $newValue` / `.upsert()` with the raw payload instead of a read-existing-then-merge-then-write — any key another writer set earlier survives only until this writer's NEXT run, at which point it's silently gone. Invisible from EITHER side: the correct writers' own tests pass (they never race themselves), and the blind writer's own tests pass too (nothing asserts what happens to keys IT doesn't know about).
- **Fix pattern:** extract a pure `merge(existing, incoming)` helper (existing spread first, incoming layered on top — the writer under test stays authoritative for what it knows, everything else survives from the existing row). Read the existing row with `.maybeSingle()` — never `.single()`, since the FIRST write of the day/period legitimately has no existing row and that must not throw — merge, then upsert the merged result. Mirror whichever sibling writer on the SAME table already does this correctly; one usually does, because the bug is specifically that ONE writer among several never learned the pattern the others already use.
- **Class rule:** any jsonb/map column with MORE THAN ONE writer needs EVERY writer doing read-modify-write, not just some. A fix scoped to ONE stale key does not imply every OTHER key sharing the same blob is safe — that exact assumption, stated as fact in the first fix's own diagnose-doc, is what let this recur on a second key five weeks later.
- **Prior incidents:** `e4a1b7`/OI-98 (2026-08-26, `user_daily_snapshots.snapshot_json`, key `notification_preferences`) — fixed by moving that ONE key to its own dedicated column; its diagnose-doc's `concept:` field explicitly (and, in hindsight, wrongly) asserted every OTHER key in the blob was "disposable, regenerable data" for which wholesale-replace was fine. **2nd instance, same table, different key:** `d8a2f6` (2026-09-21, same `user_daily_snapshots.snapshot_json`, key `morning_alert`) — `daily-snapshot`'s client-facing writer was STILL doing the blind wholesale-replace the entire time; every client sync after `morning-alert`'s 02:00 IST generate step silently erased that day's alert before the delivery poller ever read it (founder never received a morning brief; live-confirmed via `created_at` changing between two reads 13 minutes apart during the investigation — direct evidence of an in-flight overwrite). Fixed this time at the MECHANISM level (a shared `mergeSnapshotJson` helper wired into the one writer that needed it) rather than by relocating one more key out of the blob — a third recurrence on a third key is exactly the failure mode the first fix's own scoping note should have anticipated, and was deliberately NOT repeated here. Residual, explicitly scoped out and filed as its own OI rather than silently dropped (§4.2): the fix makes the blind writer safe against being clobbered TOO, but does not make the (now several) legitimate writers atomic against EACH OTHER — two of them racing the exact same row at the exact same instant could still lose an update to each other. See `feedback_mistake_guard_without_its_mirror.md` — this is that same class one layer up: not a code guard with an unguarded mirror case, but an ASSUMPTION ("every other key in this blob is safe") stated as fact in a diagnose-doc without checking every other writer.
- **Regression test:** `supabase/functions/_shared/snapshot_merge_test.ts` (mutation-proven — reverting `mergeSnapshotJson` to `return incoming` reddens exactly the 2 of 4 tests asserting merge/preservation behavior) + `supabase/functions/daily-snapshot/index_test.ts` (source-grep wiring — the handler actually calls the merge-safe path, not just that it exists somewhere in the file).

### 2.72 A test fixture that commits (or runs git) green on every dev machine and exits 128 in CI — it inherited an ambient global git identity (NEW 2026-09-26)
- **Telltale:** a subprocess/git e2e test passes locally, targeted AND in the full suite, then fails in CI with `Expected: <0> Actual: <128>` at a `git commit` exit-code assertion. Nothing in the diff under test is involved; the test is new, or a new repo is built inside a test body rather than in `setUp`.
- **Root-cause shape:** the fixture's env strips `GIT_*` but still inherits `HOME` (and `$EMAIL`), so git reads the developer's `~/.gitconfig` `user.email`/`user.name`. The CI runner has no global identity, so the identity-less commit is refused. Any git behaviour that global config can change (identity, `init.defaultBranch`, `core.excludesFile`, url rewrites) has the same shape.
- **Fix pattern:** give the repo an explicit local identity AND make the fixture env HERMETIC: after the `GIT_*` strip (not before — the strip would remove them), set `GIT_CONFIG_GLOBAL` to a temp file containing `[user]\n\tuseConfigOnly = true`, set `GIT_CONFIG_NOSYSTEM=1`, and remove `EMAIL`. `useConfigOnly` is load-bearing: with a merely EMPTY global file, a host with a real FQDN auto-detects an identity from the hostname and the fixture bug stays invisible there. Then a local run IS the CI run.
- **Class rule:** a fixture must not depend on the machine it runs on. "It passes on my machine and in the full suite" is not evidence for a subprocess test that reads user-level config; the mutation proof must be run with the hermetic env in place, on a machine that HAS a global identity, and must reproduce CI's exact failure.
- **Prior incidents:** `d9e4b1` (2026-09-26) — `discipline_hook_main_sync_e2e_test.dart`'s `lone` repo, `main` red for 4 CI runs. First instance.
- **Regression test:** `test/scripts/discipline_hook_main_sync_e2e_test.dart` (hermetic `_cleanEnv`; mutation-proven — deleting the `lone` identity lines reddens exactly 1 of 8 with CI's `Expected: <0> Actual: <128>`, on a VPS that has a global identity).

### 2.73 A widget test hangs for 20+ minutes straight through `--timeout 90s` and `@Timeout` — and it is NOT a synchronous product loop (NEW 2026-09-27)
- **Telltale:** one `flutter_tester.exe` sits for 18–26 min on a widget-test file; the runner prints nothing; `--timeout 90s` and a file-level `@Timeout(Duration(minutes: 3))` never fire. It recurs even after `tester.runAsync` was added to the obvious Hive calls. Hit 3× in one batch (day-swapper, Tasks 24/27).
- **Root-cause shape:** ONE remaining bare `await box.put(...)` (real disk I/O) directly in the `testWidgets` body — outside `setUp` and outside `tester.runAsync` — the CLAUDE.md §4.9 class. The fake-async zone never completes it, and the test timeout does not rescue it either.
- **The misdiagnosis this entry exists to prevent:** "a timeout that cannot fire ⇒ the isolate is blocked synchronously ⇒ an infinite loop in product code". The coordinator reasoned exactly that and sent an agent hunting for a date-stepping `while` loop in the swap engine; instrumenting the call chain proved execution never even reached the widget under test. There was no product loop.
- **Fix pattern:** bisect with `flutter test <file> --plain-name "<one test>" --timeout 90s`, one test per run, with a 5-minute wall-clock cutoff; then grep THAT test's body for unwrapped `await` on Hive/File/path_provider and move it into `tester.runAsync(() async {...})` or `setUp`. Never run the hanging file in the background — an API/rate-limit stop kills the agent and leaves the tester orphaned.
- **Class rule:** a dead test timeout is evidence of unwrapped real I/O in a widget test before it is evidence of a product loop. Check the test body first; instrument before blaming `lib/`.
- **Prior incidents:** day-swapper batch 2026-09-27 (U6 `tool_confirm_card_day_swap_test.dart`, U5b/U5c `swap_confirm_sheet_test.dart` "a stale day…"). Sibling of §4.9's "`await`-ing real disk I/O inside a `testWidgets` body" row.
- **Regression test:** `test/widgets/swap_confirm_sheet_test.dart` (Task 24 — the stale-day test with its I/O inside `tester.runAsync`).

### 2.74 A `getWeek()`-style reader that omits absent keys cannot drive a self-heal for a DELETED row (NEW 2026-09-28)
- **Telltale:** a repair/heal path (e.g. `PlanIntegrityReconciler.needsHeal`) that is supposed to catch a stale-vs-authoritative mismatch stays silent for exactly the case where the LOCAL side deleted a row the CLOUD side still expects, even though the heal logic looks otherwise complete.
- **Root-cause shape:** the heal reader iterates a MAP/collection built by reading present keys only (`getWeek()`-style: `for (date in knownDates) { row = hive.get(date); ... }`), so a key that was DELETED locally never enters the loop at all — there is no "row" to compare, so there is nothing to flag as needing repair. A companion skip mechanism upstream (Task 22's L2 plan-bundle merge skip) compounds this: it also only checks the CLOUD fingerprint, so a matching fingerprint short-circuits the whole merge before the heal reader would even run, on the theory that "nothing changed cloud-side" — but something changed LOCAL-side (a deletion), which the fingerprint cannot see and the heal reader cannot backstop.
- **Fix pattern:** the skip/merge condition must check BOTH sides — not just "does the cloud fingerprint match" but also "does every key the bundle expects still exist locally" (`containsKey`, no extra I/O). A heal reader that structurally cannot observe absence needs an explicit presence check from its caller, not a fix to the reader's own iteration (rewriting `getWeek()` to also report absent keys would change its contract for every other caller).
- **Class rule:** before trusting a heal/reconcile path to catch "state A drifted from state B", ask whether its READER can even SEE the specific drift shape "a key existed, now it does not" — an existence-only iteration is blind to deletion by construction, and no amount of comparison logic downstream fixes that.
- **Prior incidents:** day-swapper Task 22 (2026-09-28), `docs/diagnoses/2026-09-26-day-swap-reverts-after-restart-d5a1e7.md`'s L2 fix. Sibling of `feedback_mistake_guard_without_its_mirror.md` #37 (the code-review lens-6 finding for the same defect, filed from the guard-symmetry angle rather than the reader-blindness angle).
- **Regression test:** `test/contracts/restore_plan_json_authoritative_test.dart` — the stamped, week-winning local row test added at Task 22 (mutation: drop the presence check → 1 red, restored clean).

### 2.75 An input controller with no legitimate prefill source gets seeded from a sibling field's value anyway, leaking into type-resolution logic that has no way to know it was never user-visible (NEW 2026-09-28)

- **Telltale:** a value was logged correctly in ONE field, but the persisted
  record shows a DIFFERENT field's unit/label — "8 reps" logged, "8 seconds"
  persisted. No swap, no edit, no multi-session — a single, direct log. This
  is the shape to distinguish from the swap-triggered instances of the same
  "reps renders as seconds" symptom family (2026-09-15 `9b1e7a`, 2026-09-22
  `a4c7d1`): if the founder/user report contains no mention of swapping,
  editing, or a multi-day gap, look ONE layer further upstream — at the input
  WIDGET's own `initState`, before any write path is even reached.
- **Root-cause shape:** a `TextEditingController` for field B is seeded with
  field A's value — usually a copy-paste of the line seeding field A's own
  controller, immediately above it, surviving because it happens to be the
  same numeric shape (a rep count and a duration both read as a plausible
  small integer string). The model backing the prefill (`LastPerformanceData`
  here) has no field for B at all — there was never a legitimate value to
  seed it with, which is the tell that the seed is a mistake, not a design
  choice. A downstream capture step (`_captureSetValues`) then parses BOTH
  controllers unconditionally regardless of which one the active UI mode
  actually renders, so the phantom non-empty value survives all the way to a
  type-resolution function several layers away (`_resolveLoggingType`'s
  data-shape fallback: `hasDuration && !hasWeight → 'timed'`), which has
  absolutely no way to know the duration value was never user-visible.
- **Why it survives review:** the leak is invisible at the WRITE site
  (`workout_write_service.dart` correctly strips phantom fields once it
  KNOWS the type is wrong) and invisible at the READ site (the active
  workout screen reads the exercise's DEFINITION, not the leaked value, so
  it renders correctly while logging — the founder-visible bug only appears
  in a DIFFERENT reader, the edit-log/receipt view, reading the PERSISTED
  data). A source-grep for the buggy line alone would not have caught this
  without also checking the enclosing seeding block against its own backing
  model's actual fields.
- **A pre-existing debug-only diagnostic can name the exact path before you
  find it — check for one before assuming this is undiscovered territory.**
  `train_provider.dart` already carried a `kDebugMode`-gated
  `[durationCtl-leak]` log line, added in an EARLIER batch (APK Test #12.5)
  specifically to find "WHEN this happens at the source" — it had been
  sitting unfired-on in production for weeks, waiting for exactly this bug.
  Grep for a "-leak"/"-diagnostic"/"TODO: find" style debug print in the
  suspect file before assuming a fresh instrumentation pass is needed.
- **Fix pattern:** leave the controller EMPTY when its backing model has no
  field to prefill from — never seed a copy of a sibling field "just in
  case". If the surrounding capture code parses every controller
  unconditionally (a design smell in its own right, since it means the UI's
  `loggingType` and the capture logic disagree about which fields are
  "real" for this mode), that is a second, independent hardening target:
  make the AGGREGATE fields written from the same post-type-resolution data
  the per-item array is written from, so even a future leak from a different
  path can never make a top-level summary field disagree with the detail
  array in the same record.
- **Prior incidents:** diagnose `e8f95e` (2026-09-28) — this one. Third
  instance of the "reps renders as seconds" family; the two priors
  (`9b1e7a`, `a4c7d1`, both 2026-09-15/22) are swap-triggered and covered
  their OWN root causes, which this bug is independent of and does not
  duplicate. Tests
  `test/train/duration_controller_seeding_writer_to_reader_test.dart`
  (source-grep) + `test/workout_write_service/aggregate_reflects_cleaned_sets_test.dart`
  (behavioral).

### 2.78 A NEW call site shares an EXISTING source-grep test's marker literal — `indexOf`'s first-match silently re-anchors the window onto unrelated code (NEW 2026-09-29)

- **Telltale:** a PRE-EXISTING source-grep contract test — one this batch never
  touched and has no reason to suspect — goes red after a batch adds a brand
  new call site elsewhere in the SAME file, to a DIFFERENT table/function.
  The failure reads as unrelated to the diff (a full-suite run is required to
  even see it — a targeted run of the batch's own new/touched tests cannot,
  because the failing file is neither new nor touched). This is a SIBLING
  class to §2.18 (source-grep stale after refactor), not the same one: §2.18
  is code MOVING away from a marker; this is a second occurrence of the exact
  marker TEXT being added earlier in the file than the original one.
- **Root-cause shape:** a `windowBefore(marker)`-style helper (used across
  many `test/contracts/*_writer_to_reader_test.dart` files) calls
  `src.indexOf(marker)` to find its anchor and slices a fixed char-window
  backward from there. `indexOf` returns the FIRST occurrence. If a diff adds
  a new call sharing the literal marker string — e.g. a second
  `.from('workout_log_exercises').upsert({` for an unrelated tombstone-drain
  operation, added earlier in the file than the pre-existing per-row push the
  test was written to anchor on — the window silently re-anchors onto the
  new, unrelated code. The test doesn't error or warn; it just measures the
  wrong 800-6000 characters and its assertions about the REAL call site fail.
- **Why it survives review:** neither a diff-scoped B-pass nor a targeted
  test run touches the affected file — it is untouched by the diff's OWN
  file list. Only a full corrected `flutter test` run surfaces it (see root
  CLAUDE.md §4.9's own "extracting or moving code" pitfall row, which this
  instance was folded into as its documented "fifth variant" rather than a
  new table row).
- **Fix pattern:** disambiguate the marker using a genuine STRUCTURAL
  difference between the two call shapes — never a fragile whitespace/
  indentation coincidence. Here: the new drain call is an inline-map upsert
  (`.upsert({`, brace on the same line); the real per-row call passes a named
  multi-line variable (`.upsert(\n  summaryPayload,`). Extending the marker
  with a trailing `\n` matches only the latter. Before landing such a fix,
  `grep -c "<new marker>"` the stripped source to confirm exactly one match.
- **General rule:** whenever a batch adds a new call site to a table/function
  that an EXISTING source-grep test already anchors on by literal text —
  even in a file the batch isn't otherwise touching — grep that file's test
  counterpart for the shared literal before assuming the new call site is
  safe to add anywhere in the file.
- **Prior incidents:** diagnose `e1c8b4` (2026-09-29, OI-246 exlog-tombstone
  batch) — `_drainPendingExlogDeletes`'s new upsert call (`sync_workout.dart:196`)
  collided with `test/contracts/sync_natural_key_guard_test.dart`'s
  pre-existing marker for the real per-row push at `:495`. Caught only by a
  corrected full-suite re-run, not by either of two independent adversarial
  review rounds (neither ran `flutter test`) nor by a targeted run of the
  batch's own new/touched test files (this file was in neither set). Fixed
  by extending the marker with a trailing newline; mutation-proven in both
  directions (reverting the fix reproduces the exact original failure).

### 2.76 A real-time test whose synthetic-clock anchor precedes setup that eats its own time budget (NEW 2026-09-29)

- **Telltale:** a test that drives a REAL `Timer` against a synthetic clock
  ("start N ms before midnight, let real time pass, assert the rollover
  fired") passes alone most of the time and fails intermittently, often
  only in the full suite, with an assertion that reads as if the product
  did nothing: `Expected: not '2026-09-29', Actual: '2026-09-29'`.
- **Root-cause shape:** the clock is anchored (`setTestClock(() =>
  DateTime.now().add(offset))`, offset chosen so "now" sits N ms before the
  boundary) BEFORE setup that itself takes wall time: `pumpWidget`, a ref
  capture through `runAsync`, a Hive open. The clock advances in lockstep
  with real time, so when setup takes longer than N ms the synthetic clock
  has already crossed the boundary before the code under test records its
  "before" state. The "before" and "after" then read the same day and the
  test blames the timer. The product is not at fault.
- **Fix pattern:** anchor the synthetic clock IMMEDIATELY before the call
  whose start state matters (here `init()`), after every pump/capture, and
  assert the precondition on the recorded before-state itself
  (`expect(preInitDate, istDateStr(syntheticStart))`), so a blown budget
  fails as a named precondition instead of as a product assertion.
- **Class rule:** in any lockstep synthetic clock with a small margin,
  count every awaited step between the anchor and the observation as
  budget spend. Setup belongs before the anchor. A margin that "usually"
  holds on an idle dev box is exactly what a loaded full-suite run breaks.
- **Prior incidents:** `test/contracts/day_rollover_midnight_timer_test.dart`,
  which arrived from main in PR #48 and blocked the day-swapper-sync-load
  pre-push full suite (it failed 2 of 3 isolated runs). Fixed in `79541336`.
  Afterwards it passed 10 of 10 isolated runs. Mutation check: replacing the
  Timer callback with a no-op gave 1 red ("Expected: not '2026-09-28'"),
  restored from a byte copy.
- **Regression test:** the same file (its own precondition assertion now
  pins the anchor ordering).

### 2.77 A source-grep test survives not just the dead branch it guards, but also the LATER fix that repairs it (NEW 2026-09-29)

- **Telltale:** a guard's literal conditional text (`if (x == 'completed' &&
  y == 'planned' && z != null)`) has ONE test naming it, that test is a
  source-grep (`source.contains("x == 'completed' &&") &&
  source.contains("y == 'planned'")`), and the guard's own INPUT is computed
  by a helper call whose RETURN VALUE silently changed while the calling
  line's surrounding text did not. The source-grep is blind twice over: it
  never catches the guard being dead in the first place, and it ALSO never
  notices when an unrelated later fix repairs the guard's input — because
  the literal tokens it checks are present in both the broken and the fixed
  version of the surrounding code.
- **Root-cause shape:** `_restoreScheduledWorkouts`'s keep-local-completed
  guard (`lib/core/services/sync/sync_workout.dart:2337`) read
  `localCompletedAt = existingMap['completed_at']` directly for 4.5 months
  (2026-05-10 `d9b2c5` → 2026-09-27). The live completion writer
  (`WorkoutWriteService.markCompleted`) never populates that field on a
  schedule row — only `completed_at_ms` — so `localCompletedAt` was ALWAYS
  null and the guard's own `localCompletedAt != null` condition could never
  be true. The ONE test naming this guard for the whole window
  (`logout_login_round_trip_test.dart`'s "T3" group) asserts
  `source.contains("localStatus == 'completed' &&") &&
  source.contains("cloudStatus == 'planned'")` — true before AND after the
  eventual fix, since the fix changed `localCompletedAt`'s DERIVATION
  (swapping a direct field read for
  `ScheduleCompletionTime.scheduledCompletedAtIso(existingMap)`), not the
  guard's own conditional text at all. The fix that eventually repaired this
  landed via a COMPLETELY UNRELATED investigation (a live-timestamp audit
  chasing a different symptom — wrong completion times sent to the cloud,
  not wrong statuses) that happened to touch the same derivation for its own
  reasons. The source-grep test would have stayed green through an infinite
  number of such coincidental touches, because it was never watching the
  right thing.
- **Fix pattern:** when a guard's protection depends on a VALUE a helper
  call resolves (not on the guard's own conditional structure), the
  regression test must drive the guard's REAL INPUT through the REAL CODE
  PATH and assert the OUTCOME — never grep the conditional's literal text.
  Here: seed a real Hive row shaped exactly like the live writer's output
  (`completed_at_ms` present, legacy `completed_at` absent), run the real
  `_restoreScheduledWorkouts` via its test seam, assert the merged status.
  This is CLAUDE.md §4.4 rule 21 in its most literal form — but note the
  sharper failure mode this instance adds to that rule: it is not enough to
  ask "does a behavioral test exist for this guard" once. A behavioral test
  written for a DIFFERENT bug (here, the timestamp-fallback bug) can end up
  covering this guard as an accidental side effect, which is a lucky
  outcome, not a designed one — the source-grep test sitting right next to
  it never flagged that it had become redundant/blind, and would have kept
  silently vouching for a guard it could not actually see.
- **Class rule:** a source-grep test asserting on a guard's conditional
  syntax gives zero signal about that guard's INPUT DERIVATION. Two
  independent failure windows follow from this, not one: (1) the ordinary
  dead-branch window (the derivation is wrong from day one and stays wrong
  until someone mutates it), and (2) a SILENT-REPAIR window (an unrelated
  later change fixes the derivation, and the source-grep test cannot tell
  the difference — it was never distinguishing broken from fixed to begin
  with). Distinct from §2.18 (source-grep stale after a code MOVE/rename) —
  this class needs no move at all; the surrounding text is bit-for-bit
  identical before and after both the breakage and the repair.
- **Prior incidents:** `d9b2c5` (2026-05-10, introduced the guard) →
  `f4c7a9` (2026-09-26/27, `ebddb44c`, fixed the derivation as a side effect
  of an unrelated fix, and itself added the first real behavioral test for
  this exact scenario) → `d83505` (2026-09-29, this entry — the founder-
  visible fallout of the gap between `ebddb44c` landing on main and it
  reaching a built APK, plus a stale SoT-registry writer citation that
  survived all of the above unnoticed because it named a dead THIRD writer
  implementation instead of either real one).
- **Regression test:** `test/contracts/sync_schedule_completion_payload_hash_index_writer_to_reader_test.dart`
  (Task 14's own behavioral test, the canonical one) +
  `test/sync/restore_terminal_row_merge_test.dart` group "F1" (this entry's
  supplementary field-survival coverage, mutation-proven against the exact
  pre-fix derivation).

### 2.79 A denormalized "cache" column outlives the fix that stopped trusting it, and its last readers are the founder's own dashboards (NEW 2026-09-29)

- **Telltale:** a docstring says "the column stays as a cache" / "writing it is fine, reading it as truth is the bug", no job ever reconciles it, and a `SECURITY DEFINER` SQL function (`private.founder_metrics()`) or a bot still selects it. Every consumer of a PRO decision was moved to `subscriptions` (a7d2e9) while the mirror kept feeding metrics.
- **Root-cause shape:** three writers set the mirror forward (trigger, webhook, verify-payment) and none unsets it, so it drifts by construction (live: 8 mirror-pro vs 5 real, 2 lapsed with rows, 1 orphan with no rows). Patching consumers one at a time leaves a residue that is only ever read by people who trust it.
- **Fix pattern:** derive and drop. A dependency scan for the drop must cover ALL schemas (`pg_proc` across every schema, not `public` only — the schema-scoped query missed `private.founder_metrics()`), because `DROP COLUMN` succeeds silently on a function body and breaks at call time. Rewrite the reader first, in the same transaction; deploy every writer BEFORE the drop (the webhook 500s on a failed `users.update`).
- **Test discipline:** a helper that returns "nothing" on error must return `null`, not an empty collection, when zero would read as good news; and pin the error MESSAGE — a bare `assertRejects` is satisfied by the `TypeError` from iterating `null` (mutation B10 reddened nothing until the message was pinned). A positive control satisfied by `any(pattern)` proves one pattern, not three (B18).
- **Regression test:** `test/contracts/subscription_columns_dropped_test.dart`, `supabase/functions/_shared/subscription_test.ts`. Diagnose `c7e3b9`.

### 2.80 A rule "X never refunds / never does Y" is enforced from the LAST attempt's flag and the one response shape the author pictured (NEW 2026-10-02)

- **Telltale:** a decision such as `refundableFailure(...)` reads a per-attempt flag (`deterministicFailure`) that every retry or fallback attempt OVERWRITES, and its test feeds the same body to every attempt. A user-caused block (SAFETY, `promptFeedback.blockReason`, `IMAGE_SAFETY`, `MAX_TOKENS`) then looks transport-class the moment the fallback model returns a 404/503, or whenever Gemini answers HTTP 200 with NO `candidates` at all.
- **Root-cause shape:** last-writer-wins state in a loop, plus an enumerated allowlist of "bad" values that the real provider extends. Same family as the e7c4b2 recurrence (a counted set wider than the budget it meters).
- **Fix pattern:** classify EVERY no-reply body in one pure function (`classifyNoReply`), make the block flag STICKY (`blockSeen ||= ...`) across attempts, passes and loops, and default unknown shapes to the SAFE side for the money-like action (no refund).
- **Test discipline:** test SEQUENCES (A then B and B then A) end to end through the real function with a mocked `fetch`, and name each response shape (200 no candidates, empty parts, empty text). A test that pins "unknown empty candidate is refundable" encodes the hole as intended: re-read such a pin before trusting it. Mutate the flag to last-only: it must redden something.
- **Regression test:** `supabase/functions/_shared/quota_refund_test.ts`, `gemini_chat_block_seen_test.ts`, `tool-loop_failure_kind_test.ts`. Diagnose `c4e9b2`.

### 2.81 A Postgres boolean interpolated into `RAISE` / `format('%s')` prints `t` / `f`, so a reader that regex-matches `true` / `false` never fires (NEW 2026-10-02)

- **Telltale:** a trigger raises `... (cap=%, pro=%)` with a `bool` argument and a reader (`ai-proxy`) parses `/pro=true/`. The reader's fallback hides it in one path (chat falls back to `isProUser`) and shows it in another (vision had none: a PRO user at the cap was told `tier:"free", limit:4`). Older food-text triggers emitted `pro=%` for years because nothing parsed it.
- **Fix pattern:** pass explicit text, `CASE WHEN is_pro THEN 'true' ELSE 'false' END`, and make the reader tolerant (`/pro=(true|t)\b/`) with a tier fallback for every site.
- **Test discipline:** the live SQL assertion `LIKE '%pro=true%'` is what catches it; unit tests over migration TEXT never will. Verify with `select format('pro=%s', true)` (read-only) before writing the parser.
- **Regression test:** `test/sql/gemini3_limits_refund_live_verify.sql` R7/R8 (run live 2026-10-02, ok). Diagnose `c4e9b2`.

### 2.82 A retry mechanism with no trigger for the failure mode that actually occurs — a connectivity trigger cannot fire in a backend-only outage (NEW 2026-10-01)

- **Telltale:** data logged during a Supabase API-gateway outage (521/522/504, PGRST002 — the DB stays `ACTIVE_HEALTHY`) never reaches the cloud and nothing retries it until the next write or app launch; `weeklyFullSync` was even stamped "done" after a sweep in which every op failed.
- **Root-cause shape:** the retry triggers that exist (connectivity restore, the 5-min `SyncQueue` drain) key on "device offline", but the device is ONLINE and only the backend is down; the push path is state-based (`SyncSkipIndex` records a row as sent only after a confirmed push) so a re-run is safe — only the trigger was missing. A retry predicate built on `SyncError.isTransient` would loop forever (`UnknownError`/`AuthError` are "transient" and a `'401'` substring matches UUIDs).
- **Fix pattern:** an OUTAGE-SHAPED (status-aware: 5xx/52x, 408/429, PGRST000-003, socket/DNS, timeout), PUSH-opType-only failure — only of op types the sweep really re-sends (`kNotSweptOpTypes`) and classified from the error text BEFORE `, details:` (Postgres echoes the user's own row there) — arms a reachability-probed re-run on a capped backoff; stamp the daily sweep only when it was clean; persist a durable "sweep owed" flag (the controller's timer is memory-only, so a reload or the retry cap would otherwise strand the row until tomorrow); serialise (do not join) overlapping sweeps with a testable primitive (`SerialSlot`), not a source-grepped raw future; rate-limit the manual retry AND whatever it fans out to; surface the paused state in the banner.
- **Prior incidents:** `b7c2a9` / `d2e8f4` (SyncQueue auto-drain never wired — same class, different mechanism).
- **Regression test:** `test/contracts/sync_retry_controller_test.dart`, `test/contracts/serial_slot_test.dart`. Diagnose `e5b2a9`.

### 2.83 Awaiting an unbounded network read before a local-evidence fallback (NEW 2026-10-01)

- **Telltale:** the splash sits on "Getting you ready…" for minutes on a 504/521 backend although the device holds a fully onboarded Hive; only the 30 s CONTINUE button escapes.
- **Root-cause shape:** `RestoringScreen._kickoffRestore` `await`ed `AuthSessionBootstrapper.resolveDestination` (token refresh + SELECT + hard-refresh retry + SELECT, each hanging 10-36 s) BEFORE the local-evidence branch could run.
- **Fix pattern:** bound the read (8 s) and map the timeout to `DestinationUnknown('read_ceiling')` — NEVER `StartMissionBrief` (a read that did not answer must not look like a new user, c2e9f4); with local evidence go home, with NONE keep awaiting the ORIGINAL read so a late answer still routes; guard the bounded retry against stacking (`ExclusiveRun`). **Better still: when the device already holds the answer, do not wait for the cloud at all** (`evidenceFirst` → `GoHome()` at once; the read settles in the background behind a Supabase-uid + Hive-owner guard, with an error sink). Check that every branch the read could pick ends in the SAME place before skipping it; read the evidence only after the user-scoped Hive session is open. A screen on a line cap (Gate 43, 800 — head file only) gets a net-zero (or negative) edit — put the logic in the service, and keep ONE writer of any stamp the screen used to own. A future you hand to a background chain must be observed (`.ignore()`) the moment you hand it over — an error completing while you still `await` something else is otherwise an uncaught zone error; a background chain gets a testable static with an error sink and NO ceiling (the user is already home); and the writer it fires must guard the session itself (entry AND before any push) and keep an existing real value rather than overwrite it with now().
- **Prior incidents:** `c2e9f4`, `d7b1f8`.
- **Regression test:** `test/contracts/restoring_destination_timeout_test.dart`, `test/contracts/evidence_first_routing_test.dart`. Diagnose `e5b2a9`.

### 2.84 An SDK-level automatic retry multiplies a "one tiny request" probe — and a test stub that answers 503 hits it (NEW 2026-10-01)

- **Telltale:** a reachability probe or a "first failing read aborts, ONE failing request" assertion sees FOUR requests over ~7 s against a server answering 503.
- **Root-cause shape:** `postgrest` 2.9.1 `_executeWithRetry` retries every GET/HEAD that is answered 503/520 — or that THROWS — three more times (1 s/2 s/4 s) when `retryEnabled` (the default); 503 is the real PGRST002 outage shape, so the amplification lands exactly when the backend is struggling. Only GET/HEAD are retried — pushes (POST) are not.
- **Fix pattern:** where it must be ONE request, opt out with `.retry(enabled: false)`; a stub that must produce ONE failing request answers 500/504, not 503/520.
- **Prior incidents:** none (first found by round-2 plan review of e5b2a9).
- **Regression test:** `test/sync/probe_backend_reachable_test.dart` (the probe against a stub server: ONE request). Diagnose `e5b2a9`.

### 2.85 A hosted, dashboard-owned setting mirrored by a client literal that nothing reads back (NEW 2026-10-03)

- **Telltale:** one user, one flow, cannot finish — and the backend shows nothing wrong. The UI says "N" of something and the server issues a different count; the request of the failing kind never reaches the server at all (auth logs: one `POST /recover`, zero `/verify`), because the client refused the input, or silently truncated it, first. Nothing is logged client-side either.
- **Root-cause shape:** a value the CLIENT hard-codes (an input `maxLength`, a `length != N` guard, an "N-digit" label or hint) is really owned by a HOSTED setting (Supabase Auth dashboard: `mailer_otp_length`, which GoTrue clamps to 6–10 and zero-pads) that nothing in git records. The number was taken from the vendor's documentation and the live setting was never read (`c9e2b7`); it was later 8. `supabase/config.toml` looks like the config and is not (local `supabase start` only), which misleads. The drop was silent (`maxLength` with a hidden counter), so the user had no signal and no way to guess.
- **Fix pattern:** (1) READ the live value (read-only Management API `GET …/config/auth`, allow-listed keys only) and compare it with every client literal BEFORE proposing a cause or building on a doc's number; (2) make the client tolerant rather than re-pinning a new number: accept the whole contract (digits, floor 6, NO ceiling), no `maxLength`, and state no count in any copy or hint; (3) inventory the hosted value and its client mirror in `docs/operations/AUTH_HOSTED_SETTINGS.md`; (4) the test must separate TRUNCATION (the field's text) from REJECTION (the request body that reaches the server) — they fail at different assertions, and one assertion alone passes one of the two mutants.
- **Class rule:** a value the client cannot read is a value the client must not state or enforce. Changing the hosted value is a rollout, not a config tweak: this client has no minimum-version or force-update mechanism, so every older build strands. Sibling of §2.45 (the hosted Site URL beating the client's `redirectTo`) — same family, same remedy: the dashboard is a layer to verify, never an assumption.
- **Prior incidents:** 2026-07-22 `e9f2a4` (§2.45 — hosted Site URL beat the client's value); 2026-08-06 `c9e2b7` (the unchecked "6-digit" premise this class grew from); 2026-10-03 `fa621a` (hosted 8 vs client 6; one confirmed affected user, found from a user report, not from any signal).
- **Regression test:** `test/contracts/password_recovery_code_length_behavioral_test.dart` (6-, 8-, 10-, 12-digit and zero-leading codes typed intact and reaching `/verify`; mutation proof M1–M68 and MA6a–MA6c, 73 runs, in the diagnose). Diagnose `fa621a`.

### 2.86 A modal sheet's async completion after the sheet is dismissed — `mounted` is not "my route is still active" (NEW 2026-10-03)

- **Telltale:** a user taps a button in a bottom sheet, then drags the sheet away (or taps the barrier) while the request is in flight. Afterwards: `setState() called after dispose()` in the log; or a blank screen and a go_router assertion ("You have popped the last page off of the stack") when the answer lands during the sheet's ~200 ms exit animation; or a user with a spent single-use code and a live session who is never taken to the next step.
- **Root-cause shape:** the completion code handles ONE dismissed shape, "the State is disposed" (`if (!mounted) return;`), and gets three things wrong. (1) The early return skips a ONE-WAY side effect that already happened (`verifyOTP` consumed the code and created the session), so the hand-off the user needs never runs. (2) An error branch calls `setState` unguarded, which throws on a disposed State. (3) `mounted` stays TRUE through the whole exit animation while the sheet's ROUTE is already popped, so `navigator.pop()` removes the page beneath (on a go_router-only stack, the only page). Related: `GoRouter.of(context)` / `Navigator.of(context)` looked up AFTER the await fail on a defunct element.
- **Fix pattern:** capture router, navigator and `ModalRoute.of(context)` BEFORE the await; one `_fail(message)` helper that no-ops when unmounted and is the only error exit; run the one-way hand-off after the `try`, outside it (a navigation error must never be reported as a failed verification), even if the sheet is gone; pop only while `sheetRoute.isActive`; `if (_busy) return;` at the top of each handler (the disabled button lags one rebuild, so two taps inside one frame run the handler twice).
- **Test shape:** hold the request open with a `Completer`, dismiss through the modal barrier (`tester.tapAt(Offset(10, 10))`), then complete it. Cover THREE dismissal moments, not one: before the exit animation, MID animation (`pump(40ms)` after the barrier tap: State still mounted), and fully gone (`pumpAndSettle`) — `pumpAndSettle` alone tests only the last. Put the mid-animation cases LAST in the file: against a broken sheet they leak a performance-mode request that fails the next test.
- **Prior incidents:** introduced by `c9e2b7`; found by the two-reviewer B-pass of `fa621a` (reviewer A found the early return and the unguarded `setState`; reviewer B found that the first fix used `mounted` as the pop predicate). 2026-11-26, a full SCREEN, not a sheet: Edit Profile `_save` used the dead `ref` after 10+ s of awaits (`c4b8d2`), and the AI body-fat flow's `if (!mounted) return;` dropped a result the server had already counted as the month's one and does not store (`d7a2e4`). Both now go through the `ProviderContainer` captured before the await; test `test/profile/edit_profile_save_closed_screen_test.dart`.
- **Regression test:** `test/contracts/password_recovery_code_length_behavioral_test.dart` (group "dismissing the sheet while a request is in flight": success hand-off, rejected and non-Auth failures, and the two mid-animation cases). Diagnose `fa621a`.

### 2.87 A review-tier registry that is granular by file lets a subsystem spanning directories keep only the directory somebody thought of (NEW 2026-10-03)

- **Telltale:** a change to a subsystem's core files computes a LOWER tier than a change to its part files: `scripts/blast_radius_from_diff.dart` on `lib/core/services/sync_service.dart` printed account while `sync/**` printed platform. Or an exact-path rule that never fires because it names a path that never existed (`lib/core/services/profile_write_service.dart`).
- **Root-cause shape:** `docs/blast_radius.yaml` is ONE writer read by FOUR engines, so a wrong tier is read identically by all of them and no gate can catch a coverage miss. A directory glob or a hand-typed list says what someone thought of, and the catch-all's "add a rule above this line" comment is prose that prevents nothing. Fourth instance of the class.
- **Fix pattern:** DERIVE the set from something that cannot be forgotten (what the engine files import, export or declare as a `part`, across ALL of `lib/`, not only the directory the catch-all lives in: the first derivation stopped at the services layer and left two restore merges in other directories, which the B-pass found), name every exclusion with the function the engine calls and the measured cost of promoting it, fail until each file's tier is decided, and add a rot test for exact paths. Measure that cost against the BASE registry read by SHA: the worktree already carries the new rules and reads every commit as already platform, so the figure comes out zero. Write the boundary ONCE, in the registry's own comment, with its prongs and the verbs that qualify a shared file, and say which prong the cost cap attaches to; a boundary that differs file by file is exactly what review rounds two and three found.
- **Test discipline:** test the directive reader on a synthetic source: double-quoted, conditional, `export`, `part` and `part of`, no space before the quote, two directives on one line, a commented-out import, relative resolution against the importing file's own directory. A reader that handles the shapes its author pictured is blind to the rest: `sync_service.dart` is one library of ten files (nine `part` directives) and the first reader ignored `part`, so a part file placed outside `sync/` would have sat on the account catch-all unseen. "Decided" must mean platform OR named in the declined map, never "some rule claims it": an explicit account rule written for another reason would otherwise count as a decision nobody recorded (four files were). Check that each declined entry is still reached by the engine (a stale map hides a removed import), and that no platform wildcard besides the directory globs claims a services file (a `*_queue.dart` would auto-promote future files). A derivation rooted at one file leaves its neighbours' imports undecided. A derivation over what a subsystem REACHES cannot see what CALLS it (a second restore writer, a retry scheduler): name the known callers in a map whose entries fail when they are promoted, reached by the subsystem, or stop making the call, because a decision that lives only in prose has nothing to contradict it. Pin the exactness policy too: an engine path is claimed by its own rule, and a brand-new file in the family is NOT claimed, or the derivation has nothing left to force.
- **Prior incidents:** `a3d7b1`, `c9f1d3`, the 2026-07-19 sweep.
- **Regression test:** `test/contracts/blast_radius_sync_engine_platform_test.dart`, `test/scripts/plan_review_record_gate_e2e_test.dart`. Diagnose `f2c8a5`.

### 2.88 A "completed is sacred" guard freezes the whole row, but the row's TITLE has a different source of truth than its status (NEW 2026-10-04)

- **Telltale:** two surfaces disagree about the SAME completed day: the completed card, receipt and calendar view show the workout that was performed (they read the LOG, `wlog_<date>` + exlogs), while the Train row and Home Today widget show a different title (they read the schedule ROW). After a cross-device day swap: row "Push + Core", log "PULL + CORE". Reading the code makes the row look "correct" — it is the row the user completed — and a screen that can't contradict its own log is the one you checked first.
- **Root-cause shape:** the restore merge protects a completed row wholesale (`mergeScheduleEntry` returns it unchanged, `plan_integrity_reconciler.dart:105-107`) so a stale snapshot never demotes a completion, and the status overlay spreads `...existingMap`, writing a title only from a cloud TEMPLATE. Both are right about STATUS and wrong about CONTENT: when the completion arrives from another device before the swap was merged locally, the row is frozen at pre-swap content. The completed-day UI reads the log, so it cannot prove the row.
- **Why it survives review:** (a) the completed card is correct, so the bug "isn't visible" where reviewers look; (b) a heal that copies the log's name onto the row looks trivially safe but needs PROVENANCE: the chat handler writes the log name "Chat Workout" while the row keeps its real name, and `?? 'Workout'` fallbacks exist (hence the closed set `kPlaceholderWorkoutNames`); (c) a heal HOOKED where it is convenient (a UI part file) runs on one branch of one path; hook it where EVERY success exit passes (the single public restore entry).
- **Fix pattern:** a local-only pass (no bundle, no network) that sets ONLY the title from the single local log, behind a guard table (completed, non-template — the overlay owns template titles, non-`logged`, non-synthetic log, non-placeholder name, differs ignoring case), run after a SUCCEEDED full restore at the one public entry. Pin each guard with its own test and mutate each.
- ⚠ **Companion trap found by plan review before any code:** `restoreCompletedTick` looks like "a restore finished" but ALSO gated streak decay (`reckonStreakDecayAndPersist`; corrected 2026-10-06, b4e7a1: the gate is now the per-account marker `SyncService.restoreSettledForCurrentUser`, see 2.91). A new "refresh the UI" bump on that tick would persist freeze consumption with the completion history unrestored. Before reusing an existing tick for a new purpose, grep EVERY reader of it. Six plan-review rounds on the swap reconcile died on this class of premise (see `feedback_verify_plan_write_target_has_a_reader.md`).
- **Prior incidents:** `d5a1e7`, `b6e1c8`, `a7d3f1`/`d9b2c5` (restore overwrite/hybrid rows), 2.30, 2.51, 2.74. This one: OI-284, diagnose `d4a7e1`, test `test/contracts/completed_title_follows_log_test.dart`. Open follow-ups on the board: OI-302 (restore keeps the OLDEST cloud log for a double-completed date), OI-294 (a restore that never returns refreshes nothing).

### 2.89 A PRO-only screen whose gate sits on its DOOR only: any other way in skips it (NEW 2026-10-05)

- **Telltale:** a PRO feature is "gated" in the UI, yet a free user can use it: a typed or bookmarked address, a deep link, a notification route, a second button, or a push by route name reaches the screen without ever touching the row that holds the gate. On web the address bar is a door nobody drew on the design.
- **Root-cause shape:** the `gateAndVerify` call lives in the widget that LAUNCHES the screen (a row, a button, a chip) and the screen itself reads and writes the protected data with no check. The gate is a property of one path, not of the screen. Docs then repeat "each destination keeps its own gate", and source pins pin the door ("exactly one push, inside onPro"), which stay green while a second door exists.
- **Fix pattern:** the screen runs the same gate on entry (`gateAndVerify` from `initState`: it answers a locally-free user synchronously, so the first frame is the lock, not a spinner) and shows a locked state for a refused user as an inline card (`ProLockedOverlay`; `showPaywallSheet` returns void, so a pop after it would close the sheet). Its WRITE action runs the gate again (a subscription can lapse while the screen is open, and a Storage write is the reason a feature is server-verified, rule 19), with a re-entrancy guard and a busy state (a stale verify cache plus a slow network makes the gate wait up to 10 s, and the 5-minute cache is stamped only after a 200 answer). A refused user who upgrades gets the gate re-run (`ref.listen` on `subscriptionInfoProvider`). The door's gate stays: a free user should get the paywall, not the locked card.
- **Class rule:** a gate belongs to the data or action it protects, not to the path that usually leads to it; for every PRO screen ask "what if the user is already standing on it?". A client gate is not an enforcement either: say which server rule backs it, or that none exists yet (here none when the class was written: ledger row C5; since migration 154, `progress_photos_pro_insert_rls_rule`, there is one).
- **Test shape:** pump the SCREEN alone against the REAL `SubscriptionService` (that is the typed-address door), FREE and PRO, first frame and settled; count reads through a null test seam so "a refused user reads nothing" is proven by behaviour, not by a source pin; call the write handler twice in one synchronous stretch for the re-entrancy; leave the screen inside the verify for the `mounted` guards; one test through the real door and then the screen so the two locks are shown to compose. Mutate the gate itself, not only the door. Count source references with a word boundary and NO parenthesis (a tear-off `onPressed: _x` is a caller; a count of `_x(` cannot see it, and the first version of this pin missed exactly that), and sweep every `GestureDetector` on the locked screen, one fresh app each, so a new button is caught whatever it calls. Back every "a refresh that changes nothing" assertion with a probe that the refresh DID notify (`SubscriptionInfoData` has no `==`; an `==` would make the test vacuous).
- **Web caveat:** a fresh load goes through `/restoring` and lands on Home; only an already-open tab reaches the address, so the founder's device check says "edit the part after `#` in the same tab".
- **Prior incidents:** none in `docs/diagnoses/INDEX.md` (7b3eaf is gate callbacks, 40c401 the purchase path, c2b8e5 the paywall label); first instance: row R1-04 and B-pass findings B1 / B05 / B11 of `profile-share-grow-order`.
- **Regression test:** `test/contracts/progress_photos_screen_gate_test.dart` (34 tests). Diagnose `b7c1e4`.

### 2.90 A spawned-process test asserts only the exit code, so the one stream that holds the cause is never printed (NEW 2026-10-05)

- **Telltale:** a CI run fails ONE test with `Expected: <0> Actual: <254>` (or `<255>`, `<1>`) and nothing else; the re-run is green; the log says nothing about why. `dart run` exits 254 when the VM cannot compile or load the script (the reason goes to STDERR) and 255 on an uncaught exception, and the failing assertion printed `r.stdout` only, or nothing.
- **Root-cause shape:** each of N assertions hand-writes its own `reason:`, and the sites disagree about which stream to print. On 2026-10-04, of the eight assertions on a spawned gate in `sot_registry_citations_test.dart`, four printed stdout and stderr, three printed stdout only (the failing one among them) and one printed neither. The per-site repair (a `reason:` on every site plus a source pin that counts them) is brittle: the pin's own literal satisfied its third check, a variable renamed away from `r` went unnoticed, and a comment that spelled the red-path text satisfied the gate-test ledger.
- **Fix pattern:** report from the CHOKE POINT that produces the result. The helper that spawns (`runGateOn`) ends with `report(gateDiag(r, <which spawn>)); return r;`, where `report` is a parameter that defaults to `printOnFailure`, so every caller's assertion is covered whatever it names the result, and a test can read what would be printed. `printOnFailure` (`package:test_api`, re-exported by `flutter_test`) prints under the CURRENT test only if that test fails, under the expanded and the compact reporters; a passing test prints nothing. The assertions keep their literal base text (the gate-test ledger matches `exitCode, 1`-style text over the RAW file, comments included).
- **Class rule:** a test that spawns a process reports its exit code, its stdout AND its stderr when it fails, from ONE place, and never assumes which stream carries the reason. Do not add a retry before the cause is measured: it hides the evidence the next failure would produce. Once the cause is measured (class 2.147), retry exactly that signature, scoped to the child it was measured for, and print what the failed attempt said.
- **Test shape:** a pure test of the message builder (a synthetic `ProcessResult(1, 254, 'out-text', 'Error: boom from stderr')` with DISTINCT stdout and stderr values, so a swapped label fails; a 60-line stderr must come out whole); two tests that run the REAL gate, one failing and one passing, and read the report through the `report:` parameter; a source pin sliced from the helper's OWN body (its signature to the next declaration, comments stripped, so the pin's own literals sit outside the slice) that checks the order of spawn, report and return, the default reporter, and the count of every `Process.run*/start` call in the file; and the end-to-end proof: make the spawned script uncompilable in a sandbox copy and read the failing tests' logs.
- **Traps:** (1) a helper that wraps the whole assertion hides the literal red-path text `check_gate_test_ledger.dart` searches for, and a comment that spells it satisfies the ledger with no assertion behind it (it matches the RAW text); (2) a whole-file `contains` pin is satisfied by its own literal, so slice the helper's body; (3) a pin that checks pieces of text without their ORDER, or without which variable they name, survives edits that break the wiring (round 2 measured five); (4) `printOnFailure` text appears UNDER the failing test, after the stack, not inside the `Expected` / `Actual` lines.
- **Prior incidents:** `a7f3d1` (2026-07-27: an independent reviewer saw one non-reproducible run with 5 spawn-level failures, exit 254, not assertion failures); not a recurrence of `4f2a9e` (a `GIT_*` leak into a nested `flutter test`), `c3f8e1` (CI's `GITHUB_*` variables leaking into a spawned gate) or `c3f9a7` (subprocess test timeouts). First sighting of this class's REPORTING defect: CI run 37203140849 (2026-10-04); the re-run was green and the cause is still unexplained (ledger row C3). Same family, other defect, found 2026-10-05 and not fixed (ledger row C7): `contract_sweep_e2e_test.dart` inherits `CONTRACT_SWEEP_NESTED=1` when the pre-push sweep runs it.
- **Regression test:** `test/contracts/sot_registry_citations_test.dart` (33 tests, 5 of them new: group "gateDiag (the failure report of a spawned gate)" has 2, and group "gate subprocess (main() wiring)" has a real failing run, a real passing run and the order-sensitive pin).

### 2.92 A process-wide "restore finished" counter used as a per-ACCOUNT gate (NEW 2026-10-06)

- **Telltale:** the Home streak number and the freeze chip disagree. The streak is a read-only walk that SIMULATES freeze spending, so it keeps its value through missed days; the chip shows the PERSISTED count, which never dropped. Or the opposite after a sign-in swap: a freeze is debited a fraction of a second before `restore_started`, for a day the cloud shows as completed. A cloud row whose `streak_freezes_used_dates` and `available` did not move after a cold start is the evidence that no debit persisted (a missing consume event is NOT evidence: LOW-priority events drop under client cooldown).
- **Root-cause shape:** the persist was gated on `restoreCompletedTick > 0`, a `ValueNotifier<int>` on the `SyncService` singleton whose real job is "repaint the tabs". As a GATE it is wrong twice: (1) it is bumped only by the background heal, which is attached AFTER the cold-start rollover has been awaited, so at the one rollover a once-a-day user gets the tick is 0 and nothing re-runs the reckon; (2) `_onUserChanged` never reset it, so after an account swap in the same process the new account inherits an open gate and the reckon persists against its PRE-restore rows.
- **Why it survives review:** every individual piece reads right ("gated on the restore", "bumped after the heal"); the defect is the CLOCK: the gate opens after the only moment it was needed, and nothing says whose restore it was. The unit test that sets the tick to 1 and calls the reckon passes.
- **Fix pattern:** gate on a marker that NAMES the account (`_restoreSettledUserId`), set by the ONE public restore entry only when the restore succeeded and no streak-critical op REPORTED a failure, read through a PURE getter that also requires the live uid and the Hive owner to equal it, cleared in `_onUserChanged`. The failure set cannot be read from `_safeRestoreOp`'s catch: every op swallows its own error, calls `_reportSyncFailure` and returns normally, so collect at the funnel with a ZONE-scoped sink (a field would be polluted by a concurrent lightweight restore) and an EXACT allowlist (never a `restore_` prefix: `weeklyFullSync` pushes through `_safeRestoreOp`). A lookup that fails EMPTY by design (`_deletedTemplateCloudIds`) must note the collector itself, AND a writer that runs AFTER the marker settled outside any zone (`PlanIntegrityReconciler.reconcile`) must be able to tell "could not answer" (`null`) from "answered: none" (`{}`) — the B-pass found the fail-empty answer there resurrecting a deleted template's day for the reckon to debit. Run the reckon from the heal (and from the CONTINUE escape: `healAfterRestoreWhenSucceeded`) and bump the tick LAST.
- **Class rule:** a counter that means "something happened" must not gate a decision about WHOSE data is ready. Ask three questions of any such gate: when does it open relative to the first caller that needs it, what closes it on an account swap, and who else reads the same counter.
- **Companion class (same batch, `c9d2f6`):** a whole-row restore merge that is cloud-wins for a key family the local device owns and pushes (the freeze count, the last-refill date, the first-PRO flag). A merged write-back of a ONE-SHOT flag must follow the value it guards: the first version claimed the first-PRO grant (flag `local || cloud`) next to a count the same-week LOWER rule had clamped back, which would have blocked the idempotent re-grant for good — an eaten grant leaves the flag at the cloud's value. Production runs `_restoreUserProgress` BEFORE `_restoreFreezes`, so the correct rule only ever sees the already-clobbered row; the lightweight and sign-in paths never run it at all. Route every whole-row writer through the ONE merge rule.
- **Prior incidents:** `f9d2e7`, `9c4a17`, `a8f3d1`, `e9d4b7`, `9c8958` (the "streak 1 / freeze 1 after idle days" family), 2.19, 2.44, 2.88. Open on the board: OI-293 (restore outcomes unobservable), OI-294, OI-279 (pull on resume).
- **Regression tests:** `test/contracts/streak_reckon_restore_settled_behavioral_test.dart` (59 tests, 10 + 12 B-pass mutations), `test/contracts/progress_restore_freeze_merge_behavioral_test.dart` (41 tests, 7 + 5 B-pass mutations). Diagnoses `b4e7a1`, `c9d2f6`.

### 2.93 PostgREST truncates every read to 1000 rows with a 200, and an offset pager on a non-unique sort skips and doubles rows (NEW 2026-10-07)

- **Telltale:** after a reinstall the app holds fewer rows than the cloud (a lost `workout_schedule_completions` row is a lost completed day, which the streak walk reads as a missed day) and nothing reported an error; a table whose restored count is exactly 1000; or a paged restore that is missing some rows AND holds others twice, only where many rows share a timestamp (a batch insert's `now()`).
- **Root-cause shape:** PostgREST clamps EVERY response to `db-max-rows` (1000 on this project) with HTTP 200 and `error === null`; no status, no total, no signal except the row count, which is ambiguous (end of data, or a cap below the page size). So (1) a bare `select()`, or a `.range(0, 49999)`, returns at most 1000 rows and looks like a small table; (2) a pager that orders by one column lets two page requests return tied rows in different orders, so a row on the seam is skipped and another is served twice; (3) the loop's STOP condition carries an assumption: a SHORT page ends the read only while the cap equals the page size, an EMPTY page is cap-independent but costs a request and can loop on a stub that ignores the offset.
- **Why it survives review:** every read looks right and answers 200; tests use a handful of rows, or a fake database that ignores `limit`, `range` and `order` (so removing them stays green); the cap is a platform setting that appears nowhere in the code.
- **Fix pattern:** page every read that can exceed 1000 rows (the client's `SyncService._fetchAllRows`, the Edge Functions' `_shared/paged_fetch.ts`); order by a list whose LAST column is unique per row (`id`, or the primary-key column on a table with no `id`: `readiness_daily` is (user_id, date)); write `ascending:` on every NEW order term (the Dart client defaults descending, supabase-js ascending); scope by the user FIRST on every page; announce the ceiling (`restore_row_ceiling_hit`); and put the stop-condition assumption on the ledger. A sibling loop (`syncCommunityItems`, the nutrition loop) takes the same tie-break: grep for every `.range(` before declaring the class closed.
- **Class rule:** a read of user history is a PAGED read; its sort key must end in a unique column; the platform cap is an assumption that belongs in the ledger, because no test can detect it changing.
- **Test shape that can fail:** a stub that REALLY pages (filters, the comma-joined `order=` list, offset/limit, a 1000-row clamp, tied rows reversed on alternate requests) driving the real service, a NEGATIVE CONTROL that shows the same stub loses and doubles rows without the tie-break, a dataset where EVERY page seam straddles a tie group (2,499 = 833 x 3, not 2,500), and a check that every filter and order column the code SENT is a live column. A test of a modelled cap documents the assumption; it cannot detect the platform changing.
- **Prior incidents:** OI-79 (`paged_fetch.ts` exists because of it), F37 (sleep history through `_fetchAllRows`), `e4c1d7` (the single-call restore Edge Function), `c7e2a9` (the legacy client reads, the nutrition loop, the community pull). Related: 2.30, 2.49.
- **Regression tests:** `supabase/functions/restore-user-snapshot/paged_reads_test.ts`, `test/sync/restore_legacy_paging_behavioral_test.dart` (40 tests, 46 mutants). Diagnoses `e4c1d7`, `c7e2a9`.

- **2026-10-06 update (`e6c4a9`, PR 1 of the spawn-test batch): the choke point moved into a SHARED helper.** `gateDiag` and the per-file `report = printOnFailure` parameter are gone: `test/helpers/spawn.dart` owns `spawnDiag` (the same format, whole, `List<int>` safe), `runSpawn` / `runSpawnAsync` (spawn, THEN report, then return; the order is pinned once, on the helper) and `startSpawn` + `reportSpawn` for the `Process.start` sites, and `defaultSpawnReport` handles the case the per-file version did not: a spawn made from `main()` at load time (nine test files run `which dart` there) has no current invoker, so `printOnFailure` throws `StateError`; the default prints only for a FAILED child there. The `sot_registry_citations_test.dart` assertions moved with it: its `gateDiag` group is `spawnDiag` in `test/contracts/spawn_helper_test.dart` (stricter: exact-string equality), its order pin is the helper's, its report-count assertions find the gate's report BY LABEL (the fixture's git setup spawns now report too). The other 50 spawn test files migrate in PR 2 (their per-site `reason:` text cannot be trusted; the strict site guard replaces the hand list in `gate_e2e_env_hermetic_test.dart`).

### 2.91 A spawn test is green only because nothing in the ambient environment contradicts it (NEW 2026-10-07)

- **Telltale:** a test that spawns a script keeps its own 3 to 5 name `_cleanEnv()` / `scrubbedEnv()` and passes everywhere you run it, and nobody can say what it would do under the operator's shell, a hook, or CI. The first time a variable it never stripped exists (`CONTRACT_SWEEP_NESTED`, `MINT_MIG_REMOTE`, `GIT_CONFIG_*`, `DART_BIN_OVERRIDE`) it fails, or worse, passes while a real tree is touched.
- **Root-cause shape:** N copies of a hand-written filter drift (recurrence of 2.56: `4f2a9e`, `c3f8e1`, `d81f3c`, `d9e4b1`, `e6c4a9`). Green-in-both-arms says nothing about the filter; only a run with a POISONED parent, on the original form and on the fixed form, measures it. On 2026-10-07, 6 of 50 files failed or leaked in their original form under the poison and 44 were clean.
- **Fix pattern:** one helper (`test/helpers/spawn.dart`) that scrubs by the repo's canonical list and reports from one place, plus a STRICT site guard (`test/contracts/spawn_sites_guard_test.dart`) so a new test cannot bring its own filter: no raw spawn, no whole-parent map, every `startSpawn` reported, no local dart locator, a pin on the former files.
- **Class rule:** a spawn test goes through the helper; a change to the scrub list or to a migrated file is verified with a poisoned-parent run on BOTH arms, and a poison that nothing can observe is stated as vacuous, never counted as evidence. A guard is first run in report mode and compared with an independent census before it is allowed to fail.
- **Traps:** (1) the PUSH_BEFORE poison `0000...` equals "unset" for `check_plan_review_record_exists.dart` and `GITHUB_EVENT_PATH` is read only when `PUSH_BEFORE` is empty, so each needs its own variant; (2) on the base arm every `dartBin()` locator returns the recording override, so `override_present=yes` there is intended and only a `yes` on the migrated arm is a leak; (3) a green local run describes this machine's layout (PR 1's CI failure): run with `dart` reachable only through a symlink directory.
- **Regression test:** `test/contracts/spawn_sites_guard_test.dart` (15 tests; strict on the real tree; synthetic mutants for G1 to G5 and the marker rule), `test/contracts/spawn_helper_test.dart` (`runSpawnWithInput`: 4 tests).

### 2.94 A shared in-flight flag is its own mirror: a static bool that guards a paid call cannot wake the second screen, and a guard's state is written only after the slow call (NEW 2026-10-07)

- **Telltale:** a fix for "this paid/slow call fires more than once" adds a guard (a bool, a `mounted` check, a once-per-day stamp), and a reviewer finds a path the guard does not cover: a re-open mid-call, a second trigger the same fix added (a `ref.listen`), or a disabled button that never re-enables. The Generate button is greyed out with no spinner and no text.
- **Root-cause shape:** (1) the dedupe key (a cache stamp) is written only AFTER the slow call returns, so everything that starts inside that window reads "due" and fires; (2) a plain `static bool` is shared by every State instance but rebuilds only the one that ran the call, so a screen opened mid-call never wakes; (3) the call has no timeout of its own (`callFunction` has none; `retryColdStart` retries cold-start 502/503/504 three times), so the flag can be held for minutes; (4) `setState` before the `try` means a throw skips the `finally` and wedges the flag.
- **Why it survives review:** the author tests the single-screen path; the guard "obviously works"; and the new trigger that creates the second caller was added by an EARLIER fix in the same batch (round 1's `ref.listen` caused round 2's finding; round 2's static bool caused round 3's).
- **Fix pattern:** make the guard a unit, not a field: `WeeklyReportCallGate.runExclusive(body)` (observable `ValueNotifier`, flag cleared in its OWN `try/finally`, caller guards `mounted` before any `setState`); every screen subscribes in `initState`, unsubscribes in `dispose`, and on change re-reads the cache and rebuilds (deferred to a microtask because the gate can flip inside a build/listen phase); `.timeout()` at the call site with a friendly message.
- **Class rule:** when a finding is fixed by ADDING a caller or trigger, list every path that now reaches the guarded call and ask WHEN the guard's state is written. A guard shared across widget instances must be observable and time-bounded.
- **Test shape that can fail:** behavioral tests of the gate (second call's body does not run, a throw clears, a timed-out body clears, listeners see true then false); source pins scoped to the method body and order-checked; mutate with CODE (a comment-only mutant is equivalent when the pin strips comments).
- **Prior incidents:** `d7b2e5` (issue #78). Related: 2.25 (a guard checked at async entry, not at the side effect), 2.43 (un-debounced fire-and-forget fan-out).
- **Regression tests:** `test/contracts/weekly_report_video_and_refresh_issue78_test.dart` (24 tests).

### 2.95 A guard regex written for the shape you just wrote misses the list, schema-wide, unqualified and search_path forms of the same operation (NEW 2026-10-07)

- **Telltale:** a tripwire or second-door scan over later migrations is green, and a reviewer shows a migration that defeats it with a one-token change: `GRANT ... ON progress_photos, other TO x` (a table list), `GRANT ... ON ALL TABLES IN SCHEMA storage`, an unqualified `objects` under a changed `search_path`, or `SET session_replication_role = replica`.
- **Root-cause shape:** the pattern was derived from the author's own statement (`ON public.progress_photos`, `storage.objects`), so it matches that spelling only; the same permission or write path has three or four other spellings in SQL.
- **Why it survives review:** the pins are mutated by DELETING the protection, never by respelling the attack; the author's mutants share the author's blind spot.
- **Fix pattern:** write the pattern against the grammar (`(?:GRANT|REVOKE)\b[^;]*?\bON\b[^;]*?(?:name|ALL TABLES IN SCHEMA ...)`), make schema qualification optional, add the session-level switches (`session_replication_role`), and anchor predicate-parity pins so a widened copy (`OR`, `+`, `-`, `:`) cannot satisfy a substring match.
- **Class rule:** for every guard over SQL text, list the spellings of the operation (list, schema-wide, unqualified, role-level setting) and add one synthetic respelled case each that must fire.
- **Prior incidents:** `d8f2a6` (B-pass round 5, findings B1-B5). Related: 2.39 (a mutation set built only from "delete the protection"), 2.126 (a positive grep cannot see a defect in an argument).
- **Regression tests:** `test/contracts/progress_photos_pro_insert_rule_test.dart` (211 tests; the synthetic L37-L40 and isolated C3d/C3a/C2b/C3k/C4b cases).

### 2.96 One screen state with several async writers: each path "obviously" sets it, and the order they finish in decides what the user sees (NEW 2026-10-08)

- **Telltale:** a screen with a state enum (`checking / granted / readOnly / denied`) and photos/error fields that are assigned from the entry, the Retry button, a purchase listener, a delete, a capture and a refusal handler. A reviewer produces an event ordering where a late, stale result overwrites a newer one (a stale EMPTY read locks a payer out; a downgrade hides a lapsed user's photos), or a failed read is read as "nothing there".
- **Root-cause shape:** every writer was added by a different fix and each was correct alone; a guard (a generation counter) was put on ONE of them, which orders nothing across the other four. A failed read that returns `[]` (the repository's swallowing `list()`) is then indistinguishable from an empty gallery (class 2.49).
- **Why it survives review:** each path is tested alone; the interleavings are not in anyone's head; the first review round fixes the writer it was shown.
- **Fix pattern:** ONE method assigns the state (`_reload`): it takes `++_seq` first, re-checks `mounted && gen == _seq` after EVERY await, decides from the gate verdict of THIS call (never from state read at the start), keeps what is on screen when a read fails (the repository exposes a strict read that throws), and releases its in-flight counter in a `finally`; a flip that arrives mid-reload is remembered (`_dirty`) and causes at most one re-run. Pin it by source: no assignment of the state outside that method.
- **Class rule:** when you add the Nth trigger of an async state change, do not add a guard to it — route it through the one writer. A read helper that swallows errors must not be used where "empty" has a consequence.
- **Test shape that can fail:** an event-order test (two calls, the older finishing last), a payer-upgrades-mid-reload test, a dispose-with-read-pending test, a failed-refresh-after-delete test; mutants: the sequence check removed, the decision taken from stale state, a failure read as empty.
- **Prior incidents:** `c2b7e4` (progress photos, unit B2; four plan-review rounds). Related: 2.49 (an error fallback picking the destructive default), 2.28 (a sheet rendering a captured snapshot), 2.94 (a shared in-flight flag is its own mirror).
- **Regression tests:** `test/contracts/progress_photos_lapsed_flow_test.dart` (19), `test/contracts/progress_photos_screen_gate_test.dart` (source pins: `_reload` is the only writer).

### 2.97 A day window selected by a column that is the WRITE time, not the day (NEW 2026-10-07)

- **Telltale:** a "last N days" read keyed on `completed_at` (or a UTC date) returns an old log edited today inside today's window, or drops a log the coach moved forward; a recency notification re-announces an old PR after an edit.
- **Root-cause shape:** `workout_log_exercises.completed_at` is the device's write time. The workout's DAY is only in `workout_log_id` = UUID v5 of `workout_<IST date>` (`SyncService._deterministicId`). Readers written when `completed_at` was the day (before edits and reschedules existed) kept using it. Same family: a reader filters `is_pr` BEFORE it dedupes superseded rows, so a stale PR on the old-count row survives; a recency window shorter than its cron period (20 min vs hourly, migration 141) drops rows nobody reads.
- **Fix pattern:** one shared rule (`_shared/live_exercise_rows.ts`, SoT `wle_live_summary_read_contract`): select by `workout_log_id IN (v5 of each window date + the missing-date bucket)`, attribute rows to their resolved day, dedupe to one live row per (user, day, exercise) BEFORE any `is_pr` filter or cap, and for a cron read the tick-aligned half-open window `[floor(now)-period, floor(now))` and announce only winners written in that window.
- **Test shape:** a fake client that applies the SAME filters PostgREST does (`in`, `is`, `ilike`, count on page 0, a page cap), because a fake that ignores the id filter makes the "edited old log" case vacuous; a missing-date-bucket row proves the in-memory window filter; cadence read from the migration WRITER, comment-stripped, not from a constant.
- **Prior incidents:** 7ad0d3 (IST day boundaries), OI-307 / OI-246 follow-up (superseded and tombstoned rows), APK #12.6 (volume x sets).
- **Regression test:** `supabase/functions/_shared/live_exercise_rows_test.ts`, `exercise_day_test.ts`, `pr-detection/window_test.ts`; diagnoses `a1c7e3`, `d4fab6`, `c9ef01`.

### 2.98 A history index committed as a WHOLE-MAP snapshot, and a restore that records nothing it wrote (NEW 2026-10-09)

- **Telltale:** unchanged rows are re-uploaded every sync pass; right after a restore the first push re-upserts every restored row; two quick syncs make the second pass push what the first just confirmed.
- **Root-cause shape:** `SyncSkipIndex` hydrated `_stored` once at construction and `commit` wrote the whole map back, so an overlapping pass overwrote the other pass's confirmations (D5a). Separately, the restore wrote Hive rows equal to the cloud but recorded no fingerprint, so the push could not know they were already there (D2e).
- **Fix pattern:** a pass tracks only its OWN deltas (pushed-and-confirmed fingerprints, forgotten keys; skipped keys are in neither) and `commit` applies them to a fresh re-read in one synchronous section; a restore that WRITES a row records the fingerprint the push would compute, built by the SAME extracted function (`_buildExlogPushBundle`), only when its put ran.
- **Test shape:** two index instances built before either commits; mutate the merge base back to the snapshot. For the restore: restore then push and count the upserts, a local-wins row that is NOT recorded, and both kill switches.
- **Prior incidents:** OI-204 / d3f8a6 (the skip index itself), e6a2d4 (restore completeness).
- **Regression test:** `test/sync/sync_skip_index_overlap_commit_test.dart`, `test/sync/exlog_restore_fingerprint_l1a3_behavioral_test.dart`; diagnoses `a8c4e5`, `f3d2a7`.

### 2.99 A new script line or test trips a repo-wide census it never mentions: the env-read manifest and the "tests that run the real hook" pin (NEW 2026-10-10)

- **Telltale:** a change that is correct and well-tested goes red in `test/contracts/spawn_env_manifest_test.dart`, in a file you did not touch, with `Actual: Set:['ALLOW']` or a set of test paths one larger than expected. It surfaces only in the FULL suite (38 minutes); the targeted tests for the change are green.
- **Root-cause shape:** two derived censuses read the whole tree. (1) Any `${X:-..}` / `${X:+..}` in `scripts/*` is classified as a READ of environment variable `X`, even when `X` is a plain local the script assigned two lines earlier, so a harmless convenience expansion demands a human classification. (2) The D2 recursion pin enumerates every test that executes the real `scripts/pre-push.sh` (or the sweep runner) and fails when a new one appears, because such a test can recurse if it forgets `CONTRACT_SWEEP_SKIP`.
- **Fix pattern:** write the plain form (`if [ -n "$ALLOW" ]; then ... fi`), not the expansion. For a new test that runs the hook (even a verbatim COPY of it in a scratch repo), set `CONTRACT_SWEEP_SKIP=1` AND add its path to the expected set in the D2 pin, with a one-line comment saying why it is safe.
- **How to find it BEFORE the 38-minute run:** after adding a script or a test that spawns one, run `test/contracts/spawn_env_manifest_test.dart` and `test/contracts/spawn_sites_guard_test.dart` (about 20 seconds). They are the two files that scan the whole tree for what your change just added.
- **Prior incidents:** the same family as 2.91 (a spawn test green only because of the ambient environment); batch `speedup-b1-prepush`, 2026-10-10 (hit twice in one batch: once for the new e2e test, once for `${ALLOW:+..}` in `safe_pr_merge.sh`).
- **Regression test:** `test/contracts/spawn_env_manifest_test.dart` (the D2 pin lists `test/scripts/pre_push_branch_push_skip_e2e_test.dart`); diagnose `c7a3e9`.

### 2.100 An upsert body that carries NULL for columns the device does not hold blanks another writer's values (NEW 2026-10-11)

- **Telltale:** a value entered on one device (or by another writer) disappears after a second device syncs; the cloud row has NULL in sites the first device had filled; `body_measurements` rows lose `chest/waist/hips/arms` whenever a device that logged only some sites pushes.
- **Root-cause shape:** the push builds ONE payload from a per-day Hive record that holds only the fields this device wrote (or restore wrote with explicit nulls) and sends every column, nulls included. PostgREST assigns an explicit null and leaves an ABSENT key alone, so a Map upsert body (supabase-dart sends no `columns=` for a Map) turns "not held on this device" into "erase". Sibling of 2.51 (wholesale-replaced container) for plain columns.
- **Fix pattern:** one payload builder; the wire body carries only what the device holds (finite numbers, String notes); the skip FINGERPRINT stays the legacy-shape content so a wire-body change, an upgrade or a kill-switch toggle re-pushes nothing (a re-push of held values is itself a stale-overwrite trigger; the fingerprint is coupled to the site registry, so APPENDING a registry token re-fingerprints every stored day once); a record holding nothing pushes nothing; pin HEAD's wire body and fingerprint as literals captured from the unmodified tree so the "byte-identical when the switch is set" claim is not checked against the code under change.
- **Test shape:** a cloud model in `SyncStubServer.writeResponders` that assigns every key present in the body (nulls included) and records, never throws, when `Prefer: resolution=merge-duplicates` or `on_conflict` is missing, with a NEGATIVE CONTROL (the legacy body through the same model blanks the sibling); the real two-device flow (restore-shaped record, then the real writer, then a pass).
- **Residual (documented, founder rule "last sync or write wins"):** the body still sends every HELD site, so a stale held value can overwrite a value another device corrected. Triggers: a new site added on this device, `sync_epoch` clearAll, `disable_measurement_hash_skip`, the first push of each restored day, an offline-retried push, and a cross-channel PULL FILL (a pulled site changes the record's fingerprint, so the next push sends every held site; pinned by the RESIDUAL test in the harness file). A per-site pending set is the L2b entry criterion.
- **Sibling sweep (B-pass):** `_syncWeightLogs` (`notes`) and `_syncSleepLogs` (`quality`, `bed_time`, `wake_time`, `notes`) carry the same explicit-null pattern. Triaged, not fixed: atomic per-day records, no in-repo writer of those columns, live 2026-10-11 `sleep_logs` 0 rows and `weight_logs` 69 rows with 0 notes. OI-332 holds the obligation for the first writer that sets them. When you fix this class, grep every `.upsert(payload` in `sync/` for `log['...']` nulls before closing.
- **Test-shape addendum:** a merge call whose ARGUMENT ORDER matters (`mergeCloudSitesIntoLocal(local, cloud)`) is invisible to a `contains('...(')` source grep; the cross-channel pull is unreachable without an auth session, so `SyncService.pullMeasurementsForTest` (a `@visibleForTesting` seam, like `restoreWorkoutPlanForTest`) drives the real `_pullMeasurements`. A "nothing is reported" assertion over a fire-and-forget report needs either a deterministic observable (the skip index stores a fingerprint only for a CONFIRMED push) or a settled, op_type-filtered look; a bare path filter races the success event, which posts to the same function.
- **Prior incidents:** 2.51, `c4d8a2` (never clobber with null), `a3e7d9` finding 2 (omitted vs explicit null), `d8a2f6` (server-key preservation).
- **Regression test:** `test/sync/body_measurement_push_merge_safe_test.dart`, `test/sync/measurement_push_rules_test.dart`, `test/ai_coach/log_measurement_site_whitelist_test.dart`; diagnose `c8a4d1`.

### 2.101 A gate decides on a rendering of the change that the change's own author can edit: repo-controlled git config, trimmed or quoted paths, a regex `.`, a lenient decoder (NEW 2026-10-11)

- **Telltale:** an exemption or a tier decision made on the output of `git diff --name-only` (or any path list) passes a change it should refuse, but only for an odd spelling of a path: a leading space, a line terminator in the name, a byte that is not UTF-8, a gitlink under a `.gitmodules` that says `ignore = all`, a rename. Every targeted test with an ordinary file name is green; the bug surfaces from a probe or an independent review, not from a failing test, and each review round finds another instance.
- **Root-cause shape:** the list passes through lossy steps before the decision, each added as "robustness" by someone who treated a path as text instead of as its bytes: `trim()` on every path and on the whole command output (a look-alike ` pubspec.yaml` becomes the real file), C-quoting of non-ASCII names, rename detection printing only the destination, a glob `.` that does not match a line terminator, a lenient UTF-8 decoder collapsing distinct bad bytes into one U+FFFD, and git's OWN behaviour configured by a tracked file the pusher writes (`.gitmodules` `submodule.<n>.ignore = all` makes `git diff` omit the gitlink). The commit's author controls every one of them.
- **Fix pattern:** read the list as raw bytes the way git stores it (`-z`, `--no-renames`, `--ignore-submodules=none`, `stdoutEncoding: null`, strict UTF-8 where an invalid byte means NULL = "git could not answer"), compare EXACTLY (only the empty split artefact is dropped), compile globs with `dotAll`, and keep NULL distinct from an empty list all the way to the call site (an empty list reads as feature tier and PASSES). Fix the class, not the instance: grep every `.trim()`, `name-only` and glob compile between git and the decision.
- **Test shape:** a CONTROL (the unspoofed change passes) plus the look-alike for each lossy step. Build the odd paths with `update-index --cacheinfo`, or with `git mktree -z` + `commit-tree` when the name holds a control character (git for Windows refuses it and NTFS cannot hold it). Setup guards must prove the attack is REAL (plain git hides the gitlink, the flag shows it). Drive the producer directly (a throwaway Dart program: the CLI folds NULL and empty into one exit code) and drive each call site with a diff git cannot answer (rename the parent's root tree object out of the store; rename, because loose objects are read-only on Windows).
- **Prior incidents:** OI-58a / OI-58b / OI-70 / OI-71 (the gate-input family, `docs/audit/gate-input-family.closure.yaml`); batch `speedup-b2-bump-exemption`, 2026-10-11 (diagnose `34e764`: the leading-space look-alike, its Dependabot sibling, the line-terminator tier hole, and the hidden gitlink that an independent B-pass found after the author's own probing had stopped).
- **Regression test:** `test/scripts/gate_input_family_e2e_test.dart`, `test/scripts/version_bump_git_lib_test.dart`, `test/scripts/version_bump_exemption_test.dart`, `test/scripts/plan_review_record_lib_test.dart`; diagnose `34e764`.

### 2.102 A bound written as `value <= 0` lets NaN and Infinity through, and one stored non-finite value breaks every JSON encode around it (NEW 2026-10-11)

- **Telltale:** an absurd finite value (a waist of 3000, or 32 typed in inches) reaches the model as fact; a model field of the wrong type (`"82"`) makes the chat parse throw inside `send`, so the error bubble replaces the reply that was shown; a record dated by a wrong device clock shadows real values; a context builder throws on `as num?` / `as String?` of a stored field. The non-finite chain (a `JsonUnsupportedObjectError` out of `jsonEncode`, the coach or the snapshot push stops for ONE user) is a LATENT hazard unless something stores NaN or Infinity: find the producer before writing the story (here the proxy's `JSON.stringify` turns an Infinity into `null` and a bare `NaN` fails its `JSON.parse`, so the chat path cannot deliver one; a text field could only if its formatter let letters through: `double.tryParse` accepts `NaN`, `Infinity` and `1e999`, but the Landing B sheet's `FilteringTextInputFormatter` keeps only a leading digit prefix, so it cannot produce one; the non-finite guard is defence in depth).
- **Root-cause shape:** the only guard at each entry point is the negative form `v <= 0`. NaN fails every comparison, so it passes; `jsonDecode('1e999')` and `double.tryParse('1e999')` are Infinity; there is no upper bound at all. The stored value then meets a reader that CASTS instead of testing and a serializer (`jsonEncode`) that throws on NaN and Infinity. The reader sits on a shared path (the chat context and the snapshot push compile the same `buildAiContext`), so one bad value takes down both.
- **Fix pattern:** ONE table of inclusive ranges and ONE predicate in the POSITIVE form (`v >= min && v <= max`: NaN fails both comparisons and Infinity fails the range; the negated form `!(v < min || v > max)` accepts NaN, which is mutant A1-01 of the diagnose-doc); every bound a multiple of the rounding step (a fixed-point test), so a parse that checks the raw value is never looser than a writer that checks the rounded one; rounding written as `double.parse(v.toStringAsFixed(1))` (total on NaN and Infinity, where `(v * 10).round()` throws `UnsupportedError`); the same table enforced at the parse, the writer and the READER, per field, so an invalid newer value lets an older valid one show through, the reader judging (and returning) the SAME rounded value the writer judges, or it hides what the writer would accept; reject rather than clamp when the usual error is a unit mix-up (a clamp turns 32 inches into a confident 50); `is` tests instead of casts at every read, and an event for the wrong-typed value too (an `is` test that replaces a throwing cast turns a loud failure into a silent one); one event (site and below / above / nonfinite / wrongtype, never the value) as the observation when there is no kill switch.
- **Test shape:** literal boundary probes (a table that reads the spec follows a moved bound and its mutant stays green); NaN, both infinities and null rows on the predicate; totality rows on the rounding; a golden fixture of the OLD reader's output on clean data (run the old code first and paste the literal) and a dirty fixture the old code throws on; event assertions in BOTH directions (an accepted value emits nothing, a rejection leaves exactly one exact message); tie-break fixtures built so each comparator level and direction has a mutant only it kills; fixtures in the shape Hive hands back after a restart (`Map<dynamic, dynamic>`, not the in-memory `Map<String, ...>` literal, or a reader that narrows the type passes every test and sees no record in production) plus one real close-and-reopen round trip; the writer at an instant whose UTC date differs from its IST date; independent assertions on every stamp of a new record (copying a field from the record under test into the expectation asserts nothing); a rounding pinned at decimal ties, where `toStringAsFixed(1)` and `(v * 10).roundToDouble() / 10` part ways.
- **Prior incidents:** `4e8f1b` (nutrition: a clamp at every write path), `a3f6c9` (a second write path bypassed the clamp), `f8c1a5` (clamp on read what no in-app writer can produce), `b2f7c4` (a forecast with no sanity clamp).
- **Regression test:** `test/contracts/body_measurement_bounds_behavioral_test.dart`, `test/contracts/body_measurement_readers_behavioral_test.dart`; diagnose `7c3e9a`.

### 2.103 A test clock pinned to the day the test was written cannot tell the seam from the device clock, and goes red the morning after (NEW 2026-10-12)

- **Telltale:** a test file sets `setTestClockTo(DateTime.utc(<today>, 6))` (or a fixture date equal to the authoring day) and is green; the B-pass reviewer reads the production line it exercises and finds it reads the REAL clock (`DateTime.now()`), or finds a mutant that replaces `istTodayStr()` with `istDateStr(DateTime.now())` surviving. The day after, three tests read a record under yesterday's key (`null as Map`) and a fourth finds its record dated after the pinned "today" and dropped as a future date. Also: a row that decides on a YEAR (`formatShortIstDate`) passes a mutant that reads the device clock until the year turns.
- **Root-cause shape:** the fixture clock equals the real clock on the day it is written, so the two clock sources agree and every comparison between them is vacuous; at 06:00Z the IST and UTC days also coincide, which hides the day-key variant of the same drift. Distinct from 2.76 (a synthetic clock anchored before slow setup): here nothing is slow, the seam and the device simply read the same date.
- **Fix pattern:** where production code reads the REAL clock, the test sets NO clock and derives its expectation from the real clock it too reads (`istDateStr(DateTime.now())`, or scan the box for the one record), never from a literal; where production code goes through the seam, pin the seam to a year the real clock is not in (2031) and to an hour where the IST and UTC days differ (20:00Z), and add one row per consumer that would change its answer if it read the device clock instead. A CI run on the authoring day cannot find this: ask "what is the date on which this test turns red?" for every `setTestClockTo` and every date literal.
- **Test shape:** the same assertion under a seam clock far from the real date; `Last: ... 3 Feb` (same year as the seam) against `12 Sep 2026` (another year) in one widget row; the IST-vs-UTC day in the prompt stamps at 2026-03-15T20:00Z; a mutant per consumer that swaps the seam for the device clock, run on the final tree.
- **Prior incidents:** `2.76` (clock anchor), the Landing A reader test run under `TZ=UTC` (host-local "today").
- **Regression test:** `test/contracts/measurement_chat_path_off_identity_test.dart` (no clock, no date literal), `test/features/profile/body_measurements_sheet_test.dart` (the 2031 row), `test/contracts/measurement_prompt_state_behavioral_test.dart` (the 20:00Z rows); B-pass finding `BPB-B1` / `BPB-B7` in `docs/reviews/coach-measurement-sheet-ui-bpass.md`.

### 2.104 A widget inserted AFTER the event a scroll-to-bottom was scheduled for takes its height from the list and leaves the last item clipped (NEW 2026-10-13)

- **Telltale:** a chat (or any top-anchored list with a controller) calls `animateTo(maxScrollExtent)` in a post-frame callback when its data changes, and a sibling in the same `Column` appears LATER because a different state flips (`isSending` ends after the reply is appended and the notes extraction finishes). The viewport shrinks by the sibling's height, the offset stays, and the last bubble's bottom is under the new widget until the next scroll. Reproduces under every reply while the sibling's condition holds.
- **Root-cause shape:** `maxScrollExtent` is computed once, in the frame the data changed, and nothing re-runs it when the viewport changes. Two events, one scroll target. Found by a reviewer reading the send flow (`ai_coach_provider.dart:952,962,971,1118`), not by any test: the AI Coach screen cannot be pumped.
- **Fix pattern:** the widget that appears reports its first frame and the height it took (`onShown(double)`, once per appearance via a State's `initState` post-frame callback); the host calls a pure helper that scrolls back to the bottom only if the list was at (or within a slack of) its bottom, and leaves a list scrolled up alone. OFF paths never fire it.
- **Test shape:** a chat-like `Column[Expanded(ListView(controller)), slot, field]` with the slot toggled by `isSending`; a CONTROL row without the follow that shows the list short by exactly the slot's height (so the row can see the difference); a scrolled-up row that must not move; a count of `onShown` calls per appearance (not per rebuild, not while hidden).
- **Prior incidents:** `2.28` (a sheet rendering a captured snapshot) is the nearest widget-lifecycle class; no earlier instance of this one.
- **Regression test:** `test/ai_coach/measurement_chip_slot_test.dart` (group "the chat above the chip"); B-pass finding `BPC-A1` in `docs/reviews/coach-measurement-surfaces-bpass.md`.

### 2.105 A layout claim about a real font that was only run in the test font (Ahem is the widest face, not the tallest) (NEW 2026-10-13)

- **Telltale:** a plan or a test comment says "the header is one run in the real font" or "a narrower font can only make it shorter", and every test of it renders Ahem (1 em advance, 1 em line height). The face on the widget is not the app's body face (`AppTypography.mono` and `label` are JetBrains Mono, not DM Sans).
- **Root-cause shape:** Ahem is conservative for WIDTH and optimistic for HEIGHT. The real face is 0.6 em wide and 1.32 em tall (measured from the TTF: advance 600/1000, hhea ascent 1020, descent -300), so a header that fits in Ahem at 2.0x can be 6 dp taller on a device, and a header the plan called one run was 297 dp against 282 dp on a 360 dp phone.
- **Fix pattern:** read the face from the style, measure the font file's tables with `struct`, write the numbers in the doc comment; test a width claim with `TextScaler.linear(0.6)` over Ahem (an exact 0.6 em advance, letter spacing unscaled) with a control row at 1.0 that wraps; test a height floor by measuring the REAL widget and adding `0.32 x fontSize x min(scale, clamp)`.
- **Test shape:** one row at the real advance (one run, flush right, a gap of 8 dp or more) and its wrapping control; the floor row sums the real card, the frame's margin constants and the missing line height against the derived constant.
- **Prior incidents:** none recorded (the Wardroom soul pins the faces, not their metrics).
- **Regression test:** `test/features/profile/measurements_card_test.dart` (the header rows), `test/features/profile/measurements_card_frame_test.dart` (the floor row); B-pass findings `BPC-A2`, `BPC-B3`.

### 2.106 `Semantics(excludeSemantics: true)` over an `InkWell` makes the declared `onTap` the ONLY way a screen reader reaches the control, and a label-and-role test cannot see it missing (NEW 2026-10-13)

- **Telltale:** a single-node control is built as `Semantics(button: true, excludeSemantics: true, label: ..., onTap: ..., child: InkWell(onTap: ...))` to stop the visible text being announced twice. A test asserts the label and `flagsCollection.isButton` and passes; deleting `onTap:` from the `Semantics` (not the `InkWell`) leaves every test green and gives TalkBack a button that does nothing.
- **Root-cause shape:** `excludeSemantics` blocks the `InkWell`'s own tap semantics, so the outer node's `onTap` is the only `SemanticsAction.tap` handler.
- **Fix pattern:** none in production; the test must perform the action: `tester.semantics.tap(find.semantics.byLabel('...'))` throws if the node has no tap action, then assert the effect (the sheet opens; the dismiss was logged).
- **Test shape:** one row per control (card button, chip, X). The mutant deletes the `onTap:` line of the `Semantics`.
- **Prior incidents:** the Landing B sheet's unit options (BPB-A5) had the same shape and were fixed by adding `selected` and `button` flags; the action itself was not tapped.
- **Regression test:** `test/features/profile/measurements_card_test.dart`, `test/ai_coach/measurement_chip_slot_test.dart` (semantics rows); B-pass finding `BPC-B1` (mutants MUT-20, 21, 22).

### 2.107 A test observes the REPORTED value or the SOURCE TEXT while the bug lives in the STATE the user sees or in the WIRING (NEW 2026-10-16)

- **Telltale:** a clamp / ceiling / version-label change ships with green tests, and a reviewer deletes one line (the two `jumpToItem` calls that put a wheel back; `AppConstants.termsVersion` swapped into the fallback's cloud update and Hive put; `.add(Duration(days: 4000))` on a picker's `lastDate`; the `initialDate` clamp that stops a debug assertion) and nothing reddens.
- **Root-cause shape:** the test asserts what the callback reported, or that the source contains a helper's name, so it protects the pure function next to the change, not the wiring or the visible state.
- **Fix pattern:** read the state from the object the user sees (`FixedExtentScrollController.selectedItem`, `DatePickerDialog.initialDate`), pin the exact expression passed (not the helper's name), and pin both call-site lines of a stamp (comment-stripped; strip whole-line comments only when the source holds a URL).
- **Test shape:** one mutant per deleted line before the test is believed; list the reviewer's mutants and run them all.
- **Prior incidents:** 2.126 (a positive grep cannot see a defect in an argument), 2.54 and 2.132.
- **Regression test:** `test/widgets/scroll_date_picker_clamp_test.dart`, `test/contracts/age_floor_pickers_test.dart`, `test/auth/terms_version_for_account_test.dart`, `test/auth/sign_up_consent_notice_test.dart`, `test/onboarding/identity_dob_floor_test.dart` (B-pass `docs/reviews/age-floor-signup-consent-bpass.md`, mutants R1-R8).


### 2.108 A pin written to protect ONE reader of a contract freezes a SECOND, private parser of the same writer in place (NEW 2026-10-17)

- **Telltale:** a screen shows a generic failure ("Could not apply code") for a case the server answers with a specific reason, while a sibling screen of the same flow shows the reason. The fix history names the SAME symptom earlier (d2b9e6, "the client masked the 4xx as a generic Network error"), and a contract test still passes that asserts the broken screen reads the old shape (`invite_friends_sheet` keys off `body['success']`).
- **Root-cause shape:** the earlier fix repaired the repository and one caller, then pinned the other caller's private parsing as part of the contract, so the duplicate looked intended and could not be removed without reddening a test.
- **Fix pattern:** one parser per writer contract. Route every caller through the repository, then REPOINT the pin to assert the opposite (the screen no longer names the function or parses the body); grep every caller of the writer (`git grep "redeem-referral" lib/`) when a fix lands, not only the ones the symptom was seen on.
- **Test shape:** behavioural, one per outcome the repository returns (a 4xx with a reason, a replay, a fresh success) pumped through each screen; plus a presence pin that the screen does not call the function.
- **Prior incidents:** d2b9e6 (the first fix), 2.1 (writer/reader field drift), 2.107.
- **Regression test:** `test/contracts/referral_unit_c_surfaces_test.dart` (group InviteFriendsSheet), `test/contracts/referral_repository_only_test.dart`, `test/contracts/referral_redeem_success_contract_test.dart` (diagnose `a7d3c1`).


### 2.109 A completion writer that never asks whether there is anything to complete, and a guard added to one caller of it but not the others (NEW 2026-10-20)

- **Telltale:** "Workout Complete!" with `0 SETS LOGGED`; a streak, badge or plan-completion credit for a session where nothing was saved. The save loop skips every empty unit (`continue`) and the completion call after the loop runs unconditionally.
- **Root-cause shape:** "nothing saved" and "something saved" are indistinguishable to the code after the loop. The same shape sat in a second writer (`submitWorkoutDraft`: `if (sets.isEmpty) continue;` then `markCompleted`), which the first plan called safe without reading it.
- **Fix pattern:** extract the save loop's skip conditions into ONE predicate (`wouldSaveSet` / `saveableSetIndexes` / `hasSaveableSet`; `draftExerciseSets` / `draftHasLoggableSet`), make the save iterate it, refuse on its first line when it is empty, and drive the UI's disabled state from the same predicate. Before calling any other caller "untouched", read every caller of the completion writer.
- **Test shape:** the REAL writer, awaited, through `setUpHiveForTests`: zero / warm-up-only / no-values sessions write no `wlog_`/`exlog_` key and leave the counters, plus a one-saveable control that completes. A timer that reads `DateTime.now()` never ticks in fakeAsync: assert `fa.periodicTimerCount` to pin that the guard runs before the timer cancel.
- **Prior incidents:** none recorded (OI-361, plan review R7-02 for the second caller).
- **Regression test:** `test/contracts/log_exercise_flip_behavioral_test.dart` (U-E1), `test/contracts/zero_set_completion_behavioral_test.dart` (U-E4/U-E5), `test/features/train/log_exercise/log_exercise_finish_dialog_test.dart` (diagnose `e3a6c1`).

### 2.110 `TextField.selectAllOnFocus` does not select on a user TAP; plan Flutter focus behaviour only after a spike (NEW 2026-10-20)

- **Telltale:** a plan says "a tap on the prefilled value selects it, so typing replaces it", and on the device the caret lands mid-number and typing appends.
- **Root-cause shape:** the tap's focus change is flagged internal, and the tap's own selection runs after focus, so `selectAllOnFocus` never wins on a tap (Flutter 3.41.4 source, flip plan R3A-01).
- **Fix pattern:** `TextField.onTap` sets `TextSelection(baseOffset: 0, extentOffset: text.length)`; it runs after the tap's selection. Consecutive taps inside the double-tap window do not call `onTap`.
- **Test shape:** a real `tester.tap` on the field, then read `controller.selection`; a second tap after `pump(600 ms)`.
- **Prior incidents:** none.
- **Regression test:** `test/features/train/log_exercise/log_exercise_card_flip_test.dart` (P3).

### 2.111 A test compares `FileSystemEntity.path` to a `/`-literal: red only on Windows, invisible to Linux CI (NEW 2026-10-21, 3rd instance)

- **Telltale:** a local Windows full suite fails a test whose Expected/Actual differ only by `\` vs `/`, or a "skip the registry file" equality (`f.path == 'lib/...'`) never matches, so the file reports itself as an offender. CI on `main` is green for the same test.
- **Root-cause shape:** `Directory.listSync` returns backslash paths on Windows. The test turns `.path` into a string and compares it, or uses it as a key, against a literal written with `/`. Building a path (`'${dir.path}/x'`) is fine; COMPARING one is the bug.
- **Fix pattern:** normalise at the point the string is made: `.path.replaceAll(r'\', '/')` (the repo's existing inline idiom, e.g. `test/contracts/age_floor_pickers_test.dart:86`), or match on `f.uri.pathSegments`. Never loosen the expected literal.
- **Test shape:** none can catch it on Linux CI. Proof is a Windows run with the normalisation reverted (confirm the revert by `git diff`, not by a grep).
- **Prior incidents:** `2026-09-27-alert-threshold-test-windows-path-separator-d4a7c1.md`, `2026-09-30-migration-ledger-057-forward-slash-windows-path-d4e7c2.md` (id d4e7c2 is shared with an unrelated doc, so cite the filename), `9b1621` (2026-10-21, three contract tests). Fourth: `a7f3c9` (2026-12-07, six tests; a Windows MERGE commit was refused by the regression catalog).
- **Regression test:** `test/contracts/lapse_gap_policy_writer_to_reader_test.dart`, `body_measurement_sites_derivation_test.dart`, `clean_orphan_media_pro_recheck_test.dart`.

### 2.112 A floating version in a dependency we do not own (a plugin's `x.y.+`, a POM's LATEST) fails builds and silently changes the shipped bytes (NEW 2026-10-21)

- **Telltale:** CI Build Check fails with "Could not find any matches for <group>:<name>:x.y.+ as no versions ... are available" on a commit that touched no build file, and a re-run passes. Or the dependency report shows `latest.integration ->` or `x.y.+ ->` for a payment, auth or analytics SDK.
- **Root-cause shape:** a Flutter plugin's own `android/build.gradle` (pub cache) or a transitive POM declares a dynamic selector. Every resolution fetches that module's `maven-metadata.xml`; an empty listing fails the build, and a new upstream release changes what the next AAB ships, with no diff in this repo.
- **Fix pattern:** pin each floating coordinate in `android/build.gradle.kts` with `subprojects { configurations.configureEach { resolutionStrategy.eachDependency { ... useVersion(...) } } }` to the version the last built AAB used (dates of `~/.gradle/caches/modules-2/files-2.1/<group>/<name>/<ver>/` against `backups/built_versioncodes.json`). Walk the WHOLE subtree: fetch every POM and look for `+`, `LATEST`, `RELEASE` and ranges. Pinning only the first selector you see leaves the next one. Do NOT pin a range that carries a preferred version (`{require [a, b]; prefer x}`): its result is already deterministic, and a pin would override a higher version a later dependency legitimately needs.
- **Test shape:** presence test on the pin map (exact x.y.z per coordinate) plus a lock-version check on the plugin, so a plugin bump fails with a re-audit recipe. The behavioural proof is Gradle, outside `flutter test`: count `<group>/*/maven-metadata.xml` references in `dependencies --refresh-dependencies --debug` before and after (must be 0 after).
- **Prior incidents:** none recorded (`a6c3e9`).
- **Regression test:** `test/contracts/android_dynamic_dependency_pin_test.dart`.

### 2.113 A harness hook that cannot START reads as a hook that ALLOWED the call (relative script path vs the session's moving cwd) (NEW 2026-10-21)

- **Telltale:** a guard that should have blocked something did not, and nothing printed; or a gitignored build cache (`<subdir>/.dart_tool/`) appears in a subdirectory nobody ran dart in, and worktree retirement refuses it.
- **Root-cause shape:** Claude Code runs every `.claude/settings.json` hook via `sh -c` in the session's CURRENT directory, which follows the Bash tool's persistent `cd`. A relative `dart run scripts/<x>.dart` cannot find its script from a subdirectory and exits 255; the harness blocks only on exit 2, so every other code is "non-blocking" and the call goes ahead. The guard's failure to start is indistinguishable from its approval. Same defect inside a hook that trusts the payload `cwd` for a path (`git_safety_hook.dart`'s precheck).
- **Fix pattern:** resolve the checkout root before running anything (`git rev-parse --show-toplevel` when it holds the script, else `CLAUDE_PROJECT_DIR`, else `.`); `cd "$r" || exit 1` (never `&&`: dash's failed `cd` exits 2 = block everything); keep the guard LAST so its exit code is the hook's; quote every interpolation (paths with spaces). Ask of every hook: what does it do when it cannot start, and does that exit code mean "allow"?
- **Test shape:** run the REAL command strings as the harness does, from a subdirectory, under dash AND bash, with a stub `dart` on PATH recording cwd, argument and stdin; fixtures for a linked worktree, a nested repo without the script, a decoy `CLAUDE_PROJECT_DIR` and a non-repo directory, all under paths with spaces; one case runs the real guard and sees it block. Mutate the command string (relative form, `|| true`, `&&`, `</dev/null`, unquoted `$r`, common-dir root).
- **Prior incidents:** the retirement half is the 5th "tool writes into a worktree, retirement refuses" instance, after f2a9c7, b4d7e9, a9c4f2 and the `.gate_failures.log` entry (no id of its own); d7b3e9 is the origin of the exact-match rule all of them were fixed under. The hook half is new.
- **Regression test:** `test/scripts/claude_hooks_cwd_independent_test.dart`, `test/contracts/git_safety_hook_integration_test.dart` (precheck from a subdirectory), `test/scripts/retire_worktree_lib_test.dart`. Diagnose `8f3e35`.

### 2.114 A per-type normaliser's else-branch silently claims every type added after it (NEW 2026-10-22)

- **Telltale:** a value the user typed reads 0 or vanishes for ONE logging type while the others are fine, and the writer has a two-branch type switch (`if (type == 'timed') ... else ...`) whose else clears that field.
- **Root-cause shape:** a normaliser written for one bug (a4c7d1: swap left logged sets in the old format) clears a field for "everything else"; a type that legitimately carries the field (cardio minutes, distance km) falls into the else and loses it on every save. The fix it was written for keeps working, so nothing looks broken in review.
- **Fix pattern:** one table that names every type and what each keeps (`fieldsClearedFor` in `workout_write_service.dart`), read by every writer and the heal: never a second copy. The default case is the weight types, named.
- **Test shape:** a writer → reader round-trip per type that asserts the field each type KEEPS, not only what it clears; mutate the table entry and watch the round-trip redden.
- **Prior incidents:** a4c7d1 (the else-branch), `e7240a` (OI-389, the month of zeroed cardio).
- **Regression test:** `test/contracts/cardio_duration_distance_writer_to_reader_test.dart` (T1, T3, T23).

### 2.115 A lazy `.cast<Map<String, dynamic>>()` over a list read from Hive throws on first touch, and a catch makes the code dead (NEW 2026-10-22)

- **Telltale:** a migrator or heal "never seems to do anything" on real devices, but its unit test (built with `Map<String, dynamic>` literals) passes.
- **Root-cause shape:** Hive returns `Map<dynamic, dynamic>` for nested maps; `List.cast<T>()` is lazy and throws a `TypeError` when the first element is read; a surrounding `try/catch` (non-fatal by design) swallows it, so the loop ends on the first disk row with any element.
- **Fix pattern:** convert with `Map<String, dynamic>.from(e)` when the code must run. When its current footprint must be kept (a live heal needs a kill switch first), keep the cast and pin the footprint.
- **Test shape:** a fixture written as `<dynamic, dynamic>{...}` with nested `<dynamic, dynamic>` sets, the way Hive hands it back, never only typed literals.
- **Prior incidents:** `e7240a` (`_healMismatchedExerciseLogs` dead on disk rows since written; live heal OI-394).
- **Regression test:** `test/contracts/cardio_duration_distance_writer_to_reader_test.dart` (T10b).

### 2.116 An absent denominator reported as 0%: a bucket with nothing due reads as "never done" (NEW 2026-10-23)

- **Telltale:** the coach or a card states a 0% / 100%-skipped figure about something the user never had scheduled (a rest weekday, an empty window); the writer has `total > 0 ? done / total : 0` or `rate_percent: planned > 0 ? … : 0`.
- **Root-cause shape:** the writer emits a value for every bucket, including empty ones, and fills the empty ones with 0; a reader that ranks or thresholds rates (`rate < 0.5`, "lowest wins") then picks the empty bucket first. Repeated live as a coach "fabrication" (Bug C, APK Test #3; OBS-3, APK Test #4) that was fixed prompt-side twice while the writer kept emitting it through `coach_notices`.
- **Fix pattern:** omit the key (or return null) when the denominator is 0, and count only what was due (`classifyScheduleDay`); a reader that names a bucket needs a minimum sample and a "singled out" rule, not just the lowest rate.
- **Test shape:** a fixture where the bucket is genuinely empty (Sunday always rest) asserting the key is ABSENT, plus a positive case that still fires; mutate the omission back to `: 0` and watch it redden.
- **Prior incidents:** Bug C (APK Test #3), OBS-3 (APK Test #4), `132315` (OI-390).
- **Regression test:** `test/contracts/day_of_week_completion_writer_to_reader_test.dart` (T1, T2, T14b).


### 2.117 An injury filter that drops a row only when it CONTAINS the user's token under-protects every row nobody tagged (NEW 2026-10-23, 5th batch)

- **Telltale:** an injured user's plan, warm-up or swap list holds an exercise that loads the injured joint, and the library row's `injury_contraindications` is `[]` or lacks that token. Every consumer reports "filtered correctly".
- **Root-cause shape:** `queryV4` (`exercise_repository.dart:416`), the V3 filter and `_isContraindicated` exclude a row iff its tags CONTAIN the user's token, so an empty or short list means "safe". Safety is therefore a property of the DATA, and each batch tagged only the rows it was looking at: a1f6c3, e1a7c4, f4c1e8, c2d5e8, then d30de7 (104 rows, 148 tags). The 13-B "kept safe for variety" carve-out left 28 rows untagged on purpose; the founder rejected the principle ("we cannot give a bicycle crunch or a V-up or a Russian twist to an injured user"). A second table, `WarmupCooldownSelector._moveInjuries`, is a hand-kept copy of the library tags and drifts the moment a tag changes.
- **Fix pattern:** tag per injury by movement pattern, additions only; bump `SeedService._exerciseLibraryVersion` or the tags never reach an existing install; mirror every changed tag into `_moveInjuries`; re-verify every curated substitute against the new tags (a substitute tagged for its own injury is dead). Measure on the REAL generator, not the mirror.
- **Test shape:** a data contract (table of ids to tokens, read from the committed library), a reach search for generator personas plus `queryV4` with positive controls for moves no persona reaches, a v13-box-to-v14 seed test, an all-keys library-versus-warm-up mirror test, and a sweep over injury x tier x goal x level x days x phase (singles, pairs, repeat-phase pins) gating unsafe picks, unresolved names and empty days.
- **Prior incidents:** a1f6c3, e1a7c4, f4c1e8, c2d5e8 (each tagged the rows in front of it). A thin or one-exercise day is the COST of a correct tag, not a bug in the tag: closed by `2d04d7` (class 2.120, the thin-day top-up). Sixth instance, 2026-10-26: Batch C1 (`c1d7a4`) added 629 NEW rows, so the rule moved to ingestion: a committed founder-approved tag table, a library-side test that recomputes the floor, family and twin tokens independently of the table, and the same check on what the REAL generator picks (golden R6 (ii)); the injury sweep is five files by tier since then.
- **Regression test:** `test/contracts/injury_recheck_v14_contract_test.dart`, `test/contracts/library_seed_v14_upgrade_behavioral_test.dart`, `test/plan_generator/injury_floor_sweep_test.dart`, `test/contracts/warmup_library_injury_mirror_test.dart`. Batch C1 adds `test/contracts/library_batch_c_injury_coverage_test.dart` (library group) and `test/plan_generator/generator_golden_test.dart`. Diagnoses `d30de7`, `c1d7a4`.

### 2.118 A shared-state installer that overwrites in place, runs from any tree, and adds an ignored path with a plain `git add` (NEW 2026-10-24)

- **Telltale:** after one session ran `scripts/setup-hooks.sh`, a running commit saw its hook script change under it, or every worktree's hooks went back to an older version; or a commit dies inside the pre-commit hook on `git add <path>` of a path that is ignored and untracked (`git add` exits 1 and `set -e` kills the hook).
- **Root-cause shape:** the hooks directory is ONE copy shared by every worktree. The installer wrote it in place with `cp` (a shell reads a script in blocks, so a running hook is rewritten under it), took no position on which tree it ran from (18 of 21 worktrees were on a stale main when measured), and stopped at the first failing hook. The pre-commit index regen used a plain `git add`, which fails for an ignored untracked path.
- **Fix pattern:** write shared state through a temp file in the same directory, compare it with the source, make it read-only, rename it over the old one (a running reader keeps its inode), compare again. Record a failing step and carry on, then exit non-zero with the list. Refuse to run from a tree that is behind `origin/main`, with an explicit override flag and never silently. Stage a regenerated file only when it is tracked (`git ls-files --error-unmatch -- <path>` as the guard, then `git add -u -- <path>`): a plain `git add` of an ignored untracked path exits 1, and `git add -u -- <path>` exits 128 for an ignored untracked file on the CI runner's git 2.55.0 (this VPS's 2.43.0 let it pass, which is how CI found it; other versions are unmeasured). Read-only installed copies turn an OLD installer's plain `cp` into "Permission denied" instead of a silent downgrade.
- **Test shape:** an end-to-end test in a scratch repo with the real hook sources: a stale tree, a diverged tree, unmerged hook sources, a step that fails midway, a signal midway (dash skips the EXIT trap on signal death) and a leftover temp file. Give every guard its mirror fixture: with HEAD on `main` in every fixture, replacing `HEAD` with `main` in the stale check survived. Mutate every guard before believing the test. When the guarded behaviour depends on the TOOL VERSION, run the hook with a PATH stub of the tool that reproduces the newer version's answer (here a `git` that exits 128 for `add -u` of an untracked path), make the stub refuse every spelling it does not model and LOG its calls, assert from the log that the hook went through it, and prove the stub with its own case: the VPS's git is older than the CI runner's, so otherwise a guard can be deleted with every local case green. Cover the guard's neighbours too: the commit that untracks the file (HEAD still has it), an untracked file that is not ignored, a failing action inside the guard staying fatal (`|| true` survives otherwise), and an unchanged tracked file.
- **Prior incidents:** `c5e1a8` (merge-conflict-treadmill landing A0; its first pushed version failed two cases in CI on git 2.55.0).
- **Regression test:** `test/scripts/setup_hooks_atomic_install_e2e_test.dart`, `test/scripts/pre_commit_index_add_e2e_test.dart`. Diagnose `c5e1a8`.

### 2.119 A server-only TABLE stays readable by the anon key: the platform's default grants plus one permissive policy (NEW 2026-10-24)

- **Telltale:** a table no client code names (`grep -rn <table> lib/ web/` empty) still answers a count-only PostgREST request made with only the public anon key (`content-range: */N`). Typical trace: a policy commented "needed for client validation" from before the check moved into an Edge Function.
- **Root-cause shape:** Supabase's default privileges give `anon` and `authenticated` every table privilege at CREATE time (grantor `postgres`); RLS is the only door, and one `FOR SELECT ... TO public` policy opens it. Moving the readers to a service-role Edge Function removes the NEED, not the access.
- **Fix pattern:** `DROP POLICY` + `REVOKE ALL ON TABLE ... FROM PUBLIC, anon, authenticated` (name PUBLIC too, the 2.36 / c9b3e2 lesson), RLS left ENABLED with no policy, service_role untouched. Read the ACL with `aclexplode(relacl)` AND `aclexplode(attacl)` first: a grant by another grantor survives a REVOKE run as `postgres`.
- **Test shape:** a live verify that SWITCHES ROLE (`SET LOCAL ROLE anon`) and requires the TABLE's 42501 message (a refused role switch is also 42501), checks `has_table_privilege` for every privilege (membership routes), scans definer functions and views that could read past the grants, and proves service_role still reads every row under RLS; run it BEFORE the apply (it must fail where predicted) and after.
- **Prior incidents:** c9b3e2 (definer functions anon-executable), 7ad054 (the sibling `promo_code_uses` policy cleanup that left this table open), a6c2e9 (OI-406, `promo_codes`).
- **Regression test:** `test/sql/promo_codes_no_client_access_live_verify.sql`, `test/contracts/promo_codes_server_only_writer_to_reader_test.dart`.

### 2.120 A filter that drops a slot leaves a short day: safe omission with no refill (NEW 2026-10-24)

- **Telltale:** an injured user's generated day holds one or two exercises, or none, while the same plan for an uninjured user is full. The injury sweep (`test/plan_generator/injury_floor_sweep_test.dart`) counts them; the scorecard cannot, because its mirrors never call the selector.
- **Root-cause shape:** `_cascadeFill` drops a slot when no safe candidate exists (the safe-omission rule, correct on its own) and nothing refills the day. A repeat phase drops now-contraindicated pins and refills a variant only when it is EMPTY, so a variant with one or two survivors stays thin. Safety tightened in `d30de7` (104 rows, 148 tags) exposed it: the omission was always possible, it became common. The cost of a correct safety filter is a short day, and a filter change needs a floor on what is left.
- **Fix pattern:** a post-pass on the finished day list at EVERY exit that returns one (three here: the cascade end, the B1 core-list return, the pinned-days end), injured users only, adding moves through the SAME filters the cascade used (injury, capability, exclusions, experience), own pattern before neighbours before core, then stop. Return the input list instance when nothing applies so an unaffected user stays byte-identical. Keep the stop rule explicit: a day the stages cannot lift stays short and gets its own OI (`OI-408`).
- **Test shape:** real `generateV4` personas whose thin day is asserted FIRST with the kill-switch set (a persona that stops being thin must fail loudly), the tag oracle read from the library file, an equipment oracle on the built exercise, direct calls on a seeded library for every rule that must not depend on how deep the real library is (own pattern before neighbour, neighbour before core, soft avoid sets, aliasing, identity), and the five-block sweep gating empty, one-exercise and thin days.
- **Prior incidents:** `d30de7` (named the cost), `a1f6c3` (the filter whose omission this answers).
- **Regression test:** `test/contracts/thin_day_topup_behavioral_test.dart`, `test/plan_engine_v4/thin_day_topup_test.dart`, `test/plan_generator/injury_floor_sweep_test.dart`. Diagnose `2d04d7`.

### 2.121 A service-role path performs its side effect BEFORE the authorization check that should gate it (NEW 2026-10-24)

- **Telltale:** a function that holds privileged credentials (service role, a payment provider's secret key) answers a refusal (403 / 400 "not yours") correctly, yet something already happened for the caller before that answer: a capture, a status echo, an external write. The refusal's TEXT is right; its POSITION is wrong.
- **Root-cause shape:** the guard was added or hardened in place (c8f229 made it fail closed) without asking what runs above it; the handler reads top-down as "fetch, act, then check". A per-response test sees the right 403 and passes.
- **Fix pattern:** move the guard to the first line after the read that supplies its input, before every side effect and every answer that reveals the object; leave the guard's body untouched. Pin the ORDER (guard index < every side-effect index, comments stripped) and test the side effect's ABSENCE (no capture request recorded), not only the status.
- **Test shape:** a fake that records every outbound request; for the foreign object assert the refusal AND zero side-effect requests; a mutant that moves the guard below each side effect in turn must redden.
- **Prior incidents:** c8f229 (OI-29: the same guard, fail-open on absent notes), b5e8d2 (OI-350/359: capture and status echo before it), c7e3b1 (the hermes pass of the same batch: razorpay-webhook, the twin writer, captured a payment.authorized payment before refusing a missing or malformed notes.user_id; when a guard moves in one writer, check its twin).
- **Regression test:** `supabase/functions/verify-payment/index_test.ts` ("U1:"), `test/contracts/verify_payment_owner_before_capture_writer_to_reader_test.dart`; `supabase/functions/razorpay-webhook/index_test.ts` ("H12:"), `test/contracts/webhook_already_captured_recovery_writer_to_reader_test.dart` (the ordering pin).

### 2.122 A user-visible quantity has more producers than the model that was changed (NEW 2026-10-25)

- **Telltale:** after a quantity's model changes (a day's minutes under the session set budget), two screens agree and a third surface still prices it the old way: the coach's "shorten to 45 minutes" estimated `sets x (60 + rest)` while Train and Home showed the budget model, so the same stored day read 21 minutes on one and 26 on the other. A display function that only hand-built test days ever called belongs here too.
- **Root-cause shape:** the producers were found by looking at the function that was edited, not at every place that computes the VALUE. Grep the unit and the arithmetic (`* 2.5`, `/ 60`, `rest_seconds`, `minutes`) across `lib/`, not the function name.
- **Fix pattern:** one shared pure function for every producer (here `budgetedDaySeconds`); the old formula now survives only as the shared unreadable-day fallback (`fallbackDayMinutes` / `fallbackExerciseListSeconds`; the flag was deleted 2026-11-02). Price every generated and stored day through it in the gate and compare with an independent oracle to 1e-6 s.
- **Test shape:** the same stored day through each surface (Train day card, Train week list, Home card, the coach) asserts one number; a mutant that adds 1 s to one item type must redden the gate.
- **Prior incidents:** B2 batch R3 P2-2 (coach `shortenDay`), R3 P2-1 (cardio and timed rows priced as one 40 s set by every producer at once), R3 P2-4 (the display function was never run over a real plan).
- **Regression test:** `test/contracts/session_estimate_display_test.dart` ("the same 26 min Train and Home show for that day"; the OFF tests were deleted with the flag), `test/plan_generator/session_set_budget_gate_test.dart` (display equals the oracle on every day).

### 2.123 A boot migrator rewrites rows that are already correct and stamps them "now", so the push fingerprint the restore just recorded goes stale (NEW 2026-10-25)

- **Telltale:** a fresh device restores its history and then re-uploads rows the server already holds. Mechanism, measured on the stub chain (restore two exercises, run the real migrator, push): 0 upserts expected, 2 on `origin/main`. The restore had recorded a push fingerprint per row; the one-time `ExlogKeyMigrator` then put every canonical row back with `updated_at_ms = now`, the push sends `completed_at = max(resolved, updated_at_ms)`, and `completed_at` is part of the fingerprint, so every recorded fingerprint no longer matched. The incident volume (633 upserts for 207 bundles) is what this plus the concurrent sweep and the retry explain together, not the migrator alone.
- **Root-cause shape:** an unconditional "migrate everything" loop whose output differs from its input only by a write stamp that a downstream fingerprint reads. Any writer that touches rows en masse and bumps a stamp owes the question "does this row actually change?" before it writes.
- **Fix pattern:** build the would-be row WITHOUT the new stamp, compare it with the stored row by `SyncFingerprint.canonicalJson` (a comparison that can throw falls back to the old rewrite and reports once), and skip the `put` when equal. Keep every side effect the rewrite had (here `PendingExlogDeletes.cancelFor`) on the skip path. Kill switch `disable_exlog_migrator_skip_unchanged`.
- **Test shape:** seed the cloud, run the real restore, run the migrator, run the real push, assert ZERO upserts; then the negative shapes the skip must NOT swallow (a row with no `sets`, a row whose aggregates differ, a rogue key, an `Infinity` weight). A fixture that differs from the candidate for TWO reasons hides a comparison that ignores one of them (mutant M4 survived until test 5c isolated `sets`).
- **Prior incidents:** `f3d2a7`, `a8c4e5` (overlapping passes lose each other's confirmations), `f1c6b4` (per-launch restore writers rewrite unchanged rows). Related to 2.100 only through the residual shape: a summary-only restored row is still rewritten and its push sends `set_number = 1` whatever the cloud holds (an OI, not fixed here).
- **Regression test:** `test/contracts/exlog_migrator_keeps_restored_fingerprints_test.dart`.

### 2.124 Progress is persisted only at the END of a long pass, and a fresh device starts two pushers at once (NEW 2026-10-25)

- **Telltale:** "Sync paused" on a first launch in a private window; the request log shows the same rows uploaded on several launches or by two passes at once. The skip index recorded confirmations in memory and wrote them to Hive once, in `commit`, at the end of the pass; a retry, a page reload, a killed tab or an owner abort therefore redid the whole pass, and a fresh device ran the daily sweep (`last_full_sync` null) at the same time as the migrator-triggered workout push.
- **Root-cause shape:** durability tied to the success of the whole unit of work (commit at end) instead of to each confirmed step; plus a "never ran" sentinel (`last_full_sync == null`) that means "due now" on exactly the launch where a restore has just made everything look dirty.
- **Fix pattern:** flush every `kSkipIndexFlushEvery` (25) durable events (a confirmed push, or the drop of a fingerprint that WAS stored, so a pass killed after a failed push of an edited row has already removed the old fingerprint) into a FRESH re-read of the box (never the construction-time snapshot, so an overlapping pass keeps its confirmations), never prune in the flush, keep the pending sets on failure and report once; and postpone (not drop) the first sweep behind a durable per-user marker with a 1 h window, stamping `last_full_sync` with the MARKER time. Kill switches `disable_skip_index_incremental_flush`, `disable_first_sweep_postpone`.
- **Test shape:** a killed pass (30 confirmed, no `commit`) leaves a new instance skipping exactly the first 25; an aborted real `_syncExerciseLogs` pass keeps at least 25; overlapping instances keep the union; a failing `put` neither throws nor loses pending rows; the marker is written once under two concurrent callers, never for another account's session, and consumed on every decision.
- **Prior incidents:** `e5b2a9` (outage resilience: the sweep is owed, never silently dropped), `f3d2a7`/`a8c4e5` (commit merges the pass's own deltas into a re-read).
- **Regression tests:** `test/sync/sync_skip_index_incremental_flush_test.dart`, `test/sync/first_sweep_decision_test.dart`.

### 2.134 A commit-time gate grades the staged diff, and at a merge commit that diff is the OTHER side's whole content (NEW 2026-10-25)

- **Telltale:** concluding `git merge origin/main` with `git commit` fails a gate that asks for a review (a record, a tier) of code that already landed on main: `blast-radius=catastrophic requires a STAGED review file`, `git diff --cached --name-only` holds dozens of paths and all of them are main's, and no honest file can satisfy it. Five trips by 2026-10-25 (OI-413); the workaround was a hand rebuild (save the tree, `git merge --abort`, `git merge -X theirs`, restore). A merge that git concludes by itself runs only pre-merge-commit, so the gate stays silent there; the trip needs a merge concluded with `git commit` (a conflict resolved by hand, or `--no-commit`).
- **Root-cause shape:** the gate's input is "what the index differs from HEAD by", right for a commit that adds work and wrong when the index differs from HEAD by what another reviewed branch holds. The tempting fix, stand down while `MERGE_HEAD` exists, is a free pass (the human's own edits in the same commit, an old or reverted `MERGE_HEAD`, any other branch's `MERGE_HEAD` go ungraded), and a rule keyed on names or on how git got there is bypassed by a rename. A broader stand-down (MERGE_HEAD, CHERRY_PICK_HEAD, REVERT_HEAD) was rejected earlier because single-parent commits skip the CI keystone.
- **Fix pattern:** grade by ENTRY. While a merge of an ancestor of `refs/remotes/origin/main` is pending, a staged path is graded only if its index entry (mode + object id, or absent) differs from BOTH HEAD's and the tip's. Every failed precondition falls back to the full staged list and says why in a NOTE; names are compared as bytes; paths are read with `-z`, `--no-renames`, `--ignore-submodules=none` and a strict UTF-8 decode. The hash and the review file name still come from the FULL staged diff.
- **Test shape:** real git (`merge --no-commit --no-ff -s ort`, hand resolutions, `-X theirs`, renames, directory renames, a tip that moved on), a seeded fuzz with three oracles (it also runs `-X ours` and `-X theirs` merges) (soundness, "new bytes are never exempt", exact equality with an independent reimplementation), the REAL gate spawned in temp repos (exit codes and the exact NOTE), and a one-mutant-per-row table that includes the unconditional stand-down.
- **Prior incidents:** `reference_merge_commit_trips_catastrophic_review_gate_2026_10_12` (the OI-321 branch after #108, then #126, #129 and the A2 local-indexes branch; the rebuild of #159 turned out not to be needed), OI-413 (the fifth recorded trip), class 6 of `feedback_gates_unsatisfiable_at_merge`; the broader stand-down is rejected in `docs/plan-reviews/review-gate-tier-gap.md` and the MERGE_HEAD-only one in the plan review of `docs/plans/sync-merge-scope.md`.
- **Regression tests:** `test/contracts/merge_scope_gate_e2e_test.dart`, `test/scripts/merge_scope_git_test.dart`, `test/scripts/merge_scope_git_fuzz_test.dart`, `test/scripts/merge_scope_lib_test.dart`.

### 2.135 An idempotent REPLAY arm answers "success" from the stored row without re-checking that row's entitlement status (NEW 2026-10-26)

- **Telltale:** a function that must answer "this payment is verified" has an early read filtered on the entitling status (`status = 'active'`) and later replay arms (an idempotency pre-select, a unique-violation re-read, an RPC that returns "the stored row, whatever its status") that read the SAME row WITHOUT that filter and fall through to the same success answer. `verify-payment` (OI-410, diagnose 060837) answered `verified: true` for a `cancelled`/`expired` row through three such arms. Two of the three were reachable only because a transient read ERROR on the pre-select left the row "not found" and sent the request into the insert branch.
- **Root-cause shape:** the guard (`status = active`) lives on ONE door; its siblings were added later for a different reason (idempotency, a race) and copied "return the canonical row's date", not "return it only if it still entitles". The sibling census was incomplete the first time because the doors a read ERROR makes reachable do not show in a happy-path reading (guard-without-its-mirror: see the references in classes 2.49, 2.51 and 2.133; class 2.49 is also the failure-direction class: a replay arm that cannot read the row must fail SAFE, here a soft failure, not the seeded success).
- **Fix pattern:** ONE pure decision (`replayVerdict(row, readFailed)`: `ok` only for a row read as exactly `"active"`, `not_active`, `unconfirmed` for an absent row or a failed read) used by EVERY arm that did not itself insert the row, never a per-arm inline check; strict equality (null, "", "ACTIVE" and future values fail closed); a soft-failure answer the client already handles (HTTP 200 `verified: false`), no new 500 path.
- **Test shape:** a table over the decision; one test per door with the row hidden from the earlier reads (an intercept answering `[]` for the early read and an error for the pre-select) so each door is reached for real; a positive control per door with an ACTIVE row; the unreadable/absent cases per door; the frozen old handler as the "defect reproduced" control and a revert-to-old-code mutant as the real red-without-fix proof; a source pin that counts the call sites and the `verified: true` literals (a third literal is a new door).
- **Prior incidents:** F31/F33 (b3f0d9) and review d6b736 F1/F2 added the arms; c8f229, b5e8d2, d1a4f6, f5d8c3 are the same handler's earlier classes.
- **Regression tests:** `supabase/functions/verify-payment/index_test.ts` (T0-T4), `test/contracts/verify_payment_verified_means_active_row_writer_to_reader_test.dart`.

### 2.136 A detector is tightened and checked only against the live data, so the fixtures that encode its expected output go stale (NEW 2026-10-27)

- **Telltale:** a catalog check (here the unscoped-write predicate of the private-bucket role probe) gains a new branch, the author runs it as a read-only SELECT against the live project ("flags none of the 24 policies"), and the commit says so. The rehearsal that must show the check turning RED on each wrong setup still holds the OLD expected string for the one wrong setup the new branch now flags (`FOR ALL ... USING (bucket_id = 'exercise-media' ...)`), and the contract test pins that old string verbatim, so CI stays green while the live rehearsal would STOP at 4 of 5.
- **Root-cause shape:** the verification input set was the live data (all clean), not the six policies the rehearsal creates. The expected strings are a second copy of the predicate's output, written by hand, and the test only checked that the text contained the literal.
- **Fix pattern:** run a tightened predicate over EVERY fixture that encodes its output, not only the live rows; give the contract a small table-driven Dart twin of the predicate, fed the variant policies and compared with the expected strings parsed from the SQL file (`catalog_model`), pin the WHOLE predicate (an OR turned AND keeps every clause needle), and run the real SQL once over synthetic policy rows with a VALUES list (read-only) so the twin and the SQL agree.
- **Test shape:** the twin on the six variants; a case per OR branch and per negation spelling; spared controls; mutants on the real files (stale expected string, one branch flipped to AND, one alternative dropped), each proven red.
- **Prior incidents:** `feedback_green_check_input_set_width` (this is its 68th instance), `feedback_mistake_guard_without_its_mirror`.
- **Regression tests:** `test/contracts/exercise_media_bucket_private_test.dart` (`catalog_model`, `unscoped_predicate`), diagnose `docs/diagnoses/2026-10-27-library-batch-m1-b4e7a2.md`.

### 2.137 A credential-name scrub of a child environment splits a variable family the child needs whole (NEW 2026-10-27)

- **Telltale:** an environment scrub drops every name matching `KEY|TOKEN|SECRET|PASSWORD|PASSWD|CREDENTIAL` before spawning `git`. `GIT_CONFIG_KEY_<n>` matches `KEY`, while `GIT_CONFIG_COUNT` and `GIT_CONFIG_VALUE_<n>` do not, and git exits 128 ("missing config key GIT_CONFIG_KEY_0") on a COUNT whose KEY_n is gone. The resolvers then return an error (the upload tool stops) or silently fall back (the Dart `repoRootFrom` returns its input, bad news collapsed into no news).
- **Root-cause shape:** a deny-list by name pattern was written from the secrets the author had in mind, and the child's own variable families were never enumerated; the two twins (JS and Dart) were kept identical, so they failed together.
- **Fix pattern:** exempt the `GIT_CONFIG_` family as a whole in BOTH twins; never scrub part of a family that is read as a unit. An allow-list is the other safe shape.
- **Test shape:** a real linked-worktree lookup with the injected triple in the parent environment (RED when the scrub splits it), and a per-twin assertion that the triple survives while an unrelated `*_API_KEY` is still dropped.
- **Regression tests:** `test/scripts/token_path_resolver_test.dart` (the two "git config family" tests and the node linked-worktree test).

### 2.138 A file-system path tool developed on one OS: the error codes and return values of the same call differ on the other (NEW 2026-10-27)

- **Telltale:** a Node tool and its tests are written and run only on Windows; the first Linux CI run (the first run anywhere for the branch) fails tests that never failed locally. Three instances in one batch (Library M1, the report-path probe of `scripts/upload_exercise_media.js`): `fs.mkdirSync(p, {recursive: true})` returns the `\?\` spelling on Windows and a plain path on POSIX; `fs.existsSync` is false for a dangling link or junction while `lstat` succeeds; `lstat` of a path THROUGH a file answers `ENOENT` on Windows and `ENOTDIR` on POSIX (the code treated only `ENOENT` as "not there", so the "report path cannot be written" tests got "cannot be inspected (ENOTDIR)" on Linux).
- **Root-cause shape:** the code branched on an error code or a return value whose spelling is platform-specific, and no local test could produce the other platform's value.
- **Fix pattern:** one small predicate for "not there" (`isMissing`: `ENOENT` or `ENOTDIR`), `lstat` rather than `existsSync` when a link must count as existing, and never derive a path from a return value that is documented per platform. Read the failing CI log before theorising: the message names the code.
- **Test shape:** the tests that fail in CI ARE the regression tests (they cannot be reddened on the other OS locally); say so in the diagnose doc and treat the CI re-run as the verification; add a Windows-protective test for each Windows-only branch (the empty-parent and dangling-link tests) and say they cannot redden on Linux.
- **Prior incidents:** `feedback_local_ci_env_divergence` (local PASS + CI red), OI-415 and OI-446 (the opposite direction: green in CI, red on a Windows machine).
- **Regression tests:** `test/scripts/upload_exercise_media_test.dart` ("a report path that cannot be written is refused before anything is sent", "a delete mode with an unwritable report sends no DELETE").

### 2.139 A file is kept outside the directory a contract scans until the commit that moves it in, so every contract that reads the real tree meets it for the first time after the full suite has already passed (NEW 2026-10-27)

- **Telltale:** a plan keeps a file as a draft (Library M1: the bucket migration at `docs/plans/library-batch-m/exercise_media_bucket.sql.draft`, to satisfy Gate 14 and the live-apply order), the full local suite and the first CI run are green, and the commit that moves the file into its real directory (`supabase/migrations/165_exercise_media_bucket.sql`) turns CI red in a test file the batch never touched: `test/contracts/progress_photos_pro_insert_rule_test.dart`, whose tripwire flags ANY policy statement on `storage.objects` in a migration newer than its rule until a hash-pinned acknowledgement exists. Three tests failed at once (the real-tree state check and two tests that build on the real file set with an empty allow list).
- **Root-cause shape:** writer = the move commit (the file enters the scanned tree); reader = every contract that globs that directory. The draft location hid the file from all of them, so the suite that passed before the move was not evidence about the tree after it.
- **Fix pattern:** satisfy the contract by its own mechanism (here `_tripwireAllow`, with a reason that says what was re-verified and the file's content hash), never by loosening it; re-verify live what the contract protects (the progress-photos policy set and the Pro predicate on the live project, read-only). Then fix the mirror: tests that add a synthetic file to the real file set and assert `isNotEmpty` pass on the real file alone once it is flagged, so every real-tree call site must pass the allow list, and a mirror test proves the real tree trips without its entry and is clean with it.
- **Before the move (the rule):** run every contract that globs the destination directory (`grep -ln "supabase/migrations" test/contracts test/scripts`) with the file already in place (a scratch copy of the tree is enough), then the full suite, and only then commit the move; a plan that drafts a file elsewhere owes this step at the promote task.
- **Test shape:** the CI-red tests are the regression tests; mutate the entry (wrong hash, entry keyed to a file that does not exist) and one real-tree call site (allow list dropped): 4, 4 and 1 tests go red.
- **Prior incidents:** `feedback_local_ci_env_divergence` (local PASS and CI red); `feedback_mistake_guard_without_its_mirror`; the promo-codes draft precedent (`test/contracts/promo_codes_server_only_writer_to_reader_test.dart` reads a draft path or a final path).
- **Regression tests:** `test/contracts/progress_photos_pro_insert_rule_test.dart` ("nothing newer than the rule touches the protected set without a current, reasoned acknowledgement", "the real tree needs its allow-list entry", the two tripwire tests that now pass `_tripwireAllow`).

### 2.140 A cooldown is written as `now.difference(stamp) < window`, so a clock stepped BACKWARDS after the stamp leaves it "inside the window" until the clock catches up (NEW 2026-10-31)

- **Telltale:** a back-off or cooldown keyed on a wall-clock stamp (`DateTime.now()`), and the clock is set back after the stamp (a person turns off automatic time, an OS time sync, a DST or time-zone repair). Every later check reads a NEGATIVE difference, which is `< window`, so the thing stays suppressed (a download, a cache write, a token-refresh retry) until the clock reaches the stamp or the process restarts. A forward step is harmless, which is why no one meets it on a normal day.
- **Root-cause shape:** writer = the code that stamps `_now()` when a failure completes; reader = the check `_now().difference(stamp) < window`. The writer assumes time only moves forward and the reader never asks.
- **Fix pattern:** ONE helper per class, used by every cooldown: `bool _within(DateTime stamp, Duration window) { final d = _now().difference(stamp); return !d.isNegative && d < window; }`. A stamp in the future is expired. A monotonic `Stopwatch` is the alternative when the stamp never leaves the process. A STATIC stamp (process-wide) makes the freeze last the whole process.
- **Test shape:** an injected clock moved back one hour after the stamp; the next call must make the request or the write. Mutate by restoring the bare comparison at each call site separately: each case goes red alone.
- **Prior incidents:** Library M2a B-pass (2026-10-31): `exercise_media_repository.dart` (the 10 s on-demand back-off and the 5 min unwritable-store back-off) and `exercise_media_client.dart` (the 60 s token-refresh cooldown, a static field); seen by a fresh reviewer after four plan-review rounds and the author's own tests had not.
- **Regression tests:** `test/contracts/exercise_media_repository_behavioral_test.dart` ([bp2], [bp2b]); `test/contracts/exercise_media_client_behavioral_test.dart` ([bp7]).

### 2.141 A widget that replaces a placeholder inside a cross-fade paints NOTHING until its own first frame has decoded, so the tile passes through blank (NEW 2026-10-31)

- **Telltale:** `AnimatedSwitcher` (or any cross-fade) from a bundled still to an `Image` built from bytes; the image provider needs an asynchronous decode, `Image` without a `frameBuilder` paints nothing until its first frame, and the old child fades out over a fixed duration. On a slow phone the decode outlasts the fade and the tile shows the card colour with no picture (the design's anti-goal "a blank frame where a tile was"). No widget test sees it, because the harness never gives the engine real time unless the test asks.
- **Root-cause shape:** writer = the swap that removes the placeholder at the moment the BYTES arrive; reader = the decode that finishes later. The swap is keyed to "data here", the paint to "frame decoded".
- **Fix pattern:** `Image(frameBuilder: (context, child, frame, wasSynchronouslyLoaded) => frame == null && !wasSynchronouslyLoaded ? placeholder : child)`, the placeholder UNKEYED so it does not repeat the key of the child fading out beside it.
- **Test shape:** pump after the bytes arrive WITHOUT real time and assert the placeholder is inside the playing image; then wait (poll) until decoded and assert it is gone. Mutate by dropping the `frameBuilder`.
- **Prior incidents:** Library M2a B-pass (2026-10-31), `exercise_animation_view.dart`. Same session, same family: Dio fires `onReceiveProgress` for an in-memory body from any adapter, not only for `download()`, so a size cap placed there also governs the unit tests' fake bodies.
- **Regression tests:** `test/contracts/exercise_animation_view_test.dart` ([bp19]).

### 2.142 A cached Notifier read by several tabs is refreshed only by the one tab that was mounted; a version-locked push retried once loses to a burst (NEW 2026-11-02)

- **Telltale:** a value the device wrote to Hive on time (a Monday refill) shows the OLD number on one screen until a restart, only when the session opened on a different tab (web deep link `/#/train`); or a version-locked RPC logs two consecutive `*_retry_dropped` events (expected N then N+1) in one launch.
- **Root-cause shape:** a `Notifier` reads Hive once per `build()` and nothing tells it Hive changed, so every refresh is an explicit `ref.invalidate` in a screen hook; fixing the hook of the screen that happened to be mounted (9c8958: Home) leaves the other readers (Train, Nutrition) stale. Separately, several unawaited pushers share ONE optimistic-lock version, so a single re-fetch + retry is lost whenever two writers land inside it.
- **Fix pattern:** bridge the process-wide event (`SyncService.restoreCompletedTick`) into a Riverpod provider that every reader watches (fix at the source, not per screen); make the bridge remove its listener on dispose. For the push: bounded rounds, each re-fetching and re-reading local state fresh and re-checking account ownership, stamping the version only on success; say plainly the bound is not proven sufficient.
- **Test shape:** a real `ProviderContainer` with no screen mounted; a counting subclass to prove a rebuild; `hasListeners` asserted false FROM THE START of the dispose test (a baseline read inside the test hides the mutant's own leak from earlier tests); a stub that applies the RPC's lock verbatim and asserts the `p_expected_version` of every request in order.
- **Prior incidents:** `9c8958`, `9c4a17`, `e6b9c4`. 
- **Regression test:** `test/contracts/streak_chip_restore_tick_behavioral_test.dart`, `test/contracts/freeze_push_retry_attempts_behavioral_test.dart`. Diagnose `e5c9b1`.

### 2.143 Two writers of one Hive value with no ORDER contract; a stateless walk that re-funds what it could not pay (NEW 2026-11-02)

- **Telltale:** the founder states an order ("settle Saturday, THEN credit Monday") and the code runs the writers in the other order on one path (`refillIfNewWeek` before `reckonStreakDecayAndPersist` at `day_rollover_service.dart:313/348`); or a chain the rules say is broken comes back after the next credit, because the walk recomputes from scratch each time and funds any unpaid day while stock > 0.
- **Root-cause shape:** correctness lived in the CALL ORDER of several callers (rollover, post-restore heal, restoring screen) instead of in the data; a reorder of one caller leaves every other reckon (completeWorkout, the PRO ensure) unbounded. A walk with no memory of a break cannot make a break durable.
- **Fix pattern:** put the order into the walk and the choke point: a CUTOFF (while the credit is due, days on/after this Monday wait for it) and a HORIZON (a miss before the credited Monday is unfundable), both read once per walk behind one predicate and a kill switch; defer the credit until the restore settled. Round 3 of the plan review killed the first design (a separate pre-pass plus a caller reorder).
- **Test shape:** real Hive on pinned Monday/Tuesday/Wednesday clocks asserting stock, ledger, stamp and streak after EVERY step, including a second reckon after the credit and the next Monday's credit; a bare reckon with no refill call; the mirror cases (NULL stamp, future-dated stamp, legacy switch with tick > 0, simulation). Weekday-dependent old tests must seed no stamp or a stamp equal to this Monday.
- **Prior incidents:** `f9d2e7` (made refill-first deliberate), `5e8a1c`, `b4e7a1`, `e5c9b1`.
- **Regression test:** `test/contracts/freeze_settle_then_credit_behavioral_test.dart`. Diagnose `a7d2e6`.

### 2.144 An OPAQUE pushed route pauses the covered screen's Riverpod watches, so a pushed screen that acts on state the covered screen mirrors changes the state and nothing follows (NEW 2026-11-03)

- **Telltale:** a screen pushed over another one changes a provider (a `+` on the set count) and the covered screen's controllers, lists or counters never follow; the same action on the covered screen itself works. It reproduces only through the REAL pushed route, never in a test that pumps the second screen as a sibling.
- **Root-cause shape:** an opaque route makes the overlay build the entries it covers with `TickerMode(false)`, and `ConsumerStatefulElement` pauses `ref.watch` listeners while its ticker mode is off (`flutter_riverpod consumer.dart:390-413`; `overlay.dart:868-889`). The covered widget is alive, in the tree and painted, but deaf. Same family as OI-378.
- **Fix pattern:** make the pushed route NON-opaque (`PageRouteBuilder(opaque: false, maintainState: true)`) and let ITS Scaffold paint; or keep the shared state out of the covered widget's watch. Host it on the navigator whose lifecycle you want (the BRANCH navigator, so a re-route removes it with its page); the root navigator orphans it.
- **Test shape:** drive the action THROUGH the real pushed route (`tester.tap` on the pushed screen's own `+`), settle the push (`pump(300 ms)`, then one more `pump()`: the route's `opaque` flag takes effect when the push animation ends and the Overlay rebuilds a frame later), then assert on the COVERED screen. Mutation: `opaque: true`.
- **Prior incidents:** OI-378, `reference_riverpod_pauses_covered_route_watches`.
- **Regression test:** `test/features/train/log_exercise/exercise_media_viewer_test.dart` ("+ and - through the REAL pushed route"). Batch M2b Part B, OI-354.

### 2.145 A closure handed to another route's subtree guards on `State.mounted`, which is TRUE while the element is only deactivated (NEW 2026-11-03)

- **Telltale:** `Looking up a deactivated widget's ancestor is unsafe` (or an `ErrorWidget`, 100000 px tall in tests, in a Column) thrown while building a `ListenableBuilder` or builder that belongs to a DIFFERENT route than the object it calls into, in the frame where the first one's page leaves the tree (`go()` inside a branch, a swap, a sign-out).
- **Root-cause shape:** `State.mounted` is `_element != null`; it stays true from `deactivate` until `dispose`. A pageless route (a viewer) is dropped by the navigator one step AFTER its owner's page is deactivated, and in that step it still rebuilds, calling closures that use the owner's `ref` / `context`.
- **Fix pattern:** guard such closures with a flag the owner's `deactivate()` clears and `activate()` restores (`_inTree`), not with `mounted`.
- **Test shape:** the host under a REAL `StatefulShellRoute`, open the second route, `router.go()` to another location of the same branch, pump ~3 s and assert `takeException() == null`. Mutation: replace the flag with nothing.
- **Regression test:** `test/features/train/log_exercise/exercise_media_viewer_router_test.dart` ("a re-route inside the branch"). Batch M2b Part B, OI-354.

### 2.146 A display name serves as a list's identity but no writer enforces it, so each door is one more way in (NEW 2026-11-06)

- **Telltale:** `Multiple widgets used the same GlobalKey` from a list keyed by a name, or two rows saving to one record, reached through one door today and then found on six others.
- **Root-cause shape:** a reader needs uniqueness (`_exerciseKeys` by name on purpose, `exlogKey` by normalised name) and the guarantee lives nowhere: pickers, coach tools, templates and restore each write the list. Filtering one picker fixes one door.
- **Fix pattern:** state the rule once in one helper (`exerciseNameKey`), census EVERY writer before planning, refuse at the writers, and put a keep-first guard at the last line for rows that already exist (`startWorkout`, because restore is a carrier no picker controls). A returned enum, not a bool, so a bad index cannot read as "taken".
- **Test shape:** the real screen with add, swap and a stored duplicate, plus a real-Hive test per writer. A finder over a sheet must not match its header: `find.text(name)` passed on the header while the row sat unbuilt below the fold of a lazy list.
- **Prior incidents:** `b3c8d2` (duplicates reaching a real account through restore), OI-358.
- **Regression test:** `test/contracts/exercise_name_unique_in_day_behavioral_test.dart`, `test/features/train/exercise_name_unique_screen_test.dart`. Diagnose `e6a4d9`.

### 2.147 A tool rewrites a shared cache file in place (truncate, then write) while every concurrent run of the same tool reads it: `dart run` and `.dart_tool/native_assets.yaml` (NEW 2026-11-06)

- **Telltale:** a spawned `dart` exits 254 with `stderr=File not formatted as yaml: .` and (when the cwd package ran its hook step) `stdout=Running build hooks...Running build hooks...`, on one test of a CI shard, green on re-run, never locally; or the parallel pre-commit gate loop fails a DIFFERENT gate each run under load, each green alone (before OI-482 the loop printed only the failing gate's name). The exit code 254 is also what a compile error returns, so the text decides.
- **Root-cause shape:** `dart run` (dartdev with `package:hooks_runner`) opens `<cwd>/.dart_tool/native_assets.yaml` with `O_RDWR|O_CREAT|O_TRUNC` and writes it a fraction of a millisecond later; every dart child, `dart run` or the plain `dart <script>`, then reads `<script's package>/.dart_tool/native_assets.yaml` and the front end validates it. A reader that opens the file inside another `dart run`'s empty-file window sees no content and exits 254 BEFORE `main` runs. The writer follows the working directory, the reader follows the script, so a spawn of a repo script from a fixture cwd is a reader-only victim and a `dart run` from the repo root is a writer of the file every other repo-script spawn reads. The message string lives in the Dart front end (`grep -a` in `dartvm` and the kernel snapshots finds it; a text-file search of the SDK finds nothing, which is why it stayed "origin not located" for five sightings).
- **Why it survives review:** each spawn is correct alone; the file is a build by-product nobody reads; the failure is a re-run away from green; the failing spawn printed only the exit code until PR #79, and the 10-04 sighting's own spawn had no hook line because its cwd was not a package.
- **Fix pattern:** in the spawn helper (`test/helpers/spawn.dart`), retry a `dart` child that exits exactly 254 with the signature on stderr, at most twice, print one `[spawn-retry]` line with the failed attempt's output before each retry, report every attempt; the child died before `main`, so no side effect repeats. Do NOT retry a bare 254 (a compile error), a wrapper (`sh -c "work; dart run"`), or a `startSpawn` child. The structural fix is to stop having concurrent writers (the plain form `dart <script>` never writes), but that removes a loop's writers and not its victims (any other session's `dart run` is still a writer); the git hooks (OI-482, last bullet) took the retry instead.
- **Class rule:** two processes that rewrite and read one file in place need an atomic replace (write a temp file, rename) or a lock; when the tool is not ours, contain the race at the one place that spawns it, scoped to the measured signature, and keep the evidence of every occurrence. Measure the cause (strace the opens, truncate the file under a running child) before choosing between a retry and a redesign.
- **Test shape:** a pure decision table (each conjunct alone, near-miss texts, the exe scope, bounds, budgets), the loops against the same scripted children, real children per entry point (a Dart child that fails with the signature on its first run, marker file), and mirrors that must run exactly once; a mutation run against both loops.
- **Traps:** (1) a Dart child that must not itself be a victim runs a script outside any package; (2) a synchronous retry loop cannot be timed out by `@Timeout`: the fake must throw after N calls and a real always-failing child must limit itself; (3) a test that counts reports (the sot test) goes red on the HEALED run unless it reads the final attempt of each spawn (positional, never by label: two spawns can share one); (4) `print` is the only output that survives a passing test.
- **Prior incidents:** `a7f3d1` (July 2026; the plain form in a throwaway repo, mechanism NOT matching, still unexplained), OI-311 (six sightings), OI-468 (two impossible statuses from `git`, cause not established); class 2.90 (the failing spawn must print its output).
- **At the git hooks (OI-482, diagnose `c4e2a8`):** the same fix as a shell FUNCTION (`_dart_run_retrying` in `scripts/_dart_bin.sh`), set as `DART_BIN` by `use_dart_race_retry` so the 22 `"$DART_BIN" run` sites stay textually unchanged (Gate 33, the stdin-usage gate and the resolver tests read that form); a function, not an executable wrapper (mode 100644 everywhere here, no blast-radius entry, no `dirname`/symlink/Windows-exec story). Traps found by review: `{ err=$(cmd 2>&1 1>&3 3>&-); } 3>&1` skips the command and returns 0 when stdout is CLOSED (a ran-flag falls back to a plain call); the retry note must start with a newline because real `dart run` prints its preamble without one; every external in the loop needs `|| :` under `set -e`; a loop that discards each gate's output cannot tell a lost race from a SIGKILLed gate from a violation (OI-117): keep the output, print a failing gate's, record its exit status. Regression tests: `test/scripts/dart_run_retry_test.dart`, `test/scripts/hooks_dart_run_retry_e2e_test.dart`.
- **At the harness hooks, the launchers and the Dart spawns (OI-483, diagnose `e4c1b7`):** three new facts. (1) **The package lookup walks UP:** a script in a directory with no `.dart_tool` reads the nearest parent's yaml, so `land_pr`'s replay clone under `.git/` was a victim, not the exception the notes said it was (a real SDK measurement settled it; `land_pr_replay_test.dart`). (2) **A sweep regex that cannot cross a line missed five spawns**, three of which could block a commit (the fresh-index gates turn any builder failure into exit 1, which a 254-keyed retry cannot see): the inventory is now a multi-line test. (3) **`sh -n` does not make sourcing safe where exit 2 blocks:** a helper that parses and fails at run time ended the hook; a probe subshell contains every such death. Where stderr must stay live, a status-only retry is safe only with the proof that no `main` exits 254.
- **Regression test:** `test/contracts/spawn_retry_test.dart`; `test/contracts/sot_registry_citations_test.dart` (`finalAttempts`); `test/scripts/dart_race_retry_lib_test.dart` (the sweep pin). Diagnose `b7e2d9`.

### 2.148 An exact-match allowlist refused a glob-ignored path on the grounds that "it is a pattern", while the tool only ever receives the one exact string git emits for it (NEW 2026-11-07)

- **Telltale:** `retire_worktree.dart` keeps a merged, clean, fully pushed worktree with `[N non-regenerable ignored file(s)]` and no path; `git status --porcelain --ignored=matching` run in that worktree shows a `!!` directory line produced by a `.gitignore` GLOB (`test/goldens/**/failures/`, `*.log`). The path was hand-deleted before, more than once, which is the signal that a recorded exclusion is no longer true.
- **Root-cause shape:** the list's rule is exact match (looser matching produced three P0-class variants in d7b3e9's review rounds, all caught before main), so a glob "can never be listed". That conflates the PATTERN with what the tool RECEIVES: `--ignored=matching` collapses an ignored directory to ONE concrete line. The exact line is exact, so listing it keeps the matcher exact. The repo already did this for `*.log` (`.claude/.gate_failures.log`) and for a bare name (`GeneratedPluginRegistrant.java`); the golden directory was the one case left out on a reason that never applied. Companion trap: a first diagnosis from plain `git status --ignored` (collapses directories differently) named two blockers where the tool's own enumeration showed one.
- **Fix pattern:** list the concrete string the tool's own enumeration command prints, with the matcher untouched; reproduce the tool's exact command before naming a cause; make the exclusion decision TESTED (a class guard that fails when a new directory of the same kind lands unlisted), not merely commented.
- **Test shape:** TRUE for the string plus a list of near-misses that must stay FALSE (inside, no trailing slash, parents, the tracked sibling, another suite, path-prefixed, name-extended, different case, Windows spelling); an e2e in a real git repo whose fixture `.gitignore` carries the REAL glob, one worktree that must retire and one for a second (fictional) suite that must be kept byte-intact, with a setUpAll self-check that git emits the exact `!!` line; a `git check-ignore` pin so the entry cannot outlive the glob.
- **Prior incidents:** the 6th instance of the retire-allowlist family: d7b3e9 (origin of the exact-match rule), f2a9c7 (test output; recorded this directory as "a pattern, left out"), b4d7e9 (Stop marker), a9c4f2 (CI queue), b7d4c8 (`deno.lock` in both lists), 8f3e35 (hook cwd). Three holds by this exact directory (2026-09-27, 2026-09-28/29, 2026-11-06).
- **Regression test:** `test/scripts/retire_worktree_lib_test.dart`, `test/scripts/retire_worktree_e2e_test.dart`, `test/scripts/gitignore_classification_test.dart`. Diagnose `e9b3c7`.

### 2.149 A Riverpod notifier hands its OWN `ref` to a shared service, and the service `ref.read`s that same provider (NEW 2026-11-11)

- **Telltale:** debug: `Failed assertion ... 'dependency != origin': A provider cannot depend on itself` with the stack `Ref.read <- <Service>.<method> <- <Notifier>.<method>`; release: the read fails inside the service's own catch, so the feature silently does nothing (the "I'm done" tile never appeared, the dispatch returned a failure no one saw). A later `Cannot use the Ref of <provider> after it has been disposed` means the same ref outlived a rebuild.
- **Root-cause shape:** a service written for a WIDGET's `WidgetRef` or a container `Ref` (`ToolDispatcher.execute(ref, intent)`, called from `PendingToolIntentsNotifier.confirm`) gains a step that reads provider P, and a new caller passes the ref of P's own notifier (`addIntents` auto-running the intent). Each piece is correct alone; the cycle exists only in the call path.
- **Why it survives review:** the service's tests drive it with a container ref, never with the notifier's; the read sits in a method far from the caller; release builds have no assert.
- **Fix pattern:** the notifier passes its own state as a parameter (`execute(ref, intent, pendingIntents: state)`); the service reads the provider only when no value was passed. Update the state BEFORE handing it over when the order matters (queued cards first, so the service sees the whole list).
- **Test shape:** a behavioural test through the NOTIFIER's real entry point (`addIntents`), waiting for the dispatch's LAST step (its Hive marker), not its first visible write; assert the chat state refreshed through that ref.
- **Regression test:** `test/contracts/coach_completion_tile_tool_behavioral_test.dart` (the auto-run chain group). Coach workout parity S3, OI-492.

### 2.150 A rebuild-from-store refresh wipes in-memory-only UI state while the operation it stands for is in flight, and the store renders that operation's row as a crash leftover (NEW 2026-11-11)

- **Telltale:** while a chat reply is pending, the loading dots turn into "This message didn't finish - Tap Retry" right after an unrelated action (a log_set APPLY, the completion tile); when the reply lands it replaces a DIFFERENT bubble (the last one, e.g. a tile just written), and the stale error stays above a successful retry reply.
- **Root-cause shape:** two writers of one list. The send path keeps a placeholder (`isLoading`) in memory only and edits the list by position (`replaceLastMessage`). `refreshFromHive` replaces the whole list with `build()` from Hive, where the in-flight turn's row is `pending: true`, which `build()` correctly renders as a leftover from a crash. Each piece is right alone; the in-flight window is what breaks.
- **Why it survives review:** every refresh caller was written for a moment when no send is in flight (after a tap, after a write); the overlap needs a second user action during a network wait, which no test makes.
- **Fix pattern:** the rebuild carries the in-flight placeholders over, LAST, and drops only the in-flight turn's leftover rendering, matched by a key the placeholder carries (`coachKey`). A path that refreshes as part of starting a send adds its placeholder BEFORE the refresh. Mirror: the operation's in-flight flag must be claimed BEFORE its first await (`if (state) return; state = true;` in a wrapper with `finally`), or two taps in one frame both start and the carried-over placeholder of the loser becomes immortal.
- **Test shape:** the send path's own steps in order (pending row, user bubble, keyed loading bubble), then a refresh, then the reply's positional replace; assert the placeholder is last, no leftover error, a tile written meanwhile survives; mirrors: an OLDER leftover row keeps its error bubble, an unkeyed placeholder is still kept last. Plus a pin that every placeholder site carries the key.
- **Regression test:** `test/contracts/coach_chat_refresh_during_send_test.dart` (diagnose 3e7b41; found by the S3 B-pass, OI-492).

### 2.151 Two writer doors for one concept drift apart; readers take a key the writer never writes (NEW 2026-11-12)

- **Telltale:** a meal logged from the AI coach shows under Snacks with one generic item and no fibre, while the same meal typed on the Nutrition screen shows under Lunch with its parts; the coach says it does not know what you ate today; the Search tab's recent list is always empty; deleting a meal never reaches the coach's correction history.
- **Root-cause shape:** two coach doors (the `logMealByText` tool and the legacy `log_food` tag) each built their own row (a synthetic item / a food-database match with invented defaults, a `snacks` default, a payload date parsed at host-local midnight, a counter unit the server never charged), while the screen's door was the reference. Separately, six readers took the meal name from a top-level `food_name` that `logMeal` never writes (names live in `items[]`); the 8b3d4e fix moved ONE reader (Home recent logs) to `deriveMealDisplayName` and the other five stayed.
- **Why it survives review:** each door is self-consistent and writes a valid row; a reader of an absent key degrades to a fallback ("Unknown", "this meal", an empty list) instead of failing, so nothing errors.
- **Fix pattern:** ONE writer for the concept (`CoachMealLog.write`) that every door calls with the same inputs the screen uses (the instant the meal was reported for day and slot, the parsed items), and a source guard on the reader key: count the token per file with comments stripped against an EXACT allowlist, so the next reader of the absent key reds the build instead of degrading.
- **Test shape:** real Hive, both doors and the screen door writing the same meal, compared field for field; the instant driven through `ToolIntent.fromJson` (UTC-flagged) under three host zones; the guard's mutants are a double-quoted read and a `const` key read.
- **Regression test:** `test/contracts/coach_vs_screen_meal_log_parity_test.dart`, `test/contracts/nlog_food_name_reader_guard_test.dart` (diagnose ec6f6c; recurrence of 8b3d4e; OI-493 Landing A).

### 2.152 A whenComplete cleanup that returns the map's removed value awaits its own future (NEW 2026-11-12)

- **Telltale:** a test (or the app) hangs forever right after a save that visibly finished; no error, no timeout inside `testWidgets` (the fake clock never fires the file's `@Timeout`).
- **Root-cause shape:** `final f = op().whenComplete(() => _inFlight.remove(id)); _inFlight[id] = f;`. `Map.remove` returns the removed VALUE, which is `f` itself, and `whenComplete` awaits a Future its callback returns, so `f` waits on `f`.
- **Why it survives review:** the arrow body reads as a void cleanup; the analyzer accepts it (the callback's type is `FutureOr<void> Function()`).
- **Fix pattern:** a block body that returns nothing: `whenComplete(() { _inFlight.remove(id); })`, with a comment naming the trap.
- **Test shape:** call the guarded operation and await it with the real map: a hang is the red. Bisect a silent hang with prints on the path (the write completed, the cleanup was the stall).
- **Regression test:** `test/contracts/nlog_repeat_adds_entry_behavioral_test.dart` R6 (diagnose 4cb58f; OI-493 Landing B).

### 2.153 A content-hash key makes a repeat overwrite the first entry; every writer of that key must pick a free occurrence (NEW 2026-11-12)

- **Telltale:** logging the same meal again replaces the first one (the day counts it once); UNDO puts a deleted row back over a newer one; a move or a boot migrator folds two entries into one.
- **Root-cause shape:** the row key is a hash of its CONTENT (`nlog_<day>_<slot>_<hash of names and grams>`), so equal content means an equal key, and every `put` to a computed key overwrites. The writer, the UNDO paths, the move and the migrator each computed a key and put to it.
- **Why it survives review:** with one row per content key the overwrite looked like idempotence ("logging twice is harmless"), and the cloud side (one row per slot, items concatenated) already kept repeats, so only the device collapsed them.
- **Fix pattern:** one shape with an occurrence suffix (`<base>_<n>`), ONE anchored regex for it (an 8-hex hash can be all digits, so a bare `_\d+$` strip is wrong), a pure `firstFreeLogKey(taken, base)`, chosen and put with no `await` between (Hive inserts into its keystore synchronously). Then every other writer of the key (UNDO, move, migrator) uses it too, and every double-tap path gets a guard keyed on the write identity, since a repeat is no longer harmless.
- **Test shape:** real Hive: three repeats (`base`, `_2`, `_3`), two un-awaited writes (mutant: an `await` between choice and put), delete + relog + UNDO, a move into an occupied slot, the migrator on a fresh flag; count rows AND the day's totals.
- **Regression test:** `test/contracts/nlog_repeat_adds_entry_behavioral_test.dart` (diagnose 4cb58f; OI-493 Landing B).

### 2.154 A generator writes a JSON array into a TEXT column, and Postgres accepts it silently as the text `{x}` (NEW 2026-11-12)

- **Telltale:** a cloud column that should read `vertical_push` reads `{vertical_push}` after a rollback or re-seed; no error was ever logged, and the migration's own header said the rollback was safe.
- **Root-cause shape:** the JSON library holds `movement_pattern` / `exercise_type` as arrays; the cloud columns are TEXT. The INSERT path flattened them (`firstOrNull`), but the seed generator's ROLLBACK emitter used the generic array path (`cloudValue` -> `ARRAY[...]::text[]`), and no record had targeted those columns before Unit 1B-F2.
- **Why it survives review:** three review rounds and the plan said Postgres "rejects" a text[] literal in a TEXT column, so a wrong emitter looked self-detecting. It is not: an assignment cast through text I/O writes `{vertical_push}` with `UPDATE 1`.
- **Fix pattern:** map the TEXT-from-array columns through the same flattening as the INSERT (`TEXT_FROM_ARRAY` / `restoreValue` in `scripts/seed_exercise_library.js`); assert the emitted literal SHAPE (a bare quoted string) in a test; run any "Postgres rejects X" claim in the local docker rehearsal before relying on it.
- **Test shape:** the generated rollback lines rebuilt in Dart from the record's `before` first element; a sandbox copy of the generator with the flattening removed must be reported by the shape check.
- **Regression test:** `test/contracts/exercise_library_cloud_seeded_test.dart` (Unit 1B-F2 tests and the sandbox mutation; diagnose f2c7a9).

### 2.155 A notifier opens the Hive user session inside its own async method, and the owner edge rebuilds it with empty state mid-method (NEW 2026-11-14)

- **Telltale:** a value collected across several screens is saved as `''` / null or falls back to its default (`full_name: ''`, a start date back to "this Monday") only when the session was NOT already open when the method ran; with the session open (the usual path, RestoringScreen opens it) everything looks fine.
- **Root-cause shape:** `HiveUserSession.ensureOpenedForCurrentSession()` / `openForUser` change the owner, which re-emits `authUserIdTokenProvider`; every user-scoped notifier watches it in `build()`, so the notifier calling the open is rebuilt while its method is still running, and any `state.*` read after the open sees fresh initial state. `OnboardingNotifier.completeOnboarding` survived only because it read `state.answers` before its open; `resolveStartDate()` (after it) was already broken, and hoisting the open emptied the profile.
- **Why it survives review:** the rebuild is invisible at the call site and five plan-review rounds approved the hoist; only an end-to-end run with the session CLOSED on entry shows it.
- **Fix pattern:** read every `state` value the method needs into locals BEFORE the open and pass them to helpers (`resolveStartDate(a)`); when moving a session-open call, grep the method for `state.` reads after its new position.
- **Test shape:** run the real method with the session closed and the uid resolver seam set (`onboarding_hive_session_open_before_write_test.dart` C1), assert the SAVED values equal the inputs; mutant: move the capture below the open (compiling form) and watch C1 redden.
- **Regression test:** `test/contracts/onboarding_hive_session_open_before_write_test.dart` C1 + `test/contracts/onboarding_single_commit_test.dart` (resolveStartDate) (diagnose d86bad).

### 2.156 A generator that picks from an open-ended data library inherits every defect in that library's tags (NEW 2026-11-14)

- **Telltale:** a generated plan shows an item no person would choose (Thums Up as an evening snack, Brie, a branded imported yogurt, three soy items in one day) although every filter "works"; a second fix round that tightens one filter is followed by the next odd item.
- **Root-cause shape:** the generator scored the WHOLE 1,437-row food library and relied on per-row tags (`is_ultra_processed`, `meal_fit`, category) to exclude what it should not pick; those tags were incomplete (Thums Up tagged non-UPF, a second "Thumbs Up" spelling), so every tag gap became a reachable pick. The tests used a curated fixture, which cannot contain the real library's gaps (diagnose d3c7a9's lesson, recurred).
- **Why it survives review:** each defect looks like a one-row data fix, and the fixture-based tests stay green; the class only shows on the real asset across many seeds.
- **Fix pattern:** invert the selection: an explicit allowlist (catalog of ~150 entries with roles, families and allowed portions) is the ONLY pool; the library supplies numbers, not eligibility. Mirror the allowlist into a row tag (`is_everyday`) only for readers outside the generator, never as a deny-list. Re-tag the library too, but do not rely on it.
- **Test shape:** run the generator on the REAL bundled asset across archetypes x seeds and assert membership in the allowlist, family caps, template shape and macro floors; pin every catalog id against the asset; mutate each guard.
- **Regression test:** `test/nutrition/curated_diet_plan_test.dart` (T1-T9; diagnoses d3c7a9 -> 83ac8a).

### 2.157 A preference filter whose "anything else" branch allows everything turns every new or misspelled value into the most permissive choice (NEW 2026-11-14)

- **Telltale:** a user with a restrictive preference (pescatarian, an AI-extracted "vegetarian_eggs", a value with a stray space) gets food the preference forbids, while the named values (`veg`, `vegan`) behave; the column holds more spellings than any reader lists.
- **Root-cause shape:** three writers stored `diet_preference` in three vocabularies (`veg` from onboarding; `vegetarian`/`keto`/`pescatarian` from Edit Profile; the coach extraction's own list), and `passesDiet` matched only `vegan` and `veg`/`vegetarian` and returned true for everything else. The safe default sat on the wrong side: an unknown restrictive value was read as "eats anything".
- **Why it survives review:** each reader looks correct for the values its author had in mind; the drift only shows when a value from ANOTHER writer reaches it, and no test enumerates every writer's output.
- **Fix pattern:** one closed enum and one tolerant normaliser every reader goes through (`foodTypeOf`): absent (null, '') = the product default; known spellings = their type; an unknown NON-EMPTY value = the most restrictive safe reading (Veg), never "anything". One write door that stores only canonical keys. Pin the table in a fixture both client and server tests read.
- **Test shape:** a fixture row per spelling every writer can produce (incl. AI variants and whitespace); a truth table of the filter with the unchanged rows and the stricter-by-design rows each pinned; an INDEPENDENT oracle (not the helper under test) over generated plans; mutate "unknown -> default".
- **Regression test:** `test/core/food_types_test.dart`, `test/nutrition/passes_diet_food_type_test.dart`, `test/contracts/diet_preference_vocabulary_writer_to_reader_test.dart` (diagnoses a2b2f1 -> 6f5aaa).

### 2.158 A pipeline stage that rebuilds a model object drops a field added after it was written (NEW 2026-11-14)

- **Telltale:** a new per-day field (`MuscleSlotDay.avoidEarlier`) is set by the writer and read by the consumer, the
  unit tests of both pass, and the end-to-end measure does not move. In the v2 prototype the 4-day repeats went 86 -> 464
  where the avoid should have lowered them.
- **Root-cause shape:** a stage between writer and reader (`VolumeFilter.filterDays`) builds a NEW object field by field
  from the old one, so any field added later is silently reset to its default. It is the writer/reader drift class with
  the drift inside a copy, not a key name.
- **Why it survives review:** the writer and reader are both in the diff; the copy stage is not, and nothing fails to
  compile because the field has a default.
- **Fix pattern:** carry the field in every rebuilding stage (grep each `ClassName(` construction in the pipeline when
  adding a field with a default); prefer a `copyWith` so the next field is carried by construction.
- **Test shape:** a direct test of the rebuilding stage for every value of the field, plus a test through the real
  pipeline (rebuild stage, then consumer) with a crafted pool. A mutant that resets the field in the copy must go red.
- **Masking found by mutation (same batch):** a cross-day avoid for variant B looked covered because B's within-day
  avoid of its own A pushed it off the same row. Give each avoid source a fixture where it alone can move the pick.
- **Regression test:** `test/contracts/balanced_week_behavioral_test.dart` ("the filter carry", "sameType, variant B on
  its own"); diagnose c7e5a1.

### 2.159 A shared plugin singleton has one result listener and no session ids, so a late result reaches whichever session listens now (NEW 2026-11-14)

- **Telltale:** after a fast tap-stop-tap, a tab switch or a second host starting its mic, words from the PREVIOUS utterance appear in the NEW field (or in the other screen's field), or a session ends with no words although the user spoke, or an error from the old recognizer ends the new session. Only reproduces on a device or browser, never against a fake that replays one session at a time.
- **Root-cause shape:** `SpeechToText()` (`speech_to_text` 7.4.0) is a process-wide singleton with ONE result listener and no session id. On Android a user stop emits `notListening` / `done` BEFORE the final result, errors arrive after `done` via `handler.post`, `listening` is emitted before the recognizer starts so `error_busy` / `error_client` follow it, and `cancelListening` on SDK 29 destroys the recognizer 50 ms later. On web `_onResult` never produces a final and errors are raw browser strings. Any host that treats "an event arrived" as "my session's event" (the old coach screen's own `_initSpeech`, a naive nutrition mic) consumes another session's tail.
- **Why it survives review:** every call site looks correct in isolation; the hazard is the ORDER of engine events across two sessions and the singleton behind them. A test double that serves one session at a time cannot show it.
- **Fix pattern:** ONE service owns the engine and binds exactly one session just before `listen`; a session drops every engine event until its own `listening`; one end path (`_finish`) with a latch, so a stop, a timeout, an error and a dispose settle exactly once; Stop / Send / Cancel act on the words already on screen and never await the plugin's final; calls to the engine are serialised and a new start waits for the old session to quiesce plus a short settle; an ownerless `listening` is cancelled at once, outside the serialised slot; retry once for `error_busy` / `error_client`.
- **Test shape:** a fake engine that can deliver events out of order and AFTER a stop (`test/helpers/fake_speech_engine.dart`) under `fakeAsync`; the late final of session A must not reach session B; mutants: bind at `begin`, drop the epoch bump, drop the latch, queue the ownerless cancel behind `begin`, accept events before own `listening`. Also pin the FIRST-USE shape: hold `initialize` open (the Android microphone dialog) past the 4 s listen budget and expect the session to survive, and give the fake the plugin's own `done` rule (Android sends `done` after a result and `doneNoResult` after none; Dart rewrites the second to `done` and DELIVERS it, but swallows the first while only partials were sent) so a test neither delivers an order the device never produces nor withholds one it does (the first version of the fake swallowed the silent-session `done`).
- **Regression test:** `test/core/speech_input_controller_behavioral_test.dart`, `test/core/speech_input_options_test.dart`, `test/core/speech_input_lifecycle_test.dart`, `test/ai_coach/coach_composer_speech_test.dart`, `test/widgets/food_logger_speech_test.dart` (plan `docs/plans/voice-input-unified.md`).

### 2.160 A cap written as the invariant: "at most R's" lets a re-run end SHORTER than R, and the test asserts only the cap (NEW 2026-11-15)

- **Telltale:** a re-run that was meant to change only sets (or only order) drops a whole row on a few odd inputs; every own test is green; a neighbouring unit's gate ("nothing lost vs the floor off") goes red in CI. Instance: Unit 2C-b's under-60 re-run held R's rows as an upper bound (`rowCap`), the extra 285 s went to the row's third set first, and with the allowance the count floor could no longer force the last row past the budget (forcing bound 0), so a day of 4 became 3 (1 plan in 960 injured pinned repeats, 4 of 220 seeded random plans).
- **Root-cause shape:** the design said "sets, never an extra exercise", so the code and the test both enforced `<=` R. The intended invariant was `==` R. The mirror (fewer) was never written down, so no guard and no assertion covered it, and the uninjured grid the unit was measured on happened to contain no case.
- **Why it survives review:** reviewers check the rule as stated ("never more rows"), and the test reads like a direct transcription of it. Four review rounds approved the cap.
- **Fix pattern:** state the invariant as an equality where the design means "unchanged", and give the terminal guard the mirror condition (here the step-5 fallback to R also fires on a shorter day, `_fewerRows`). Run the NEIGHBOURING units' whole-engine gates (here the 2B day-floor gates over injured and pinned personas) before the review dispatch, not only the unit's own files.
- **Test shape:** assert `rows == R` per day over a random sweep, and mutate the guard per code path: each mutant must redden the equality assertion itself, not only a digest.
- **Regression test:** `test/contracts/session_allowance_behavioral_test.dart` (the seeded sweep, rows = R), `test/plan_generator/day_floor_gate_rep30_test.dart` (diagnose e9b3d7, CI round 1).

### 2.161 A step appended after a pass steals the headroom a LATER reader budgets from that pass's output (NEW 2026-11-15)

- **Telltale:** a new post-processing step only "adds into time that is left", every own test of the step is green, yet a downstream stage that also spends leftover time (here week 2's +1 set per row, and the day's lead that caps it) gives the original rows less than before. Instance: Unit 2D's first designs appended repeat accessories into the allocator's leftover budget; `PeriodizationEngine._weekTwoGains` rebuilds a ledger from the allocated output and grants week 2's +1 only where time is left, so the accessories would have taken the pinned rows' week-2 sets (plan review round 2, B-5), and an appended isolation could become the week-2 lead of an isolation-only or custom-only day and cap a pinned row (round 3, F1).
- **Root-cause shape:** "leftover" was defined against the producer (the allocator) only. Every consumer that reads the same output and budgets from the same pool is a second owner of that leftover.
- **Why it survives review:** each stage is correct in isolation; the conflict lives in the order of two readers of one output. Round 1 reviewed the step's own guards and missed it.
- **Fix pattern:** enumerate every reader of the output that spends from the same budget (`git grep` for the ledger type and for the output's consumers), reserve what they will take BEFORE the new step spends, and mark the new rows so those readers visit them last and never let them change a per-day choice (the lead). Prove it with a property sweep that moves the leftover across every boundary (a filler of 0-12 sets at 45 / 60 / 90 minutes, both variant paths): a single hand-picked fixture was not tight and let the "no reserve" mutant survive.
- **Test shape:** compare the downstream reader's output for the original rows with and without the new step, over a sweep, and mutate the reserve at each call site (here the 6-day and the 5-day variant separately: one fixture covered only one).
- **Regression test:** `test/contracts/repeat_minutes_behavioral_test.dart` (week 2 group), `test/plan_generator/repeat_minutes_gate_test.dart` (diagnose a7d2f4).

### 2.162 A zero-week PAIR count reads a group lost from EVERY week as an improvement (NEW 2026-11-15)

- **Telltale:** a change's measurement counts "(plan, group) pairs with a zero week" (one week at 0 while another week trains the group), and the count drops. Instance: Unit 2E's prototype p3 ran the arm swap inside every 2C-b fixpoint round. Calves pairs went 49 -> 47, but two advanced bodyweight 30-minute plans with NO arm pair had changed trajectory and lost Calves in weeks 1 and 3. A group at 0 in every week is not a pair, so the loss read as a gain.
- **Root-cause shape:** the metric measures asymmetry between weeks, not presence; removing a group everywhere makes the weeks symmetric.
- **Why it survives review:** the headline moves the right way and every own test of the change is green. The neighbouring 2C-b gate's per-plan-week "newly at 0" count caught it (143 -> 147).
- **Fix pattern:** measure every generator change with BOTH the pair count and a per-plan-week "newly at 0" check against the baseline (any group, weeks 1-3). Scope a change's reach to the plans it targets: 2E's S8 re-runs only plans with an arm pair, keeps the re-run only with fewer pairs and no group lost, and pins "changed plans == targeted plans" in its gate. Neighbouring gates pinned against seeded sweeps or a dependent unit's gate must be run BEFORE the PR (bug class 2.160). This branch's CI found two more, attributed by running each with the change's test seam off.
- **Regression test:** the 2E block of `test/plan_generator/weekly_minimum_gate_test.dart` (changed plans == arm-pair plans, newly-at-0 empty); the combined mutant E2+E3+E4 (diagnose c6a2e8).

### 2.163 A guard reads a PRECOMPUTED value whose consumer applies a stricter rule (NEW 2026-11-15)

- **Telltale:** a new guard protects "the opener" with `opener[d] ?? fallback`, while the code that later decides the real opener reads `opener[d]` only when it was ADMITTED (`lead[]`). Instance: Unit 2E's arm-swap victim guard. Outside the main world `opener[d]` is computed before allocation over every slot, so it is never null; when pass A refused it, the guard protected a row that is not in the day and left the day's real lead open as a victim (plan review round 1, seat A).
- **Root-cause shape:** two readers of one concept with different validity rules; the new reader copied the value, not the rule. The `??` fallback never fires because the precomputed value is non-null even when stale.
- **Mirror:** the guard also has to keep the consumer's answer unchanged by what the step ADDS, not only by what it removes: a compound arm row seated by the swap can outrank the lead in `openerOf`. And the mirror of THAT: the added row may be the precomputed value itself (the 2A opener pass A refused); refusing it was over-strict, found by CI's seeded sweep (plan 122).
- **Fix pattern:** compute the guard's value with the consumer's exact rule (here `lead[]`'s), and check the consumer's answer after the change (`keepsOpener`: the opener of the admitted rows minus the victim plus the new row is still the lead).
- **Regression test:** `test/contracts/arm_swap_behavioral_test.dart`, group "the opener (d48)" (the refused-opener and compound chin-up cases; mutants A1 and KO red, diagnose c6a2e8).

### 2.164 A test oracle that RESTATES a rule in its own words goes stale when the rule changes, and reports false failures beside the real ones (NEW 2026-11-15)

- **Telltale:** after a change to a band or a credit rule, a neighbouring whole-engine gate reports invariant failures ("Glutes 16 > 8 (top 8)", "session cap 8") on plans the change touched. Instance: Unit 3A lowered the Cut / Maintain weekly bands and gave 4-day Maintain the quad-first Glutes credit. The day-floor gate lib and the session-set budget gate restate the band table and the credit (by design: "test oracles restate this rule in their own words; they do not call it"), so they counted a squat's Glutes work the engine no longer credits and compared it with the old top. The same run held 8 REAL failures (days at 2 exercises, founder d65), easy to dismiss as more oracle noise.
- **Root-cause shape:** the oracle is deliberately independent of the code, so it is a second copy of the rule; the change edited one copy.
- **Fix pattern:** before a rule change, grep `test/` for every restatement of the rule (the band literals, `quadOwnsGlutes`, `_credited`, `_table`) and update each in the same commit, in its own words. Then read the remaining failures one by one: after the oracle fix, a failure that stays is real. Attribute every moved pin by re-running with the change switched off (the old pins must come back exactly) before re-pinning.
- **Regression test:** `test/helpers/day_floor_gate_lib.dart` and `test/plan_generator/session_set_budget_gate_test.dart` carry 3A's rule; `test/contracts/day_floor_behavioral_test.dart` pins d65 (diagnose 675d02).

### 2.165 A set writer that runs AFTER the allocator predates a rule the allocator now keeps, and its "OFF by default" carve-out turns into a live break at the flip (NEW 2026-11-16)

- **Telltale:** a whole-engine rule is stated as an invariant of the allocator ("no accessory above its day's lead + 1", "no exercise below 2 sets"), and a later post-pass that also writes `sets` is excused in the docs because it is switched off ("Titration and plateau's +/-1 are not re-capped (both OFF by default)"). Instance: generator step 4 measured the two ship-dark post-passes switched on over a simulated history: the titration +1 put accessories past the lead + 1 on 451 / 149 / 325 days, the -1 took the lead's set on 831 days and made 1,538 one-set rows, all invisible to every allocator gate because those gates read the allocator's output, not the final plan.
- **Root-cause shape:** the invariant was enforced where it was written (the allocator, `_weekTwoGains`), not where the plan is final. Each later writer of the same field is a second owner of the rule; an OFF flag hides the debt until the flip.
- **Why it survives review:** the carve-out is honest and recorded, and no gate exercises a feature that needs user HISTORY (the plan audit has none), so nothing measures the post-pass at all.
- **Fix pattern:** before flipping a ship-dark post-pass, grep the engine docs for every invariant later units added ("lead", "never below", "top", "cap") and every recorded carve-out, then measure the switched-on pass over a SIMULATED history (`test/plan_generator/plan_audit/history_sim_lib.dart`) on the FINAL rows, with the generator's own focus groups (at phase >= 2 `weakMuscles()` supplies them from the history) and the oracle's excuses. Give the post-pass the same rule in the same words (here R5's `current(row) <= current(lead)` and d65's trim order) rather than a weaker local guard.
- **Test shape:** a gate with four worlds (OFF, opt-in only, kill switch with opt-in, ON) whose two identity worlds prove the switches, hard zeros on the final rows, and exact positive pins so a stricter rule cannot pass silently.
- **Regression test:** `test/contracts/volume_titration_behavioral_test.dart` (step 4 group), `test/plan_generator/titration_plateau_gate_<goal>_test.dart` (three per-goal files since 2026-11-24; diagnose 7c4e2a).

### 2.166 A two-device sync suite whose helper always pulls before it pushes never reaches the conflict path (NEW 2026-11-23)

- **Telltale:** every conflict-shaped scenario passes, yet a mutant that skips the merge on a rejected put, or records the ledger from the rows on disk instead of the payload sent, also passes. Instance: OI-348 Landing 1a-ii (nutrition slot sync). The harness `Dev.sync()` is pull-then-push, so the pull always merged the other device's write first and the push never met a conflict; 9 of 28 engine and section mutants survived the 47 behavioural, re-baseline, contract and random-schedule tests (diagnose a6c4e2).
- **Root-cause shape:** the only interleavings the suite can produce are between calls; the bugs live INSIDE a call (between the read and the write of one pass: a put in flight, a delete between the rows page and the tombstones page, a pull asked for while a push holds the ticket). A random schedule over whole calls cannot produce them either.
- **Fix pattern:** give the fake remote a hook that runs another device's write (or a local edit) inside a call (`SpyRemote.beforePut`, a wrapper with `afterRows`), and write one test per such window. Also check every "it ran" assertion for a baseline: an owed-push test asserted `>= 1` while the setup had already scheduled pushes, so dropping the owed flag stayed green (now `before + 1`). A guard inside the engine masked by an identical guard in its caller is tested by driving the engine directly.
- **Regression test:** `test/sync/nutrition_slot_race_behavioral_test.dart` (9 tests: 8 of the survivors plus the restore-waits-for-re-baseline case; the 9th survivor, drop_push_owed, is closed by the tightened owed-push assertion in nutrition_slot_sync_behavioral_test.dart).

### 2.167 An RPC marks its own writes with a transaction-scoped setting, and the mark outlives the RPC (NEW 2026-11-23)

- **Telltale:** triggers that must treat "writes not made by the RPC" specially (bump a revision, mark a row legacy, write a tombstone) do nothing for a plain write that follows an RPC call in the SAME transaction. Production looks fine because each PostgREST request is its own transaction; a live-verify script, a migration back-fill, a cron function or any SQL caller that mixes both in one transaction silently skips the triggers. Instance: OI-348 Landing 1a-ii, migration 181 `nutrition_slot_put` / `_delete` set `set_config('app.nutrition_rpc','on', true)` in the body; the live verify's old-client cases after the first RPC call could never pass (B-pass seat A, diagnose a6c4e2).
- **Root-cause shape:** `set_config(name, value, true)` (= `SET LOCAL`) is scoped to the TRANSACTION, not to the function; nothing restores it when the function returns.
- **Fix pattern:** save the previous value (`v_prev := current_setting('app.x', true)`), `set_config('app.x','on',true)`, and call `set_config('app.x', coalesce(v_prev,''), true)` on the line before EVERY `RETURN`; an error needs nothing, because the (sub)transaction rollback undoes a local `set_config`. Pin "a restore before every return" by source and keep a live case that reads the marker after each return path, plus one that runs a plain write AFTER an RPC call in one transaction.
- **⚠ Do NOT use a function-level `SET app.x = 'on'`** (the B-pass's first fix): Postgres 17 REFUSES it for a non-superuser (`42501 permission denied to set parameter "app.x"`: a custom placeholder in a function's SET clause needs superuser or `GRANT SET ON PARAMETER`, which Supabase's `postgres` role cannot grant). Nothing local sees this; the 2026-11-23 apply of migration 181 failed on it (rolled back clean). Dry-run a migration with a function-level SET of any custom setting in `BEGIN … ROLLBACK` first.
- **Regression test:** `test/contracts/nutrition_slot_sync_writer_to_reader_test.dart` ('the RPC marker is set once in the body and put back before EVERY return'); live: `supabase/tests/nutrition_slot_rpc_live_verify.sql` cases C and N.

### 2.168 A test fixture with a fixed date, read through a filter relative to NOW, expires (NEW 2026-11-23)

- **Telltale:** a test that was green in its own PR's CI goes red a day later on an untouched tree, with "Expected: <Instance of 'Map'> Actual: <null>" or "Expected: true Actual: false" and no error in the log: the code ran and found nothing. Instance: `test/sync/nutrition_pull_removed_behavioral_test.dart` (Landing 1a-i, b1d2a8) fixed `created_at: 2026-11-22T07:00Z`; `pullRecentCrossChannelLogs` reads `created_at >= now - 24 h` and the stub server applies `gte`, so all three leg tests failed on 2026-11-23 (found by the 1a-ii batch run, diagnose a6c4e2).
- **Root-cause shape:** the fixture date was chosen as "today" when the test was written; the filter's window moves with the clock, the fixture does not.
- **Fix pattern:** derive every fixture time that meets a now-relative filter from `DateTime.now()` (`_at = now - 1 h`, the date from `_at`); grep a new test for literal dates whenever the code under test reads a `since`, `gte`/`gt` on a time column, or "last N hours/days".
- **Regression test:** `test/sync/nutrition_pull_removed_behavioral_test.dart` (13 green on 2026-11-23; the fixed-date version is red the same day).

### 2.169 A write-time stamp is trusted over the date sequence (NEW 2026-11-23)

- **Telltale:** a history view groups rows by a field stamped when they were written (here `schedule_*.phase`), and a group shows days from another month, or a week that lists two of its seven days, while the cloud has every row. Instance: OI-348 walk A5 part 1 (diagnose 5c8e2a): four Sunday rest rows inside a Phase 3 month still said `phase: 1`, so "Phase I" week 2 held Sun 27 and Mon 28 only.
- **Root-cause shape:** the stamp is a snapshot of state at write time; a merge that keeps one kind of row wholesale (the L1 guard keeps a local REST row, stale stamp included) leaves old stamps among fresh ones, and a grouping by stamp NUMBER ignores the dates entirely.
- **Fix pattern:** group display by the DATE sequence of the stamps (runs, with short runs of the kind the merge keeps treated as noise), and leave the strict number grouping to the monotonic counter that needs it. Never "fix" the merge to adopt the incoming stamp: its mirror (the local stamp is the fresh one) has no answer.
- **Regression test:** `test/contracts/past_phase_display_runs_behavioral_test.dart` (T1 is the walk account's 140 live rows verbatim).

### 2.170 A platform segment boundary is dropped at a wrapper (NEW 2026-11-23)

- **Telltale:** a long dictated sentence ends with only its last fragment; short phrases work. Instance: OI-348 walk A19 (diagnose 6d9f3b): "or the coming week".
- **Root-cause shape:** the plugin reports a finished segment as a separate result type (Android `ResultType.intermediate`, `finalResult == false`) and accumulates nothing; the app's wrapper mapped results to `(words, isFinal)` and dropped the type, so the consumer replaced its text with every result.
- **Fix pattern:** carry the boundary through the wrapper (compare the raw int, never a `fromValue` that throws on an unknown value inside the plugin's chain), and decide in a pure accumulator whether the recognizer is segmented (append) or cumulative (replace); report the shape with a counts-only event, because which one a device has cannot be read from source.
- **Regression test:** `test/core/speech_segment_accumulator_test.dart`, `test/core/speech_input_controller_behavioral_test.dart` group 'segment accumulation (native)'.

### 2.171 A `Notifier.build` that WATCHES the auth token but reads a raw user-scoped box anyway is rebuilt into a throw at sign-out (NEW 2026-11-24)

- **Telltale:** Crashlytics shows `Bad state: HiveUserSession not opened - cannot wrap user-scoped box "<box>"` (or `GuardedBox.empty: rawBox unavailable`) with frames `HiveService.<box>` <- `<Name>Notifier.build` <- `ProviderScheduler._performRefresh`, from a tester who signs out and into another account. Every provider's first line reads `ref.watch(authUserIdTokenProvider); // c4055a`, which looks like the guard and is not one.
- **Root-cause shape:** the watch makes Riverpod REBUILD the provider the instant the session closes; the build body then reads `HiveService.instance.<box>` (the RAW getter = `GuardedBox.rawBox`), which throws in both sign-out windows (Hive closed with the auth user still set: the empty stub's `rawBox`; both gone: `guarded_box.dart:335`). The tab screens' `isSessionTearingDown` skeleton hides the symptom for most providers; a provider with a listener that survives (the mounted Profile tab) crashes. `main.dart` routes the FlutterError to Crashlytics as FATAL, so a throwing build counts as a crash while the app stays alive.
- **Fix pattern:** use the token's VALUE: `final token = ref.watch(authUserIdTokenProvider); if (token == '<anon>') return <empty>;` before any box read (`body_measurements_provider.dart` was the existing example). Do not wrap the raw getter in a try/catch or a null-returning helper: the loud throw at `guarded_box.dart:335` exists for genuine read-before-open ordering bugs, and ~200 raw getters are also write paths.
- **Sweep by probe, not by grep:** one crash frame named one provider; a 60-line real-Hive probe over every provider of that shape (signed in -> close the session -> read, with a listener) showed ten throw, and a probe over EVERY provider (not a grep of `*provider*.dart`, which missed repository reads, `hive.<box>` aliases and providers that read only through another provider) found 35 across three windows (two of them `Provider.family` day-swap providers: a `Provider.family` is NOT an AsyncValue, its throw is uncaught) (A: Hive closed, auth set; B: both gone; C: owner and auth disagree). Keep the probe as the regression test (signed-in value, both sign-out windows, same user back in) and mutate the guard three ways (neutered, inverted, wrong empty value), confirming with `grep -c` that each applied.
- **Test seam:** a pure-VM test that opens a Hive session has no Supabase user, so the token stays `'<anon>'` and a guarded provider serves empty. Set `debugAuthUidResolverForTests = () => HiveUserSession.currentOwnerFullId` (`setUpHiveForTests` does) or the provider test reads nothing.
- **Prior incidents:** diagnose `a2d9f4` (2026-11-24, build 50, 61 events from one account-switching tester; 35 provider builds). Same family as §2.21 (user-scoped READ before session open), §2.47 (the WRITE-side sibling) and `b8e3f1` / `a7f2e1` (OBS-6), which fixed the box getter and the stuck-skeleton token but not this reader. Test `test/contracts/signed_out_provider_rebuild_behavioral_test.dart` (its completeness tripwire counts `ref.watch(authUserIdTokenProvider)` per file). Not fixed there: the closing gap, `HiveUserSession._closeAllLocked` clears the owner after the box closes (OI-526).


### 2.172 A retry of a non-idempotent command fails on its own earlier effect (NEW 2026-11-25)
- **Telltale:** a setup step fails ONCE with "already exists" (`git checkout -b`: `a branch named 'x' already exists`; `git remote add`: `remote origin already exists`) in a directory the test created seconds earlier, and passes on a rerun. The log carries a retry note just above it (`[spawn-retry] lost-status retry 1 of 1 ...`).
- **Root-cause shape:** a retry that fires when the ANSWER was lost, not when the command failed. The first attempt took effect; the second meets its result. A command that does not fail on repetition (`commit --allow-empty`) is worse: it applies twice, silently.
- **Fix pattern:** do not make the retry cleverer (it cannot know whether attempt one ran). Find the smallest unit that IS idempotent, usually the whole build of a fresh temporary fixture, and repeat that once when a retry fired inside it (`rebuildOnLostStatus` in `test/helpers/spawn.dart`, keyed on a counter the retry moves). Rebuild even when the first build "succeeded".
- **Prior incidents:** OI-528, diagnose `f2a8d6` (two CI sightings in `SyncCli.create`); the retry itself is OI-468. Test `test/contracts/spawn_retry_test.dart` group "OI-528".

### 2.173 A second renderer of a Train row copies the formatter and misses every redesign (NEW 2026-11-26)
- **Telltale:** the same entity looks different on two surfaces ("why are there two stylings for current and history"), one surface shows data the other cannot (40 exercises on one past day), and a formatter exists twice (`weekExerciseLineDetail` beside `exerciseLogDetail`).
- **Root-cause shape:** a bottom sheet / detail view built from the same rows with its own row widget, formatter and name derivation (`derivePastDayLog`); every later redesign of the main list skips it, and a data fix on the main list (name from the session log) must be re-done there.
- **Fix pattern:** one builder (`workoutDayDataFromScheduleRow`) and one renderer (`_buildCompactWeekRows`) fed by a selection provider; golden-capture the builder's output BEFORE extracting it; read the row through the main list's own visibility rule (`getScheduleForDate`) on a UTC-noon date; mutate every guard. A mutant anchored on the wrong function survives silently: grep the anchor's enclosing function.
- **Prior incidents:** `f4e1d9`, `5c8e2a`, OI-389/OI-50, OI-377; diagnose `d6e3b8`; tests `train_past_week_in_place_behavioral_test.dart`, `workout_day_data_from_row_test.dart`.

### 2.174 On web, deleting a Hive box waits for every other tab (NEW 2026-11-30)
- **Telltale:** a web-only hang or half-finished teardown that clears the moment the user closes another tab or opens a fresh one. The console shows ONE `Delete <box> from disk` line and then nothing; later errors read `HiveError: Box not found. Did you forget to call Hive.openBox()?`. One tab never reproduces it.
- **Root-cause shape:** web `Hive.deleteBoxFromDisk` is IndexedDB `deleteDatabase`, which waits until every other connection to that database closes. Hive 2.2.3 handles neither `blocked` nor `versionchange`, so the future never completes, and the delete stays queued in the browser: `openBox` of the same name in a reloaded or new tab waits behind it. Code after the delete (here: clearing the session owner, ending the Supabase session) never runs, and a caller's timeout then reports a half state.
- **Fix pattern:** on web, EMPTY instead of delete (`clear()` then `close()`, an ordinary transaction that an idle second connection does not delay). A timeout around the delete is not a fix. Then ask what unblocking exposes: each tab's Hive box is a full in-memory copy that never re-reads disk, so a second tab that survives is now a stale live session. Dropping all of it means reloading that tab. A reload keeps the route: if only the startup route initialises a client, reload the ROOT address, and check where the tab LANDS, not only that it reloaded. A listener that decides on `heldSession` must seed it from `currentSession`: the Supabase auth stream replays only its LATEST event OR error to a new listener (`supabase_common` `ReplaySubject`).
- **Reproduce it:** a two-tab run of the live app with the console set to keep its log, and a throwaway Hive harness in headless Chromium. A pure-VM test cannot see the blocking; it can only prove that the web path never asks for a delete.
- **Prior incidents:** OI-526, diagnose `9d5d5e` (reproduced on web 1.0.0+51 with two tabs). Test `test/contracts/hive_web_signout_wipe_behavioral_test.dart`. Neighbours with other causes: `b7e4c1` (onboarding shown after sign-out), `a2d9f4` (providers rebuilt at sign-out).


### 2.175 A gate reads its rules from a data file without decoding them, so the rules never fire (NEW 2026-12-01)
- **Telltale:** a gate that has never failed for its rule; or a FALSE POSITIVE on unrelated text (here `log\n` inside a TS string matched a pattern meant for `log['best_single_set_reps']`); or a warning like "invalid regex, skipped".
- **Root-cause shape:** the rules live in YAML (or JSON) and a hand parser takes the raw text between the quotes. YAML double-quoted escapes (`\\` for one backslash) are never decoded, so a regex rule needs a LITERAL backslash and cannot match its target. A fallback (`RegExp.escape` on a compile error, WARN + continue, a parser regex that only accepts one entry shape) turns every broken rule into a silent pass.
- **Fix pattern:** one shared reader for every gate that reads the rules, decoding exactly the escapes the file uses and THROWING on any other (a value with a single backslash is caught, not reinterpreted); a rule that does not compile fails the gate. Then run the decoded rules over the real tree and triage every hit (a real bug, an allowed file with a reason, a stale rule retired with a dated note). Test end to end: each sampled rule against a real sample of the code it forbids, over the REAL rule file.
- **Reproduce it:** copy the gate, decode the values, run it on the tree; count its own FAIL lines with `grep -c` (an anchored grep missed one prefixed by build-hook output).
- **Prior incidents:** diagnose `c4e9a1` (Gate 50 + Gate 8, 29 of 34 patterns dead; 8 hidden hits, one real: `d2f7b8`). Test `test/scripts/forbidden_patterns_lib_test.dart`. Neighbour: memory `feedback_verify_gate_fires_before_allowlisting` (a gate regex that never matched an alias).

### 2.176 A screen or redirect reads state that only a LATER step creates (NEW 2026-12-02, OI-545, diagnose `a5d3c8`)

- **Shape:** the reader (a redirect, a screen's `initState`) runs on a path that skips the step that makes its input true. Here `_authRedirect` read `SupabaseService.isAuthenticated`, which is false until the splash (or `ensureSupabaseReady`) starts the client; go_router takes a non-root address over `initialLocation: '/splash'`, so a web load on `/#/home` never started it and a saved sign-in read "signed out". Instances: `42a98d` (`/confirm` reached before the client started, fixed inside that screen), `b8e3f1` (a cold deep link before the Hive session opens), `b3f9a1` (`/admin`), `a5d3c8` (the general case, fixed in the router).
- **Trigger phrases:** "works at `/`, lands on sign-in at `/#/home`", "refresh on an inner screen", "a cross-tab listener never fires on that tab", "the splash never appeared".
- **Check first:** name WHO starts the thing the reader needs (grep its `initialize(` callers) and whether every entry path (initial location, deep link, refresh, hot restart, notification tap) passes through it. Do not fix one route at a time.
- **Fix shape:** make the reader ask "has anybody asked for it" with a STICKY flag (`initStarted`: a failed or hung start keeps it true), send the unstarted case through the step that starts it, and exempt routes by the ORDER of the early returns, never by a second list. NEVER key the redirect on the success flag (`isInitialized`): a failed or hung start then strands the user on the step. Clearing the failed future to allow a retry re-arms the redirect on every navigation.
- **Test the real thing:** the real redirect AND the real splash in a private `GoRouter` with the start replaced by a seam; assert the location after the FIRST frame (the step was visited) and after draining. A pure function test cannot see a strand. Mutants that matter: call moved above or below each early return, `isInitialized` for `initStarted`, non-sticky flag, a constant for the Hive-ready argument (a VM cannot un-mark Hive: pin it by source).
- **Prior incidents:** `42a98d`, `b8e3f1`, `b3f9a1`, `9d5d5e` (noted, not fixed), `a5d3c8`. Tests above.

### 2.177 A long-running async chain keeps a `ref` of a widget that unmounts mid-way (NEW 2026-12-02, OI-542, diagnose `e2f6b9`)

- **Shape:** a `ConsumerStatefulWidget` starts a chain of awaits and navigates away at a time ceiling (the splash's 12 s); the chain keeps running and its next `ref.read` throws, and a `.catchError` that only prints hides it, so every step after the first read is skipped. Instances: `c4b8d2` (an Edit Profile save that outlives its screen), `e2f6b9` (the splash's seed, sync, entitlement and phase-advance steps).
- **Trigger phrases:** "Using ref when a widget is about to or has been unmounted", "navigating anyway" followed by a deferred error, work that happens on a fast start and never on a slow one.
- **Fix shape:** capture `ProviderScope.containerOf(context, listen: false)` before the first await (legal in `initState`; the root container outlives the widget) and read through it, at the same statements and in the same order; give any helper that took a `WidgetRef` a container entry that shares ONE lock-and-bootstrap body with the old one. Keep the old `ref` path behind a kill switch (debug build only, OI-95).
- **Test:** the real widget in a private router, the slow step held past the ceiling and released after the widget unmounted, one shared call log with one line per CALL (a provider-build count cannot tell two reads of the same provider apart). Release the hold before the scope is disposed. Neutralise the awaited real Hive writes of the tail in the harness (a continuation landing in the fake zone hangs the next close).
- **Prior incidents:** `c4b8d2`, `e2f6b9`. Tests above.

### 2.178 A teardown closes the resource first and clears the "who owns it" state last, so every reader in between sees "owner set, resource gone" (NEW 2026-12-02, OI-526 gap 1, diagnose `c4e7a9`)
- **Telltale:** a burst of `HiveError: Box not found` (or the same class) from providers, restore writers and `MigratedKey` reads around a sign-out, while the state that says "this user's session is open" (`currentOwnerFullId`, the listenable, the auth token) still says yes. A guard written for the AFTER state (`'<anon>'` token, null owner) never fires in the window. Test shape that hid it: `signed_out_provider_rebuild_behavioral_test.dart` cleared its error list after the switch, so the window was invisible.
- **Root-cause shape:** `_deleteAllFilesForCurrentUserLocked` closed or deleted the 7 boxes in a loop and cleared the owner and the listenable only after it. Every reader keyed on the owner (the 35 token-guarded providers, `ensureOpenedForCurrentSession`'s fast path, `MigratedKey`, the router's session gate) saw a live session over closing boxes. The obvious fix (clear first) has its own readers: with the owner null and the auth user still live, `wrapUserScopedBox` wraps the real closing box through its auto-open fallback, `MigratedKey.write` falls to the shared `configBox`, `ensureOpenedForCurrentSession` reopens the session, and the router gate sends the user to `/restoring`. Each needs the new "wipe running" term.
- **Fix pattern:** clear the owner BEFORE the first close, mark the wipe with a flag lowered in a `finally`, then name EVERY reader of the owner/flag pair and give each its term; make the flag public (production readers) and the hooks testable (a hook at the top of each iteration, OUTSIDE the per-box try, to pause the loop and to prove the `finally`; a second hook INSIDE the try to prove the per-box catch). Do not reorder a path whose other readers already serve empty by a different guard (the account-swap `_closeAllLocked`: auth uid != owner), and say so.
- **Test:** pause the real loop inside the held lock and read through each reader at every step (a box still open is the discriminating case: closed ones take the null-owner serve-empty path in both orders); every probe must assert it RAN (an unwired hook turns every probe test vacuously green); a mutant that clears only the hash, only the full id, or only the listenable.
- **Prior incidents:** `a2d9f4` (the same window for `signOut()` through `closeAll`), `9d5d5e` (made the window long on web), `b7e4c1`. Tests `session_wipe_owner_first_behavioral_test.dart`, `hive_session_same_owner_repair_behavioral_test.dart`.

### 2.179 A fix applied at ONE trigger or ONE file of a class, while its siblings stay unguarded (NEW 2026-12-02, OI-540, diagnose `d5f1c8`; recurrence of 2.37 and of the rollover-trigger class)
- **Telltale:** a console line on web after a sign-out and tab refocus: `refillIfNewWeek failed (non-fatal)` / `streak reckon failed (non-fatal)` (`HiveUserSession not opened`) and `Crashlytics clear failed` (a TypeError). The same class was "fixed" before: b2e9d3 guarded Crashlytics in `main.dart` only, and dc52a4 / a2d9f4 guarded the rollover at the splash and at `signOut()` only.
- **Root-cause shape:** the class has N entry points (five `FirebaseCrashlytics.instance` uses outside `main.dart`; resume, midnight timer, cold launch and post-restore all reach `_doRolloverWithRef`); a fix lands where the symptom was seen and a hand-written pin guards that one site. The unguarded siblings fire later, in a state nobody tested (signed out; on web). Two instances of the SAME class in one OI (platform SDK, rollover without a session).
- **Fix pattern:** put the guard at the CONVERGENCE point of the triggers (the first line of `_doRolloverWithRef`, not at each trigger), and for a platform-only SDK ONE predicate (`crashlyticsAvailable`) that every site calls with no arguments of its own. Then DERIVE the sweep from the tree (every use of the symbol outside the init file needs the token within a measured window, the count of sites, and the set of files importing the package) so a new use fails by itself; never hand-list sites.
- **Test:** the gated path as an awaitable seam (the resume handler does not await its work, so an absence assertion after a fixed delay can pass by timing); set the stale state AFTER the init that would overwrite it (`init()` stores today's date, so clearing before it makes the gated path return early and the test pass with the guard deleted); assert NO telemetry of any reason (a reason filter misses the legs the guard also skips).
- **Prior incidents:** `b2e9d3` (Crashlytics, main.dart only), `dc52a4` (splash only), `a2d9f4` (signed-out provider rebuild), `b7e3f1`, `e7b3c5`. Tests `day_rollover_no_session_behavioral_test.dart`, `crashlytics_guard_test.dart`.

### 2.180 A bounded wait ABANDONS a destructive continuation, it does not cancel it (NEW 2026-12-02, OI-526 gap 2 / OI-208, diagnose `a8d3f5`; the sibling of 2.65)
- **Telltale:** `Future.timeout(...)` (or a UI ceiling) around a multi-step teardown whose steps destroy shared state; the caller moves on at the ceiling and the user acts again (signs in), while the abandoned future is still running its remaining steps against the NEW state. The log shows `Box not found` / a signed-in user suddenly signed out right after a slow sign-out.
- **Root-cause shape:** the steps read "the current session" at the moment they run (owner at lock time, `currentSession`, the bound device identity), not the session the teardown was asked to tear down. Same class as 2.44 (in-flight op plus account swap) one level up: the in-flight op is the teardown itself.
- **Fix pattern:** capture what the teardown is for at its START (before any await), and ask a pure, total, fail-open decision before EACH destructive step, with live values. Count the events that mean "someone else owns the state now" with TWO counters (new sign-ins from the auth stream, new sessions opened), because neither alone is right: a new session can open with no sign-in event seen, a same-user re-sign-in moves no generation, and a bare generation change is also the departing user's own first open. Skip only the superseded step. Put the check INSIDE the lock the step waits for.
- **Test:** drive the REAL entry point (`AuthNotifier.signOut()`) with real storage; hold the lock with a second user's open and let the sign-in land only AFTER the step queued (a pre-lock check alone passes); every row of the state space as a named row of a pure truth table; observe effects (rows kept, session kept, identity unbind recorded), not only a trace. MUTATE every term of every decision: eight of 44 mutants survived the first pass (a not-null term, a whole term, a departing-identity term, two redundant pre-checks, an unreachable catch, two wrong-decision-per-step), each needed its own row, test or a stated pin.
- **Prior incidents:** `c4e7a9` (the wipe window), `9d5d5e` (web wipe blocked), `d4a8f6` (unbind on timeout), `a2d9f4`, 2.65 (OI-208). Tests `auth_session_epoch_test.dart`, `signout_late_teardown_gate_behavioral_test.dart`.

### 2.181 An "awaited" loop that never yields: a fingerprint skip completes on a microtask, so a long, mostly-unchanged history runs as ONE block on the UI isolate (NEW 2026-12-03, OI-538 4e-i-b1, diagnose `4e1b1a`)
- **Telltale:** a UI hitch (a frozen frame, a missed tap) during a background sync on a device with a long history, while every row of the pass is skipped as unchanged; the code "awaits" each row, so it reads as cooperative.
- **Root-cause shape:** `await` on a Future that completes without real I/O (`SyncSkipIndex.pushIfChanged` returning on a fingerprint match) resumes on a microtask, which runs before any timer or frame; 2,000 skipped rows ran as one ~200 ms block (pre-existing, kill switch OFF too). A cost claim measured on the block a change ADDED (the snapshot plus the rule, 15 ms) hides the loop it sits in.
- **Fix pattern:** yield to the event loop on a real timer (`Future<void>.delayed(Duration.zero)`) every N rows and inside any pure pass over the whole history (between groups AND every K rows inside one, so one dominant group cannot defeat it); after every new await before a box read, re-check the owner (a user change during the yield closes the boxes); keep the kill-switch path byte-identical (no yield there) and say so.
- **Test:** measure the WHOLE pass as the longest gap a `Timer.periodic(1 ms)` sees, in the common shape and the skewed one (one name); pin the exact cadence with timers scheduled at named rows (a yield at index 25 and 50, none between); a microtask-only pause mutant must redden the timer canary.
- **Prior incidents:** none recorded before this; memory `feedback_measure_ui_cost_as_whole_pass_timer_gap.md`. Tests `test/sync/exlog_push_pr_flag_behavioral_test.dart` (rows 24, 24b, 24c), `test/train/exercise_pr_flags_test.dart`.
### 2.182 A device-wide box holds an ACCOUNT's row: enumerate every writer into the shared box, filter at the one reader (NEW 2026-12-03, OI-557 / OI-212, diagnose `a59977`; recurrence-adjacent to 2.3 and 2.7)
- **Telltale:** user B finds, lists or logs user A's custom food or exercise on one device; or a food restored from the cloud is not searchable. A Hive box that is NOT user-scoped and NOT cleared at sign-out (`foodBox`, `exerciseBox`, `migrationBox`) receives a row carrying `user_id` or `is_custom`.
- **Root-cause shape:** the same row is written into a per-user box AND a shared box, and the reader of the shared box cannot tell library rows from account rows. The author names ONE writer (`addCustomFood`); the mirror probe finds two more (the community pull's food leg into `foodBox`, its exercise leg into `exerciseBox`). A claim that "the pull reads every user's rows" was false (RLS is own-only on both tables, checked live), which changed what the fix could safely do. The reader of the per-user box was missing too (the search read only the shared one), which made the restored food unfindable.
- **Fix pattern:** grep EVERY `<box>.put(` into the shared box before writing the plan; stop writing the copy; ONE reader-side predicate (`FoodRepository.isAccountOwnedRow`: `is_custom == true` or a `user_id`; assert the bundled asset has neither); a permanent filter in every reader plus a one-shot delete behind a `migrationBox` flag as hygiene only; read the user's own rows through the GUARDED per-user box (total: a throwing box state is an empty list, a bad row is skipped). When one leg's edit would lift the batch to a higher blast-radius tier, split it out as its own tracked OI naming every leg, and never claim "no cross-account copy remains" while a leg is open.
- **Test:** real Hive, two accounts on one device (`HiveUserSession.closeAll` / `openForUser`), the REAL writer, every reader (`search`, `getAll`, `getByCategory`, `getCategories`, `getIndianFoods`, `getById`); pin the predicate's shapes (`user_id: null`, `''`, `is_custom: 'true'`) and the mirror (a shared row with neither key stays visible); mutate each term, the own-first order, the limit, the tie rule and the delete's reach.
- **Prior incidents:** 2.3 (cross-account cache race), 2.7 (Auto-Backup leak). Tests `test/contracts/food_search_own_foods_writer_to_reader_test.dart`, `food_box_own_copies_removal_behavioral_test.dart`. Second instance, the pull (OI-568, diagnose `ac8d4a`, 2026-12-03): the writer was REMOVED rather than filtered, because 25 sites read `exerciseBox` as one shared pool and own-only RLS meant the pull fetched nothing the user did not already hold; the delete predicate must key on the row's shape (`source == 'community'` AND `user_id`), never `source` alone (a community row with no `user_id` is shared data: four seed tests pin it) and never the name; the shared box has no reader filter here, so an old-build tab that re-writes a row after the one-shot delete is a stated residual. Test `test/contracts/community_pull_own_rows_behavioral_test.dart`, `community_pulled_copies_removal_behavioral_test.dart`.

### 2.183 Two writers spell one entity differently and the cloud keys on the spelling: fix the writer, never tombstone the old spelling from a device (NEW 2026-12-03, OI-567 / OI-538 4e-i-b2b, diagnose `b2b6c1`)
- **Telltale:** two live cloud rows for one exercise on one day ("Bench Press" and "bench press"); a restore picks one of them; an exact-name reader (progression, e1RM) misses a session the user logged through another surface. The Hive key is case-insensitive, so the device shows ONE row and the twin is invisible locally.
- **Root-cause shape:** the writer stores the CALLER's text (`logExercise` `'exercise_name': exerciseName`) and the push uses it as the cloud natural key; callers disagree on spelling (Train = the library name, the coach draft = the model's text), so each re-log renames the row and pushes a new key while the old row stays live (the single-live trigger is per EXACT key).
- **Fix pattern:** decide the spelling at the WRITER from one source of truth (the library / the user's custom rows, equal under the identity key, raw; ambiguous or unknown keeps the caller's). Do NOT delete the old spelling from the device: the cloud key is a spelling every device writes and `completed_at` is a write time, not a pusher stamp, so no cutoff a device computes limits the delete to its own rows (five plan rounds each found a cross-device loss: a sticky name froze exact-name readers; a rename tombstone took another device's later push with an older write time). Do not make unknown names sticky either: a plan can hold a retired library name.
- **Test:** real Hive through `logExercise`: coach-draft spelling then Train spelling -> one row with the library name; an exact-name reader (`buildE1rmByDate`) finds the coach log under the plan's name; the name sources' shapes (custom `type` and key prefix, a custom FOOD, a community row, two spellings); closed boxes asserted closed; the switch OFF byte-identical; mutate the equality, the ambiguity guard, the raw return and each source filter.
- **Prior incidents:** OI-567 item 2 (named at 4e-i-b1, `4e1b1a`, which made only the PR FLAG agree across twins). Memory `feedback_remove_mechanism_when_rounds_chase_its_symptoms.md` (the 2026-12-03 instance). Tests `test/core/canonical_exercise_spelling_test.dart`, `test/contracts/exlog_canonical_name_behavioral_test.dart`.

### 2.184 An "event" reader recomputes a record with its own rule, or compares on a field that is null for the common case (NEW 2026-12-03, OI-538 4e-i-b3-i, diagnose `b3e1a7`)
- **Telltale:** a banner announces a record the day already had (a second same-day session, or after a coach log); a badge counts only weight records; a "same unit?" guard never fires for kg vs reps.
- **Root-cause shape:** a reader that answers "did THIS session raise a record" kept its own derivation (maps over rows not dated today) instead of the app's one rule, so it ignored rows that share the session's key (the writer merges a day's sessions into one row). The plan's first fix keyed a unit comparison on `statedUnit`, which the value function sets only for cardio and distance, so the guard was dead for every other type; two independent review seats found it.
- **Fix pattern:** derive the event from the one rule read twice (a snapshot before the writes, one after) and compare per the rule's own grouping (name key, day), not per write key; compare on the field that is always set (`unit`, the effective unit), never on an optional "stated" variant; skip a line the shared formatter cannot print.
- **Test:** pure cases on hand-built before/after maps (a day already at the value, raised, a twin key, mixed units, a non-printable value) plus end to end through the completion (two same-day sessions, a scan that throws on each call, an owner switch between the saves and the after-scan); mutate the per-key lookup, the comparison operator, the unit field and each guard.
- **Prior incidents:** 4e2a1d (b2a-i moved the receipt and Train rows to the rule and stated the banner until b3). Tests `test/train/finish_pr_lines_test.dart`, `test/contracts/finish_pr_banner_one_rule_behavioral_test.dart`.

### 2.185 A second writer of ONE row identity, and a local default pushed over a server-owned column (NEW 2026-12-03, programme step 4a, plan `docs/plans/custom-food-manage.md`; recurrence-adjacent to 2.1 and 2.100)
- **Telltale:** a food (or any row whose id is derived from its name) disappears from a list after a rename plus a create of the old name; a cloud row's `approved` flips back to false after an edit; a food restored from the cloud shows up in another feature's list (the coach was told a restored food was a custom EXERCISE).
- **Root-cause shape:** (1) the id is a v5 of the NAME, so a rename that keeps the id (right: a stable cloud identity) makes a later create of the old name collide with it; the readers collapse keys of one id to the newest row, so one food hides the other, and a delete or upsert hits both. (2) The push projection sent a LOCAL default (`approved: false`, written at create and never read back from the cloud, whose trigger owns the transition) on every changed row; an edit made the row reachable and overwrote a cloud `true`. (3) One writer of a row shape stamps a `type` (the exercise restore) and its sibling does not (the food restore), so a reader that accepts `type == null` takes the sibling's row.
- **Fix pattern:** one writer for create AND edit with ONE lock (a per-id lock lets a rename race a create of the old name); mint the id with a held-id check (v5 unless another food holds it under a different name, then v4); the edit takes the id from the STORED row, never from a repository-injected key suffix (an id-less row shows a millisecond string that fails a uuid column), and is written to the sorted-last key of the id (the reader's collapse takes the later key on a created_at tie) before the older keys are removed; never push a local default over a server-owned column (send `approved` only when true); stamp the same `type` in both restores and select by key prefix in the readers.
- **Test:** real Hive, the real writer and repository; rename then create the old name (both survive, ids differ); an id-less row edited (id minted, never the suffix); several keys of one id (the edit lands on the sorted-last key, `created_at` of the winner); a stub server that records the upsert body (no `approved: false`); restore after a rename (no second key); the coach snapshot with a restored untyped food. Mutate each term (30 mutants, diagnose `d3b7e1`).
- **Prior incidents:** 2.1 (writer/reader drift), 2.100 (an upsert body that carries NULL for a column the device does not hold), 2.182 (the same family of one-row-two-boxes). Tests `test/contracts/custom_food_edit_behavioral_test.dart`, `test/sync/custom_food_edit_sync_test.dart`, `test/contracts/coach_snapshot_custom_food_not_exercise_test.dart`, `test/widgets/custom_food_edit_sheet_test.dart`.

- **Recurrence (step 4c, 2026-12-05, diagnose `a2d7c5`, plan `docs/plans/custom-food-lock.md`):** the other half of the same `approved` column. 4a stopped the device from OVERWRITING the server-owned flag; 4c is the device never LEARNING it (the restore skipped a held id, so the cloud `true` never arrived and nothing refused an edit or a delete of the row other users read), plus the server approving a food it should not (the trigger had no `submitted_to_db`, value or unit test). **Fix pattern:** the restore hands the cloud value to the ONE writer (`adoptCloudApprovedFoods`, under its lock, re-reading inside it, ONLY that field), the writer refuses over ANY key before anything is written, the push stops sending the column at all (a local `true` re-asserted on every push), and the trigger's UPDATE gains the server twin of the promotion rule. **Traps found by review and mutation:** an adoption that takes the lock is NOT proven by a parked delete of the SAME id (the queued id is skipped, so the no-lock mutant stays green: park a delete of ANOTHER food); a refusal placed after the duplicate-name loop answers the wrong code; `ownerChangedSince` and the Hive owner are both needed and each needs its own test (the test harness makes them agree); a migration with `security definer` in its text is catastrophic by CONTENT, not by name (own branch, Hermes record). Tests `test/contracts/custom_food_lock_behavioral_test.dart`, `test/sync/custom_food_lock_sync_test.dart`, `test/widgets/custom_food_lock_sheet_test.dart`, `test/sql/custom_food_approve_guard_local.sh`.

### 2.186 A second actor judging a writer's half-finished delete (NEW 2026-12-03, programme step 4b, plan `docs/plans/custom-food-delete.md`; recurrence-adjacent to 2.44 and 2.185)
- **Telltale:** a delete that "does not stick" (the food returns at the next restore) or deletes a food the user kept; a cloud DELETE sent for a food the user re-created a moment later; a sync pass that never finishes after one request hangs; a pass for the NEW account running behind the old account's ticket.
- **Root-cause shape:** a delete that is queued FIRST (so a crash loses nothing) leaves a window in which the queue entry exists while the original rows are still there. A drain that judges that state itself ("entry plus a present row = a re-create, so drop the entry") silently loses the delete of a half-done delete; one that compares two clocks (a local-time string against a UTC one) misjudges a restored row. Around it: a create of the same name mints the SAME v5 id, so it must cancel the entry BEFORE its put and the cancel must not swallow its error; a request in flight when the user deletes lands after the DELETE unless the pass is single flight; a hung request holds the single-flight slot unless every request is bounded; a ticket that waited across an account swap runs as the new account unless the user is captured before the ticket and compared after it; the id sent to the cloud must come from the STORED row (a key-suffix id raises 22P02).
- **Fix pattern:** ONE judge under the WRITER's lock (`settleQueuedCustomFoodDelete`), classifying each local key by the KEY alone (a writer-minted `custom_food_<digits>` with digits >= `deleted_at_ms` is a re-create; every other key a remainder); synchronous pre-send checks (owner, entry still queued, no key holds the id), the sink guards of the exlog drain after the await, the drained id added BEFORE the entry leaves the queue (a restore must never see an empty queue and an empty set), remove by the (id, time) pair, cancel by id when the key removal fails; `SerialSlot` single flight with release in `finally` (the early return included) and the failure report after the release; every request under `.timeout`.
- **Test:** real Hive + the paging stub; a writer parked between its queue step and its key removal (the drain sends nothing and touches no key until it lets go), a crash remainder healed by the next pass, a create landing between the settle and the send and during the DELETE's await, two overlapping passes (one request on the wire), a hung upsert / DELETE / settle / report (the slot frees), a ticket waiting across an account swap, the restore skipping a queued and a drained id (also one drained DURING the loop). Mutate the cancel, the sink guards and the release: each reddens a named test.
- **Prior incidents:** 2.44 (an in-flight async op + an account swap writes at the sink), 2.185 (one writer for one row identity), the exercise-log and template delete queues (`PendingExlogDeletes`, `PendingTemplateDeletes`), which the drain follows. Tests `test/contracts/custom_food_delete_behavioral_test.dart`, `test/sync/custom_food_delete_sync_test.dart`, `test/widgets/custom_food_delete_sheet_test.dart`. Diagnose `b3c7d4`.

### 2.187 Two Hive writes started together so a second call sees the first, but the dependent one commits after the first FAILED (NEW 2026-12-04, programme step 5b, plan `docs/plans/move-meal-item.md`; caught by plan review round 3, never shipped)
- **Telltale:** a move that is "put the new key, then delete the old key" is changed to start both without awaiting between them (to make a second un-awaited call see the first call's effect); a failed put (an un-encodable value, a disk error) now leaves the new key absent AND the old key deleted, so the row is gone.
- **Root-cause shape:** Hive applies each write's keystore change synchronously, then serialises the disk writes (`ReadWriteSync.syncWrite`). The chain continues after a failed task and `cancelTransaction` reverts only the failed write, so the dependent DELETE already applied in memory still commits. `await put; await delete` never issues the delete after a failed put.
- **Fix pattern:** keep the awaited order and close the double-invocation race with a synchronous in-flight claim on the singleton (add before the first await, remove in a `finally`, return `WriteResult.invalid('move_in_progress')` on a second call). Where BOTH keys must change atomically, one `putAll` (new row first: a torn disk write can leave the food in both places, never in neither).
- **Test:** a failing put injected AFTER Hive began its transaction (an un-encodable `Object()` in the map, via the writer's frame seam or `macroUpdates`): both keys equal their pre-images and the claim is released (`test/contracts/move_meal_item_behavioral_test.dart` T6(b)(c)(d)); mutants "sequential puts" and "put and delete started together" both redden.
- **Prior incidents:** 2.54 (a mutation test that passes in both arms), the OI-493 first-free-key rule (choose the key and put with no `await` between). Memory `feedback_remove_mechanism_when_rounds_chase_its_symptoms.md`.

### 2.188 A blank folded to 0 where "unknown" is a real value, and an omitted key in a merge-upsert that cannot clear a column (NEW 2026-12-03, programme step 6a, plan `docs/plans/custom-food-values.md`; recurrence-adjacent to 2.100, 2.40 and 2.185)
- **Telltale:** day totals under-count and nothing says "unknown": a food added with only name and calories shows `0 g` protein everywhere; a value blanked on one device is back after a restore on another; a "per 100 g" form read as "per serving" (a typed `120` for a 150 g bowl stored as 120 per 100 g).
- **Root-cause shape:** (1) the sheet parsed every blank with `tryParse(...) ?? 0`, so "I do not know" and "zero" were one stored value; (2) once a null is allowed, a projection written as `if (src[k] != null) 'k': ...` OMITS it, and a PostgREST merge-duplicates upsert updates only the columns it is given, so the old cloud value survives a blank; (3) a form that shows a derived number (per serving) and converts back from the SHOWN text drifts the stored value on every no-op save, which a content-change rule then reads as an edit (a shared food withdrawn from review).
- **Fix pattern:** unknown is `null`, kept as a PRESENT key through the writer and the projection (`containsKey`, not `!= null`); the shown text is derived from the stored value and a field the user did not touch keeps the STORED value (a SEED text, not a sticky flag: typing and deleting stays clean); validate the divisor BEFORE dividing and throw on a bad weight or an infinite pasted number; one pure rule for "known" (`customFoodValueKnown`, the diet chart's `macro()` test) shared by the Search row, the diet chart exclusion and the share rule; the old shape stays reachable behind ONE switch read in the writer and the projection only.
- **Test:** the second push after blanking a known value carries the key with a null (and a legacy row lacking the key still omits it); the pushed body served back to a new device restores the null; an untouched save of a food stored at 33.37 per 100 g (shown 50.1 at 150 g) keeps 33.37 and stays shared; a weight-only edit keeps the density; a seed retyped through the real input formatter stays clean (`test/sync/custom_food_values_sync_test.dart`, `test/widgets/custom_food_values_sheet_test.dart`, `test/contracts/custom_food_values_behavioral_test.dart`).
- **Prior incidents:** 2.100 (an upsert body that carries NULL for a column the device does not hold: the mirror, here the omitted key), 2.40 (a fabricated default persisted where another path reads it), 2.185 (one writer for one row identity), `e4a1b7` / `d8a2f6` (a sparse map written whole deletes what it omits).

### 2.189 A fixed unit assumed where the data has two, and a client that pushes a key before its column exists (NEW 2026-12-04, programme step 6b, plan `docs/plans/custom-food-unit.md`; recurrence-adjacent to 2.188, 2.40 and `feedback_live_change_then_merge_ordering.md`)
- **Telltale:** a coffee typed as 250 reads "250 g" in the sheet, the diet chart's off-step text ("205 g") and the entry tile; a food edited from ml back to g keeps its ml in the cloud after a sync; a client build pushes a new key and every row fails with PGRST204 (the column is not there yet).
- **Root-cause shape:** (1) a label, a field suffix, an error string and a fallback string all hard-coded `g`, while the library rows already carried `weight_unit: "ml"` for 145 liquids; an own food had no way to say it; (2) a merge-duplicates upsert updates only the columns it is sent, so a writer that OMITS the unit for a g food can never clear a cloud `'ml'`; (3) a decision (share, content changed) evaluated on the keyless field map, not on the row that will be written, disagrees with the stored unit under the kill switch; (4) a client that sends the new key merges before the live column exists.
- **Fix pattern:** the food carries the unit (`'g'` or `'ml'`, absent reads as grams); the WRITER states it on every create and edit; the push sends it only when exactly `'g'` or `'ml'` (a stray string would hit the CHECK and fail the row on every pass); decisions run on `{...winning, ...fields}`; a food whose unit a downstream reader (review list, promotion) does not carry is not shareable (step 6e: the review list now carries it, so ml is shareable; only an ml row whose unit would not reach the cloud, the engaged-switch edit, stays unshared, `unitSent`; promotion still skips ml until the library has the column); the unit changes labels and what is saved only, never a number (1 ml = 1 g, no density); the column is applied BEFORE the client merges (the apply commit is first on the branch, `expectWritesMatchLiveSchema` checks bodies against `backups/live_schema_columns.json`).
- **Test:** the second push after an ml-to-g edit carries an explicit `g`; a legacy keyless row sends no key; a stray `oz` / `ML` / `''` / `7` is not sent; an engaged-switch edit that asks to share a stored ml food is not shared; the Grams view prints "250 ml (1 serving)" for a writer-created ml food (`test/contracts/custom_food_unit_behavioral_test.dart`, `test/sync/custom_food_unit_sync_test.dart`, `test/widgets/custom_food_unit_sheet_test.dart`, `test/sql/custom_food_weight_unit_local.sh`).
- **Second instance, the library and the coach (programme step 6e part 2b, diagnose `e6b1f4`):** the unit was decided by FIVE inline `weight_unit == 'ml'` comparisons (two app, two server, one in the promotion copy) and the library table had no column, so a drink promoted or suggested read as grams. Fix pattern: ONE rule per side (`customFoodServingUnit`, `servingUnitOf`) with one fixture both read and a source pin that no second comparison exists; a column added to a table whose rows a function inserts is carried by a conditional spread, so a gram food's insert stays byte-identical and a rollback of the column cannot break it. A source grep is defeatable (a variable, an alias): the pins also run the rule over the fixture.
- **Prior incidents:** 2.188 (an omitted key in a merge-upsert cannot clear a column: here the writer therefore always states the unit), 2.40 (a fabricated default persisted where another path reads it: the cloud column has NO default), `feedback_live_change_then_merge_ordering.md`.

### 2.190 A marker stored where a sanitiser or a field-by-field copier drops it, and a prefill rewritten as if the user had typed it (NEW 2026-12-05, programme step 6d-i, plan `docs/plans/custom-food-logged-unknown.md`; recurrence-adjacent to 2.188 and 2.187)
- **Telltale:** an entry logged from a food with an unknown protein reads a plain 0 again after it is moved to another slot, split, deleted and undone, saved as a template and relogged, or edited; a meal whose stored protein is 12.6 shows 12 in the Edit Macros sheet and a Save that touched only calories rewrites protein to 12; an unknown value shows the number 0 as if it were known.
- **Root-cause shape:** (1) the one sanitiser every logged row passes through (`clampMealPayloadValues`) rewrites null and non-number values of the five numeric keys, so "unknown" cannot live in the values themselves and must be a SEPARATE marker; (2) every whole-row copier rebuilds the row field by field (`FoodItem.fromMap`, `relogItem`, `splitMealRows`, the append and edit paths), so a new key survives only where each copier names it; (3) a sheet that PREFILLS a rounded number and sends every field on Save turns the prefill into a statement.
- **Fix pattern:** the marker is two lists, `unknown_fields` on the entry and `unknown` on each item, present ONLY when non-empty (every other row byte-identical), set by ONE function (`entryUnknownOf`, the union of the items) and removed, never left stale, when empty (`withEntryUnknown`); every copier names it (a split gives each row what ITS items remember; append and edit union with what the entry already held); the sheet decides what the user STATED by comparing each field's text to the text it was prefilled with (`typedFields`), omits an untouched unknown field from the update, and a typed value, 0 included, clears only the ENTRY key (the items keep theirs: the per-food split of a stated total is unknowable); a caller's updates map can never forge the marker.
- **Test:** `test/contracts/logged_unknown_behavioral_test.dart` (own-food log, delete then undo, template relog, split both ways, append and edit union, the three Edit Macros routes, the forged-key refusal, the switch), `test/contracts/logged_unknown_rules_test.dart`, `test/widgets/edit_macros_unknown_test.dart`.
- **Prior incidents:** 2.188 (a blank folded to 0 where unknown is a real value: this is the same value one layer down, in the logged entry), 2.187 (a claim on one writer must be mirrored on every writer: here the marker on every copier), 2.40 (a fabricated default persisted where another path reads it).
- **Second instance, the sync path (step 6d-ii, plan `docs/plans/custom-food-slot-carry.md`, diagnose `5d8e2a`):** the slot sync built each cloud entry and item from a FIXED key set (`NslotEngine.buildPayload`) and rebuilt each local row from a fixed set (`NslotCloudRow.toLocalEntries` / `_localItem`), so the marker reached no other device and a take-cloud rewrote the originating device's own row without it; the signature ignored it, so a marker-only change was never pushed. Fix: ONE constant per cloud key used by both sides (`u`, `ui`), a faithful round trip (no copy rule: a v2 draft that copied the entry set into every item mislabelled a known food and left two devices disagreeing about which items were unknown), BOTH sets signed and normalised inside the signature, every unmarked payload and signature byte-identical. Three traps found by review: an unsigned set can never be delivered or reconciled (an equal signature never exchanges rows); a position-aligned list must be per ENTRY (the RPC's `item_index` is slot-global); and a switch read only on the payload side loses the marker on a pull. A fourth trap came from the MUTATION run, not from review: a two-entry shuffled-slot test written to catch an index taken over the whole slot passed under that very mutant because only ONE of its two entries carried a marker and that entry sorted first in every slot, where the slot-global and the per-entry index coincide; marking BOTH entries made whichever sorts second start at a non-zero index. When a test is written for a position or ordering mutant, check that the fixture puts the discriminating element where the mutant and the correct code DIFFER, not where they agree. Test: `test/sync/nutrition_slot_unknown_marker_test.dart`.
- **Third instance, the READER (step 6d-iii, plan `docs/plans/coach-unknown-marker.md`, diagnose `c3f7d1`):** the AI Coach's `meals_today` rows were built from four totals, so a meal with a blank protein reached the prompt as a measured 0 (and the coach could say "no protein") while every screen showed it as unknown. Fix: `_getMealsToday` adds `unknown_fields` (the ENTRY set, through the one normaliser, only when non-empty; never the items: a stated total clears the entry key on purpose) and one manual sentence (`PARITY_MANUAL_NEW.unknownValues`, a parity pair with an empty OFF text) says the number counts only the foods with a known value. Two test traps recorded: a Hive box iterates in KEY order, so "a row after a marked one" must be built from the SAME name and quantity (keys `base`, `base_2`, `base_3`) and its order asserted; and a key-set check of the day against ITSELF before and after seeding passes a mutant that adds the key to both (M5 survived once; use an absolute literal set). Test `test/contracts/coach_meals_today_unknown_marker_test.dart`.

### 2.191 A key the model can type reaches storage because the reader trusts the reply's shape (NEW 2026-12-05, programme step 7, plan `docs/plans/saved-food-values.md`, diagnose `e7b3d2`; sibling of 2.190 and 2.50)
- **Telltale:** an AI-parsed meal item stores another amount, another unit or an unknown marker than the saved food it names: `quantity_g`, `unknown` or `saved_food_id` appear on an item the server never resolved, or the coach card total (stored as an override) is the model's guess while the item rows show the saved values.
- **Root-cause shape:** (1) the reply of a model is user-influenced text (a typed meal name can ask for any key), so a key the CLIENT treats as server truth must have exactly one producer and every other copy must be removed; (2) a number the model also states (the four coach totals) goes stale the moment an item is replaced, and the client stores it as an override; (3) a persisted unit or amount with no reader is a write nobody checks (round 1 and 2 found none, so none is stored).
- **Fix pattern:** one server resolver (`_shared/saved_foods.ts` `resolveSavedFoodItems`) is the ONLY producer of `saved_food_id`, `quantity_g` and `unknown` and strips every stray key (and `saved_ref`, `amount`, `amount_unit`) from EVERY item when candidates exist; the model gets short refs, never the uuid; the coach totals are recomputed from the final items when something resolved; the client accepts the two keys only when `saved_food_id` is a non-empty string (`savedFoodExtrasOf`); the lookup is opt-in per request (strict `true`) and fail-open.
- **Test:** `supabase/functions/_shared/saved_foods_test.ts`, `food_parser_saved_foods_test.ts`, `test/contracts/saved_food_values_behavioral_test.dart` (a stray `quantity_g` without `saved_food_id` is ignored, end to end through a real `nlog_` row), `saved_food_item_rules_test.dart`, `saved_food_parity_test.dart`.
- **Prior incidents:** 2.190 (a marker a copier drops), 2.50 (an assertion on a response whose author is not the code under test), 2.35 (a client trusting a server-looking field).

### 2.192 An owner-column guard that does not hold for every route that can change the owner (NEW 2026-12-06, OI-624, plan `docs/plans/community-vote-integrity.md`, diagnose `02f70d`; siblings 2.38, 2.22, 2.47)
- **Telltale:** a rule "a voter cannot be the owner" (or any comparison of the caller with an owner column) is green in its own tests, yet one account still gets its own vote counted: it voted on a uuid BEFORE the item row existed (no row, nothing to compare), it deleted its own parent row (`public.users`, policy `users_delete_own`) so every ON DELETE SET NULL foreign key turned the owner and the reviewer into NULL (a NULL never equals anything and never collides on a UNIQUE), or it voted while a delete of the item was still in flight (READ COMMITTED: a plain read sees the old row).
- **Root-cause shape:** (1) a guard compares against a row that may not exist YET: acting before the row exists bypasses it; (2) the guard is correct for the owner column's value but not for every ROUTE that can change that value, including the delete of the PARENT row and its FK action (found only by an adversarial seat attacking the NULL branch the author had called "accepted as today"); (3) a read-then-act pair under READ COMMITTED needs the read to LOCK (`FOR KEY SHARE`), or the two sides can each see the other's old state; (4) a BEFORE trigger runs before RLS, so a guard that answers "does that item exist, is that id its owner" for an unvetted `reviewer_id` is an ownership oracle: judge only `auth.uid() = NEW.reviewer_id`.
- **Fix pattern:** refuse a vote on a missing or ownerless item (23503) as well as an own vote (42501); the spoof guard first; `FOR KEY SHARE` on every item read of the vote trigger AND of the purge trigger that deletes the votes of an id no item row holds yet; take the route away (`REVOKE DELETE ON public.users`, `REVOKE UPDATE ON community_reviews` from the client roles) instead of adding a trigger that the owner-run FK action would also fire; never `DROP POLICY` / `DROP TRIGGER` in the same migration family (supautils takes ACCESS EXCLUSIVE on 23 live auth, realtime and storage tables for any of them); a tripwire that no later migration re-grants the revoked privileges.
- **Test:** `test/sql/community_vote_integrity_local.sh` (115 checks at the apply, 118 after the Hermes fold, in a local supabase/postgres container, real roles, background-transaction races on foods and exercises), `test/contracts/community_vote_integrity_migration_pin_test.dart` (whole applied text, exact `FOR KEY SHARE` statements, no-newer-GRANT tripwire with seventeen flagged spellings, a policy scanner and an item_type CHECK scanner, client writes only `.insert(`), `test/contracts/community_vote_item_refusal_test.dart` (the client drops a refused item).
- **Prior incidents:** 2.38 (a cross-user read needs a scoped service-role door), 2.22 (a trigger side effect aborts the triggering write), 2.47 (a fix's write placed before its own precondition), 2.127 (verify one layer further than the one you are looking at).

### 2.193 A re-send of a request whose unit is spent by an INSERT trigger spends again, and an upsert does not undo it (NEW 2026-12-06, OI-428, plan `docs/plans/ai-gateway-retry-no-double-spend.md`, diagnose `5b1e0a`; recurrence of the class closed by a6d2f9 / OI-414)
- **Telltale:** a gateway 502/503/504 that arrives AFTER the handler ran makes the client send the same request again, and every send that reaches the handler INSERTs its own reservation row, whose BEFORE INSERT trigger spends a daily unit (a free user loses 2 of 4 vision units to one photo). OI-414 closed this for calls with no result to wait for by sending them ONCE; the AI calls need the result.
- **Root-cause shape:** (1) the unit is spent by a trigger on INSERT, not by the handler, so no "check" in the handler can see it; (2) the retry layer is shared and cannot tell a gateway failure before the handler from one after it; (3) the obvious structural fix (a unique index on a per-tap id) only works with a PLAIN INSERT: an upsert / ON CONFLICT DO NOTHING fires the trigger BEFORE the conflict is looked at and keeps the unit (harness C14), while a raised 23505 rolls the trigger's consume_quota back with the statement.
- **Fix pattern:** one id per tap in the body on every send; a UNIQUE partial index `(user_id, channel, client_request_id)`; the server answers a re-send from the first run (a stored envelope with the input hash), 409 `in_progress` or `refused`, and never reserves again; the client re-sends a gateway failure at most once and never a failure the handler itself wrote. State the delivered promise honestly (at most one unit per tap with replay live), not the literal wish.
- **Test:** `test/sql/ai_request_replay_local.sh` (36 cases incl. two real sessions racing one id, an upsert spending a unit, lock_timeout), `supabase/functions/_shared/request_replay_test.ts`, `request_replay_db_test.ts`, `test/contracts/ai_request_replay_wiring_test.dart` (no upsert, lookup before INSERT, the exact success stamp), `gateway_retry_cap_loopback_test.dart`, `request_id_pattern_triple_test.dart`.
- **Prior incidents:** a6d2f9 / OI-414 (promo check and day swap: send once), 2.5 (cold-start retry budget), 2.4 (partial unique index and ON CONFLICT).

### 2.194 A nullable number in a JavaScript comparator or threshold test is silently 0, and a `--no-check` test run cannot see it (NEW 2026-12-07, OI-623, plan `docs/plans/coach-suggest-own-foods.md`, diagnose `dd4ebc`; siblings 2.49, 2.40)
- **Telltale:** a new row type can carry an UNKNOWN number (`null`) next to rows that always have one, and the code that ranks or filters them is the old code: `null >= 0` is TRUE, `null - 3` is a number, `b.density - a.density` with a null is NaN or 0, so an unknown protein counts as a "hit" of a zero target and sorts as if it were measured. Deno tests run with `--no-check`, so the type error never shows.
- **Root-cause shape:** (1) the old comparator relied on the field never being null; (2) the type widened to `number | null` in a place only `deno check` of the whole tree reads; (3) the unknown was given a default instead of its own branch.
- **Fix pattern:** ONE named predicate for the threshold (`isHit(p) = p.value !== null && p.value >= target`) used by the sort AND by every note that restates it; an explicit null branch in the compare (null sorts last, a strict weak order, the numeric branch textually unchanged); give the unknown row its OWN type and leave the shared type alone when a legacy path still uses it; a fixture where the unknown and a known ZERO sit in the same group, so the mutant `?? 0` reddens.
- **Test:** `supabase/functions/_shared/tools/__tests__/suggestMeal_own_foods_test.ts` ("with a target nobody reaches, an unknown protein is no hit ... sorts after a known zero"); a ceiling test needs `kcal * 1.1` to be an exact integer (120 gives 132) or `>=` against `>` is invisible.
- **Prior incidents:** 2.49 (an error fallback picks the destructive default), 2.40 (a fabricated default persisted into a field another path consumes), step 7's unknown marker (`e7b3d2`).

### 2.195 Deciding "the other side changed" by comparing a fingerprint of YOUR row with a fingerprint of THEIR row, and adopting from a read that is older than your own push (NEW 2026-12-07, OI-579, plan `docs/plans/custom-food-adopt-cloud-edit.md`, diagnose `0addc4`)
- **Telltale:** a restore that "adopts the cloud's newer version when the stored fingerprint differs from the cloud row's fingerprint" rewrites EVERY row once, with no edit anywhere; or a user's edit, pushed while the restore was fetching, comes back as the old value after the restore ends. Every fixture that gives both sides the same hand-written string (`_at`, `120`) stays green.
- **Root-cause shape:** (1) the device and the server format one row differently (the writer's `created_at` is local time with no offset, PostgREST returns `+00:00`; a cloud row has a null for every unknown column where a legacy row has no key; whole numbers come back as doubles), so a fingerprint is not comparable across the two; (2) the cloud rows are fetched BEFORE the lock, so a push confirmed between fetch and lock makes "local == stored" true for a stale read; (3) an edit followed by its revert returns the stored fingerprint to its old value, so a fingerprint baseline alone cannot see two edits.
- **Fix pattern:** use the stored fingerprint ONLY to prove "no unpushed edit" (local projection equals stored); decide "the cloud differs" by normalised CONTENT through one pure function (absent = null, numbers as doubles, ignored keys named); read the baseline (stored fingerprint AND an edit stamp such as the sorted `updated_at` of the keys) BEFORE the fetch and refuse when either moved by the lock; record the fingerprint of the WRITTEN local row, not the cloud's text.
- **Test:** `test/sync/custom_food_adopt_edit_test.dart` (T1b the realistic-format no-op, T10 / T10a / T10b the held-GET race, the edit made before the restore and pushed during it, and the ABA), `test/contracts/custom_food_adopt_edit_rules_test.dart`. A held GET in the stub (`hold(table, method: 'GET')`, the rows snapshot taken before the hold) makes the race a test.
- **Prior incidents:** 2.51 (moving data out of a wholesale-replaced container), 2.44 (an in-flight async op and an account swap), 2.47 (a fix's write placed before its own precondition), a2d7c5 (the step 4c adoption it reuses the skeleton of). Mutation lesson: a stamp check can MASK the fingerprint check next to it (`storedFp == baselineFp` survived until T10a added an edit made BEFORE the baseline); a no-op-write guard can absorb a mutant (only a column the correct code would leave alone, like `weight_unit`, makes the raw-fingerprint mutant visible).

### 2.198 A screen waits out a library's default retry ladder for a FINAL answer, and a cloud call has no time limit (NEW 2026-12-07, OI-649, plan `docs/plan-reviews/oi649-load-error-timeout.md`, diagnose `c9a4e7`)
- **Telltale:** a screen shows skeleton boxes for tens of seconds before an error the server sent in under a second (a 403, a 404, a validation answer); the cloud log shows the SAME request 9 to 11 times with growing gaps (0.4, 2, 2, 3.5, 7, 13 s); or a page stays on its skeleton while a function hangs for minutes.
- **Root-cause shape:** a state-management library retries every thrown `Exception` by default (Riverpod 3: 10 asks, 38 s), nothing in the app overrides it, and the screen's `.when(loading:)` branch is what a retrying provider reads as; the call underneath has no per-attempt limit, so a server that never answers never ends.
- **Fix pattern:** state the rule once at the container (`appProviderRetry`: a final answer is never asked again, anything else a bounded number of times) and the limit once at the one raw call (`effectiveFunctionTimeout`); a caller that can legitimately run longer names its own limit; a provider re-ask must not multiply a re-send the call already owns (a `FunctionException` with a status is final for the provider).
- **Test:** `test/contracts/provider_retry_behavioral_test.dart` (real container, fake time: ONE run in 60 s for a final answer, the counter-case without `retry:` runs 11 times), `test/contracts/call_function_timeout_behavioral_test.dart` (loopback server that never answers; the admin provider end to end).
- **Prior incidents:** `c01d57` (the cold-start ladder the call owns), `5b1e0a` (a capped re-send).

### 2.196 A "this week" number built on days-ago buckets (or on rows) while every other weekly surface uses the IST Monday-to-Sunday week (NEW 2026-12-07, OI-644, plan `docs/plans/web-obs-workout-frequency-weeks.md`, diagnose `8b6b26`; third defect on one reader after `c2e8b4` and `e7a2c4`, same class as OI-390)
- **Telltale:** a "This Week" count that is not 0 on a Monday morning before anything was done; a weekly bar that can exceed 7; bar labels built from the loop index plus one.
- **Root-cause shape:** `daysAgo < 7` is a rolling window, not a week; counting rows instead of distinct days lets a legacy or duplicated row count twice; an earlier fix moved the anchor to IST and a review comment called the window "intentional", so the boundary was never questioned.
- **Fix pattern:** one pure function over date strings: Monday of today and Monday of each day by UTC calendar arithmetic on the date parts (as `istWeekMondayOf`), whole weeks between the two Mondays, a SET of normalised days per week, days after today skipped.
- **Test:** `test/contracts/weekly_workout_counts_ist_test.dart` (the Sunday 23:59 / Monday 00:00 IST step through the clock seam; a legacy double row; a year boundary). Mutation lesson: the old rule (days-ago / 7) is itself the first mutant to run.
- **Prior incidents:** `c2e8b4`, `e7a2c4`, OI-390 (`istWeekMondayOf`).

### 2.197 A reader draws from values that a multi-step writer is still writing, because nothing tells it a write is in progress (NEW 2026-12-07, OI-646, plan `docs/plans/web-obs-home-preparing-phase.md`, diagnose `a7c3d1`; second reader after `d9b3e7` finding 1)
- **Telltale:** a screen that shows a wrong but self-correcting state for a few seconds after login or a tap; two numbers side by side that belong to different versions ("WK 1" of the new plan beside "PHASE 5" of the old one); another tab that says "generating" at the same moment.
- **Root-cause shape:** a writer stores several related values in sequence with awaits between them (the plan window, then the rows, then a network push, then the counter). A reader's guard is written against the state BEFORE the first write ("expired and no row") and stops applying after it, so the reader falls through to its default. An earlier fix gave the in-progress knowledge to ONE reader only.
- **Fix pattern:** the writer raises an in-memory signal for exactly the stretch in which its values disagree (after its guards, lowered in a `finally`), keyed by user, a count not a bool; a provider bridges it; every reader of those values asks it FIRST. A provider that would act on the half-written state (a repair) re-reads only when the signal ends. Shrink the unit to the reported reader when review rounds keep finding further readers; file the rest.
- **Test:** `test/contracts/phase_build_running_signal_test.dart` (the real writer held between two of its writes, the disagreeing values read and asserted). Mutation lesson: a held writer must be released in `addTearDown`, or every failing mutant waits for the file timeout; "two overlapping writers" could not be produced with the real services (the first one's write is visible before the second one's guard), so that case needs a fake.
- **Prior incidents:** `d9b3e7` (Train's plan repair), `a4e2d9`.

### 2.200 A model-authored sentence stored as text keeps asserting a state ("Queued. Tap APPLY") after the thing it points at changed, and the link to that thing was never stored (NEW 2026-12-07, OI-654, plan `docs/plan-reviews/oi654-655-coach-queued-line-caption.md`, diagnose `5e8b3a`)
- **Telltale:** a chat bubble still says "Tap APPLY" next to a card that already shows the green "Applied" chip; after sign-out and sign-in the same bubble asks for a tap on a card that no longer exists.
- **Root-cause shape:** the reply text is the model's own words, stored verbatim; the card's state is provider state plus coach-box markers; nothing ties the stored reply row to the intents it queued, and a sign-out wipes the markers.
- **Fix pattern:** write the link in the SAME put as the reply (local only), register the cards in provider state BEFORE the bubble is built (a bubble built first reads every card as gone), and word the sentence at RENDER time from the facts; never rewrite the stored text. A row with no link reads a neutral "no longer open" line; a state that cannot survive a sign-out is stated, not faked.
- **Test:** `test/contracts/coach_tool_intents_link_behavioral_test.dart` (one put, restored row has no link), `test/ai_coach/queued_line_text_test.dart` (real notifier and dispatcher), `test/contracts/coach_queued_reply_order_test.dart` (the order), `test/contracts/queued_line_sentences_parity_test.dart` (the server's sentences).
- **Prior incidents:** `90a784` (the coach saying "Logged" before a save), `3e7b41` (a refresh racing a send).

### 2.199 A local `DateTime.now().toIso8601String()` (no offset) stored in an `_at` field that the cloud reads as UTC and that readers compare as a STRING (NEW 2026-12-07, OI-652, plan `docs/plan-reviews/oi652-custom-food-created-at-utc.md`, diagnose `9c1e4b`; third instance after `c2b7e4` and `f3d704`)
- **Telltale:** a row created at 16:50 local is stored in the cloud at 16:50 UTC (hours in the future for a phone east of UTC); a newest-first read by `created_at` puts the row first for hours; a client sort or collapse by the stamp string flips between a new `Z` row and an old local row.
- **Root-cause shape:** the writer stamps the phone's local time with no offset; PostgREST reads a `timestamptz` with no offset as UTC; client readers compare the strings, which is right only while every stamp has one representation, so fixing the writer alone breaks the order of every stamp written before it.
- **Fix pattern:** stamp `now.toUtc().toIso8601String()` at the writer (`utcInstantStamp`), and put EVERY ordering reader on one parsing comparator (`compareCustomFoodCreatedAt`) in the same commit. Do NOT heal an old stamp in the push projection: the fingerprint changes, the row looks like an unpushed local edit, and the stale row is re-pushed over another device's edit.
- **Test:** `test/contracts/custom_food_created_at_utc_behavioral_test.dart` (assert `endsWith('Z')` and `isUtc` unconditionally, the instant only under a non-zero zone offset), `test/contracts/custom_food_created_at_compare_test.dart`, `test/sync/custom_food_created_at_push_shape_test.dart`. Fixtures are built from the runtime zone, never hand-written.
- **Prior incidents:** `c2b7e4` (progress photos `taken_at`), `f3d704` (the completion tile).

### 2.201 A reader matches exact sentences the model is only ASKED to write, and the model words one itself (NEW 2026-12-08, diagnose `9d2c7f`, plan `docs/plan-reviews/queued-line-variant.md`; second instance on the settle of 2.200)
- **Telltale:** one coach bubble settles ("Dismissed.") and the next one, for the same kind of card, keeps "Queued. Tap APPLY on the card to log the curd and whey."; the cloud record and the local link of that reply are right.
- **Root-cause shape:** the reader holds a closed list of the sentences the prompt prescribes. A prompt asks, it does not force: on the day it was found, 2 of the 4 live APPLY replies were worded by the model. Every test and every review round had used only prescribed sentences.
- **Fix pattern:** query the live replies for the shape BEFORE the plan (count exact against self-worded). Match by structure beside the list: a lead-in at the START of a sentence, to the FIRST sentence end with the rest of its run (a decimal point and an opening `!!` token are the only exceptions; a closer is taken only when opened inside the span; a bound on the length). Make the end rule the simplest one that cannot swallow the next sentence: an abbreviation list, a run-of-one-character exception and a next-word look-ahead each let a span run into the next sentence, and four review rounds in a row found a new hole in each fold; the fix was to REMOVE them (a short stale tail after "approx." is the price). Keep the list's own spans exactly. Drop a lead-in the prompt also uses for something else. When the match removes text, take an unpaired token the renderer pairs (`**`, `!!`, `++` in `chat_bubble.dart`, not `_` or a backtick) along or it shows a stray marker.
- **Test:** `test/contracts/queued_line_settlement_rules_test.dart` (group "a self-worded queued sentence": one real self-worded reply, prose with the lead-in mid-sentence, the emphasis cases), `test/ai_coach/queued_line_text_test.dart` (the reproduction through `settledReplyText`).
- **Prior incidents:** `5e8b3a` (2.200: its round 1 review found the list incomplete; completing a list does not cover text the model words itself).
- **Second form (2026-12-26, OI-754, diagnose `c754a9`): a RULE the model is only asked to keep.** The weekly report's model got two weeks of numbers and one clear sentence not to compare them; one of four live reports judged the trend all the same, and a date it had only to copy came out wrong. Mending the model's text afterwards (search a place, correct a date) broke on eleven shapes in one review. What must be exact the code writes itself, at a fixed place around the model's text, and the model is not told what it may not use. A guard on its text may take away a line that holds nothing else, never words; an answer without text is no answer. Test: `supabase/functions/weekly-report/own_lines_test.ts`.

### 2.202 A list builder draws every message first and then EVERY card or result pill after the newest one, so a pill reads as belonging to a later message (NEW 2026-12-09, diagnose `a4d6f1`, plan `docs/plan-reviews/pills-inline-honest-queue.md`)
- **Telltale:** the green "Logged" chip of the first card sits under the second exchange ("log 1 marigold biscuit" -> "Dismissed.") and reads as if the second thing was logged; item count is `messages + cards`, and a card is found by index math, not by the message that owns it.
- **Root-cause shape:** the owner link already exists (`ChatMessage.toolIntents`, written with the reply) but the layout never read it; a result pill has a visibility window, so it outlives the next message.
- **Fix pattern:** one pure function orders the rows (`layoutChatRows`): a card directly under the reply that links it, the cards nobody links in their old place; the widget draws by row kind. Pin the order with the founder's exact sequence, and pin that the widget builds from the function.
- **Test:** `test/contracts/chat_row_layout_test.dart`.
- **Prior incidents:** none; sibling of 2.200 (the same card/reply link, `5e8b3a`).


### 2.203 Each device decides a shared, countable resource from its OWN copy of the evidence, and the devices then reconcile the COUNT by a monotone merge that cannot undo a wrong decision (NEW 2026-12-11, OI-674, plan `docs/plans/streak-freeze-spend-integrity.md`, diagnose `7e4b1d`; fourth defect of the freeze family after `9c4a17`, `a8f3d1`, `b4e7a1`, and the cause of OI-448)
- **Telltale:** a streak freeze was spent on a day the user DID train (on another device); the telemetry shows the spend from a session whose last restore is a day old; the cloud holds a completion for that day stamped hours before the spend; the count never comes back because the merge is "lower wins + union of the ledger". Same shape: a grant or credit that appears on a fresh boot and is "discarded by the merge" on the next sync.
- **Root-cause shape:** the decision (is this day a miss?) reads device-local rows that are refreshed only by a restore; a once-per-process "restore settled" marker never ages; a web tab keeps its own in-memory copy for days; the merge is designed never to refund, so a spend made from stale evidence is permanent. Adding a freshness check on the device only moves the window (two review rounds failed to close it: the week-row merge does not adopt a cloud completion, a "since" bound cannot be chosen, an empty read looks like success).
- **Fix pattern:** move the DECISION to where the evidence is complete: one database function, under a row lock, reads the cloud completions and day rows and is the only writer of the count; devices send what they would have charged and cache the answer (replace, never merge). A device that holds something newer than the cloud says so (`local_newer`) and nothing is spent until it has pushed. The old writer RPC refuses a row the function owns, so an old build cannot write the count. Keep the old bodies behind a device switch and a server switch until removal.
- **Before adding a rule for such a resource:** put it in the function; never in a device body. Before trusting a mutation run on a lock: check that the test holds the first session BETWEEN its read and its write (a session that already wrote serialises the second one without any lock: the first S24 passed with `FOR UPDATE` removed).
- **Test:** `test/sql/streak_settle_local.sh` (the function, 116 checks, 82 mutants), `test/contracts/streak_settle_behavioral_test.dart` (the device).
- **Prior incidents:** `9c4a17` (restore max-merge), `a8f3d1` (same-week overwrite), `b4e7a1` (restore-settled marker), `e5c9b1` (push retry), `c9d2f6` (progress merge), OI-448 (phantom grant).

### 2.205 A correction RETURNS a consumed unit without replaying what the later history would have done with it (NEW 2026-12-12, diagnose `c4d9e2`, plan `docs/plans/streak-freeze-refund-replay.md`)
- **Telltale:** after a new "give back what was wrongly charged" rule ships, an account with a long ledger gains MORE units than the incident explains (a streak freeze count of 2 where 1 was expected); the extra one is for a wrong charge months old, and the account ran out of that unit several times since.
- **Root-cause shape:** the refund rule asks only "was this charge wrong?"; it has no age limit and never asks "would the unit still exist today?". It is designed and tested around the incident (a charge of yesterday), so every test refund is young; the first production run walks the whole old ledger.
- **Fix pattern:** bound a refund to the period whose books are still open (this week or last week), and replay the closed days after the charge: if a day would have consumed the unit (a workout missed without cover), pay nothing. Write no marker on a denial. Do not replay unbounded history unless the store promises it is complete (here a week with no rows is never listed).
- **Before closing a review finding as "by design":** name the test that pins the design claim and check it covers the claim's whole input range (here: the AGE of the charge), on a fixture shaped like a real long-lived account, not like the incident.
- **Test:** `test/sql/streak_settle_local.sh` cases R1 to R17; `test/contracts/streak_refund_replay_body_diff_test.dart`.
- **Prior incidents:** none; born in `7e4b1d` (migration 207), finding H-10 of its deep review closed wrongly.

### 2.204 A framework default that depends on ANOTHER argument silently overrides the one you set: SnackBar `persist` defaults to `action != null`, so `duration` is ignored (NEW 2026-12-11, diagnose `5f1c9e`, OI-676)
- **Telltale:** a transient message (an UNDO bar with `duration: 10 s`) stays on screen across tabs until tapped; a late tap acts on old state. Every site of that shape behaves the same; sites without the second argument (no `action`) dismiss normally, which hides the class.
- **Root-cause shape:** the SDK constructor derives one default from a sibling argument (Flutter 3.41.4 `snack_bar.dart:303`, `persist = persist ?? action != null`, and `scaffold.dart:622` skips the timer), and the app never states it. Behind it, the thing the bar guards (the undo stash) had no lifetime of its own, so the UI timer was its only bound.
- **Fix pattern:** state the argument at every site, enforce it with a gate over the call's own arguments (`scripts/check_snackbar_action_persist.dart`, a depth-1 walk with strings and comments blanked), pin the SDK default in a widget test so an upgrade is noticed, and give the guarded state its own time bound (`NutritionWriteService.kUndoWindow`, clock stepped back reads as expired).
- **Test:** `test/widgets/action_snackbar_dismisses_test.dart`, `test/contracts/undo_window_behavioral_test.dart`, `test/scripts/snackbar_action_persist_lib_test.dart`.
- **Prior incidents:** none; OI-653 (a bar without an action that also stays) is NOT explained by it.

### 2.206 A store refuses a permission the app never needed, and only at the last step (`b3e8a5`)

- **Telltale:** a release passes CI, the build and internal testing, then Play's pre-submit check on "Publishing overview" reports "Use alternative system pickers for photos / videos".
- **Root-cause shape:** a manifest declares `READ_MEDIA_IMAGES` for work the system chooser (`image_picker`) does without any permission; a library can also merge one in.
- **Fix pattern:** strip it with `tools:node="remove"` (not only delete the line), test every `android/app/src/*/AndroidManifest.xml`, and check the MERGED release manifest of the built bundle. Read Play's checks on each release.
- **Test:** `test/contracts/android_media_permission_test.dart`.
- **Prior incidents:** none found.

### 2.207 A sentence, or a label beside an action, typed as an unflexed `Row`: it cannot wrap or shrink, so it runs off a narrow phone or a large system text size (NEW 2026-12-20, OI-714, diagnose `4d9a2f`, plan `docs/plans/own-items-empty-hint-wrap.md`; fourth batch after `c9e0a4`, `7e3c91`, `e5c1a2`)

- **Telltale:** "A RenderFlex overflowed by N pixels on the right" (stripes in debug, clipped text in release) on a `Row` whose children are `Text`s with no `Flexible` / `Expanded`; or a row of `Text` + `Spacer` + button. Often invisible on the developer's phone: it needs a 320 dp screen or the system text size raised (the app does not clamp it). A sentence split into several `Text`s so that one piece can be tapped is the same defect.
- **Root-cause shape:** a `Row` lays its unflexed children at their natural width and never wraps. The same `Row` is then copied to a sibling screen (here three copies: YOUR FOODS, YOUR EXERCISES, MY TEMPLATES).
- **Fix pattern:** decide what each piece IS. A LABEL gives way: `Expanded` / `Flexible` + `maxLines: 1` + `TextOverflow.ellipsis`. A SENTENCE wraps: ONE `Text.rich`, never a `Row`; tappable words are a `TextSpan` with a `TapGestureRecognizer` owned and disposed by a `State` (the pattern of the consent lines in `welcome_screen.dart` / `sign_in_screen.dart`), their spaces no-break (`String.fromCharCode(0xA0)`) so the words stay together. An ACTION (a pill, a button) never shrinks. Put the result in ONE shared widget when the row exists more than once (`lib/shared/widgets/own_items_section.dart`).
- **Red flags:** (1) a `WidgetSpan` holding a `Text` for the tappable words: `Text` / `RichText` wrap every `WidgetSpan` child in `_AutoScaleInlineWidget`, which scales it by the system text size, and the inner `Text` scales again (the scale SQUARED). (2) The sentence style on the root `TextSpan` instead of the `Text`'s own `style:`: the system Bold-text merge runs on the `Text`'s argument, and an explicit weight on a span overrides it. (3) "There is no other copy" from a grep piped through `head`: the third copy here was line 11; count, and pump the real screen narrow. (4) Comparing a paragraph's selection boxes with a `Text` widget's box: `BoxHeightStyle.tight` is the glyphs, `max` is the unrounded line, a `Text` box is the rounded paragraph, and with letter spacing the first glyph starts half a space in.
- **Test:** pump the REAL section or screen at a narrow width and at text size x1.3 / x2.0 and expect no exception; assert the sentence is one paragraph, every word inside the padding, the tap on the action's words only; and hold "where it fits, the picture is the old one" by numbers measured on the base commit and by a reference copy of the old `Row`. `test/contracts/your_foods_empty_line_no_overflow_test.dart`, `test/contracts/train_own_items_empty_lines_no_overflow_test.dart`, `test/widgets/own_items_section_test.dart`, helper `test/helpers/paragraph_line.dart`.
- **Prior incidents:** `c9e0a4` (Home Today macro row), `7e3c91` (Nutrition summary macro row), `e5c1a2` (the Home row again); wrap-not-cut precedent `b76754` (OI-655). Open siblings: OI-715 (about 12 header rows of the eyebrow + `Spacer` + action shape), OI-716 (the PR card's empty line).

### 2.208 A stored "checked" marker that counts ANSWERS is read as a proof of VALUES (NEW 2026-12-22, diagnose `3c8e1f`, code review of PR 596)

- **Telltale:** a marker ("every day was re-read", "the sync confirmed", "verified on <day>") gates a number shown as trustworthy, and the marker's writer counts a call that RETURNED, including an answer that cannot back the stored value (0 for "no data", an empty list, a default).
- **Root-cause shape:** the writer was built for its own job (stop re-reading today) and "answered" was enough there; a later reader took the same marker to mean "the stored values are complete". Here: Health Connect answers 0 for a day with no data, `StepsReread` counted it as answered, and after a restore onto a new phone the marker stood over 14 cloud counts the phone never read; usual steps (AS2d4) trusts the marker.
- **Fix pattern:** read what the marker's WRITER counts as done before a new reader trusts it; make the writer count an answer only when it can back the stored value (a 0 answers only a day whose row holds no steps). Never fix it by filtering a source label: a restored row carries the cloud's source, not `cloud_restore`.
- **Test:** seed the stored values the way the OTHER writer (the restore) leaves them, answer with the "no data" value, and assert the marker is not written; then real answers write it.
- **Prior incidents:** none found. Related: 5d2a7e (the re-read that introduced the marker).

### 2.209 A device keeps its merge base only from the server's ANSWERS, so its own write with a lost answer comes back as another device's; and a repair that knows "my write" by its CONTENT takes another device's equal edit for its own (NEW 2026-12-25, OI-740, diagnose `c740e2`, plan `docs/plans/meal-sync-lost-answer.md`)

- **Telltale:** something the user deleted is back after the next sync, or something they took back with UNDO is gone, on every device, and only on a bad connection. Nothing reports it: each request that was answered was answered well.
- **Root-cause shape:** a three-way merge is only as good as its base, and the base was written from the answer alone. The server stored the write, the answer was lost, the user went on: now cloud, base and device all differ and the rules read the device's own write as "new from another device" (or as another device's delete).
- **Fix pattern:** write down what is about to be sent, on the disk, BEFORE the request goes out; where the cloud holds exactly that, it is the base. Drop the note with the first answer that moves the revision. Identify the write by content AND the time (or an id) that every edit moves: content alone is no author, two devices can type the same thing, and then a delete here takes the other's edit away (review 2 of the plan found it in the first version of this very fix).
- **Test:** a line between device and server that loses the ANSWER after the server stored the write (`LossyLine` in `test/sync/nutrition_slot_harness.dart`), also one that delivers late and twice; two devices that make the same edit; random schedules that lose answers and requests, compared for equal ends. `test/sync/nutrition_slot_lost_answer_test.dart`, `nutrition_slot_convergence_random_test.dart`.
- **Prior incidents:** the class "sync brings back what the user removed" (`a6c4e2`, `e1c8b4`, `f4a8c2`); this one is the lost answer.

### 2.211 A typed text the database can never take is stored as it came, and its row is refused at every push, for ever, unseen (NEW 2026-12-26, OI-751, diagnose `e7a4d1`, plan `docs/plans/names-safe-to-send.md`; third time after OI-559 for the error reports and `c741e3` for the meals)

- **Telltale:** one row of a user never reaches the cloud while its neighbours do; PostgREST answers PGRST102 ("Empty or invalid json") or Postgres 22P05; the text holds U+0000 or half a surrogate pair, from a paste or from our own `substring(0, n)` through an emoji.
- **Root-cause shape:** the phone's store takes any string, the database does not, and nothing stands between the two. Each time only the sender that failed was mended.
- **Fix pattern:** clean at the DOOR where the text is stored (`pgSafeText`, `pgSafeRow`), before a key, an id, a lock or a "taken?" check sees it. Not at the push: where a key is made of the name, a cloud name that differs from the phone's comes back as a second row. Trim AFTER the cleaning. Clean inside the key rules too, so a reader that asks with the typed text finds the stored row. Cut with `cutText`.
- **Test:** for each door a text with both kinds of character: the stored row, its key, a second save under the clean name; a clean name in another script stays the same object. `test/contracts/names_safe_to_send_behavioral_test.dart`.

### 2.210 A database check run as the OWNER passes what the service's own role may not do (NEW 2026-12-25, OI-752, diagnose `c752d4`, plan `docs/plans/delete-account-with-meals.md`)

- **Telltale:** an action that a platform service carries out for the app (the sign-in service deletes a user, a cron worker, the storage service) fails with 42501 for some users only: those with a row in one table. The same statement in the SQL editor works.
- **Root-cause shape:** a trigger function with the caller's rights. In a cascade the DELETE runs with the rights of the table's owner, but the AFTER triggers of the rows run with the rights of whoever sent the first statement, and in that statement (`pg_trigger_depth()` is 1). A guard written for "we are in a cascade" by depth never fires, and its comment sounds right.
- **Fix pattern:** let the function step aside for the service's role by name, first thing. The owner's rights for the function, or table rights for the service's role, work too and give more than the one statement needs: look first at which policies would then no longer be asked. A reason against either is measured, not argued: the first plan of OI-752 named an attack that the item's own policy already refuses.
- **Test:** do it as the service does it, over HTTP, for a user who has signed in, with a row in EVERY table that hangs on the user (every schema, the optional columns filled too), read from the structure so that a new table is in by itself; and the other side, that the trigger still works for the user. `scripts/ci/delete_account_check.py`.
- **Process:** a step "by hand" in a verification file is not done until its result is written down. The step that would have found this stood in the file as "L (by hand)".
- **Prior incidents:** `c7d4f1` (a read that works for the owner and is empty for the user), `a6c4e2` (brought it in).

### 2.212 A look-up that can never hit is hidden by the guess behind it (NEW 2026-12-26, OI-759, diagnose `b41e9d`, plan `docs/plans/one-type-per-exercise.md`)

- **Telltale:** a value is right for some names and absurd for others: a Cable Crunch asked for minutes and km. The code looks careful: it asks the library, then the own rows, then falls back.
- **Root-cause shape:** the first step asks a box by NAME that is keyed by ID, so it answers nothing for every input, and a `contains()` guess from the name ("c-run-ch", "Barbell Row") takes over without a word.
- **Fix pattern:** one function for the question, asked by every writer; behind it what the row itself says, then a neutral default. No guess from a name.
- **Test:** the REAL bundled data through the real writer, every row of it: a fixture with the reader's own key hides the miss. `test/contracts/exercise_type_one_answer_behavioral_test.dart`.

### 2.213 A replacement copies the outgoing row's fields without asking whether they fit the new one (NEW 2026-12-26, OI-762, diagnose `e41d80`, plan `docs/plans/swap-by-type.md`; third time after the type in September 2026 and the rest, OI-456)

- **Telltale:** after a swap one field makes no sense for the new thing: 45 push-ups after a plank of 45 seconds, four runs after four sets of a press, a carry with a rest of 0 after a run.
- **Root-cause shape:** the replacement is built as "the old row with another name". Each field was written for the old exercise; each repair so far mended the one field that was reported and left the next.
- **Fix pattern:** list EVERY field of the replacement and say for each where it comes from: the plan (the number of sets), the new thing (type, reps, rest, id), or the slot (superset, planned slot). One function for all doors that replace.
- **Test:** pairs across every kind in both directions, all fields asserted, not only the reported one: `test/contracts/swap_brings_its_own_numbers_behavioral_test.dart`.

### 2.214 A model that is shown its own older answer gives it again, whatever has changed since (NEW 2026-12-27, OI-775, diagnose `89e186`, plan `docs/plans/coach-own-old-answers.md`)

- **Telltale:** an answer word for word like an earlier one; an action claimed ("Queued") with no tool called; an answer to the question before.
- **Root-cause shape:** a memory or a history puts the model's own output back into its instruction. The rules against it stand in the same instruction and lose.
- **Fix pattern:** do not show it. Keep the user's words, drop the model's. A sentence "do not repeat yourself" is one more rule to pass over.
- **Test:** what reaches the instruction, by content: `supabase/functions/_shared/memory_retrieval.test.ts`; the model itself live, the same question before and after the fact that changes the answer.

### 2.215 A date guard that fixes one side of a day boundary and breaks the other (`6f2d9a`, mirror of `a3c8e2`)

- **Telltale:** something done late in the evening lands on the next day, and the next day's item is ticked off with it.
- **Root-cause shape:** "never a past date" was written as "always the date at the END of the action". Same day: identical. Across midnight: the wrong day, and tests pinned it as intended.
- **Fix pattern:** take the day from the START of the action and carry it to every write. Then ask what already judged the old day at midnight (a missed day, a weekly credit) and make it wait.
- **Test:** begin 23:15, end 00:20, on a weekday and from Sunday to Monday: `test/contracts/unfinished_workout_session_behavioral_test.dart`.
- **Two traps in the same fix.** (1) `Zone.root.run(write).catchError(...)` catches nothing: an error does not cross from one error zone to another; put the try/catch INSIDE the zone. (2) A duplicate rule by time distance changes meaning when the times it compares are moved: name the retry by its exact time instead (`logExercise(exactTimes:)`).

### 2.217 A pass that is put off or skipped was some data's only sender (NEW 2026-12-27, diagnose `9b4e27`, plan `docs/plans/onboarding-plan-push.md`)

- **Telltale:** one table is missing its row for new accounts only, while sibling tables filled at the same moment are there.
- **Root-cause shape:** a performance change delays a whole sweep; one `_syncX` inside it has no other caller on that path, so its data waits for a launch that may never come.
- **Fix pattern:** before delaying or skipping a pass, list what ONLY that pass sends and give each a sender of its own. A send that repairs a gap reads first and pushes only after a successful "no row".
- **Test:** the real end-of-flow against the stub server, the row read on the wire: `test/sync/new_plan_push_test.dart`.

### 2.216 One request with no time limit stops a one-at-a-time worker for the rest of the process (NEW 2026-12-27, diagnose `7d1a04`, plan `docs/plans/user-open-days.md`; caught by the code review before merge)

- **Telltale:** a background job that stops doing anything until the app is restarted, after a network switch.
- **Root-cause shape:** a "one run at a time, rerun flag" worker awaits a request nobody bounded. `RequestGate` gives a time limit to background requests only, so a foreground write can wait for ever and every later call just sets the flag.
- **Fix pattern:** bound every await inside the run (`.timeout`), and let a time-out take the same path as no signal.
- **Test:** hold the stub's reply, call again, and expect the run to end: `test/contracts/user_open_days_writer_to_reader_test.dart` ("no answer").

### 2.218 Totals read as one item, and the repair sends it as the truth (NEW 2026-12-28, diagnose `c7d18e`, plan `docs/plans/lost-sets.md`)

- **Telltale:** an impossible set ("70 kg x 20"): the sum of all sets under the weight of the best one. In the cloud many rows carry one identical time stamp: a migrator wrote them, not the user.
- **Root-cause shape:** a parent row arrives without its children (read failed, or came back empty). A migrator fills the gap by making one child out of the totals, the push sends it, and the server, which takes a smaller count for a deletion, removes the real children. The same shape was known and booked as "costs one more upload" (`b9e4d7`); it became a loss when the server learned to delete.
- **Fix pattern:** do not store an incomplete parent; leave it out, count the read as failed when no child came at all, and take it whole the next time. Storing it with a mark means a guard in every writer: the first version of this fix had two and the reviewers found more places. Judge an accepted leftover again whenever the other side's rule changes.
- **Second form (`f3b8a2`):** the user makes the incomplete parent, by logging on a device that does not know the other device's children yet. There the parent has to be stored; it carries a mark, only ONE place (the push) has to respect it, and that place reads the cloud first. A parent that waits counts as unsent everywhere (sign-out, owed marks), and every writer that replaces the whole list (the edit sheet) has to notice that children came in.
- **Test:** restore with a failing and with an empty child read, then the migrator, then the push, and read the count on the wire: `test/contracts/restored_log_keeps_its_sets_writer_to_reader_test.dart`.

### 2.219 Popping a go_router page of a tab that is not shown leaves it in that tab's saved list

Bug ID: 7ab1e5. `StatefulShellRoute` keeps each tab's match list. `Navigator.popUntil` on an offstage tab removes the match from the
CURRENT tab's list only, so `goBranch` restores a page the navigator no longer shows: its button is dead and a later
back throws. Switch to the tab first, pop after the frame (`lib/core/router/tab_reset.dart`). A test must reopen the
same page and go back, not only see that it closed. Test: `test/contracts/tab_bar_home_behavioral_test.dart`.

### 2.220 Closing a route from outside runs its "dismissed" code, which for some sheets does something

`await showSheet(...)` followed by an action runs the action when anything closes the sheet: the readiness check-in
starts a workout, the advance choice defaults to advance. Close only routes marked `ViewOnlyRoute`.
Test: `test/contracts/tab_bar_home_behavioral_test.dart`.

### 2.221 A sheet padded for the keyboard with the page's context pads nothing

Bug ID: a41f7b. A page inside a `Scaffold` reads `viewInsets.bottom` as 0, so an opener that wraps a sheet in
`Padding(... MediaQuery.of(context) ...)` with the OUTER context adds nothing, and a full-height `isScrollControlled`
sheet without `useSafeArea` starts under the status bar. The sheet reads its own context; a new bar row can push a
short phone into overflow (`ScrollWhenShort`). Test: `test/contracts/sheet_close_bar_test.dart`.

### 2.222 A stateful card in a list without a key takes over the state of the card that stood above it

Bug ID: b7e4d2. Two self-saving cards in one chat list: when the first one is done and leaves, Flutter gives its `State`
(a stopped timer) to the next card of the same class, which then never saves although it says it will. Every stateful row
of a list that can lose a row carries `ValueKey(<its id>)`. A test shows TWO cards and removes the first.
Test: `test/ai_coach/coach_answer_buttons_test.dart`.
