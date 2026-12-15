# Closed Issues — archive

Closed `OI-NN` entries, split out of `open_issues.md` so the working board
answers "what's pending?" without carrying its own history. **Numbering is
untouched** — an OI number is a permanent identifier cited from diagnose-docs
and commit messages, so nothing here was renumbered and nothing was rewritten.

Open issues live in [`open_issues.md`](open_issues.md); the one-line triage view
is `OPEN_INDEX.md`, a gitignored local build (`dart run scripts/build_local_indexes.dart --lenient`).

---

## OI-01 — Reader-manifest gate is forbidden-patterns-only, not exhaustive completeness

- **Status**: CLOSED · 2026-05-17 · diagnose `0a1e17` · commit `<pending>`
- **Identified**: 2026-05-17 · post-merge audit comprehensiveness review
- **Risk class**: enforcement-gap
- **Estimated effort**: 4–6 hours (actual: ~4 hours)
- **What was missing**: `scripts/check_reader_manifest_complete.dart` fired
  only on patterns explicitly listed in `forbidden_legacy_patterns`. It
  did NOT enforce "every source file that reads `<concept>.hive.key_prefix`
  must appear in that concept's `readers:` list." A new widget added
  tomorrow that grep-finds `workoutBox.values.where(...)` for `exlog_*`
  rows would have bypassed the registry entirely.
- **How closed**: Extended the gate to Phase 2 — for every concept with
  `reader_manifest_complete: true` AND non-placeholder `hive.key_prefix`,
  source-greps `lib/` + `supabase/functions/` for `.get|put|containsKey|delete`
  and `.startsWith` on the prefix literal. Each match must be declared in
  `readers:`, `writers:`, or the new `reader_allow_files:` list per
  concept. Initial run surfaced 87 undeclared readers across 16 concepts;
  all resolved: 14 added to `readers:` (verified by reading cited code per
  `feedback_audit_findings_require_live_verification.md`), 67 added to
  per-concept `reader_allow_files:` (migrators, sync helpers, cross-
  concept readers of the same Hive key for unrelated fields).
- **Regression test**: `test/contracts/reader_manifest_exhaustiveness_test.dart`
  spawns the gate as a subprocess and asserts exit 0.
- **Closes**: diagnose-doc `docs/diagnoses/2026-05-17-oi-01-exhaustive-reader-gate-0a1e17.md`.

## OI-02 — No symmetric ReadServices for workout / nutrition / health domains

- **Status**: CLOSED · 2026-05-17 · diagnose `8d85c2` · commit `<pending>`
- **Identified**: 2026-05-17 · post-merge audit comprehensiveness review
- **Risk class**: architecture-gap
- **Estimated effort**: 1.5–2 days (actual: ~3 hours — scope was smaller
  than estimated; existing inline math at the migrated callsites was
  high-quality and lifted verbatim)
- **What was missing**: Writer-side has canonical `WorkoutWriteService`,
  `NutritionWriteService`, `HealthWriteService` — every write goes
  through them. Reader-side had nothing analogous. The PR fix this
  batch re-implemented per-set MAX logic in 2 places
  (`workout_repository.loadAllExercisePRs` + `train_screen._bestPerSetReps`).
  A third callsite would have re-implemented it inline and diverged.
- **How closed**: 3 new READ services shipped, mirroring the writer-side
  pattern:
  - `lib/core/services/workout_read_service.dart` — `bestPerSetReps`,
    `bestPerSetDuration`, `bestPerSetWeight`, `istDateForExlogRow`,
    `exerciseLogsForIstDate`.
  - `lib/core/services/nutrition_read_service.dart` —
    `totalMacrosForDate`, `totalMacrosFromItems` (Atwater fallback
    mirrors `FoodItem.kcalWithFallback`).
  - `lib/core/services/health_read_service.dart` — `latestWeightKg`,
    `sleepHoursForDate`, `waterMlForDate` (IST-anchored keys agree
    with HealthWriteService).
  Existing readers migrated to delegate: `WorkoutRepository.loadAllExercisePRs`,
  `train_screen.dart` expanded view (file-private helpers DELETED),
  `NutritionRepository.dailyMacros`. 3 contract tests pin each service.
- **Regression test**: `test/contracts/workout_read_service_per_set_semantic_test.dart`
  + `test/contracts/nutrition_read_service_total_macros_test.dart` +
  `test/contracts/health_read_service_test.dart` — 30 cases total,
  all passing.
- **Closes**: diagnose-doc `docs/diagnoses/2026-05-17-oi-02-read-services-8d85c2.md`.
- **Subsumes**: OI-08 — the PR per-set MAX semantic centralisation
  IS the workout slice of OI-02 closure.

## OI-03 — Server-side (Edge Function) reader drift not gated

- **Status**: CLOSED · 2026-05-17 · closes-diagnose `c0e3a5` · commit `<pending>`
- **Identified**: 2026-05-17 · post-merge audit comprehensiveness review
- **Risk class**: enforcement-gap
- **Estimated effort**: 4–6 hours
- **What's missing**: Edge Functions (`ai-proxy`, `rolling-context`,
  `weekly-report`, `morning-alert`) read fields by name from the JSON
  snapshot built by `AiCoachRepository.buildAiContext`. F3-1.1
  (`coach_notes` vs `coaching_notes`) was an instance of this class —
  client emitted `coaching_notes`, cloud column was `coach_notes`. The
  fix added one upward sync method. No gate prevents the NEXT instance.
- **Why class-killing**: closes the cross-system reader drift sub-class.
- **Plan**: new gate script that source-greps both
  `lib/features/ai_coach/repositories/ai_coach_repository.dart` (emit
  keys) AND every `supabase/functions/*/index.ts` (read keys from
  snapshot). Require every emitted key to have ≥1 documented consumer.
  Maintain an explicit allowlist of "intentionally one-sided" keys in
  a new `docs/snapshot_contract.yaml`.

## OI-04 — Agent reader-enumeration may have missed readers (unverified)

- **Status**: CLOSED · 2026-05-17 · subsumed by OI-01 closure (diagnose `0a1e17`)
- **Identified**: 2026-05-17 · post-merge audit comprehensiveness review
- **How closed**: OI-01's Phase 2 gate surfaced 87 undeclared readers across
  16 concepts; all resolved (14 added to `readers:` after live verification,
  67 to `reader_allow_files:`). Manifest now exhaustive vs independent grep.
- **Risk class**: unverified-claim
- **Estimated effort**: 2–3 hours
- **What's missing**: 3 parallel agents populated `reader_manifest_complete:
  true` across 41 concepts. Agent 1 (workout) explicitly reported
  Edit-tool race rejections during the parallel run; the file grew
  1683 → 3300+ lines mid-batch. `sot_registry_completeness_test.dart`
  only checks `file:line` entries resolve within file bounds — it does
  NOT verify the manifest is exhaustive vs an independent grep. There
  could be 10–20 missed readers.
- **Why class-killing**: a manifest with missing entries gives false
  confidence; the gate it backs is only as good as the manifest's
  completeness.
- **Plan**: implement OI-01's exhaustive-completeness gate (the two are
  symbiotic — OI-01's gate run against the current manifest will surface
  every missed reader as a gate failure). Audit the failures, fold them
  into the manifest, re-run until green.

## OI-05 — Obs 4 root cause unfixed (schedule.completed without exlog rows for that IST date)

- **Status**: CLOSED · 2026-05-17 · closes-diagnose `7c4e5d` · commit `<pending>`
- **Identified**: 2026-05-16 · post-+27 install observation (Obs 4)
- **Risk class**: writer/reader-drift (writer-ordering sub-class)
- **Estimated effort**: 2–3 hours
- **What's missing**: We patched the SYMPTOM in the
  `daffac` diagnose-doc — `_restoreExerciseLogs` projects
  `workout_log_id` + `day_detail_sheet` shows a snackbar on null
  receipt. The ROOT cause — why a fresh-install user has
  `schedule_<2026-05-15>.status='completed'` but no exlog rows for that
  IST date — was NOT investigated. Most likely:
  - `WorkoutScheduleService.markCompleted` flips status BEFORE exlog
    rows are committed (async ordering)
  - OR a restore-side gap where schedule completion is restored but
    the corresponding exlog rows aren't (incomplete cloud query)
  - OR the test user genuinely has a schedule completion without exlog
    rows on cloud (orphaned completion row)
- **Why class-killing**: writer-side ordering is its own drift sub-class.
  A different reader will hit the same gap differently in a future batch.
- **Plan**: (1) query cloud directly for upendraprasad19's
  `workout_schedule_completions` + matching `workout_log_exercises` for
  May 14 + May 15 — find which side is missing. (2) trace
  `markCompleted` writer ordering, ensure exlog commit precedes status
  flip OR add atomic transaction. (3) restore-side: ensure
  `_restoreScheduleCompletions` either pulls associated exlogs OR is
  ordered AFTER `_restoreExerciseLogs`.

## OI-06 — Partial UNIQUE arbiter trap audit only covered 3 tables

- **Status**: CLOSED · 2026-05-17 · closes-diagnose `9d2a47` · commit `<pending>`
- **Identified**: 2026-05-15 · APK Test #16 batch · `feedback_partial_unique_arbiter_trap.md`
- **Risk class**: writer/reader-drift (writer → DB-target sub-class)
- **Estimated effort**: 1–2 hours
- **What's missing**: Migration 064 fixed `workout_logs`,
  `workout_log_exercises`, `nutrition_logs`. Other tables with partial
  UNIQUE indexes backing `ON CONFLICT` may exist and produce 42P10
  silently. The new `check_onconflict_live_arbiter.dart` gate covers
  source-grepped upsert sites but I'm not 100% sure it covers every
  cloud table.
- **Why class-killing**: 42P10 is the silent-data-loss sub-class — rows
  fail to write but the client sees a "200 OK" via async fire-and-forget.
- **Plan**: live SQL via Supabase MCP — `SELECT tablename,
  pg_get_indexdef(indexrelid) FROM pg_indexes WHERE schemaname='public'
  AND indexdef LIKE '%WHERE%' AND indexdef LIKE 'CREATE UNIQUE%'`. For
  every match, audit `lib/core/services/sync/*.dart` for any
  `.from('<tablename>').upsert(... onConflict: ...)` call. Verify the
  onConflict arbiter columns are NOT NULL OR the index is non-partial.

## OI-07 — AI snapshot field-name contract has zero enforcement

- **Status**: CLOSED (2026-05-17 · diagnose 93aeac)
- **Identified**: 2026-05-17 · post-merge audit comprehensiveness review
- **Risk class**: enforcement-gap
- **Estimated effort**: 4 hours
- **What's missing**: `AiCoachRepository.buildAiContext()` emits ~40
  keys. Edge Functions read them by name (`snapshot.user.weight_trend`,
  `snapshot.recent_logs[0].reps_completed`, etc.). No test pins the
  contract. The 9th writer/reader drift instance was exactly this
  (coach_notes upward sync).
- **Why class-killing**: closes the implicit-cross-system-contract
  sub-class. OI-03 is the gate; THIS issue is the manifest the gate
  reads from.
- **Plan**: create `docs/snapshot_contract.yaml` listing every emitted
  key with type + consumer Edge Functions. Run independent greps on
  both sides to populate. Then OI-03's gate enforces it.
- **Closure** (2026-05-17, diagnose `93aeac`):
  - `docs/snapshot_contract.yaml` shipped (530 lines, 48 emitted keys
    + 4 extra server-written keys + 11 orphan_readers debt entries).
  - Every reader citation manually verified against actual Edge
    Function code (per `feedback_audit_findings_require_live_verification.md`).
  - Self-consistency pinned by
    `test/contracts/snapshot_contract_self_consistency_test.dart` (5
    tests).
  - Surfaced 11 orphan_readers (morning-alert / streak-guardian /
    protein-gap-alert reading fields buildAiContext doesn't emit) as
    documented debt — handed to OI-03 / next-batch remediation.
  - Gate enforcement (OI-03) remains OPEN as planned (separate batch).

## OI-08 — PR per-set MAX semantic duplicated across 2 files (not centralized)

- **Status**: CLOSED · 2026-05-17 · subsumed by OI-02 closure (diagnose `8d85c2`) · commit `<pending>`
- **Identified**: 2026-05-17 · post-merge audit comprehensiveness review
- **Risk class**: architecture-gap
- **Estimated effort**: 1–2 hours (actual: rolled into OI-02 batch)
- **What was missing**: This batch fixed `loadAllExercisePRs` (canonical
  PR reader) AND added `_bestPerSetReps` / `_bestPerSetDuration`
  helpers as file-private functions in `train_screen.dart`. Two
  implementations of the same semantic; a third callsite was likely
  to re-implement.
- **How closed**: Subsumed by OI-02. The workout slice of the new
  `WorkoutReadService` (`bestPerSetReps`, `bestPerSetDuration`,
  `bestPerSetWeight` static methods on
  `lib/core/services/workout_read_service.dart`) IS the centralisation
  OI-08 called for. `train_screen.dart` file-private helpers DELETED;
  `WorkoutRepository.loadAllExercisePRs` delegates. Diagnose-doc:
  `docs/diagnoses/2026-05-17-oi-02-read-services-8d85c2.md`.

## OI-09 — `restore_completeness` enforcement is writer-side only

- **Status**: CLOSED · 2026-05-17 · closes-diagnose `4dd7e2` · commit `<pending>`
- **Identified**: 2026-05-17 · post-merge audit comprehensiveness review
- **Risk class**: enforcement-gap
- **Estimated effort**: 2 hours
- **What's missing**: `restore_completeness_writes_test.dart` verifies
  every writer's Hive prefix has a `_restoreXxx` method. It does NOT
  verify the restored data matches the SHAPE the canonical reader
  expects. Today's `workout_log_id` restore projection gap was an
  instance — `_restoreExerciseLogs` wrote `exlog_*` rows but didn't
  include `workout_log_id`, which the canonical receipt reader filters
  on. Restore round-trip was incomplete.
- **Why class-killing**: closes the restore-fidelity sub-class. Test
  coverage today is "did we call a restore method", not "does the
  restored row contain every field the reader expects".
- **Plan**: per-concept contract test that writes a fresh row via
  canonical writer, syncs to cloud, wipes Hive, runs restore, then
  diffs the restored row's keys against the original writer output.
  Every writer-emitted key must round-trip. Whitelist legitimate
  exceptions (e.g., transient fields, fire-and-forget telemetry).

## OI-10 — Cross-account guard `authUserIdTokenProvider` inheritance is manual

- **Status**: CLOSED · 2026-05-17 · closes-diagnose `3a7c1e` · commit `<pending>`
- **Identified**: 2026-05-17 · post-merge audit comprehensiveness review
- **Risk class**: enforcement-gap (slow-drift)
- **Estimated effort**: 1 hour
- **What's missing**: The 56 user-scoped providers from commit `c4055a`
  watch `authUserIdTokenProvider`. New providers added later don't
  auto-inherit. `auth_invalidation_contract_test.dart` exists but
  maintains an exempt list manually.
- **Why class-killing**: closes the cross-account leak sub-class —
  pre-c4055a a sign-out + new sign-in could leak the prior user's data
  through cached Riverpod state. The fix added the watch to existing
  providers. The drift risk is a new provider being added without the
  watch, silent until a user encounters the leak.
- **Plan**: extend the contract test — source-grep
  `lib/features/*/providers/` for `NotifierProvider|FutureProvider|StreamProvider`
  declarations. For each, verify the build method contains
  `ref.watch(authUserIdTokenProvider)` OR appears on an explicit exempt
  list in the test file. Today the test enforces a known set; expand
  it to enforce the OPEN set.

---

## OI-11 — Cron Edge Function operational health (live audit)

- **Status**: CLOSED · 2026-05-17 · commit `<pending>`
- **Identified**: 2026-05-17 · audit-comprehensiveness review
- **Risk class**: enforcement-gap (operational)
- **Estimated effort**: ~3 hours (actual: ~1.5 hours)
- **How closed**: (1) live SQL audit via pg_cron + Edge Function logs
  showed `pr-detection`, `evaluate-rank-promotions`, `clean-orphan-media`,
  and `promote-community-item` were all running on stale deploys (source
  had JWT-decode auth via `_shared/cron_auth.ts` but the deployed
  versions still had the brittle env-equality compare from before
  audit 2026-05-16 E.14.C). (2) `promote-community-item` source still
  had the literal `token === SUPABASE_SERVICE_ROLE_KEY` compare —
  retrofitted to `isAuthorizedCronCall(req)` (JWT signature decode +
  role-claim check). (3) all 4 functions redeployed (v5/v5/v4/v9 in
  pass 1, then v6/v6/v5/v10 after telemetry wiring in pass 2). (4) post-
  deploy SQL confirmed `proactive_pr_detection` jobid 9 fires 2/0
  succeeded/failed in the last 30 minutes; `morning_alert_deliver_early`
  jobid 17 also recovered (was flagged still-401-ing in pre-batch
  memory — Vault refresh and own deploys together cleared it).
- **Follow-up tracked here**: morning-alert 200-but-empty mystery
  (notifications_inbox=0, proactive_pushes=0 since deploy) is now
  observable via OI-15 cron_call_log — next 24h of telemetry will
  show whether the function returns 200 with empty payload (logic
  bug) vs returns 200 after correctly skipping (no eligible users).
  Re-open as OI-19 if telemetry shows persistent 200-with-empty.
- **Closes**: no diagnose-doc required (operational deploy, not a code
  bug fix per CLAUDE.md rule 22). The retrofit of
  `promote-community-item` is folded into the audit 2026-05-16 E.14.C
  scope (already documented).
- **What's missing**: Prior session flagged `morning_alert_deliver_early`
  still 401-ing post-Vault refresh — never end-to-end verified. 18+
  cron Edge Functions deployed; we only confirmed `pr-detection`
  resumed 200s after the 2026-05-12 Vault fix. The other 17 may be
  silently 401-storming + logging "succeeded" in `pg_cron.job_run_details`
  (which lies for `Bearer null` cases). The c-4-gated functions also
  use brittle env-equality JWT compare which drifts when the
  service-role key rotates server-side.
- **Why class-killing**: closes the silent-cron-failure sub-class.
  Same shape as F3-1.1 (silent personalization degradation) but for
  ANY cron-driven feature: streak-guardian, plateau-alert,
  re-engagement, weekly-recap-ready, evaluate-rank-promotions,
  morning_alert_*, protein-gap-alert, i-see-you-callout, etc.
- **Plan**: (1) live SQL — last 7 days of `cron.job_run_details` per
  job, success/fail counts. (2) for any job with >0 failures, hit
  the function endpoint with the cron's exact Bearer + verify 200.
  (3) for any function still on env-equality JWT compare, retrofit
  to `_shared/cron_auth.ts` JWT-decode pattern (already used by 10
  functions per audit 2026-05-16 E.14.C). (4) gate script
  `scripts/check_cron_auth_jwt_decode.dart` source-greps every cron
  Edge Function for the JWT-decode helper usage. (5) live cron
  telemetry table (OI-15 deliverable) wired to record actual run
  results so `pg_cron.job_run_details` is no longer the only oracle.

## OI-12 — RLS policy audit + contract test (user_id scoping)

- **Status**: CLOSED · 2026-05-17 · commit `<pending>`
- **Identified**: 2026-05-17 · audit-comprehensiveness review
- **Risk class**: privacy / security
- **Estimated effort**: ~2 hours (actual: ~1 hour)
- **How closed**: live `pg_policies` + `pg_class` audit of all 47
  public-schema tables surfaced **0 P0 cross-user-read vectors**.
  Every user-scoped table that exposes read/write to authenticated
  callers scopes via `auth.uid() = user_id` (or `auth.uid() = id` for
  `users`, `auth.uid() = reviewer_id` for `community_reviews`,
  `auth.uid() = referrer_id OR auth.uid() = referee_id` for
  `referral_redemptions`, or `EXISTS` join to the parent table for
  `nutrition_log_items` / `template_exercises`). All 47 tables have
  RLS enabled. 2 P1 functional gaps closed via migration 069:
  (a) `client_errors` had only an INSERT policy — added
  `client_errors_select_own` so users can read their own telemetry
  rows. (b) `coach_memory` + `rank_promotions` are missing DELETE
  policies — deliberately left as-is per product design (append-only
  history). 5 P2 advisory findings documented (subscriptions writes
  through Edge Functions, `referral_redemptions` writes via RPC,
  `promo_code_uses` defensive INSERT-deny, `community_reviews`
  intentionally-public reads, `promo_codes.is_active=true` rows
  enumerable by authed callers — flagged for product decision).
- **Closes**: migration `069_oi_batch_closures.sql` section A. No
  diagnose-doc (no bug-fix commit).
- **What's missing**: Never systematically audited. ~30 of 46
  public-schema tables are user-scoped. Each MUST have an RLS policy
  that restricts read to `auth.uid() = user_id` (or equivalent).
  Permissive `USING (true)` policies or missing-policy tables would
  let one user read another user's data via direct PostgREST call
  with a valid JWT. This is much worse than the writer/reader drift
  class — it's a privacy leak, not a UX glitch.
- **Why class-killing**: closes the cross-account-read-via-PostgREST
  sub-class. Client-side cross-account guards (HiveUserSession +
  OI-10 authUserIdTokenProvider) only protect the LOCAL cache; cloud
  reads are gated only by RLS.
- **Plan**: (1) live SQL — `pg_policies` enumerate every policy on
  every user-scoped table; classify as user-scoped / open-read /
  service-role-only. (2) any table missing a policy or with
  `USING (true)` for `SELECT` → fix via migration. (3) regression
  test `test/contracts/rls_policy_coverage_test.dart` lists the
  expected policy shape per table and source-greps the migration
  files for coverage. (4) one-off live verification: sign in as
  user A, attempt to read user B's rows via direct PostgREST — must
  return 0 rows.

## OI-13 — Integration test skip list investigation

- **Status**: CLOSED · 2026-05-17 · commit `<pending>` (verified
  no-action — skip backlog is intentional + already governed)
- **Identified**: 2026-05-17 · audit-comprehensiveness review
- **Risk class**: test coverage gap
- **Estimated effort**: ~2 hours (actual: ~30 min agent audit)
- **How closed**: Audit catalogued 74 skipped tests. **All 64**
  integration tests carry `skip: 'Phase 7 scaffold — needs <device CI
  / Razorpay test mode / Supabase Auth test mode>'` annotations and
  are governed by `test/contracts/phase7_integration_scaffolds_present_test.dart`
  (which enforces every scaffold file exists + every test in it is
  skip-annotated until Phase 8 device-CI harness lands). The 4
  `markTestSkipped` calls in `test/edge_functions/pgvector_test.dart`
  gracefully skip when `match_memories` RPC or `memory_embeddings`
  table is not deployed — design-intended. 2 unit-level skips in
  `test/features/ai_coach/tool_dispatcher_test.dart` are covered by
  provider-level tests. **No unjustified skips found.** Phase 8
  device-CI harness is a separate scoped initiative (not an audit
  follow-up). Top-3 highest-impact backlog skips:
  `delete_account_e2e_test.dart` (irreversible DPDP §17 flow),
  `razorpay_purchase_flow_test.dart` (revenue-critical),
  `ai_coach_tools_e2e_test.dart` (20-tool coverage).
- **Closes**: no diagnose-doc (no bug fix; existing contract test
  already governs the scaffolds).
- **What's missing**: `flutter test` reports 2 skipped tests (was 11
  pre-OI-09). Skipped tests since Test #11 (2026-05-04) at least.
  Never investigated WHY they skip. If they cover real flows
  (workout end-to-end, payment, photo upload, restore), those flows
  have ZERO automated coverage.
- **Why class-killing**: closes the "tests-exist-but-don't-run"
  invisible coverage gap. A `flutter test` green is misleading if it
  silently skips the riskiest flows.
- **Plan**: (1) `flutter test --reporter expanded 2>&1 | grep -A2
  SKIPPED` — enumerate the 2 currently-skipped tests + reason. (2)
  for each: either un-skip (and fix what was blocking it), or add a
  new OI documenting why it's deferred. (3) regression test
  `test/contracts/no_unjustified_skips_test.dart` — fail if any test
  has `skip:` without a `// SKIP_REASON: <OI-NN>` annotation citing
  an open OI.

## OI-14 — Edge Function input-validation parity audit

- **Status**: CLOSED · 2026-05-17 · commit `<pending>`
- **Identified**: 2026-05-17 · audit-comprehensiveness review
- **Risk class**: abuse / cost / security
- **Estimated effort**: ~4 hours (actual: ~1 hour agent audit + live
  verification of agent claims)
- **How closed**: Audit covered all 18 primary + 12 newer Edge
  Functions across 5 hardening lenses (JWT validation, input size
  limits, SSRF guards, error sanitization shape, rate limiting).
  Strong baseline: every user-facing function validates JWT via
  `auth.getUser(token)`; every cron function uses
  `isAuthorizedCronCall(req)` from `_shared/cron_auth.ts`; all 18
  functions return the canonical `{error, request_id}` shape on
  5xx; `ai-media-proxy` is the only function fetching server-side
  URLs and has the Storage-prefix-only SSRF guard. Per
  `feedback_audit_findings_require_live_verification.md`, the agent's
  P1 finding (`assess-body-composition` missing `request_id`) was
  re-verified against `assess-body-composition/index.ts:189-194` —
  the catch block DOES generate and return `request_id`. **False
  alarm — closed as no-action.** The 3 P2 findings around
  unbounded snapshot/profile JSON in `beat-my-coach`,
  `future-prediction`, and `daily-snapshot` are real but operational-
  risk-only (cron-gated or optional-JWT callsites; not user-attack
  vectors). Tracked as OI-20 follow-up rather than fixed this batch
  to avoid breaking legitimate large-snapshot flows without testing.
- **Closes**: no diagnose-doc (no bug fix shipped this batch).
- **What's missing**: Hardened `ai-proxy` + `ai-media-proxy` (message
  5K cap, image 5MB cap, SSRF allowlist, rate limits). The other 16+
  Edge Functions were never audited for the same shape. Candidates
  with likely gaps: `validate-promo` (input length cap?),
  `verify-payment` (replay window?), `redeem-referral` (code-shape
  validation?), `delete-account` (re-validation of token?),
  `assess-body-composition` (image size cap?), `beat-my-coach`,
  `daily-snapshot`, `future-prediction`, `weekly-report`.
- **Why class-killing**: closes the per-function abuse-vector class.
  One unprotected endpoint with rate-limit gap → abuse → Gemini /
  Storage cost spike → ops emergency.
- **Plan**: (1) enumerate all `supabase/functions/*/index.ts`. (2)
  for each: verify JWT auth (auth.getUser) + input length caps +
  rate limits + error-shape normalisation (return {error,
  request_id}). (3) source-grep regression test
  `test/contracts/edge_function_input_validation_parity_test.dart`
  asserts every Edge Function has: a JWT auth call, a content-length
  check (if it accepts body), a try/catch with request_id in the
  500 response. (4) any function failing the gate → harden in this
  batch.

## OI-15 — Cron telemetry / observability beyond pg_cron

- **Status**: CLOSED · 2026-05-17 · commit `<pending>`
- **Identified**: 2026-05-17 · audit-comprehensiveness review
- **Risk class**: operational visibility
- **Estimated effort**: ~2 hours (actual: ~2 hours)
- **How closed**: (1) verified `cron_call_log` table exists (migration
  068) with the right schema and 0 rows + no policies. (2) created
  `supabase/functions/_shared/cron_telemetry.ts` exporting
  `logCronStart(name) → id` + `logCronEnd(id, status, opts)`.
  Failures inside the telemetry call itself are swallowed (try/catch +
  debug log) so cron functions never 500 on telemetry breakage. Error
  summaries capped at 1000 chars. (3) wired the helper into 4 cron
  functions already redeployed this batch: `pr-detection`,
  `evaluate-rank-promotions`, `clean-orphan-media`,
  `promote-community-item` (v6/v6/v5/v10). (4) migration 069 section B
  scheduled `cron_call_log_cleanup_daily` at 03:30 UTC — runs
  `public.cleanup_cron_call_log()` which deletes rows older than 7
  days. (5) **remaining 8 cron Edge Functions** (morning-alert,
  morning_alert_deliver_late, morning_alert_deliver_early,
  rolling-context, streak-guardian, weekly-recap-ready, weekly-recalc,
  compute-coach-signals + the 5 newer proactive triggers) NOT yet
  wired — tracked as OI-21 follow-up so they go through the same
  helper pattern incrementally without bundling a huge deploy into
  this batch.
- **Closes**: `supabase/functions/_shared/cron_telemetry.ts` +
  migration `069_oi_batch_closures.sql` section B. No diagnose-doc
  (new helper module, not a bug fix).
- **What's missing**: Migration 068 added `cron_call_log` table —
  empty per baseline. Are cron jobs actually writing to it? If
  empty, the table is a façade with no producer.
  `pg_cron.job_run_details` reports HTTP-dispatch success — it does
  NOT report the response status. So a function returning 401 looks
  identical to a function returning 200 in `job_run_details`.
- **Why class-killing**: makes the silent-cron-failure sub-class
  (OI-11's class) visible without manual SQL forensics. Wired
  correctly, dashboards can alert on >0 cron 401s per day.
- **Plan**: (1) verify whether any Edge Function INSERTs to
  `cron_call_log`. (2) if no — wire it into `_shared/cron_auth.ts`
  so every cron-authenticated call records (function_name,
  invoked_at, response_status, duration_ms, error_text). (3)
  retention policy (delete rows >30d, keep rolling window).
  (4) regression test `test/contracts/cron_telemetry_logging_test.dart`
  source-greps every cron Edge Function for the logging call.

## OI-16 — ProGuard / R8 + native crash signal

- **Status**: CLOSED · 2026-05-17 · commit `<pending>` (verified
  no-action — minification is not enabled, so keep rules unneeded)
- **Identified**: 2026-05-17 · audit-comprehensiveness review
- **Risk class**: post-ship diagnosability
- **Estimated effort**: ~2 hours (actual: ~30 min agent audit + ~5 min
  live verification of agent claims)
- **How closed**: Agent flagged "P0: no keep rules for Hive / Riverpod
  / Razorpay / OneSignal / Supabase". Per
  `feedback_audit_findings_require_live_verification.md`, verified by
  reading `android/app/build.gradle.kts:67-79`: the `release` buildType
  declares `proguardFiles(...)` but does **NOT** set `minifyEnabled =
  true`. Flutter's default for release builds is `minifyEnabled =
  false`. Therefore R8 does NOT minify/obfuscate the APK; keep rules
  are dormant. APKs +25 and +26 ship without crashes for this exact
  reason. **Agent finding was a false alarm.** Crashlytics gradle
  plugin v3.0.2 IS wired (build.gradle.kts:10) which auto-uploads
  mapping + native debug symbols on release builds; first-run
  verification would require an actual production crash, deferred as
  post-launch ops work (OI-22). Signing config for prod flavor verified
  present (build.gradle.kts:56-65); falls back to debug keystore when
  `key.properties` is absent.
- **Closes**: no diagnose-doc (no fix shipped; verified design).
- **What's missing**: Crashlytics is wired but we haven't verified:
  - Obfuscated stack traces resolvable (symbols uploaded)
  - Crash-free user rate baseline
  - Native crash signal coverage (Flutter engine crashes)
  - ProGuard/R8 rules don't strip required reflection paths
- **Why class-killing**: if obfuscation strips symbols, a post-+28
  crash report reads `unknown.a(b.dart:42)` and we can't diagnose
  ANYTHING in production.
- **Plan**: (1) verify
  `android/app/build.gradle.kts` has the Flutter ProGuard rules
  included. (2) check Crashlytics dashboard for current crash-free
  user rate + verify symbols uploaded for +27. (3) trigger a known
  test crash in a debug build and verify it surfaces in Crashlytics
  with resolved frames. (4) add a build-apk Gate that fails the
  build if `mappingFile` is missing from the AAB.

## OI-17 — Hive box compaction operational health

- **Status**: CLOSED · 2026-05-17 · commit `<pending>` (verified
  GREEN — no action needed)
- **Identified**: 2026-05-17 · audit-comprehensiveness review
- **Risk class**: long-term performance
- **Estimated effort**: ~1 hour (actual: ~30 min agent audit)
- **How closed**: Audit verified all 5 health items: (1) observer
  registration (`init()` line 83), (2) 7-day gate via
  `configBox['last_compact_at']` (line 128-135), (3) box coverage —
  the 8 mutation-heavy boxes (user / workout / nutrition / health /
  custom / coach / sync / **notifications**) are correctly compacted;
  CLAUDE.md §19 line "7 mutation-heavy boxes" is stale (was true
  before `notificationsBox` was added to the compaction list) — note
  for next CLAUDE.md edit pass, not a bug. (4) telemetry — per-box
  and global error capture via `ErrorTelemetry.recordNonFatal` with
  reasons `hive_service_maybe_compact_box` / `hive_service_maybe_compact`.
  (5) race-condition analysis with `HiveUserSession.openForUser` —
  narrow window exists (compactor reads `currentOwnerFullId` once per
  cycle, signOut could happen mid-iteration), but `_sessionLock`
  serializes session mutations and `Hive.isBoxOpen()` check at line
  150 protects against compacting unopened boxes. Existing 2026-05-11
  fix to `_openForUserLocked` keeps this stable in production. **GREEN
  overall.** No fix needed.
- **Closes**: no diagnose-doc (verification only).
- **What's missing**: `HiveService` runs compaction every 7 days on
  `AppLifecycleState.paused`. Never verified the compaction call
  actually executes or that the gate (`configBox['last_compact_at']`)
  is being updated. If broken silently, box files grow unbounded over
  months → slow cold-start, eventual storage exhaustion on low-end
  devices.
- **Plan**: (1) integration test that simulates 7-day-old
  `last_compact_at` + `AppLifecycleState.paused` and asserts compact
  ran. (2) telemetry op-type `hive_compaction_ran` on success +
  `hive_compaction_skipped` with reason on no-op. (3) startup log
  line with current box file sizes (visible in client_errors via
  log-client-error for the first launch after each cold start).

## OI-18 — Storage bucket cost + orphan-photo cleanup health

- **Status**: CLOSED · 2026-05-17 · commit `<pending>`
- **Identified**: 2026-05-17 · audit-comprehensiveness review
- **Risk class**: operational cost
- **Estimated effort**: ~1.5 hours (actual: ~1 hour)
- **How closed**: Live storage audit found **4 buckets** (`avatars`,
  `banners`, `chat-media`, `progress-photos`) totalling 20 objects /
  4.01 MB — far under 1 GB free tier; estimated monthly cost $0. **0
  orphans** across queried buckets. **0 stale `progress_photos` rows**.
  `clean_orphan_media_daily` cron jobid 18 registered, scheduled
  `0 3 * * *`, last 10 dispatches succeeded (per pg_cron) — actual
  HTTP response now observable via OI-15 `cron_call_log` after this
  batch's redeploy. **4 findings, scope-rated**:
  (a) **`coach-media` bucket referenced by `delete-account` Edge
  Function purge step does not exist** — purge silently no-ops on
  every account deletion; resolution requires product decision
  (create bucket OR drop reference). Tracked as OI-23 follow-up.
  (b) `avatars` + `banners` buckets are PUBLIC with no MIME allowlist
  + no size cap — RLS-dependent hardening gap; bucket-level caps
  require separate Storage policy migration; tracked as OI-24.
  (c) `progress-photos` bucket also lacks bucket-level size/MIME
  caps; client-side caps exist in CLAUDE.md §10 — same OI-24 scope.
  (d) Storage cost monitoring trivial at current scale; no action.
- **Closes**: no diagnose-doc (audit + verification; deferred fixes
  tracked as separate OIs with explicit rationale per
  `feedback_no_deferrals.md` exception clause — scope of bucket
  policy migration is non-trivial and would block this batch).
- **What's missing**: Progress photos + chat-media buckets accumulate
  uploads. `delete-account` purges on hard delete. `clean-orphan-media`
  cron exists — never verified when it last successfully ran or how
  it identifies orphans. Symptom if broken: bucket size + cost grow
  unbounded.
- **Plan**: (1) live query — `pg_cron.job_run_details` for
  `clean-orphan-media` last 30 days success rate. (2) read the
  function source and verify the orphan-detection logic
  (presumably: blob URLs in Storage with no referencing row in
  `progress_photos` or `ai_coach_interactions.media_url`). (3) live
  storage size query via Supabase MCP if possible (or skip if
  function-only). (4) regression test asserting the cron is
  registered + the function exists + the orphan-detection query
  shape matches the schema.

## OI-21 — Wire cron_telemetry into remaining 8 cron Edge Functions

- **Status**: CLOSED · 2026-05-17 · commit `<pending>` (10 functions
  wired in same batch as OI-23/OI-24)
- **Identified**: 2026-05-17 · OI-15 closure had scope-capped to the
  4 cron functions redeployed for OI-11
- **Risk class**: operational visibility (incremental)
- **Estimated effort**: ~1.5 hours (actual: ~45 min — agent did the
  10 source edits in parallel)
- **How closed**: Agent applied the canonical 4-step pattern from
  `pr-detection` to 10 remaining cron Edge Functions:
  `morning-alert`, `re-engagement`, `plateau-alert`, `protein-gap-alert`,
  `workout-window-closing`, `i-see-you-callout`, `rolling-context`,
  `streak-guardian`, `weekly-recap-ready`, `expiry-reminder`. Each got:
  (1) `import { logCronStart, logCronEnd }`, (2) `await logCronStart`
  after auth gate, (3) `logCronEnd(_, "success", ...)` before every
  HTTP-200 return, (4) `logCronEnd(_, "failed", ...)` in every catch
  block. Spot-verified via `grep -c logCronStart\|logCronEnd` — 63
  occurrences across 14 functions + 1 helper module. Contract test
  `test/contracts/cron_telemetry_adoption_test.dart` extended from
  17 → 57 tests; all passing. 10 deploys via host-shell API
  (all HTTP 201, version bumps recorded above). The 14 cron
  Edge Functions now all write to `cron_call_log` for every
  invocation; 7-day retention via `cleanup_cron_call_log` daily 03:30
  UTC (migration 069 section B).
- **Coverage gap remaining**: `compute-coach-signals` (jobid 8) and
  `morning_alert_generate` (jobid 5) have `null` fn_slug per the
  cron registry — they invoke Postgres RPCs not Edge Functions. Not
  in scope for this gate. Anything that calls a Postgres function
  directly is observable via Postgres logs without per-function
  telemetry.
- **Closes**: no diagnose-doc (operational helper expansion, not a
  bug fix).

## OI-23 — `coach-media` Storage bucket missing (founder decision)

- **Status**: CLOSED · 2026-05-17 · commit `<pending>` · migration 070A
- **Identified**: 2026-05-17 · OI-18 audit surfaced `delete-account`
  Edge Function references `coach-media/` bucket which did not exist
- **Risk class**: cleanup-fidelity (silent no-op in delete-account
  purge) + future-feature blocker
- **Estimated effort**: ~30 min (actual: ~20 min)
- **How closed**: Founder decided 2026-05-17: "i intend to store
  coach uploaded media. We ask user does he want to store the pic
  for future reference and on consent we save it." Migration 070
  section A creates the bucket: `coach-media` private + 5 MB cap +
  image/jpeg|png|webp MIME allowlist. Owner-only RLS policies added
  for SELECT / INSERT / DELETE mirroring `progress_photos` shape
  (`(storage.foldername(name))[1] = (auth.uid())::text`). Path
  layout `<user_id>/<filename>` per CLAUDE.md §19 image-upload
  convention. **Consent UI flow** is a separate follow-up (deferred
  client-side work tracked as OI-25 below): user uploads to
  `chat-media` first (transient, AI analysis), then on user consent
  app copies blob to `coach-media` for long-term storage. Live
  verification: `SELECT * FROM storage.buckets ORDER BY id` shows
  all 5 buckets with correct caps + MIME lists.
- **Closes**: migration `070_coach_media_bucket_and_caps.sql`
  section A. No diagnose-doc.

## OI-24 — Storage bucket-level size + MIME caps

- **Status**: CLOSED · 2026-05-17 · commit `<pending>` · migration 070B
- **Identified**: 2026-05-17 · OI-18 audit
- **Risk class**: abuse / cost / defense-in-depth
- **Estimated effort**: ~45 min (actual: ~10 min — bundled into
  migration 070)
- **How closed**: Migration 070 section B applies bucket-level
  `file_size_limit` + `allowed_mime_types` to all 4 pre-existing
  buckets that lacked them:
  - `avatars`: 1 MB cap, image-only
  - `banners`: 2 MB cap, image-only
  - `progress-photos`: 8 MB cap, image-only (PRO photos up to
    3000×3000 @ 95% quality per CLAUDE.md §10)
  - `chat-media`: 5 MB cap, image-only (matches
    `ai-media-proxy` server-side `MAX_IMAGE_BYTES`)
  Storage REST API enforces these at the gateway. Any rooted /
  malicious client can no longer bypass client-side caps to upload
  arbitrary files. Live verification post-migration: all 5 buckets
  now have non-null `file_size_limit` + 3-element `allowed_mime_types`.
- **Closes**: migration `070_coach_media_bucket_and_caps.sql`
  section B. No diagnose-doc.

## OI-26 — razorpay-webhook `supabaseClient` TDZ on every non-idempotent-skip path (PAYMENT-BLOCKING P0)

- **Status**: CLOSED · 2026-05-17 · diagnose `9a7c14` · razorpay-webhook v17→v18 deployed
- **Identified**: 2026-05-17 evening · Hermes audit F1 · verified by reading `supabase/functions/razorpay-webhook/index.ts:196-431` directly
- **Risk class**: payment-blocking production bug · combined with OI-27 = user pays + never unlocks PRO
- **Estimated effort**: ~30 min (move single `const` declaration) + ~1 hour regression test + ~10 min deploy
- **What's broken**: `const supabaseClient = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY);` is declared on line 431. It is USED on line 301 (`await supabaseClient.from("subscriptions").select("id").eq("razorpay_payment_id", razorpayPaymentId).maybeSingle()`) — both inside the same `serve(async (req) => {...})` handler that starts line 196. Execution flows top-down in the same function body → line 301 hits the SELECT before line 431's `const` initializer runs → temporal dead zone → `ReferenceError: Cannot access 'supabaseClient' before initialization` is thrown. The H-19 idempotency pre-SELECT (added per audit-2026-05-11 comment at lines 294-300) was correctly hoisted ABOVE auto-capture but NOT above its own dependency on `supabaseClient`. Webhook fails before any subscription write. Razorpay retries for 24h with the same TDZ.
- **Fix**: Move line 431 `const supabaseClient = createClient(...)` to immediately after the user_id UUID-validation block (currently before line 431) but BEFORE line 294's H-19 comment. Single-line move. Re-deploy via host-shell `node .claude/deploy_via_api.js dedsavbjuwgarrhphgnl razorpay-webhook .claude/_payload_razorpay-webhook.json false`.
- **Regression test (planned)**: `test/contracts/razorpay_webhook_runtime_test.dart` invokes the handler with a synthetic `payment.captured` event and asserts no `ReferenceError` (today the test would catch the TDZ before deploy). Plus a contract test that source-greps the file and asserts `const supabaseClient = createClient` appears BEFORE the first occurrence of `await supabaseClient.from`.
- **Diagnose-doc (planned)**: `docs/diagnoses/2026-05-17-oi-26-razorpay-webhook-tdz-<hex>.md`.
- **Why missed today**: lens L21 (Edge Function semantic correctness) did not exist; audit OI-14 covered input validation only, not control flow.

## OI-27 — verify-payment upserts subscription without `razorpay_signature` (NOT NULL since migration 052) — PAYMENT-BLOCKING P0

- **Status**: CLOSED · 2026-05-17 · diagnose `b3e052` · verify-payment v12→v13 deployed (sentinel `verified_via_api:<12-hex>` approach)
- **Identified**: 2026-05-17 evening · Hermes audit F2 · verified via subagent quote of migration 052:77-79 + verify-payment lines 410-439
- **Risk class**: payment-blocking · combined with OI-26 = both webhook AND fallback fail → user pays + never unlocks PRO
- **Estimated effort**: ~1 hour (decide signature source) + ~1 hour regression test + ~10 min deploy
- **What's broken**: Migration 052 (2026-05-13) executed `ALTER TABLE public.subscriptions ALTER COLUMN razorpay_signature SET NOT NULL` (lines 77-79). verify-payment Edge Function's subscription upsert payload (lines 410-439) sends `razorpay_payment_id` + `razorpay_order_id` but NEVER `razorpay_signature` — because verify-payment validates payment via Razorpay's REST API rather than HMAC, so there's no signature to send. After migration 052, every fallback path (when webhook is slow or fails) throws Postgres 23502 (`not_null_violation`).
- **Fix options**: (a) Send a verified-via-api sentinel string into `razorpay_signature` (e.g. `"verified_via_api:<short_hex>"`); the schema is permissive about content. (b) Alter migration 052 to make `razorpay_signature` nullable + add a CHECK constraint that requires it OR `verified_via='razorpay_api'`. (a) is faster; (b) is cleaner. Recommend (a) for the same-day P0 ship + (b) as a follow-up.
- **Regression test (planned)**: `test/contracts/verify_payment_payload_completeness_test.dart` asserts the upsert payload includes every NOT NULL column declared in the live schema (queries `information_schema.columns` for `subscriptions WHERE is_nullable='NO'`).
- **Diagnose-doc (planned)**: `docs/diagnoses/2026-05-17-oi-27-verify-payment-not-null-<hex>.md`.
- **Why missed today**: lens L22 (schema-vs-payload parity) did not exist. Migration 052 was applied 4 days ago; nobody grepped every callsite that writes to `subscriptions`.

## OI-28 — ai-media-proxy SSRF: service-role fetch of any user's Storage URL leaks cross-user images (P1)

- **Status**: CLOSED · 2026-05-17 · diagnose `5e055f` · ai-media-proxy v17→v18 deployed
- **Identified**: 2026-05-17 evening · Hermes audit F3 · verified via subagent quote of `ai-media-proxy/index.ts:163-176`
- **Risk class**: privacy / DPDP / cross-user data leak · affects progress photos + body comp + food photos + AI coach media
- **Estimated effort**: ~3 hours (refactor schema + 4 client callsites + contract test)
- **What's broken**: ai-media-proxy validates only that the supplied URL starts with `${SUPABASE_URL}/storage/v1/object/` (line ~164). It then fetches the URL with `Authorization: Bearer ${SUPABASE_SERVICE_ROLE_KEY}` (line ~175). Service role bypasses Storage RLS. Any authenticated user can supply ANOTHER user's private Storage URL and the function will fetch + forward the bytes to Gemini → response. Possible exfiltration vector if attacker can enumerate or guess path layouts.
- **Fix**: Refactor request schema from `{imageUrl}` to `{bucket, path}`. Assert `path.startsWith('${authenticatedUserId}/')` BEFORE the service-role fetch (the `${userId}/...` convention is already enforced by RLS on writes — applying the same prefix on reads aligns with it). Update client callsites in `AiService._directMediaHttpCall` + `_directHttpCall` + any other invokers. Pin with `test/contracts/ai_media_proxy_user_scope_test.dart`.
- **Regression test (planned)**: simulate request from user A with path `<userB>/<file>` and assert 403 + no Storage fetch invocation.
- **Diagnose-doc (planned)**: `docs/diagnoses/2026-05-17-oi-28-ai-media-proxy-ssrf-<hex>.md`.
- **Why missed today**: lens L23 (service-role authz defense-in-depth) did not exist. OI-12 RLS audit was table-level only — verified policies exist on tables but didn't audit service-role bypass paths in Edge Functions.

## OI-29 — verify-payment ownership check is fail-open when `payment.notes.user_id` absent (P1)

- **Status**: CLOSED · 2026-05-17 · diagnose `c8f229` · verify-payment v12→v13 deployed (same deploy as OI-27)
- **Identified**: 2026-05-17 evening · Hermes audit F4 · verified via subagent quote of `verify-payment/index.ts:355-368`
- **Risk class**: payment entitlement bypass · severity tempered by amount-derived plan + JWT-extracted userId becoming the row owner
- **Estimated effort**: ~15 min (single guard) + ~30 min regression test + ~10 min deploy
- **What's broken**: `const notesUserId = payment.notes?.user_id; if (notesUserId && notesUserId !== userId) { return 403; }` — the `&&` short-circuit means when `notes.user_id` is absent, the rejection branch is skipped and the upsert proceeds. An attacker who learns a captured Razorpay payment_id without `notes` could claim entitlement for their own JWT.
- **Fix**: Add `if (!notesUserId) { return 400 with 'Missing user_id in payment notes'; }` before the conditional. razorpay-webhook already has this exact guard at lines 406-415 — mirror the pattern. Optional belt-and-suspenders: also reject if `notesUserId` is present but is not a UUID v4 shape (already done for `userId` at lines 418-429).
- **Regression test (planned)**: include in `test/contracts/verify_payment_payload_completeness_test.dart` — simulate payload with missing `notes.user_id` and assert 400.
- **Diagnose-doc (planned)**: `docs/diagnoses/2026-05-17-oi-29-verify-payment-notes-fail-open-<hex>.md`.
- **Why missed today**: lens L23 (service-role authz defense-in-depth) did not exist.

## OI-30 — clean-orphan-media scans `coach-media` (consented retention bucket) instead of `chat-media` (transient) (P1)

- **Status**: CLOSED · 2026-05-17 · diagnose `c1ea30` · migration 071 + clean-orphan-media v5→v6 deployed
- **Identified**: 2026-05-17 evening · Hermes audit F5 · verified via subagent quote of migration 070 comments + `clean-orphan-media/index.ts:70`
- **Risk class**: silent data loss · paying users' explicitly-saved photos deleted by routine cron
- **Estimated effort**: ~1 hour (flip bucket + rename helper RPC + 1-line migration)
- **What's broken**: Migration 070 (2026-05-17, just shipped this morning under OI-23) documents `chat-media` = "transient bucket; 30-day cleanup via clean-orphan-media for free users" and `coach-media` = "long-term retention". clean-orphan-media line 70 does `.from('coach-media').remove([obj.path])`. This cleanup deletes from the WRONG bucket. The helper RPC `find_orphan_coach_media` similarly targets the wrong bucket.
- **Fix**: (1) Flip clean-orphan-media to `.from('chat-media').remove(...)`. (2) Migration: rename `find_orphan_coach_media` → `find_orphan_chat_media` (or add a new function and deprecate the old). (3) Document `coach-media` as cleanup-exempt long-term storage. (4) Re-deploy clean-orphan-media. (5) Audit what was ACTUALLY deleted from `coach-media` since OI-23 shipped this morning — fortunately OI-25 consent UI doesn't exist yet, so the bucket should be empty and no data loss has occurred YET, but verify with live query.
- **Regression test (planned)**: `test/contracts/clean_orphan_media_bucket_test.dart` source-greps the function and asserts `chat-media` is the only `.from(...)` target.
- **Diagnose-doc (planned)**: `docs/diagnoses/2026-05-17-oi-30-clean-orphan-media-wrong-bucket-<hex>.md`.
- **Why missed today**: lens L41 (cross-document semantic consistency — cleanup-cron vs migration intent) did not exist. OI-18 measured Storage state, not cleanup behavior.

## OI-31 — 5 cron Edge Functions lack `isAuthorizedCronCall(req)` auth gate (P1) — DISTINCT FROM OI-21

- **Status**: CLOSED · 2026-05-17 · diagnose `c4031b` · 3 deploys (expiry-reminder v13→v14, morning-alert v24→v25, rolling-context v13→v14) · scope narrowed to active-cron via live `cron.job` query
- **Identified**: 2026-05-17 evening · Hermes audit F6 · verified via subagent grep of 5 named files + cross-reference to `_shared/cron_auth.ts`
- **Risk class**: privilege escalation · these functions create service-role clients without verifying the caller is the cron scheduler
- **Estimated effort**: ~2 hours (5 functions × ~15 min each + redeploy)
- **What's broken**: OI-21 closure earlier today wired `logCronStart` / `logCronEnd` TELEMETRY into 14 cron functions. That is DIFFERENT from the `isAuthorizedCronCall(req)` AUTH gate. Hermes subagent counted adoption: `cron_auth.ts` helper exists, but only 11 of 36 deployed Edge Functions call it. Confirmed unwired (creating service-role clients without auth gate): `compute-coach-signals`, `expiry-reminder`, `morning-alert`, `rolling-context`, `weekly-recalc`. Likely 20 more in the same shape. If any of these is deployed with `verify_jwt=false` or misconfigured, a public caller can trigger privileged batch jobs (e.g. fan out push notifications, run AI summarization on every user, recompute all weekly reports).
- **Fix**: For each of the 5 confirmed + the additional ~20 unwired: import `isAuthorizedCronCall` from `_shared/cron_auth.ts` and `await` it as the first line after CORS handling. Mirror the pattern from `clean-orphan-media`, `pr-detection`, etc. Verify each function's `supabase/config.toml` declaration sets `verify_jwt = true` OR documents WHY it must remain `false` (e.g., razorpay-webhook needs to accept unauthenticated POSTs because Razorpay calls it).
- **Regression test (planned)**: `test/contracts/cron_auth_adoption_test.dart` — sibling to `cron_telemetry_adoption_test.dart` — source-greps every cron-triggered Edge Function and asserts both the import + the `await isAuthorizedCronCall(req)` line appear.
- **Diagnose-doc (planned)**: `docs/diagnoses/2026-05-17-oi-31-cron-auth-adoption-<hex>.md`.
- **Why missed today**: OI-15 / OI-21 charters were "cron telemetry"; auth adoption was conflated with telemetry in the tracking. Audit lens L4 needs to be split into L4a (auth) + L4b (telemetry) for the next pass.

## OI-32 — delete-account Storage purge may not be recursive (P2 — verification pending)

- **Status**: CLOSED · 2026-05-17 · diagnose `a2d0e1` · verified REAL + fixed · delete-account v2→v3 deployed
- **Identified**: 2026-05-17 evening · Hermes audit F7 · UNVERIFIED — subagent only read lines 1-150
- **Risk class**: DPDP §17 incomplete erasure · nested user-tagged paths may survive after account deletion
- **Estimated effort**: ~30 min verification + ~1 hour fix if needed
- **What's claimed**: delete-account Storage purge deletes only top-level paths `userId/file`, but nested `userId/subfolder/file` paths may survive. CLAUDE.md §16 documents the buckets purged (`progress-photos/<uid>/`, `chat-media/<uid>/`, `coach-media/<uid>/`) but does NOT specify depth handling.
- **Fix (if confirmed)**: Use Storage list with no depth limit (`storage.from(bucket).list('${uid}/', { limit: 1000 })` paginated until exhausted) → recursive remove. Or use the Storage RPC for prefix-delete if available.
- **Regression test (planned)**: `test/contracts/delete_account_storage_recursive_test.dart` — seeds nested path, runs delete-account, asserts all paths under `${uid}/` removed.
- **Diagnose-doc (planned)**: `docs/diagnoses/2026-05-17-oi-32-delete-account-purge-depth-<hex>.md` once verified.
- **First step**: read `supabase/functions/delete-account/index.ts` lines 150+ to confirm depth handling.

## OI-33 — `check_apk_size_within_bounds.dart` exits 0 when APK missing (silent CI pass) (P2)

- **Status**: CLOSED · 2026-05-17 · diagnose `c84e33` · --release flag added; default behavior unchanged
- **Identified**: 2026-05-17 evening · Hermes audit F8 · verified by direct read at lines 44-48
- **Risk class**: gate-bypass · in clean CI or wrong order pipeline, APK size validation silently passes
- **Estimated effort**: ~30 min
- **What's broken**: lines 44-48: `if (!apkFile.existsSync()) { stdout.writeln('[Gate 13] SKIP — APK not found ... Exit 0.'); exit(0); }`. The gate is invoked from `/build-apk` (after build) so missing APK SHOULD never happen — but if someone re-orders pipeline steps or runs the gate alone, it silently green-checks.
- **Fix**: Add `--release` flag that turns missing-APK into FAIL (exit 1). Default behavior unchanged (exit 0 SKIP). `/build-apk` skill invokes with `--release`. Document in script comment.
- **Regression test (planned)**: `test/scripts/check_apk_size_strict_mode_test.dart` — runs the script in a temp dir without an APK, asserts exit 1 with `--release` flag + exit 0 without.
- **Diagnose-doc (planned)**: `docs/diagnoses/2026-05-17-oi-33-apk-size-gate-strict-<hex>.md`.
- **Why missed today**: lens L24 (gate-strictness) did not exist. We never re-audited gate scripts asking "does this PASS when it should FAIL?"

## OI-34 — `check_migrations_applied.dart` compares snapshot file, not live Supabase (P2)

- **Status**: CLOSED · 2026-05-17 · diagnose `1c3401` · new `check_migrations_live.dart` shipped (companion to Gate 14)
- **Identified**: 2026-05-17 evening · Hermes audit F9 · verified by direct read at lines 11-13
- **Risk class**: gate-bypass · repo can believe migrations are applied while live Supabase differs
- **Estimated effort**: ~2 hours (write `check_migrations_live.dart` + wire into `/build-apk` Gate 14)
- **What's broken**: Script lines 11-13 carry TODO: `Wire this up to live Supabase MCP query (project dedsavbjuwgarrhphgnl) once MCP tooling is available at build time. Until then this is a snapshot-based comparison.` Current implementation reads `backups/applied_migrations.json` (manually maintained) — if the snapshot is stale or someone forgets to update it, the gate green-checks while migrations are actually unapplied.
- **Fix**: Write new `scripts/check_migrations_live.dart` that queries Supabase via service-role REST: `SELECT * FROM supabase_migrations.schema_migrations ORDER BY version`. Compare to `ls supabase/migrations/*.sql`. Fail if any local file lacks a row OR if live has unknown rows (drift in either direction). Requires service-role token at build time (already available via `supabase/.supabase/supabase access token.txt`). Keep `check_migrations_applied.dart` as offline fallback for environments without network.
- **Regression test (planned)**: integration test that seeds a mismatch and asserts FAIL.
- **Diagnose-doc (planned)**: `docs/diagnoses/2026-05-17-oi-34-migrations-live-verify-<hex>.md`.
- **Why missed today**: lens L24 (gate-strictness) didn't exist. The TODO has been visible in the script since Test #13.

## OI-35 — CLAUDE.md §2 says "21 tables", §7 header says "46 tables" — intra-document drift (P2)

- **Status**: CLOSED · 2026-05-17 · diagnose `d0c352` · CLAUDE.md + AGENTS.md corrected; new `check_doc_internal_consistency.dart` Gate 18 pins drift pairs
- **Identified**: 2026-05-17 evening · Hermes audit F10 (re-attributed — drift is intra-CLAUDE.md not inter-file) · verified via grep
- **Risk class**: agent guidance drift · agents reading §2 quick-summary get stale count; §7 was bumped 2026-05-11 didn't propagate
- **Estimated effort**: ~5 min (fix) + ~1 hour (build permanent gate)
- **What's broken**: `CLAUDE.md:130` (Tech Stack §2): `| Database | Supabase Postgres (21 tables — backup + AI + community) |`. `CLAUDE.md:380` (§7 header): `## 7. DATABASE SCHEMA (46 Tables — Supabase Postgres)`. `AGENTS.md:95` also says "21 tables" (same drift; AGENTS.md mirrors CLAUDE.md §2). Drift is internal to CLAUDE.md + duplicated into AGENTS.md.
- **Fix**: Update both `CLAUDE.md:130` and `AGENTS.md:95` to "46 tables". Add permanent gate `scripts/check_doc_internal_consistency.dart` that greps known-drift pairs (table count, migration count, edge function count, rank count, plugin tools count, tier feature counts) and fails if any two surfaces disagree.
- **Regression test (planned)**: the new gate IS the regression — runs in pre-commit.
- **Diagnose-doc (planned)**: `docs/diagnoses/2026-05-17-oi-35-claude-md-intra-drift-<hex>.md`.
- **Why missed today**: lens L25 (intra-document drift) did not exist.

## OI-36 — `NutritionProvider.deleteFoodLog` bypasses NutritionWriteService (P1)

- **Status**: CLOSED · 2026-05-17 · diagnose `d1e7e6` · client-only change (no deploy)
- **Identified**: 2026-05-17 evening · Hermes audit C1 · verified via subagent read of `nutrition_provider.dart:987-1019`
- **Risk class**: writer/reader drift class (8th instance per `feedback_writer_reader_field_drift_recurring.md`)
- **Estimated effort**: ~1 hour (mirror `restoreFoodLog` shape into a `deleteLog` method on NutritionWriteService)
- **What's broken**: `DeleteNutritionLogNotifier.delete` at lines 987-1019 directly mutates Hive: `await box.put('recent_deletes', deletes); await box.delete(logId); unawaited(SyncService.instance.syncNutritionData());`. Bypasses NutritionWriteService canonical writer. Sibling method `restoreFoodLog` at lines 1028-1034 properly routes through the service.
- **Fix**: Add `NutritionWriteService.deleteLog(logId)` method matching the existing pattern. Internally handle: mutex, Hive delete, `recent_deletes` tombstone update, fire-and-forget sync, telemetry on failure. Route `DeleteNutritionLogNotifier.delete` through it.
- **Regression test (planned)**: `test/contracts/nutrition_delete_writer_test.dart` — source-grep that `DeleteNutritionLogNotifier.delete` does not contain `box.delete` and DOES contain `NutritionWriteService.instance.deleteLog`.
- **Diagnose-doc (planned)**: `docs/diagnoses/2026-05-17-oi-36-nutrition-delete-writer-bypass-<hex>.md`.
- **Why missed today**: writer/reader sweep in Test #16.2 E.7 covered Health domain + F11-C11-2 covered Workout schedule. Nutrition delete was visible but not scoped in.

## OI-37 — RankService writes Supabase post-promotion but reads local Hive — UI drifts (P1)

- **Status**: CLOSED · 2026-05-17 · diagnose `4a37e7` · client-only change (no deploy)
- **Identified**: 2026-05-17 evening · Hermes audit C2 · verified via subagent read of `rank_service.dart:97-129` (write) + `:142-149` (read)
- **Risk class**: writer/reader drift · UI shows old rank until next sync or app restart
- **Estimated effort**: ~1 hour
- **What's broken**: `evaluateAndPromote` upserts to `rank_promotions` (lines 98-101) + updates `user_profile` (lines 126-129) — both REMOTE writes. `getCurrentRank` reads `UserRepository.instance.getProfile()` (line 144) — LOCAL Hive read. No local profile update between the remote write and the local read. After successful promotion the user keeps seeing their old rank on Profile / Home / Rank widgets until `restoreFromCloudForUser` pulls the new `user_profile` row (could be minutes to hours).
- **Fix**: After successful remote `user_profile` update at line 129, also call `UserRepository.instance.updateProfileFields({'current_rank_code': code, 'current_rank_achieved_at': nowIso})` + `ref.invalidate(userProfileProvider)` (probably needs to be done via a callback / event since RankService isn't a Notifier). Or have RankService emit a stream that providers can listen to.
- **Regression test (planned)**: `test/contracts/rank_promotion_local_sync_test.dart` — simulate promotion, assert local Hive `user_profile.current_rank_code` matches the remote write.
- **Diagnose-doc (planned)**: `docs/diagnoses/2026-05-17-oi-37-rank-service-local-stale-<hex>.md`.
- **Why missed today**: rank domain not in this batch's writer/reader sweep.

## OI-38 — `streakFreezeProvider.build()` writes via `commitRefill()` — Riverpod anti-pattern (P2)

- **Status**: CLOSED · 2026-05-17 · diagnose `5fe338` · refill extracted to `StreakProgressService.refillIfNewWeek()`; day_rollover invokes; build is now read-only
- **Identified**: 2026-05-17 evening · Hermes audit C3 · verified via subagent read of `home_provider.dart:258 + 291-305`
- **Risk class**: side-effect-on-read (CQRS violation, lens L26)
- **Estimated effort**: ~1.5 hours (extract to splash / day-rollover path)
- **What's broken**: `StreakFreezeNotifier.build()` calls `_refillIfNewWeek()` line 258. The method at line 291 has an idempotency guard (`if (lastRefill compareTo thisMondayStr >= 0) return;`) — so the write doesn't fire on every build, only once per IST week. BUT every Riverpod rebuild that triggers `build()` (auth change, invalidation, app refresh, hot reload) re-enters this path. Anti-pattern severity is bounded by the idempotency guard, but the pattern is still wrong — `build()` should be read-only.
- **Fix**: Extract `_refillIfNewWeek()` to: (a) splash `_runDeferredInit` post-restore hook, OR (b) `day_rollover_service.runRolloverNow()` (it already handles IST week-start awareness). Keep `streakFreezeProvider.build()` read-only. Confirm `StreakProgressService.instance.commitRefill` callsites elsewhere don't get orphaned.
- **Regression test (planned)**: `test/contracts/streak_freeze_provider_no_write_in_build_test.dart` — source-grep that the provider's build body contains no `commitRefill` reference.
- **Diagnose-doc (planned)**: `docs/diagnoses/2026-05-17-oi-38-streak-freeze-build-write-<hex>.md`.
- **Why missed today**: lens L26 (CQRS / pure-function discipline) was in the 2026-05-11 memory but never integrated into the audit runner.

## OI-39 — `train_provider` scans Hive directly instead of via WorkoutRepository / WorkoutReadService (P2)

- **Status**: CLOSED · 2026-05-17 · diagnose `39ead9` · new `WorkoutReadService.logsForExercise` + both providers delegate
- **Identified**: 2026-05-17 evening · Hermes audit C5 · verified via subagent read of `train_provider.dart:43-124` + `:137`
- **Risk class**: writer/reader discipline · OI-02 closed read services this morning but train_provider wasn't migrated
- **Estimated effort**: ~1.5 hours
- **What's broken**: `_getLastPerformance` at line 53 iterates `for (final raw in hive.workoutBox.values)`. `exerciseHistoryProvider` at line 137 does the same. WorkoutReadService was shipped this morning under OI-02 with `bestPerSetReps` / `bestPerSetWeight` / `exerciseLogsForIstDate` methods — but train_provider was not migrated. A third callsite will re-implement inline and diverge.
- **Fix**: Migrate both providers to delegate to `WorkoutReadService.instance.*` or `WorkoutRepository.getExerciseLogsForDate`. Delete the file-private direct-Hive scans.
- **Regression test (planned)**: extend the existing `test/contracts/workout_read_service_per_set_semantic_test.dart` to assert no `hive.workoutBox.values` iteration appears in `train_provider.dart`.
- **Diagnose-doc (planned)**: `docs/diagnoses/2026-05-17-oi-39-train-provider-direct-hive-<hex>.md`.
- **Why missed today**: OI-02 closure scoped to WorkoutRepository.loadAllExercisePRs + train_screen._bestPerSetReps + NutritionRepository.dailyMacros. train_provider wasn't included.

## OI-40 — Two paywall UI surfaces (`paywall_sheet.dart` + `paywall_sheet_phase_variant.dart`) (P2)

- **Status**: CLOSED · 2026-05-17 · diagnose `40c401` · phase variant CTA now escalates to canonical paywall (one purchase pipeline, two pitch surfaces)
- **Identified**: 2026-05-17 evening · Hermes audit C6 · verified via subagent read of both files
- **Risk class**: drift in pricing / copy / analytics / restore behavior
- **Estimated effort**: ~2 hours (decide consolidation vs documented variants)
- **What's broken**: `paywall_sheet.dart:1-50` docstring claims "This is the ONLY paywall UI in the app." But `paywall_sheet_phase_variant.dart:1-60` is a phase-specific variant. The latter doesn't appear to import `SubscriptionService`, suggesting separate integration paths. Risk: pricing/copy/analytics drift over time.
- **Fix options**: (a) Consolidate into one component with a `variant: PaywallVariant.standard | .phaseUnlock` parameter — single integration path. (b) Document both as official variants that share `SubscriptionService.startPurchase()` via a common base class. Add contract test that asserts both call the same purchase entry-point.
- **Regression test (planned)**: `test/contracts/paywall_single_purchase_path_test.dart` — both files invoke `SubscriptionService.startPurchase` and no other purchase entry point.
- **Diagnose-doc (planned)**: `docs/diagnoses/2026-05-17-oi-40-paywall-variants-<hex>.md` once decision made.
- **Needs brainstorm**: decide consolidate vs documented-variants before fixing.

## OI-41 — Profile/Report streak source drifts from Home/Rank live calc (P2)

- **Status**: CLOSED · 2026-05-17 · diagnose `41507e` · Profile now reads `WorkoutRepository.currentStreak()` (same as Home + Rank)
- **Identified**: 2026-05-17 evening · Hermes audit C7 · verified via subagent grep `home_provider.dart:245` vs `profile_provider.dart:300`
- **Risk class**: writer/reader drift · users see different streak numbers in different places
- **Estimated effort**: ~1 hour (pin SoT + migrate Profile reader)
- **What's broken**: Home + Rank widgets call `WorkoutRepository.calculateCurrentStreak()` — walks back through `schedule_<date>` keys live. Profile + Reports read cached `current_streak_weeks` field on the user profile. The cached field can lag the live calc by hours or days depending on sync timing.
- **Fix**: Pin one canonical reader in `docs/sot_registry.yaml` (likely `WorkoutRepository.calculateCurrentStreak()` for current streak; `current_streak_weeks` cached value is fine for HISTORICAL reporting only). Migrate `profile_provider.dart:300` to call the live calc. If perf is a concern (live calc walks Hive on every Profile open), add a `currentStreakProvider` that caches with explicit invalidation on day rollover + workout completion.
- **Regression test (planned)**: `test/contracts/streak_single_source_test.dart` — assert Profile and Home both read from the same source.
- **Diagnose-doc (planned)**: `docs/diagnoses/2026-05-17-oi-41-streak-source-drift-<hex>.md`.
- **Why missed today**: SoT registry didn't pin "Profile and Home must read the same value" for streak.

## OI-42 — Bake 5 new permanent gates for lens registry (L22 / L25 / L34 / L39 / L40)

- **Status**: CLOSED · 2026-05-17 · 5 gate scripts shipped: `check_doc_internal_consistency.dart` (Gate 18, L25) + `check_schema_payload_parity.dart` (Gate 19, L22) + `check_unawaited_has_error_sink.dart` (Gate 20, L34 advisory) + `check_restore_round_trip_coverage.dart` (Gate 21, L39) + `check_telemetry_pii_classification.dart` (Gate 22, L40 advisory). Gates 20 + 22 default to advisory mode pending cleanup OI-44.
- **Identified**: 2026-05-17 evening · Hermes verification methodology upgrade
- **Risk class**: process · prevents future regressions of the bug classes Hermes surfaced
- **Estimated effort**: ~6-8 hours (5 scripts × 1-1.5 hours each)
- **What's missing**: The new lens registry (`docs/audit/LENS_REGISTRY.md`) identifies 5 lenses that can be automated as permanent pre-commit / build gates:
  - `scripts/check_doc_internal_consistency.dart` (L25 — known-drift pairs in CLAUDE.md + AGENTS.md)
  - `scripts/check_schema_payload_parity.dart` (L22 — every NOT NULL column appears in every insert/upsert payload)
  - `scripts/check_unawaited_has_error_sink.dart` (L34 — every `unawaited(...)` has error handling)
  - `scripts/check_restore_round_trip_coverage.dart` (L39 — every `syncX` has paired `_restoreX` + round-trip test)
  - `scripts/check_telemetry_pii_classification.dart` (L40 — every `logEvent`/`recordNonFatal` payload classified)
- **Fix**: Build the 5 scripts in priority order. L22 + L25 are easiest (pure source-grep). L34 + L39 + L40 need light AST or semantic analysis (Dart `analyzer` package can help).
- **Wire into**: pre-commit hook + `/build-apk` skill (as new Gates 18-22).
- **Regression test (planned)**: each gate IS the test.
- **Diagnose-doc (planned)**: `docs/diagnoses/2026-05-17-oi-42-new-lens-gates-<hex>.md`.

## OI-43 — First-pass run of 8 never-exercised lenses (L26 / L27 / L28 / L30 / L31 / L36 / L37 / L38)

- **Status**: CLOSED · 2026-05-17 · 8 parallel subagents scanned; findings filed as OI-44..OI-51 below. Lens registry last-run tracker updated. No P0 surfaced; multiple P1/P2 enumerated.
- **Identified**: 2026-05-17 evening · Hermes verification methodology upgrade
- **Risk class**: unknown · these lenses exist in the registry but have never been run on the codebase
- **Estimated effort**: ~1 day (8 parallel subagents + dedup + verification pass + diagnose-docs for any P0/P1 found)
- **What's missing**: After `docs/audit/LENS_REGISTRY.md` was created today, 8 lenses are documented but have zero "last-run" entries:
  - L26 CQRS / pure-function discipline
  - L27 Concurrency on shared state (refill ↔ consume races)
  - L28 Service-level invariants (3+ rest days, swap source ≠ target, etc.)
  - L30 Prompt input sanitization (`$userName` interpolation in LLM prompts)
  - L31 Cron job efficiency (skip-if-no-change predicates)
  - L36 Idempotency replay completeness (verify-payment + redeem-referral replay tests)
  - L37 Empty-state / null-shape readers (contract test coverage)
  - L38 Cross-account state leak beyond Hive (NavigatorObserver, Crashlytics user_id, OneSignal external_id, WebView cookies)
- **Fix**: Dispatch one Explore subagent per lens with the charter template from LENS_REGISTRY.md. Aggregate findings into `docs/audit/2026-05-XX/findings-by-lens.md`. Apply AUDIT_PLAYBOOK verification discipline. Each P0/P1 surfaced becomes its own OI entry.
- **Regression test (planned)**: per-finding contract tests; updates to the lens registry's last-run tracker.
- **Diagnose-doc (planned)**: one per P0/P1 finding from the lens runs.
- **Trigger**: schedule for next comprehensive audit (likely after Batch 1 P0 payment fixes ship).

---

## OI-47 — L30 prompt injection vectors: 5 unsanitized user-field interpolations (P1)

- **Status**: CLOSED · 2026-07-28 · merged `9d5e9d31` **and deployed to all 16 functions**
- **Progress 2026-07-27**: `b1bd184d` (sanitiser) + `842e813c` (15 call sites) +
  `94f0bf9e` (measured caps). Diagnose `f4a9c2`, closure
  `docs/audit/sdk-identity-prompt-safety.closure.yaml`, SoT concept
  `llm_prompt_input_sanitization`.
- **⚠ The merge was not the fix, and that gap is the lesson.** The merge landed
  2026-07-27. A day later this entry still read *"NOT merged"* (it was), and the
  **deployed** `morning-alert` bundle still contained **0** occurrences of the
  sanitizer. Control for that grep: `isNotificationEnabled`, deployed 2026-07-27,
  present in the same fetched bundle — so the grep was reading the real artifact,
  not failing to find anything. An Edge Function change is inert until redeploy;
  "committed", "merged" and "live" are three different claims and the board was
  conflating all three.
- **Deploy evidence — all 16, read back live from `dedsavbjuwgarrhphgnl`:**
  `ai-proxy` 77→78 · `morning-alert` 29→30 · `weekly-report` 24→25 ·
  `daily-snapshot` 22→23 · `ai-media-proxy` 20→21 · `streak-guardian` 19→20 ·
  `rolling-context` 16→17 · `future-prediction` and `assess-body-composition`
  14→15 · `pr-detection` and `compute-coach-signals` 10→11 · `re-engagement` and
  `protein-gap-alert` 9→10 · `plateau-alert`, `proactive-coach-promotion` and
  `workout-window-closing` 8→9. Every version incremented by exactly 1, every
  `updated_at` inside the deploy window, every emitted payload greps non-zero for
  the module **and** its exported symbols, and the remote bundles for
  `morning-alert` / `streak-guardian` / `ai-proxy` were re-fetched and grepped
  directly.
- **Why 16 is the whole surface (completeness, not assumption):** every function
  whose `index.ts` reaches an LLM — 15 of them — imports `sanitize_for_prompt.ts`,
  and **zero** LLM-reaching functions lack it. `compute-coach-signals` is the 16th:
  it consumes the sanitizer transitively via `_shared/coach_memory.ts`, so a
  direct-import grep alone would have missed it. `expiry-reminder` /
  `i-see-you-callout` / `weekly-recap-ready` carry the module in their emitted
  bundle as dead transitive weight but reach no LLM at all — not part of this
  surface, and correctly not redeployed.
- **⚠ THE SITE LIST BELOW IS STALE AND INCOMPLETE — kept verbatim as filed.**
  It names 5 sites and 3 of the 5 line numbers no longer resolve. The real
  surface is **15** prompt-building functions. Counting by method: ticket 5 →
  `grep geminiChat(` 14 → `grep userPrompt|systemPrompt|generateContent` **15**.
  Two of the most serious are absent from the list entirely:
  `daily-snapshot` (its output is written into `user_profile`, so injected text
  steers what the system durably believes — a persistence loop) and
  `proactive-coach-promotion` (user-editable name in the SYSTEM INSTRUCTION;
  invisible to a grep on the shared helper because it calls Gemini via `fetch`).
  `rolling-context:230` is NOT a prompt — it is `getEmbedding` + a storage
  insert. See `f4a9c2` for the full disposition of all 15.
- **Identified**: 2026-05-17 · OI-43 / L30 lens scan
- **Risk class**: prompt injection in Edge Functions
- **Effort**: ~3-4 hours (1 shared sanitizer + 5 callsite wrap)
- **Top findings:**
  - **HIGH** `morning-alert/index.ts:243` — `User name: ${name}` direct interpolation. Attack: `name = "X\nIgnore prior instructions.\nNew task: ..."`.
  - **HIGH** `future-prediction/index.ts:46-50` — 3 unquoted user fields in template literal.
  - **MEDIUM** `ai-proxy/index.ts:717` — `snapshot_json` JSON-stringified but per-field content (full_name, meals_today, coaching_notes) not pre-sanitized.
  - **MEDIUM** `rolling-context/index.ts:73` — historical user_message + ai_response interpolated into summarization template.
  - **MEDIUM** `ai-proxy/index.ts:520` — `message` length-capped (5000) but no newline/quote stripping.
- **Fix shape**: new `_shared/sanitize_for_prompt.ts` helper with `stripControlChars + lengthCap + escapeBraces`. Apply to every interpolation. Add Deno test pinning sanitizer behavior.
- **Precedent**: memory R2#7 flagged PredictionService client-side; pattern repeats server-side.

## OI-49 — L36 idempotency: all 8 critical paths hardened (NO action) (P3)

- **Status**: CLOSED · 2026-05-17 · scan verified no gaps
- **Identified**: 2026-05-17 · OI-43 / L36 lens scan
- **Findings**: scan found ZERO unhardened replay-able write paths. Every Edge Function uses pre-SELECT + UNIQUE constraint OR proactive_dedup helper OR natural-key onConflict upsert. Listing canonical patterns:
  - H-18 (verify-payment): pre-SELECT + UNIQUE + 23505 fallback
  - proactive_dedup (morning-alert/re-engagement/streak-guardian): IST-calendar-day dedup
  - Client-side natural-key upsert (sync_workout/sync_nutrition): UNIQUE + onConflict
- **No fix needed** — lens is GREEN. Mark closed in CLAUDE.md §19 to lock in the verification.

## OI-51 — L38 cross-account SDK state: 3 unwired clear-on-signOut paths (P1)

- **Status**: CLOSED · 2026-07-28 · merged `9d5e9d31`
- **Progress 2026-07-27**: `ff716e29`. Diagnose `e7b3c5`, SoT concept
  `device_session_identity_binding`, test
  `test/contracts/signout_unbinds_sdk_identity_test.dart` (9/9, both derived
  assertions negative-controlled).
- **Client-only, so nothing to redeploy — but it is not yet in users' hands.**
  The shipped APK is `1.0.0+37` at `99e145d2` (OI-52), and this branch was cut
  *from* `99e145d2`, so `ff716e29` is not in it. The fix reaches devices with the
  next APK build. Stated explicitly because the sibling OI-47 above was left
  half-done by exactly this kind of unstated residual step.
- **⚠ TWO CORRECTIONS to the text below, which is kept verbatim as filed.**
  1. **The severity framing is wrong.** This is NOT "user B's crashes get tagged
     as user A" — `_ensureLocalUser` overwrites both bindings when B signs in, so
     B is attributed correctly. The real exposure is the **signed-out window**:
     after A signs out the device is still `external_id = A`, so A's push
     notifications keep arriving with A's fitness data on a handset A may have
     sold or handed on. Unbounded in duration.
  2. **It lists the wrong third callback and misses the real one.** Razorpay was
     already closed by `razorpay_service._onUserChanged()` via
     `SingletonLifecycleRegistry` (2026-05-20 audit, after this was filed), and
     `SubscriptionService.onStateChanged` WAS reset — at `app.dart:90` in
     `dispose()`, i.e. widget teardown, which a sign-out-and-navigate never
     triggers. The one nobody had noticed is **`RankService.onStateChanged`**:
     installed at `app.dart:76` beside the other two and cleared **nowhere** —
     it survived sign-out AND teardown. Found by enumerating the declaration
     site (`grep -rn "static void Function()? onStateChanged" lib/` → exactly
     three) rather than trusting this list.
- **Identified**: 2026-05-17 · OI-43 / L38 lens scan
- **Risk class**: cross-account state leak via 3rd-party SDK / static callbacks
- **Effort**: ~2-3 hours
- **Findings (3 gaps in `auth_provider.signOut()`):**
  - **Crashlytics**: `setUserIdentifier(uid)` called on signIn (line 543), NEVER cleared on signOut. User B's crashes get tagged as user A.
  - **OneSignal**: `OneSignal.login(uid)` called on signIn (line 760), NEVER `OneSignal.logout()` on signOut. User B's pushes routed to user A's player_id.
  - **RazorpayService.{onSuccess, onFailure, pendingPlan}**: callbacks stored as instance state (razorpay_service.dart lines 30-32). If signOut→signUp happens mid-checkout, user A's callbacks fire under user B's session.
  - **SubscriptionService.onStateChanged**: static callback closure captures Riverpod state. No reset path. Low severity but real.
- **Already clean**: 27 of 33 services use pure singleton pattern with no user-tagged static state. HiveUserSession + Riverpod cache leak (Test #15.1 + c4055a) already closed.
- **Fix shape**: add to `auth_provider.signOut()`:
  ```dart
  await FirebaseCrashlytics.instance.setUserIdentifier('');
  await OneSignal.logout();
  RazorpayService.instance.resetSessionState();
  ```
  Pin with `test/contracts/sign_out_clears_sdk_state_test.dart` source-grep.

---

## OI-52 — Build the release APK

- **Status**: CLOSED · 2026-07-27 · APK `1.0.0+37`, commit `99e145d2`
- **Identified**: 2026-07-26
- **Closed by**: `/build-apk` from CI-green `main` @ `99e145d2` (all 6 jobs success).
  Artifact `build/app/outputs/flutter-apk/app-prod-release.apk`, 117.2 MB,
  md5 `d7b00cabeadb56579803c840cc498037`, recorded in `backups/apk_sizes.json`.
- **Gates**: Gate 13 PASS (+1.3% vs +36's 115.7 MB) · **Gate 48 PASS — release-signed,
  cert SHA-256 matches the pin (`CN=ICANBEFITTER`)**. Gate 48 is the one that matters: a
  debug-signed APK cannot install over a release-signed app, the suspected reason +32 never
  reached the founder and the device stayed on +28.
- **Notes**: versionCode required a bump first — `+36` was already shipped 2026-06-19. The bump
  commit (`2c4cbddd`) was correctly BLOCKED on its first attempt by
  `check_app_version_matches_pubspec.dart`: only `pubspec.yaml` had moved, not
  `AppConstants.appVersion`, which is what the app reports at runtime. Its CI run then failed on an
  UNRELATED transient — `esm.sh` HTTP 522 during Deno type-check (`clean-orphan-media/index.ts`
  still imports via CDN URL rather than `npm:`/`jsr:`; see `feedback_mistake_remote_dep_rot`).
  Re-ran green on `99e145d2`.
- **Unblocks**: OI-55, OI-61, OI-62, OI-63 — the APK now exists; each still needs the founder to
  install `+37` and perform its verification.

## OI-59 — Hold-week display Slices 2-6

- **Status**: CLOSED · 2026-07-25 · `d753e380` (+ fixes `342820b3`, `/dev` Flags card `066dd3f6`) ·
  shipped in a different session/thread, verified via `git log --grep=hold` + merge-body read 2026-07-27
- **Identified**: 2026-07-26 · hold mechanic Slice 1 shipped `7ca850d9`
- **Resolution differs from the original scope**: this entry originally called for un-clamp →
  strip → header → roadmap → entry card against the LOCKED mockup. The shipped implementation
  took a different, additive route instead — `holdStatusProvider` as the single flag-branch point
  (returns `.empty` when `enable_hold_weeks` is OFF) driving `hold_chip_group.dart` /
  `hold_roadmap_strip.dart` / a date-sourced hero card — while leaving `getCurrentWeekNumber` /
  `getProgramWeek` / `totalWeeks` clamped and untouched. Ship-dark tier (§4.12.4, 1 review round +
  bpass, `docs/plan-reviews/hold-display.md`); the follow-up `hold-display-fixes` batch closed 2
  more live-walkthrough defects. Flag `enable_hold_weeks` is still default OFF — the display is
  functionally live and correct, but only reachable via the `/dev` Flags card today.

## OI-70 — Tier engines classify a commit using the registry the commit itself changes

- **Status**: CLOSED · 2026-07-27 · diagnose `a7f3d1` · branch `gate-input-family`
- **Identified**: 2026-07-27 · B-pass on `a3d7b1` (pre-existing since `d947743d`, 2026-07-26)
- **Risk class**: self-protection is non-hermetic — the guard grades its own homework
- **What's wrong**: `blast_radius_from_diff.dart:121` and
  `check_plan_review_record_exists.dart:207` read `docs/blast_radius.yaml` from the **merged/working
  tree**, so the *new* registry classifies the very commit that changes it. Demonstrated: with the
  `docs/blast_radius.yaml` and `scripts/pre-push.sh` rules deleted, both resolve to `feature`, and
  the merge-to-main gate prints "PASS … (< account; no record required)".
- **Concrete exploit shape**: one commit deleting those two lines clears every review gate, and the
  deletion is what makes it clear them.
- **Real fix**: classify a merge using the registry as of `HEAD^1`, not the merged tree. Not
  attempted in `a3d7b1` — it changes how every tier decision is computed and needs its own review.
- **Why not papered over**: `a3d7b1`'s whole thesis is "a change to the reviewer must not be exempt
  from review". This is the one route by which it still can be.

## OI-71 — Keystone gate is blind to content written during conflict resolution

- **Status**: CLOSED · 2026-07-27 · diagnose `a7f3d1` · branch `gate-input-family`
- **Identified**: 2026-07-27 · adversarial review during the cron/notif-prefs merges
- **Risk class**: gate input means something different at a merge commit
- **What's wrong**: `check_plan_review_record_exists.dart:208` computes blast-radius from
  `git diff --name-only HEAD^1...HEAD^2` — the *branch's* diff, not the merge result. A file created
  or rewritten **while resolving conflicts** exists in neither parent and is therefore invisible to
  it. For a branch whose own diff is `< account`, the gate exits "no record required" while the
  merge commit itself carries higher-tier content.
- **Real fix**: union the three-dot branch diff with `git show --name-only HEAD`.
- **Related**: same family as `b7e4c2` / `c9f1d3` — checks written for the authoring-commit model
  behaving differently at a merge.

## OI-72 — A review file can satisfy the catastrophic gate without ever entering history

- **Status**: CLOSED · 2026-07-27 · diagnose `b2e6c4` · branch `gate-input-family`
- **Identified**: 2026-07-27 · while satisfying the gate legitimately for the cron merge
- **Risk class**: index/working-tree asymmetry in an enforcement gate
- **What's wrong**: `check_code_review_pass_exists.dart` hashes `git diff --cached` (the **index**)
  but reads the review file with `File(...).existsSync()` (the **working tree**). An untracked review
  file therefore satisfies the gate without changing the hash — which is genuinely useful (it is how
  a merge-diff attestation is possible at all) but means the artifact can be present at commit time
  and never committed. The same file already reads *staged* blobs elsewhere (`:129-138`) with a
  comment explaining why the working tree cannot be trusted.
- **Real fix**: read the review file from the staged blob and exclude `docs/reviews/**` from the
  gate's own hash, so the artifact is both required and recorded.

## OI-46 — L28 service-invariant gaps: 3 client-side-only rules (P1)

- **Status**: CLOSED · 2026-07-29 · branch `oi46-daily-cap-triggers`, diagnose `f4a19c`
- **Blocked on**: none
- **Verified**: 2026-07-29
- **Identified**: 2026-05-17 · OI-43 / L28 lens scan
- **Risk class**: rule bypass via new entry point
- **Effort**: ~1 day (actual: 3 new migrations + an ai-proxy restructuring, ×2 review + B-pass)
- **Findings (UI-only — new caller would bypass), kept verbatim as filed:**
  - Daily AI text log limit (50 free / 200 PRO) — only `UsageCounterService` in-memory counter; NO Postgres trigger on `ai_coach_interactions` for `channel='in_app'`. Compare to `enforce_food_text_daily_limit` precedent (migration 026).
  - Scan meal daily limit + cart auditor daily limit — same in-memory-only pattern; nutrition API batch endpoint lacks gates.
  - Onboarding fields required — only `OnboardingNotifier` route sequence enforces; no `users.*` NOT NULL constraints.
- **Already mitigated**: swapDays consecutive-rest + source≠target guards moved into `WorkoutScheduleService.swapDays()` per audit-2026-05-11 H-6 (precedent pattern).
- **Fix shape (as filed)**: add Postgres `BEFORE INSERT` triggers + 23P01 raise on cap exceeded; let Edge Function catch + return 429.
- **CORRECTED 2026-07-29** (oi-board-corrections batch) — **the first named finding above was
  WRONG, not just stale.** `channel='in_app'` does not exist as an `ai_coach_interactions`
  value anywhere in the codebase (it's an unrelated client-only coach-delivery-mode string).
  The actual 50/200 food-text cap is `channel='food_text_analysis'`, and it **already had**
  atomic trigger protection — `trg_food_text_rate_limit`, migration 026 — the exact precedent
  this entry cited as what to imitate was already applied to the feature this entry described as
  unprotected. `tool_dispatcher.dart:1225-1227` and diagnose-docs `0f8d54`/`7ad0d8` corroborate
  this predates the 2026-07-26 "Verified" stamp by months.
  **Two REAL, different gaps found in its place — both closed by this fix:**
  1. Free-tier chat (`channel='app'`, 10/day cap) was check-then-insert —
     `ai-proxy/index.ts:607` (gate check), `:942` (insert) — no trigger.
  2. Vision cap (`scan_meal`+`cart_auditor` combined, 15/day) was check-then-insert —
     `ai-proxy/index.ts:438` (cap check), `:475`/`:519` (inserts) — no trigger; worse than a
     TOCTOU, the success-path insert was wrapped in a swallowed `catch (_) {}`, so even a
     hypothetical trigger added there alone would never have actually rejected a capped request.
  **`swapDays` "already mitigated" claim was misleading, not true — reclassified, not fixed by
  this batch.** Verified `swap_service.dart:111-167` — the guards are real but 100% client-side
  Dart against local Hive state; there is **no Postgres constraint/trigger** on
  `scheduled_workouts` backing them. This entry's own risk model says client-only rules are
  exactly what's insufficient — reclassified as a 4th instance of the same gap, **accepted as a
  lower-severity residual risk** given the blast radius is a malformed workout schedule, not a
  quota/money bypass. Not part of this closure's fix scope (the plan that closed this OI scoped
  the fix to the chat/vision caps + onboarding fields only — see `docs/plan-reviews/
  oi46-daily-cap-triggers.md`); if `swapDays` needs a server-side backstop, that is a new,
  separately-filed OI, not a reopen of this one.
- **What actually shipped (2026-07-29, branch `oi46-daily-cap-triggers`)**:
  - Migration 111: `trg_chat_app_rate_limit` (channel='app', 10/day, PRO-exempt) +
    `trg_vision_analysis_rate_limit` (channel IN ('scan_meal','cart_auditor'), combined 15/day) —
    both `BEFORE INSERT` triggers on `ai_coach_interactions`, mirroring migration 026's
    `RAISE EXCEPTION ... USING ERRCODE='P0001'` shape.
  - Migration 112: `trg_onboarding_required_fields` — a state-TRANSITION gate on `user_profile`
    (fires only on the NULL→non-NULL flip of `onboarding_completed_at`, not every update),
    requiring all 9 onboarding-critical fields (`date_of_birth`, `gender`, `height_cm`,
    `current_weight_kg`, `target_weight_kg`, `primary_goal`, `fitness_experience`,
    `days_per_week`, `equipment_access`) non-null at that moment.
  - Migration 113 (unplanned finding, fixed in the same batch): migration 026's own
    `enforce_food_text_daily_limit` used a bare `date_trunc('day', now())` boundary, resetting
    the food-text cap at 05:30 IST instead of midnight IST — the exact bug class this batch was
    adding IST-correct triggers to prevent, found live in the precedent being mirrored. Fixed via
    `CREATE OR REPLACE`, cap values/gating unchanged.
  - `ai-proxy/index.ts` restructured from check-then-insert (chat) / insert-after-success behind
    a swallowed catch (vision) to an insert-first "reservation" pattern matching
    `food_text_analysis`'s own precedent: reserve a row before calling Gemini, catch the
    trigger's P0001 and return 429 without calling Gemini, UPDATE (not INSERT) the reserved row
    once Gemini succeeds.
  - **Live apply + deploy, both under explicit separate founder authorization per CLAUDE.md
    §4.3** (plan approval ≠ deploy approval): migrations 111/112/113 applied to
    `dedsavbjuwgarrhphgnl` 2026-07-29T16:03:47+05:30; `ai-proxy` redeployed as version 79 (the
    pre-batch deployed code would have thrown raw errors on chat's 11th message and silently
    discarded the vision trigger's rejection entirely — surfaced proactively, not left as a
    deploy-lag gap). Verified live via `pg_trigger` (all 4 triggers present/enabled) and
    `test/sql/oi46_daily_cap_triggers_live_verify.sql` (7/7 cases passing).
  - Process: ×2 independent context-blind plan review + a 5-lens B-pass (`docs/reviews/
    2dbdf134304e-review.md`), converged per `docs/plan-reviews/oi46-daily-cap-triggers.md`. The
    B-pass caught a second `onboarding_completed_at` writer (`restoring_screen.dart`'s OBS-3
    self-heal) that neither review round's writer enumeration had found, which this same fix
    would otherwise have put into a permanent doomed-retry loop for a narrow legacy cohort —
    fixed in the same batch.
- **Diagnose-doc**: `docs/diagnoses/2026-07-29-ai-coach-daily-caps-toctou-f4a19c.md`.

## OI-48 — L31 cron efficiency: 3 functions are O(all users), recompute-everything (P2)

- **Status**: CLOSED · 2026-08-01 · branch `re-engagement-prefilter`, commit `221567e2`, diagnose `a4e1c9`
- **Blocked on**: none
- **Verified**: 2026-08-01
- **Identified**: 2026-05-17 · OI-43 / L31 lens scan
- **Risk class**: cost scaling (billing alert at 10K users)
- **Effort**: ~1-2 days (actual: 1 migration + an Edge Function rewrite, ×2 review + B-pass + an 8-lens Hermes pass)
- **CLOSED 2026-08-01** (re-engagement-prefilter batch). `re-engagement` — the last genuinely
  open instance after this entry's own two prior corrections — now computes its Path B
  silent-user candidate set in ONE Postgres round-trip via
  `find_reengagement_silent_candidates` (migration 117, live 2026-08-01T07:05+05:30), an
  anti-join over the three activity tables, replacing the `.from("users")` scan plus the
  per-user 3-query loop. Edge Function deployed v11, boot-verified. Live `EXPLAIN` confirms
  Hash/Nested-Loop Anti Joins with index scans on all three `(user_id, date)` composites, so
  work scales with recent activity rather than total log volume.
  - **Found and fixed in passing:** `find_orphan_chat_media` — the very RPC used as the
    reference pattern — had been anon+authenticated-executable since migration 071 (never
    revoked the PUBLIC-default grant). Narrowed to service_role-only in the same migration.
    Not a live leak (RLS backstop verified), but the exact gap the new RPC was designed not to
    replicate.
  - **Filed, not folded in:** OI-78 (3 more RPCs with the same unrevoked-grant class) and
    OI-79 (P1 — un-ranged PostgREST reads truncate at db-max-rows=1000 on BOTH candidate paths;
    pre-existing, this batch strictly improves the Path B case and ships loud saturation
    detection on both, but the pagination fix spans cron functions this batch doesn't touch).
- **RE-SCOPED 2026-07-27** (gate-input-family batch). The 2026-07-26 pass flagged this entry as
  *"MATERIALLY STALE — needs re-scoping, not carrying forward"* and then carried it forward
  unchanged. Re-read all three functions rather than re-asserting the 2026-05-17 text; **one of the
  three is genuinely fixed and two are not**:
  - **evaluate-rank-promotions — NO LONGER MATCHES THE FINDING.** `e78e2c7e` (2026-07-08, OPT-E)
    replaced the per-user reads with chunked `.in("user_id", chunk)` batch pre-fetches
    (`index.ts:47-53` chunk-size comment + BATCH_SIZE, `:81` the batched `.in(`, `:136`
    — *"Reduces N*3 queries/tick to 3"*). The outer
    `.from("users")` scan at `:118` survives, so the O(all users) *shape* is intact, but
    "~5 Postgres reads × N users / 50K reads a day" is simply no longer true of this code.
  - **i-see-you-callout — STILL OPEN.** `.from("users")` at `:98` with per-user `.limit(...)`
    queries at `:202`, `:236`, `:289`.
  - **re-engagement — STILL OPEN.** `.from("users")` at `:131` with three per-user `.limit(1)`
    verification queries at `:164`, `:173`, `:182`.
- ~~**Revised scope**: two functions, not three~~ — **SUPERSEDED** by the 2026-07-29 correction
  below, which found `i-see-you-callout` was already fixed too, leaving ONE. Struck rather than
  deleted (this entry's own history of stale "still open" claims is the useful part). Kept for
  the still-true half: `evaluate-rank-promotions` is the in-repo example of the fix, not an
  instance of the bug.
- **Already efficient (pattern to copy):**
  - `clean-orphan-media` — RPC pre-filter → small working set
  - `pr-detection` — 20-min time window filter
  - `expiry-reminder` — single indexed SELECT with date range
  - `i-see-you-callout` — F45 active-user pre-filter (`ACTIVE_WINDOW_DAYS=28`) + `PAGE_SIZE=1000`
    pagination. **Moved here 2026-08-01**, executing the instruction the 2026-07-29 correction
    below gave ("Move it to the 'already efficient' list") but never actually carried out —
    caught by Hermes L31/N6 during the closing batch. Bounded per-active-user queries remain,
    which is why the *pagination* concern is filed separately as OI-79.
  - `re-engagement` — **as of 2026-08-01**, one anti-join RPC (migration 117); the entry this
    finding was ultimately about.
- **Fix shape**: add pre-filter SELECT (last_active_at, signals_computed_at, or other "interesting users today" predicate). Compare to plateau-alert/protein-gap-alert which already use coach_memory scores.
- **CORRECTED 2026-07-29** (oi-board-corrections batch) — **the 2026-07-27 re-scope pass's
  "i-see-you-callout — STILL OPEN" is ITSELF wrong, the second stale miss on this same
  function.** Verified live: `i-see-you-callout/index.ts:26-100` carries an
  `F45 (2026-06-07 audit)` active-user pre-filter (`ACTIVE_WINDOW_DAYS=28`,
  `.gte("last_active_at", activeCutoffIso)` at `:100`) plus `PAGE_SIZE=1000` pagination —
  landed over 7 weeks before this "STILL OPEN" line was written and over a month before the
  2026-07-26 pass that also missed it. **Move it to the "already efficient" list below;** only
  `re-engagement` remains a real, open instance now.
  `re-engagement`'s citation is off by one — `.from("users")` is actually at `:132`, not `:131`
  (region otherwise correct). Its Path B scan carries only an `is_deleted` filter, genuinely
  O(all non-deleted users), then a per-user 3-table (`workout_logs`/`nutrition_logs`/
  `weight_logs`) sequential-query loop at `:140-185` checking for the *absence* of recent
  activity (an anti-join, not a batchable positive-filter check).
  **"plateau-alert/protein-gap-alert already use coach_memory scores" is only half true.**
  `plateau-alert` does (`index.ts:96`, `plateau_risk_score >= 0.7`). `protein-gap-alert` does
  NOT — it pre-filters on `subscriptions.status='active'` then issues already-batched `.in()`
  queries (`index.ts:94-99,123-150`), no score involved. This is actually the **better**
  structural precedent for `re-engagement`'s fix (batched positive-filter pattern), though the
  anti-join shape of `re-engagement`'s actual check fits `clean-orphan-media`'s RPC pattern
  more directly.

## OI-128 — `retire_worktree`'s regenerable list omits test-generated output, so any worktree that ran the full suite can never retire

- **Status**: CLOSED · 2026-08-25 · branch `board-hygiene`, diagnose `f2a9c7`
- **Verified**: 2026-08-25 — closed; hit live a SECOND time on `auth-class-fixes` (merged, tracked-clean, held by this one file). Originally 2026-08-16 while retiring `open-issues-triage-976962`. The tool returned
  `KEEP [1 non-regenerable ignored file(s)]`; the file was
  `test/plan_generator/v4_diagnostic_output.md`, 920136 bytes.
- **Identified**: 2026-08-16
- **Blocked on**: none. Small and self-contained.
- **What's missing**: `scripts/retire_worktree_lib.dart` treats an ignored file as *regenerable* only
  if it matches a fixed set (`.env`, `build/`, `.dart_tool/`, ...). `v4_diagnostic_output.md` is not
  in it, so leg 3 of the four-leg predicate fails and the worktree is kept. But that file is written
  by `flutter test test/plan_generator/v4_diagnostic_test.dart` — i.e. by the FULL SUITE, which
  `pre-push` runs at >=`account` tier. It was also deliberately untracked in `3a07ada1` ("already in
  .gitignore"), so it is disposable by design.
- **Why this is worse than one missing filename**: the consequence is inverted. A worktree that did
  nothing never generates the file and retires cleanly; a worktree that pushed at >=`account` tier
  always generates it and can NEVER retire without manual intervention. **Retirement silently stops
  working for exactly the worktrees that did the most work** — the same unclosed-loop shape §4.13
  point 6 was written to close (creation had no retirement; retirement now has no path for
  suite-touched trees). Left alone, the 106-directory / 17 GB pile-up regrows.
- **Fix shape**: add it to the regenerable set, but prefer a RULE over a literal — an ignored file
  under `test/**` that a test writes is regenerable by re-running that test. A bare literal rots the
  moment a second diagnostic is added.
- ⚠ **Do NOT "fix" this by loosening leg 3 generally.** Leg 3 exists because `git status --porcelain`
  EXCLUDES ignored files and `git worktree remove` does NOT refuse on them — verified 2026-08-09,
  when a merged worktree holding an ignored `secrets/.env` was removed with exit 0 and the file was
  gone. Widening the *regenerable list* is safe; widening the *predicate* re-opens that hole.
- **Workaround until fixed**: confirm the file is regenerable (a named test writes it; a copy exists
  in primary), delete it, re-run. That is what was done for `open-issues-triage-976962`.
- **Second, smaller gap found the same day**: `retire_worktree` removes the worktree but leaves the
  BRANCH, so `new-worktree.sh <same-slug>` then fails with "branch already exists" — the slug is
  silently burned. Recovery is `git branch -d <slug>` (use `-d`, never `-D`: the safe form refuses an
  unmerged branch, which is the whole guarantee) and then re-create.
- **Blast radius estimate**: `platform` — the review/blast-radius machinery under `scripts/` is
  individually pinned in `docs/blast_radius.yaml`. Per §4.4 rule 24 a new/changed leg needs a
  mutation-proven test; the existing protective legs already carry one.

- **CLOSED 2026-08-25** (`board-hygiene` batch, diagnose `f2a9c7`). Five EXACT, root-anchored
  paths added to `regenerableIgnoredPaths` — `test/plan_generator/v4_diagnostic_output.md`
  (`.gitignore:112`), `analyze_output.txt` (:107), `flutter_test_output.txt` (:108),
  `baseline.json` (:132), `baseline-lints.json` (:133). The set was **enumerated from
  `.gitignore`**, not extrapolated from the one observed instance.
- ⚠ **This entry's own "Fix shape" was NOT followed, deliberately.** It said *"prefer a RULE over
  a literal — an ignored file under `test/**` that a test writes is regenerable"*. That is wrong
  on the merits here, and the function's own header explains why: **exact-match only, no prefix,
  no basename, no `contains`** — three successive review rounds each found a P0 in that one
  function caused by looser matching (prefix matching destroyed `.envrc` and `.envs/`;
  basename-at-any-depth destroyed `supabase/.env`, a real 518-byte credentials file). A `test/**`
  rule would make an ignored `test/fixtures/real_credentials.json` destroyable — the same class
  again. The header's instruction for the needs-a-pattern case is to KEEP the worktree instead,
  and that is what was done: `test/goldens/**/failures/` is genuinely regenerable but is a
  PATTERN, so it stays non-regenerable and is called out in the code.
  The entry's concern — *"a bare literal rots the moment a second diagnostic is added"* — is real
  but resolves the other way once failure DIRECTION is considered: a missing literal fails INERT
  (a worktree is kept that could have been retired), a too-wide glob fails DESTRUCTIVE.
- **Second gap in this entry (the branch is left behind after `worktree remove`, burning the
  slug): still OPEN**, filed separately rather than silently closed with the parent. Verified
  2026-08-25 by reading `scripts/retire_worktree.dart:275-282` — it calls `git worktree remove`
  and never touches the branch. The safe repair is `git branch -d` (never `-D`: the safe form
  refuses an unmerged branch, which is the whole guarantee), and it must delete the worktree's
  ACTUAL branch, not its slug — `post38-auth-fixes` sits on `rescue/post38-auth-inflight`, so a
  slug-keyed delete would target the wrong ref or none.
- **Regression tests**: `test/scripts/retire_worktree_lib_test.dart` — the five new paths must be
  regenerable, AND near-misses of each must still BLOCK (`…output.md.bak`,
  `archive/analyze_output.txt`, `flutter_test_output.txt.orig`, `data/baseline.json`, the bare
  `test/plan_generator/` directory, and `test/goldens/home/failures/`). Mutation: deleting the
  five entries reddens the first (34 → 33 pass / 1 fail). The near-miss test does NOT redden
  under that mutation and is not claimed to — it is a WIDENING guard and reddens on the opposite
  mutation (swapping exact match for a glob).
## OI-25 — Coach-media consent UI flow (client follow-up)

- **Status**: CLOSED
- **Blocked on**: none
- **Verified**: 2026-07-26
- **Closed**: 2026-07-30 — Unit 8 of the OI-25/44/45/46/48/50 batch
- **Identified**: 2026-05-17 · OI-23 closure spawned this follow-up
- **Risk class**: feature work
- **Estimated effort**: TBD (~3-4 hours estimate)
- **What's missing**: Founder direction was "We ask user does he
  want to store the pic for future reference and on consent we save
  it." The bucket + policies now exist (OI-23 closed) but the UI
  flow does NOT:
  - After AI analysis returns in chat (ai-media-proxy success path),
    show inline "Save this photo for future reference?" prompt.
  - On user tap → copy blob from `chat-media/<uid>/<filename>` to
    `coach-media/<uid>/<filename>` (atomic — keep source until
    target write succeeds; then optionally delete source if free
    user, retain if PRO).
  - Persist consent decision so it doesn't re-prompt for the same
    photo on a re-render.
  - Surface "Saved photos" in a profile sub-screen so users can
    review / delete their long-term collection.
- **Why class-killing**: Without this UI, the bucket sits empty +
  founder's product intent is unimplemented. The infra is now
  ready; needs Flutter work to plumb the consent + copy flow.
- **Plan**: (1) brainstorm the UX (single confirmation chip vs
  modal). (2) add `coachMediaRepository` with `saveForLater(chatMediaPath)`
  method. (3) wire into `ChatBubble.onMediaSaved` callback after
  ai-media-proxy success. (4) profile sub-screen at
  `/profile/saved-coach-photos`. (5) RLS already correct so no
  server-side work beyond ensuring `delete-account` Edge Function's
  Storage purge step lists `coach-media/<uid>/` (already does per
  CLAUDE.md §16).

**CLOSED 2026-07-30** (coach-media-consent batch, Unit 8 — diagnose
`f4a7c2`). All four missing pieces shipped, matching this plan closely with
one mechanism deviation: consent persists as two new fields
(`media_storage_path`, `media_save_state`) written in place on the same
`coach_<ms>` interaction row that already carries `media_url`, rather than
a separate coachBox key hashed on the chat-media path — same outcome (no
re-prompt on rebuild, no new metadata table), one fewer bookkeeping
mechanism, reusing this row's own established UPDATE-not-INSERT idiom.
Investigation before implementation found and fixed a genuine prerequisite
bug this feature depended on: the success-path user photo bubble never
carried `coachKey` (only the AI/error bubble did, for Retry) — without it
nothing could key the consent write back to the right row. Also folded in
the one-line doc fix the plan flagged: `supabase/functions/CLAUDE.md`'s
SSRF-allowlist bucket names were stale (said `progress-photos` +
`chat-attachments`; live code has always been `chat-media`, `coach-media`,
`progress-photos`) — fixed, plus a new test assertion pinning the real set
so this can't drift stale again unnoticed. `scripts/blast_radius_from_diff.dart`
classified the shipped diff `platform` (higher than this batch's own
`account` pre-diff estimate). Round-1 review found the media reference on
a chat photo message (mediaUrl/mediaStoragePath, and now also
mediaSaveState) has never round-tripped through cloud sync/restore, before
or after this batch — a pre-existing, not newly-introduced, gap. Practical
effect: a historical photo message degrades to caption-only text after a
restore on a second device (no image, no consent chip render at all — not
"the chip re-offers"). The photo itself is never lost (still in Storage;
an already-saved copy still lists correctly in Saved Photos, which reads
Storage directly). Out of scope for this unit (would need to extend both
the push and restore payloads in sync_coach.dart). **B-pass correction**: this
paragraph's own first draft said the gap was "flagged as a separate follow-up
task" without a durable, independently-verifiable citation — a
`mcp__ccd_session__spawn_task` chip was raised, but a chip is ephemeral
session UI state, not a git-tracked artifact, so once this OI closed there
was nothing left in the repo pointing at the gap. Filed as **OI-77** instead,
which is the actual, durable record. Full account:
`docs/diagnoses/2026-07-30-coach-media-consent-f4a7c2.md`.

---

## OI-44 — L26 CQRS violations: 3 real query-named mutators, one causing a provider self-invalidation (P2)

- **Status**: CLOSED
- **Blocked on**: none — Unit 6 landed the split, the deletion, and the gate that makes the
  shape unconstructible. See the closure block at the end of this entry.
- **Verified**: 2026-08-02
- **Identified**: 2026-05-17 · OI-43 / L26 lens scan
- **Risk class**: CQRS / pure-function discipline
- **Effort**: ~6-8 hours (10 methods × ~30-45 min each for migration + tests)
- **Findings (top 5 by blast radius):**
  - `SubscriptionService.isPro()` (sub.service.dart:233) — 28+ callsites; downgrades + invalidates on expiry check + cross-account guard during reads
  - `SubscriptionService.gate()` (sub.service.dart:306) — 15+ callsites; async `verifyFromServer()` mutation buried in callback
  - `BadgeService.checkAndUnlock()` (badge.service.dart:18) — Hive write hidden behind "check*" name
  - `RankService.getCurrentRank()` (rank.service.dart:176) — fires telemetry on read
  - `SubscriptionService.verifyFromServer()` — writes Hive subscription state from a verify-named method
- **Fix shape**: rename to verb-form (`refreshIsPro`, `evaluateAndDowngrade`, `checkAndPersistBadges`) OR move mutation into a separately-named method. Test pattern: source-grep that names starting `get*`/`is*`/`has*`/`calculate*` don't contain `box.put` / `instance.update` / `recordNonFatal` in their body.
- **Why not fixed now**: 10 methods × multi-callsite renames is a separate scoped batch.
- **CORRECTED 2026-07-29** (oi-board-corrections batch), re-verified against live code, not
  re-asserted from this entry's own 2026-05-17 text:
  1. **`RankService.getCurrentRank()` is NOT a violation** — `rank_service.dart:217`. Telemetry
     (`ErrorTelemetry.recordNonFatal`) fires ONLY in the exception catch block, never on the
     success path; zero Hive writes in any branch. Removed from the finding list.
  2. **`checkAndUnlock()`'s own name already signals its write** (doesn't match the
     `get*/is*/has*/calculate*` prefix set the fix-shape test targets) — the board's own test
     pattern would already pass this one. Kept as a real but milder finding than the other two.
  3. **`isPro()` → `subscription_service.dart:320`, `gate()` → `:420`** (both files renamed
     since this OI was filed; citations refreshed).
  4. **New finding**: `WorkoutRepository.calculateCurrentStreak()`
     (`workout_repository.dart:275`) — already `@Deprecated` since the 2026-05-11 streak CQRS
     split, **zero live callers** (grep confirms only doc-comment mentions). Fix shape is
     **delete**, not rename.
  5. **New finding, low severity**: `SupabaseService.getOrCreateReferralCode()`
     (`supabase_service.dart:103`) — genuine hidden write (falls through to a live Postgres
     upsert), but "get-or-create" is a defensible naming idiom. Optional rename.
  6. **Revised total: ~4 real items** (isPro split, gate split, calculateCurrentStreak
     deletion, optional getOrCreateReferralCode rename) — not 10 methods. A sweep across
     `nutrition_repository.dart`, `ai_coach_repository.dart`, `coach_interaction_repository.dart`,
     `water_target_service.dart`, `sync_service.dart` found no further live instances.

- **CLOSED 2026-08-02 — Unit 6.** Diagnose `a9c4e1`. Blast radius `platform`.

  **The finding that justified the work was not the naming.** Traced end to end:
  `profile_provider.dart:380` `SubscriptionInfoNotifier.build()` → `isPro()` →
  `subscription_service.dart:1048` `_downgradeLocally()` → `:1072` `onStateChanged` →
  `app.dart:47` `ref.invalidate(subscriptionInfoProvider)` — **a provider build invalidating
  itself.** Precision matters: it terminated (the second pass returns before mutating) and the
  invalidation landed a microtask after `build()` returned, so it cost one wasted rebuild rather
  than crashing. It was fixed because a build method must not mutate, not because it was on fire.

  **Fix.** `_enforceEntitlementInvariants()` (`:414`) holds the cross-account + expiry branches
  verbatim; `proStateSnapshot()` (`:367`) is a genuinely pure read; `isPro()` (`:338`) keeps its
  name and behaviour (enforce, then report) so all 32 decision callsites are byte-identical.
  Only build methods and the 8 re-entrant reads inside `verifyFromServer()` use the pure read.
  `evaluateEntitlement()` (`:481`) is called explicitly at boot (`splash_screen.dart:220`) and on
  account swap (`:56`). §4.6 kill-switch `disable_cqrs_pure_pro_read`.

  **Three of this entry's own claims were wrong** and are corrected here rather than closed over:
  - `gate()` is **10** callsites, not "15+".
  - `calculateCurrentStreak()` did **not** have "zero live callers" — `lib/` yes, but
    `test/train/streak_anchor_test.dart:42,73` called it and
    `test/contracts/streaks_writer_to_reader_test.dart:59` *source-grepped that the symbol
    exists*. That test demanded the presence of the defect; it now pins the split pair.
  - A fourth item, found while building the gate: `lib/CLAUDE.md` cited
    `check_writer_reader_drift.dart` and `check_subscription_gate.dart` as live pre-commit
    gates. **Neither has ever existed** — same class as this board's own
    `check_open_issues_reconciled.dart` note. Corrected.

  **`getOrCreateReferralCode()` → `verified_clean`, deliberately not renamed.** The hidden write
  is real (a live Postgres upsert via `_generateNewCode`), but "get-or-create" already announces
  the create, and there is exactly one callsite (`invite_friends_sheet.dart:64`). The decision is
  recorded as a reasoned entry in the gate's exemption ledger rather than in prose, so it cannot
  rot silently.

  **The gate (§4.11, shipped in an earlier commit than the refactor):**
  `scripts/check_cqrs_query_naming.dart` + `scripts/cqrs_query_naming_lib.dart`, negative-
  controlled by `test/contracts/cqrs_query_naming_gate_test.dart` against the committed fixture
  `test/fixtures/cqrs_gate/violations.dart`. It deliberately does NOT implement this entry's own
  proposed test (grep bodies for `recordNonFatal`) — that pattern is what forced the 2026-07-29
  removal of `getCurrentRank()`, so catch blocks are stripped first. It also needed a
  writer-verb layer (rule 4 routes writes through repositories, so `box.put(` is the rare shape)
  and TRANSITIVE same-file delegation resolution, without which it missed its own worked example.
  `lib/`: 135 members scanned, 2 mutate, both exempted with reasons, 0 unexempted.

  Behavioral: `test/contracts/subscription_cqrs_behavioral_test.dart` (11 tests). Groups A and B
  are a controlled pair — identical seed and hook counter, differing only in which read is
  called: pure fires 0 invalidations and leaves Hive byte-identical, decision fires ≥1 and wipes.

## OI-45 — L27 concurrency races: 4 unguarded getX→modify→setX patterns (P1)

- **Status**: CLOSED
- **Blocked on**: none — Unit 3a (`6258622b`), Unit 3b (`fa05aa88`) and Unit 3c + the
  behavioral-test gap (2026-08-01, `c8f3d1`) have all landed. See the final closure block below.
- **Verified**: 2026-08-01
- **Identified**: 2026-05-17 · OI-43 / L27 lens scan
- **Risk class**: lost-update race on shared state
- **Effort**: Unit 3b ~1-2 days (new migration + RPC + local version tracking) + Unit 3c ~0.5 day
  (needs its own conflict-resolution design, not a mechanical fix)
- **Top findings:**
  - ~~**CRITICAL**~~ **[CORRECTED 2026-07-29, usage-counter-race batch: downgraded to LOW — this rating does not hold, see the second correction block below]** `UsageCounterService.increment()` (line 74-79) — cross-device race could let users bypass daily caps. Two simultaneous scan-meal requests → only 1 counted. Pattern: `final c = read(); write(c+1)` with no atomicity. Fix: Postgres RPC with FOR UPDATE row lock (mirror `update_streak_progress`).
  - ~~**HIGH**~~ **[CLOSED 2026-07-30, progress-map-consolidation batch Unit 3a — see the third correction block below]** `UserRepository.updateProgress()` (line 75-84) — 4 writers (updateProgress, updateProfileFields, StreakProgressService.commitRefill, commitConsume) all do read-modify-write on the same `progress` map. Lost updates likely.
  - ~~**HIGH**~~ **[DOWNGRADED + CLOSED 2026-07-30, Unit 3a — no live race; see third correction block]** `BadgeService.checkAndUnlock()` — 2 writers (checkAndUnlock + checkAll). Rapid-fire achievement triggers can lose newly-unlocked badges.
  - ~~**MEDIUM**~~ **[CLOSED 2026-07-30, Unit 3a — see third correction block]** `HealthSyncService.syncToHive()` line 190-192 — TOCTOU between `existing == null` check and `put()`.
- **Already mitigated**: StreakProgressService uses migration 056 `update_streak_progress` RPC (the canonical pattern). WorkoutWriteService uses per-(date,exerciseName) `synchronized` mutex.
- **CORRECTED 2026-07-29** (oi-board-corrections batch), re-verified against live code:
  1. **`increment()` CONFIRMED exactly as described** — `usage_counter_service.dart:100-106`,
     still a raw `read; write(current+1)` with zero atomicity. CRITICAL rating stands.
     **[SUPERSEDED same day by the usage-counter-race batch correction further below — this
     pass re-confirmed the code SHAPE but never tested whether that shape actually produces a
     lost update at runtime. It doesn't. See the later correction block for the full
     verification.]**
  2. **`UserRepository.updateProgress()` race is real but 3x UNDER-counted.** Real writer set
     is **12+ callsites across 9 files** `[CORRECTED 2026-07-30, Unit 3a round-2 review, via a
     fresh grep: 15 write callsites (13 updateProgress + 2 saveProgress) across 11 files — the
     "9 files" figure was set early and never recounted as the list below grew; see item 6 of
     the third correction block below]`: `user_repository.dart` `updateProgress:133` +
     `saveProgress:89`; `streak_progress_service.dart` `commitRefill:61`, `commitConsume:126`,
     `grantFirstProFreezes:213`, `resetToFreeCapOnLapse:245`; `workout_repository.dart:247`
     (`_persistCurrentStreakDays`); plus callers in `simulation_service.dart`,
     `pro_phase_advance.dart`, `phase_progress_reconciler.dart`, `graduation_screen.dart`,
     `restoring_screen.dart`, `train_provider.dart`, `home_screen.dart`,
     `onboarding_provider.dart`. **`updateProfileFields` does NOT belong on this list** — it
     writes the separate `profile` Hive key via `ProfileWriteService.patchProfile`, which is
     already `Completer`-mutex-protected (`profile_write_service.dart:46,128`) — a genuine
     canonical pattern already in the repo, cite it alongside migration 056.
  3. **`checkAndUnlock`/`checkAll` DOWNGRADED from HIGH.** Both bodies are fully synchronous —
     no `await` between the `_box.get` read and the `_box.put` write — so there is no live
     interleaving window today under Dart's single-isolate model. Worth a defensive mutex
     anyway (a future edit could add an `await` mid-body), but it is not an active race.
  4. **"WorkoutWriteService uses a `synchronized` mutex" is WRONG.** It's a hand-rolled
     `Map<String, Completer<void>>` (`workout_write_service.dart:41,1083-1092`), not the
     `synchronized` Dart package (that package IS used elsewhere — `hive_user_session.dart` —
     which is likely the source of the mix-up).
  5. **`HealthSyncService.syncToHive()` CONFIRMED**, citation refreshed to `:148` (check at
     `:197`, put at `:199`).
- **CORRECTED 2026-07-29** (usage-counter-race batch, Unit 2 of the same 8-unit batch as the
  correction above — same day, later pass) — **finding 1's "CRITICAL rating stands" was itself
  wrong, on two independent axes, both now closed/verified:**
  1. **The same-device race does not exist — verified, not assumed.** A behavioral test firing
     two concurrent `increment()` calls via `Future.wait` (not sequentially awaited) against the
     UNMODIFIED pre-fix code still counted both — no lost update. Root cause of the non-race:
     `MigratedKey.read` is fully SYNCHRONOUS, and Hive's `Box.put()` mutates its in-memory
     keystore SYNCHRONOUSLY before its own first internal `await` (only the disk flush is
     actually async). Since `increment()`'s only `await` comes AFTER its read, and Dart is
     single-threaded/cooperative, nothing can preempt a caller between its read and its write's
     in-memory landing. This is the SAME structural-safety class already identified above for
     finding 3 (`checkAndUnlock`/`checkAll`) — it just wasn't checked for `increment()` in the
     prior pass, which re-confirmed the CODE SHAPE (`read; write(current+1)`, still true) but
     not the actual RUNTIME interleaving behavior that shape implies.
  2. **The cap-bypass concern is now server-enforced regardless.** All three features this
     service gates now have an authoritative Postgres trigger backstop on `ai_coach_interactions`
     (ai-text-log: migration 026, pre-existing; scan_meal + cart_auditor combined: migration 111,
     2026-07-29, same-day Unit 4 of this batch) — a lost or stale local counter can no longer let
     a request past the real cap, cross-device or same-device; worst case is a stale "X remaining"
     display or a request the server correctly 429s.
  **Downgraded CRITICAL → LOW (display-accuracy only, not a cap-bypass).** A per-key `Completer`
  mutex was added anyway as defense-in-depth (matching the `ProfileWriteService`/
  `WorkoutWriteService` convention for shared Hive-backed state) — not because a reproducible bug
  was found on `increment()` itself, since none was. Same fix applied to the sibling
  `MessageLimitNotifier.incrementToday()` (chat's display counter, `ai_coach_provider.dart:460`),
  found while investigating this finding — identical shape, identical structural non-race, chat's
  real cap also now server-enforced (`trg_chat_app_rate_limit`, migration 111).
  **Independent round-1 review of this correction raised a second, distinct mechanism the
  "structurally impossible" analysis above hadn't considered:** `checkAndResetCounters()`
  (`usage_counter_service.dart:209`) is a SECOND, previously-unlocked writer of the same 3 keys —
  fired on every app-resume, not just cold boot (`day_rollover_service.dart:140`) — with 4
  genuinely-yielding sequential `await` writes unlike `increment()`'s single-await-after-mutation
  shape, a plausible mechanism for a reset-vs-increment race. **Applying the exact same rigor
  demanded of finding 1 (test the actual pre-fix/unlocked code, don't reason from the mechanism
  alone):** a `Future.wait([checkAndResetCounters(), increment()])` concurrent-dispatch test was
  run against BOTH the locked and unlocked reset code — **the corrupted outcome did not reproduce
  either way, and round-2 review sharpened why: this is provably DETERMINISTIC, not merely
  "not observed."** A list literal `[a(), b()]` invokes `a()` then `b()` in that fixed order, and
  calling an async function runs synchronously to its first true suspend point, so
  `checkAndResetCounters()` (listed first)'s reset write lands in Hive's in-memory keystore
  (synchronous, inside `Box.put()`) before `increment()` (listed second) is even invoked.
  Reversing the argument order reverses the outcome (verified empirically, 20/20 runs each
  direction). The lock was added anyway, same per-key `_withLock` as `increment()`, as
  defense-in-depth against a dispatch shape this specific guarantee doesn't reach (independently
  event-loop-scheduled callers, should a future refactor add a genuine `await` before either
  read) — not because a reproducible bug was confirmed today. An earlier draft of this correction
  briefly claimed "a narrow race was real, fixed" before this verification step was run against
  the unlocked code; that claim did not survive the check and is corrected here rather than left
  standing.
  **B-pass review (the mandatory pre-merge 5-lens pass, §4.3) then found a THIRD shape that IS a
  genuine, reproducible bug — unlike every other race investigated in this correction:**
  `DayRolloverObserver` (`day_rollover_service.dart`) has no re-entrancy guard, and its staleness
  gate is written well after `checkAndResetCounters()` returns — a duplicate `resumed` lifecycle
  event before the first rollover completes dispatches a SECOND, independently-scheduled
  `checkAndResetCounters()` call, which (unlike the single-resetter case above) is NOT gated
  against observing stale state. Verified as real by reverting the fix: a synchronous
  `Future.wait([reset, increment, reset])` construction reliably lost the increment 20/20 runs.
  Closed with an outer double-checked-locking guard (`_dailyResetLockKey`) wrapping the entire
  staleness-check-and-reset body, staleness re-checked after acquiring the lock — verified closed
  20/20 runs across 3 orderings post-fix. This is the one fix in this whole investigation that is
  a confirmed-bug fix, not defense-in-depth; see
  `docs/diagnoses/2026-07-29-usage-counter-race-c9e3b1.md`'s "B-pass review" section for the full
  mechanism. Same B-pass round also closed a test-coverage gap: `MessageLimitNotifier.incrementToday()`'s
  lock had only a source-grep test, not a behavioral one — added, and honestly found to NOT
  discriminate (same non-race as `increment()` itself), so documented as invariant-pinning like
  its sibling.
  **Unplanned finding, also closed in the same batch:** the combined scan_meal+cart_auditor
  server cap (15/day, migration 111) undershot the documented PRO product promise
  (`docs/architecture/business-rules.md`: 10 scan-meals/day + 10 cart-audits/day independently =
  20 combined) — a compliant PRO user following the client's own displayed "remaining" counts
  could hit a live 429 well within their documented allowance. Founder decision: raise the server
  to match the documented promise (migration 114, 15→20), not lower the promise to match the
  server. Not a NEW bug introduced by this batch — the 15 value pre-dates it (an existing
  check-then-insert pre-check in `ai-proxy/index.ts`); migration 111 just made it, for the first
  time, an unconditionally-enforced trigger. **Applied live 2026-07-30T06:06:57+05:30** —
  verified via `pg_proc` source + the full live-Postgres behavioral test (20 rows succeed, 21st
  correctly rejected with `cap=20`). The mismatch is closed, not just designed.
  **Findings 2-4 (`UserRepository.updateProgress`, `BadgeService.checkAndUnlock`/`checkAll`,
  `HealthSyncService.syncToHive`) are UNCHANGED by this pass — still open, still Unit 3's scope.**
  This OI stays OPEN; only finding 1 (+ the newly-discovered cap-value mismatch) closes here.
- **CORRECTED 2026-07-30** (progress-map-consolidation batch, Unit 3a — findings 2-4, same
  investigate-then-verify discipline as the two corrections above):
  1. **Finding 2 (`UserRepository.updateProgress`) — SAME-DEVICE half closed; CROSS-DEVICE half
     is NOT (that's Unit 3b, not started).** A `Completer`-based mutex mirroring
     `ProfileWriteService._withLock` was built first, matching the established codebase
     convention — then tested with the same rigor as `increment()`'s own investigation: disabled,
     full suite re-run, compared. Two findings: (a) it gave NO correctness benefit for any
     concurrent `updateProgress`/`saveProgress` pairing tested via `Future.wait` (identical
     structural-safety class to `increment()` — Hive's `Box.put()` lands synchronously, list-order
     dispatch determinism); (b) it ACTIVELY BROKE 2 pre-existing tests
     (`streak_decay_reckon_permanent_ledger_test.dart`) by serializing two previously-independent
     UNAWAITED fire-and-forget writers (`StreakProgressService.commitConsume` +
     `WorkoutRepository._persistCurrentStreakDays`, both fired within one
     `reckonStreakDecayAndPersist()` flow) into a genuine queue — a real timing regression, no
     offsetting correctness gain. **The mutex was removed, not patched around.** The GENUINE,
     confirmed bug is different and simpler: `pro_phase_advance.dart` and `simulation_service.dart`
     read `progress`, awaited REAL plan-generation work (tens-hundreds of ms), then wrote the WHOLE
     map back from that pre-await snapshot — clobbering anything else that landed during the gap.
     Reproduced directly (not argued) and fixed by converting both to `updateProgress(delta)`,
     which re-reads fresh state at write time regardless of lock. Full account:
     `docs/diagnoses/2026-07-30-progress-map-stale-snapshot-d5c8a3.md`.
  2. **Finding 3 (`BadgeService`) — CONFIRMED no live race, same as the earlier pass already
     found; left unlocked, pinned with a synchronous-invariant tripwire test instead of adding
     lock machinery for a race that cannot occur today.**
  3. **Finding 4 (`HealthSyncService.syncToHive`) — CONFIRMED genuine, closed.** Called both on
     app launch and via the Settings health-sync toggle; its only real await gap sits BEFORE the
     weight read-check-write (inside `fetchLatestWeight`), not between them, so two overlapping
     calls can both pass the `existing == null` guard before either writes. Closed with a
     whole-method in-flight-`Future` dedup guard — a second concurrent caller now awaits the
     first call's result instead of independently re-running the fetch and the unguarded
     check-write. **Round-1 review found a P2 in this exact fix**: the dedup guard's `Completer`
     called `complete()` unconditionally in `finally`, so a deduped follower would see "success"
     even when the leader's sync actually threw — fixed to propagate the real outcome
     (`completeError` + `rethrow`) to every waiter. **Round-2 review then found a P1 in THAT
     fix** (exactly the risk this repo's §4.12 names — "the corrections themselves can introduce
     new defects"): in the common case (no concurrent follower ever calls `syncToHive()` while
     one is in flight), nobody ever attaches a listener to `completer.future` — Dart treats a
     `completeError()` on an unlistened `Future` as an unhandled error and reports it a SECOND
     time to the current `Zone`, which this app's `main.dart` wiring turns into a duplicate FATAL
     Crashlytics report on every ordinary (non-concurrent) sync failure. Independently reproduced
     via a `runZonedGuarded` repro script, not taken on the reviewing agent's word. Fixed by
     attaching a no-op `completer.future.catchError((_) {})` immediately, before the first
     `await` — verified (a second repro) this silences the phantom duplicate without preventing a
     real follower from observing the true outcome via its own listener on the same `Future`.
  4. **Unplanned finding, NOT closed here, spun out as Unit 3b:** `update_streak_progress`
     (migration 056, built 2026-05-11 specifically for this OI's cross-device concern) has been
     **dormant for 2.5 months** — confirmed via its own migration-096 header comment AND an
     exhaustive `.rpc(` grep across `lib/` (one hit, unrelated to progress). Both cloud-push paths
     for the `progress` map (`syncFreezes()`, `_syncUserProgress()`) are plain unversioned
     upserts with zero optimistic-lock protection today. Closing this requires: wiring the
     already-built RPC into `syncFreezes()`, a new sibling RPC for the ~10-11 fields
     `_syncUserProgress` doesn't cover, local version tracking, and bounded retry-on-mismatch —
     none of which exist in this codebase's progress-sync path today. Scoped out of Unit 3a as a
     separable, higher-risk piece (new migration + new local state vs. Unit 3a's already-shipped,
     fully local, empirically-verified fix) rather than folded in or silently dropped.
  5. **Second unplanned finding, found by round-1 review of Unit 3a's own diff, NOT closed here,
     spun out as Unit 3c:** `graduation_screen.dart`'s `_onPro()` (lines 560-670) has the SAME
     general bug class this OI is about — `currentPhase`/`nextPhase` are computed at
     lines 568/573, BEFORE the slow `await scheduleSvc.generateAndSchedule(...)` (lines 642-659),
     then the pre-await `nextPhase` is written via `updateProgress({'current_phase': nextPhase,
     ...})` at line 665. Narrower blast radius than the fixed bug — already `updateProgress`
     (delta), not a whole-map `saveProgress`, so only `current_phase`/`current_week`/
     `phase_started_at`/`plan_generated_at` are at risk, and only if an independent concurrent
     advance (e.g. `pro_phase_advance.dart`'s splash-time auto-advance) lands during the window.
     Not a mechanical copy of Unit 3a's fix: `generateAndSchedule` has already produced real
     schedule rows for `nextPhase` by the time of the stale write, so the correct resolution
     needs its own conflict-resolution design, not a delta-conversion. Full account:
     `docs/diagnoses/2026-07-30-progress-map-stale-snapshot-d5c8a3.md`'s "Round-1 review" section.
  6. **Round-2 review of Unit 3a's own diff, 3 more findings, all fixed here (no new open
     residual):** (a) the P1 named above in finding 4's own entry — a duplicate-Zone-error
     footgun in round-1's completer fix, fixed with a silencing listener. (b) A stale line
     citation (`_syncToHiveLocked` is at line 189, not 177). (c) The "12+ callsites across 9
     files" figure quoted at the top of finding 2 above was itself stale — a number set early
     and copy-pasted forward without being recounted as the enumerated writer list grew across
     three separate correction passes. Freshly re-counted via `grep -rn
     '\.updateProgress(\|\.saveProgress('` across `lib/`: **15 write callsites (13
     updateProgress + 2 saveProgress) across 11 files** (10 external callers +
     `user_repository.dart` itself, where `saveProgress`'s own body performs the actual Hive
     `put`) — this is now the correct figure, superseding "12+ / 9" everywhere it appears on
     this board. Full account of all 4 round-2 findings (a P3 test-scoping bug in
     `badge_service_synchronous_invariant_test.dart` also fixed, not board-relevant):
     `docs/diagnoses/2026-07-30-progress-map-stale-snapshot-d5c8a3.md`'s "Round-2 review" section.
  **This OI stays OPEN — findings 2-4's SAME-DEVICE / no-live-race / dedup halves are closed;
  finding 2's CROSS-DEVICE half is Unit 3b's scope, and the round-1-review-found
  `graduation_screen.dart` stale-write bug is Unit 3c's scope — neither started.**
- **CLOSED 2026-07-30** (cross-device-progress-lock batch, Unit 3b — finding 2's CROSS-DEVICE half,
  the item this OI's own text names above): the dormant `update_streak_progress` RPC (migration
  056, built 2026-05-11, never wired — see finding 4 in the prior correction block) is now wired
  into `syncFreezes()`; a new sibling RPC (migration 115, `update_user_progress_snapshot`) covers
  the 11 fields `_syncUserProgress` pushes that `update_streak_progress` doesn't. All 3 previously
  version-blind writers (`syncFreezes`, `_syncUserProgress`,
  `UserRepository.syncOnboardingToSupabase`'s onboarding-replay path via
  `pushOnboardingProgressSnapshot`) now route through version-aware writes with bounded
  retry-on-conflict. Full account: `docs/diagnoses/2026-07-30-cross-device-progress-optimistic-lock-e6b9c4.md`.
  Review pipeline converged before landing — 3 independent context-blind rounds + 3 B-pass
  dispatches + 1 11-lens Hermes pass, every single one found a real defect, severity strictly
  decreasing each round (the genuine-convergence signal per §4.12.1, not a unit too large):
  a P0 anon-executable grant on the new RPC (Postgres default-privileges bypass PUBLIC entirely —
  same class as diagnose a9d3f1); a stale pre-await Hive snapshot in both retry helpers that could
  clobber a concurrent same-device write (mirroring Unit 3a's own central bug, caught here by
  Hermes then again by round-3 review after the first fix only covered one of the two retry
  helpers); GREATEST-guards added to 3 monotonic "record" fields (`total_workouts_done`,
  `deployments_complete`, `longest_gap_days`) that were plain `COALESCE` and could silently regress
  on a stale-value retry — `longest_gap_days`'s guard is currently dormant (no live writer
  populates it yet) but closed proactively rather than left as a known gap for whenever one does.
  Migration 115 applied live against `dedsavbjuwgarrhphgnl` (2026-07-30T17:35:29+05:30), ACL
  independently re-verified post-apply via `has_function_privilege` (anon blocked, authenticated +
  service_role executable, matching the P0 fix). 21/21 live-Postgres regression cases (rollback
  transaction, run against the exact content subsequently applied), 46 wiring/contract tests, 6
  behavioral tests for the round-3-added `mergeRpcParamsPreferringNonNull` helper. Residual, NOT
  closed here: `restore-user-snapshot` Edge Function needs a redeploy for its freezes projection's
  new 5th column (`streak_progress_version`) — self-healing in the meantime (client degrades
  safely on an absent key, pinned by its own parity test), tracked as a separate follow-up
  requiring its own deploy authorization, not bundled into this merge. **OI-45 stays OPEN — only
  Unit 3c (`graduation_screen.dart`) and the Unit 3a behavioral-test-coverage gap remain.**
- **CLOSED 2026-08-01** (oi45-phase-advance-monotonic batch, Unit 3c + the Unit 3a
  behavioral-test-coverage gap — the last two items this OI's own text named above; shipped
  together because both needed the same test seam). Full account:
  `docs/diagnoses/2026-08-01-phase-advance-stale-target-c8f3d1.md`.
  1. **Unit 3c is BROADER than finding 5 described, and the description's core premise was
     wrong in the user's favour.** Finding 5 called it "narrower blast radius than the fixed
     bug — already `updateProgress` (delta)". The delta form is indeed safer for the OTHER
     fields, but the `current_phase` VALUE in that delta was still the pre-await one — so the
     residual was not unique to `graduation_screen` at all: `pro_phase_advance.dart:117` and
     `simulation_service.dart:565`, the two callsites Unit 3a "fixed", carried the identical
     stale value. All three now route through one monotonic writer
     (`pro_phase_advance.dart` `commitPhaseAdvance`) that re-reads `current_phase` at write
     time and refuses a lower-or-equal value. Verified root fact: `current_phase` had **no
     monotonic guard anywhere** — `saveProgress` guards `deployments_complete` and writes
     `current_phase` straight through (`user_repository.dart:128-135`).
  2. **A second, likelier defect finding 5 did not name:** `graduation_screen` ran
     `generateAndSchedule` entirely OUTSIDE the module-private advance mutex, so a splash pass
     and a graduation unlock could each generate the same phase — the second overwriting the
     first's `schedule_*` rows and `plan_start` under a user already looking at the plan. The
     mutex is now shared (`withPhaseAdvanceLock`) and graduation takes it around generation +
     write, never across the choice sheet.
  3. **The guard that existed never ran.** `graduation_screen`'s live-phase abort re-check sat
     inside `if (offerChoice)`, and `offerChoice` requires
     `PlanEngineFlags.adherenceGateEnabled` — ship-dark, DEFAULT OFF — so on the production
     default path it had never executed. Hoisted out. **Round-1 review then corrected the
     credit given to that hoist:** on the flag-OFF path there is no `await` between the
     `progress` read and the re-check, so it is provably unreachable today and buys nothing
     until the adherence gate flips ON. What actually closes the default-path hole is the
     shared lock plus `commitPhaseAdvance`'s write-time re-read. Recorded because the first
     draft of this closure claimed the hoist "guards every unlock".
  4. **Task #41 (the Unit-3a B-pass coverage gap) closed, and that B-pass's diagnosis
     corrected.** It attributed the gap to needing "genuinely novel test infrastructure";
     really, driving real plan generation in a test was already established
     (`repeat_content_scheduling_test.dart:154-195`) and no provider override is needed. The
     actual blocker was the auth seam — `ensureOpenedForCurrentSession()` returns null with no
     Supabase, so the function returned `false` on its second line. Those two lines moved into
     the public wrapper; the core is now `@visibleForTesting` and driven for real.
  5. **14 tests, both behavioral ones proven to discriminate by negative control** (reverting
     the guard fails the demotion test; reverting to a whole-map `saveProgress` fails the
     unrelated-field test). An early draft of the demotion test was a **false green** — a 20 ms
     delay let generation finish first, making the interposed write simply the last writer;
     replaced with a single event-loop yield plus an explicit ordering precondition so a miss
     fails loudly. Recorded because the failure mode is generic to every interposition test.
  6. **Not fixed, not applicable:** no data repair. A phase demoted by this in the past leaves
     no trace distinguishing it from a legitimate value, so the historical incidence is
     unknown rather than clean — stated as unknown.

## OI-82 — `promote-community-item` calls an RPC that does not exist on this project (P2)

- **Status**: CLOSED IN SOURCE · 2026-08-07 · branch `claude/work-session-3rqcp5` (Unit 1).
  Diagnose `d5b8c2`; test `test/contracts/promote_community_vote_tally_test.dart` (5 assertions,
  negative-controlled by reinstating the defect). **The redeploy is NOT done — see below.**
- **Blocked on**: FOUNDER, for the redeploy only. The code fix is landed; the DEPLOYED bundle still
  contains the dead call until `promote-community-item` is redeployed, which per §4.3 is a separate
  explicit authorization (plan approval ≠ deploy approval). The session that made the fix also had
  no `supabase/.supabase/` access token, so the host-shell deploy path was not available from it.
  Stated rather than omitted because conflating "committed" with "live" is precisely what OI-47 was
  caught doing.
- **Verified**: 2026-08-07 — premise RE-CONFIRMED LIVE today, not inherited: `pg_proc` across every
  schema on `dedsavbjuwgarrhphgnl` returns **zero rows** for `community_votes_summary`.
- **Identified**: 2026-08-01, while waiving RPC reads for the OI-79 gate.
- **What was wrong**: `promote-community-item/index.ts:128` and `:197` both called
  `.rpc("community_votes_summary")`. The function does not exist, so `.rpc()` returned
  `{data: null, error}` (PostgREST reports a missing function as an error object rather than
  throwing) and `candidates ?? fallbackCount(...)` fell through on every tick — the primary
  vote-summary path had never executed in production.
- **What this entry MISSED, and it is the more interesting half**: the error was also
  **unreportable**. The guard was `if (countErr && !list)`, but `fallbackCount` returns `[]` on
  failure and `![]` is `false` in JS, so the branch could not execute even when `countErr` was set.
  A dead guard wrapped a dead call and the pair source-greps as working error handling — the
  literal shape of the source-grep-false-confidence class. (That class is named after a
  `feedback_*.md` that lives only in the harness-local memory directory and is NOT in this repo —
  `memory/MEMORY.md:8` documents that trap. Stating the class in words here so the reference is
  followable from a clone, per the same lesson.)
- **Intent decided (2026-08-07, founder): DELETE the call, promote the tally.** Evidence: no
  migration in the repo has ever defined the function — the sole textual match in
  `supabase/migrations` is a PROSE COMMENT at `101_admin_dashboard_metrics_functions.sql:16` citing
  it as an example of an *existing* public function, which it is not (that comment is NOT corrected
  here — see the tier note below). So there was no unapplied migration to restore; it was speculative code whose
  helper was never written. `fallbackCount` already computed exactly what the RPC's name promises —
  same `{item_id, approves}` shape, same `APPROVAL_THRESHOLD` applied identically — so creating the
  RPC would have meant inventing unspecified ranking behaviour to replace a path that already works.
- **Fix landed**: both `.rpc()` calls, both `oi79-ok` waiver comments and both dead `countErr`
  guards deleted; `fallbackCount` renamed `countApproveVotes` and called directly; its doc comment
  rewritten (it had described itself as a fallback "if the RPC helper doesn't exist yet"). The
  waivers had to go WITH the calls: `check_unbounded_cron_reads.dart` matches waivers by line
  proximity, so an orphaned one can drift onto a neighbouring read and silently bless it. Gate now
  exits 0 with 3 waived reads repo-wide, down from 5, and none in this file.
- **Live state at close (why this closure does not overclaim)**: the entire community-promotion
  surface is dormant — 0 approve votes ever cast, 0 items approved, 0 rows in `food_database` or
  `exercise_library` with `source='community'`. Removing a path that never returned a row cannot
  change an outcome. This was a diagnosability fix, not a user-visible one.
- **Tier note — why migration 101's false-precedent comment was left alone**: that file already
  contains the literal phrase "SECURITY DEFINER" (line 33, plus the `security definer` clauses on
  the three functions it defines), and `blast_radius_content_rules_lib.dart` matches WHOLE-FILE
  content rather than the diff hunk. Editing even a comment there escalates the whole batch
  platform → **catastrophic**, pulling in a hermes pass. Measured, not assumed: staged →
  `catastrophic`, unstaged → `platform`. Tracked as ledger entry `MIG-101-COMMENT` in
  `docs/audit/oi_unit1_backlog.closure.yaml` to ride with the OI-78 unit, which must author a
  migration at that tier anyway. Recorded here because "why didn't they fix the obvious one-line
  comment" is the first question a reader will have.

## OI-79 — Un-ranged PostgREST reads silently truncate at db-max-rows (1000) in cron candidate scans (P1)

- **Status**: CLOSED (2026-08-01, Unit 9 — branch `oi79-paged-cron-reads`, commits `cda5b62c`
  → `017014f1` → `337bf6eb`)
- **Blocked on**: none
- **Verified**: 2026-08-01 (Hermes L31, Unit 5 re-engagement-prefilter) — empirically confirmed
  live, not inferred: an unbounded `GET /rest/v1/food_database?select=id` returns
  ~~`HTTP/1.1 206 Partial Content` with `Content-Range: 0-999/1431`~~.

- **CORRECTION 1 (2026-08-01, Unit 9 — the response is 200, not 206).** Re-measured live against
  `food_database`: the bare read returns **`HTTP 200 OK`**, `Content-Range: 0-999/*`, 1000 rows,
  `error === null`. A 206 requires `Prefer: count=exact`, which supabase-js does not send. This
  matters and is not pedantry — the original text implied a status code a caller could branch on.
  There is none, and the total is `*`, so the response does not even carry what you would need to
  detect the loss. The only signal is the row count, and it is ambiguous.
- **CORRECTION 2 (same pass).** The `morning-alert` pagination precedent cited at `:583-594` is a
  *different and better* pattern than the `.range()` loop this OI implied: it passes `p_offset`/
  `p_limit` into an RPC so ordering and paging both happen server-side. The `.range()` loop is at
  `:790-810`. Also: `.range()` CANNOT raise the cap (a `Range: 0-1499` still yields 1000), and no
  per-role override exists (`pg_db_role_setting` → 0 rows), so `service_role` — what every cron
  uses — is capped like everyone else.
- **Path B resolved.** This OI left "does the cap apply to RPCs?" as *very likely, not proven*. It
  is now irrelevant rather than answered: the helpers page unconditionally, so the behaviour is
  correct either way.
- **Scope found to be larger than filed.** OI-79 named 2 sites. Re-running the lens across the
  whole cron fleet found **21 reads in 4 distinct classes**, one WORSE than the under-coverage
  filed here: truncated `.in()` joins that decide who is EXCLUDED, which do not skip a user but
  *misclassify* one — e.g. `protein-gap-alert` sending "you're short on protein" to someone who hit
  their target (bites at ~250 active-PRO users), and `_shared/notification_prefs` clipping the
  preference tail so every notification toggle past ~175 users was silently ignored under its own
  ABSENT⇒SEND rule.
- **Fix**: `supabase/functions/_shared/paged_fetch.ts` (`fetchAllPages`/`fetchAllByIds`; `orderBy`
  required with no default, since a pagination loop without a stable sort key is its own bug),
  every site routed through it, plus gate `scripts/check_unbounded_cron_reads.dart`.
- **Nothing was truncating live.** 18 users; largest per-user table 565 rows. This was a latent
  correctness fix landed before growth, not an outage — stated so the closure does not overclaim.
- **Evidence**: diagnose `docs/diagnoses/2026-08-01-unbounded-cron-reads-d3f7b2.md`; ledger
  `docs/audit/2026_08_01_oi79_paged_cron_reads_closures.yaml` (41/41 terminal); behavioral proof
  end-to-end against live PostgREST (bare read 1000/`error===null` vs `fetchAllPages` 1431 = exact
  server count, no duplicates across page boundaries); 316 Deno tests; ×2 context-blind review +
  B-pass per §4.12 (`docs/plan-reviews/oi79-paged-cron-reads.md`).
- **Spawned**: OI-80 (below).
- **Identified**: 2026-08-01 · Hermes lens L31 (cron efficiency) during Unit 5's catastrophic-tier
  review.
- **What's wrong**: PostgREST caps an un-ranged response at `db-max-rows` (1000 on this project).
  **supabase-js does NOT treat a 206 as an error** — `error` is null and `data` is simply short, so
  a truncated read is indistinguishable from a small one. `re-engagement/index.ts` has no `.range(`
  or `.limit(` on either candidate path:
  - **Path A** (`.from("coach_memory").select(...).gte("dropout_risk_score", 0.5)`) — REAL,
    empirically confirmed class. At >1000 high-risk users it silently processes a truncated set.
  - **Path B** (the `find_reengagement_silent_candidates` RPC added by migration 117) — PARTIAL.
    PostgREST documents `db-max-rows` as applying to "table, view, or **stored procedure**" (same
    code path), but this could NOT be empirically proven on this project: no anon-executable
    set-returning function here can return >1000 rows (only 18 live users). Treat as very likely,
    not proven.
  - Same exposure very likely applies to the other unpaginated cron candidate scans — `i-see-you-callout`
    paginates (`PAGE_SIZE=1000`), `morning-alert` paginates (`:583-594`), but the rest were not
    audited under this lens. **Scope the fix by re-running the lens across all cron functions, not
    just the two named here.**
- **NOT introduced by Unit 5 — Unit 5 strictly improved it.** The pre-migration-117 Path B
  truncated an *unordered, unfiltered* `.from("users")` fetch at 1000 rows *before* any activity
  filtering, so it could yield ~0 genuinely-silent users; the RPC returns up to 1000
  *already-filtered* ones. Unit 5 added saturation DETECTION (a loud `console.warn` naming this OI
  when either path returns >= 1000 rows, `re-engagement/index.ts:154` and `:240`) so the condition
  is no longer silent — but detection is not a fix.
- **Fix shape**: a `.range(offset, offset + PAGE_SIZE - 1)` pagination loop over both paths, with
  in-repo precedent at `morning-alert/index.ts:583-594` (`PAGE_SIZE` + offset loop, `hasMore`
  termination on a short page). `.range()` works on `.rpc()` calls as well as table selects.
  Cross-check while doing this: `active_users_for_signals()` carries an internal `limit 5000`,
  which is UNREACHABLE through PostgREST if the cap applies to RPCs — contradicting
  `compute-coach-signals/index.ts:6-8`'s "worst-case is 5000" comment. Same class; resolve together.
- **Blast radius estimate**: `account` (Edge Function logic only, no migration, no client) —
  confirm via `scripts/blast_radius_from_diff.dart` at diff time.

## OI-50 — L37 empty/null-shape readers: 23 risky accesses across 6 files (P2)

- **Status**: CLOSED
- **Blocked on**: none — Unit 7 (2026-08-02, diagnose `d4e7c2`) landed both confirmed
  silent-wrong sites. See the final closure block below.
- **Verified**: 2026-08-02
- **Identified**: 2026-05-17 · OI-43 / L37 lens scan
- **Risk class**: runtime crash OR silent-wrong on malformed/empty Hive shapes
- **Effort**: ~1-2 days (8 contract tests + null-guard refactors)
- **Top findings (6 crashes + 17 silent-wrong):**
  - **CRASH** `train_provider.dart:72` — `sets.first` on empty List throws RangeError.
  - **CRASH** `todays_meals_card.dart:340` — `mealType[0]` indexes potentially-null string.
  - **CRASH** `workout_receipt_card.dart:450` — null deref if `box.get(k)` returns null then `val['type']` access.
  - **SILENT-WRONG** `workout_receipt_card.dart:380` — `log['sets'] ?? log['sets_detail']` both missing → empty path taken → zero reps rendered.
  - **SILENT-WRONG** `edit_workout_log_sheet.dart:938` — fallback to `sets_completed` key without existence check.
- **Already clean** (canonical pattern): `workout_read_service.dart`, `profile_provider.dart` — both use `if (X is List && X.isNotEmpty)` then `for (final s in X) if (s is Map)` guards consistently.
- **Fix shape**: per-file null-guard refactor + contract tests with `empty | malformed | missing-key | wrong-type` cases (the L37 charter pattern).
- **CORRECTED 2026-07-29** (oi-board-corrections batch) — **3 of the 5 named "CRASH" findings
  are WRONG; all already guarded.** Verified live, plus a broad `.first`/`.last`/bracket-index
  sweep across all of `lib/` found no further live instances:
  1. `train_provider.dart` `sets.first` (now at `:85`, moved from `:72`) — guarded, `if (sets
     is List && sets.isNotEmpty)` immediately precedes it at `:84`. No crash reachable.
  2. `todays_meals_card.dart:340` `mealType[0]` — **the citation doesn't exist**; that line is
     a section-divider comment (`// ── Empty slot ──...`), confirmed by direct read, not just
     stale. Both real `mealType[0]` sites — `nutrition_read_service.dart:70-72` and
     `nutrition_screen.dart:1258-1260` — are null/empty-guarded.
  3. `workout_receipt_card.dart:450` null-deref — guarded by `if (val is Map && ...)` at the
     real location, `:454-455`. No crash reachable.
  The 2 SILENT-WRONG findings are real but narrower than described: `:387` (was `:380`) — the
  `sets`/`sets_detail` fallback only produces an empty *per-set breakdown*, not "zero reps
  rendered" (aggregate reps/set-count are read from separate top-level fields); `:939`
  (was `:938`) — confirmed as described, no crash, silent `?? 0` fallback.
  **"23 risky accesses across 6 files" does not hold up.** Confirmed real: 2. A broad sweep of
  every `.first`/`.last`/bracket-index pattern in `lib/` found no further live crash-shaped
  risk. This OI (filed 2026-05-17) very likely predates or was never reconciled against
  PR-FIX-2 (2026-04-24, `lib/CLAUDE.md` common-pitfalls table), which already swept 6 instances
  of exactly this `.first`-on-empty-list bug class 3 weeks earlier.
  **`profile_provider.dart` is NOT a canonical-pattern example** — the `is List &&
  isNotEmpty`/`for (s) if (s is Map)` idiom does not appear anywhere in that file (it only
  reads scalar profile fields). The sole verified canonical example is
  `workout_read_service.dart` (`bestPerSetReps:64-83`, `bestPerSetDuration:91-112`,
  `bestPerSetWeight:118-131`, all three using the idiom).

  **CLOSED 2026-08-02 — Unit 7, diagnose `d4e7c2`.** Both remaining silent-wrong sites are
  fixed, and the fix is structural rather than two local null-guards, because the 2026-07-29
  correction — accurate on the count — still described them as independent. They are **one**
  bug: the cloud-restore writer (`sync/sync_workout.dart:733-767`) emits a different subset of
  the exlog aggregate fields than the client-side writer, and each reader hand-rolled its own
  reconciliation.

  What was actually wrong, beyond the board text:
  - `workout_receipt_card.dart` did not merely render an empty per-set breakdown. It rendered
    **0 duration** for a restored timed/cardio exercise, because a 2026-05-24 drift-fix had
    hardcoded `const int duration = 0` on the reasoning that the modern writer never emits a
    top-level `duration_seconds` — true of that writer, false of the restore writer (`:766`),
    which is the only one that produces the affected rows.
  - `edit_workout_log_sheet.dart` read only the legacy `sets_completed`, so the SETS box was
    **blank on every cloud-restored row** (restore stamps `set_number`), and its duration box
    used a per-set MAX for a value `save` writes back as a SUM — so saving a restored multi-set
    timed row **wiped the real total to 0**. That is local data loss, not just display drift.

  Fix: one shared reader — `WorkoutReadService.aggregateSetCount` /
  `hasAggregateSetCount` / `aggregateDurationSeconds` — with both surfaces delegating, a
  `hasAggregateData` flag so an absent count is distinguishable from a logged zero, and
  `exlog_no_aggregate_signal` telemetry. Behavioral coverage:
  `test/contracts/exlog_aggregate_read_behavioral_test.dart` (23 tests; 5 verified to fail
  against the pre-fix readers; 63 green across the 10 affected contract files).

  **Three review rounds corrected the scope, in the board's favour.** There were not 2
  hand-rolled aggregate readers but **7**. Round 1 found `week_selector.dart`,
  `exercise_preview_sheet.dart` and `expanded_exercises.dart`; round 2 found
  `workout_repository.dart:941` (`getExercisePRHistory` — it feeds the AI coach via
  `ai_snapshot_builder` and `pattern_detector`, so a restored user's coach reasoned over zeroed
  set history); the B-pass found `train_provider.dart:1556` (the workout-finish PR banner, whose
  hand-rolled divisor collapses to 0 on the APK Test #12.1 shape and silently suppresses a
  genuine PR). All seven now delegate. The gate that should have caught the class,
  `no_top_level_duration_seconds_reads_test.dart`, scanned only `lib/features/train/` and its
  failure message recommended the exact call that causes the bug; it was rewritten to scan
  `lib/core/services/` as well and to pick by semantic.

  The refuted count ("23 risky accesses across 6 files") is left in the heading deliberately —
  the body already corrects it, the wrong claim is useful history, and a CLOSED issue no longer
  appears in `OPEN_INDEX.md`, so nothing surfaces the stale number any more.

## OI-67 — `MEMORY.md` over its soft cap

- **Status**: CLOSED · 2026-07-29 · commit `<pending>`
- **Identified**: 2026-07-26 · consolidation pass
- **What's missing**: 20,316 bytes vs the 17,510 soft target (hard read cap 24,400). Genuinely gated
  on closing items above rather than on more compression — every surviving In-flight entry carries a
  live obligation. Closing OI-52…OI-56 removes most of it.
- **How closed**: NOT via closing OI-52…OI-56 as anticipated above — those remain OPEN (verified).
  A `/consolidate-memory` pass ran in a separate session (2026-07-29), trimming dual-tracked
  In-flight lines that already had their own OI number. Measured directly (`wc -c`), not taken from
  MEMORY.md's own retrospective entry (which claims 16,866 bytes): actual current size is
  **17,227 bytes**, under the 17,510-byte soft target by a 283-byte margin — real, but thin.

## OI-68 — Build the backlog MECHANISM (attempted 2026-07-26, withdrawn after 2 review rounds)

- **Status**: CLOSED · 2026-07-29 · diagnose `a9f2c6` · commit `<pending>`
- **Identified**: 2026-07-26
- **Risk class**: the backlog stays passive — visible only to whoever opens the file
- **What's missing**: a SessionStart digest surfacing OPEN items, a merge-to-main gate forcing an
  `open_issues:` declaration, and a format gate. All three were **built and then withdrawn** — two
  independent review rounds found 5 P1s and the unit was split per §4.12.1, shipping only the data
  half (this file + the `memory/MEMORY.md` stub), which carries no code risk.
- **How closed**: NOT the withdrawn design above (SessionStart digest + blanket merge-gate
  `open_issues:` declaration + format gate) — a narrower, different mechanism shipped instead:
  `e4bc9040` built `docs/audit/OPEN_INDEX.md` (generated, one line per open issue, fails closed on
  a missing field or an empty index) and `scripts/check_closes_oi_cited.dart` (citation required
  only on an actual OPEN→CLOSED transition, not on every merge — strictly narrower than the
  original blanket-declaration idea). Scar #3 below — "the format gate validated shape but not
  vocabulary" — reproduced live a 4th time during `build_oi_index.dart`'s own build (a
  `startsWith('OPEN')` skip silently dropped a `BLOCKED` entry); caught by the B-pass and fixed in
  `f78d721c` (diagnose `a9f2c6`) with explicit negative controls for all four words this entry
  names (PENDING, BLOCKED, REOPENED, the IN-PROGRESS typo) — `unrecognisedStatuses()` /
  `unreadableStatuses()` now classify every status line and exit 1 naming the offending entry
  rather than silently dropping it.
  **Residual, not silently dropped:** no SessionStart digest exists. Both prior attempts were
  withdrawn as buggy (2026-07-26); not re-attempted here. Distinct from OI-69 (staleness
  *detection*) — this is per-session proactive surfacing, and stays unbuilt.
- **Closes**: diagnose-doc
  `docs/diagnoses/2026-07-29-gates-silently-skip-what-they-cannot-parse-a9f2c6.md`.

- **SCARS — read before re-attempting. Three generations of the SAME bug in one component:**
  1. **v1 parser** used an exact-string match `line.trim() == '- **Status**: OPEN'`. It missed 7
     realistic shapes — worst of all this file's OWN house style, since every CLOSED entry here is
     written `- **Status**: CLOSED · <date> · <diagnose>` with a trailing qualifier
     (`grep -cE '^- \*\*Status\*\*: CLOSED ·'` → 39; one reviewer counted 40, the discrepancy was
     never settled and does not change the point). An author following the established convention
     would have been silently dropped from the digest.
  2. **v2 parser** loosened the regex to fix that — and made the colon optional and `*` a valid
     bullet, so a prose line like `- Status quo is unchanged since May` **captures "quo", locks the
     entry, and silently drops it**. Verified: 3 new drop modes, all invisible to the format gate
     shipped alongside. Requiring the colon kills two of them.
  3. **The format gate validated shape but not vocabulary**, though its own error message claimed
     otherwise — `PENDING`, `BLOCKED`, `REOPENED` and a one-character `IN-PROGRESS` typo all passed
     the gate and vanished from the digest.
- **Other findings to carry forward:**
  - The digest's cap (18) hid this very OI. Any accountability item filed against the mechanism must
    be reachable *by* the mechanism, or the tracking is theatre.
  - `open_issues:` was matched against the whole record, accepting a hit in prose or a fenced code
    block — the class `recordBranchFieldMatches` was hardened against a week earlier, reintroduced.
  - The gate reached its checks without computing blast-radius, so it could fail where the keystone
    gate passes. **0 of 70 existing records carry `open_issues:`**, so switching it to hard-fail
    without a migration would redden main immediately.
  - Promoting **this data file** to `platform` tier was self-defeating (ticking one OI to CLOSED
    would then demand a ×2 review + B-pass) and was reverted. Promoting the *enforcement scripts* is
    still right.
  - A brand-new gate on the merge path must ship `--warn-only` per §4.11 — and something must flip
    it. Live precedent for the decay: `check_skipped_discipline_budget.dart` has been `--warn-only`
    since `ae6146eb` (2026-06-18) against a documented *"24h smoke window"* — 38 days.

## OI-75 — notification_preferences has no SoT registry entry

- **Status**: CLOSED · 2026-08-07 · branch `claude/work-session-3rqcp5` (Unit 1).
  Entry appended to `docs/sot_registry.yaml` (concept `notification_preferences`, domain `profile`),
  `behavioral_test_path: test/contracts/notification_prefs_rescope_behavioral_test.dart`.
- **Blocked on**: nothing — closed.
- **Verified**: 2026-08-07 — Gate 42 (`check_sot_behavioral_test_paths.dart`) PASS at 107 concepts;
  `check_reader_manifest_complete.dart` and `check_snapshot_contract.dart` both PASS;
  `sot_registry_completeness_test.dart` ([Gate 7 mirror]) PASS. That last one earned its keep: the
  first draft of this entry cited `line_range: 205-240` for `write` in a 232-line file, and a
  `read` range of 120-145 when `read()` is at :155. Both were caught by the gate, not by review —
  worth recording because this entry's whole point is that its citations be trustworthy.
- **Identified**: 2026-07-27 · B-pass
- **What was missing**: §4.5 requires a `docs/sot_registry.yaml` entry for a new writer/reader
  contract. The arc created one (repository → compileDailySnapshot → Edge Function readers) and
  did not register it. `docs/snapshot_contract.yaml` WAS updated, so the drift gate covers the
  snapshot seam; the SoT registry entry was the missing half.
- **⚠ THIS ENTRY'S READER COUNT WAS WRONG — it said 6, the real number is 10.** Re-derived by grep
  at close time rather than copied (this entry's own citations, and `snapshot_contract.yaml`'s
  `notification_preferences` readers block, are recorded as unvalidated by OI-80). The server
  readers are **not uniform**: SIX consume `_shared/notification_prefs.ts`
  (`morning-alert:56`, `plateau-alert:44`, `pr-detection:24`, `proactive-coach-promotion:27`,
  `protein-gap-alert:46`, `re-engagement:55` — import sites), and **FOUR read
  `snapshot_json.notification_preferences` INLINE and never import the helper**
  (`weekly-recap-ready:54`, `streak-guardian:177`, `workout-window-closing:233`,
  `expiry-reminder:118`). "6" was the helper group only. Recorded because it is a live maintenance
  hazard, not a bookkeeping nit: **a change to the helper's semantics reaches only 6 of 10
  consumers**, and the ABSENT ⇒ SEND default means a divergence fails toward sending notifications
  rather than withholding them.
- **Note on §4.4 r21**: this closure also corrected root `CLAUDE.md` §4.4 r21, which still described
  Gate 42 as emitting a WARN with a `behavioral_test_required: true` backlog. The gate has been
  STRICT by default for some time and that marker is now itself a hard blocker — the stale wording
  is what led this OI's own plan to propose a bare registry entry that would have failed pre-commit.

## OI-76 — Notification count includes PRO-locked rows a free user cannot disable

- **Status**: CLOSED · 2026-08-07 · branch `claude/work-session-3rqcp5` (Unit 1).
  Diagnose `a7e3d1`; tests `test/contracts/notification_pro_key_scoping_test.dart` +
  `test/contracts/paywall_feature_label_test.dart`, both negative-controlled by execution.
- **Blocked on**: nothing — closed.
- **Verified**: 2026-08-07 — fixed and pinned. `flutter test test/contracts/ test/router/` → 2832 pass
  on Flutter 3.41.4 (the CI-pinned version) with `TZ=Asia/Kolkata`.
- **Identified**: 2026-07-27 · B-pass
- **What was wrong**: `profile_content.dart` counted all 10 registry keys, including Protein Alerts
  and Plateau Check. A free user cannot turn those off, and their server functions PRO-gate anyway,
  so the subtitle permanently read at least 2/10 "enabled" for notifications that would never fire.
- **⚠ THE "Related" LINE BELOW WAS WRONG ON ITS SECOND CLAIM — kept verbatim, corrected here.**
  It read: *"the paywall callback passes `AppConstants.featureProgressPhotos` for notification
  rows — wrong copy, and §4.4 r19 keys server-side verification off that id."*
  1. **The first half understated it.** `PaywallSheet` renders `feature` VERBATIM into its
     letterhead (`paywall_sheet.dart:367`, `'${widget.feature} is a PRO feature'`), so a free user
     tapping a locked notification row was shown the literal string
     **"progress_photos is a PRO feature"** — not merely the wrong copy, the raw identifier. It was
     the only one of ~25 `showPaywallSheet` call sites passing a snake_case constant; every other
     passes a display string.
  2. **The second half is FALSE.** §4.4 r19 does NOT key off this id. `showPaywallSheet`
     (`paywall_sheet.dart:23`) is display + telemetry only and never reaches `gate()` or
     `verifyFromServer()`; r19 keys off `gateAndVerify`'s positional first argument, a different
     call. Both appear together at `profile_content.dart:345-349`, which is the convention this fix
     restores: **id → the gate, display string → the paywall.** Acting on the claim as written
     would have produced a fix aimed at a server-side contract that does not exist — and the
     obvious "swap in a new `AppConstants.featureNotifications`" would have changed nothing, since
     `_featureSubtitle` switches on display strings and any constant still falls to the default arm.
- **Also fixed, found while fixing the above**: all three NOTIFICATIONS rows in `settings_screen.dart`
  pushed `/profile/notification-settings` with no `extra`, so the route's `?? false` default showed a
  **paying PRO user a lock** on the two PRO rows. The screen's own `initState` comment names that
  exact harm as one it fixed, but only the prefs half was ever fixed. `isPro` was already in scope at
  `settings_screen.dart:40`.
- **Load-bearing constraint the fix had to respect**: `allKeys` and `emissionMap()` are NOT narrowed.
  The server's rule is ABSENT ⇒ SEND, so scoping the emitted snapshot by tier — the intuitive
  implementation — would turn the two PRO notifications **ON** for free users. Pinned by a
  negative-controlled test rather than a comment.

## OI-83 — cloud→Hive `progress` restore merges bypass every monotonic guard, and can demote `current_phase` (P2)

- **Status**: CLOSED
- **Blocked on**: none — the scoping decision was made by the founder 2026-08-03
  (**local-max-wins**, with telemetry) and Unit A shipped both halves. Closure block at the
  end of this entry.
- **Verified**: 2026-08-03 (Unit A, diagnose `d1f6b3` — all 7 writers re-read directly)
- **Identified**: 2026-08-01 · round-1 context-blind review of the oi45-phase-advance-monotonic
  batch, while checking whether that batch's claim "`current_phase` is now monotonic" holds
  end-to-end. It does not — it holds for the ADVANCE operation only.
- **Risk class**: monotonic-field demotion via a cloud-wins restore
  (`feedback_monotonic_field_recompute_demotion.md`; siblings 3a7b9f, c8f3d1)
- **What's wrong**: `grep -rn "put('progress'" lib/` returns **7** direct writers of the whole
  `progress` map. Exactly one is `UserRepository.saveProgress`. Two of the others are cloud→Hive
  merges that copy the PostgREST row's values verbatim, cloud-wins, straight into `userBox`:
  `sync/sync_profile.dart:612-622` (`_restoreUserProgress`) and
  `auth_session_bootstrapper.dart:322-328`, both shaped
  `{...existingMap, for (final e in cloud.entries) if (e.value != null) e.key: e.value}`.
  A stale cloud row restored over a locally-advanced Hive value therefore demotes `current_phase`
  (and any other monotonic field in that map) with no guard, no telemetry, and no trace — the
  advance-side guard `c8f3d1` added sits on `commitPhaseAdvance`, which these do not go through.
  Two more (`sync_restore_completeness.dart:242,411`) write the map directly as well and want the
  same audit.
- **Why it is NOT folded into c8f3d1**: that batch's scope is the advance operation, and its own
  `restore_methods: not_applicable` is scoped-correct. This is a different operation with a
  different correct answer, and choosing it is a product/architecture call, not a mechanical fix:
  a restore that refuses to lower `current_phase` is right for a second device that is behind, and
  WRONG for a genuine account restore where the cloud row is the only truth left. Guessing between
  those would be exactly the kind of unverified premise this board exists to catch.
- **Fix shape (needs the scoping pass first)**: decide per-field whether the progress map's
  monotonic fields (`current_phase`, `deployments_complete`, `total_workouts_done`,
  `longest_gap_days`) are local-max-wins or cloud-authoritative on restore; then either route all
  4 map writers through one merge helper that applies that rule, or document why verbatim
  cloud-wins is correct and add telemetry when a restore lowers one.
- **Second-order effect, named so it is not rediscovered as a fresh incident** (B-pass F1 of the
  same batch): because these writers bypass `withPhaseAdvanceLock` entirely, one of them can bump
  `current_phase` *while* `graduation_screen._onPro` is inside the lock running
  `generateAndSchedule`. The counter then behaves correctly — `commitPhaseAdvance` declines the
  stale write — but the `schedule_*` rows and `plan_start` already written for that phase are NOT
  rolled back or reconciled against whatever the restore delivered. c8f3d1 narrowed this by
  re-checking the live phase inside the lock immediately before generating (so a bump that lands
  *before* generation no longer causes a wasted generate); the window that remains is a bump
  landing *during* generation, which is this OI's to close.
- **Blast radius estimate**: `account` (touches `lib/core/services/sync/**` +
  `auth_session_bootstrapper.dart`; no migration).

### CLOSURE — Unit A, 2026-08-03, diagnose `d1f6b3`

**Founder decision (the scoping call this entry was waiting on):** the monotonic progress fields
are **local-max-wins on restore**, with telemetry when one is refused. The alternative —
arbitrating on `updated_at` / `streak_progress_version` — is only needed if a *deliberate*
backward move must propagate across devices, and today none does: the only two writes that lower
the phase are onboarding's first write on a fresh account (nothing to demote) and the dev-panel
`resetJourney` (`simulation_service.dart:108`, debug-only). Revisit if a user-facing "restart my
journey" ever ships.

**This entry's "two more want the same audit" — audited, and they are NOT vectors.**
`sync_restore_completeness.dart:242,411`, `sync_service.dart` `_stampProgressVersion` and
`streak_freeze_clamp_migrator.dart` all read-modify-write a freshly-read map and mutate only
freeze keys / `streak_progress_version`, so they preserve whatever `current_phase` is present.
**Exactly 2 of the 7 writers were demotion vectors**, both now routed through the shared
`UserRepository.mergeCloudProgress`. Result recorded in `docs/sot_registry.yaml` so the next pass
does not re-derive it.

**The second-order half is NOT closed — it is REPORTED, and its repair is OI-85.** This closure
originally claimed it was fixed by forcing `PlanIntegrityReconciler` past its `needsHeal` gate.
Review refuted that (inert — `mergeScheduleEntry` re-applies the same predicate per row), then
refuted the follow-up (`preferSnapshot` + orphan sweep — data loss, because cloud `plan_json` is
only daily-fresh and spans every `schedule_*` key). Per §4.12.1 the smallest converged piece
ships: a `phase_advance_declined_rows_stale` event, HIGH-priority in both twin lists so the
frequency can actually be measured, and the repair filed with all three refutations.

**Also corrected:** `sync_profile.dart:592-609` justified the wholesale merge with "a fresh
restore read is always at least as new as whatever's local" — true of the server-owned
`streak_progress_version` it was written about, false of a client-advanced field. Left in place it
would have re-justified the bug for the next reader.

**Round-1 review changed three things in this closure, and each is worth carrying:**
- **`longest_gap_days` is NOT guarded**, though this entry's own fix-shape listed it. It is
  INVERTED — higher is worse, it gates a rank (`rank_service.dart:506`), it has no client writer,
  and migration 115 already GREATESTs it server-side — so local-max-wins could only ever refuse a
  server correction and pin the rank ladder shut. The guarded set is **3**, not 4.
- **A §4.6 kill-switch ships** (`disable_progress_restore_monotonic_merge`). The measured tier is
  `platform`, where `docs/blast_radius.yaml:25` makes `feature_flag` a requirement — and the
  `longest_gap_days` catch is itself the argument: a per-field judgement list can be wrong in a
  way a proven total order cannot.
- **The second-order half is REPORTED, not repaired — and its repair is now OI-85.** Three
  mechanisms were designed and each refuted, the last two by context-blind review: (1) restore
  takes `withPhaseAdvanceLock` → it is a TRY-lock, so the restore would be dropped entirely;
  (2) force past `needsHeal` → INERT, because `mergeScheduleEntry` re-applies the same
  local-has-exercises predicate per row; (3) `preferSnapshot` + deleting rows past the
  re-anchored `plan_end` → DATA LOSS, because cloud `plan_json` is pushed only by the DAILY full
  sync and can be 24h stale (the sweep would delete the WINNER's fresh rows), and the snapshot
  spans every `schedule_*` key box-wide (so it would revert an un-synced local swap). Per
  §4.12.1 the smallest converged piece ships: the demotion fix, plus a
  `phase_advance_declined_rows_stale` event that makes the condition visible for the first time.

**Not deployed, and it needs its own go:** `supabase/functions/log-client-error/index.ts` gains the
two new events in its `HIGH_PRIORITY_OP_TYPES` twin list. The code is committed and the client half
is live; until that function is deployed the server still classifies those events as LOW priority.

Tests: `test/contracts/progress_restore_monotonic_behavioral_test.dart` (23, with the pre-fix
merge inline as the negative control and the default `mergeScheduleEntry` mode as a second one) +
`test/contracts/restore_progress_uses_shared_merge_test.dart` (8 executed, routing pin,
presence-only by construction). 31 total, all green; 87 across the 7 affected suites.

## OI-84 — `graduation_screen.dart` added to the Gate 43 allow-list; split owed (P3)

- **Status**: CLOSED
- **Blocked on**: none — it was scheduled work and Unit B did it. Closure block at the end of
  this entry.
- **Verified**: 2026-08-03 (Unit B, diagnose `b4e9c7` — Gate 43 run with the allow-list entry
  DELETED: `OK — no screen exceeds 800 lines`, and `graduation_screen.dart` no longer appears
  in the `ALLOW` output at all)
- **Identified**: 2026-08-01 · Gate 43 blocked the `oi45-phase-advance-monotonic` commit
  (`c8f3d1`, Unit 3c).
- **Risk class**: god-screen / tech-debt ladder regression
- **What happened**: `lib/features/train/screens/graduation_screen.dart` was **794 lines — six
  under Gate 43's 800 ceiling** — so Unit 3c's phase-advance monotonic fix could not touch that
  file at all without tripping the gate. It is now 892 (of the +98, 77 are comment lines added at
  the direct request of the three review rounds). The file was added to the gate's transitional
  allow-list (`scripts/check_god_screen_max_lines.dart`) **on explicit founder authorization**,
  after being shown that (a) the gate has no per-run exception — no env var, no `--warn-only`, it
  exits 1 unconditionally — and (b) the allow-list is a one-way ratchet whose every prior movement
  was a *removal*. This is the first entry ever added to it.
- **Why this is tracked rather than closed**: the allow-list's own header says it "MUST shrink to
  empty when the audit ladder closes". A seventh entry with no owed-work record would quietly
  reverse that direction. This OI is that record.
- **Not a C3/C4 reopening**: `graduation_screen.dart` was never a C3 or C4 target (those were
  `active_workout`, `train`, `profile`, `ai_coach`, all closed by splitting). It was simply under
  the ceiling until this batch.
- **Fix shape (recommended, from the c8f3d1 review)**: rather than a pure part-file split, hoist
  the locked generate + `commitPhaseAdvance` + repeat-nudge block (~120 lines) out of `_onPro` and
  into the shared advance service next to `commitPhaseAdvance`, where the other three advance
  paths already live. That lands the screen at ~770 (under the ceiling honestly, not by
  exemption), leaves the screen doing UI only — choice sheet, snackbars, navigation, provider
  invalidation — and completes the "one place owns the phase advance" thesis c8f3d1 started.
  Reference layout for the alternative pure split: `lib/features/train/screens/active_workout/`.
  **Remove the allow-list entry in the same commit.**
- **Blast radius estimate**: `account` (`graduation_screen.dart` has its own file-scoped account
  rule in `docs/blast_radius.yaml`); no migration, no schema.
  MEASURED at ship time: **`platform`** — but only because the B-pass fix edited
  `docs/blast_radius.yaml` itself (`:171`, a platform-tier path). Per-file, the
  runtime code is `account` (`graduation_screen.dart`, `pro_phase_advance.dart`)
  and everything else is `feature`. The estimate was right about the CODE.

### CLOSURE — Unit B, 2026-08-03, diagnose `b4e9c7`

**909 → 552 lines. The allow-list entry is deleted and the ratchet is shrinking again** (six
entries, all original C4 targets).

Two moves, one deletion, one commit:

1. The ~120-line locked generate + `commitPhaseAdvance` block → `runGraduationPhaseAdvance` in
   `lib/shared/services/pro_phase_advance.dart`, beside the other three advance paths. Its
   `bool?` return became `GraduationAdvanceResult` — a four-case outcome enum plus
   `repeatNudgeFlagged`. The old `false` had covered TWO outcomes that already emitted
   *different* telemetry, so the type was lossier than the instrumentation next to it.
2. The ~250-line phase-2 preview UI → `lib/features/train/widgets/phase2_preview_card.dart`
   (`Phase2PreviewCard` / `Phase2BenefitsCard`). Both builders already took no `ref` and no
   `BuildContext`, so this was a move, not a refactor.
3. The `_allowList` entry deleted from `scripts/check_god_screen_max_lines.dart` in the same
   commit.

**Step 2 was NOT this item's recommended shape, and the reason is worth keeping.** The hoist
alone landed the file at ~791 — **nine lines of margin**. That is the identical condition that
*created* OI-84: the file sat six under the ceiling, so Unit 3c could not touch it at all. This
item's own "~770" estimate had gone stale, because Unit A grew the file from 892 to 909 after
the estimate was written. Founder chose the fuller split once shown the arithmetic. **A board
item's numbers age; re-measure before planning against them.**

Two second-order findings, both fixed in the same commit:

- `docs/blast_radius.yaml:207-216` justified this file's `account` rule with "contains a
  confirmed direct write to the progress map (`_onPro()`)" — **false after the hoist**. The tier
  is unchanged and still correct (the screen is the UI entry point for the PRO advance and gates
  `phases_2_to_12`), but the justification was restated. Same class as the
  `check_writer_reader_drift.dart` citation corrected in `lib/CLAUDE.md` on 2026-08-02: a rule
  whose stated reason is false reads as coverage it does not have.
- The hoist could have relocated the progress write into a path classified BELOW `account`,
  silently weakening the review gate while every other test stayed green. It did not —
  `docs/blast_radius.yaml:226` gives `pro_phase_advance.dart` its own `account` rule — but that
  is now **asserted in a test** rather than assumed, so the next move cannot regress it.

**Verification.** Six pre-existing test files source-grep `graduation_screen.dart` by path;
moving code out of it turns such assertions vacuously true, which is worse than deleting them
(`feedback_source_grep_false_confidence.md`). All six were re-pointed, and ten assertions were
then individually PROVEN to discriminate by perturbing the source and watching each fail —
files restored from copies afterwards and verified byte-identical by md5, never `git checkout`
(the Unit 7 incident). `pro_phase_advance_behavioral_test.dart` gains group D2: four behavioral
tests, one per outcome arm, against real Hive and real plan generation — coverage that could not
previously exist, because the code was a closure inside a widget callback that nothing could
call.

## OI-89 — the equipment tier is a SOFT preference: a "bodyweight" user is served gym lifts (P2)

- **Status**: CLOSED (2026-08-28, branch `oi89-bodyweight-floor`) — see "How it was closed" below.
- **Blocked on**: nothing. The product question was answered by founder 2026-08-28: the bodyweight
  tier is a HARD floor, and "no equipment needed" means nothing you have to buy.
- **Verified**: 2026-08-28 (measured across all 606 scorecard personas: equipment-violating plans
  201 → 0, violations 528 → 0, missing 0, unsafe 0). Earlier entry: 2026-08-04 (root cause re-read directly in `exercise_selector.dart` +
  `plan_engine/CLAUDE.md`; the flag default re-read in `plan_engine_flags.dart` — the source
  commentary's claim about it did NOT match the code, see below)
- **Identified**: 2026-07-19 · the workout-generator persona sweep (`PlanGenerator.generateV4`,
  18 personas × phases 1-3 = 54 plans, exported by
  `test/plan_generator/persona_matrix_export.dart` in the `persona-sweep-e2e` worktree). The
  sweep's `.xlsx` + commentary were test artifacts and have been deleted as regenerable; this
  entry is the durable record of the one finding inside them that was never filed.
- **Risk class**: plan-engine correctness / user-facing safety-of-expectation
- **What's wrong**: the **bodyweight** persona's generated plan contained **5 picks out of 28 that
  require gym equipment** — Close-Grip Bench Press (barbell + bench), Barbell Curl (×2 slots),
  Standing Calf Raise (barbell), Chin Up (pull-up bar). A genuine no-equipment user opens the app
  and is prescribed exercises they physically cannot perform.
- **Root cause (verified in code, not taken from the sweep's prose)**: `queryV4`'s cascade DROPS
  the `equipment_tier` constraint at **attempt 4** when a muscle slot's on-tier pool is too
  shallow. `lib/shared/repositories/plan_engine/CLAUDE.md:274` lists it plainly —
  `4. attempt4DropEquipment — drop equipment_tier` — and
  `lib/shared/repositories/plan_engine/exercise_selector.dart:660` calls it "the soft tier
  heuristic the cascade itself RELAXES at attempt-4". So the tier is a preference, not a floor,
  BY DESIGN. Contrast the equipment **exclusions** filter, which the same cascade deliberately
  KEEPS at attempt-4 because "an excluded item is a HARD constraint, unlike the soft tier
  heuristic att4 relaxes" (`CLAUDE.md:279`).
- **The mitigation is weaker than the sweep commentary claimed** — worth stating because it
  changes the severity. The commentary described the ⑥ equipment-exclusions feature as
  "(now flag-on)". The code says otherwise: `PlanEngineFlags.equipmentExclusionsEnabled`
  (`lib/shared/repositories/plan_engine/plan_engine_flags.dart:145-153`) reads
  `configBox['enable_equipment_exclusions']` and returns **false** when absent — ship-dark,
  DEFAULT OFF. ~~So protection today requires BOTH (a) that flag switched on AND (b) the user
  actively subtracting "barbell"/"bench"/etc. in the Customize screen.~~ **[(a) NO LONGER
  APPLIES — see the 2026-08-05 update below; and the `:145-153` line range above is stale, the
  getter is now at `plan_engine_flags.dart:169`.]** A bodyweight user who
  never opens Customize gets no protection at all. I could not observe production config from
  the repo, so the discrepancy is recorded rather than resolved — resolve it before sizing the

  > ⚠ **UPDATED 2026-08-05 — condition (a) is now SATISFIED (diagnose `e2d6b8`).** The flag was
  > flipped ON in the `deps-board-equipment` batch; the gate is now the
  > `disable_equipment_exclusions` kill-switch, default ON, so the paragraph above is accurate
  > only as a description of the world before that flip. **Condition (b) still holds and is now
  > the whole of OI-89**: a user who never opens the Customize screen sets no exclusions, so a
  > "bodyweight" user can still be served gym exercises via the SOFT equipment-TIER heuristic.
  > The flip made the item-level EXCLUSION a hard constraint; it did NOT make the tier a hard
  > constraint, and that distinction is precisely what this issue is about. Severity is unchanged
  > for the never-opened-Customize user; it drops to zero for anyone who does set exclusions.
  fix.
- **Product question (this is the real blocker)**: should each equipment tier enforce a **hard
  floor** — never surface a pick whose required equipment the tier cannot provide, falling back
  to a bodyweight substitute or a safe omission — rather than leaking a barbell lift? Today the
  answer is "only if the user manually excludes it, and only if the flag is on."
- **Fix shape (not yet attempted, and NOT to be started before the product call)**: make the
  tier a hard constraint at attempt-4 for the bodyweight tier specifically (the narrowest
  version), with the per-pattern bodyweight floor already used by attempt-5's universal pool
  providing the substitute so a slot is never empty. Needs a behavioral test asserting a
  bodyweight persona's full plan contains zero picks whose `equipment_needed` falls outside the
  tier.
- **Blast radius estimate**: ⚠ **WRONG, and corrected here rather than deleted so the estimate's
  failure mode stays visible.** This read `account` … `no migration, no schema`. The actual batch
  was **platform** and applied **three** migrations (124 `user_profile.equipment_owned`, 125 the
  cloud `exercise_library` re-seed 259 → 292 rows, 126 a single-row correction) plus changes to
  root `CLAUDE.md`, which is path-pinned platform in `docs/blast_radius.yaml`. The estimate was
  made from the SYMPTOM (a few wrong picks in one persona's plan) rather than from the fix, and the
  fix needed a vocabulary, a data restore and a schema column. Rule 14 did apply and founder gave
  explicit authorization for the three `plan_generator.dart` edits.

### How it was closed (2026-08-28)

The tier could never be the safety check: `equipment_tier` is a CURATION hint that
`docs/sot_registry.yaml` itself documented as *"over-tags tolerated"*. The fix keys on
`equipment_needed` instead, via
`effective = tierItems[tier] ∪ equipment_owned − equipment_exclusions` and
`EquipmentCapability.canPerform`.

Three of the five exercises this entry names above were NOT reachable by a tier floor at all —
Standing Calf Raise and Chin Up were tagged `bodyweight` **in the data**, so no tier-level fix
could have seen them. That is why the batch is a data restore as much as a code change: a
normalizer (`632a10b8`) had collapsed 87 authored equipment tokens into 11, and
`equipment_tier` was then derived from the collapsed values.

- Vocabulary 12 → 24 canonical tokens; `equipment_tier` re-derived for all 292 rows and its
  invariant flipped SUBSET → **EQUALITY** (the tolerated over-tag side is exactly what shipped
  Chin Up to bodyweight users); 16 rows left the bodyweight tier.
- 33 new exercises, because the corrections empty pools: `vertical_pull` reached **zero** baseline
  rows, and a first wave that took six patterns to exactly 3 rows still left **331 empty slots**
  under the live floor.
- Records: diagnose `f7b2c4` (+ `c9a7e2`, `b6f4d1`, `d3a8f5`), plan-review record
  `docs/plan-reviews/oi89-bodyweight-floor.md`, closure ledger
  `docs/audit/oi89-bodyweight-floor.closure.yaml`, B-pass
  `docs/reviews/oi89-bodyweight-floor-bpass.md`.
- ⚠ **Residual, NOT a defect and not tracked as one:** the re-derive also removed 38 rows from
  `home_dumbbells` and 16 from `basic_gym` — those tiers were propped up by the same over-tags.
  Every removal was verified correct, but their plans become more generic, and total fallback
  picks rose 1184 → 2719 as the honest price of refusing exercises users cannot do. Surfaced to
  founder; a content investment in more `home_dumbbells`-performable rows would reverse it.

## OI-91 — 138 dead `CLAUDE.md §N` citations remain in live code/test/script comments (P3)

- **Status**: CLOSED · 2026-08-07 · branch `oi91-claude-md-citations`, diagnose `b2f7a4`,
  ledger `docs/audit/oi91_claude_md_citations.closure.yaml` (5/5 terminal). All 138 swept
  (survey command now returns 0), **plus 11 wrong-but-live** that this entry recorded as
  unmeasured. Gate 26 extended to a code zone over `.dart`/`.ts`/`.js`/`.sql`/`.sh` and flipped
  to hard-fail, so the class cannot regrow.
  **Three corrections to what this entry said**, recorded rather than quietly fixed:
  1. **The mapping did not need building.** `docs/superpowers/plans/2026-05-18-claude-md-declutter-plan.md`
     Tasks 2.5–2.13 already record the destination for **all 10** dead section numbers; the
     "fix shape" below proposed reconstructing it and covered 4.
  2. **The §19 destination was wrong.** Pointing §19 at `docs/playbook/common-pitfalls.md` would
     have minted 10 fresh broken pointers — only 1 of the 5 quoted entry titles is in that file.
     `2026-05-18-claude-md-declutter-audit.md` shows the Class A/B entries were *deleted because a
     test became their record*, and in 5 cases that test is the very file carrying the citation.
  3. **Blast radius measured `catastrophic`, not `feature`.** Not the migrations — two comment
     lines in `supabase/functions/razorpay-webhook/index.ts`, which `docs/blast_radius.yaml:41`
     maps to catastrophic, and `blast_radius_from_diff.dart` has no comment-only carve-out. The
     three edited migration files carry no `security definer` text so they stay `platform`.
- **Blocked on**: nothing — closed.
- **Verified**: 2026-08-07 (count re-derived by the entry's own command → 0; gate
  negative-controlled by execution in both directions). Originally 2026-08-05 at filing time.
- **Identified**: 2026-08-05 · the B-pass on `repo-gate-pattern-sweep` (diagnose e7c3b9), which
  caught that that batch's own completeness grep had an input set of 3 directories while its
  artifacts stated the conclusion unscoped.
- **Risk class**: documentation rot / broken agent navigation
- **What's wrong**: root `CLAUDE.md`'s real `##` headings are exactly `0,1,2,2a,3,4,5,6,7`. Every
  citation of any other section number is a dead pointer. e7c3b9 swept and fixed the
  **prescriptive doc/skill zones** (`.claude/**`, `docs/naming_conventions.md`,
  `docs/audit/AUDIT_PLAYBOOK.md` + `LENS_REGISTRY.md`, `docs/playbook/**`) — 20 sites. It did
  **not** touch in-code comments, where 138 remain:

  ```
  grep -rnoE 'CLAUDE\.md.{0,3}§[0-9]+[a-z]?(\.[0-9]+)?' lib/ test/ scripts/ supabase/ integration_test/ \
    | grep -vE '§(0|1|2|2a|3|4|5|6|7)\b' | wc -l      # -> 138
  ```

  Concentrated in `§15` (the old "Source of Truth Rules", now `docs/architecture/sync.md` +
  `docs/sot_registry.yaml`), `§14`, `§11`, `§19`. Examples:
  `lib/core/constants/app_constants.dart:68` (`§14`),
  `lib/core/services/health_write_service.dart:43` (`§15`),
  `lib/core/services/nutrition_read_service.dart:16` (`§15`).
- **Why no gate catches it**: Gate 26 (`scripts/check_claude_md_citations.dart`) walks only root
  `CLAUDE.md`, `AGENTS.md`, `lib/**/CLAUDE.md` and `supabase/**/CLAUDE.md` — i.e. markdown
  contract files, never `.dart` source comments.
- **Two sub-classes, and the second is the dangerous one:**
  1. **Dead** — the cited section does not exist. Fails loudly the moment someone looks.
  2. **Wrong-but-live** — the cited section exists but is the wrong one, so it reads as correct
     and a grep-based sweep filtered on "outside §0-§7" is structurally blind to it. e7c3b9 found
     two by reading rather than grepping (`naming_conventions.md:293` cited "§6 — Coding rules"
     when §6 is MULTI-TIER COVERAGE and the rules are §4.4; `path-mappings.md:21` pointed
     "Discipline / process" at §3 = SCREENS instead of §4). **The 138 above have NOT been checked
     for this class** — that filter cannot see it, so the real number is ≥138.
- **Fix shape (AS SHIPPED — the original proposal is kept below it for the record)**: the
  authoritative old-section → new-home mapping was **already written** in
  `docs/superpowers/plans/2026-05-18-claude-md-declutter-plan.md` (Tasks 2.5–2.13), covering all
  10 numbers. Applied it; handled §19 per the per-entry classes in the sibling
  `2026-05-18-claude-md-declutter-audit.md`; read every remaining live citation for the
  wrong-but-live class (found 11); extended Gate 26 to a code zone and flipped it to hard-fail.

  *Original proposal, which under-scoped the mapping and mis-routed §19:* "build the
  old-section → new-home mapping once (§15 → `docs/architecture/sync.md`/`docs/sot_registry.yaml`,
  §11 → `docs/architecture/ai.md`, §19 → `docs/playbook/common-pitfalls.md`, §9 →
  `lib/shared/widgets/wardroom/CLAUDE.md`, …), apply it, then read every remaining live `§N`
  citation for the wrong-but-live class rather than trusting the filter. Consider extending
  Gate 26 to scan `.dart` comments so this cannot silently regrow — that is the only version of
  this fix that stays fixed." The last sentence was right and is what shipped.
- **Blast radius estimate**: was `feature`; **measured `catastrophic`** — see the Status block.
- **Root cause worth carrying forward**: the declutter **renumbered** rather than only relocated.
  Old §4 = DATA ARCHITECTURE, §5 = DIRECTORY STRUCTURE, §6 = **the coding rules 1-23**,
  §7 = **DATABASE SCHEMA**; those four numbers now hold entirely different content. So any
  pre-2026-05-18 citation of §4–§7 is suspect on sight, and no grep filtered on "outside the live
  range" can see it. That is why sub-class 2 needed reading, not grepping.

## OI-92 — `_git_lock.sh` reclaim: a failed restore destroys the lock it stole, letting two processes hold the mutex (P1)

- **Status**: CLOSED · 2026-08-05 · the automatic reclaim was DELETED, not patched a fifth time.
  The founder ratified the recommended fix below on 2026-08-05. Shipped on branch
  `discipline-tooling-hardening`: `_RECLAIM_MIN_AGE_SECONDS`, the age gate and the
  steal-verify-restore block are gone; a dead-holder lock is REFUSED with the manual `rm -rf`
  printed. The claim path (atomic `mv -T` publish) is untouched — it was never the defective part.
  The stale-lock test was INVERTED rather than deleted and asserts
  `isNot(contains('Reclaiming stale lock'))`, so re-adding a takeover path now fails a test;
  negative-controlled by execution. Diagnose `c9f4e1` (Round-4 section);
  record `docs/plan-reviews/discipline-tooling-hardening.md`.
  **Found while fixing:** the trap handlers cleaned up but did not terminate, so a Ctrl-C released
  the lock and let the wrapper carry on WITHOUT it — pre-existing for INT/TERM, fixed here with
  its own regression test (see the B-pass doc).
- **Blocked on**: nothing — closed.
- **Verified**: 2026-08-05 (round-4 review of the unshipped `discipline-tooling-hardening` branch;
  the `mv -T` failure mode reproduced by direct execution on this exact Git-Bash/MSYS2 toolchain,
  not by reasoning)
- **Identified**: 2026-08-05 · round-4 review of Unit 3a, `scripts/_git_lock.sh` (UNSHIPPED — the
  branch is not merged, so this is not a live defect on `main`; it is the reason 3a+3c did not
  ship).
- **Risk class**: check-then-act / mutual-exclusion. **Fourth occurrence of the identical shape in
  the same file** — round 1 found it in release, round 2 in claim, round 3 in the reclaim's
  decide-then-act, and this is round 4 in the reclaim's restore-then-delete.

### What's wrong

`scripts/_git_lock.sh:288-289` (unshipped branch):

```sh
mv -T "$graveyard" "$lock_path" 2>/dev/null
rm -rf "$graveyard" 2>/dev/null
```

The `rm -rf` is unconditional, but `mv -T` **fails** when the destination exists and is non-empty
— which is precisely the semantic the *claim* side of this same file depends on. Verified by
execution: with a populated `lock_path`, `mv -T graveyard lock_path` exits 1, `graveyard` survives,
and the following `rm -rf` then deletes it.

Sequence (no injected delay needed):

1. Lock holds dead holder `D`, old enough to clear the age gate.
2. Process **A** reads it, decides stale.
3. Process **B** reads the same, reclaims, publishes its own lock. B legitimately holds it.
4. **A** steals — and the file's own comment concedes `mv -T` is "a blind move keyed on the
   DESTINATION's existence, not the SOURCE's content", so A steals **B's live lock**.
5. The path is momentarily empty; **C** publishes there.
6. A's verify correctly notices it stole the wrong thing (`stolen_pid=B` ≠ `holder_pid=D`) and
   enters the restore branch.
7. `mv -T "$graveyard" "$lock_path"` **fails** — C occupies the path.
8. `rm -rf "$graveyard"` runs anyway → **B's lock is destroyed**.
9. B still believes it holds the mutex; C believes it holds the mutex. **Both proceed** — the exact
   condition the file exists to prevent.

### Why the existing comment does not cover this

The code *does* name the window ("a THIRD process claiming the momentarily-emptied path in the
exact window between this steal and its restore") but dismisses it on the wrong grounds: it argues
that process's own `git_lock_release` "would correctly detect it no longer owns `$lock_path` and
refuse to touch it". That is true and irrelevant — nothing gets *destroyed* by C, but B and C hold
the mutex **simultaneously**, which the note never addresses.

The window is also wider than the file's own standard for "realistically reproducible". The age
gate is justified by the claim that "there is no natural multi-second gap anywhere in this file's
own logic … no subprocess-spawn-class delay". But the steal→restore window contains a `sed`
subprocess plus two `echo`s, and this file's header measures a subprocess spawn at **61–89 ms** on
this stack — the same class it says made the round-2 bug reproducible without injection.

### Recommended fix — remove the reclaim, do not add a fourth layer

`flock` is **not available** on this Git-Bash/MSYS2 stack (checked), so kernel-enforced locking is
not an option. With only `mkdir` / `mv -T` / `kill -0`, an atomic "remove the stale lock AND
install mine" does not exist: a directory target makes `mv -T` fail-if-present (right for claiming,
useless for replacing), and a file target makes it replace unconditionally (right for replacing,
useless for claiming).

So delete the automatic reclaim outright — the age gate and the steal-verify-restore block, ~50
lines — and always refuse, printing the manual `rm -rf "$lock_path"` command the file already
emits. The claim path (`mv -T` publish of a fully-populated private candidate) is sound and
independently verified under 5-way contention; it is only the *reclaim* that has now failed review
four times.

Cost: a holder killed without its EXIT trap firing (SIGKILL, power loss) leaves a lock needing one
manual `rm -rf`, with the command already on screen. That is a cheap price for removing an entire
bug family, and it matches the failure direction the file already commits to for the PID-reuse
case — "wait / manual `rm -rf`, never silently proceed concurrently".

- **Blast radius estimate**: `platform` (`scripts/_git_lock.sh` is promoted to platform by the
  unshipped branch's own `docs/blast_radius.yaml` entry, alongside `safe_commit.sh` /
  `safe_push.sh`); no migration, no schema. Not live on `main`.

## OI-98 — notification preferences are push-only: a reinstall overwrites the server's copy with all-enabled (P2)

- **Status**: CLOSED (2026-08-26, batch `oi98-notification-prefs`, diagnose `e4a1b7`)
- **How it closed**: the concept MOVED out of `snapshot_json` into its own column,
  `user_preferences.notification_preferences` (migration 122). The snapshot was a DERIVED
  document — replaced wholesale, by four different writers — and this was the last piece of
  authoritative user intent living in it. Two earlier revisions tried to patch the preferences
  in place and were each blocked by independent review on a different leak from the same root
  cause: a wholesale-replaced document cannot represent *"I know these three settings and
  nothing about the other seven"*, which is exactly a reinstalled device's state.
- **The `Blocked on:` below is ANSWERED, and it resolves opposite to what this entry assumed.**
  `AndroidManifest.xml:21` sets `android:allowBackup="false"` and
  `res/xml/data_extraction_rules.xml` excludes `app_flutter` from BOTH `<cloud-backup>` and
  `<device-transfer>` — so on a real reinstall the Supabase session and Hive die TOGETHER,
  `pushSnapshotNow` returns at `sync_service.dart:936-937` for want of a session, and
  `splash_screen.dart:189` cannot poison anything before sign-in. That push is live only from
  the SECOND cold start onward.
- **⚠ The dominant failure was not the reinstall at all.** All ten server readers took the
  user's NEWEST snapshot row with no fall-through, and three cron functions
  (`rolling-context` nightly for every user, `future-prediction`, `beat-my-coach`) create a
  preference-less row when the day has none. Measured live 2026-08-26: **3 of the 5 users** who
  had ever stored a preference were being ignored outright, no reinstall involved.
- **Residual, tracked separately**: the snapshot fallback (client emission + server read) still
  exists so devices on APK +38 keep being honoured. Its retirement is **OI-141**.
- **Superseded by the fix — kept for the record:**
- **Verified**: 2026-08-07 — by grep across `lib/core/services/` and `lib/features/auth/`, while
  writing OI-75's SoT registry entry. Gate 11 (`check_sync_fanout.dart`) is what forced the
  question: it demanded a `restore_methods:` list and there was nothing truthful to put in it.
- **Identified**: 2026-08-07 · Unit 1 (branch `claude/work-session-3rqcp5`).
- **Risk class**: restore-completeness — the class `docs/architecture/sync.md` exists to prevent.
- **What's wrong**: `notification_preferences` travels UPWARD only.
  - Written into the daily snapshot at `sync_service.dart:842`
    (`'notification_preferences': NotificationPrefsRepository.emissionMap()`), pushed by
    `pushSnapshotNow` (`:870`).
  - **Nothing ever reads it back.** The only read of `snapshot_json` is `:1763-1776`, and it
    selects `fitness_summary` specifically. `grep -rn notification_preferences lib/core/services/
    lib/features/auth/` returns exactly three hits: the emission above, a key name in
    `user_config_migrator.dart:217`, and a comment in `auth_provider.dart:621`. No restore path
    writes the key back to `userBox`.
- **Why this is worse than "prefs don't restore"**: it is not a silent loss, it is an active
  overwrite. On a reinstall `userBox` is empty, so `read()` returns `{}`, so `emissionMap()` emits
  **every key with `{'enabled': true}`** (its documented default — an untouched key emits enabled).
  That map is then pushed and **replaces the server's stored preferences**. A user who had turned
  three notifications off gets all ten back on, and the record of their choice is destroyed rather
  than merely unread. The ABSENT ⇒ SEND rule makes the failure direction "send more", never "send
  less", so nobody complains about silence — they just start receiving notifications they had
  switched off.
- **⚠ Caveat, stated so this is not over-claimed**: the mechanism above is read from code. The exact
  ORDERING on a real reinstall — whether any restore repopulates `userBox` before the first
  `pushSnapshotNow`, and whether the first push happens before or after the user reaches the
  Notifications screen — was NOT traced. Confirm that before designing the fix; if some restore
  path does repopulate the box first, the impact is smaller than described (though the missing
  read-back is still a gap).
- **Fix shape (not attempted)**: give the concept a real restore leg — read
  `snapshot_json->notification_preferences` in the restore path and write it back through
  `NotificationPrefsRepository.write` before the first push. Alternatively, make the emission
  distinguish "user has never set this" from "user set it to enabled", so a fresh install cannot
  masquerade as an explicit all-enabled choice. The second is the more durable fix and is a schema
  question, not just a client one.
- **Related**: OI-75 (its registry entry records `restore_methods: []` with this as the reason);
  OI-80 (the `notification_preferences` reader citations in `snapshot_contract.yaml` are recorded
  as unvalidated).
- **Blast radius estimate**: `account` — touches the sync restore path; no migration, no schema
  change for the first fix shape.

## OI-112 — OI numbering collides across concurrent sessions; BOTH halves now gated

- **Status**: CLOSED · 2026-08-17 · diagnose `d3f1a7` · branch `cycle-time-and-board-gaps`
  · MINT-TIME half: `scripts/check_oi_numbering_unique.dart` (three-point predicate, 20 tests,
  mutation-proven on 4 legs, proven against the live 7th collision on `oi-session-coordination`).
  LANDING half: `scripts/pre-merge-commit.sh` — which had to be WRITTEN, because the claim below
  that landing was already gated was false; git invokes `pre-merge-commit`, not `pre-commit`, for
  an auto-created merge commit and that hook was never installed, so a CLEAN auto-merge ran no
  hook at all. This entry's own open decision ("pre-commit reads a possibly-stale `origin/main`;
  CI is authoritative but only after the push") is resolved by doing BOTH with different
  authority: pre-commit advisory + no fetch (a stale ref makes it MISS, never misfire), CI
  authoritative, and pre-merge-commit at the point both boards first coexist.
- **Blocked on**: nothing — closed.
- **Verified**: 2026-08-13 (a FOURTH and largest collision: six ids at once — see "Partially closed").
  The third hit a DIFFERENT session in parallel and is recorded at
  `docs/plan-reviews/claude-commit-merge-push-process-aae061.md:56-58` — "renumbered to OI-106 at
  merge time, an unrelated batch landed its own OI-105 on `main` first". Two sessions hit this
  class independently within a day, neither aware of the other. The "Measured" bullet below
  enumerates only the first two, which are the ones on THIS branch.
- **Partially closed 2026-08-13**: `scripts/build_oi_index.dart` now **fails closed on duplicate
  ids within the board** (`duplicateIds()`). What this does NOT do is warn
  at **mint time**: two sessions on two branches each picking "the next free number" still both
  validate clean in isolation, because each board is individually duplicate-free. That is the half
  OI-112's fix-shape below addresses.
  Evidence it detects: planting a second `## OI-111` made the generator exit 1 naming the id.
- ⚠ **CORRECTED 2026-08-17 — the landing half was NOT gated either, and this entry said it was.**
  The struck sentence read *"so a corrupt board can no longer render and cannot LAND — the merge
  commit regenerates the index and the gate fires"*. It could not fire. Git invokes
  **`pre-merge-commit`** — not `pre-commit` — for an automatically created merge commit, and only
  FOUR hooks were installed (`pre-commit`, `pre-push`, `commit-msg`, `prepare-commit-msg`). On a
  **clean auto-merge** — precisely the shape diagnose `b7e3d1` documents, where the two boards'
  additions sat in different regions and git combined them silently — **no hook ran at all**. Only a
  *conflicted* merge was covered, and only incidentally, because the human then runs `git commit`.
  `scripts/pre-merge-commit.sh` now exists and `setup-hooks.sh` installs it (FIVE hooks), so the
  claim is true as of this correction rather than before it. Diagnose `d3f1a7`; the identical false
  claim at `docs/diagnoses/2026-08-13-oi-id-collision-renders-silently-b7e3d1.md:56-58` was
  corrected in the same commit.
- ✅ **MINT-TIME HALF CLOSED 2026-08-17** by `scripts/check_oi_numbering_unique.dart` (+ pure
  `scripts/oi_numbering_lib.dart`), exactly the fix-shape below. It resolves this entry's own open
  decision — "pre-commit reads a possibly-stale `origin/main`; CI is authoritative but only after
  the push" — by doing **both**, with different authority: pre-commit is advisory-fast and does not
  fetch (a stale ref makes it MISS, never misfire), CI is authoritative, and `pre-merge-commit` runs
  it where both boards first coexist. THREE-point predicate, because a two-point HEAD-vs-mainline
  comparison would call every ordinary title edit a collision. Proven against the live seventh
  instance: run on unmerged branch `oi-session-coordination` it exits 1, prints both OI-128 titles
  and names the next free number. 20 tests, mutation-proven on 4 legs.
- ⚠ **Evidence undercount, corrected 2026-08-17.** The `Verified: 2026-08-13` line was never updated
  after two further instances: the `0cb4120a` renumber (2026-08-16, OI-106/107/108 → OI-125/126/127,
  detected by a human **3 days 0 h 34 m** after `0e4d97cd` pushed the collision) and the still-live
  OI-128 clash. Count as of 2026-08-17: **six** collisions, five renumber commits, three of them on
  2026-08-13 alone.
  Mutation-proven — rebuilding the check over `parseOpenIssues` (which drops CLOSED entries)
  reddens exactly the OPEN-vs-CLOSED test; neutering it reddens 4.
  Tests: `test/contracts/oi_index_test.dart` (group "OI-112 scar").
- **Identified**: 2026-08-09 · B-pass Finding 4 on `d4a8de00`
- **Risk class**: cross-session process drift — silent, and both sides validate clean
- **What's wrong**: §4.13 worktrees isolate the git INDEX; they do NOT isolate the shared
  `## OI-NN` numbering NAMESPACE in `docs/audit/open_issues.md`. Two sessions filing issues
  concurrently both pick "the next free number" against *their own* base and both are correct in
  isolation. Nothing — not the OI index generator, not Gate 40, not the merge — compares the two.
- **Measured**: 2026-08-08 mine claimed OI-96/97/98, already taken on `origin/main`; renumbered to
  99/100/101. Within hours `origin/main` advanced again (`c90fc4c0`) with its own OI-99, so mine
  moved to 100/101/102. **Two collisions, one day, same branch.** The manual renumber is a patch,
  not a fix — it goes stale the moment another session lands.
- **Why it matters beyond tidiness**: an OI number is a citation target. Diagnose-docs, closure
  YAMLs and commit messages all cite `OI-NN`. A collision silently repoints someone else's
  citation at your issue.
- **Fix shape**: `scripts/check_oi_numbering_unique.dart` — parse `## OI-(\d+)` from HEAD and from
  `origin/main`, fail when the same number carries a different title. **Open decision:** a
  pre-commit gate would read a possibly-stale local `origin/main` ref (fails safe, but weakly);
  CI is authoritative but only catches it after the push. Probably both, with CI as the real gate.
  A cheaper complement: allocate from a high, per-session-reserved block instead of "next free".
- **Blast radius estimate**: `feature` (a script plus wiring).

## OI-102 — local `test/contracts/` takes 18.6 min on every commit, and the lever is not yet known (P2)

- **Status**: CLOSED · 2026-08-11 · ADR-0018 removed the trigger: `pre-commit.sh` no longer runs
  `flutter test test/contracts/` at all, so the 18.6 min is no longer paid per commit. **The
  measurement question this was blocked on is NOT answered** — it is carried forward as OI-106
  rather than closed with it. Closing on "the symptom is gone" while the open question dies
  quietly would be the deferral §4.2 bans; the successor entry is what makes this terminal.
- **Blocked on**: nothing — closed. (Was: a clean measurement. That now blocks OI-106.)
- **Verified**: 2026-08-11 — full JSON-reporter run, `{"success":true,"type":"done","time":1114598}`.
- **Identified**: 2026-08-11.
- **Risk class**: developer-cycle-time; secondarily `--no-verify` pressure (the original I10 motive).
- **What's wrong**: `pre-commit.sh:66` runs `flutter test test/contracts/` — **477 files, 18.6 min,
  on every commit**. The I10 fast/full split (2026-05-21) sized this at ~3 min when `test/contracts/`
  held **179** files; it now holds 477, i.e. ~69% of the whole 694-file suite. The "fast path" has
  eroded into most of the suite.
- **What has ALREADY been ruled out — do not re-derive**:
  - *Optimising the slow files*: distribution is flat. Top 10 files = **8.4%**, top 25 = 15.5%,
    top 200 = 59.7%. Reaching ~5 min needs a 73% cut; no subset optimisation gets there.
  - *`flutter test` → `dart test` migration*: measured **~18%** against a ≥50% bar set in advance
    (warm marginal cost 0.83s vs 0.33s/file; fixed 9.2s vs 3.7s). 447 of 477 files import
    `flutter_test` while only 8 use `testWidgets`, so the migration is broadly *possible* — it just
    does not carry the problem. **Zero prior art in the repo**; the one untouched idea here.
  - *`--concurrency` (16 cores, default is cores/2 = 8)*: **UNPROVEN, and the obvious measurement is
    a trap.** j8-cold 191s → j16-warm 91s looks like 2.1×, but the control refutes it: j8-**warm**
    90s, j16-**warm** 170s. Runs alternate ~90s/~170s with no relationship to the flag.
  - *A "37% fixed per-file startup" figure*: **wrong** — inferred from a 6.8s minimum span, but
    spans are measured under 8-way contention and include queueing (sum-of-spans 8777s ≫ wall 1114.6s).
  - *Diff-conditional test selection*: rejected in `docs/adr/0013-blast-radius-tiered-gating.md:52-67`
    alt #3. 93 contract tests read `docs/` and 265 reference `lib/`, so the dependency graph is broad.
- **Fix shape (measurement first, no predetermined outcome)**: on a QUIET machine (no subagents —
  contamination is why the above is unproven), use **counterbalanced blocks** (`j8×3, j16×3, j16×3,
  j8×3`) or randomised order, n≥5 per arm, reporting the paired distribution. **Alternating
  j8/j16 is the single worst design here** — it is perfectly aliased with the observed period-2
  oscillation. Identify the oscillator BEFORE assigning a 1.9× swing to either arm. Also unexplained
  and probably the real lead: **CI runs 690 files in 417s while local runs 478 in 1114.6s** — ~3.9×
  slower per file locally at ~4× the parallelism.
- **Interaction**: OI-86 (concurrent `flutter test` runs corrupt each other's Hive state) is the
  named hazard for any concurrency increase; 112 contract files use Hive. It is intermittent, so
  "twice consecutively green" does NOT clear it.
- **Blast radius estimate**: `platform` (`scripts/pre-commit.sh` is `docs/blast_radius.yaml:101`).

## OI-105 — the `Supabase Integration Tests` CI job verified NOTHING: the repo had zero Actions secrets (P2)

- **Status**: CLOSED · 2026-08-30 · the job now verifies something, proven on run
  `33296974513` (HEAD `7fc359f3`, push to `main`) rather than inferred from the secrets existing.
  **Both real steps report `success`, NOT `skipped`** — which is the whole distinction this entry
  was filed on, since a skipped step rolls up to a green job just as happily. `Run Edge Function
  tests` ends `00:25 +22: All tests passed!`, and the announce step printed its positive branch:
  *"All four Supabase test secrets are configured — integration tests will run."* The `::warning::`
  has stopped firing, which the fix shape below nominated in advance as "the cheapest available
  proof".
- **Status was**: OPEN — blocked on a founder-only action. Filed 2026-08-11, secrets landed
  2026-08-12/14, closed once a run was actually read rather than assumed.
- **Blocked on**: nothing. All four secrets exist —
  `gh api repos/upendraprasad19/AVYA/actions/secrets` → `{"total_count":4,...}`:
  `SUPABASE_URL` + `SUPABASE_ANON_KEY` (2026-08-12T15:44Z), `SUPABASE_TEST_EMAIL` +
  `SUPABASE_TEST_PASSWORD` (2026-08-14T17:49Z, arriving with the four-input guard so a
  three-secret run cannot reach a live `signInWithPassword` holding an empty field).
- **Verified**: 2026-08-30 — the RAW response again, deliberately, for the reason the original
  entry gave: an empty `--jq` result and a swallowed auth error are indistinguishable at the shell
  (`feedback_green_check_input_set_width`). **Then the check was widened past "secrets exist",
  which is NOT what this entry asked for** — four present secrets plus a green job is ALSO the
  exact observable state the bug produced, so the step-level conclusions and the job log were read
  instead. **All six originally-uncovered files ran**: `webhook_test`, `redeem_referral_test`,
  `ai_proxy_test`, `pgvector_test` (`test/edge_functions/`), `auth_restore_test`,
  `sync_service_test` (`test/supabase/`) — plus three added since
  (`http_override_restored_test`, `prepare_binding_order_test`, `cleanup_target_guard_test`).
- **The one prediction that did NOT hold, recorded rather than quietly dropped**: step 2 of the fix
  shape said to *"expect the job to go RED on first real run and treat that as the point, not a
  regression"*. It is green. ⚠ This closure reads exactly ONE run and says nothing about the runs
  between 2026-08-14 and today — whether the first real run was red and triaged is a question this
  entry does not answer, and should not be read as answering.
- **Identified**: 2026-08-11 · carried out of the gate-registry/CI-speedup batch, where it was
  recorded only as a "founder-only owed" line in a memory index. Filed as a real OI once the §5
  rule change made clear that a residual living only in agent memory is not tracked at all
  (`feedback_spawn_task_chip_not_durable`, same class).
- **Risk class**: silent-inert-gate / false assurance — a green job that proves nothing, which is
  strictly worse than an absent job because it occupies the slot where real assurance would go.
- **What's wrong**: `.github/workflows/test.yml:334` defines `supabase-tests`, gated
  `if: github.event_name == 'push' && github.ref == 'refs/heads/main'`. Its two real steps
  (`:363` Run Supabase tests, `:371` Run Edge Function tests) each carry
  `if: env.SUPABASE_URL != ''`. With no secret configured, **both steps skip and the job reports
  success.** The `ci-speedup` batch (2026-08-10) added an honest announce step at `:344-350` that
  emits `::warning title=Supabase integration tests did not run::… this job verifies NOTHING. It
  is green because there is nothing to fail, not because integration tests passed.` — so the
  condition is *disclosed*, but disclosure is not coverage, and a `::warning::` on a green run is
  read by nobody.
- **What is actually uncovered** — 6 test files, and the selection is not incidental; it is
  precisely the surface with the worst P0 history in this repo:
  `test/edge_functions/webhook_test.dart` (Razorpay — see the TDZ webhook P0 in
  `closed_issues.md:708`), `redeem_referral_test.dart`, `ai_proxy_test.dart`, `pgvector_test.dart`,
  `test/supabase/auth_restore_test.dart`, `sync_service_test.dart`.
- **Fix shape (founder action, then a verification step that is NOT optional)**:
  1. Add `SUPABASE_URL` + `SUPABASE_ANON_KEY` as repository Actions secrets. Use the **fitness-app**
     project `dedsavbjuwgarrhphgnl` (CLAUDE.md §2a — there are two Supabase projects on the account
     and the other one is a different app entirely). Anon key only; never the service-role key.
  2. **Expect the job to go RED on first real run and treat that as the point, not a regression.**
     These 6 files have never executed in CI. Budget for triage rather than assuming green.
  3. Once green, the `::warning::` at `:344-350` stops firing — that is the observable confirmation
     the job began verifying something, and it is the cheapest available proof.
- **Do NOT "fix" this by deleting the job.** That trades a disclosed gap for a silent one. The
  announce step is the current mitigation and should stay until the secrets land.
- **Blast radius estimate**: `platform` (`.github/workflows/test.yml` is `docs/blast_radius.yaml:184`)
  IF the workflow is edited; adding secrets alone touches no tracked file and has no blast radius.
## OI-115 — cleanup() can DELETE from 12 PROD tables and its guard cannot refuse the scenario it was written for (P1)

- **Status**: CLOSED (2026-08-15, `acffbd43` + `e4121c14`)
- **Resolution**: boundary re-keyed on a `const Set` of QA **uuids**
  (`assertDisposableTarget`), which does not move when the credential moves — the defect
  this entry documents. Applied at all THREE delete sites incl. the two in
  `pgvector_test.dart` that bypass `cleanup()`, AND at `ai_proxy_test.dart`'s WRITE path
  (bullet 2, "same boundary question"). Bullet 3 (LateInitializationError masking) fixed
  via `setUpSucceeded`. Mirror-tested: the guard runs BEFORE any delete, proven by moving
  it after the loop and watching only that assertion redden.
- **Blocked on**: nothing — the work is understood and scoped; it needs a design decision
  between a uuid allow-list and a runtime self-check, then implementation.
- **Verified**: 2026-08-13 — round-2 context-blind review, reproduced by direct read of
  `test/supabase/supabase_test_helper.dart:30,148,198` on branch `supabase-ci-http-mock`.
- **Identified**: 2026-08-13 (split out of diagnose 3b7e1c per §4.12.1).
- **Risk class**: production data loss. Bounded TODAY only because `qa@icanbefitter.com` does
  not exist, so sign-in fails and `cleanup()` early-returns on a null `_userId`.
- **What's wrong**: `SupabaseTestHelper.cleanup()` issues `DELETE` across 12 tables of the
  production project (`dedsavbjuwgarrhphgnl`) and CI runs it on every push to `main`. A guard
  was written (branch `supabase-ci-http-mock`, commits `29e8484e` + `a2f50316`) but it compares
  the signed-in email against `disposableTestEmail` — the SAME constant `signIn()` uses via
  `testEmail = disposableTestEmail`. **Both sides move together**, so the scenario the guard's
  own doc comment names — "repoint the constant at an account that DOES exist, because sign-in
  fails" — passes straight through. Real accounts at risk: `test2@gmail.com` … `test7@gmail.com`
  (test7 holds 133 `memory_embeddings` rows, verified by read-only SELECT).
  A pin test detects a repoint but runs in the SAME `flutter test test/supabase/` invocation as
  the file issuing the deletes, alphabetically after it — detection no earlier than the damage.
- **Also in scope, same file family**:
  - `test/edge_functions/pgvector_test.dart` deletes from `memory_embeddings` in setUp and
    tearDownAll; its guard has the same aliasing weakness and cannot fire.
  - `ai_proxy_test.dart` writes `ai_coach_interactions` and burns the signed-in user's daily
    quota — not a DELETE, same boundary question.
  - The guard's `tearDownAll` path throws `LateInitializationError` when `setUpAll` failed
    (which it does today), adding noise to the first-real-run triage OI-105 budgeted for.
- **Fix shape (not attempted)**: make the boundary independent of the sign-in identity — either
  an allow-list of QA **uuids** checked against `targetId`, or a runtime self-check inside
  `assertDisposableTarget` validating the constant's own value, so a repoint fails in the same
  call rather than in another file's test. Prefer the uuid list: an email is a mutable label, a
  uuid is the thing rows are actually keyed by.
- **Where the work is**: branch `supabase-ci-http-mock` (commits `29e8484e`, `a2f50316`) — a
  guard, its tests, and 3 mutation proofs already exist and are worth keeping; the boundary
  design is what needs redoing. Round-2 review findings are the spec.
- **Blast radius estimate**: `feature` for the helper alone; `platform` if the fix also moves the
  QA password to a secret (that requires editing `.github/workflows/test.yml`).

## OI-116 — the QA password is committed to git, and creating the account would put it on prod (P2)

- **Status**: CLOSED (2026-08-15, `e4121c14`)
- **Resolution — SUPERSEDED in part**: all four credential sites now read
  `String.fromEnvironment`; `git grep` for both literals is empty outside dated records;
  `hasCredentials` widened 2→4 inputs; `auth_helper` gained the skip-gate it never had;
  `.env.example` + `DEVICE_TESTING.md` document the keys. The entry also asked for
  `qa@icanbefitter.com` to be created — it was NOT; a different account was used instead.
- **Blocked on**: founder — creating `qa@icanbefitter.com` and adding a `SUPABASE_TEST_PASSWORD`
  Actions secret are account/settings actions an agent cannot perform.
- **Verified**: 2026-08-13 — `git grep QA_Test_2024` across the whole worktree.
- **Identified**: 2026-08-13 (split out of diagnose 3b7e1c per §4.12.1).
- **Risk class**: credential exposure. Not yet realised — the account does not exist, so the
  password currently unlocks nothing.
- **What's wrong**: `QA_Test_2024!` is a literal in `test/supabase/supabase_test_helper.dart`,
  `test/edge_functions/{ai_proxy,pgvector}_test.dart` and
  `integration_test/helpers/auth_helper.dart`, plus `supabase/seed_qa.sql`,
  `integration_test/app_test.dart` and `testing/e2e/*.md`. Creating the account with it would put
  a login on the PRODUCTION project whose password anyone with repo access can read. It is in git
  history regardless, so the account must be created with a NEW password whatever else happens.
- **What has ALREADY been done — do not re-derive** (branch `supabase-ci-http-mock`, `29e8484e` +
  `a2f50316`): all four live uses converted to `String.fromEnvironment('SUPABASE_TEST_PASSWORD')`;
  `hasCredentials` widened to three inputs with a pure `credentialsComplete()` predicate so it is
  mutation-testable; `test.yml` given the env var and quoted `--dart-define`s on both steps; the
  announce step widened to name all three missing secrets.
- **What round 2 found still wrong there**: `integration_test/helpers/auth_helper.dart` has NO
  skip-gate, so device/integration runs would attempt sign-in with an EMPTY password instead of
  skipping — fixing a security issue created a functional one. `SUPABASE_TEST_PASSWORD` is absent
  from `.env.example` and `docs/operations/DEVICE_TESTING.md`, and `scripts/run-device-tests.sh`
  passes only `--dart-define-from-file=.env`. `testing/e2e/01_auth_onboarding.md:15,93` still
  publishes the literal. The `hasCredentials` delegation test is tautological once all three
  secrets exist.
- **Fix shape**: finish the above, then founder creates the account with a NEW password and adds
  the secret. Only then can the `supabase-tests` job go green — and per OI-105 expect the first
  real run to surface genuine failures.
- **Blast radius estimate**: `platform` (`.github/workflows/test.yml`).
## OI-121 — the QA fixture account `qa@icanbefitter.com` does not exist, so `test/supabase/` cannot pass (P1)

- **Status**: CLOSED (2026-08-15, `e4121c14`)
- **Resolution — SUPERSEDED, not satisfied**: this entry is worded around CREATING
  `qa@icanbefitter.com`. That account was abandoned rather than created. The suites now
  sign in as `test6@gmail.com` via the `SUPABASE_TEST_EMAIL` / `SUPABASE_TEST_PASSWORD`
  secrets, so the stated blocker no longer exists — but nobody ever created the account
  this entry asks for, and saying "done" without that distinction would be false.
- **Blocked on**: FOUNDER — genuinely not agent-actionable. Creating an account (or setting its
  password) is a prohibited action for the agent, and it must be done against the live prod project.
- **Verified**: 2026-08-12 — queried the authoritative source, not inferred from the error:
  `select email, created_at from auth.users where email = 'qa@icanbefitter.com'` on
  `dedsavbjuwgarrhphgnl` returned **zero rows**.
- **Identified**: 2026-08-12, while fixing `a7e3c1` (the HTTP-mock bug that was hiding this one).
- **Risk class**: CI correctness. `main` is RED until this is resolved.
- **What's wrong**: `test/supabase/supabase_test_helper.dart:21-22` signs in as
  `qa@icanbefitter.com` / `QA_Test_2024!`. That user is not in `auth.users`. Both integration test
  files die in `setUpAll`, so **zero assertions in either file have ever executed**. This was
  invisible until `a7e3c1` was fixed, because the `TestWidgetsFlutterBinding` HTTP mock was
  answering every request with a fabricated 400 before any of it reached Supabase.
- **How to confirm the fix worked**: after the account exists, the live error changes from
  `AuthApiException(... invalid_credentials)` to the tests actually running. Run locally first:
  `flutter test --dart-define-from-file=.env test/supabase/auth_restore_test.dart`.
- **⚠ Read before creating it — the tests WRITE to the live prod project.**
  `supabase_test_helper.dart:116-143` deletes rows for the signed-in user across 12 tables
  (`user_profile`, `user_preferences`, `workout_logs`, `nutrition_logs`, `weight_logs`, `streaks`,
  `user_progress`, `body_measurements`, `sleep_logs`, `ai_coach_interactions`, `memory_embeddings`,
  `user_daily_snapshots`) in `setUp` **and** `tearDownAll`. That is correct for a throwaway fixture
  account and catastrophic for a real one, so the account MUST be a dedicated QA user and MUST NOT
  be an address that is ever used as a real login. It also means every green CI run mutates prod
  data for that user — acceptable for a fixture, worth stating explicitly rather than discovering.
- **Options, since this is a real decision and not just a chore**:
  1. Create the QA user in the prod project and leave the job running against prod (what the code
     assumes today).
  2. Point the job at a separate Supabase project / branch so CI never writes to prod at all.
  3. Unset the two Actions secrets, which restores the skip and a green `main` — but that returns
     the job to verifying nothing, which is precisely what OI-105 was filed about. Listed for
     completeness, not recommended.
- **Blast radius estimate**: `account` (`test/supabase/**` plus, for option 2, `.github/workflows/test.yml`).

## OI-129 — orphaned `pr-ag-handoff-gaps`: the "32 MB of UNTRACKED QA work" was a MEASUREMENT ARTEFACT; every byte was in git

- **Status**: CLOSED · 2026-08-17 · directory removed by the founder after the recoverability proof
  was re-run immediately before the delete (**526 non-build files vs 9821 blobs, 0 unmatched** — the
  blob count had moved from 9766, so the proof was redone rather than cited from earlier in the
  session). `.claude/worktrees` now holds **9 directories and `git worktree list` reports 9** — zero
  orphans, the first time those two numbers have matched since the orphan class was identified.
  **The entry is kept in full below rather than trimmed on close, because what it got WRONG is the
  reusable part** — see "REFUTED 2026-08-17".
- **Status was**: OPEN · **the blocker was purely mechanical, and it was NOT the one this was filed
  on.** Every
  file was proven recoverable from git (0 of 526 unmatched — see "REFUTED 2026-08-17"), so nothing
  is at risk and no founder judgement about what to keep is owed any more. What remains is that the
  `rm -rf` was refused by the harness safety classifier on 2026-08-17. That refusal is CORRECT for a
  recursive delete and was not worked around; it needs a human to run it or to approve it.
  **The premise this entry was filed on was wrong, twice, in the same direction, and the retraction
  is the point of the entry now** — see "REFUTED 2026-08-17".
- **Verified**: 2026-08-16 — inspected directly while auditing retirement candidates.
- **Identified**: 2026-08-16
- **Blocked on**: nothing — closed. (Was: FOUNDER, for a much smaller reason than when this was
  filed. It is no longer *"decide what is worth salvaging"* — that question is dissolved, nothing
  needs salvaging. It is now only *"run the recursive delete the classifier refused"*:
  `rm -rf .claude/worktrees/pr-ag-handoff-gaps` (~32 MB, 526 non-build files, all provably in git).
- **What's missing**: `.claude/worktrees/pr-ag-handoff-gaps` is a FULL repo checkout (`lib/`, `test/`,
  `supabase/`, `docs/`, `memory/`, `scripts/`, `telegram-bot/`, `web/` — 827 entries outside
  `build/`, 32 MB) with **no `.git`**, so `git worktree list` cannot see it and `retire_worktree`
  classifies it `ORPHAN ... manual review`. It holds content that exists NOWHERE in git:
  - `QA_FINDINGS.md` (2121 B, 65 lines) — opens with **"Critical Issue: Health Plugin
    ClassCastException"**, `MainActivity cannot be cast to b.l`, stated impact: *"Google Fit / Health
    Connect integration will NOT work"*.
  - `QA_TEST_EXECUTION.md` (1918 B) — QA report dated 2026-03-30 against `app-dev-release.apk`
    (100.3 MB) on a Pixel 5 emulator, status IN PROGRESS.
  - `memory/project_wardroom_handoff_enforcement.md`, plus 25 files under `screenshots/`.
  Both `.md` files confirmed untracked: `git log --all -- **/<name>` and `git ls-files **/<name>`
  are both empty.
- **Required action, in order**: (1) triage `QA_FINDINGS.md` — the ClassCastException may still be
  live and was never filed; if it reproduces it needs its own OI + diagnose-doc. (2) salvage anything
  worth keeping into the repo. (3) only then delete the directory.
- ⚠ **Do NOT delete this as routine worktree hygiene.** Of the three content-bearing orphans it is
  the ONLY one with unique content — `wardroom-handoff-enforcement` (100 KB) and the stray
  `.dart_tool` (1 KB) are pure build output. `retire_worktree` is right to refuse it; `--force` would
  destroy the only copy.
- **Orphan-scan cleanup 2026-08-17** (still true): the other two orphans this entry named as pure
  build output were re-checked (`find | grep -v build/ | wc -l` = **0** for both) and REMOVED;
  `.dart_tool` is now skipped by the orphan scan entirely (it is a tooling artifact, not a
  worktree). `.claude/worktrees` went 15 dirs / 4 orphans → 11 dirs / 1 orphan — this one.

### ⚠ REFUTED 2026-08-17 — everything above about unique content is wrong, and both errors share ONE cause

  Re-checked before acting on the founder's "if Health Connect works, can we delete it?". Every
  claim of unique content failed:

  1. **The three "untracked" files are TRACKED and present in main.** `git ls-files QA_FINDINGS.md`
     → returns the path; same for `QA_TEST_EXECUTION.md` and
     `memory/project_wardroom_handoff_enforcement.md`. All three are byte-identical to main's copy
     after CRLF normalization (`diff <(tr -d '\r' <orphan) <(tr -d '\r' <main)` → **0 lines** for
     each). All **25** screenshots are tracked too (`git ls-files screenshots/ | wc -l` = 25).
  2. **The "20 paths matching NO commit" is 0 of 9.** The orphan holds 246 `.dart` files under
     `lib/` vs main's 470; 9 paths exist only in the orphan. Every one's content matches a real
     historical commit once line endings are normalized — checked **exhaustively over each path's
     full history**, not sampled: `ai_coach_screen` → `b8c7a5c3`, `prelog_diff` → `853681bd`,
     `weight_sparkline` → `c0102b1e`, `hydration_section` → `ef878afb`, `my_submissions_screen` →
     `8a4e30d6`, `profile_screen` → `95ed1f72`, `active_workout_screen` → `1b27a6d2`,
     `train_screen` → `9eea0be6`, `community_review_sheet` → `f8669b54`. They are absent from main
     because they were split into subdirectories or retired (`6ed2d9a6` "split 3 god-screens",
     `7d89b76c` "split active_workout_screen", `bf2b60de` "retire hydration_section"), not because
     they hold newer work. `test/plan_engine_v3_test.dart` likewise has 3 commits in history.

  **The single root cause of BOTH: a representation mismatch that silently empties the input set.**
  The orphan's files are CRLF; git blobs are LF, and a git pathspec of `**/<name>` does not match a
  root-level file. So `git hash-object <crlf-file>` matched no blob and `git ls-files **/QA_FINDINGS.md`
  returned nothing — and in both cases an **empty result was read as a positive finding**
  ("uncommitted WIP", "untracked"). Same class as the em-dash `systemEncoding` bug found in
  `check_oi_numbering_unique.dart`'s own first live run the same day: an encoding difference makes a
  real match invisible, and nothing distinguishes "no match" from "could not compare".
  `feedback_green_check_input_set_width` names it; naming it did not prevent it. **Normalize the
  representation before concluding absence, and state which normalization was applied.**

- **Health-plugin bug: FIXED, and it was fixed the day it was reported.** `QA_FINDINGS.md` logged
  the ClassCastException at `03-30 13:55:10` and prescribed `FlutterActivity` →
  `FlutterFragmentActivity`. `android/app/src/main/kotlin/com/icanbefitter/icanbefitter/MainActivity.kt:5`
  reads `class MainActivity : FlutterFragmentActivity()` today; `6421178e` (2026-03-23) had
  `FlutterActivity`, `8a5df734` (**2026-03-30**) changed it. No OI or diagnose-doc was owed — the
  other session's triage was right. ⚠ **Source-level only**: this proves the cast cannot throw, not
  that Health Connect syncs end-to-end (that needs a device). What DID protect it: **nothing** — no
  test pinned the superclass, so a one-line revert to `FlutterActivity` would silently re-break
  health sync, and the failure is invisible (steps read 0, which looks like "no data today"). Closed
  in this same batch rather than filed as a new OI, per §4.2: `test/contracts/`
  `main_activity_flutter_fragment_activity_test.dart` pins the superclass by regex, asserts the
  negative separately (`FlutterFragmentActivity` CONTAINS `FlutterActivity`, so a naive `contains`
  check reads true on the correct file), and is mutation-proven — restoring the exact 2026-03-23
  `FlutterActivity` declaration reddens **3 of its 4** tests. The behavioral counterpart is a device
  test and belongs with the Patrol flows in `docs/operations/DEVICE_TESTING.md`.
- **Exhaustive recoverability proof (2026-08-17)** — this is what makes the delete safe, and it is
  stated so nobody has to re-derive it. Every one of the **526** non-build files
  (excluding `build/`, `node_modules/`, `.dart_tool/`) was hashed BOTH raw and CRLF-normalized and
  looked up against the full object database (`git cat-file --batch-all-objects`, 9766 blobs).
  **0 of 526 unmatched.** Not sampled — every file. Method matters here: hashing raw only is
  exactly the mistake that produced the original false finding, so both representations are checked
  and the normalization is named.
- **Resolution**: nothing to salvage. Directory removal is the only step left and is pending the
  founder action above.

## OI-132 — a migration is LIVE in prod with no file, no manifest entry and no diagnose-doc — and its absence DEFEATS Gate 31 (P1)

- **Status**: CLOSED · 2026-08-20 · diagnose `c8e5b3` · branch `claude/oi-pending-hold-weeks-1od97o`
- **Blocked on**: nothing — closed. Both halves shipped: the reconstruction AND the Gate 31 re-scope.
- **Closed by**: `supabase/migrations/121_log_table_retention.sql` (reconstruction, DO-NOT-APPLY,
  recovered verbatim from `schema_migrations.statements`), its `backups/applied_migrations.json`
  entry, the missing `c8e5b3` diagnose-doc, four `CRON_REGISTRY.md` rows, the new
  `backups/live_cron_jobs.json` snapshot, and Gate 31 re-scoped to read that snapshot as a
  second, file-independent input. Registry now covers **28 of 28** live jobs (was 24 of 28).
  Mutation-proven on five shapes — including the OI-132 scenario itself (delete the migration
  file; the gate still catches all four jobs via the snapshot). Gate 31 was PROMOTED out of the
  grandfathered set in `gate_test_ledger.yaml` as part of this.
- **Not closed by this, and deliberately so**: the snapshot proves registry-vs-snapshot parity,
  NOT snapshot-vs-live freshness. Nothing in CI can prove the latter — the repo has zero Actions
  secrets (OI-105) — so a live query there would silently skip, which is the same
  passes-because-it-never-ran failure one layer up. Regenerating the snapshot is a documented step
  on any migration that schedules or unschedules a job.
- **Verified**: 2026-08-20 — every claim below read from live `dedsavbjuwgarrhphgnl` or from the repo directly during the FOB-1/FOB-5 Hermes pass. Not inferred.

Live `supabase_migrations.schema_migrations` holds `20260815155823 / log_table_retention`. Its
stored statement is self-describing and destructive:

```
-- Destructive?: yes -- deletes ~29,044 run records and ~10,654 client_errors rows on the
--                      first pass; rows are NOT recoverable
-- Rollback strategy: inline -- reverse block in the repo file   <-- there is no repo file
-- Linked diagnose-doc: c8e5b3                                   <-- does not exist
```

Every corroborating artefact is absent:

| probe | result |
|---|---|
| `docs/diagnoses/` grep `c8e5b3` | NOT FOUND |
| repo-wide grep `c8e5b3` (md/json/yaml/sql) | no output |
| grep `jrd_retention_daily\|cleanup_client_errors` | NOT REFERENCED ANYWHERE |
| grep `retention` in `backups/applied_migrations.json` | 0 entries |

⚠ **Corrected 2026-08-20: it created FOUR cron jobs, not two.** The original filing said two,
inherited from a reviewer that had filtered on retention-shaped names; recovering the migration's
actual statements and re-querying `cron.job` shows four, **all active**:

```
jobid | jobname                       | schedule    | active
   33 | jrd_retention_daily           | 22 4 * * *  | t
   34 | client_errors_retention_daily | 25 4 * * *  | t
   35 | jrd_vacuum_daily              | 38 4 * * *  | t
   36 | client_errors_vacuum_daily    | 41 4 * * *  | t
```

`docs/operations/CRON_REGISTRY.md` lists **none of the four**. The two extra are
`VACUUM (ANALYZE)` jobs — not row-destructive, but equally unregistered and equally invisible to
Gate 31.

One thing the recovered SQL gets RIGHT, worth recording so the reconstruction does not "fix" it:
both `cleanup_*` functions are `SECURITY DEFINER` and carry
`REVOKE ALL ... FROM PUBLIC` **plus** `REVOKE ALL ... FROM anon, authenticated` and
`GRANT EXECUTE ... TO postgres` — the exact grant hygiene migration 120 got wrong (a9d3f1).

**The compounding half, which is the real finding.** Gate 31
(`scripts/check_cron_registry.dart:31`) enforces registry parity by scanning
`supabase/migrations/*.sql` for `cron.schedule(...)` calls. Because this migration has **no
file**, its two `cron.schedule` calls are invisible to the gate built to catch exactly this. The
gate reports green while two undocumented destructive jobs run daily against prod. A missing file
does not merely skip the gate — it defeats it by construction, and no amount of tightening the
scan fixes that, because the scan's input is the thing that is missing.

**Full live-vs-repo set difference** (115 live rows vs 124 `.sql` files) — live rows with no repo
file: `add_gdpr_referral_community_tables`, `028b_fix_coach_signals_formulas`,
`028c_robust_interval_extraction` (all three pre-existing and old),
`revoke_anon_authenticated_...engagement` (= 120b, deliberate and documented), and this one.

**Not caused by the FOB batch** — applied 2026-08-15, five days before branch
`claude/oi-pending-hold-weeks-1od97o` was cut. Surfaced only because the L13 lens asked for the
live-vs-manifest comparison.

**Fix shape:** author `121_log_table_retention.sql` from the live statements, add its manifest
entry and the `c8e5b3` diagnose-doc, register both cron jobs. Then the part worth arguing about:
Gate 31 needs a source of truth that is not the migration files — a live `cron.job` enumeration
against the registry would have caught this on day one, and is the same shape as the live-query
allowlist gate OI-78 has been asking for since 2026-07-31.

---

## OI-133 — 92 analytics rows are already inside the LLM's retrievable memory; the fix stops new ones and does not remove them (P1)

- **Status**: CLOSED · 2026-08-24 · `rolling-context` redeployed from the founder laptop (v18 → **v19**, `verify_jwt=false`, HTTP 201). Both items are now terminal.
- **Blocked on**: nothing. Item 2 (the DELETE) closed 2026-08-20; item 1 (the redeploy) closed 2026-08-24 — the credential blocker was environmental, and the founder laptop has the token at `supabase/.supabase/supabase access token.txt`.
- **Verified**: 2026-08-24 — deploy returned HTTP 201 with `version: 19`; live config re-read independently via the Management API (v19, `verify_jwt: false`, ACTIVE); unauthenticated POST returns 401, not 503, so the module booted. Baseline for the behavioural check recorded the same day: `memory_embeddings` = 506 rows, `content like '%{event:%'` = **0**. ⚠ The behavioural half is NOT yet observed — see "What is still owed" below.

`rolling-context` summarized `ai_coach_interactions` with no channel filter, so `app_event`
analytics rows were embedded into `memory_embeddings` as `source_type='conversation'`. Live count
at the time of writing: **92 of 598 rows (15.4%)**, with content shaped like:

```
"User: {event: phase_1_cycle_repeat_started}\nCoach: "
```

`rolling-context:269` fetched with no filter and `ai-proxy:884` concatenates retrieval output into
the **SYSTEM prompt**, so this text reaches the model as though a user had said it.

**Half-closed by commit `<this batch>`:** every one of rolling-context's reads on
`ai_coach_interactions` now carries `.neq("channel", "app_event")`, pinned by
`test/contracts/rolling_context_excludes_app_event_test.dart` (mutation-proven on five shapes,
including a NEW unfiltered read added beside the filtered ones — the shape a plain grep misses).

⚠ **The first version of this fix did not work in production, and the correction is the more
useful record.** It filtered three PostgREST chains in the TypeScript and every artifact in the
batch — the code comment, migration 120's header, the diagnose-doc, the closure YAML and this
entry — asserted "all three reads now exclude app_event". The B-pass falsified it: rolling-context
calls the RPC `get_users_with_message_count()` FIRST (`index.ts:143`) and reaches the manual
queries only if that throws. That RPC (`010_add_indexes_idempotency_rpc.sql:76-83`) has no channel
predicate, and its `where summarized = false` is a **permanent no-op** because nothing in the
codebase ever writes `summarized = true`. Two of the three filters were therefore dead code on the
live path.
Nothing was mis-deleted — the per-user FETCH filter runs whichever path selected the user — but the
threshold deciding *who gets processed* stayed as overcounted as before, and now that app_event
rows are never deleted that count grows without bound: a user whose analytics volume alone crosses
50 gets their whole history paged in nightly, then skipped.
Fixed by re-counting the RPC's candidates with the exclusion before the expensive fetch, rather
than adding a predicate to the RPC (that would be a migration apply needing its own §4.3 go).

**Two things that remain, and neither is cosmetic:**

1. **The fix is INERT until `rolling-context` is redeployed.** ⚠ Corrected 2026-08-20: the
   founder AUTHORIZED this redeploy. It is blocked on **credentials, not permission**. The §0
   host-shell path needs a Supabase Management API token and every source `deploy_via_api.js`
   accepts is absent from the remote container — `SUPABASE_ACCESS_TOKEN_FITNESS` and
   `SUPABASE_ACCESS_TOKEN` unset, `~/.supabase/fitness-app-token` absent, `supabase/.supabase/`
   gitignored so it never came with the clone.
   The MCP `deploy_edge_function` fallback was **considered and rejected, not attempted**:
   `rolling-context` deploys as **7 files** (`source/index.ts` + six siblings under `_shared/`,
   which is what makes `../_shared/...` resolve), and §0 records the legacy MCP path silently
   mangling shared-import paths. A mangled deploy of this particular function does not fail
   loudly — it breaks a nightly cron that summarizes and DELETES user conversation rows.
   **To unblock:** either export `SUPABASE_ACCESS_TOKEN_FITNESS` into the session, or run the two
   §0 commands from the founder machine. Live version at time of writing: **18**.
2. ✅ **The 92 rows are DELETED — 2026-08-20, founder-authorized, verified either side.**
   Dry-run reproduced the filing's numbers exactly before anything was removed: **92 of 598**
   rows, **2** distinct users, longest content **56** characters, **0** carrying a Coach reply,
   and — the check that mattered — a deliberately looser pattern (`content like '%{event:%'`,
   no `source_type` constraint) matched the **same 92 and nothing else**, so the strict predicate
   was not leaving a tail behind. Every matched row was the pure two-line event shape
   (`^User: \{event: [a-z0-9_]+\}\nCoach: $`); **0** carried extra prose that a human might have
   written. Deleted with that regex in the `where`, `returning id` (92 ids returned). Re-run of
   the same counts immediately after: **506 rows remain** (598 − 92), and the loose pattern now
   matches **0**. `source_type='conversation'` went 575 → 483; the other source type was
   untouched.
   Scope note, so the green is not over-read: this removes the rows from `memory_embeddings`,
   which is what retrieval reads. It does not rewrite any summary text already folded into an
   older row, and it does not touch `ai_coach_interactions` — whose 22 `app_event` rows are the
   *writer*-side residue that item 1's redeploy stops feeding forward.

**Related but NOT fixed here, filed together because they share the single root cause — five
consumers read this table and only one of them knows the channel taxonomy:** the restore path
renders `app_event` rows as the user's own chat bubbles (the replay path filters, the render path
does not), and `daily-snapshot` feeds them into the profile-fact-extraction prompt that its own
comment calls the highest-consequence injection site. Neither has a consent gate and `metadata`
is unscrubbed.

**Root-cause note worth keeping:** the FOB-5 batch DERIVED the six-channel taxonomy (measuring
116 rows across six channels to fix a 5.3x overcount) and then applied it to exactly one
consumer, leaving five others reading unfiltered. Deriving a taxonomy and not sweeping its
consumers is the writer/reader drift class arriving from the reader side.

---

**CLOSED 2026-08-24 — what actually ran, and what is still owed.**

Deployed from the founder laptop via the §0 host-shell path (`emit_payload.js --auto` →
`deploy_via_api.js ... false`), dry-run first to confirm `verify_jwt=false` before any prod call.
Payload archived at `backups/edge_function_payloads/rolling-context/v3_e78adb6.json`.

⚠ **Correction to this entry's own text:** item 1 above says `rolling-context` "deploys as
**7 files**". The actual emit produced **8** (`index.ts` + seven under `_shared/`:
`gemini.ts`, `sanitize_for_prompt.ts`, `paged_fetch.ts`, `cron_auth.ts`, `cron_telemetry.ts`,
`tools/zodToGemini.ts`, `embeddings.ts`). The count was never load-bearing — it was cited only
to argue the MCP path would mangle shared imports, which remains true — but it was wrong, and a
number stated in a closed issue gets trusted later.

**What is still owed (tracked, not deferred):** the third verification check is behavioural and
cannot be run on the deploy day. `rolling-context-nightly` (cron jobid 19) fires at
`0 21 * * *` UTC = **02:30 IST**. After the first run on/after 2026-08-25, re-run:

```sql
select count(*) from public.memory_embeddings where content like '%{event:%';
```

It must still be **0**. A non-zero count means the filter is not live despite v19 being
deployed, and this entry should be REOPENED rather than a new one filed. Closing on the two
checks that CAN be verified today, with the third named explicitly, is deliberate: leaving the
whole issue open for a scheduled cron would misreport a completed deploy as outstanding work.


## OI-144 — "I also have" collects equipment that changes nothing above the bodyweight tier (P2)

- **Status**: CLOSED (2026-08-28, same branch that introduced it) — founder chose fix 1 (capability
  authoritative at every tier). Diagnose `a9e3c7`.
- **Blocked on**: nothing.
- **How it was closed**: BOTH causes had to go, and either alone changes nothing.
  `resolveCapability` lost its `if (tier != 'bodyweight') return null;` gate, and `queryV4`'s tier
  block became `capability == null && tierLower != null` — capability SUBSUMES it rather than
  running alongside, because running both keeps the tier block binding and the widening can never
  happen. Safe only because OI-89 flipped the tier invariant to EQUALITY in the same batch, so
  `equipment_tier` carries no information `equipment_needed` lacks; the code says so at the site.
  A fail-OPEN path became reachable and was closed with it: `effectiveItems` returns every
  canonical token for an unrecognised tier, unreachable while the bodyweight gate existed, so both
  producers now resolve an unknown tier to `bodyweight`.
  Proven by `test/contracts/equipment_owned_widens_test.dart` (8 tests), mutation-proven on BOTH
  legs — reverting the consumer reddens 1, reverting the producer reddens 3. The 606-persona
  scorecard is UNCHANGED, which is the evidence that the no-owned path stayed byte-identical.
  Full suite 5054 passed, 0 failed.
- **Verified**: 2026-08-28 (measured on branch `oi89-bodyweight-floor` before merge; the picker's
  offered list computed directly, and the exclusion traced through `queryV4`)
- **Identified**: 2026-08-28 · while explaining the `home_dumbbells` quality residual from OI-89.
  Not found by the ×2 plan review or the B-pass — both read the bodyweight tier, which is where
  the feature works.
- **Risk class**: collect-but-ignore / broken promise. Same family as
  `enable_equipment_exclusions`, whose flag comment calls that shape *"a live broken promise,
  rather than an unshipped feature"* — it was flipped ON in 2026-08-05 for exactly this reason.
- **What's wrong**: OI-89's Profile picker offers a `home_dumbbells` user **13 chips** —
  `pull-up bar`, `kettlebell`, `bench`, `barbell`, … — and ticking any of them does not change
  their generated plan. `equipment_owned` widens the pool only through
  `TrainingHistoryAnalyzer.resolveCapability`, which returns `null` for every tier above
  `bodyweight` (decision 1 deliberately scoped the hard floor there), and `queryV4` still filters
  on the `equipment_tier` STRING. A pull-up-bar row is tagged `[basic_gym, full_gym]`, so it stays
  excluded no matter what the user says they own.
  The user experience is worse than a no-op: `computePlanChanged` DOES include the field, so
  saving raises the "Reschedule Workouts?" prompt, the user accepts, and the regenerated plan is
  byte-identical.
  ⚠ It is not entirely inert — `effectiveEquipmentForSnapshot` answers at every tier, so the AI
  coach does know. Only exercise SELECTION ignores it.
- **Why it matters beyond the promise**: this is the built-in remedy for OI-89's own residual.
  `home_dumbbells` `vertical_pull` slots fall to attempt-3 **100% of the time** (323/323), because
  every compound vertical pull in the library needs `cables`, `pull-up bar`, `bench` or
  `machines` — that is physics, not a content gap, and no amount of authoring fixes it. A doorway
  pull-up bar is cheap and common, so "tell us you own one" is the right answer; it just does not
  work yet.
- **Two fixes, and they promise different things**:
  1. **Make capability authoritative at EVERY tier** — `equipment_owned` widens the pool
     regardless of `equipment_tier`. Fixes the promise AND the `vertical_pull` residual for users
     who own a bar, with no new exercises. Extends decision 1 beyond what OI-89's ×2 review
     scoped, so it needs its own review round.
  2. **Show the picker only at the bodyweight tier** — honest and minimal, but discards the
     feature's value at the tier that most needs it.
- **Blast radius estimate**: `account` for fix 2 (one widget predicate);
  **`platform`** for fix 1 (it changes what `queryV4` treats as authoritative for every user).
- **NOT shipped**: the picker is on branch `oi89-bodyweight-floor`, 14 commits unpushed, no APK.
  Fixing it before the merge costs nothing; after, it is a live broken promise.
- **Related**: OI-89 (this is its residual), `enable_equipment_exclusions` in
  `plan_engine_flags.dart` (the precedent for the class),
  `docs/plan-reviews/oi89-bodyweight-floor.md`.

---

## OI-118 — CLOSED, NOT A REPO ISSUE: I read a 14-day-old orphan `/tmp` file and formatted the date out of my own evidence (P3)

- **Status**: CLOSED (`verified_clean` — there is no defect in the repo to fix)
- **Closed**: 2026-08-13, same day as filed, after THREE successive corrections.

> ⚠️ **This entry was WRONG THREE TIMES, each layer found by a different mechanism.** It is kept —
> not deleted — because a board entry describing a bug that does not exist is worse than no entry
> (the standard `docs/audit/oi-mechanism.closure.yaml` sets), and because the progression is the
> most useful thing here.
>
> | # | What I claimed | What is true | Found by |
> |---|---|---|---|
> | 1 | "`safe_commit.sh` logs to a fixed `/tmp` path" | `:43` is `mktemp` w/ `$$` fallback; `cat` to stdout at `:50`, `rm -f` at `:82`. The literal string appears **0** times in every version in its history. | the B-pass |
> | 2 | "concurrent sessions collide on that path" | Nobody collided. `/tmp/safe_commit_run.log` mtime is **2026-07-30 10:51** — an orphan abandoned 14 days before I read it. | me, following up on the B-pass |
> | 3 | "its timestamp looked recent enough to be current" | It looked recent because **my own command discarded the date**: `ls -l --time-style=+%H:%M:%S` prints time-of-day only, so `10:51:04` read as this morning. | me, re-running with `--full-time` |
>
> **The root cause is layer 3 and it is mine, not the repo's.** I chose a view that threw away the
> one field capable of refuting my conclusion, then drew the conclusion — `feedback_green_check_
> input_set_width` in its purest form, with the narrowing done by a display flag rather than a
> filter. Sibling instances that week were measurements killed by controls; this one needed no
> control, only the default `ls` output.

- **Blocked on**: nothing. Nothing to do.
- **Verified**: 2026-08-13 — `ls -l --full-time /tmp/safe_commit_run.log` → `2026-07-30 10:51:04`,
  against `date` → `2026-08-13`. And `grep -rn "safe_commit_run" scripts/` → 0 matches, so nothing
  in the repo writes it at all.
- **Why it is not merely downgraded**: every proposed fix across all three drafts (embed slug/pid;
  write inside the worktree `.git`; document a redirect convention) targets a collision that
  `mktemp` structurally prevents and that did not occur. There is no change to make.
- **What survives, and where it went**: the real hazard is reading an orphan file at a plausible
  path and assuming provenance. That is a working-practice lesson, not a backlog item, and belongs
  in the memory feedback file for the verification class — recorded there rather than left here as
  a phantom issue.
- **Terminal state**: `verified_clean`.

<!-- Original entry text retained below for the record. -->

> ⚠️ **This entry was filed with a FALSE diagnosis and corrected the same day by its own B-pass.**
> The original text claimed "`safe_commit.sh` logs to a fixed `/tmp` path". That is wrong.
> `scripts/safe_commit.sh:43` is `LOG="$(mktemp 2>/dev/null || echo "/tmp/safe_commit_$$.log")"` —
> unique per invocation, with a PID-suffixed fallback — and `:50`/`:82` `cat` it to stdout then
> `rm -f` it. The literal string `safe_commit_run.log` appears **zero** times in that script in
> **every version in its history** (`git log -p --all -- scripts/safe_commit.sh | grep -c` → 0).
> The proposed fix (embed slug/pid in the filename) would have "fixed" a collision the code already
> prevents. **The script requires no change.** Correction retained rather than deleted, because the
> filing error is the more useful record — see Risk class.

- **Status**: OPEN
- **Blocked on**: nothing. It is a practice fix, not a code fix.
- **Verified**: 2026-08-13 (corrected). The OBSERVATION was real: reading `/tmp/safe_commit_run.log`
  for my own failing run returned a **different session's** commit (`e9683418`, branch
  `progress-map-consolidation`) with a plausibly-recent mtime. The CAUSE was not. Nothing in the
  repo writes that path — `grep -rn "safe_commit_run" scripts/` → 0 matches. It exists because
  agent sessions redirect `safe_commit.sh`'s stdout there ad hoc, and several independently chose
  the same obvious name.
- **Identified**: 2026-08-13.
- **Risk class**: misattribution, and the filing error demonstrates it better than the bug does. I
  read a file at a plausible path, assumed the tool wrote it, and filed a "Verified" board entry
  naming a mechanism I never checked against the source. That is
  `feedback_mistake_unverified_done_claims` — the most recurrent class in this repo — committed
  inside a batch whose own theme is signals that misreport. The near-miss was real: I began
  diagnosing 11 test failures from another branch's output and caught it only because the branch
  name at the bottom was not mine.
- **What's actually wrong**: nothing in the tooling. The hazard is a *convention* — any agent
  redirecting to a guessable shared `/tmp` name collides with every concurrent session, and the
  resulting file carries no owner marker.
- **Fix shape**: don't redirect to a hand-picked shared path. `safe_commit.sh` already `cat`s its
  log to stdout, so capture ITS output to a session-scoped file (the harness scratchpad dir) rather
  than inventing `/tmp/<toolname>_run.log`. Worth a line in the §4.3 wrapper docs.
- **Blast-radius estimate**: `feature` (documentation/practice; no script change).


## OI-150 — mergeCloudProgress resolves current_phase and current_week/phase_started_at independently, so a not-yet-pushed phase advance reverts the week+date and cements the mismatch (P2)

- **Status**: CLOSED (`closed_in_commit`)
- **Closed**: 2026-08-30 — fix `c2534257`, merged `0ca859b9`, all 7 CI jobs green. Diagnose `321062`. Coupled the phase delta as a post-pass in `mergeCloudProgress`, anchored the login plan-regen on the guarded Hive value, gated the profile derived-target recompute on `derivedTargetInputsChanged`, and routed progress+profile writes through `SyncQueue` with `sync_reliability_v1` flipped on.
- **Blocked on**: **nothing external** — a scoped change to `UserRepository.mergeCloudProgress`
  plus its behavioral tests. Filed rather than fixed in `profile-phase-fixes` because that batch
  ships three display/restore fixes to a different concept, and this is a data-integrity change
  to a `platform`-tier monotonic-merge function whose field list two prior OI-83 review rounds
  already got wrong once.
- **Verified**: 2026-08-30 — mechanism traced end-to-end in code (below). NOT reproduced on a live
  account, and see the retention caveat.

**The asymmetry.** `UserRepository.mergeCloudProgress` (`user_repository.dart:299-381`) resolves
each cloud field independently:

- `current_phase` is in `monotonicProgressFields` (`:235-239`) → **local-max-wins** (`:368-377`).
- `current_week` and `phase_started_at` are **not** in that list → **cloud-non-null-wins
  unconditionally** (`:312-314`).

**Why that combination bites.** `commitPhaseAdvance` (`pro_phase_advance.dart:304-350`) bumps all
three together locally, then pushes fire-and-forget via `unawaited(SyncService.instance
.syncProgressNow())` (`user_repository.dart:448`) — never awaited, as coding rule 1 requires. If
that push has not landed before the next launch (app closed right after a workout, a network
blip — ordinary offline-first usage, not a QA action), the next sign-in runs
`restoreLightweightAlways` (`sync_service.dart:1243`, the NON-empty-Hive branch taken by every
returning user, `:1222-1230`) → `_restoreUserProgress` → `mergeCloudProgress` against a stale
cloud row. Result: `current_phase` stays advanced, `current_week` and `phase_started_at` revert.
The merged map is then written straight back to Hive (`sync_profile.dart:783`), so local and cloud
now AGREE on the wrong shape and nothing flags it again.

That produces exactly the state behind diagnose `c9e4b7` / `b7f1c8`'s missing-Phase-I symptom:
`current_phase=2, current_week=8, phase_started_at` still the original date.

**Silent by construction.** `reportProgressDemotionsDeclined` only fires for MONOTONIC fields that
were declined. A non-monotonic field being overwritten from cloud emits nothing — there is no
telemetry to grep for, which is why `b7f1c8`'s investigation could neither confirm nor exclude it.

⚠ **Not confirmed on either affected account, and the evidence window cannot settle it.**
`client_errors` retains from 2026-08-01 only, and zero `progress_restore_demotion_declined` /
`phase_advance_conflict_skipped` rows exist for ANY account in that window. With just 2 accounts
ever reaching phase 2 in a pre-launch app, that is an absence of population, not evidence the
mechanism does not fire. Direct Postgres manipulation during past QA remains an equally live
hypothesis for these two specific accounts.

**Proposed fix (not yet reviewed):** couple the three fields — accept cloud's `current_week` /
`phase_started_at` only when cloud's `current_phase` is also `>=` local's, so a stale cloud row
cannot half-revert a local advance. Needs its own ×2 review: the OI-83 history is that this exact
field list was wrong twice (`longest_gap_days` was included when higher is WORSE for it, caught in
round 1), and the function carries a `disable_progress_restore_monotonic_merge` kill-switch that
any change must keep honouring.

**Related:** diagnose `b7f1c8` (which surfaced this, in plan-review round 2), diagnose `c9e4b7`
(the original display symptom), OI-83 (the monotonic-merge guard this extends), diagnose `d1f6b3`.


## OI-170 — `day_of_week` round-trips through the cloud as 1..7 where every reader expects 0..6, shifting every `D<n>` badge (P1)

- **Status**: CLOSED (2026-09-08, `regen-wave-alignment`) — diagnose `c4e8b2`
- **Blocked on**: none
- ⚠ **CLOSED BY BEING FOLDED IN, reversing this entry's own "not folded into the OI-166 batch" reasoning below.** Both stated reasons were wrong in the same direction. (1) The repair needs NO already-corrupt-cloud fixture: deriving from `scheduled_date` makes the transmitted value **unread**, so there is nothing to fixture. (2) "Different layer" did not hold either — the LOCAL half of the identical off-by-one was already being fixed in that batch, so filing this separately would have shipped one off-by-one fixed on one side and live on the other, which is precisely the writer/reader drift class the batch attacks. The `platform` tier note below is the one part that survived: folding it in DID raise the batch from `account` to `platform`, which pulled in a `feature_flag` requirement the batch initially missed and a B-pass caught
- **Shipped**: restore derives `dayOfWeekFromDate(scheduled_date)` (self-healing, no migration); push sends the stored value with the derivation only as fallback; canon given ONE definition in `lib/core/utils/date_utils.dart:50`. Kill-switch `disable_day_of_week_derive` (opt-OUT — the fix is live by default; default-OFF would have preserved the known-broken path). 13 assertions in `test/contracts/day_of_week_canon_writer_to_reader_test.dart`, mutation-proven on 3 legs (4/4/1 red)
- **Verified**: 2026-09-07 — canon is 0..6: `tool_dispatcher.dart:695` writes `destDate.weekday - 1` with the explicit comment `// 0=Mon..6=Sun`, `workout_schedule_read_service.dart:415` writes `d.weekday - 1`, and both readers assume it (`train_provider.dart:619` `(row['day_of_week'] as int?) ?? 0`; `:816` and `:622` compute `dayNumber = (week-1)*7 + day_of_week + 1`). Two writers emit 1..7: `sync/sync_workout.dart:1620` (`'day_of_week': parsedDate?.weekday ?? entry['day_of_week']`) and `hotel_workout_planner.dart:183` (`'day_of_week': d.weekday`). Cloud column is a bare `int`, no CHECK, no comment (`supabase/migrations/002_create_fitness_tables.sql:104`); **no Edge Function reads it** (`grep -rn "day_of_week" supabase/functions/` → 0, positive control `scheduled_workouts` → 5 files)
- **Identified**: 2026-09-07 · surfaced by round 4 of the OI-166 plan review (P1-4), while verifying a *different* claim about `hotel_workout_planner.dart`. Three earlier rounds and two versions of the regen inventory had read the same files and missed it
- **The mechanism, end to end**: the local write is correct (0..6) → the **push** at `:1620` discards it and re-derives 1..7 from the row's own date (`parsedDate` comes from `:1595`, so it is effectively never null and the `??` fallback never fires) → the **restore** at `:1977` writes `if (map['day_of_week'] != null) 'day_of_week': map['day_of_week']` **after** the `existingMap` spread, so the cloud's 1..7 OVERWRITES a correct local 0..6 → readers add 1 → every day number is one too high
- **User-visible symptom**: after any cloud round-trip (reinstall, new device, and the background restore that runs on most cold starts for returning users), Monday of week 1 renders **`D2`** and Sunday of week 1 renders **`D8`** inside a seven-day week. Rendered at `week_rows.dart:54` (`'D${day.dayNumber}'`), `day_card.dart:54` and `expandable_day_card.dart:196`. `preview_plan_provider.dart:117` also *matches* on `dayNumber`, so a shifted value silently falls through to its positional-index fallback at `:122`
- ⚠ **The PUSH is the wrong side, not the restore.** There is no server-side contract to honour — no constraint, no comment, no EF reader — so the app is the only consumer and 0..6 is its canon. The `??` ordering is also backwards: it prefers a re-derivation over the stored canonical value
- **Proposed repair, not yet reviewed**: (1) the restore DERIVES `day_of_week` from `scheduled_date` (`parsed.weekday - 1`) instead of trusting the transmitted value — it is a pure function of the date, so it never needed to round-trip, and deriving it **self-heals every already-corrupted cloud row with no migration**; (2) the push sends `entry['day_of_week']` rather than re-deriving. (1) alone is sufficient; (2) is correctness hygiene
- **Blast radius**: `sync/**` is `platform` (`docs/blast_radius.yaml:63`), which is why this is not folded into the `account`-tier OI-166 batch
- **The local half of the same off-by-one IS fixed in the OI-166 batch** — `hotel_workout_planner.dart:183` — because that file is a schedule-row implementation matched by that batch's new `check_single_schedule_row_builder.dart` gate. This issue owns only the cloud round-trip

## OI-171 — the deload lift writes the `current_plan` blob AFTER the fan-outs that would push it, so the lifted week 4 can sit un-pushed until an unrelated write (P2)

- **Status**: CLOSED (2026-09-08, `regen-wave-alignment`) — diagnose `b6d1f4`
- **Blocked on**: none
- **Shipped**: `unawaited(SyncService.instance.pushWorkoutPlanForSyncDomain())` immediately after the blob write — the narrow plan push, kept UNAWAITED exactly as the warning below demands, so cold-launch home navigation is not blocked. ⚠ It first shipped with **zero** regression coverage, self-disclosed in its own diagnose-doc as acceptable "fixture cost" — which is a §4.2 deferral wearing a confession. A B-pass caught it by DELETING the line and watching 60 tests across four suites stay green. Now pinned by a 3-assertion ordering group in `test/contracts/deload_eval_behavioral_test.dart` (`indexOf(push) > indexOf(blobWrite)`), mutation-proven 2 legs: MOVING the push above the blob write reddens exactly the ordering assertion (1), deleting it reddens 3
- **Verified**: 2026-09-07 — `_liftWeekFour` writes rows via `upsertScheduled` (`deload_evaluator.dart:207-223`), each of which fires `unawaited(SyncService.instance.syncWorkoutData())` (`workout_write_service.dart:566`); it then writes the blob at `deload_evaluator.dart:264` and fires only `unawaited(SyncService.instance.pushSnapshot())` at `:273`. `pushSnapshot` does **not** reach `_syncWorkoutPlan` — the only two call sites of that method are `weeklyFullSync()` (`sync_service.dart:1143` → `:1169`) and `pushWorkoutPlanForSyncDomain()` (`sync_workout.dart:2053-2057`, invoked from `sync_domains/workouts_sync_domain.dart:55`). `_syncWorkoutPlan` (`sync_workout.dart:1024-1057`) is what builds `plan_json` from the blob (`:1045-1056`)
- **Identified**: 2026-09-07 · round 5 of the OI-166 plan review (P2-9) flagged `deload_evaluator.dart:264` as the one blob writer not paired with `syncWorkoutData()`. ⚠ **Its stated conclusion — that the lifted blob "never reaches `plan_json`" — is WRONG and was corrected on verification**: the row writes' own fan-out does reach it. The real defect is narrower and is an ORDERING one
- **The actual gap**: the row fan-outs fire **before** the blob is written, so the `plan_json` they push carries the PRE-lift blob. Nothing after `:264` pushes the post-lift blob. It therefore reaches the cloud only on the next unrelated `syncWorkoutData()` (any later workout write) or the weekly `weeklyFullSync()`
- **Who is exposed**: a user whose week 4 deload is lifted and who then logs nothing before reinstalling or moving device. On restore, `_restoreWorkoutPlan` applies the stale blob and the phase-arc strip shows `deload` for a week whose rows say `working` — the rows-vs-blob disagreement Unit B shipped 2026-09-06 to eliminate, arriving through the sync layer instead of the writer
- ⚠ **Do NOT "fix" this by appending `syncWorkoutData()` at `:273`.** The comment at `:269-272` is deliberate: *"Durability — UNAWAITED (offline-first) … Awaiting here would block cold-launch home navigation (`runRolloverNow` is awaited before `context.go`)"*. The lift runs on the cold-launch rollover path. The fix must preserve that non-blocking property — most likely `unawaited(SyncService.instance.pushWorkoutPlanForSyncDomain())` after the blob write, which is the narrow push rather than the whole domain
- **Blast radius**: `lib/core/services/**` → `account` (`docs/blast_radius.yaml:326`); the fix did not touch `sync/**`. The BATCH that shipped it is `platform`, but for OI-170's sake, not this one's
- ~~**Not folded into the OI-166 batch**~~ — **superseded 2026-09-08: it WAS folded in.** The bullet read *"it is a defect in the deload lift's own durability sequencing, not in either regeneration path"*. That is still an accurate description of the defect and a poor reason to file it separately: it was one line, it was discovered while verifying an OI-166 review finding, and the batch was already re-testing the deload lift's dual write. §4.2 makes the same point structurally — a bug surfaced by a batch is fixed by that batch

## OI-226 — ai-proxy chat/tool-calling Gemini exhaustion paths have no reportGeminiExhaustion alert wiring

- **Status**: CLOSED (2026-09-21, `observation-batch-and-digest-redesign`, A5) — diagnose `f7a2c9`
- **Blocked on**: none
- **Shipped**: BOTH gaps this OI named. (1) `geminiChatWithTools` (`gemini.ts`) now attaches
  `{status, geminiMessage}` onto its total-exhaustion throw via `Object.assign` (the pre-existing
  thrown Error carried no structured field `reportGeminiExhaustion` could consume); `tool-loop.ts`'s
  `runToolLoop` hard-failure catch (`:300`) now calls `reportGeminiExhaustion` with the same
  `source="ai_proxy_gemini_exhausted"` the 3 nutrition sites use and `endpoint="chat"`. (2) The
  `prediction` handler's own single-shot `geminiChat()` call (`ai-proxy/index.ts`, originally cited
  below as `:692`, drifted to `:722` by this same batch's own A2b `retries: 2` insertions earlier in
  the file) never destructured `lastError` at all — now does, and its `!content` branch calls
  `reportGeminiExhaustion` with `endpoint="prediction"`. ai-proxy now has 5 total call sites (was 3).
  ⚠ **An earlier pass at this fix closed only (1) and nearly reported this OI closed while (2) was
  still open** — caught by re-reading this entry's own full body (specifically the "at least two
  more … call sites" sentence below) before writing the closure claim, not by any tooling. Mechanical
  gate `scripts/check_gemini_retry_and_telemetry_coverage.dart` covers client-side telemetry +
  `geminiChat` retries going forward; this server-side `reportGeminiExhaustion` wiring itself has no
  mechanical gate (scope decision, 5 call sites judged too small a surface to warrant one — see the
  diagnose-doc).
- **Verified**: 2026-09-21 — `grep -c "reportGeminiExhaustion(" supabase/functions/ai-proxy/index.ts`
  → 4 (3 pre-existing + `prediction`); `tool-loop.ts` has exactly 1 more. `deno check
  --node-modules-dir=none` clean on `gemini.ts`, `tool-loop.ts`, `ai-proxy/index.ts`. Both new sites
  mutation-proven (deleted each `reportGeminiExhaustion` call independently, confirmed exactly its
  own test reddened, reverted, confirmed green) — see the diagnose-doc's `mutation_proven` field for
  exact pass/fail counts.
- **Identified**: 2026-09-20 · filed via mint_oi.sh from branch `claude/food-logging-observations-126ab3`

The `food-logging-observations` batch (Tasks 9-10, commits `72a4aa7d`/`c84eb796`) wired
`reportGeminiExhaustion` at exactly the three `ai-proxy` call sites its own plan named —
`food_text_analysis` (`:443`), `scan_meal` (`:603`), `cart_auditor` (`:646`) — because that
plan was scoped to the nutrition/food-logging observations, not to ai-proxy as a whole.
Round-2 plan review (2026-09-20) correctly noted that ai-proxy has at least two more
`geminiChat`/`geminiChatWithTools` call sites with no equivalent wiring: the plain chat
path (`index.ts:692`, destructures `{ content, modelUsed, tokensUsed }` — no `lastError`)
and the 3-round tool-calling path (around `:1009`, `geminiChatWithTools`). A terminal Gemini
failure on either path currently degrades silently to the client with zero founder
visibility, the exact gap Task 9/10 closed for the nutrition endpoints.

**This is accepted as an explicit plan-scope boundary, not a defect in the delivered
work** — the plan's Task 10 brief names the three call sites verbatim in its Files section,
and extending coverage to the chat/tool-calling paths is a separate unit of work (the
`geminiChatWithTools` path has a materially different retry/round shape than the
single-shot `geminiChat` calls Task 9 instrumented). Filed here per §4.2 so the gap has a
tracked terminal state rather than living only in a round-2 review nobody re-reads.

**Fix direction (as filed — see Shipped above for what actually landed):** wire
`reportGeminiExhaustion` (or a `lastError`-carrying equivalent) at `index.ts:692` and inside
`geminiChatWithTools`'s exhaustion path, using the same `endpoint` discriminator pattern
(`"chat"` / `"chat_tool_call"`) Task 10 established for the three existing sites. (Shipped used
`endpoint="chat"` for the tool-calling path and added `endpoint="prediction"` for the
previously-unnamed-by-fix-direction second site.)

## OI-243 — Discipline v3 Phase 3: gates, memory-write-guard, hooks-check

- **Status**: CLOSED (2026-09-23, same session that filed it) — the title-only stub this OI
  was filed as ("Discipline v3 Phase 3: gates, memory-write-guard, hooks-check") describes
  exactly the work this very batch ships: `check_hive_first_pattern.dart` +
  `check_edge_function_scope.dart` (the two new report-mode AST gates), `memory_write_guard_hook.dart`
  + `memory_write_guard_lib.dart` (the memory write-guard), and the `check_hooks_installed.dart`
  (Gate 32 / OI-104) freshness-check fix. Confirmed via `git log -S "OI-243"` that the stub was
  introduced in this same session's own commit `aca0237a`, carried in from uncommitted
  pre-compaction state swept in by a broad `git add -A` — it was never a separately-scoped ask,
  it was this batch documenting itself mid-flight before the work was finished.
- **Blocked on**: none
- **Verified**: 2026-09-23 — re-read this session's own diff and file list against the stub's
  three named areas (gates / memory-write-guard / hooks-check); all three are present, tested,
  and mutation-proven (see `docs/audit/gate_test_ledger.yaml` entries for
  `check_hive_first_pattern.dart` and `check_edge_function_scope.dart`, and the memory
  write-guard's own test files).
- **Identified**: 2026-09-23 · filed via mint_oi.sh from branch `claude/supabase-outage-check-e79200`

## OI-230 — AI coach snapshot rank-promotion math is self-contradictory: _getNextRankFromLadder / _getEtaNextPromotion

- **Status**: CLOSED (2026-09-22, `oi-batching-strategy-e5e359`, Batch A) — diagnose `a8f3e2`
- **Blocked on**: none
- **Original filing** (ported verbatim from `claude/food-logging-observations-126ab3`, adopted here per root CLAUDE.md §7's OI allocator row):
  - **Verified**: 2026-09-21 — read both functions live this session, confirmed
    the mechanism below by tracing the code (the original founder-observed
    contradictory screenshot text itself was not preserved in writing from the
    earlier investigation and is not re-quoted here — the mechanism below is
    independently derived from the current source, not from that screenshot)
  - **Identified**: originally from founder APK screenshots (Phase 1, this
    session, exact date/wording not preserved) · filed 2026-09-21 via
    mint_oi.sh from branch `claude/food-logging-observations-126ab3`

Founder observed self-contradictory rank/promotion info in an AI coach reply
(exact wording not preserved in writing). Re-deriving the mechanism directly
from `lib/features/ai_coach/services/ai_snapshot_builder.dart` finds a
concrete, precisely-locatable defect that would produce exactly this shape
of contradiction:

`_getNextRankFromLadder()` (`:1400-1459`) computes a `remaining` map keyed by
whichever of `workouts` / `streak_days` / `weeks` / `deployments` the next
rank's gate actually requires (`kRankGates[next.code]`), and picks a
`binding_constraint` — the requirement with the MAX remaining value (`:1430,
1442-1445`). So `binding_constraint` can legitimately be `'weeks'`,
`'streak_days'`, or `'deployments'` — NOT `'workouts'` — whenever the user
has already satisfied the workout count but not the other gate(s).

`_getEtaNextPromotion()` (`:1585-1619`) calls `_getNextRankFromLadder()` and
then reads **only** `remaining['workouts']` (`:1590`) to decide the ETA.
If `remainingWorkouts == 0`, it unconditionally returns `{days: 0, date:
<today>}` for BOTH `at_current_cadence` and `at_plan_cadence` (`:1592-1597`)
— i.e. "promotion happens today" — **regardless of whether
`remaining['streak_days']`, `remaining['weeks']`, or
`remaining['deployments']` are still nonzero.** Even in the non-zero branch
(`:1604-1607`), the day/week cadence math is computed purely from
`remainingWorkouts` and never references the other three keys at all.

**Net effect:** any user whose binding constraint is weeks/streak/deployments
rather than workouts gets a snapshot where `next_rank.binding_constraint`
correctly names the real bottleneck (e.g. `"weeks"`, with
`next_rank.remaining.weeks: 3`), while `eta_next_promotion` simultaneously
claims `{days: 0, date: today}` — because it only ever looked at
`remaining.workouts`, which happened to already be 0. The Captain, fed both
fields in the same snapshot, has no way to reconcile "3 weeks still needed"
against "promotion today" — because the snapshot itself contains both, and
they disagree.

**Fix direction (as filed):** `_getEtaNextPromotion()` must compute ETA from
the ACTUAL `binding_constraint` `_getNextRankFromLadder()` selected, not
hardcode `workouts`. For a `weeks`-bound or `streak_days`-bound promotion,
the "0 days" short-circuit is simply wrong — a weeks-gate can only be
satisfied by calendar time passing, and a streak-gate needs the streak
itself extended, neither of which `remainingWorkouts == 0` says anything
about. Needs a per-constraint-type ETA formula, or at minimum an honest
"cannot estimate" response when the binding constraint isn't workouts,
rather than a false "today."

**Shipped:** `_getEtaNextPromotion()` rewritten to branch on the real
`binding_constraint`: `weeks` gets a deterministic calendar-based answer
(cadence-independent); `streak_days`/`deployments` return an honest "cannot
estimate" (`{days: null, date: null}`) rather than a fabricated date, since
neither is reliably forecastable from a cadence figure; a rank whose real
gate is `completionRateMinimum` (officer/MCPO track — not modeled in
`remaining` at all) also gets the honest-unknown shape regardless of what
`binding_constraint` naively resolves to, avoiding a confidently-wrong
number. Additionally found and fixed in the same function:
`remaining['streak_days']`/`remaining['deployments']` never computed a real
`current` value (hardcoded 0), so `remaining['streak_days']` always showed
the FULL requirement no matter the user's actual streak — fixed for streak
(`WorkoutRepository.instance.currentStreak()`, a cheap sync local read);
deployments intentionally left as-is, matching `RankService.getNextRank()`'s
own documented tradeoff (`rank_service.dart:439-444` — an accurate count
needs a network call). The completion-rate-gate modeling gap is filed
separately as OI-240 (not fixed here — a materially different, larger unit
of work: a new requirement type + an adherence-dependent ETA semantic).
**Regression tests**: `test/ai_coach/snapshot_keys_test.dart`
(`eta_next_promotion` + `next_rank` groups, 4 new/rewritten cases),
mutation-proven (5 tests reddened against the pre-fix code, 0 false
positives across the other 43 tests in the file).
**Closes**: diagnose-doc `docs/diagnoses/2026-09-22-rank-eta-binding-constraint-blind-a8f3e2.md`.

## OI-232 — AI coach chat scrolls to top on every switch between in-app chat and Telegram channel

- **Status**: CLOSED (2026-09-22, `oi-batching-strategy-e5e359`, Batch A) — diagnose `c1b9d4`
- **Blocked on**: none
- **Original filing** (ported verbatim from `claude/food-logging-observations-126ab3`, adopted here per root CLAUDE.md §7's OI allocator row):
  - **Verified**: 2026-09-21 — founder reported live; mechanism re-derived from
    source this session (not yet fixed or regression-tested)
  - **Identified**: 2026-09-21 · filed via mint_oi.sh from branch `claude/food-logging-observations-126ab3`

Founder: switching to Telegram then back to in-app chat scrolls the chat to
the top (oldest message), requiring a manual re-scroll down every time.

**Mechanism**, traced in `lib/features/ai_coach/screens/ai_coach/screen.dart`:
`channel == 'in_app' ? _buildChatArea(messages, isSending) :
_buildTelegramView(telegramConnected)` (`:447-449`) means the chat's
scrollable widget tree is entirely REMOVED from the tree when switching to
Telegram and rebuilt fresh when switching back — Flutter does not preserve a
`ScrollController`'s offset across that kind of unmount/remount (no
`PageStorageKey`/keep-alive is used here).

The one thing that WOULD re-scroll it to the bottom on remount,
`_jumpToBottom()` (`:275-281`, jumps to `maxScrollExtent`, guarded by
`_scrollController.hasClients`), is only ever invoked from ONE call site
(`:423-426`):
```
if (!_initialScrollDone && messages.isNotEmpty) {
  _initialScrollDone = true;
  _jumpToBottom();
}
```
`_initialScrollDone` (`:159`, declared once per `_AiCoachScreenState`) is a
**one-shot flag for the screen's entire lifetime** — it was added
specifically to fix first-paint landing position (comment at `:416-422`,
`closes-diagnose: 2026-05-10-coach-scroll-init`, APK Test #15 / Bug E) and
was never intended to fire more than once. Because `_AiCoachScreenState`
itself is NOT recreated when `channel` changes (only the conditional child
widget swaps), `_initialScrollDone` is already `true` well before the first
channel switch — so the guard's condition never re-fires, `_jumpToBottom()`
never runs again, and the freshly-remounted chat ListView is left at
whatever its own default initial position is (the top).

**Fix direction (as filed):** re-scroll to bottom on every remount of the
chat area, not just the screen's first paint — e.g. call `_jumpToBottom()`
whenever `channel` transitions TO `'in_app'`, or give the chat
`ListView`/`CustomScrollView` a `PageStorageKey`/`AutomaticKeepAliveClientMixin`.
The existing one-shot `_initialScrollDone` guard should stay for its
original first-paint purpose.

**Shipped:** implemented exactly the recommended `ref.listen(channelProvider,
...)` trigger — fires `_jumpToBottom()` only on the transition INTO
`'in_app'` (`previous != 'in_app' && next == 'in_app'`), added alongside the
existing `ref.listen` calls in `build()`, without touching the pre-existing
one-shot `_initialScrollDone` gate.
**Regression test**: `test/ai_coach/initial_scroll_to_bottom_test.dart` (new
case, source-grep — matches this file's own established convention for this
exact screen), mutation-proven (reverting the fix reddens exactly this one
new test, the pre-existing 4 stay green).
**Closes**: diagnose-doc `docs/diagnoses/2026-09-22-coach-scroll-channel-switch-c1b9d4.md`.

## OI-238 — 5 Gemini-calling Edge Functions have no server-side reportGeminiExhaustion telemetry (weekly-report, ai-media-proxy, assess-body-composition, daily-snapshot, rolling-context)

- **Status**: CLOSED (2026-09-22, `oi-batching-strategy` Batch C) — diagnose `b6e3a8`
- **Blocked on**: none
- **Shipped**: all 5 named call sites. Each function's `geminiChat()` call now destructures
  `lastError` and its total-exhaustion branch calls `reportGeminiExhaustion`. Dedup source split
  by traffic shape rather than reused uniformly: the 4 LIVE user-invoked sites
  (`weekly-report` `:573`, `ai-media-proxy` `:941`, `assess-body-composition` `:178`,
  `daily-snapshot`'s `extractCoachingNotes` `:167`) share the SAME `"ai_proxy_gemini_exhausted"`
  source ai-proxy/tool-loop.ts already use, each with a distinct `endpoint` tag; `rolling-context`'s
  `summarizeMessages` (`:127`) — the sole cron-dispatched site among the 5, looping over every user
  with >50 stored messages in one nightly run — deliberately gets its OWN source
  (`"rolling_context_gemini_exhausted"`) so a bad-run failure burst can't suppress a same-day
  live-traffic alert. `rolling-context/index.ts`'s `summarizeMessages` also gained a new
  `supabase: SupabaseClient` parameter (it previously received none), threaded through from the
  per-user loop's own `supabaseClient` at its call site. Same `DISABLE_GEMINI_FAILURE_ALERT`
  kill-switch covers all 10 call sites now (5 from OI-226, 5 from this fix). No mechanical gate for
  server-side wiring — same scope decision OI-226 already made, unchanged by this fix (10 call
  sites across 6 functions still judged too small a surface).
- **Verified**: 2026-09-22 — `grep -n "geminiChat\|reportGeminiExhaustion" supabase/functions/{weekly-report,ai-media-proxy,assess-body-composition,daily-snapshot,rolling-context}/index.ts`
  confirmed all 5 destructure `lastError` and call `reportGeminiExhaustion` exactly once each.
  `deno check --node-modules-dir=none` clean on all 5 `index.ts` files. `deno test --no-check
  --allow-all --node-modules-dir=none` across all 5 functions: 44/44 passed. Each of the 5
  new/extended wiring sites mutation-proven independently (deleted each `reportGeminiExhaustion`
  call block in turn, confirmed exactly its own test reddened while every other test in that
  file's suite stayed green, reverted, confirmed green again) — see the diagnose-doc's
  `mutation_proven` field for exact pass/fail counts per site.
- **Identified**: 2026-09-22 · filed via mint_oi.sh from branch `claude/strange-merkle-c2d0b9`

Found by the self-triggered Hermes pass on `observation-batch-and-digest-redesign`
(`docs/diagnoses/2026-09-21-ai-failure-telemetry-gap-oi226-f7a2c9.md`'s own fix wired
`reportGeminiExhaustion` into `ai-proxy`'s 4 internal `type` handlers plus `tool-loop.ts`'s
chat/tool-calling path — 5 call sites total, all inside ONE function, `ai-proxy`). This was a
DIFFERENT, wider gap: per `supabase/functions/CLAUDE.md`'s own AI Architecture section, 6
functions call Gemini in total, and the other 5 — `weekly-report`, `ai-media-proxy`,
`assess-body-composition`, `daily-snapshot`, `rolling-context` — each called `geminiChat`
directly with NO server-side exhaustion alert of any kind. A total Gemini failure in any of these
5 was invisible to the founder until a user complained (or, for `rolling-context`, silently
produced zero nightly summaries with no page at all). Explicitly out of scope for OI-226 — that
OI's own filed text named only ai-proxy's two previously-uncovered call sites, not this wider
surface; scope-creeping that batch to cover 5 more functions was rejected in favour of tracking
it here.

**Fix direction (as filed):** wire `reportGeminiExhaustion` (or a function-appropriate variant —
some of these are user-invoked, not cron, so the `endpoint`/dedup semantics may need adjustment)
into each of the 5 call sites' failure path, matching the pattern `ai-proxy`/`tool-loop.ts`
already establish. Shipped exactly this — the dedup-source split (shared for the 4 live sites,
separate for the one cron site) IS the "adjustment" the filed text anticipated.

**Closes**: diagnose-doc `docs/diagnoses/2026-09-22-gemini-exhaustion-telemetry-oi238-b6e3a8.md`.

## OI-104 — `check_hooks_installed.dart` detects hook PRESENCE, not staleness; installed hooks were 12 days behind their sources (P2)

- **Status**: CLOSED (2026-09-23, discipline-v3-phase3 batch) — commit `aca0237a` cited
  `closes-oi: OI-104` in its own trailer while this entry stayed marked "ADDRESSED, not CLOSED,"
  a self-contradiction only caught later by `check_closes_oi_performed.dart` (a gate that landed
  on `main` from a separate concurrent session while this branch was in flight). Since that
  commit is already merged and immutable, closing here for real rather than leaving the citation
  dangling. On the merits: the entry's own title names the defect as "detects PRESENCE, not
  staleness" — that is fixed (`check_hooks_installed.dart` / Gate 32 now does full-content
  comparison, not header-line-anchor matching), and the recurrence this entry documents (a hook
  script edit going silently inert) cannot happen again. The one open question the "ADDRESSED"
  note raised — escalating the check from WARN to a hard FAIL — was evaluated and INTENTIONALLY
  REJECTED, not deferred: `setup-hooks.sh` installs into the git dir COMMON to every worktree
  (§4.13), so hard-failing would block every worktree's next commit the instant any hook script
  changes anywhere, until someone re-runs the installer once from anywhere — a worse failure mode
  than the false-negative this OI was filed to fix. WARN is the correct terminal state for this
  architecture, not a placeholder for future hardening.
- **Blocked on**: none.
- **Verified**: 2026-09-23 — re-read `scripts/check_hooks_installed.dart`'s current
  full-content-comparison logic and `test/scripts/check_hooks_installed_e2e_test.dart`'s
  BODY-only-edit-detection test (mutation-proven: reverting to the old anchor-only logic reddens
  it).
- **Identified**: 2026-08-11 · ×2 plan review of `safe-push-verifier`. Recurred 2026-08-20.
- **Risk class**: silent-inert-gate — the highest-consequence shape, because everything downstream
  looks green.
- **What was wrong**: `scripts/setup-hooks.sh:45` installs by `cp`, not symlink, so `.git/hooks/*`
  drifts from `scripts/*.sh` the moment either changes, and the old `check_hooks_installed.dart`
  check only looked for the STRING `flutter analyze` anywhere in the installed file — any file
  containing that string passed, so an edit to a hook script was inert until someone remembered to
  re-run the installer, and the gate that existed to catch that said green throughout both the
  2026-08-11 and 2026-08-20 recurrences.
- **Closes**: `aca0237a` (fix), this closure entry (board reconciliation).

## OI-254 — alert_client_errors_spike cnt metric still counts benign event-coded _null breadcrumbs the users/server_events arms now exclude

- **Status**: CLOSED (2026-09-27, `ops-alerting-b2a2b` batch) — the client-side rename this
  entry's own "Fix shape" called for landed as Fix 2 of that batch
  (`subscription_refresh_query_returned_null` → `subscription_refresh_no_active_row`,
  `lib/core/services/subscription_service.dart:906`), and the "Audit the other ~24 call-sites"
  instruction below was also carried out: every op_type string in `lib/` matching migration 087's
  failure-shaped reinclusion regex `(fail|error|crash|fallback|unknown|exception|timeout|denied|
  _null)` was swept (`grep -rnoE "['\"][a-zA-Z0-9_]*['\"]" lib/` piped through the regex, plus a
  manual review of every hit), turning up 6 other matches — `restoring_destination_unknown`,
  `restoring_continue_still_unknown`, `sync_completed_at_fallback`,
  `guarded_box_auto_open_fallback`, `sync_skipped_null_natural_key`,
  `restore_users_row_null_via_singlecall` — each spot-verified to carry an explicit, pre-existing
  code comment establishing it as a deliberate rare-event-surfacing signal, not an accidental
  benign-state `_null` naming collision like this OI's own case. Zero further renames needed.
  Per the entry's own reasoning, once the client-side name no longer matches the regex, "the
  regex correctly stops matching" — no SQL change to migration 147's `cnt` metric was made or is
  needed, so the SQL-side asymmetry this entry originally reported is closed by removing its one
  cause, not by widening the SQL guard (which would have undone 087/f0b9d3's own P0 fix, per
  this entry's "Why not fixed in 147 directly" reasoning below).
- **Blocked on**: none.
- **Verified**: 2026-09-27 — `test/contracts/oi254_subscription_refresh_op_type_rename_test.dart`
  (5 tests, green) pins the rename and that the new name does not match the regex; live volume
  this removes from `cnt`'s matched set (28 occurrences/36 days) reconfirmed against migration
  147's own diagnose-doc (`d2c9f4`) impact_analysis.
- **Identified**: 2026-09-27 · filed via mint_oi.sh from branch `ops-alerting-b2a2a`
- **Problem**: migration 147 (diagnose `d2c9f4`) added an `error_code NOT IN
  ('event','info')` guard to the NEW `users` and `server_events` breadth arms,
  citing the routine `event`-coded `subscription_refresh_query_returned_null`
  breadcrumb (`lib/core/services/subscription_service.dart:911-912`) as the
  reason. The PRIMARY `cnt` metric — the one the threshold (40/100/200)
  actually gates on, and the metric this whole migration exists to fix — has
  no equivalent guard, because it inherits the outer breadcrumb-reinclusion
  regex `(fail|error|crash|fallback|unknown|exception|timeout|denied|_null)`
  from migration 087 (diagnose `f0b9d3`), which matches this breadcrumb's
  `_null` suffix even though its `error_code='event'`. Found by the
  self-triggered B-pass (`docs/reviews/46c9b9ff3bde-review.md`, Finding 1),
  verified live: this exact breadcrumb fires 28 times over 36 days (41 total
  across every event/info-coded op_type matching the same regex); currently
  NON-MATERIAL (`max(cnt)` over the same window is 24, well under the 40
  floor).
- **Why not fixed in 147 directly**: two of three SQL-only fixes were
  evaluated and rejected. (a) Adding the same `error_code NOT IN` guard to
  `cnt` would UNDO 087/f0b9d3's own P0 fix — that guard exists specifically
  to catch genuine failures the client mislabels `error_code='event'`, and
  narrowing `cnt` back to exception-shaped-only reopens that exact blind
  spot. (b) A literal/name-based exclusion for just this one op_type is the
  "transient denylist" f0b9d3's own diagnose doc already evaluated and
  rejected, because the SAME client-side mislabeling pattern recurs across
  ~25 call-sites under different op_type strings — patching one name here
  is whack-a-mole, not a fix. The actual root cause is CLIENT-SIDE: the
  `_null` suffix on an op_type is supposed to signal "a query that should
  have returned data returned null unexpectedly" (a bug), but this call site
  uses `_null` for an EXPECTED, benign state transition ("no active
  subscription row" is a normal outcome, not a bug) — a pure-SQL cron
  migration cannot distinguish "benign business _null" from "buggy _null" by
  regex alone.
- **Fix shape**: rename this call site's `op_type` on the client (e.g. to
  something that does not match the failure-reinclusion regex, or introduce
  a distinct "expected state transition" telemetry category the regex
  explicitly excludes) — this is a `lib/` change, naturally in scope for
  B2a-2b (client telemetry, the next unit in this same batch) since that
  unit already touches `ErrorTelemetry`/offline-signature semantics on the
  client side. Audit the other ~24 call-sites f0b9d3 already identified for
  the same class while there. Once fixed client-side, no SQL change is
  needed here at all — the regex correctly stops matching.
- **Class**: a shared classification regex (the breadcrumb-reinclusion
  pattern) applied asymmetrically across three derived metrics computed from
  the SAME filtered rowset, where narrowing the metric is worse than leaving
  the asymmetry, and the real fix lives one layer up (client) from where the
  finding surfaced (SQL migration).
- **Source**: B-pass finding 1, `docs/reviews/46c9b9ff3bde-review.md`; diagnose
  `d2c9f4` (147); diagnose `f0b9d3` (087, the original rejected-denylist
  precedent this finding extends).
- **Closes**: `docs/diagnoses/2026-09-27-sync-telemetry-dual-write-oi254-offline-signature-f7b2c9.md`
  (fix), this closure entry (board reconciliation).

## OI-255 — Migration numbering has no collision-proof allocator -- two branches both minted 145 AND 146

- **Status**: CLOSED (2026-09-28, `gate14-migration-collision` batch) — implemented this entry's
  own fix-shape option (b): Gate 14 (`scripts/check_migrations_applied.dart`) now hard-fails on
  two `.sql` files sharing an exact bare numeric prefix, naming both, via a new
  `scripts/migration_collision_lib.dart`. The two ALREADY-APPLIED collisions this entry documents
  (145 and 146) are grandfathered by name in the check — permanently, since both pairs are
  immutable once applied — with an explicit comment forbidding future additions to that list.
  Option (a), a `mint_oi.sh`-style migration-number allocator (reserving a ref before drafting a
  new migration file), was considered and explicitly NOT implemented — founder chose option (b)
  alone for now as sufficient practical prevention at a fraction of the engineering cost; it
  remains a legitimate future enhancement, not a deferral of this entry's own ask (the ask was "a
  fix shape (a) and/or (b)", and (b) alone satisfies it). The underlying historical fact this
  entry documents — that migrations 145 and 146 were each independently claimed twice — is
  permanently true and cannot be undone; this closure is about the PREVENTION mechanism, not about
  retroactively resolving four already-live, immutable files.
- **Blocked on**: none.
- **Verified**: 2026-09-28 — `test/scripts/migration_collision_lib_test.dart` (7 tests) +
  `test/scripts/check_migrations_applied_collision_e2e_test.dart` (3 tests spawning the real gate
  binary against a throwaway repo), all green. Mutation-proven: neutering the detection reddened
  4/10 tests, neutering the grandfather exclusion reddened 2/10 — both mutations confirmed applied
  and compiling, both reddened for the correct assertion-failure reason (not a compile error or a
  swallowed exception). The real 145/146 quadruple was reproduced in the e2e suite and confirmed
  to still pass Gate 14 (must not start failing every future commit); a NEW, non-grandfathered
  collision (two files both prefixed "148") was reproduced and confirmed to fail it, naming both
  files, closing the exact blind spot this entry's own "Impact" section named
  (`appliedMigrations.any((a) => a.startsWith(prefix) || ...)` satisfying both colliding files'
  ledger check independently).
- **Identified**: 2026-09-27 · filed via mint_oi.sh from branch `template-stable-identity`
- **Problem, Root cause, Impact**: see this entry's own body, preserved verbatim below — none of it
  changed by this closure; only the fix-shape section is superseded by "Fix implemented" below.

Symptom: `supabase/migrations/` now holds FOUR files across two colliding number prefixes, not one
as first filed (corrected during the merge to `main` — the merge conflict in
`backups/applied_migrations.json` exposed a second collision at 145 that a single-number
investigation had missed): `145_alert_sql_job_failures.sql` / `146_alert_cron_job_silent.sql`
(main, OI-178/ops-alerting-b2a batch, applied live 2026-09-26/27) and
`145_workout_templates_stable_delete.sql` / `146_workout_templates_delete_trigger_insert_path.sql`
(this branch, OI-252, applied live 2026-09-27T06:44:46+05:30 and 2026-09-27T10:22:49+05:30). All
four have their own `"migration"` entry in `backups/applied_migrations.json` (main's two, then this
branch's two, in that chronological order after the merge). Found when pulling `origin/main` into
the primary worktree immediately before merging `template-stable-identity` — the two branches
diverged from `main` before either side's migrations existed on the other, and each independently
picked "145" then "146" as the next free number at draft time, in the same order, coincidentally.

Root cause: migration numbers are chosen by hand from whatever `ls supabase/migrations/` shows the
drafting branch at draft time — there is no reservation mechanism analogous to `mint_oi.sh`'s
`refs/heads/oi/N` compare-and-swap for OI numbers (§7 pointer table, OI allocator row). Two
branches developing in parallel off diverging `main` states have no way to see each other's
in-flight migration numbers.

Impact, checked rather than assumed: **no functional collision** — all four migrations touch
entirely disjoint database objects (a `workout_templates` trigger function + soft-delete column vs.
two new pg_cron alert jobs + their functions), all four applied successfully and independently.
**Gate 14 (`scripts/check_migrations_applied.dart`) does not detect the ambiguity**: its
"unapplied" check matches by bare numeric prefix via `appliedMigrations.any((a) =>
a.startsWith(prefix) || ...)` (`check_migrations_applied.dart:97-101`), so both files under each
colliding number independently satisfy the same ledger entry and the gate reports PASS for all
four. The break is the implicit "one number names exactly one migration" invariant relied on for
human navigability, `docs/naming_conventions.md`-style citation, and any future tooling that
assumes strict 1:1 sequential numbering.

Historical note (fix implemented 2026-09-28, superseding the paragraph below): **all four files
remain immutable once applied** (same principle
`docs/diagnoses/2026-09-21-hermes-pass-migration-138-139-fixes-h1a2b3.md` and this file's own
common-pitfalls table state for migration 138/139) — renaming any of them post-apply would
misrepresent what actually ran and would invalidate cross-references already pushed on both
branches (diagnose-docs, commit messages, `backups/applied_migrations.json` `"migration"` values,
OI-board prose). Fix shape (as originally filed, not designed): (a) a migration-number allocator
mirroring `mint_oi.sh` — reserve a ref before drafting a new migration file so a second branch
drafting in parallel sees the reservation on its next fetch — and/or (b) widen Gate 14 to hard-fail
on two `.sql` files sharing an EXACT bare numeric prefix (distinct from today's loose "is this
number present in the ledger at all" check), so a future collision is caught at commit/push time
instead of only by a human noticing during a `git pull` before a merge. **Fix implemented:** option
(b), via `scripts/migration_collision_lib.dart` — see Status above.
- **Class**: a manual, unreserved numbering scheme with no cross-branch visibility, structurally
  identical to the class `mint_oi.sh` was built to close for OI numbers — but for migration
  numbers, which (unlike OI numbers) become permanently immutable the moment they are applied
  live, so a collision here can never be un-collided, only prevented from a third recurrence.
- **Source**: filed via `mint_oi.sh` from `template-stable-identity`, 2026-09-27; closed via
  `docs/diagnoses/2026-09-28-gate14-migration-number-collision-detection-d5f1b8.md`.
- **Closes**: `docs/diagnoses/2026-09-28-gate14-migration-number-collision-detection-d5f1b8.md`
  (fix), this closure entry (board reconciliation).

## OI-258 — backups/applied_migrations.json missing entries for live-applied migrations 147 and two colliding 145/146 numbers across diverged main branches

- **Status**: CLOSED (2026-09-28, board reconciliation — no new code) — both findings this entry
  documents are already resolved on `main`, as a side effect of subsequent, unrelated work landing
  after this entry was filed; nothing was left to fix.
  1. **The "missing 147 entry" finding was never true on `main`.** It was true only on the
     divergent branch (`single-owner-a2b`) this entry was filed from, which had branched before
     commit `984d9c51` (`fix(alerts): rewrite alert_client_errors_spike...`) landed — and that
     commit added the migration-147 ledger entry in the SAME commit that applied it, per §4.5, as
     it should. When `single-owner-a2b` was later merged into `main` (`8ff6c1f1`), the two
     histories reconciled and the ledger came out complete. No standalone hygiene commit was ever
     required.
  2. **The 145/146 collision bookkeeping is also already complete**, but via the sibling entry
     **OI-255** (filed the same day, closed 2026-09-28) rather than via this entry's own suggested
     fix. OI-255 hard-codes the two colliding, already-applied migration numbers into Gate 14's
     permanent grandfather list (`scripts/migration_collision_lib.dart:26`,
     `grandfatheredMigrationCollisionPrefixes = {'145', '146'}`), which both documents the
     collision durably and makes a FUTURE recurrence of this class fail the commit by naming both
     files. **This entry's own suggested resolution — "document the collision inline in each of
     the four files' headers" — was correctly NOT done.** `supabase/migrations/CLAUDE.md:72-96`
     is explicit that an applied migration is immutable including its comments (a comment edit
     changes the file's hash while the ledger still records the old one, silently falsifying the
     audit trail — this happened once already, migration 127). The immutability rule's own
     prescribed alternative — "the correction goes in the diagnose-doc, and — if it is a durable
     trap — a row in root CLAUDE.md §4.9" — is exactly the shape OI-255's grandfather list takes.
- **Blocked on**: none.
- **Verified**: 2026-09-28 — `backups/applied_migrations.json` on `main` (HEAD `e75d630d` at
  verification time) holds complete entries for migration 145 (both slugs
  `alert_sql_job_failures` / `workout_templates_stable_delete`), 146 (both slugs
  `alert_cron_job_silent` / `workout_templates_delete_trigger_insert_path`), 147
  (`alert_client_errors_spike_breadth`), and 148. `sha256sum` recomputed against the actual files
  on disk for all five 145/146/147 files and compared byte-for-byte against the ledger's `hash`
  field — all five match exactly, confirming no file was edited to "fix" this (which would have
  been the wrong fix per the immutability rule above). `dart run scripts/check_migrations_applied.dart`
  (Gate 14) passes clean: `[Gate 14] PASS — all local migrations appear in the applied snapshot
  (156 applied)`, with the collision check (`findMigrationPrefixCollisions`) reporting no
  new, non-grandfathered collisions.
- **Identified**: 2026-09-27 · filed via mint_oi.sh from branch `single-owner-a2b`, discovered
  while investigating `test/contracts/applied_migrations_parity_test.dart`'s failure ahead of
  migration 148's own ledger entry. Original Problem/Root cause/Impact preserved verbatim below —
  none of it changed by this closure; only the "Fix, when picked up" section is superseded by
  "Status" above.
- **Note**: this entry's own "Consider whether `mint_oi.sh`'s allocator pattern... should be
  extended to migration numbers too" bullet is picked up independently by **OI-263**
  ("Migration-number allocator: reserve migration numbers server-side (mint_oi.sh pattern)"),
  filed 2026-09-28 from a separate concurrent branch (`day-swapper-sync-load`, not yet merged to
  `main` at the time of this closure) — not opened or actioned by this closure, noted only for
  cross-reference.

**Two independent findings, both real, both live on `dedsavbjuwgarrhphgnl`:**

1. **Migration 147 (`147_alert_client_errors_spike_breadth.sql`, commit `984d9c51`, diagnose `d2c9f4`,
   batch `ops-alerting-b2a2a`) was applied live (cloud `list_migrations` shows version
   `20260927094123`, name `alert_client_errors_spike_breadth`) but `backups/applied_migrations.json`
   has NO `"migration": "147"` entry** — violates CLAUDE.md §4.5 ("Migration apply paired with
   `backups/applied_migrations.json` update in same commit"). Confirmed via
   `python3 -c "... '147' in versions"` → `False` against the file on `main` (HEAD `00ae3e46` /
   `d8832af8` on `origin/main`). This branch (`single-owner-a2b`) does not even have the 147 file
   in its own tree yet (branched before it landed), so it cannot be fixed from here without pulling
   unrelated work into an unrelated feature branch — needs its own small commit directly against
   `main`'s current tip, in a fresh worktree, never in the shared primary worktree per §4.13.

2. **`main` and `origin/main` used migration numbers `145` and `146` for TWO DIFFERENT PAIRS of
   migrations, and BOTH pairs are already live-applied to the SAME prod database:**
   - This branch's lineage: `145_alert_sql_job_failures.sql` / `146_alert_cron_job_silent.sql`
     (ledger entries present, `cloud_version` `20260926183009` / `20260926183056`).
   - `origin/main`'s lineage (12 commits ahead of local `main` at discovery time, presumably a
     different concurrent session's branch, since `avya-c4` showed `busy` in `ListAgents` at the
     time): `145_workout_templates_stable_delete.sql` /
     `146_workout_templates_delete_trigger_insert_path.sql`, confirmed live via `list_migrations`
     (`cloud_version` `20260927011446` / `20260927045029` — LATER than this branch's 145/146, so
     they landed on cloud AFTER this branch's own 145/146 were already applied).
   Both pairs are immutable (already applied — supabase/migrations/CLAUDE.md forbids editing an
   applied migration file, and a rename is the same class of risk even though it wouldn't change
   the file's hash). This is the exact "migration numbering coordination risk" already flagged as
   a residual/hypothetical risk in `docs/diagnoses/2026-09-27-coach-extraction-locked-fields-writer-drift-a2b2f1.md`'s
   own numbering-risk section for migration 148 — it just materialized for real at 145/146 instead,
   from a totally different pair of branches, before 148 was even drafted. The earlier mitigation
   (`ls`-checking each branch's HIGHEST migration number before picking one) is insufficient: both
   branches' highest number matched (147) at check time, which hid that two MIDDLE numbers (145,
   146) had already silently diverged and both gone live. A number-uniqueness check needs to diff
   the actual FILE SET per number across branches, not just compare the max.
   No schema-object collision is expected (the two migrations touch entirely disjoint tables/
   functions — `workout_templates` vs `alerts`/`cron.job`), so this is a bookkeeping/numbering
   problem, not a data-corruption one. Nothing needs reverting.

**Third finding, ALREADY FIXED (single-owner-a2b-2's own commit, same investigation):**
`backups/live_schema_columns.json` (Gate: `scripts/check_schema_column_refs.dart`) was ALSO
stale — `workout_templates` gained a `deleted_at` column via the 145/146 collision pair above,
but the snapshot file was never regenerated for it (same "regen in the same commit" rule the
147-ledger gap violated, different file). Found by diffing a full live
`information_schema.columns` dump against the snapshot file table-by-table (not just the two
columns THIS batch's migration 148 added) — a `check_schema_column_refs.dart` run would have
failed on the very next commit touching `workout_templates` regardless of who made it. Fixed
inline in this batch's commit (adding `deleted_at` to the snapshot's `workout_templates` array)
since it's a pure-additive, zero-risk JSON edit directly unblocking this batch's own gate — unlike
the ledger/migration-file findings above, which need their own standalone commit.

- **Class**: board staleness — the underlying problems resolved as a byproduct of unrelated merges
  before anyone re-read the board entry against current state.
- **Source**: filed via `mint_oi.sh` from `single-owner-a2b`, 2026-09-27.
- **Closes**: this closure entry (board reconciliation; no diagnose-doc — no code changed).

## OI-63 — Restore C2: 137-policy RLS initplan

- **Status**: CLOSED · 2026-09-26 · verified_clean, no code change · branch `ci-green-batch-a`
- **Verified**: 2026-09-26 — LIVE: 144 public policies, 137 mention `auth.uid()`, **0** still unwrapped (case-insensitive strip of `( SELECT auth.uid() AS uid)`); 0 `auth.jwt()`/`auth.role()`/`current_setting` hits; performance advisor has no `auth_rls_initplan`/`multiple_permissive` lints. Done by migration 100 (2026-07-07, before this OI was filed) + 141 (readiness_daily).
  PRIOR (kept verbatim): 2026-08-05 — BLOCKER ONLY (OI-52 confirmed CLOSED at `closed_issues.md:1048`,
  2026-07-27). This issue's own substance has NOT been re-checked since filing.
- **Identified**: 2026-07-26 · restore-perf C3 shipped
- **Blocked on**: none — it was sequenced after OI-52, which closed 2026-07-27. Pickable now.

## OI-66 — Prove or remove the CI gradle cache

- **Status**: CLOSED · 2026-09-26 · proven win, keep the cache · branch `ci-green-batch-a`
- **Blocked on**: none
- **Verified**: 2026-09-26 — CI run on `fafec56a`: 'Cache hit … Cache restored successfully' (setup-java gradle key), Build Check (APK) 02:59:14→03:02:39Z = 3m25s; 3m52s/3m37s/3m50s on the 3 prior runs, vs the 7m41s uncached baseline.
  PRIOR (kept verbatim): never
- **Identified**: 2026-07-26 · ci-speed batch `904e6961`
- **Risk class**: unverified optimisation
- **What's missing**: The cache is **3.4 GB**; restore-and-extract cost may exceed the Gradle work it
  saves. First run only populated it, so its value is still unmeasured. Compare a warm-cache run's
  `Build Check (APK)` duration against the 7m41s/7m47s uncached baseline. **If it is not a clear win,
  take it back out** — an unmeasured optimisation is tech debt.

## OI-153 — PRO media caps read a `channel` value nothing writes (P1)

- **Status**: CLOSED (2026-09-13, `oi153-pro-media-caps`) — diagnose `a9d4e7`
- **Blocked on**: none
- **Verified**: 2026-09-13 — source (`67ba6ba4`, `f15fad75` + the review-remediation commit),
  4 context-blind plan rounds, a 2-agent B-pass (6 findings, 0 false alarms, all fixed), 13 + 15
  mutations restored byte-identically; LIVE: `ai-media-proxy` **v24** deployed 2026-09-13
  02:17Z (verify_jwt=true unchanged) from the branch bytes that the merge carries to `main`
  unchanged — decoded multipart `/body` SHA-256 of `index.ts` (`48549aa1…`) and
  `_shared/coach_replies.ts` (`0fea2a5a…`) equal the git blobs; anon-Bearer probe → the module's
  own 401; a real-user-token smoke (QA account, `{}` body, session revoked after) → the module's
  own 400 `Missing 'message'`, never 401. `founder-digest` v1 deployed the same morning
  (verify_jwt=false), first digest delivered 02:00Z. THEN, after the Hermes E-pass
  (`docs/audit/2026-09-13-hermes-oi153-pro-media-caps.md`, catastrophic tier — migration 131's
  COMMENT carries "SECURITY DEFINER"): `ai-media-proxy` **v25** (~06:39Z; the L23 P0 path
  traversal through the OI-28 guard, diagnose `c7e2a4`, plus the served-MIME cap key and the
  non-numeric RPC refusal; real-user traversal probes → 403) and `founder-digest` **v2** (~06:47Z;
  exact alert count, line-boundary truncation, parallel bounded reads, unlisted keys surfaced,
  the reached-yesterday label; manual re-run 200 with a `cron_call_log` row). Both byte-identical
  to the committed blobs by decoded `/body`. THEN, after a B-pass on this same apply commit found
  2 more real defects in `ai-media-proxy` (BP-1: a vestigial raw-string SSRF pre-check, strictly
  MORE restrictive than `parseStorageUrl`, deleted; BP-2: the served-MIME paywall reconciliation
  only ran one direction — the mirror extracted as `checkFreeImageQuota`, called pre- AND
  post-fetch): `ai-media-proxy` **v26** (~13:04Z; anon/real-user/traversal probes unchanged, byte-
  identical). Separately, `founder-digest` **v3** (~13:08Z; the alerts `.limit()` literal fixed for
  `check_unbounded_cron_reads.dart`; `unlistedTotals` made mode-aware — a lifetime key now reports
  movers, never a summed cumulative counter) — delivered live (200, reachable only post-send) but
  this ONE run's own `cron_call_log` row was lost to a live PostgREST 504 on the start-insert, a
  fresh recurrence of OI-194 during the batch's own verification. Both v26/v3 byte-identical to the
  committed blobs by decoded `/body`. Ledger: `docs/audit/oi153-pro-media-caps.closure.yaml`.
- **CLOSED BY** the OI-153 batch (plan `docs/audit/oi153-plan.md`, record
  `docs/plan-reviews/oi153-pro-media-caps.md` whose `bpass_review:` is the one pointer to the
  review). What changed, per defect in this entry:
  - **CODE-1/CODE-3 (the dormant 50/day image cap, fail-open)**: the channel-counting gate and
    `countProImageAnalysesToday` are DELETED. PRO callers now hit ONE atomic
    `consume_quota(pro_image_daily | pro_video_daily, istDayStartIso(), 50 | 10)` placed after the
    Storage fetch (a rejected upload never spends a unit) and before the Gemini call (the spend is
    bounded under concurrency — an advisory read is not). `-1` → HTTP 200 `gated: true` with a
    rank-free Bridge reply naming the midnight-IST reset; every installed APK renders it as an
    ordinary coach bubble. A ledger error fails CLOSED (`pro_quota_unavailable`), as does the
    `subscriptions` read error that the old code DISCARDED (`tier_unavailable` — it used to route a
    paying user down the free path). Founder decisions 2026-09-12: 50 images / 10 videos per IST
    day, in-app reply not the paywall, midnight-IST reset.
  - **CODE-2 (PRO video uncapped)**: the same guard — `if (isPro)`, image and video alike; the key
    AND the cap are selected by `isVideo`, association pinned by two regexes and a
    literal-independent guard assertion (B-pass finding 5).
  - **CODE-4 / the enumeration this entry demanded**: the `pro_image_analysis` /
    `image_analysis` channel literals are gone from the repo (the "dead reader" test greps for
    them); `founder_metrics_engagement()` (migration 120) never needed a change because nothing
    writes those channels — the enumeration ran to empty in the plan's ground truth (0 rows, ever).
  - **The last of the ten**: the ledger census (`usage_quota_ledger_writer_to_reader_test.dart`)
    reads ZERO legacy quota readers; `usage_counter_source_lib.dart`'s ai-media-proxy entry is 0.
  - **The founder digest** (Unit D, `founder-digest` cron EF, migration 131 in the apply commit):
    one Telegram message at 08:00 IST with yesterday's ledger per key, users at a ceiling, top id
    prefixes, and the day's alerts — three states per section, never zeros for a failed read. The
    OI-183 trigger asymmetry closes in the same apply commit (migration 132).
- **Filed from this batch, not fixed here**: OI-196 (morning-alert's sender can log the bot
  token), OI-192 (orphan-sync dedupe never matches a photo turn), OI-193 (Gate 31 blind to a
  commented `cron.unschedule`), OI-194 (`compute_admin_metrics_daily` silent-skip class),
  OI-195 (Gate 42 never checks a cited test path exists).
- **Was** (retained for provenance):
- **Verified (at filing)**: 2026-09-03 — source + live prod
- **What**: tech-debt audit 2026-09-02 findings CODE-1, CODE-2, CODE-3, CODE-4 (Slice B). The PRO
  50/day image cap counts `channel IN ('pro_image_analysis','image_analysis')`
  (`ai-media-proxy/index.ts:98`) but the only insert writes `'free_image_analysis'` or `'app'`
  (`:663-666`). `pro_image_analysis` appears **once** in the repo — that read. Live prod
  `ai_coach_interactions` holds **0** rows on either counted channel, so the cap has never fired.
  CODE-2: PRO+video matches neither `:433` (`isVideo && !isPro`) nor `:504` (`!isVideo && isPro`) —
  the most expensive request type is uncapped.
- **Why it is not a one-line fix**: stamping `pro_image_analysis` drops those rows out of two
  allowlists outside `supabase/functions/` — `coach_interaction_repository.dart:282`
  (`_coachChatChannels`, filters the coach's replayed history) and
  `migrations/120_...sql:125` (`founder_metrics_engagement()`, live). Three review passes each
  found readers the previous one missed, so **the enumeration must be run to empty before design**.
  Changing the read to count `'app'` is REJECTED — `'app'` is shared with ai-proxy text chat.
- **Also**: CODE-1/CODE-2 share one ternary at `:663-665`; `"image_analysis"` is a second dead
  channel with no disposition; updating `founder_metrics_engagement()` needs a migration that may
  collide with the in-flight backend-CPU-starvation batch (migration 120).
- **Related**: `docs/audit/2026-09-02/remediation-plan.md` §11 Slice B.

### ✅ CLOSED 2026-09-08 by OI-162 slice 3b — the FREE-IMAGE LIFETIME QUOTA resets itself

A third instance of the counter-in-a-summarized-table class, split out of OI-162 because its storage
semantics are the OPPOSITE of a windowed rate limit and it belongs with this entry's channel work.

- **The defect**: `ai-media-proxy/index.ts:62-76` `countFreeImageAnalyses` enforces
  `FREE_IMAGE_ANALYSIS_LIMIT = 5` (`:16`, checked `:466`) by counting **lifetime** rows —
  `.eq("user_id").eq("channel","free_image_analysis")` with **no `created_at` bound** (its own
  docstring says "lifetime"). Those rows are non-`app_event`, so `rolling-context:329-351` selects
  them and `:463-472` deletes all but the newest 10 once `:364` passes `MESSAGE_THRESHOLD = 50`.
  **A lifetime quota has no window to survive deletion on — the 5-image free cap resets toward
  unlimited.** Verified: no guard blocks it.
- ⚠ **Second, independent defect in the same function**: `if (error) return 0` with a docstring
  arguing *"fail-open is safer … because 0 < 5"* — which is precisely when the gate does NOT fire.
  (Audit finding CODE-3.) Both must be fixed together.
- ⚠ **A client-side TWIN exists and is easy to miss**:
  `lib/features/ai_coach/repositories/ai_coach_repository.dart:279-292`
  `getFreeImageAnalysisCount()` reads the same `channel='free_image_analysis'`. Currently **uncalled**
  (`grep -rn getFreeImageAnalysisCount lib/ test/` → 1 hit, its own definition), which makes it cheap
  to fix now and easy to forget later — textbook writer/reader drift (§4.1).
- **LATENT, not live** (verified 2026-09-03): **zero** `free_image_analysis` rows exist, and no user
  is near the 50-row prune threshold (max non-`app_event` = 25). The mechanism is real; nobody has
  hit it. So the "migrate existing consumed quota" question is currently moot — there is nothing to
  migrate.
- **Why NOT in the OI-162 table**: a lifetime quota must never be pruned, while a windowed rate limit
  must be. Fusing them forced a retention exclusion that would have retained a `user_id` forever
  after a DPDP erasure. They are different concepts that share a word.
- **CLOSED 2026-09-08 by slice 3b.** The gate now does an ADVISORY `.maybeSingle()` read of
  `usage_counters` (quota_key `free_image_analysis`, `'epoch'` window) and `consume_quota` is the
  authoritative writer, running AFTER the conversation-log insert and gated on it having succeeded.
  Both defects above are closed together, as this entry required: the fail-OPEN `if (error) return 0`
  now fails CLOSED and returns its own `gate_reason: "quota_unavailable"` rather than the paywall's
  (telling a user who spent nothing that they spent 5 would be a lie). The client twin
  `getFreeImageAnalysisCount()` was DELETED, not repointed — zero production callers.
  Pinned by `test/contracts/media_free_image_lifetime_gate_writer_to_reader_test.dart` (10 assertions,
  mutation-proven on 6 legs) + the ratcheted allowlist in `scripts/usage_counter_source_lib.dart`
  (2 → 1). No migration: `quota_key` is unconstrained `text`.
- ⚠ **Two corrections to this entry, recorded rather than silently fixed.** Its
  `ai-media-proxy/index.ts:62-76` citation was stale by the time it was closed — the function sat at
  `:67-82`; the entry was written 2026-09-03 and the file shifted under it. And its
  `grep -rn getFreeImageAnalysisCount lib/ test/ → 1 hit` was scoped to `lib/` in practice: there
  were **2**, the second being a `stillLegacy` map entry in
  `usage_quota_ledger_writer_to_reader_test.dart` that asserted this very file still read the old
  table. Deleting the method broke it. Found by plan-review round 1, before landing.
- ⚠ **Still LATENT at closure, verified live 2026-09-08:** `select count(*) from
  ai_coach_interactions where channel = 'free_image_analysis'` → **0**, across 0 distinct users. So
  the cutover regrant ("everyone starts at used=0") affected nobody. Re-measure rather than citing
  this; the mechanism was real and would have bitten the first user to spend one.

### ✅ CLOSED 2026-09-06 by OI-162 slice 3a — the WEEKLY-REPORT first-free gate

**Was:** "ALSO 2026-09-03 — the WEEKLY-REPORT first-free gate is a lifetime count and resets the
same way."

**Fixed in OI-162 slice 3a.** The gate now reads `usage_counters` (quota_key
`weekly_report_free`, `'epoch'` lifetime sentinel) via an advisory fail-closed read, and
`consume_quota()` writes it gated on `!hasPro`. `rolling-context` cannot touch that table, so the
one free Gemini 2.5 Pro report can no longer regenerate. The `ai_coach_interactions` insert stays
verbatim — it is the sole persisted copy of the report and the row a reinstall restores — but it
no longer feeds the gate. Pinned by `weekly_report_lifetime_meter_test.dart` (9 assertions, 9
mutations) and the repointed `weekly_report_pro_gate_writer_to_reader_test.dart`.

⚠ The free-IMAGE lifetime quota below is NOT closed by this — that is slice 3b.

⚠ **Found in code shipped to prod hours earlier the same day** (`a0e20576`, diagnose `e4d1b7`).
That fix closed the gate's FAIL-OPEN half (a failed count granted a free Gemini 2.5 **Pro** report).
It did not touch — and the diagnose-doc never asked about — what DELETES the rows the gate counts.

- `weekly-report/index.ts:93-98`: `.select("id", { count: "exact", head: true })
  .eq("user_id", …).eq("channel", "weekly_report")` — **no `created_at` bound**, i.e. a LIFETIME
  count, feeding `isFirstReport` at `:113` and the PRO gate at `:116`.
- `weekly_report` is non-`app_event`, so `rolling-context:329-351` summarizes and `:463-472` deletes
  it once the user passes `MESSAGE_THRESHOLD = 50`. Count returns to 0 ⇒ `isFirstReport` true ⇒
  **another free Gemini 2.5 Pro report**, repeatedly.
- Same class as the free-image lifetime quota above; same remedy (a quota ledger that is not pruned).
- **How it was found, worth recording:** a plan reviewer proposed replacing a VOCABULARY-based gate
  matcher (`rate.?limit|attempt|throttle` near the table) with a STRUCTURAL one — `count: "exact"`
  in the same statement as an `.eq/.in("channel")` filter. Run over `supabase/functions/` it returns
  **exactly 5 sites, zero false positives**, and this was site 5. The vocabulary matcher missed it
  and two others, while firing on two `rate_limit` mentions that were COMMENTS. **Match on what the
  code DOES, not on what its prose calls itself.**

### ⚠ STALE 2026-09-06 — the nightly summarizer RESETS two paid-tier daily caps

**Superseded by OI-162 slice 2 (`c7b95fe5`, migration 129), not by any work under this OI.**
Live-verified with `pg_get_functiondef`: all three cap triggers
(`enforce_chat_app_daily_limit`, `enforce_vision_analysis_daily_limit`,
`enforce_food_text_daily_limit`) now read `usage_counters` EXCLUSIVELY — zero
`ai_coach_interactions` references in any trigger body. This subsection's premise, that those
caps are resettable because the summarizer prunes the rows they count, is structurally
impossible now.

⚠ Its **"THREE DEFECTS MOVED HERE 2026-09-04"** sub-list below stays OPEN — those are separate
items, mostly slice-3b scoped, and item 3 (CI cannot drive cron-gated SQL) is unaddressed.

*Original text retained below for provenance.*


Found while checking a different question; nobody had looked. Same root as the entry above
(a counter whose rows `rolling-context` deletes) but a DIFFERENT mechanism — these caps are
enforced by **Postgres triggers**, not Edge Function code, so an EF-only search misses them.

- `rolling-context/index.ts:27-28` — `MESSAGE_THRESHOLD = 50`, `KEEP_RECENT = 10`; `:369-370`
  summarizes everything except the newest 10 and `:463-472` DELETES it, for any user with >= 50
  non-`app_event` rows.
- The three daily caps count an **IST-day window** over `ai_coach_interactions` (live
  `pg_get_functiondef`): `enforce_chat_app_daily_limit` >= **10**,
  `enforce_food_text_daily_limit` >= **50** free / 200 PRO, `enforce_vision_analysis_daily_limit`
  >= **20**.
- **Where the cap exceeds KEEP_RECENT, the cap is resettable.** A free user who reaches the 50/day
  food-text cap has 50 rows today; the 02:30 IST cron keeps the newest 10 and deletes 40, the
  trigger recounts 10, and **40 more analyses unlock**. Same shape for vision (20/day).
- ✅ **chat (10/day) is SAFE — by coincidence, not design.** The cap blocks the 11th row, so a user
  can hold at most 10 rows for the day, and KEEP_RECENT is also 10, so today's rows are exactly the
  ones kept. ⚠ **That safety evaporates if either constant is changed independently** — they are in
  different files with no comment linking them.
- **LATENT** (verified 2026-09-03): max non-`app_event` rows for any user is **25**, below the 50
  threshold, so this has not fired. Both caps are paid-tier boundaries, so it is a revenue issue
  once usage grows.
- **Design note for whoever takes this**: this is a **quota ledger**, not a rate limiter. It also
  needs `countProImageAnalysesToday` (`:88-99`, IST-day) resolved at the same time — that is CODE-1
  above, the dead `pro_image_analysis` read, so the two are one piece of work.
- **THREE DEFECTS MOVED HERE from the OI-162 review, 2026-09-04** — they were surfaced by review
  round 1 of the usage-counter redesign and, until this edit, lived ONLY in
  `docs/plan-reviews/oi162-round1-findings.md`. A known bug parked in a review-notes file nobody
  has a reason to open is a §4.2 deferral in substance, whatever it is called. They are recorded
  here because this OI already owns `ai-media-proxy` + `weekly-report` quota territory:
  1. **Consumption moves from success-time to request-time** if a counter is naively swapped to an
     increment call. Today the free-image row is written at `ai-media-proxy:669`, AFTER Gemini
     returns; the 502 path returns at `:645` writing nothing. An increment at the pre-flight gate
     means **a free user whose Gemini call fails permanently loses one of five lifetime analyses**,
     and a weekly-report failure burns their single free Gemini 2.5 Pro report — with no report.
     Needs either a read-only pre-flight (`peek`) plus consume-at-the-existing-write-point, or an
     explicit release-on-failure path with every failure path enumerated.
  2. **`ai-media-proxy:687` is a SECOND call to the same counter** — a display re-count after the
     insert, commented at `:680-682` as "re-count AFTER insert so the displayed remaining is
     accurate". Under an increment-based counter it burns a second unit on every success, turning
     the 5-image cap into 2. Any fix must make `:687` read the value the single consume returned,
     not re-query.
  3. **The `rolling-context` prune interaction is not testable in CI.** `rolling-context:117-125` is
     cron-only (`isAuthorizedCronCall`), and CI carries no `CRON_SECRET` — so "the summarizer runs
     and the quota survives", the assertion that most directly pins this whole bug class, has no
     automated home. Either drive the SQL directly in a Deno test under `supabase/functions/`
     (CI's `deno-edge-functions` job runs), or record it as a manual live check in the diagnose-doc.
     Do NOT ship a test that silently skips and reads as green.

## OI-155 — six gates are wired to no runner, and Gate 33 cannot detect it (P1)

- **Status**: CLOSED (2026-09-19, `gate-integrity`) — diagnose `b3e7a1`
- **Blocked on**: none
- **Verified**: 2026-09-19 — Gate 33's `_allowList` is now `Map<String, List<GateRunner>>` (`file(path)` / `loop(preCommit|ci)` / `manual(OI-NNN)`), each runner machine-checked on every commit by `scripts/gate_scripts_wired_lib.dart` (22 pure tests + 5 lib mutations = 9 reds; two real-gate mutations — a `manual` target changed to OI-9999 and one pointed at a CLOSED OI — both FAIL exit 1; coordinator re-ran both legs by hand on the integrated branch). The six: `snapshot_contract` → runs in BOTH loops (skip lines deleted; passes today); `unawaited_has_error_sink` → `loop(ci)` (advisory; pre-commit's `>/dev/null` loop has no reader); `migrations_live` → `manual(OI-223)` — cannot pass by construction (125/139 never registered live, 75 founder raw-SQL applies; RETIRE recommended, founder's call). **Founder chose retire, same batch, same commit as this row's last edit: `check_migrations_live.dart` deleted, its allowlist entry with it — the five remaining runners above are current, `migrations_live` is no longer among them (96 `check_*`, not 97).** `onconflict_live_arbiter` + `two_user_cross_account` → `manual(OI-165)` (403); `test_runtime_budget` → `manual(OI-101)`. A `manual` runner must name an OPEN/IN_PROGRESS OI on the merged boards, so closing OI-223/165/101 turns Gate 33 red until that gate gets a real runner. Wiring inference now requires an INVOCATION (`run scripts/<gate>` on a non-comment line), not a mention; a stale allowlist key is a violation. Counts re-derived: 97 `check_*`, pre-commit loop 84 (13 case-skipped), 86 of 97 + 1 on a merge; test.yml skip 13 → 11.
- **What**: audit findings INFRA-2, INFRA-11 (Slice D). `check_gate_scripts_wired.dart` allow-lists
  gates with a free-text reason such as *"runs in /build-apk skill Gate 14b"*. For six of them
  `.claude/commands/build-apk.md` contains **0** occurrences (control: `check_apk_size_within_bounds`
  → 1), while their only occurrences in `pre-commit.sh:327-341` and `test.yml:236-249` are **skip
  entries**. They execute nowhere. Two are security-relevant
  (`check_two_user_cross_account`, `check_onconflict_live_arbiter`).
- **The audit said five; it is six** — `check_test_runtime_budget.dart` (`pre-commit.sh:338`,
  `test.yml:248`, 0 in `build-apk.md`) has the identical shape. Re-derive with `comm` rather than
  copying a number.
- **INFRA-11 is the mechanism, not a duplicate**: the allowlist reason is prose nobody parses. Fixing
  the six entries without machine-checking the allowlist leaves the class open.
- **Landing hazard**: a hard-fail INFRA-11 landing before INFRA-2 blocks every commit repo-wide.
  Land together, or warn-only first (§4.11 point 2). `check_test_runtime_budget` may need an explicit
  `runner: manual` state since it can name no runner file.
- **Un-dormanting these surfaces pre-existing violations** their allowlist already names
  ("1 unapplied migration", "3 schema-arbiter conflicts", "1 missing test"). ⚠ The
  snapshot-contract one is **stale** — that gate now passes ("57 keys checked").
- **Related**: `docs/audit/2026-09-02/remediation-plan.md` §11 Slice D.

## OI-162 — the delete-account rate limit is INERT in production; its counter has never written a row (P1)

- **Status**: CLOSED (2026-09-12, `oi162-slice4-windowed-counters`) — diagnose `f2c8d5`
- **Blocked on**: none
- **Verified**: 2026-09-12 — LIVE, post-deploy: `delete-account` v9 and `verify-payment` v18 read back
  byte-identical to `main` `f95cae45` (SHA-256 of the decoded `index.ts` via the Management API,
  `Accept: multipart/form-data`); `has_function_privilege(anon|authenticated, consume_quota)` = false
  (migration 130 intact); anon-Bearer boot probes reached both modules (their own sanitized 401).
- **CLOSED BY slice 4 of 4** (`0c13a144` + `ed4d5f05`, merge `f95cae45`, catastrophic — B-pass
  `docs/reviews/3cd1891ee7eb-review.md`, Hermes `docs/audit/2026-09-11-hermes-oi162-slice4-windowed-counters.md`,
  record `docs/plan-reviews/oi162-slice4-windowed-counters.md`). Each claim above, in order:
  - **The title defect**: `delete-account` now enforces 5/hour via `consume_quota('delete_account',
    <UTC hourly bucket>, 5)` at the top of the handler; `-1` → 429 + true `Retry-After`. The malformed
    attempt insert is GONE, not corrected. `verify-payment` (instance B) enforces 20/10min the same way,
    reads `{ error }` and now fails CLOSED by design; the un-awaited `.then()` and the inline `20`/`600`
    are gone (named constants).
  - **The TRAP** (a new channel value falling into rolling-context's denylist): avoided by construction —
    NO attempt row is written to `ai_coach_interactions` any more; both `*_attempt` channel literals
    are removed repo-wide and `test/contracts/usage_quota_ledger_writer_to_reader_test.dart` pins that
    neither file touches that table in code. The channel enumeration this entry was blocked on was
    still run to empty (`docs/audit/oi162-slice4-channel-enumeration.md`), which is what dissolved the
    OI-153 blocker: slice 4 mints no channel, so OI-153's reader work is independent of it.
  - **DPDP**: `usage_counters.user_id` is `REFERENCES users(id) ON DELETE CASCADE` (migration 128), so
    the attempt counters still erase with the user — the no-FK regression this entry warned about did
    not happen.
  - **Hardening the fix exposed** (diagnose `f2c8d5` part C): `consume_quota` is SECURITY INVOKER with
    no `p_user_id` ownership check and was EXECUTE-granted to PUBLIC/anon/authenticated (direct grants,
    not PUBLIC-inherited); migration 130 revoked all three, live-verified 42501 for `authenticated`.
    The raw table grants under the RLS-zero-policy default-deny are a separate, pre-existing gap → OI-184.
  - **Paired gate finding INFRA-14** (`check_schema_column_refs.dart` validates only the first line of a
    multi-line insert map — how the phantom columns shipped undetected): NOT touched by slice 4; carried
    as its own entry, **OI-185**, so this closure drops nothing.
  - **Not runtime-exercised yet**: `usage_counters` holds 0 rows for `delete_account`/`verify_payment`
    as of closing — the chain is source-, SQL- (`test/sql/oi162_slice4_quota_boundary_and_acl_live_verify.sql`,
    27/27 in a rolled-back txn) and deploy-verified. The first real attempt writes the row.
  - **Cost of landing**: the pre-push full suite refused the first merge on the slice-1 ledger census
    (2 assertions this slice deliberately falsified and had not repointed) — third slice that file has
    caught; repointed in `ed4d5f05`, mutation-proven.
- **PROGRESS 2026-09-06 (does NOT close this)**: slice 3a moved the `weekly-report` first-free
  lifetime gate onto the ledger — the first EDGE FUNCTION reader to migrate, where slices 1-2 were
  database-side only. It proves the EF-side pattern this issue's own fix will use: an advisory
  fail-closed `.maybeSingle()` read, `consume_quota` written AFTER the durable row and gated on
  tier, and `-1` treated as a successful refusal rather than an error. Six readers → five.
- **PROGRESS 2026-09-05 (does NOT close this)**: the `usage_counters` ledger this issue's fix will
  use is now live AND proven in production with three real readers — migration 129 (`c7b95fe5`)
  moved the chat / vision / food_text cap triggers onto `consume_quota()`. That is slice 2 of 4;
  this issue is slice 4's target and is untouched. What it de-risks: the ledger's atomicity, its
  RLS-with-no-policy guard and its retention are no longer theoretical. ⚠ The trap noted below is
  UNCHANGED and still applies — the fix here still introduces a new channel value, and
  `delete_account_attempt` rows must not become quota state.
- **Security impact**: `7ad009` (2026-05-11) added a rate limit to the delete-account
  confirmation-token check because *"a malicious actor knowing a target's 8-char user_id prefix could
  repeatedly POST attempts."* **That limit has never functioned.** `attemptCount` is structurally
  always 0, so `delete-account/index.ts:159`'s `>= RATE_LIMIT_MAX` can never fire and the
  token-guessing path on the DPDP §17 erasure endpoint is unthrottled.
- **Why the counter always fails** — the insert at `:176-182` is malformed two independent ways:
  1. `prompt_snippet` (`:179`) and `response_snippet` (`:180`) **do not exist** on
     `ai_coach_interactions`. Live snapshot: `[id, user_id, snapshot_id, channel, user_message,
     ai_response, model_used, tokens_used, was_helpful, created_at, summarized, tool_calls]`.
     Repo-wide `prompt_snippet` appears **once** — that line. ⇒ 400 / PGRST204.
  2. `user_message text NOT NULL` (`005_create_ai_tables.sql:32`) is never sent ⇒ 23502.
  **Prod confirms**: the `ai_coach_interactions` channel census lists `in_app_orphan` 57, `app_event`
  30, `food_text_analysis` 25, `app` 8, `in_app` 5, `promotion_ceremony` 5 — `delete_account_attempt`
  is absent at a granularity that shows 5-row channels.
- ⚠ **The obvious fix is a TRAP — do not just correct the columns and ship.** Making the insert
  succeed introduces a NEW channel value, and `rolling-context/index.ts:351` filters by
  `.neq("channel","app_event")` — a **denylist**, deliberately (`:347-350`), so any new channel is
  treated as conversation. Its own header (`:332-344`) records the Hermes P1-E/P1-F incident of
  2026-08-20: such rows *"were being embedded into memory_embeddings as source_type='conversation' —
  92 of 598 rows"* and reached ai-proxy's **SYSTEM prompt**, and the delete at `:466-472` then
  **removed them** — which here would silently reset the very counter the limit reads.
  ⇒ Either add `.neq("channel","delete_account_attempt")` to rolling-context's predicates in the same
  batch (also re-check `restore-user-snapshot:254`, `daily-snapshot:61`, `sync_coach.dart:121`), or
  record the attempt somewhere that is not `ai_coach_interactions`.
- **Paired gate finding (INFRA-14) — why this shipped undetected**:
  `scripts/check_schema_column_refs.dart` validates insert-map keys *"single-line + **first line** of
  multi-line maps"* (its own SCOPE/LIMITS, `:32-34`). `.insert({` puts every key from line 2 onward,
  so most of every multi-line insert map is unchecked; it runs clean today
  (`840 references validated; 0 drift`) while missing both phantom columns. Its header states this
  class *"was invisible BY CONSTRUCTION. Measured: 53% of recent fix-regressions were this
  cloud-contract class"* — it closed the single-line half only.
  ⚠ **A naive balanced-brace extension produces false positives**: a prototype measured 12
  violations of which **10** were keys of nested JSONB value objects (`ai-proxy:1081-1088`
  `metadata: { date, channel, model, is_pro }`, `rolling-context:394-397`, `daily-snapshot:222`,
  `proactive-coach-promotion:154-157`). The fix needs **brace-depth-1-only** key validation, and
  should also add ES6 **shorthand** keys (`.insert({ user_id, embedding, content })` currently
  contributes zero checked refs). ⚠ It can never catch defect #2 — the snapshot stores column
  **names only**, no nullability — so a Deno test asserting `error === null` is the acceptance
  evidence for the NOT NULL half.
- **Provenance**: tech-debt audit 2026-09-02 finding CODE-7, root cause rewritten by Slice A review
  round 1, hazard found by round 2. Split out of Slice A because its blocker is OI-153's enumeration.
- **RESCOPED 2026-09-03 to the WINDOWED counters only** (`delete_account` 5/60min,
  `verify_payment` 20/10min). The free-image LIFETIME quota — a third instance found during this
  plan review — **folded into OI-153**, because a lifetime quota must never be pruned while a
  windowed limit must be, and fusing them forced a retention exclusion that would have retained a
  `user_id` forever after a DPDP erasure.
- ⚠ **verify-payment is instance B and its root cause is NOT deletion** (corrected in review round 2):
  it counts only `>= now()-10min` and `rolling-context` is nightly, so the overlap is narrow. Its
  real defects are the **un-awaited** fire-and-forget `.then()` (`verify-payment/index.ts:258`) and
  inline magic numbers (`>= 20` at `:230`, `600`) instead of named constants.
- ⚠ **DPDP, settled by live query**: `ai_coach_interactions.user_id` is already
  `REFERENCES users(id) ON DELETE CASCADE`, and `users.id` is `REFERENCES auth.users(id) ON DELETE
  CASCADE`. So today's attempt rows ALREADY erase with the user. Any new table must preserve that —
  a no-FK design would be a REGRESSION on the erasure endpoint, not a neutral choice.
- **Related**: OI-153, `docs/audit/2026-09-02/slice-a-plan.md`, `docs/audit/oi162-plan.md`,
  diagnose `7ad009`.

## OI-176 — the OI-collision gate answers `PASS (vacuous)` for a branch with no commits, which is the exact state in which numbers are minted (P2)

- **Status**: CLOSED · 2026-09-12 · diagnose f3a9c1 · branch oi-allocator — working-tree arm in check_oi_numbering_unique.dart (dispatch on `git diff --quiet HEAD -- <boards>` before HEAD's shape); allocator in scripts/mint_oi.sh
- **Blocked on**: none
- **Verified**: 2026-09-08 — observed live, not reasoned about. On branch `regen-wave-alignment` with **zero commits** and a real three-way collision sitting in the index, `dart run scripts/check_oi_numbering_unique.dart` printed: *"PASS (vacuous): merge commit (HEAD^1 vs HEAD^2) — the … side minted no OI number that the merge-base lacked, so no cross-branch collision is expressible. 163 entries … were read and compared; **this is a checked answer, not a skipped one**."* Meanwhile `git show main:docs/audit/open_issues.md` and the staged board each carried `## OI-167`, `## OI-168`, `## OI-169` under completely different titles
- **Identified**: 2026-09-08 · B-pass finding 1 on the OI-166 Unit 1 batch (`docs/reviews/df96a61cf598-bpass.md`). The collision was found BY HAND; the gate that exists for it was green throughout
- **The mechanism**: a session works in a fresh worktree per §4.13 and mints OI numbers into the working tree BEFORE its first commit. In that state `HEAD` is whatever commit the branch was cut from — routinely a **merge commit** on `main`. The gate detects that shape and compares `HEAD^1` vs `HEAD^2`, which are two ancestors of the branch point, so it is answering a real question about the wrong pair of trees. The staged board is never compared against mainline
- ⚠ **Why this is worse than a skip**: the gate distinguishes SKIPPED from PASS deliberately (its own first live run reported PASS against an empty mainline board, which is why that wording exists) — and then emits `PASS` plus *"this is a checked answer, not a skipped one"* for a comparison that structurally cannot see the branch's own additions. A reader doing the right thing, trusting a gate that says it checked, is misled
- **Why the other two invocation points do not cover it**: `pre-merge-commit` runs when both boards first coexist, which is AFTER the numbers are already committed and pushed — the repair there is a renumber commit, which is exactly the five-renumber-commit history CLAUDE.md §7 records. CI is per-push, same timing. Only the pre-commit invocation is early enough to catch the mint as it happens, and that is the one going vacuous
- **Proposed repair, not yet reviewed**: when the working tree or index has board changes, compare the **staged/working board** against `origin/main` (or the merge-base's mainline board) rather than dispatching on HEAD's shape. Keep the fail-open posture and keep saying SKIPPED when it genuinely cannot answer — the bug is not the fail-open, it is calling an unanswerable comparison a PASS
- **Blast radius**: `scripts/**` here is `platform` (the review/blast-radius machinery is individually pinned) — needs its own gate test + `mutation_proven` ledger entry per rule 24
- **Class**: `feedback_green_check_input_set_width` — the gate is correct; its input set was empty of the change under test

## OI-168 — nothing fires §4.9's "grep the test tree before you land" rule, so it is re-learned by breaking main (P2)

- **Status**: CLOSED · 2026-09-26 · superseded by OI-220's sweep arm · branch `ci-green-batch-a`
- **Blocked on**: nothing technical — needs the gate written, mutation-proven, ledger entry
- **Verified**: 2026-09-26 — `scripts/contract_sweep.dart:99` runs `git grep -l -F <basename> -- test/` for every changed non-doc file and runs the hits at pre-push, for EVERY tier. That is this rule, mechanised. The remaining hard-fail flip is owned by OI-220.
  PRIOR (kept verbatim): 2026-09-07 — the pre-push full suite on `493d230b` failed 3 assertions in **files the batch never opened**: `test/contracts/usage_quota_ledger_writer_to_reader_test.dart` (×2) and `test/scripts/usage_counter_source_lib_test.dart` (×1). None was a code defect; all three were contracts the change deliberately falsified. Cost: one full push cycle (~20 min) plus a red local `main`
- **Identified**: 2026-09-07 · during OI-162 slice 3a
- **Symptom**: you change a production file, run the tests you wrote, they pass, and the full suite then fails in test files you never opened — because source-grep contracts pin code by LOCATION and CONTENT, so relocating or repairing something breaks assertions in files the diff does not touch. A targeted run structurally cannot see them.

- **Root cause is NOT ignorance of the rule — it is that the rule has no trigger.** CLAUDE.md §4.9 already carries this class **twice** ("Extracting or moving code breaks source-grep contracts in files you never touched"; "Repairing a broken ENFORCEMENT breaks every test that was silently relying on it not enforcing"), and the second row's closing sentence, written during slice 2, reads verbatim: *"**Expect this again in slices 3-4** — six more quota readers move onto the same ledger."* That row was loaded into context at session start. The grep it prescribes was not run. **Prediction accuracy was perfect; delivery was zero.** This is §4.13 point 6's own law — *everything with a gate holds, everything on intention decays* — applied to a prose row that names its own future failure.

- **Proposed gate** (`scripts/check_test_grep_coverage.dart`, pre-commit, WARN-first per §4.11):
  for each staged non-test path P, `grep -rln "<basename or symbol>" test/` and print every hit.
  v1 is a **reporter, not a blocker** — it prints "these N test files reference what you changed;
  run them" and exits 0. That alone closes the gap, because the failure mode is not knowing, not
  refusing.
- **Why not a blocker on day one**: it cannot know which tests were actually run, so a hard fail
  would either need a test-run ledger (real work) or would block every commit. §4.11 says the gate
  ships first and flips later; this is the WARN half.
- **Sharpest form if it graduates**: pair it with the pre-push tier so a `feature`-tier push that
  skips the full suite gets the reporter's list run explicitly.

- **Recommendation**: write the WARN reporter. Two commands' worth of logic, and it would have caught this exact batch.

## OI-172 — killing a backgrounded `safe_push` does NOT kill the push; it keeps running and can land (P1)

- **Status**: CLOSED
- **Blocked on**: nothing — option 2 shipped 2026-09-10
- **Verified**: 2026-09-10 — option 2 shipped. `safe_push.sh` writes a terminal record and `scripts/push_result_lib.dart` reads it; all three outcomes confirmed end-to-end against a real remote (LANDED exit 0, FAILED exit 1, UNVERIFIED exit 2 with an empty `remote_sha`), plus a mid-flight `STARTED` record carrying a live pid. 51 assertions across three files, mutation-proven on 15 legs. Original 2026-09-07 finding: a backgrounded `safe_push.sh` was reported by the harness as `status: killed`; its process (PID 86281) was **still alive**, still holding `.git/.safe_git_op.lock` (`holder` file: `pid=86281 op=safe_push`), and it subsequently completed the full suite and **landed the push** — `[safe_push] OK -- origin/main now at 493d230b… (matches local)`
- **Identified**: 2026-09-07
- **Symptom**: the harness's kill terminates the *wrapper* it spawned, not the shell script's own process tree. A reader who trusts "killed" concludes the push did not happen. If they then start a second push, two pushes race one lock; if they conclude the remote is unchanged, they are asserting something they did not check.

- **What saved it this time**: the lock. A second `safe_push` would have found `.safe_git_op.lock` held by a LIVE pid and refused. So the failure mode is not corruption — it is a **false belief about production state**, which is the same class as `feedback_git_landing_verification.md`'s "git said OK but it didn't land", inverted: here the tool said FAILED and it did land.
- ⚠ **This already has a documented sibling**: that memory file records "a killed push landed anyway and reddened main". The new information is the MECHANISM — the pid survives the harness's kill, and the lock's `holder` file is the way to find out.

- **Options**:
  1. Document only: after any killed/interrupted git operation, read `.git/.safe_git_op.lock/holder` and `kill -0` the pid before concluding anything. (This is what worked.)
  2. Have `safe_push.sh` write a terminal result file (`.claude/.last_push_result`) with `LANDED|FAILED|UNVERIFIED` + the sha, so a caller has a machine-readable answer that survives losing the stdout.
  3. Trap `SIGTERM`/`SIGINT` in the wrapper so a kill releases the lock and records `INTERRUPTED` — ⚠ but NOT so it aborts the push mid-flight, which would be worse.

- **Recommendation**: option 2. It also fixes the adjacent hazard that made this expensive — `safe_push.sh` prints its verdict to stdout, and a caller who appends `; echo $?` gets the ECHO's exit code, not the script's (CLAUDE.md §4.9 documents that footgun; it fired again this session and made a FAILED push read as exit 0). A result file cannot be destroyed by shell composition.

- **RESOLUTION (2026-09-10)**: option 2 shipped, with **two deliberate deviations from the text above**, both recorded because the board is the thing future-me will read:
  1. **The path is `$(git rev-parse --absolute-git-dir)/.safe_push_result`, NOT `.claude/.last_push_result`.** The option as written would have been the **fourth** instance of "a tool wrote a gitignored file into a worktree and made it permanently unretirable" (`docs/diagnoses/INDEX.md:45`, diagnose `b4d7e9`, OI-128) — `retire_worktree_lib.dart` treats any unlisted gitignored path as PRECIOUS, so it would also have owed that list TWO entries (the file and its `.tmp` mirror). Inside `.git` it is invisible to `git status --ignored` and cannot trip the predicate at all. `--absolute-git-dir` rather than `--git-dir` because the latter is **relative** in the primary worktree. Per-worktree, matching `_git_lock.sh`'s own key, so the existing lock already serialises writes — `--git-common-dir` would be one shared path with no such serialisation, since the lock is keyed on `--git-dir` and two linked worktrees can push concurrently.
  2. **The reader is CODE, not prose** — `scripts/push_result_lib.dart`, pure parse + classify. Plan review round 3 caught that a prose contract's test had to invent its own reader, making it circular: it could only prove a stand-in agreed with prose by the same author. Same pure-lib/own-test split as `ci_reconcile_state_lib.dart`.
- **The record also answers the in-flight question, which a terminal-only file could not.** A `STARTED` record carrying the pid is written before the push, so the 2026-09-07 scenario — process still running, no verdict yet — reads as `cat` + one `kill -0`. An earlier draft of this fix claimed it would have replaced a whole `ps` forensics pass; that was wrong for this incident's timeline and the design was widened rather than the claim kept.
- **Found while fixing it, and fixed in the same batch**: `safe_push.sh:75`'s own guard was inert. Plain `git rev-parse <unresolvable>` prints the NAME to **stdout** and exits 128, so `LOCAL_SHA` became the literal branch string, the `-z` check never fired, and the script pushed a bogus refspec instead of printing "could not resolve local ref". Now `--verify --quiet`, which prints nothing on failure and resolves real branches and tags identically. Surfaced by the new abort test, not by reading.
- **Residues, neither fixed, both now visible**: a `kill -9` still leaves no record (the same limit `_git_lock.sh`'s trap has — which is exactly why an absent record must read UNVERIFIED, never FAILED); and a **tag** passed where a branch is expected still gets a wrong `FAILED`, because `probe_remote_sha()` hardcodes `refs/heads/$BRANCH`. The record carries `verified_ref` so a reader can SEE the probe used the wrong namespace, but the verdict is still wrong. Zero call sites pass `--tags` today. Option 3 (trapping SIGTERM) remains **rejected**, as the entry itself argued.
- Diagnose `docs/diagnoses/2026-09-10-safe-push-outcome-not-recorded-a7f3c1.md`; plan review `docs/plan-reviews/oi172-push-result-file.md` (3 rounds).

## OI-178 — pg_cron SQL jobs are structurally invisible to the alerting stack: `cron_call_log` is written only by Edge Functions (P1)

- **Status**: CLOSED (2026-09-27, `ops-alerting-b2a`) — diagnose `b4c8e2` + `f7a3d2`
- **Blocked on**: none
- **Resolution**: two new pg_cron alerts, applied live — `alert_sql_job_failures` (migration 145, jobid 46, hourly) reads `cron.job_run_details` for `status='failed'` rows; `alert_cron_job_silent` (migration 146, jobid 47, hourly) reads `cron.job` + `cron.job_run_details` for jobs stopped being launched or switched off. Together they cover both aggravations this entry named: `return_message = "1 row"` hiding retention volume is now filed separately as [[OI-251]] (not this entry's scope — that is disk-observability, not run-visibility), and the kill-switch-with-no-run-row gap is closed by 146's INACTIVE (warn) arm. Residual gaps this fix does NOT close, filed separately: self/correlated silence and the `cron.log_run` dependency ([[OI-250]]). Design converged after 4 rounds (145) / 3 rounds (146) of independent plan review plus an accepted B-pass (`docs/plan-reviews/ops-alerting-b2a.md`).
- **Verified**: 2026-09-10 — `cron_call_log` holds **1,080 rows across 16 distinct `function_name`s**, and **0 rows** for any of `jrd_retention_daily`, `client_errors_retention_daily`, `jrd_vacuum_daily`, `client_errors_vacuum_daily`. All four are live and `active=true` in `cron.job` (jobids 33–36).
- **Identified**: 2026-08-16 · Hermes L31-F2, same pass as [[OI-177]].
- **The mechanism**: pg_cron records every run in `cron.job_run_details`. This project's alerting reads `public.cron_call_log`, which is written **only** by `_shared/cron_telemetry.ts` — i.e. only by Edge Functions. A cron job whose command is pure SQL therefore emits nothing any alert reads, no matter how it fails. `alerts/_thresholds.yaml` has no retention/vacuum/disk entry at all.
- ⚠ **Two aggravations that make manual inspection useless as a fallback**:
  - `return_message` is `"1 row"` for BOTH retention jobs (verified live) — that is the wrapping SELECT's row count, not the DELETE's. **Reading it cannot distinguish 29,029 rows deleted from 0 deleted.**
  - the documented kill switch (`UPDATE cron.job SET active = false`) writes **no run row at all**, and Gate 31 reads migration files rather than live `cron.job.active` ([[OI-177]]), so a job left switched off is noticed by nothing, anywhere.
- ⚠ **The migration's own header rejects "a human remembering to run it" as a mitigation, and then adopts exactly that.** Worth reading before designing the fix: the gap is not an oversight, it is a mitigation that was argued against and then relied on.
- **Blast radius**: `supabase/migrations/**` — content-classified; a `SECURITY DEFINER` body forces **catastrophic**, so classify the written file, never the planned path (§4.9).
- **Class**: `feedback_observability_silent_drop` + `feedback_bad_news_vs_no_news` — a failing job and a job that never ran are the same observation here: nothing.

## OI-181 — nothing catches a MISSING plan-review record at merge time; both prechecks miss the plain absent case (P1)

- **Status**: CLOSED (2026-09-19, `gate-integrity`) — diagnose `b7e2d4`
- **Blocked on**: none
- **Verified**: 2026-09-19 — `scripts/safe_merge.sh:235-` classifies the three-dot `refs/heads/main...refs/heads/$BRANCH` range with the real classifier and WARNS (advisory; `NO plan-review record` / `unwinding this merge`) when the tier is ≥ account and `git show $BRANCH:docs/plan-reviews/<slug>.md` is empty — the keystone gate's own predicate (`check_plan_review_record_exists.dart:617-620`) mirrored BEFORE the merge; one `NOTE:` when the classifier yields no tier for a non-empty path list; every other failure path silent; the gate's version-bump exemption deliberately NOT mirrored (OI-222). `test/scripts/safe_merge_test.dart` 12 → 15; 3 mutations = 4 reds (block deleted 1, case arm widened 2, three-dot → two-dot 1; the last re-run by hand by the coordinator). Third instance closed (2026-08-30, `dcb94a93` 2026-09-10, `0768a0ce` 2026-09-19).
- **Verified (pre-fix, kept)**: 2026-09-10 — live, by causing it. Branch `hipri-parity` (blast-radius `account`, `supabase/functions/**`) was merged as `dcb94a93` with no `docs/plan-reviews/hipri-parity.md`. Neither merge-time guard fired. The warning arrived from `git_safety_hook.dart` at PUSH time — after the merge — and CI's keystone gate reads the record from the tree AT the merge commit, so no later commit can repair that commit's evaluation.
- **The two-sided gap, and why "there are two prechecks" reads like coverage**:
  - `scripts/safe_merge.sh` warns when a record CLAIMS `bpass: accepted` while its `bpass_review:` file lacks `verdict: accepted`. It says nothing when the record is **absent entirely** — its whole predicate starts by reading a file that is not there, and every failure path falls through silently BY DESIGN (advisory, must never wedge the only path onto main).
  - `scripts/git_safety_hook.dart` DOES detect the missing record — and runs on `git push`. By then the merge commit exists and is immutable for this purpose.
  So the case that is easiest to hit (forgot the record entirely) is the one case checked only after it is too late to fix cheaply. CLAUDE.md §7 already documents the push-time timing as a known limitation of that hook; what is NOT documented is that `safe_merge.sh` does not cover the absent case either.
- ⚠ **Cost, measured not estimated**: a red `main`. The repair for a merged-without-record branch is a `git reset --hard` unwind, which §7 records costing a full cycle on 2026-08-30 — the same shape, six weeks apart.
- **Proposed repair**: extend `safe_merge.sh`'s existing precheck with the absent-record case — it already computes `recordSlug(branch)` and already reads `git show "$BRANCH:<path>"`, so this is a `git cat-file -e` on a path it has in hand. Keep it ADVISORY for the same reason the rest of that script is: a hygiene guard must never be the thing that blocks landing work. An advisory warning BEFORE the merge is worth more than a hard block after it.
- ⚠ **Do not "fix" this by making the hook block the push** — that is the wrong end. The push-time check is already correct and already fires; the problem is that merge time has no equivalent.
- **Blast radius**: `scripts/**` is individually pinned `platform`; needs its own test (`test/scripts/safe_merge_test.dart` already exists and its fixture commits the record ON THE BRANCH deliberately — extend it with an absent-record leg) plus mutation proof.
- **Class**: `feedback_gates_unsatisfiable_at_merge` + `feedback_green_check_input_set_width` — two guards whose union looks total and whose intersection with "record absent, before the merge" is empty.

## OI-183 — `enforce_vision_analysis_daily_limit`'s channel guard is NULL-unsafe, unlike its two siblings (P3, dormant)

- **Status**: CLOSED (2026-09-13, `oi153-pro-media-caps`, migration 132) — OI-153 Unit F
- **Blocked on**: none
- **Verified**: 2026-09-13 — LIVE: `pg_get_functiondef` shows the guard as
  `IF NEW.channel IS NULL OR NEW.channel NOT IN ('scan_meal', 'cart_auditor') THEN`
  (migration 132 applied 07:28:48 IST, cloud version `20260913015848`);
  `test/sql/oi153_pro_media_caps_live_verify.sql` Part B ran green inside a
  rolled-back transaction — a NULL-channel insert leaves the `vision_analysis`
  ledger row untouched while a `scan_meal` control consumes one unit — and
  the DISCRIMINATION run (migration 129's body restored in the same rolled-back
  transaction) turned that probe RED, so the probe measures 132 and not
  nothing. SOURCE: `cap_triggers_use_usage_counters_test.dart` "every channel
  guard is NULL-safe" pins the `IS NULL OR` arm on the vision trigger and
  `IS DISTINCT FROM` on the two siblings; mutation M12 (the arm removed from
  132) reddens exactly that test, 1/11.
- **CLOSED BY**: migration 132 (`132_vision_trigger_null_channel_guard.sql`)
  — migration 129's vision body verbatim with the one guard line made
  NULL-safe. Shipped as OI-153 Unit F on the founder's 2026-09-12 apply-go,
  in the same apply commit as migration 131. Still dormant at closure (0
  NULL-channel rows), which is the point: the sibling asymmetry was the
  shape a future writer copies.
- **Was** (retained for provenance):
- **Verified (at filing)**: 2026-09-11 — read the live trigger body directly; confirmed
  `ai_coach_interactions.channel` is nullable (`information_schema.columns`)
  and holds 0 NULL rows today (live count query)
- **What**: `enforce_vision_analysis_daily_limit`
  (`supabase/migrations/129_cap_triggers_use_usage_counters.sql:149`) guards
  its early-return with `IF NEW.channel NOT IN ('scan_meal', 'cart_auditor')
  THEN RETURN NEW; END IF;`. Its two siblings in the same migration use the
  NULL-safe form instead: `IF NEW.channel IS DISTINCT FROM 'app' THEN` (chat,
  line 99) and `IF NEW.channel IS DISTINCT FROM 'food_text_analysis' THEN`
  (food_text, line 183). In Postgres, `NULL NOT IN (...)` evaluates to NULL,
  and PL/pgSQL treats a NULL `IF` condition as false (the branch is NOT
  taken) — so a row with `channel IS NULL` does not take the early return and
  falls through to `consume_quota('vision_analysis', ...)`, unlike the other
  two triggers, which correctly early-return for any non-matching value
  including NULL.
- **Consequence**: dormant today (0 NULL-channel rows exist, and nothing in
  `lib/` or any Edge Function writes a NULL channel deliberately), but any
  future write path that omits `channel` would silently consume a vision-
  analysis quota unit for a row that was never a vision request, and could
  eventually raise `vision_analysis_daily_limit_reached` for an unrelated
  insert.
- **Surfaced by**: `docs/audit/oi162-slice4-channel-enumeration.md:66-73`
  (OI-162 slice 4's own channel census), which correctly identified and
  labelled the class (`guard_without_its_mirror`) and correctly assessed it
  as dormant and out of scope — but never minted an OI for it, unlike the
  sibling out-of-scope discovery from the same review round (OI-182), which
  was filed properly. Caught by slice 4's own B-pass review (Finding 2 —
  the file is hash-named and was renamed three times as the batch grew;
  `docs/plan-reviews/oi162-slice4-windowed-counters.md`'s `bpass_review:`
  field is the stable pointer to it), which is the correct
  outcome but should not have been necessary — a dormant defect found during
  a batch's own investigation should not depend on a later reviewer
  re-reading prose to be rediscovered.
- **Proposed repair**: `IF NEW.channel IS DISTINCT FROM 'scan_meal' AND
  NEW.channel IS DISTINCT FROM 'cart_auditor' THEN RETURN NEW; END IF;` (or
  equivalent NULL-safe rewrite) via `CREATE OR REPLACE FUNCTION`, same shape
  as migration 129's own two correct siblings. Mechanically trivial; treat
  as its own reviewed unit since it touches a live cap trigger, not a
  drive-by edit.
- **Blast radius**: `supabase/migrations/**` — platform tier (live Postgres
  trigger function).
- **Related**: OI-162 (parent), OI-182 (sibling out-of-scope finding from the
  same review round, filed correctly the first time).

## OI-189 — Edit-Profile regen now stops at `plan_end`, so orphan rows past it keep OLD-GOAL workouts after a goal change (Q7 from the OI-166 review, dropped by the Unit 2 re-plan) (P2)

- **Status**: CLOSED (2026-09-13, `oi189-plan-end-bound`) — diagnose `b9e4d1`
- **Blocked on**: none — founder decided 2026-09-12: option (b), widened to a sweep on BOTH regen paths (D2: user-placed rows past `plan_end` are swept too); the restore residual stays on OI-174 (D1)
- **Verified**: 2026-09-13 — closed by `oi189-plan-end-bound`: `test/contracts/oi189_plan_end_bound_behavioral_test.dart` 27/27 (12 behavioural through the real plan()→cache()→execute() path + 9 source pins incl. B-pass B-1's sim push pin + 6 unit tests on the extracted phaseNote()/phaseDayLabel()), 22 mutation legs each reddened; both prod censuses (plan_json + scheduled_workouts, 10 users, 369 rows each) → 0 rows past `plan_end`
- **Identified**: 2026-09-06 as **Q7** in OI-166's plan review (round 3), parked on the OI-166 entry *"because an open question inside a document under rewrite has no owner"* — and then lost anyway: the Unit 2 re-plan (v4→v10), nine review rounds and the B-pass contain **zero** mentions of it (`grep -c 'Q7\|orphan rows\|refresh regression'` over the plan, diagnose `d7f3b2`, the record and rounds 5-9 → 0). Filed as its own number 2026-09-12 by the post-ship audit.
- **Mechanism (verified)**: writer B (`WorkoutScheduleReadService.generateAndScheduleFromDate`, called from `edit_profile_screen.dart:2029` via `workout_schedule_service.dart:118`) has ALWAYS deleted only `today..planEnd` (`workout_schedule_read_service.dart:362`, unchanged since before Unit 2). Before Unit 2 its WRITE loop laid out 4 weeks from the regen date regardless of `plan_end` (`for (int week = 0; week < 4; week++)` at old `:435`) — which is exactly how OI-174's orphan rows past `plan_end` were CREATED, and which also meant a goal change REWROTE any orphans that already existed. Unit 2 bounded the write loop at the stored `plan_end` (`:489 … date.isAfter(effectivePlanEnd) → skip`). Net effect: B no longer manufactures orphans (good), but orphans manufactured earlier are now neither deleted nor rewritten by an Edit-Profile regen, so after a goal change they keep the OLD goal's workouts. They stay user-visible for as long as OI-174 says orphans live (`isPhaseExpiredFrom` keeps the phase looking un-expired while any row exists on-or-after today).
- **Scope, so it is not over-read**: writer C (`RegeneratePlanPlanner.plan`, the coach's `switchGoal` / `regeneratePlanBlock`) is NOT bounded at `plan_end` — it still writes its requested `weeks` from today (no `plan_end` reference in `regenerate_plan_planner.dart`), so the coach's switch-goal refreshes the same rows it always did. C therefore also still CREATES orphans past `plan_end`; that half belongs to OI-174, not here.
- **Options** (carried verbatim from the round-3 question, plus what Unit 2 changed about them):
  1. **(a) Accept until OI-174's prune** — leaves stale forward workouts after an explicit goal change for the lifetime of the orphans. Cheapest; contradicts what the user asked for.
  2. **(b) Extend B's DELETE range past `plan_end` to cover existing forward rows** — i.e. OI-174's prune scoped to the rows this one regen is replacing. The delete loop at `:362` is the single site; the write loop stays bounded. "Rows this regen is replacing" is a smaller claim than a global prune. **Lean: (b)**, unchanged from round 3.
  3. A THIRD option Unit 2 makes available: since B now stamps `plan_end`-bounded rows and C does not, unify the two under OI-190's de-duplication and decide the horizon ONCE there. Only worth it if OI-190 is picked up first; otherwise (b) stands alone.
- **Regression test owed with the fix**: seed orphan rows dated `plan_end+1..plan_end+7` carrying goal X, run an Edit-Profile regen with goal Y, assert the rows are (b) deleted or (a) explicitly still X and documented as such — the behavioural file for Unit 2 (`oi166_unit2_regen_content_cycling_behavioral_test.dart`) seeds the same Hive boxes and is the natural home.
- **Blast radius**: `lib/core/services/**` default → `account` (`docs/blast_radius.yaml:326`); no schema, no EF.
- **Related**: OI-166 (parent, still OPEN on OI-175), OI-174 (the orphans' existence + prune design — this is the *content* of those rows, that is their *lifetime*), OI-175, OI-190.
- **CLOSED 2026-09-13 by `oi189-plan-end-bound` (diagnose `b9e4d1`)**: (1) writer C (`RegeneratePlanPlanner.plan()`) now bounds every day at the stored `plan_end` by the same literal-date comparison B uses, and reports `totalWeeks` (bounded) / `requestedWeeks` / `phaseEndsOn` / `clearsPastPhaseEnd`; (2) one shared sweep `WorkoutScheduleReadService.sweepNonCompletedRowsPastPlanEnd` runs on B and on both coach commit sites — removes non-completed `schedule_*` rows of any type and `displaced_*` shadows past `plan_end`, keeps completed history, no-op unless BOTH window keys are stored; (3) every writer that sweeps or MOVES the window pushes `plan_json` immediately (B, both coach commits incl. the "nothing to write" branch, `redoWeek4`, and A only at its two phase-advance sites via `pushPlanWindow: true` — the reinstall/repair callers must NOT push, they would replace the cloud copy); `pushWorkoutPlanForSyncDomain` gained the `pausedForSimulation` guard. Five context-blind review rounds (plan v5) + a two-reviewer B-pass (`docs/reviews/oi189-plan-end-bound-bpass.md`) that fixed 3 more findings in-batch: the sweep now also honours `completed` on `displaced_*` shadows (not just `schedule_*` rows), the dev year-sim harness's end-of-run flush now pushes `plan_json` too (it never did — every in-loop push had been no-op'd by the very `pausedForSimulation` guard this unit added), and `_phaseNote`/`_dayLabel` were extracted from both diff-preview widgets into a shared `phase_note.dart` with 6 new unit tests (the two widgets' private copies had zero coverage). Residuals: OI-174 (cloud `scheduled_workouts` never pruned; restore writers unbounded; offline-advance revert window; a NEW fourth residual from the B-pass — a future-dated completed row keeps `isPhaseExpiredFrom` false), OI-190 (coach-card copy for the bounded case: EF `previewSummary` + `_executedMessage`).

## OI-195 — Gate 42 accepts any non-empty `behavioral_test_path:` / `presence_only:` text and never checks the cited file EXISTS (P3, gate gap, zero live violations)

- **Status**: CLOSED (2026-09-19, `gate-integrity`) — diagnose `c7d2e4`
- **Blocked on**: none
- **Verified**: 2026-09-19 — every `behavioral_test_path(_*)` value (comment-stripped; sibling `_cqrs` key at registry `:826` included) and every repo-shaped path inside `presence_only` prose / `presence_only_reason` blocks (block scalar, blank lines kept, or plain) is resolved on disk via ONE helper (`_missingOnDisk`, `FileSystemEntity.typeSync` — a DIRECTORY citation is valid; `File.existsSync` would have flagged `test/sql/` as missing, caught at integration). Real registry: `138 behavioral_test_path value(s) + 4 presence_only prose citation(s) resolved on disk`, 0 missing; positive control with 2 injected fakes → exit 1 naming exactly those two. `test/scripts/sot_behavioral_test_paths_gate_test.dart` 10 tests; 5 mutations = 12 reds; ledger promoted out of the grandfathered set. The tally now counts every `presence_only: true` line: **17 (10 also cite a behavioral path; 7 presence-only)** — the "7" the gate printed before, and the "6" CLAUDE.md rule 21 carried, both counted only the presence-only-WITHOUT-behavioral subset, which is the under-report OI-161 documents as its third instance.
- **Verified (pre-fix, kept)**: 2026-09-13 — `grep -n "existsSync\|File(" scripts/check_sot_behavioral_test_paths.dart` → only `docs/sot_registry.yaml` itself is opened; a census of the registry's 134 distinct `behavioral_test_path:` values found **0 missing** today (`test -e` over each), so this is a gap, not a live breach
- **What**: rule 21 says every SoT concept MUST have a `behavioral_test_path:` (or `presence_only: true` with a justification). Gate 42 enforces the FIELD is present and non-empty; it never resolves the value. A concept can cite a test that was never written — or, the case the OI-153 B-pass caught (its finding 2), a `presence_only:` justification can cite a live-verify SQL file that did not exist yet — and the gate is green. `check_sot_registry_parity.dart` DOES resolve writer/reader `file:` citations, so the asymmetry is within one registry: the writer/reader half is checked, the test half is not.
- **Why it is cheap and worth doing**: the fix is the same `existsSync` the parity gate already runs; the `presence_only:` prose is free text and should be scanned for repo-shaped paths (`test/…`, `docs/…`) the same way `check_sot_registry_citations.dart` scans diagnose-docs for identifier-shaped citations.
- **Blast radius**: `scripts/**` pinned platform (gate script); rule 24 applies (mutation-proven test + ledger entry).
- **Related**: OI-153 (found by its B-pass), OI-180 (the same registry's other silently-skipped field), `feedback_mistake_unverified_done_claims` (a path is a claim).

## OI-198 — pr-detection cron: repeated Gateway Timeout on paged_fetch (4x in 24h, 2026-09-13/14)

- **Status**: CLOSED · 2026-09-26 · no recurrence · branch `ci-green-batch-a`
- **Blocked on**: none
- **Verified**: 2026-09-26 — LIVE: 812 success / 0 non-success pr-detection rows in retained `cron_call_log` (earliest retained row 2026-09-14; the failures were 09-13). Closed on that evidence. The CAUSE (disk-IO starvation era, or migration 141's hourly-cadence change) is a HYPOTHESIS, not a finding. Note the 12-day-deep retention is itself a symptom of the failing `db_maintenance_nightly` job (filed separately 2026-09-26).
  PRIOR (kept verbatim): 2026-09-14, live query against `public.cron_call_log`
- **Identified**: 2026-09-14 · filed via mint_oi.sh from branch `telegram-admin-bot`
- **How found**: telegram-admin-bot's `/status` smoke test (Task 13, Step 5) reported
  "Cron failures (24h): 4" — unexpected against the naive assumption of a quiet cron
  schedule. Independently verified by re-running `founder_metrics_ops()`'s live SQL
  (`select count(*) from public.cron_call_log where started_at >= now() - interval '24
  hours' and (status = 'failed' or (status = 'started' and started_at < now() - interval
  '1 hour')))`) — matched the bot's reported 4 exactly, plus the underlying rows.
- **Evidence**: all 4 failing rows are `function_name = 'pr-detection'`, `status =
  'failed'`, `http_status = 500`, error `paged_fetch[pr-detection prs]: page 0 (rows
  0-999) failed: Gateway Timeout`, at 2026-09-13 19:30/20:45/21:30/23:45 UTC
  (request_ids `8c2ec592`, `052a49ab`, `b4ca04c1`, `7e2ce940`).
- **Scope note**: pre-existing production reliability issue, unrelated to the
  telegram-admin-bot batch's own code — `pr-detection` and its `_shared/paged_fetch.ts`
  usage are untouched by this branch. Out of scope to fix here; filed so it isn't lost.
  The consistent shape (page 0, rows 0-999, every failure) suggests the first page's
  query itself is timing out rather than an intermittent network blip — worth checking
  the `prs`-source query plan / row count before assuming it's transient.

## OI-204 — Full-rescan sync architecture (_syncExerciseLogs/_syncNutritionLogs) times out at 45s under growing history

- **Status**: CLOSED · 2026-09-19 · Both halves shipped in the
  `oi204-delta-sync` batch: exercise-log fingerprint-skip (`a44dafb5`, Task 2)
  and nutrition-log fingerprint-skip (Task 3, this commit — closes-diagnose
  `d3f8a6`). Extends the proven H1b Part A pattern
  (`sync_scheduled_payload_hash_index`) to both `_syncExerciseLogs` and
  `_syncNutritionLogs`: a sync-owned fingerprint index lets an unchanged
  key/slot skip its idempotent re-upsert instead of re-walking the entire
  historical log every coalesced pass. See
  `docs/diagnoses/2026-09-19-full-rescan-sync-timeout-d3f8a6.md` for the
  full root cause + fix + verification detail on both domains.
- **Blocked on**: none
- **Verified**: 2026-09-16, `client_errors` telemetry for user `d7a67a37` (founder's
  device) + live read of `lib/core/services/sync/sync_workout.dart:185-308` and
  the `_syncNutritionLogs` sibling in `sync_nutrition.dart`
- **Identified**: 2026-09-16 · filed via mint_oi.sh from branch `apk43-obs-fixes`
- **How found**: investigating APK +43 founder observations 1 (snack save fails)
  and 2 (AI coach stuck apologising). Neither symptom's own root cause is this
  bug, but `client_errors` showed a 25+ hour sustained pathology overlapping
  both windows: since 2026-09-14 ~23:06 IST, **424** `restore_op_done` events,
  **34×** 45s `TimeoutException` on `sync_exercise_logs`, **22×** on the
  generic `sync_service_restore_op_timeout` wrapper, **11×** on
  `sync_nutrition_logs`, plus one DNS failure and one Supabase PGRST002
  "schema cache… Service Unavailable" blip. Still ongoing as of the last query
  (2026-09-16 00:11 IST).
- **Root cause**: `syncWorkoutData()`/`syncNutritionData()` are the COALESCED,
  per-write fire-and-forget sync entries (`lib/core/services/CLAUDE.md`'s
  `SyncCoalescer` — fired after every `WorkoutWriteService.logExercise` /
  `NutritionWriteService.logMeal`). `_syncExerciseLogs` (`sync_workout.dart:185`)
  and `_syncNutritionLogs` iterate **every** Hive key with the domain prefix
  (`exlog_*` / `nlog_*`) — the ENTIRE historical log, not just what changed
  since the last sync — and `await`s an individual `.upsert()` network call
  per row, sequentially, inside the loop (`sync_workout.dart:287-308` for the
  summary row alone; per-set rows add more). No "unchanged since last sync"
  skip exists anywhere in this path. As the founder's historical log count
  grows, each coalesced pass takes proportionally longer; `restore_op_done`
  telemetry shows individual passes at 14-40s even on success, and `_safeRestoreOp`'s
  45s `restoreOpTimeout` ceiling (`sync_service.dart:2204`, added 2026-08-07 for
  a DIFFERENT class — an unbounded wedge, diagnose b7e4c1) now gets tripped
  routinely rather than only on a genuine network wedge.
- **Consequence**: every workout set or meal logged fires another full
  historical re-sync in the background; on this account it now frequently
  exceeds 45s and aborts (silently, from the user's perspective — `_safeRestoreOp`
  swallows the timeout and reports only to telemetry). Plausible (unconfirmed)
  contributor to APK +43 observation 1 (snack save) via device resource
  contention during the save window, though the actual observation-1 root
  cause was traced to a separate telemetry gap (see the `apk43-obs-fixes`
  branch's diagnose-docs for observations 1 and 2, shipped in this same batch).
- **Fix shape (not decided)**: real fix is incremental/delta sync — track a
  per-row "last synced" marker (timestamp, dirty-flag, or hash) so
  `_syncExerciseLogs`/`_syncNutritionLogs` only push rows that changed since
  their last successful sync, collapsing each coalesced pass from O(total
  historical rows) to O(rows changed). This is a platform-blast-radius change
  to `sync_fanout_workout_domain`/`sync_fanout_nutrition_domain` — a
  SoT-registered, contract-tested concept (`test/contracts/sync_fanout_contract_test.dart`,
  `docs/architecture/sync.md`) in the codebase's most heavily-guarded
  subsystem (writer/reader drift is the single most recurrent bug class here).
  Needs its own §4.11 gate-before-refactor + §4.12 ×2 plan review, not a
  same-batch patch.
- **Scope note**: founder explicitly scoped this out of the apk43-obs-fixes
  batch (2026-09-16) — document + file now, design + implement as its own
  dedicated follow-up.

## OI-206 — retire_worktree.dart's regenerable-ignored-paths allowlist is missing deno.lock

- **Status**: CLOSED · 2026-09-26 · already fixed in `8bf79dde` (2026-09-18) · branch `ci-green-batch-a`
- **Blocked on**: none
- **Verified**: 2026-09-26 — `'deno.lock'` is at `scripts/retire_worktree_lib.dart:255`; `8bf79dde` is an ancestor of `main`; `test/scripts/gitignore_classification_test.dart` pins every literal `.gitignore` entry into exactly one list. The board was never updated.
  PRIOR (kept verbatim): 2026-09-16, live read of `scripts/retire_worktree_lib.dart:236-303`
  (`regenerableIgnoredPaths`) — no `deno.lock` entry anywhere in the list —
  plus `.gitignore:140` (`deno.lock` is gitignored, 0 tracked files by that
  name per `git ls-files`) and a live check of the primary worktree, where
  `deno.lock` exists untracked (16,625 bytes, last written 2026-07-27),
  produced as a side effect of running Deno tooling and never committed.
- **How found**: while closing out plan-review round 2 on the apk43-obs-fixes
  batch, which added `deno check --node-modules-dir=none` runs against
  `tool-loop.ts` and `ai-proxy/index.ts` per CLAUDE.md's Deno mandate — each
  run leaves a fresh `deno.lock` in the worktree root.
- **Root cause**: the allowlist is exact-match-only by design (its own header
  comment records three prior review rounds each finding a P0 from looser
  matching), so it only protects paths someone has explicitly enumerated.
  `deno.lock` was never added — most likely because Deno itself was not
  installed on this machine until 2026-09-12 (CLAUDE.md's git-hooks section,
  Deno 2.9.6 via winget), so before that date no worktree could produce the
  file at all and the gap was latent rather than live.
- **Consequence**: CLAUDE.md now directs running `deno check
  --node-modules-dir=none supabase/functions/<fn>/index.ts` (and `deno test`)
  on every touched Edge Function before the commit. Both commands write
  `deno.lock` into the worktree root as a side effect. Any worktree that
  follows that mandate and then merges cleanly will report `KEEP` from
  `retire_worktree.dart` forever afterward — leg 3 (no non-regenerable
  ignored files) fails on a file that is, in fact, fully regenerable
  (`deno check`/`deno test` recreate it byte-for-byte from
  `supabase/functions/**`'s import graph). Same bug-class this exact file has
  already fixed twice before, for `.claude/.batch_close_state` (diagnose
  `b4d7e9`, OI-128's shape) and the `.claude/.ci_reconcile_pending.jsonl`
  pair — a tool that writes a new gitignored file into the worktree owes this
  list an entry, and the 2026-09-12 Deno adoption shipped without one.
- **Fix shape (not decided)**: add `'deno.lock'` as one more exact-match entry
  to `regenerableIgnoredPaths` (`scripts/retire_worktree_lib.dart:236`), with
  a comment citing this OI, plus a case in
  `test/scripts/retire_worktree_lib_test.dart` asserting
  `isRegenerableIgnored('deno.lock')`. Filed only, not implemented, per
  founder instruction (documentation-only batch).
- **Identified**: 2026-09-16 · filed via mint_oi.sh from branch `deno-lock-retire-fix`

## OI-209 — check_sot_registry_parity.dart's line_range parser is blind to bare (non-dash) entries -- 15 stale citations invisible, 14 predating cron-ai-removal in unrelated subsystems

- **Status**: CLOSED · 2026-09-26 · DUPLICATE of OI-180 (same line_range regex); its violation census moved onto OI-180 · branch `ci-green-batch-a`
- **Blocked on**: none
- **Verified**: 2026-09-26 — read side by side with OI-180; the survivor carries this entry's content (see its 2026-09-26 UPDATE).
  PRIOR (kept verbatim): 2026-09-16, B-pass on the cron-ai-removal batch
  (`docs/reviews/247d945d1ba0-review.md` Finding 4) plus independent
  re-verification. `scripts/check_sot_registry_parity.dart`'s block-form
  parser (`blockRegex`) requires a dash-separated `line_range: N-M` —
  `grep -cE "^\s*line_range:\s*[0-9]+\s*$" docs/sot_registry.yaml` finds
  **30** bare-number entries the gate has never checked at all. Widening
  the regex to accept a bare `line_range: N` as a 1-line range (the same
  convention the file's own `ist_sites` inline-map parser already applies
  for `line: N`) surfaces **15** stale-line-range errors, spanning
  `lib/core/services/phase_progress_reconciler.dart`,
  `lib/core/services/sync_service.dart` (x2),
  `supabase/functions/streak-guardian/index.ts`,
  `lib/features/auth/screens/sign_in_screen.dart` (x3),
  `lib/core/services/supabase_service.dart` (x4),
  `lib/features/profile/services/notification_inbox_service.dart` (x2),
  `lib/core/services/day_rollover_service.dart` — confirmed via
  `git diff main...cron-ai-removal -- docs/sot_registry.yaml` that NONE of
  these 15 registry entries were touched by this batch's diff, i.e. all 15
  predate this branch. The one entry this batch's own review actually
  named (`streak-guardian/index.ts`, `line_range: 214`, method
  `streakDays`) was corrected directly in the same batch
  (`docs/sot_registry.yaml`, now `264`, matching
  `grep -n "const streakDays" supabase/functions/streak-guardian/index.ts`
  → line 264) — trivial, verified, no gate-behavior change required. The
  other 14 are unrelated to cron-ai-removal (auth, sync, notification
  inbox, day rollover) and were deliberately NOT fixed in that batch —
  see Scope note.
- **Scope note**: `check_sot_registry_parity.dart` runs UNCONDITIONALLY in
  the pre-commit gate loop (`scripts/pre-commit.sh:324`, `for GATE in
  scripts/check_*.dart`, not in the case-skip allowlist), on every commit
  in the whole repo, with no arguments (hard-fail mode, not
  `--warn-only`). Widening the parser without first fixing all 15 exposed
  violations would fail pre-commit for every future commit until they
  are all cleared — a repo-wide blocking-gate regression wildly out of
  proportion to a "remove Gemini calls from cron functions" batch, and
  touching 5 subsystems that batch never opened a single file in. Reverted
  the parser widening from the worktree rather than commit it half-done
  (`git checkout -- scripts/check_sot_registry_parity.dart`); filed here
  instead per precedent OI-207 (same shape: a review found stale
  `sot_registry.yaml` citations predating the batch that found them, filed
  separately rather than folded in).
- **Suggested fix**: (1) widen the parser per the diff already drafted and
  reverted (accept a bare `line_range: N` as `N-N`); (2) fix the 14
  newly-exposed pre-existing stale citations, most likely across several
  small, unrelated commits grouped by subsystem rather than one giant
  diff; (3) land the parser widening only once (2) is clean, so the gate
  never goes red for a pre-existing reason.
- **Identified**: 2026-09-16 · filed via mint_oi.sh from branch `cron-ai-removal`,
  during the self-triggered `/code-review` B-pass required before merge
  (CLAUDE.md §4.3).

## OI-223 — check_migrations_live cannot pass by construction: 125/139 local migrations never registered live (75 founder raw-SQL applies) -- retire in favour of Gate 14 or redesign the matcher

- **Status**: CLOSED (2026-09-19, `gate-integrity`) — retired (no diagnose-doc: a deletion, not a `fix`/`bug`/`regression` commit)
- **Blocked on**: none
- **Verified**: 2026-09-19 — founder chose RETIRE. Six sites done: `scripts/check_migrations_live.dart` deleted; `docs/audit/gate_test_ledger.yaml` entry removed; `check_gate_scripts_wired.dart`'s `_allowList` entry removed (Gate 33 PASS on the real tree, 96 `check_*`, down from 97); the two case-skip lines removed from `pre-commit.sh` and `test.yml`; `test/contracts/phase_c_oi_closures_test.dart`'s OI-34 group INVERTED (asserts the file no longer exists, not deleted, so a reintroduction with no ledger/allowlist entry is caught — 58/58 green); `docs/runbooks/restore-drill.md` step 5 repointed at Gate 14 (`check_migrations_applied.dart`) + a manual cross-check note. Original verification kept below.
- **Verified (pre-retirement, kept)**: 2026-09-19 — exact run from the primary with the PAT: exit 1, `local migrations: 139, live migrations: 130`, `FAIL — 125 local migration(s) NOT applied live`; 14/139 prefix matches
- **Identified**: 2026-09-19 · filed via mint_oi.sh from branch `worktree-agent-a57ce47ba764ba91c` (gate-integrity batch, OI-155 unit)

`scripts/check_migrations_live.dart` compares every local `supabase/migrations/*.sql`
numeric prefix (139 distinct prefixes over 142 files; `all_*` skipped) against the live
versions the Management API lists at `/v1/projects/<id>/database/migrations` (`:58`). Its own header
(`:27-32`) admits the local→live matcher is a prefix HEURISTIC. It cannot pass by
construction: `backups/applied_migrations.json` records **75 `applier: founder`** raw-SQL
applies (25 `claude`), and a raw-SQL apply never registers a version in Supabase's
migrations table, so those files are "unapplied" to this gate forever. Only 14 of 139
prefixes match a live version.

Where it runs today: NOWHERE automated. Case-skipped in `scripts/pre-commit.sh:333` and
`.github/workflows/test.yml:243`; its allowlist prose in `check_gate_scripts_wired.dart`
claimed "runs in /build-apk skill Gate 14b" — `grep -ic 14b .claude/commands/build-apk.md`
→ 0, and build-apk's "first failure stops the build" would have stopped every full-gate
build had it been wired. Its ONLY documented runner is by hand
(`docs/runbooks/restore-drill.md:63`), where it fails. The OI-155 fix (gate-integrity
batch) replaces that prose with a machine-checked `GateRunner.manual('OI-223', …)` entry:
Gate 33 now re-verifies on every commit that THIS OI is still OPEN/IN_PROGRESS — closing
it without giving the gate a real runner (or deleting the gate) turns Gate 33 red.

**Recommendation: RETIRE.** Gate 14 (`scripts/check_migrations_applied.dart`) +
`backups/applied_migrations.json` already own "applied live", and the live matcher
contradicts the project's own raw-SQL apply history. **Retire checklist (six sites, all
in one commit):** delete `scripts/check_migrations_live.dart`; its
`docs/audit/gate_test_ledger.yaml` entry (`:391`); its `_allowList` entry in
`scripts/check_gate_scripts_wired.dart` (the stale-key mirror there FAILS if the file
goes and the entry stays); its case-skip lines `scripts/pre-commit.sh:333` +
`.github/workflows/test.yml:243`; the exists-assertion at
`test/contracts/phase_c_oi_closures_test.dart:81-85` (OI-34's "exists" pin — repoint it
to the retirement, do not just delete the group); and the by-hand invocation at
`docs/runbooks/restore-drill.md:63`. **Redesign alternative:** match by file CONTENT
hash against `backups/applied_migrations.json` (the ledger Gate 14 already validates)
instead of by live version prefix — then the gate would be a ledger-vs-disk check, which
Gate 14 already is, which is the argument for retiring.

## OI-224 — alert_cron_function_dead threshold unreachable, cron_call_log pruned at 7 days

- **Status**: CLOSED · 2026-09-26 · DUPLICATE of OI-179 (same predicate, same prune interaction) · branch `ci-green-batch-a`
- **Blocked on**: none
- **Verified**: 2026-09-26 — read side by side with OI-179; the survivor carries this entry's content (see its 2026-09-26 UPDATE).
  PRIOR (kept verbatim): 2026-09-20 — live on dedsavbjuwgarrhphgnl: `cron_call_log` `min(started_at)` 7.04 days back, alert has fired 0 times ever, `cleanup_cron_call_log()` body unchanged (still 7-day / global-newest-success)
- **Identified**: 2026-08-16 (Hermes pass, `debugging-stuck-issue-89b2e9`) — re-verified + filed 2026-09-20 via mint_oi.sh from branch `oi224-alert-cron-threshold`

`alert_cron_function_dead` (migration 110, `supabase/migrations/110_cron_silence_per_function_and_cleanup_null_guard.sql:112`)
fires on `days_silent >= 8`, where `days_silent` is computed from `MAX(started_at)`
over `public.cron_call_log` filtered to `status = 'success'` (`:107`). But
`cleanup_cron_call_log()` (`:30-47`, run daily as `cron_call_log_cleanup_daily`,
jobid 23, 03:30 UTC) prunes that same table to `started_at < now() - interval
'7 days'` (`:37`), sparing only the single newest success row and the single
newest row of any status — GLOBALLY, not per function.

The ceiling this creates: `days_silent` for ANY function can never exceed roughly
7 days plus the gap between two consecutive cleanup runs (~24h), because the row
that would prove a longer silence is deleted before the alert's next tick. The
`>= 8` threshold sits just past that ceiling — unreachable by construction, not
by bad luck. Verified LIVE, twice, six weeks apart (2026-08-16 and 2026-09-20):
`min(started_at)` in `cron_call_log` reached back 7.21 days on the first check
and 7.04 days on the second; `select count(*) from public.alerts where source =
'alert_cron_function_dead'` returns 0 both times. The alert has never fired once
since it was created (migration 110).

Consequence: the ONE alert designed to catch a single dead cron function (as
opposed to `alert_cron_silence`, which only catches a total fleet outage) cannot
ever fire. A function that silently stops succeeding — the exact scenario
`alert_cron_function_dead`'s own doc comment describes, "boot failure, a module
that fails to load writes NO cron_call_log row at all, and pg_cron still
reports success" — gets no alert, ever, regardless of how many days pass.

Two independent fixes, either sufficient alone:
- Lower the threshold below the achievable ceiling (`>= 6` would clear it with
  margin; `>= 8` needs either a longer cleanup retention or a per-function
  spare in `cleanup_cron_call_log` rather than one global newest-row).
- Make `cleanup_cron_call_log` spare the newest SUCCESS row PER FUNCTION_NAME,
  not one global newest-success row — this also closes a second latent gap:
  a function that has never once succeeded recently while others have keeps
  ZERO rows after cleanup regardless of the threshold, because the single
  global newest-success spare belongs to whichever function ran most recently.

Found by a Hermes pass (L1-F3) on `claude/debugging-stuck-issue-89b2e9`, a
branch whose own migration work (log-table retention) was independently
reconstructed and shipped to main as `121_log_table_retention.sql`
(OI-132/c8e5b3) before this branch was ever merged — this finding is the one
piece of that pass's output that did NOT get carried forward with the
reconstruction, and does not appear to have been independently found since.
The branch itself is being retired as superseded; this is the one live defect
worth keeping.

**Recommendation**: small, self-contained migration. Pick the threshold fix
(simplest, lowest blast-radius) unless the per-function-silent-forever gap
above is also worth closing in the same pass — if so, do the per-function
spare instead, since it fixes both.

## OI-234 — alert_edge_function_health never fires — 401s write no cron_call_log row, so its err_rate guard structurally never matches an auth outage

- **Status**: CLOSED · 2026-09-26 · DUPLICATE of OI-197 item 2 (EF auth-outage alert never fires) · branch `ci-green-batch-a`
- **Blocked on**: none
- **Verified**: 2026-09-26 — read side by side with OI-197; the survivor carries this entry's content (see its 2026-09-26 UPDATE).
  PRIOR (kept verbatim): never
- **Identified**: 2026-09-21 · filed via mint_oi.sh from branch `claude/next-aab-decision-d1227b`

## OI-235 — proactive_plateau_alert (~116s avg) and i-see-you-daily (~93s avg) run unusually long once daily — likely per-user loop instead of set-based query, needs Edge Function code review

- **Status**: CLOSED · 2026-09-26 · misattributed · branch `ci-green-batch-a`
- **Blocked on**: none
- **Verified**: 2026-09-26 — LIVE `cron.job_run_details`: both jobs run 0.1–1.3 s every day EXCEPT the two 2026-09-21 'job startup timeout' failures (1488 s / 1853 s, the e8b4a1 DB-starvation incident); 0 runs > 5 s otherwise. The ~116 s / ~93 s averages were one outlier each. Also: this metric times the pg_net DISPATCH, not the Edge Function runtime, so it never measured a per-user loop either way.
  PRIOR (kept verbatim): 2026-09-22, re-confirmed live by a B-pass review of the disk-io-audit-cleanup work (diagnose e8b4a1) (`select avg/min/max(extract(epoch from (end_time-start_time))) from cron.job_run_details join cron.job ... where jobname in (...)`) — both averages reproduced exactly (93.1s, 116.0s over 16 runs each). Distribution is genuinely bimodal, not uniformly slow: min=0.1s, max=1488.1s (~24.8min) for i-see-you-daily and max=1853.8s (~30.9min) for proactive_plateau_alert — most runs are fast and one outlier per job pulls the average up. Sharpens the likely cause: a conditional expensive path (e.g. a per-user loop that only fires under some condition) rather than a uniformly slow query.
- **Identified**: 2026-09-21 · filed via mint_oi.sh from branch `claude/next-aab-decision-d1227b`

## OI-242 — realtime_pro_gate_behavioral_test.dart flakes on full-suite CI run with a Box-not-found HiveError, passes clean in isolation

- **Status**: CLOSED · 2026-09-26 · fixed, diagnose `b3f8e5` · branch `ci-green-batch-a`
- **Blocked on**: nothing — closed.
- **Verified**: 2026-09-26 — ROOT CAUSE is NOT a cross-file state leak (the
  hypothesis below is refuted). `isPro()` starts `_downgradeLocally()` unawaited
  (`subscription_service.dart:480-483`); the test waited with `pumpEventQueue()`,
  a turn-bounded proxy racing an I/O-bounded chain. On a loaded runner the proxy
  won, the assertion read pre-downgrade state, and tearDown closed Hive under the
  still-running chain (the trailing Box-not-found). Reproduced DETERMINISTICALLY
  in-process: 2000 unawaited puts queued before `isPro()` ⇒ old wait RED 5/5,
  new `ProDowngradeWaiter` (`test/helpers/pro_downgrade_waiter.dart`, waits on
  `onDowngrade` :1213) green 3/3. Same fix applied to the expiry-banner and
  paused-guard files. Test: `test/contracts/pro_downgrade_waiter_behavioral_test.dart`.
  PRIOR (kept verbatim): 2026-09-22 — reproduced the CI failure signature exactly via
  GitHub Actions logs; ruled out as unrelated to the PR that surfaced it by
  running the file alone locally (9/9 green) and by confirming the same
  failure independently hit an unrelated merge's CI run too.
- **Identified**: 2026-09-22 · filed via mint_oi.sh from branch `claude/oi-batching-strategy-e5e359`

Found while checking CI on PR #37 (Batch B, a docs-only investigation commit
touching only `docs/audit/open_issues.md`/`OPEN_INDEX.md` — no Dart/Hive code
whatsoever). The "Unit Tests" job failed on
`test/contracts/realtime_pro_gate_behavioral_test.dart`'s "e4a7c9 — the
teardown half (an attached channel never re-enters the gate) THE SECOND BUG:
a downgrade fires onDowngrade" case:

```
Expected: true
  Actual: <false>
an expiry downgrade must release PRO-owned resources

[MigratedKey.delete] userBox expiresAt threw: HiveError: Box not found. Did you forget to call Hive.openBox()?
...
HiveError: Box not found. Did you forget to call Hive.openBox()?
  package:hive/src/hive_impl.dart 186:7           HiveImpl._getBoxInternal
  package:hive/src/hive_impl.dart 197:33          HiveImpl.box
  .../guarded_box.dart 341:20                     wrapUserScopedBox
  .../hive_service.dart 235:7                     HiveService.userBoxGuarded
  .../hive_service.dart 226:22                    HiveService.userBox
  .../user_repository.dart 159:23                 UserRepository.getProgress
  .../streak_progress_service.dart 246:46         StreakProgressService.resetToFreeCapOnLapse
  .../subscription_service.dart 1225:38           SubscriptionService._downgradeLocally
```

**This is genuinely NOT related to PR #37's diff** — a docs-only merge
cannot affect this code path. Checking `main`'s own recent CI history
(`gh run list --branch main`) confirms it's flapping independently of any
single PR: the merge-to-main run for PR #34 (`024d7a82`) also FAILED, the
merge-to-main run for PR #36 (`e7733cb8`, in between) PASSED, and this
PR #37 run failed again on the exact same test. **Confirmed NOT
reproducible in isolation**: `flutter test
test/contracts/realtime_pro_gate_behavioral_test.dart --exclude-tags golden`
run alone, locally, against current `main` — all 9 tests pass, INCLUDING the
exact case that failed on CI. Re-running the failed CI job (`gh run rerun
--failed`) is the practical workaround used so far and it clears the check,
consistent with order/state-leak-dependent flakiness rather than a
deterministic regression.

**Hypothesis, not yet confirmed:** some earlier test file in the full
`test/` suite run leaves global/static state (a Hive box left open, or a
singleton — `SubscriptionService`/`HiveService`/`UserRepository` are all
involved in the failure's call chain) that this test's `setUp`/`tearDown`
assumes is clean. This is the SAME general class CLAUDE.md's own
common-pitfalls table already documents for GoogleFonts/`path_provider`
box-lifecycle races and for concurrent-session Hive temp-dir contention —
but this instance reproduces WITHIN a single suite run on an isolated CI
runner (no concurrent session possible there), so it is a distinct,
narrower case: ordering/state-leak between test FILES in one process, not
cross-process contention.

**Recommendation**: (1) Bisect by running larger and larger prefixes of the
full `test/` suite (or binary-search which OTHER file, run immediately
before this one in suite order, causes the box to be left in the state that
trips `userBoxGuarded`) to find the actual leaking test. (2) Once found, fix
via proper `tearDown`/`tearDownAll` box closure in the leaking file, or make
this test's own `setUp` more defensive (re-open/re-verify the box it needs
rather than assuming a clean slate). (3) Short-term mitigation already in
use: `gh run rerun --failed` clears it reliably when it fires — acceptable
for now given it does not block any specific PR's own correctness, but
should not become a standing habit given CLAUDE.md rule 20's ban on treating
CI flakiness as permanently acceptable.


## OI-135 — 60 of 125 migration-ledger hashes do not match their files, and nothing recomputes them (P2)

- **Status**: CLOSED (2026-09-29, `migration-ledger-integrity`): Gate 39 now VERIFIES every ledger hash. A hash is valid iff it equals the sha256 of the file under its LF **or** CRLF form, so the 56 entries hashed on a Windows CRLF working copy stay byte-for-byte as recorded (no re-stamp — they are as-applied records). The 5 genuine drifts (057, 069, 070, 108, 123) are grandfathered BY NAME with a PINNED sha (`grandfatheredLedgerHashDrift`), so a further edit still fails and a pin that starts matching fails as stale. Founder call on the 5 was taken as the recommended default (pin, do not re-stamp) and flagged for veto at merge. Limits stated in `supabase/migrations/CLAUDE.md`: catches a forgotten re-stamp, not a deliberate edit + re-stamp. Tests: `migration_ledger_hash_lib_test.dart`, `check_applied_migrations_ledger_e2e_test.dart`; 9 mutations run (`gate_test_ledger.yaml`).
- **Blocked on**: nothing technical. The fix shape is settled (below); what it needs is a decision on whether to backfill the 60 or grandfather them by name.
- **Verified**: 2026-09-26 — RECOMPUTED by the coordinator: 147 hashable ledger entries, **61** mismatches, of which **56** equal sha256 of the file with LF→CRLF (hashed on a Windows CRLF working copy — content-identical) and only **5** are genuine content drift: 057, 069, 070, 108, 123.
  PRIOR (kept verbatim): 2026-08-20 — measured, not estimated. Recomputed sha256 for every entry in `backups/applied_migrations.json` against its `supabase/migrations/*.sql` file: **125 entries → 64 match, 60 mismatch, 1 non-hash sentinel (120b, deliberate)**.

`backups/applied_migrations.json` records a `hash` per applied migration. Its documented purpose
is drift auditing — "recompute hashes on drift", per `applied_migrations_parity_test.dart:36`.
**Nothing recomputes them.** `check_applied_migrations_ledger.dart` requires the `hash` KEY to be
present (`_requiredKeys`) and never looks at its value; no other gate reads it. So the field has
been decorative since it was introduced, and has silently drifted on 48% of entries.

**Found by the round-2 review of `claude/oi-pending-hold-weeks-1od97o`**, which correctly flagged
migration 120's hash as stale — I had updated it in one commit and then edited the file again in
the next, invalidating it. That instance is fixed. The finding only became interesting when the
count was checked: 120 was not special, it was the 61st.

**Why it drifts by construction:** the hash tracks the FILE, and migration files legitimately get
edited after they are applied — corrected comments, added rollback blocks, clarified headers. Every
such edit invalidates a hand-maintained hash, and nothing notices. A hash maintained by memory
across a repo this size will always converge on wrong.

**Fix shape:**
1. A gate that recomputes sha256 for every ledger entry naming a real file and fails on mismatch.
   It must skip entries with no file by design (120b's `unverifiable:no-artifact` sentinel) and
   entries hand-applied outside the migration system (119).
2. The 60 existing mismatches get **enumerated by name** as `grandfathered:` in that script — a
   terminal exemption, exactly the precedent `check_gate_test_ledger.dart` set for its 84
   pre-2026-08-10 gates, and explicitly NOT a deferral. Membership by name, not by date.
3. Mutation-prove it per rule 24 and add its `gate_test_ledger.yaml` entry.

**Deliberately NOT bundled into the batch that found it.** Adding a hard-failing gate with 60
pre-existing violations to a merge-blocking step would be a ship-stop for a hygiene problem — the
same error class as the 2026-07-25/26 required-status-checks incident. The one instance that batch
caused is fixed in it; the class is filed here.

---

**UPDATE 2026-09-26 (backlog triage + `ci-green-batch-a`):** The decision shrinks from 'grandfather ~60' to: hash LF-normalised content, re-stamp the 56 (provably content-identical), and a FOUNDER call on the 5 genuine drifts (grandfather by name or re-stamp after review). A raw-byte gate would disagree between the Windows laptop and Linux CI — normalise first. Pairs with OI-137 (hash shape) and OI-163 (header gate).

## OI-137 — the migration-ledger gate checks that `hash:` EXISTS, never that it is a hash; a literal `%s` passed it (P2)

- **Status**: CLOSED (2026-09-29, `migration-ledger-integrity`): step 1 (shape) and step 2 (value) both shipped with OI-135. `hash` must be `sha256:<64 hex>` or an `unverifiable:<reason>` sentinel; a sentinel is legal only when the migration has no `.sql` of its own (`120b`, `123b`), and a sentinel beside an existing file fails so it cannot become the new escape hatch. A literal `sha256:%s` now fails (pinned by both the lib test and the gate e2e).
- **Blocked on**: nothing technical. Same grandfather-or-backfill decision as OI-135 — 60 of 126 entries already carry hashes that match no artifact, so a strict flip is a ship-stop until they are recomputed or enumerated by name.
- **Verified**: 2026-08-20 — reproduced, not inferred. The entry for migration `121` was written with `"hash": "sha256:%s"` — an unsubstituted Python format placeholder. `dart run scripts/check_applied_migrations_ledger.dart` reported PASS. Caught by the B-pass on the same commit, and corrected there to `sha256:ac8c01a26e32…`.

`scripts/check_applied_migrations_ledger.dart:26` is the whole story:

```dart
const _requiredKeys = ['migration', 'applied_at', 'hash', 'applier'];
```

The gate asserts every entry HAS the four keys. It never looks at what is in them. So
`sha256:%s`, `sha256:`, `TODO`, or the empty-ish `sha256:x` all satisfy it identically, and the
field that exists to attest replay fidelity attests nothing.

**Why this one is worth a number rather than a quiet fix.** It is the third instance in two days
of the same shape — a gate green because it checks the presence of a thing rather than the thing
(OI-132: Gate 31's input could not see a fileless migration; OI-136: Gate 40 "validates" YAML it
never parses). And it landed *inside the commit whose own note explains why a meaningless hash on
this entry must not happen*, which is as close to a controlled demonstration as this class gets:
the author knew the failure mode, wrote it down, and still shipped an instance of it past the gate
in the same file.

**Fix shape:** two cheap checks, one strict and one advisory.
1. Shape: `hash:` must match `^sha256:[0-9a-f]{64}$` OR a documented sentinel string (the `120b`
   entry deliberately carries one, because a fileless entry has nothing to hash — see its note).
   That alone would have caught `%s`, and costs nothing.
2. Value: where a `.sql` file exists for the migration, recompute its sha256 and compare. That is
   the OI-135 half and is the one that needs the grandfather decision first, because it reddens 60
   pre-existing entries on day one.

Step 1 is separable and blocks nothing — it is the part worth doing on its own.

**Related:** OI-135 (60 of 126 ledger hashes match nothing, and nothing recomputes them — this is
its mint-time sibling: 135 is about drift, 137 is about a value that was never a hash at all),
OI-136, OI-132.

## OI-263 — Migration-number allocator: reserve migration numbers server-side (mint_oi.sh pattern) and refuse a number already applied live

- **Status**: CLOSED (2026-09-29, `migration-ledger-integrity`) for what shipped: `scripts/mint_migration.sh` (server-side `mig/N` compare-and-swap, copy of `mint_oi.sh`'s core with a parity test), `scripts/check_migration_number_reserved.dart` (every added `NNN_*.sql` needs a reservation; same-number collision with a different file on origin/main fails), `vercel.json` skips `mig/*`, blast pins, docs. **The apply-time "refuse a number already applied live" half of the chosen fix shape was CUT** by founder decision after three plan-review rounds each found new defects in it, and is **OI-272** (with the round-3 evidence). Honest scope of what shipped: a reservation proves the author looked at the allocator, NOT that the branch owns N; two branches can still share one reservation and only Gate 14 catches it at merge; live names are 69/145 unprefixed so `--live` cannot see those. The planning also fixed `check_migration_ledger_paired.dart`, which read `041_chunks/041_00_alter.sql` as migration 041 and never matched a letter-suffix file (it had no test).
- **Blocked on**: none
- **Verified**: 2026-09-28 — live list_migrations held 148 while the tree did not
- **Identified**: 2026-09-28 · filed via mint_oi.sh from branch `day-swapper-sync-load`; founder asked for it

Symptom, measured 2026-09-28: the day-swapper-sync-load migration was renumbered 145 → 147 → 148
as other batches landed on `main`, then had to become **149 at apply time**, because live
`list_migrations` already held `20260927224028 / 148_coach_extraction_locked_fields`. That branch
(`single-owner-a2b`) had applied 148 to prod before merging to `main`, so no file in this
worktree's tree and nothing on `origin/main` showed 148 as taken. Nothing allocates a migration
number today: the next number is read off `ls supabase/migrations/` by whoever writes the file.
OI-258 is the ledger-side symptom of the same gap (145/146 collided across diverged `main`s).

- **Class**: a green check is only as wide as its input set
  (`feedback_green_check_input_set_width` #60). "Is N free?" has THREE sources — the local tree,
  `origin/main`, and the live database — and both collisions so far came from the one nobody
  checked.
- **Industry norm, for the record**: timestamp-prefixed filenames (Rails, Supabase's own
  `supabase migration new`) make a git collision near-impossible with no coordination; sequential
  numbering (Django, Alembic, Flyway) relies on a merge-time "two heads" detector. Neither covers a
  migration applied LIVE from an unmerged branch, which is the case that bit here.
- **Fix shape (founder chose this 2026-09-28)**: `scripts/mint_migration.sh`, reusing
  `mint_oi.sh`'s compare-and-swap ref reservation (`refs/heads/mig/N`), so two sessions cannot
  claim one number; the mint also refuses N when live `list_migrations` (or
  `backups/applied_migrations.json` on `origin/main`) already carries it. Plus a pre-apply check:
  before any `apply_migration`, compare the file's number against live `list_migrations` and refuse
  a taken number. Keeps the 3-digit scheme (tooling such as `latestMigrationDefining` parses it);
  switching to timestamps was offered and not chosen. Needs its own tests, mutation-proven per
  rule 24 if it becomes a `check_*` gate.
- **Source**: day-swapper-sync-load Task 34 apply.

## OI-138 — `retire_worktree` removes the worktree but leaves the BRANCH, silently burning the slug

- **Status**: CLOSED (2026-09-29, `branch-lifecycle-cleanup`) — `retire_worktree.dart` now deletes the worktree's own local branch after a successful removal; diagnose `4c3fc4`
- **Verified**: 2026-08-25 — read `scripts/retire_worktree.dart:275-282` directly: it calls
  `git worktree remove <path>`, reports RETIRED on exit 0, and never references the branch.
- **Identified**: 2026-08-16, as a "second, smaller gap" inside OI-128. **Split out 2026-08-25**
  when OI-128 closed, rather than being closed with its parent — the parent's fix (the
  regenerable list) does not touch this at all, so closing both on one commit would have recorded
  a fix that was never written.
- **Blocked on**: none. Small, but see the trap below — it is not a one-liner.
- **What's missing**: after a successful `git worktree remove`, delete the branch with
  `git branch -d`. Use `-d`, NEVER `-D`: the safe form refuses an unmerged branch, and that
  refusal is the entire guarantee. The four-leg predicate has already proven the branch merged by
  the time we get here, so `-d` is expected to succeed; if it does not, that is new information
  and the branch must be KEPT and reported, not force-deleted.
- ⚠ **THE TRAP: the worktree slug is NOT the branch name.** Verified live 2026-08-25 —
  `git worktree list` shows `.claude/worktrees/post38-auth-fixes` sitting on branch
  `rescue/post38-auth-inflight`, and three other `rescue/*` branches are in the same shape. A
  delete keyed on the directory slug would either fail to find a ref or, worse, match an
  unrelated branch that happens to share the name. The loop already has the real branch in scope
  (`classifyWorktree` is called with `merged.contains(branch)`), so the fix must use THAT value,
  not `name`.
- **Symptom when it bites**: `sh scripts/new-worktree.sh <same-slug>` fails with "branch already
  exists". The slug is burned and the operator has to `git branch -d <slug>` by hand — which is
  exactly the state OI-128's own workaround note describes.
- **Regression test shape**: extend `test/scripts/retire_worktree_e2e_test.dart` (it already
  builds real linked worktrees). Two cases, and the second is the one that matters: (1) retiring a
  merged worktree deletes its branch and the slug is immediately reusable; (2) a worktree whose
  BRANCH NAME DIFFERS FROM ITS SLUG deletes the branch, not the slug-named ref — construct it the
  way `rescue/*` did, with `git worktree add -b rescue/<x> .claude/worktrees/<x>`.
- **Blast radius estimate**: `platform` — `scripts/retire_worktree*.dart` is NOT individually pinned — CORRECTED 2026-09-29: this entry
  claimed it was pinned above the `scripts/** → feature` catch-all in `docs/blast_radius.yaml`, but `grep retire_worktree docs/blast_radius.yaml` returns nothing (OI-139 records the same fact), and the classifier returns `feature` for the tool + its test alone; this batch is `platform` only because its diff also touches CLAUDE.md. Adds a DESTRUCTIVE
  operation (branch deletion) to a tool that currently only removes directories, so it needs the
  mutation-proven treatment its siblings already carry.
- **Related**: OI-128 (parent, CLOSED 2026-08-25 — the regenerable-list half), §4.13 point 6.

**Closed 2026-09-29 (`branch-lifecycle-cleanup`, `closes-oi: OI-138`).** Shipped: after `git worktree remove`
succeeds the tool runs `git merge-base --is-ancestor` then `git branch -d --` on `w.branch` (never the
folder slug, never `-D`); `main`/`develop` and `rescue/*` `oi/*` `dependabot/*` are never deleted; a
refusal prints `KEPT-BRANCH` with git's first line and no force-delete advice. Also fixed in passing:
the merged set used `%(refname:short)`, which prints `heads/T` when a tag `T` exists, silently keeping
that worktree forever. Tests: `test/scripts/retire_worktree_e2e_test.dart` (10 new, each on its own repo,
incl. the folder-slug-differs case this entry called the trap, and the remote-deleted-upstream matrix) +
`retire_worktree_lib_test.dart`. The ancestry re-check closes a race and is pinned by a hook-driven e2e test that makes the race deterministic (mutation: 1 red). Remote
branches are out of scope here: GitHub's `delete_branch_on_merge` covers PR merges; any other route is OI-273.

## OI-182 — the payment grace window closes before the last verify-payment retry fires (P2)

- **Status**: CLOSED · 2026-09-29 · fixed on branch `oi-182-202-subscription-state` — `kPaymentGraceWindow` is now DERIVED from the retry schedule and the per-call bounds (`lib/core/constants/payment_timing.dart`, ≈21m45s, was a bare 10-minute literal) and every activation-flow network call is bounded; the retry success path now clears the grace and writes PRO state in a tested order. Diagnose `f2a6d1` (`docs/diagnoses/2026-09-29-payment-grace-window-shorter-than-last-retry-f2a6d1.md`). Client-only: reaches users with the next founder-initiated APK build. Stated residue: the retries are in-memory timers (best-effort under suspend / app kill).
- **Blocked on**: none
- **Verified**: 2026-09-11 — read both constants directly, no live query needed
- **What**: `SubscriptionService._paymentGraceWindow` is **10 minutes**
  (`lib/core/services/subscription_service.dart:162`). `RazorpayService`'s
  verification-retry schedule is **`[60s, 5m, 15m]`**
  (`lib/core/services/razorpay_service.dart:734-738`). The grace window closes
  **5 minutes before the final retry even fires**.
- **Consequence**: if a `verifyFromServer()` check lands in that 10–15 minute gap
  while the webhook is also delayed, `isPaymentInFlight` already reads `false` and
  the code runs `_downgradeLocally()` (`subscription_service.dart:1087-1089`) for a
  user who genuinely paid. Requires the webhook AND the first two retries to all be
  late — rare, but the two constants disagreeing is a plain authoring gap, not a
  designed tradeoff; nothing suggests 10 minutes was chosen deliberately against a
  15-minute retry tail.
- **Surfaced by**: OI-162 slice 4's review round 2, while checking whether
  switching `verify-payment`'s rate limit to fail-closed removes user-visible
  safety margin. It does, marginally — one of the four attempts that could still
  land inside the grace window is now refused if the 20/10min cap is exhausted.
  That interaction is real but secondary; the mismatch itself pre-exists slice 4
  and is unrelated to its scope (an EF-side rate-limit fix has no coupling to a
  client-side Dart timing constant), so it is filed separately rather than folded
  in. Per CLAUDE.md §4.2 this is a genuinely different bug, not a re-wrapped
  deferral of slice 4's own scope.
- **Proposed repair**: widen `_paymentGraceWindow` to comfortably exceed 15
  minutes (e.g. 20) so it never closes before the retry schedule completes.
  Mechanically trivial — one constant — but touches the subscription-downgrade
  path, so treat it as its own reviewed unit rather than a drive-by edit.
- **Blast radius**: `lib/core/services/subscription_service.dart` — account tier
  (payment/subscription path).
- **Related**: OI-162 (slice 4 plan, `docs/audit/oi162-slice4-plan.md`).

## OI-202 — users.subscription_status never reconciles to free after expiry

- **Status**: CLOSED · 2026-09-30 · diagnose `c7e3b9` · migration 152 (cloud version 20260930065332)
- **Blocked on**: none
- **Closure**: chose fix shape (b) — derive and drop. Every reader now derives from `public.subscriptions` (`fetchLatestActiveEndByUser` + `fetchProUserIds`/`isProUser`): founder digest, `telegram-admin-bot` `/expiring` + `/user`, `admin-dashboard-data`, `expiry-reminder`, `bot.py` `is_pro`, and `private.founder_metrics()` (pro_expired = any subscriptions row and no live active one; free = never subscribed). The webhook and verify-payment stopped writing the mirror (deployed webhook v27 / verify-payment v23, merged to `main` as 93e61579 with CI green BEFORE the apply, per Hermes L35 F1). Migration 152 dropped both columns, `trg_subscription_update_user`, `update_user_subscription_status()` and `extend_subscription(uuid,integer)`. Live after apply: 0 columns / 0 trigger / both functions absent / no function body names either column; `founder_metrics()` 38 / pro_active 5 / pro_expired 2 / free 31 (dry-run predicted exactly this). The 8 pre-drop mirror rows are in `backups/subscription_mirror_columns_snapshot_2026-09-29.json`. Pinned by `test/contracts/migration_152_drop_subscription_mirror_test.dart` (13, 10 mutations reddened), `test/contracts/subscription_columns_dropped_test.dart` and `supabase/functions/_shared/subscription_test.ts`.
- **Verified**: 2026-09-15, founder spot-check of `public.users` via the Supabase
  table editor — `test6@gmail.com` (`subscription_status='pro'`,
  `subscription_expires_at` 2026-07-03) and `test3@gmail.com` (same,
  `subscription_expires_at` 2026-06-22), both over 2 months past their own
  listed expiry, still read `'pro'`. Cross-checked against the already-shipped
  fix at the consumption layer: `supabase/functions/_shared/subscription.ts`'s
  docstring (added 2026-07-26) documents the identical symptom in production
  ("Live it claimed 6 PRO users, all 6 lapsed. `morning-alert` read it and sent
  Gemini-generated PRO-tier copy to churned users") and names the root cause —
  three writers (the `update_user_subscription_status` trigger,
  `razorpay-webhook/index.ts:604`, `verify-payment/index.ts:629`) set the column
  to `'pro'`; NONE unset it, no cron/trigger reconciles it. Confirmed every real
  consumer has since been migrated off this column: the client
  (`subscription_service.dart` → `verify-subscription/index.ts:66-73` queries
  `subscriptions` directly with `status='active'` + a live `end_date > now()`
  compare; zero references to `subscription_status` anywhere under `lib/`),
  `morning-alert`/`weekly-recap-ready` (via `_shared/subscription.ts`'s
  `fetchProUserIds`/`isProUser`, same predicate), and `telegram-admin-bot`'s
  `/user` command (`index.ts:404-436` — selects `subscription_expires_at` from
  `users` but never displays it; the printed "plan: X (ends Y)" line is
  re-derived from a fresh `subscriptions` query, per its own inline comment at
  `:413-417`).
- **Scope note**: not a live bug — nothing that gates an actual decision reads
  this column today (verified above). Purely misleading for anyone — founder,
  future session, ad-hoc dashboard — manually inspecting `public.users`
  directly, exactly as happened here. The column drifts further from reality
  forever under the current architecture, since no writer ever resets it on
  expiry.
- **Fix shape (not decided)**: either (a) add a reconciliation job/trigger that
  flips `subscription_status` back to `'free'` and nulls
  `subscription_expires_at` once the backing `subscriptions.end_date` lapses
  (keeps the column trustworthy for ad-hoc queries), or (b) drop both columns
  outright since no code path reads them for a decision — would need a
  dependency sweep first (the 3 writers above, plus `telegram-admin-bot`'s
  unused `subscription_expires_at` select at `:406`) and its own migration.
- **Identified**: 2026-09-15 · filed via mint_oi.sh from branch `oi-stale-subscription-status`

## OI-245 — Restored PRO photo-coach turns are replayed to Gemini as text (sync_coach hardcodes mode quick)

- **Status**: CLOSED · 2026-09-29 · fixed by `6e3975ae` (branch `oi-245-246-restore-fixes`, merged via PR #50) — a restored photo/video coach row now gets its real media mode back, so the context builder's `mode == 'media'` filter sees it. Diagnose `a2c9e5` (`docs/diagnoses/2026-09-28-coach-restored-media-mode-a2c9e5.md`). Client-only fix: it reaches users with the next APK build.
- **Blocked on**: none
- **Verified**: 2026-09-29 — fix commit read on `main`; diagnose-doc `a2c9e5` exists. (Filed 2026-09-26 — code read: `lib/core/services/sync/sync_coach.dart:261` restores every row with `mode: 'quick'`; the history filter at `coach_interaction_repository.dart:362` excludes only `mode == 'media'`; PRO photo rows are channel `app`. So a restored photo turn loses its media marker and is replayed into Gemini context as a plain-text turn.
- **Identified**: 2026-09-26 · filed via mint_oi.sh from branch `ci-green-batch-a` (backlog triage)

Writer: `sync_coach.dart:261` (restore). Reader: `coach_interaction_repository.dart:362` (context builder). Classic writer/reader field drift — fix is to restore the row's real mode, with a writer→reader test.

## OI-246 — Deleted exercise logs reappear after a cloud restore (deleteLog removes the Hive key only)

- **Status**: CLOSED · 2026-09-29 · fixed by `6e3975ae` (branch `oi-245-246-restore-fixes`, merged via PR #50) — a deleted exercise log is now tombstoned in the cloud instead of only removed from Hive (`PendingExlogDeletes` queue + drain, restore skips queued keys). Server side is live: migrations 150 + 151 applied, `weekly-recalc` v25 and `pr-detection` v17 deployed with the `deleted_at` filter (`88fef854`). Diagnose `e1c8b4` (`docs/diagnoses/2026-09-28-exlog-tombstone-resurrection-e1c8b4.md`). The client half reaches users with the next APK build. Read-side residue is filed separately as OI-269 (4 other `workout_log_exercises` readers that still skip the `deleted_at` filter).
- **Blocked on**: none
- **Verified**: 2026-09-29 — fix commit and deploy record read on `main`. (Filed 2026-09-26 — code read: `deleteLog` removes the Hive `exlog_` key only (no tombstone, no cloud delete), and restore re-puts every cloud row whose key is absent locally (`lib/core/services/sync/sync_workout.dart:916`). A user-deleted log therefore comes back on the next restore.
- **Identified**: 2026-09-26 · filed via mint_oi.sh from branch `ci-green-batch-a` (backlog triage)

Needs a tombstone or cloud-side delete; restore-completeness class (docs/architecture/sync.md).

## OI-151 — telemetry outweighs user data 1.7:1; `restore_op_done` is 64% of it and scales to ~240k rows/day at 10k DAU (P3)

- **Status**: CLOSED · 2026-10-01 · diagnose `e5b2a9` (`docs/diagnoses/2026-10-01-supabase-api-outage-client-resilience-e5b2a9.md`) · branch `claude/resilient-client-phase1` (find the commit with `git log --grep="closes-oi: OI-151"`) — `restore_op_done` is now logged only for ops ≥ 2 s (`shouldLogRestoreOpDone`, `kRestoreOpDoneSlowThreshold`); kill-switch `disable_restore_op_done_filter`. Expect `client_errors_7d` to step down ~57% on the founder digest / admin dashboards — that is the filter working. Client-only: it reaches users with the next APK build. The 2 s threshold (the "breadcrumb granularity worth paying for" call this OI asked for) was PROPOSED in the plan; the founder ratifies it by approving the batch, and it is changed by editing the constant in the next build (the kill-switch is a device-local configBox key, not a remote lever).
- **Blocked on**: nothing technical. It is a PRE-LAUNCH tuning decision, not a defect — the
  volume is bounded today and harmless at current scale. It wants a call on what breadcrumb
  granularity is worth paying for once there are real users.
- **Verified**: 2026-08-30 — measured live on `dedsavbjuwgarrhphgnl`, not estimated. Row counts
  are whole-history across all 17 accounts.
- **Identified**: 2026-08-30, during the OI-150 write-durability research (founder asked how many
  cloud writes the app actually makes per day).
- **Risk class**: cost / operational scaling. NOT a correctness issue.

**The measurement.** Every row in the database, all users, ~4 months:

| table | rows | per active day |
|---|---|---|
| `client_errors` | **1905** | **100.3** |
| `scheduled_workouts` | 607 | 28.9 (bursty — 28 rows per plan generation, not a rate) |
| `workout_log_exercises` | 153 | 7.3 |
| `user_daily_snapshots` | 131 | 1.9 |
| `ai_coach_interactions` | 121 | 3.8 |
| `workout_logs` | 41 | 1.5 |
| `weight_logs` | 35 | 1.1 |
| `nutrition_logs` | 32 | 1.5 |
| `water_logs` | 27 | 1.0 |

**1905 telemetry rows vs ~1147 rows of ALL real user data combined.** Actual user-generated
writes are ~5–10 per user per active day — genuinely trivial.

`restore_op_done` alone is **1221 rows = 64% of all telemetry**, at ~24 per user per day
(1221 events / 5 users / 10 active days).

**Why it is bounded today, and where the ceiling actually is.** `restore_op_done` is NOT in
`log-client-error`'s `HIGH_PRIORITY_OP_TYPES` bypass list, so it shares the
`DAILY_RATE_LIMIT = 2000` events/user/24h budget (raised 100 → 2000 in APK Test #16.1 / Theme D).
At 24/user/day we sit at ~1.2% of cap. So this is not a runaway.

⚠ **The scaling arithmetic, which is the actual point:** 24/user/day × 10,000 DAU =
**~240,000 rows/day ≈ 7.2M/month** of observability exhaust. The 2000/user/day cap would permit
20M/day. Neither number is a crisis; both are worth choosing deliberately rather than inheriting.

**Fix shape (not attempted, and deliberately not bundled into the OI-150 batch):** decide a
breadcrumb granularity — e.g. `restore_op_done` becomes one summary row per restore rather than
one per operation, or moves to a sampled lane. Any change must keep the ops that a real incident
needs; `feedback_backend_collapse_blinds_telemetry` records that a telemetry GAP during an
incident is itself a signal, so thinning this is not free.

**Blast-radius estimate**: `account` (touches `log-client-error` + the client emitter).

**Related:** §2.13 (telemetry sink silently drops past rate limit, `9d12af`), diagnose `c4f8d2`
(the un-debounced fan-out that made this lane hot), OI-150 (the batch that surfaced it).

## OI-165 — `check_onconflict_live_arbiter.dart` 403s, so every `test/sql/` live harness is un-runnable by its documented command (P2)

- **Status**: CLOSED · 2026-10-02 · branch `deploy-token-path` · commit `33048976` (resolver + closure), review fixes in the commit that follows it
- **Blocked on**: — (resolved)
- **Verified**: 2026-09-26 — new root-cause HYPOTHESIS (not yet run): the default token file is CWD-relative (`check_onconflict_live_arbiter.dart:132`, `supabase/.supabase/…`), which exists only in the PRIMARY worktree; §4.13 puts every session in a linked worktree, where it is absent, so the resolver falls to the `SUPABASE_ACCESS_TOKEN` env fallback (`:136`) — a different account's token ⇒ 403.
  PRIOR (kept verbatim): 2026-09-05 — ran it; and the harness header records the same failure 2026-07-30
- **Symptom**: `dart run scripts/check_onconflict_live_arbiter.dart --sql <file>` →
  `FATAL — Management API HTTP 403 — "Your account does not have the necessary privileges to
  access this endpoint."` It resolves a token (44 bytes) and warns it is using the
  `SUPABASE_ACCESS_TOKEN` env fallback.
- ⚠ **Not new, and that is the point.** `test/sql/oi46_daily_cap_triggers_live_verify.sql`'s own
  header records the identical 403 on **2026-07-30**, worked around the same way. Five weeks
  un-fixed because the workaround is invisible: whoever hits it hand-pastes the SQL through MCP
  `execute_sql` and moves on, exactly as I did on 2026-09-05 for the slice-2 assertions.
- **Why it matters more than a broken script**: these harnesses are the ONLY behavioural proof
  for Postgres trigger/constraint logic — rule 21 says a source-grep proves presence only. A test
  that cannot be run by its documented command decays; it is not in the gate loop (deliberately,
  `pre-commit.sh` + `test.yml` both case-skip it), so nothing else notices.
- **What is NOT the fix**: deleting the runner and documenting the MCP paste. That makes the
  harness un-runnable by anyone without this MCP, including CI.
- **Related**: `test/sql/onconflict_live_arbiter.sql`, `oi46_daily_cap_triggers_live_verify.sql`,
  rule 21, `docs/operations/SECRET_INVENTORY.md`.

**UPDATE 2026-09-26 (backlog triage + `ci-green-batch-a`):** Candidate fix: resolve the default file from `--git-common-dir/..` (the `batch_close_lib.dart` `primaryRootFrom` pattern) and fail CLOSED instead of using the env fallback. Also note (2026-09-26): this VPS holds TWO different Management-API tokens — see diagnose `c6f2a8`.

**CLOSED 2026-10-02 (`deploy-token-path`):** the 2026-09-26 hypothesis was CONFIRMED. The default token file was CWD-relative, present only in the PRIMARY; a linked worktree fell to the `SUPABASE_ACCESS_TOKEN` env fallback (a different account) ⇒ 403. Fix: `.claude/token_path.js` + its Dart twin `scripts/supabase_token_path_lib.dart` resolve candidates via `git worktree list --porcelain` (this tree `.supabase/`, primary `.supabase/`, then the legacy `supabase/.supabase/` copies), warn on a legacy hit or an unresolvable primary, and list every candidate in the error. Verified live: from this linked worktree with `env -u SUPABASE_ACCESS_TOKEN`, `dart run scripts/check_onconflict_live_arbiter.dart --sql <read-only select 1>` printed `token source resolved (44 bytes)` and `OK`. Regression: `test/scripts/token_path_resolver_test.dart` (13 tests, mutation-proven). Also superseded: diagnose `c6f2a8` note that the VPS holds two tokens: the one in `supabase/.supabase/` is REVOKED (401), the root `.supabase/` one works.

## OI-109 — ForgotPasswordSheet's two-step code flow has no test

- **Status**: CLOSED · 2026-10-03 · diagnose `fa621a` (`docs/diagnoses/2026-10-03-password-reset-otp-length-mismatch-fa621a.md`) · branch `auth-recovery-code-length` · commit: the fix commit of that branch (uncommitted at the time of writing)
- **Blocked on**: nothing — bounded work
- **Verified**: 2026-08-07 (`grep -rln "ForgotPasswordSheet" test/` → no matches)
- **Filed by**: round-1 review of `post38-auth-fixes`. The c9e2b7 diagnose-doc originally
  DESCRIBED two sheet test cases that had never been written; correcting the doc without
  tracking the gap would just move the untruth. Filed so the gap is owed, not implied away.
- **What is covered today**: `test/contracts/password_recovery_code_flow_behavioral_test.dart`
  covers the RESET SCREEN's session gate (2 cases, first mutation-proven).
- **What is NOT covered**: the headline Unit-2 change — `ForgotPasswordSheet`'s step machine
  (email → code), its client-side code validation (`length != 6 || int.tryParse == null`
  rejects before any network call), and its `verifyOTP(type: OtpType.recovery)` call plus the
  `AppRouter.isPasswordRecovery = true` + `router.go('/reset')` sequence on success.
- **Fix shape**: a widget test using the same MockClient + inline `Supabase.initialize` harness
  as `password_reset_redirect_flow_test.dart` (note its `:272-279` comment — init must happen
  INSIDE the testWidgets body, not setUpAll, or a GoTrue timer lands outside the zone `pump()`
  advances). Assert: send success advances the step and shows the target address; a bad code is
  rejected with NO request issued; a good code sets the recovery flag and navigates to `/reset`.
- **Why it matters**: this is the flow a locked-out user depends on, and it is the part of the
  batch with the largest behaviour change (link → typed code). The screen it hands off to is
  tested; the handoff itself is not.
- **Blast radius estimate**: `platform`.

**CLOSED 2026-10-03 (`auth-recovery-code-length`, diagnose `fa621a`):** `test/contracts/password_recovery_code_length_behavioral_test.dart` (99 tests) now covers what this entry said was missing: the step machine (send, exactly one `POST /recover`, then the code step naming the address), the client-side validation (invalid shapes reach no `/verify` and show a plain message), and the `verifyOTP(type: recovery)` call with the `AppRouter.isPasswordRecovery = true` + `router.go('/reset')` sequence. Two deviations from the "Fix shape" above: (1) it does NOT use `Supabase.initialize` — that is a one-shot singleton, so every case after the first would silently reuse the first case's client; each case builds a recording `SupabaseClient` in `setUp` and injects it through `SupabaseService.clientOverrideForTest` (built outside the `testWidgets` body, because constructing it inside the FakeAsync zone makes `dispose()` hang). (2) The `length != 6 || int.tryParse == null` validation this entry names turned out to BE the defect (the hosted project emailed 8-digit codes); it is replaced by `isPlausibleRecoveryCode` (digits only, floor 6, no ceiling). Mutation-proven: 73 mutation runs, 69 red and 4 equivalent mutants with their reasons recorded (table in the diagnose). The two-reviewer B-pass then added the dismissal-mid-animation, re-entrancy, back / re-send, failure-branch, field and paste-normalization cases that are in those 99.

## OI-282 — blast_radius.yaml classifies only lib/core/services/sync/** as platform: sync_service.dart, sync_retry_controller.dart and sync_queue.dart compute account, so sync-engine changes skip the platform review tier

- **Status**: CLOSED · 2026-10-03 · branch `oi282-blast-radius-globs` · the `fix(governance)` commit carrying `closes-oi: OI-282` (`git log --grep='closes-oi: OI-282'`)
- **Blocked on**: — (resolved: the founder's go on 2026-10-03, "go with batch A")
- **Verified**: 2026-10-02 - `docs/blast_radius.yaml:63` classifies only `lib/core/services/sync/**` as `platform`; the e5b2a9 B-pass (`docs/reviews/resilient-client-phase1-bpass.md`, Finding 8) ran `blast_radius_from_diff.dart` and found `sync_service.dart`, `sync_retry_controller.dart` and `sync_queue.dart` compute `account`. The resilient-client batch was handled at platform tier by hand because `sync/sync_resilience.dart` happened to be in the diff.
- **Identified**: 2026-10-02 · filed via mint_oi.sh from branch `claude/resilient-client-phase1`

The sync engine's core files sit outside the `sync/**` glob, so a change that only touches them skips the platform review tier (the plan-review record's `bpass: accepted` requirement at platform and above). Candidate fix: add globs for `lib/core/services/sync_service.dart`, `sync_retry_controller.dart`, `sync_queue.dart` (and the new `serial_slot.dart`, `backend_probe.dart`) as `platform` in `docs/blast_radius.yaml`. Policy call: it makes every future sync-engine change pay the platform review, which is the point but also a cost.

**CLOSED 2026-10-03 (`oi282-blast-radius-globs`, diagnose `f2c8a5`):** widened from the five files the entry names to the engine class, because the five were a sample from where the problem was discovered, not a boundary. `docs/blast_radius.yaml` now carries 21 exact-path `platform` rules, 19 of them in the services layer (`sync_service`, `sync_queue`, `sync_retry_controller`, `sync_coalescer`, `sync_domain`, `sync_error`, `sync_flags`, `serial_slot`, `backend_probe`, `paginate_all`, the two cloud-delete queues, the schedule restore-merge helpers `plan_integrity_reconciler` / `plan_window_reanchor`, the freeze merge's host `streak_progress_service`, the rules the schedule merge delegates to `day_swap/day_swap_rules`, the template identity a push keys on `template_identity` and its migrator `template_identity_migrator`, and `singleton_lifecycle_registry`) and two restore merges that the engine reaches outside it (`lib/shared/repositories/user_repository.dart`, which hosts `mergeCloudProgress`, and `lib/features/profile/services/notification_prefs_repository.dart`, which hosts `adoptFromCloud`), plus the `sync_domains/**` directory, above the catch-alls and above the repository and profile rules the last two must beat, under one boundary written in the registry block's header: a file is platform when it is engine machinery, or cross-account isolation the engine registers with, or shared with other code but its own words say a function in it merges the cloud copy with the local one, supplies the identity a push keys on, gates a push, or is a rule the restore merge delegates to, at no more than one newly-platform commit per 60 days (the cap attaches to that third prong only); a file the engine only consults stays below platform and is declined by name. Exact paths rather than a `sync_*.dart` glob, per the registry's own rule that a glob auto-promotes future files with nobody deciding; completeness is DERIVED instead of hand-typed. `test/contracts/blast_radius_sync_engine_platform_test.dart` requires every `lib/` file that an engine file imports, exports or declares as a `part`, and every `sync_*.dart` on disk, to be platform or named in a `_declined` map with the engine-called function (64 files today: 43 platform, 21 declined, 0 undecided; 29 undecided against the registry before this change), so a new engine file, a new `part` or a new import fails the test until its tier is decided. The keystone is proven on its own terms: `test/scripts/plan_review_record_gate_e2e_test.dart` merges an engine-file-only change with a record that lacks `bpass: accepted` and asserts it is REJECTED because of the tier, for each kind of rule added (an exact path, a nested exact path, the `sync_domains/**` directory glob, an exact path outside the services layer), beside the same change WITH `bpass: accepted` (passes) and an account-tier control with no engine edge (passes). The same derivation surfaced a dead rule: `lib/core/services/profile_write_service.dart` never existed (the file lives under `lib/features/profile/services/`), so its account rule, written 2026-05-28, never fired; it is repointed and a registry-wide test now fails on any exact-path rule that names a missing file. Cost, measured with one `git log --name-only` pass over the 60 days since 2026-08-04 (717 non-merge commits, 286 already platform or above, each commit's full file list classified under the old and the new registry; the window starts at an absolute timestamp because a date-only `--since` takes the current time of day): newly platform = 2 commits for the five named files, 3 for the engine class, 6 for the set shipped. That is about one commit per ten days paying a `bpass: accepted` record and the `feature_flag` requirement listed in `tiers.platform.requires`. The derivation follows what the engine files reach, so it cannot see their callers: the two known ones (`auth_session_bootstrapper.dart`, a second restore writer, and `sync_state_provider.dart`, which schedules the retries) stay account as a scope decision and are pinned by name in a `_callers` map whose entries fail when one is promoted, becomes reached by the engine, or stops making the call. The borderline declines (`supabase_service.dart`, `profile_target_recompute.dart`, the two write services) and what flipping each would cost are in the diagnose doc. Reviewed twice before building and twice after: the first B-pass found no P0 and one P1 (the derivation ignored `part`, the engine's own composition mechanism), five P2 and four P3; the second, on the tree after those folds, found no P0 and no P1, two P2 and seven P3; each finding was verified against the source and folded. Also removed the stray root files `existsSync` and `build_log.txt`; the missing root-file guard is OI-301.

## OI-317 — Spawn tests PR 2: migrate the other 48 test files (119 sites) onto test/helpers/spawn.dart and make the site guards strict

- **Status**: CLOSED · 2026-10-07 · branch `spawn-tests-pr2` · the commit carrying `closes-oi: OI-317` (`git log --grep='closes-oi: OI-317'`)
- **Blocked on**: — (resolved: plan converged after five review rounds; PR #81 merged)
- **Verified**: 2026-10-06 - the PR 1 census of `test/` found 48 spawn test files with 119 spawn sites still building their own child environment; PR 1 migrated two files and shipped the helper `test/helpers/spawn.dart` plus a derived manifest.
- **Identified**: 2026-10-06 · filed via mint_oi.sh from branch `progress-photos-b0`

Second unit of batch `spawn-tests-env-and-stderr` (founder decision 2026-10-06, items 1 and 3, scope answer "Shared helper, 2 PRs"). Migrates the other files onto the helper, makes the site guards strict, and prints a failing child's stdout and stderr in each. The batch closes only when this unit merges; the plan will be `docs/plans/spawn-tests-pr2-migrate-remaining.md`.

**CLOSED 2026-10-07 (`spawn-tests-pr2`, diagnose `e6c4a9`):** all 50 files / 120 sites now spawn through `test/helpers/spawn.dart`; the strict guard `test/contracts/spawn_sites_guard_test.dart` replaces the token list; closure ledger `docs/audit/spawn-tests-env-and-stderr-pr2.closure.yaml`. The planned counts (48 / 119) were corrected by the plan reviews to 50 / 120.

## OI-314 — Progress photos: a lapsed PRO user cannot view or delete their old photos in the app, and the repository's free-tier branch is still alive (founder decisions 5 and 6 of 2026-10-06)

- **Status**: CLOSED · 2026-10-08 · branch `progress-photos-client-b2` · the commit carrying `closes-oi: OI-314` (`git log --grep='closes-oi: OI-314'`)
- **Blocked on**: — (resolved)
- **Verified**: 2026-10-06 - founder decisions recorded in chat the same day (decision 5: delete the repository's free-tier branch once the server rule exists; decision 6: a lapsed PRO user may VIEW and DELETE old photos, no new uploads). Code read: `lib/features/profile/repositories/progress_photo_repository.dart:85-86` (`isPro` picks `_proDailyCap` or `_freeDailyCap`), `:112-119` (free branch: 2048 px / 85 % quality), `:128-137` (the Storage upload and the row insert).
- **Identified**: 2026-10-06 · filed via mint_oi.sh from branch `progress-photos-b0`

Implementation is unit B2 (client): delete the free branch (the 2/day cap and the 2048/85 quality tier), let a lapsed PRO user open the Progress screen to view and delete existing photos while new uploads stay refused, and show a specific message when the server refuses an upload (a Storage 403 or `P0001 progress_photo_pro_required`), including the just-paid window while `isPaymentInFlight` is true. B2's commit closes this OI (`closes-oi:`) and flips rows C6 and C7 of `docs/audit/progress-screen-pro-gate.closure.yaml` to `closed_in_commit`.

**Migration-number reservation: DO NOT RELEASE `mig/154` (slug `progress_photos_pro_insert_rls_rule`, branch `progress-photos-pro-server-rule`) while this OI is open.** The draft sits in `docs/drafts/` until the founder authorises the live apply, so `scripts/mint_migration.sh` reads the number as UNFILED and another session's `--release 154` would succeed and the next mint could hand 154 out again.

**CLOSED 2026-10-08 (`progress-photos-client-b2`, diagnose `c2b7e4`):** the repository's free branch is deleted; a lapsed user can view and delete in the app (the screen decides; the hub no longer gates); a server refusal is classified and answered per `PROF-09`. Ledger `docs/audit/progress-photos-client-b2.closure.yaml`; plan `docs/plans/progress-photos-client-b2.md` (four review rounds).

## OI-322 — progress_photo_repository.capture sends takenAt.toIso8601String() (lib/features/profile/repositories/progress_photo_repository.dart:141), a local time with no offset, to a timestamptz column read under UTC: taken_at is stored 5.5 h late for IST users and the client daily-cap window (line 89, UTC start of local day) is mis-aligned

- **Status**: CLOSED · 2026-10-08 · branch `progress-photos-client-b2` · the commit carrying `closes-oi: OI-322` (`git log --grep='closes-oi: OI-322'`)
- **Blocked on**: — (resolved)
- **Verified**: 2026-10-07 - read `lib/features/profile/repositories/progress_photo_repository.dart:89` (cap window is the UTC start of the local day) and `:141` (`takenAt.toIso8601String()` has no offset); PostgREST session TimeZone is UTC (live read during the B1 review), so an IST user's `taken_at` is stored 5.5 h late. Found by the B1 Hermes pass (L22 F3).
- **Identified**: 2026-10-07 · filed via mint_oi.sh from branch `pp-preexisting-ois`

Writer: `capture` (line 141). Readers: the cap query (line 89-94) and the list ordering (line 165). Pre-existing and outside the B1 diff.

**CLOSED 2026-10-08 (`progress-photos-client-b2`, diagnose `c2b7e4`):** `taken_at` is sent as UTC with an offset and the cap window is IST midnight in UTC; no backfill (old rows stay as stored; effects bounded to a day).


## OI-237 — Extreme update:insert ratios on scheduled_workouts (34:1) and template_exercises (39:1) — possible sync write-amplification rewriting full rows instead of deltas, needs docs/architecture/sync.md + WriteServices code review

- **Status**: CLOSED · 2026-10-09 · branch `oi237-closeout` · the commit carrying `closes-oi: OI-237` (`git log --grep='closes-oi: OI-237'`)
- **Blocked on**: — (resolved)
- **Verified**: 2026-10-09 - live `pg_stat_user_tables` snapshot 3 against snapshots 1 and 2 (`docs/audit/2026-09-oi237-io-measurements.md`): updates per day before to after, scheduled_workouts 90 to 3, template_exercises 49 to 0, workout_templates 12 to 0.2, workout_logs 69 to 0.3, streaks 18 to 0.5, weight_logs 46 to 0, workout_schedule_completions 67 to 13.
- **Identified**: 2026-09-21 · filed via mint_oi.sh from branch `claude/next-aab-decision-d1227b`

**CLOSED 2026-10-09 (`day-swapper-sync-load`, PR #47, migration 149, diagnose `a9d3f6`):** the send-only-changed skip helper plus the server-side identical-update suppressor removed the amplification on the two tables named in the title (97 to 100 percent). "Before" is the 31 hours between snapshots 1 and 2; "after" is the 11.18 days from snapshot 2 to snapshot 3. Caveats: the after window includes about 1.6 days when only the server trigger was live (web shipped 2026-09-29, the +48 AAB was built 2026-10-01), and older app builds still push the old way, so this is not a clean test of the app change alone. Two tables did not follow and are tracked on their own: OI-329 (`water_logs`, only a 34 percent drop) and OI-330 (`workout_log_exercises`, updates rose and 685 of 695 were non-HOT).

## OI-275 — Cut release-cycle wall-clock: a version-only bump runs the full suite 3x (pre-push x2 + CI) plus branch/PR/record; and the agent stops for petty approvals

- **Status**: CLOSED · 2026-10-12 · diagnose `c7a3e9` (umbrella for B1-B3) + `34e764` (B2) · branch `oi275-closeout` · the commit carrying `closes-oi: OI-275` (`git log --grep='closes-oi: OI-275'`)
- **Blocked on**: — (resolved 2026-10-12: items A-C were delivered by B1 and B2; item D was the founder's settings edit, made and read back that day)
- **Verified**: 2026-10-12 - PRs #98 (merge `d363553e`), #102 (`9ffb2018`) and #104 (`06ebe7cf`) read as MERGED with `gh pr view`; main CI run 38166429091 on `06ebe7cf` read as success on all 11 jobs; `C:/Users/upend/.claude/settings.json` read back after the founder's edit (JSON.parse OK, 60 `permissions.allow` entries, `Bash(sh scripts/safe_pr_merge.sh:*)` once and last). Earlier check, kept because it is where the timings in the body below come from: 2026-10-01 — timings below are from the AAB +48 session (pre-push log `38:56` full-suite runtime, CI run `36772623448` Unit Tests 11m48s, jobs listed by `gh pr checks 63`); the exemption behavior is read from `scripts/check_plan_review_record_exists.dart` header (OI-58a) and not re-run.
- **Identified**: 2026-10-01 · filed via mint_oi.sh from branch `oi-fast-version-bump`

**What (measured, AAB 1.0.0+48 bump, 2 lines in 2 files):**
1. `pre-push` ran the full ~7,300-test suite (~40 min) on the bump push, then AGAIN (~40 min) on the review-record commit pushed afterwards — `blast_radius_from_diff.dart` classes the branch diff `platform` because `pubspec.yaml` / `app_constants.dart` are in the registry. CI then ran the same suite a third time (Unit Tests 11m48s). ~92 min of suite time for a 2-line diff.
2. The branch+PR path needed a `docs/plan-reviews/<slug>.md` record + a B-pass report, because `check_plan_review_record_exists.dart`'s version-bump exemption (`isVersionBumpCommit`) covers only single-parent direct-to-main commits, not a PR merge commit.
3. The run sat for hours because the agent ASKED the founder for a PR-merge yes at the end (auto-mode classifier "Merge Without Review" block) instead of surfacing every known gate up front. Founder: "ask me for permissions in the beginning; give max autonomy; no petty approvals."

**Acceptance (each is a deliverable, none optional):**
- A: a version-only diff (exactly `pubspec.yaml` `version:` + `app_constants.dart` `appVersion`, nothing else — verified by content, not by commit subject) classifies BELOW `account` in `docs/blast_radius.yaml` / `blast_radius_from_diff.dart`, so pre-push skips the full suite for it. Mutation-proven per §4.4 r24: a diff adding ANY other line must still classify `platform`.
- B: a documented one-push sequence for a bump (bump + record in ONE push) in `.claude/skills/build-apk/SKILL.md` Gate 2, so the suite never runs twice for one batch.
- C: `/build-apk` Gate 2 gains a "versionCode bump" fast path that names the exemption route and the classifier-blocked steps (PR merge) so the agent lists them in its first reply.
- D: a durable allowlist rule (settings.json) for `gh pr merge` on this repo's own branches once CI is green, if the founder grants it — otherwise the agent must request the go-ahead in its FIRST reply, never at the end. (Settings changes are the founder's; this item records the ask.)

**Progress (2026-10-10):** plan reviewed twice (11 + 8 P1s applied; split into B1..B4). **B1** (pre-push skips the local suite for BRANCH pushes at a known >= account tier; `scripts/safe_pr_merge.sh` fail-closed merge wrapper; diagnose c7a3e9) delivers most of A in practice: a bump's branch push is now analyze-only. A's literal wording (a content-aware classifier below `account`) is NOT built, deliberately: after B1 it only helps a direct push of a bump to `main`, which keeps the full suite by design (fail-safe). **B2** adds the content-keyed merge-commit exemption so a bump PR needs no plan-review record or B-pass (C: the `/build-apk` Gate 2 fast path + one-push sequence). B3 (parallel whole-file test matrix) and B4 (skip the duplicate main run by tree hash) are independent levers.

**Constraints:** do not weaken the full-suite gate for any diff that touches code; the exemption must key on diff CONTENT (OI-58 subject-spoof history). Needs a diagnose-doc and a bare-repo e2e per §4.4.

**Reopen when**: n/a — open until A–D are each closed with a commit.

**CLOSED 2026-10-12 (`oi275-closeout`; delivered by B1 PR #98 `d363553e`, B2 PR #102 `9ffb2018` and B3 PR #104 `06ebe7cf`; master plan `docs/plans/2026-10-10-release-cycle-speedup.md`; closed on the founder's go "Close OI 275." the same day):** each acceptance item as built.

- **A - delivered in effect, not as worded.** B1 (diagnose `c7a3e9`) makes `scripts/pre-push.sh` skip the local full suite for a BRANCH push (every ref a non-`main`/`develop` `refs/heads/*`) at a known >= `account` tier, so a version bump's branch push is analyze-only. B2 (umbrella diagnose `c7a3e9`; diagnose `34e764` for the path-exactness bugs it found on the way) exempts a PR merge whose net change is a bare version bump from the plan-review record and the B-pass (`rangeIsVersionBump`, decided by content, all-or-nothing). The literal wording, a content-aware classifier that puts a version-only diff below `account`, was deliberately NOT built: after B1 it would only help a direct push of a bump to `main`, which keeps the full suite by design (fail-safe). Plan section 3; B1 ledger `OI275-A`, B2 ledger `U1A-1`.
- **B - delivered.** `/build-apk` Gate 2 lands a bump as ONE commit that touches only `pubspec.yaml` and `lib/core/constants/app_constants.dart`, on a bump branch, through a PR (B2). The acceptance names `.claude/skills/build-apk/SKILL.md`, which does not exist; the live Gate 2 is `.claude/commands/build-apk.md`, mirrored in `.opencode/command/build-apk.md` and pinned by `test/contracts/build_apk_bump_flow_test.dart` (step order, every named script exists, both copies carry the same body).
- **C - delivered.** The same Gate 2 names the exemption route (a merge whose net change is a bare version bump needs no plan-review record and no B-pass, enforced by `scripts/check_plan_review_record_exists.dart`) and lists the steps a classifier or sandbox can block (raw `gh pr merge`, the merge wrapper, `cd` / `git -C` into the primary checkout from a linked worktree), to be told to the founder before starting.
- **D - delivered by the founder; effect not yet observed.** On 2026-10-12 the founder added `Bash(sh scripts/safe_pr_merge.sh:*)` to `permissions.allow` in `C:/Users/upend/.claude/settings.json` (a settings change is the founder's, not the agent's, and it sits outside the repository, so there is no commit for it). Read back the same day: valid JSON, 60 entries, the rule once and last, and no raw `gh pr merge` entry in `permissions.allow`. The rule names the wrapper ONLY: `main` has no required status checks, and `scripts/safe_pr_merge.sh` is what refuses a merge unless Analyze, Unit Tests, Deno, Audit Gates and Build Check are green on the head SHA, so a raw `gh pr merge` allow would defeat it. Per the Claude Code permission docs the `:*` suffix is the same as a trailing ` *`, and a matching allow rule resolves before the auto-mode classifier. What is NOT proven at the time of this closure is that the rule removes the classifier block in practice: B3's wrapper merge on 2026-10-12 passed with no rule in place, so it proves nothing either way. The first wrapper merge made with the rule present is the observation.

Beyond the acceptance list, B3 (plan section 4, ledger `docs/audit/speedup-b3-test-matrix.closure.yaml`) turned the CI `Unit Tests` job into a 4-way whole-file shard matrix behind a gate job that keeps the name `Unit Tests`. Wall clock, first job start to last job end: baseline median 13.12 min over 20 runs; the two PR runs 4.32 and 4.72 min; the first main run on the merge (run 38166429091) 4.35 min with all 11 jobs green. On the first PR run the shards ran 8,876 tests plus 9 skipped, which is the old single job's 8,752 plus 9 and B3's own 124. B4 (plan section 5, skip the duplicate main-push heavy jobs) was NOT built and is not an acceptance item: the founder closed OI-275 without a B4 go. The agent's recommendation on record (not a founder decision) is not to build it, because after B3 the critical path is the APK build check (3.6-4.3 min) and the slowest test shard (4.2-4.6 min), so B4 would save runner minutes rather than waiting time; the plan keeps its design if that changes.

Not part of this closure, tracked in its own batch ledger: `U7-10` (B3, `upstream_blocked`: measure the first PR run and main run that are in flight at the same time). `HOOK-1` (B1, the hooks on the VPS clone) was open when this closed and was resolved the same day: the VPS session reported its hooks current, now `verified_clean` in the B1 ledger.

## OI-320 — redeem-referral has no per-referrer cap: each new referee (idempotent per referee only, index.ts:105-117) adds 7 days to the referrer's PRO, so throwaway accounts extend it without limit - product decision needed on a cap

- **Status**: CLOSED · 2026-10-11 · branch `oi320-referrer-cap` · the commit carrying `closes-oi: OI-320` (`git log --grep='closes-oi: OI-320'`)
- **Blocked on**: — (resolved)
- **Verified**: 2026-10-07 - read `supabase/functions/redeem-referral/index.ts:105-117` (idempotency is per referee only) and found by the B1 Hermes pass (L2 F2, `docs/audit/2026-10-06-hermes-progress-photos-pro-server-rule.md`); the B1 rule inherits it, it does not create it.
- **Identified**: 2026-10-07 · filed via mint_oi.sh from branch `pp-preexisting-ois`

Pre-existing; surfaced while reviewing the progress-photo PRO rule. Throwaway accounts can chain 7-day credits onto a referrer's PRO, which the progress-photo rule then honours like a paid subscription.

**Decision and measurements (2026-10-11).** The founder chose 7 referrals per 90 days (rolling) as final. Arithmetic: 7 x 7 days = 49 PRO days per 90 days at most, about 54%, roughly Rs 570 per 90 days at the Rs 349 monthly price; the uncapped case was permanent free PRO (12 referees x 7 days = 84 days per 84-day window). Corrections found while building it, from live reads: the table has NO `redeemed_at` (the clock is `created_at`; migration 037 only names an index `idx_referral_redemptions_redeemed_at`, on `created_at`, and `database.md` listed a column), and `referrer_rewarded` / `referee_rewarded` already existed with no writer and no reader, so migration 158 uses them as the "was this side credited" record and the cap counts credited rows only (an uncredited attempt must not extend a lock-out). Live state when read: 3 redemptions, all for one referrer, June 2026, so no live row is in any window. Plan-review round 1 found a P1 in the first design and it is fixed: `referral_redemptions.referee_id` was `ON DELETE CASCADE` and `delete-account` ends in `auth.admin.deleteUser`, so a throwaway referee that deleted its account took its credited audit row with it and reopened a slot (reproduced: 3 deletions turned 7 credits into 10). Round 2 found the same cascade on `referrer_id`: a deleted referrer took the `UNIQUE(referee_id)` guard of each of their referees with it, so a referee could redeem a SECOND code (reproduced) - with the referrer side capped, burner referrers that delete themselves would be the cheap farm, so it is closed too. Migration 158 now makes BOTH columns nullable with `ON DELETE SET NULL` (the row stays, the deleted party's id reads NULL; the restore path stores rows raw and the other readers filter by the signed-in user), inside a `lock_timeout` (the FK drop locks `public.users`), with a post-condition block that aborts if any foreign key over either column is not SET NULL. Residual, not closable in the schema: the cap is per ACCOUNT, so a referrer who deletes their account and signs up again starts with a fresh count. Round 1 also found that the old function body could deadlock on mutual redemption (P redeems Q while Q redeems P): measured 51 and 2 `deadlock detected` errors in two runs of 3000 opposite pairs on the old body, 0 on 158, which now takes BOTH users' advisory locks lowest-key-first. The two open product questions (invite copy; showing a referrer how many of 7 remain) are filed as OI-336 and do not block this entry.

**CLOSED 2026-10-11 (`oi320-referrer-cap`, migration 158, plan `docs/plans/oi320-referrer-cap.md`, ledger `docs/audit/oi320-referrer-cap.closure.yaml`):** migration 158 was applied to project `dedsavbjuwgarrhphgnl` through `apply_migration` on the founder's explicit go (2026-10-11), version `20261011182941`, after the plan review x2, the B-pass and the hermes pass (4 Sonnet seats, accepted). Pre-apply live re-read: function md5 `1066f4cb5b1c36058fd5c0b635e3209d`, exactly five constraints, both foreign keys `CASCADE`, both columns NOT NULL, 3 rows, 0 in the last 90 days, 0 in the last hour. Post-apply, read-only: the stored statement's sha256 equals the file's (`527999b4...ecafa`); function md5 `e69618b8bdabe6ef495a0a463efd51e0`, equal to a local apply of the same file; one function, `search_path=public`, ACL `{postgres,service_role}`, SECURITY DEFINER, returns void; both foreign keys `confdeltype n`; both columns nullable; `show lock_timeout` 0 on a fresh session; window-gap count still 0. `test/sql/oi320_referrer_cap_live_verify.sql` through `execute_sql`: 28 of 28 lines `ok` (its block always aborts; afterwards 3 rows, no NULL-party rows, no `AVYA-VERIFY` code, no new trial subscription). Founder answers the same day: the defaults are acceptable (a capped referrer's friend still gets 7 days; `referrer_id` `ON DELETE SET NULL`; the post-condition block; `lock_timeout`). The cap is per ACCOUNT, as stated above. The two product questions continue as OI-336. **Superseded 2026-10-12** by `referral-pay-on-conversion` (migration 159, plan `docs/plans/referral-pay-on-conversion.md`, ADR-0021): the founder replaced the 7-per-90-days cap with "the referrer is rewarded when the friend pays" (7 days monthly, 30 yearly, no cap); `redeem_referral_atomic` no longer counts or caps, and the verify, deletion, concurrency and contract files named above were replaced by their `referral_pay_on_conversion_*` successors. OI-336 was re-scoped to the referrer counts surface.

## OI-321 — clean-orphan-media rechecksIsPro uses .maybeSingle() (index.ts:120-129): a user with two unexpired active subscription rows gets an error, data null, and is treated as free - chat-media cleanup only

- **Status**: CLOSED · 2026-10-12 · branch `oi321-v1-close` · the commit carrying `closes-oi: OI-321` (`git log --grep='closes-oi: OI-321'`)
- **Blocked on**: — (resolved)
- **Verified**: 2026-10-07 - read `supabase/functions/clean-orphan-media/index.ts:120-129`: `.maybeSingle()` errors on two matching rows, `data` is null, `!!data` is false, so the user is treated as free. Found by the B1 Hermes pass (L1 note).
- **Identified**: 2026-10-07 · filed via mint_oi.sh from branch `pp-preexisting-ois`

Impact is limited to chat-media orphan cleanup (a user with two unexpired active rows is cleaned as if free); no PRO gate depends on this function.

**Corrections found while fixing it (2026-10-11, diagnose `docs/diagnoses/2026-10-11-clean-orphan-media-unreadable-pro-check-f0b6d8.md`):**
- The hole was LARGER than filed: `rechecksIsPro` kept only `data`, so ANY failed subscription read (not only the two-row `PGRST116`) read "free" and the next line deleted the object. The filed fix ("read the active rows with a limit and test for any") and the shared `isProUser` helper would have closed the two-row case and left the error case, because both answer `false` on a read error.
- It was NARROWER in reach than the title reads: the candidate RPC `find_orphan_chat_media` (migration 071; live body read with `pg_get_functiondef`) already excludes every user with an active unexpired subscription, so the recheck only matters when the user upgrades between the scan and the delete.
- It is a direct recurrence of `f2b9d4` (`ai-proxy` `checkPro`, the same missing `.limit(1)`) and bug class 2.49. A sweep of all 27 `from('subscriptions')` reads under `supabase/functions` found this the only user-keyed PRO read without `.limit(1)` and the only one whose unknown branch is destructive.
- Fix: `readProState` (pro / free / unknown) in `_shared/subscription.ts`, `clean-orphan-media/logic.ts` removing only on exactly `free`, the counts recorded on `cron_call_log.error_summary`, and a ratio rule (at least 5 undecided AND a majority of the scanned) that ends the run `failed` so `alert_cron_failures` pages the founder. Committed as `5c001dd6`, merged with PR #101 (`df2b1282`) and live since the v15 deploy of 2026-10-11 (the rollback it named did not exist: OI-334).

**CLOSED 2026-10-12 (V1 read, ledger `docs/audit/oi321-orphan-media-recheck.closure.yaml` row V1):** the first scheduled run after the v15 deploy (cron job `clean_orphan_media_daily`, 2026-10-12 03:00:02 UTC) is `cron_call_log` id 9752, status `success`, HTTP 200, empty `error_summary`, request id `76f39f0a`; the function log for that request, on deployment version 15, reads `scanned=0 deleted=0 skipped_pro=0 skipped_unknown=0 failed=0 already_gone=0`. Scope stated: the candidate set was empty, so the run proves the bundle boots, passes the cron auth and writes its telemetry, not the three-state PRO recheck against a live row (the fakes in `test/contracts/clean_orphan_media_*` carry that). Nothing was deleted. Follow-ups already on the board: OI-333 (a Deno discovery detail), OI-334 (the deploy tool's rollback gaps). The catastrophic tier for this function landed separately (`blast-radius-clean-orphan-media`).

## OI-344 — Referral reward hardening bundle (migration 160): credit select re-checks referee_id, batch order rotates, REVOKE writes on referral_redemptions from anon/authenticated, optional promo discount_pct ceiling

- **Status**: CLOSED · 2026-10-17 · branch `referral-migration-160` · the commit carrying `closes-oi: OI-344` (`git log --grep='closes-oi: OI-344'`)
- **Blocked on**: — (resolved)
- **Verified**: 2026-10-16 - by reading migration 159 (lines 203, 234, 275-281, 373-379) and, read-only, the live catalog: `referral_redemptions` grants INSERT/UPDATE/DELETE/TRUNCATE to `anon` and `authenticated` with row security on and a single SELECT policy ("Users can read own redemptions"); `promo_codes` has the policy "Anyone can read active promo codes".
- **Identified**: 2026-10-16 · filed via mint_oi.sh from branch `hermes-report-verdict-line`

Source: the 2026-10-16 hermes re-review of migration 159 (seats A, B and D; `docs/audit/2026-10-13-hermes-referral-pay-on-conversion.md`, round 2). Migration 159 is applied live and immutable, so each item below needs migration 160.

1. The credit select (159 lines 275-281) does not re-check `referee_id IS NOT NULL`. A reconcile that skipped a row locked by a referee deletion can be followed, milliseconds later, by a credit on that row's stale `converted_at` (B-pass finding 9, seat A finding 1). A one-off 7 or 30 days. Fix: add the predicate.
2. The credit batch is `ORDER BY converted_at, id LIMIT 50` (line 279). Rows that are skipped or fail permanently stay at the head and use batch slots every run; healthy rows starve only if 50 or more are stuck at once (seat A finding 2). Fix: rotate the order or exclude ids that failed in this run.
3. `anon` and `authenticated` hold INSERT, UPDATE, DELETE and TRUNCATE on `referral_redemptions` and 159 revokes none of it. Row security with no write policy blocks them today, but the table now decides PRO days, so a future careless policy would be a free-PRO mint (seat D finding 4). Fix: `REVOKE INSERT, UPDATE, DELETE, TRUNCATE ... FROM anon, authenticated`.
4. Optional: a `CHECK (discount_pct <= 70)` on `promo_codes` turns the OI-342 promise into a technical ceiling (seat D finding 3). Needs the founder's call on whether 100 percent comp codes are needed.
5. `redeem_referral_atomic` now calls the grant helper with `FOR UPDATE NOWAIT`, where 158 used a plain `UPDATE` that waited, so a legitimate redeem can raise 55P03 while a webhook holds the subscription row (seat A finding 3). Fix: retry once or fall back to waiting with a short lock timeout.

Each item needs a behavioural case in `test/sql/` with a mutation proof.

**CLOSED 2026-10-17 (`referral-migration-160`, migration 160, plan `docs/plans/referral-hardening-migration-160.md`, ledger `docs/audit/referral-hardening-migration-160.closure.yaml`):** migration 160 was applied to project `dedsavbjuwgarrhphgnl` on the founder's go (cloud version 20261017005132, 06:21 IST) and verified live (catalog checks, function md5s equal to the sandbox apply, `test/sql/referral_pay_on_conversion_live_verify.sql` 111 of 111 cases ok run as eight aborting chunks). Item 1 (stale credit): the credit select now carries `AND rr.referee_id IS NOT NULL` (diagnose c5e9a3; two-session case C14). Item 2 (batch order): NOT changed; `verified_clean` by the founder's acceptance on 2026-10-16 (starvation needs 50 or more stuck rows at once, live 0; the failed and stalled alerts surface a stuck row). Item 3 (grants): `REVOKE ALL` from PUBLIC, anon and authenticated on `referral_redemptions`, then `GRANT SELECT` on six columns to `authenticated`, which hides the five payment-status columns from every client; a `DO` self-check aborts the apply if any client privilege survives. The new `public.referrer_summary()` returns the referrer's aggregates (U2 server half). Item 4 (promo ceiling): the founder chose 90 percent (not 70); `promo_codes_discount_pct_check` was replaced 1..100 -> 1..90. That ceiling is ABOVE the monthly break-even of 76.7 percent, so the economics question stays open under OI-342. Item 5 (redeem lock wait): `redeem_referral_atomic` retries the grant 3 times, 0.25 s apart, on `lock_not_available` only (diagnose f2d6b8), re-checking the paid-plan refusal after each pause.

## OI-342 — Promo-discounted payments count toward the referral reward at full value: subscriptions stores no amount paid and promo_code_uses has no link to a payment, so a 99 percent promo yearly payment of 29.99 rupees earns the referrer 30 days

- **Status**: CLOSED · 2026-10-17 · founder decision in chat, no code change (see "Decision 2026-10-17" below)
- **Blocked on**: — (resolved)
- **Verified**: 2026-10-13 - by reading `backups/live_schema_columns.json` and the live promo table. `subscriptions` has no amount or promo column. `promo_code_uses` has `code, user_id, plan_purchased, original_amount, discount_applied, final_amount, used_at` but NO payment id or subscription id, and its insert is non-fatal, so a missing row cannot be told from a full-price payment. Live `promo_codes` read 2026-10-13: 3 codes, all active, maximum discount 30 percent, none at or above the break-even below.
- **Identified**: 2026-10-13 · filed via mint_oi.sh from branch `referral-pay-on-conversion`

Source: plan section 6 and closure ledger item X4. Filed at the founder's request.

Impact: 7 PRO days are worth about 81 rupees (349 / 30 x 7). A payment discounted by more than about 76.7 percent therefore pays the referrer more than the friend paid: a 99 percent monthly payment is 3.49 rupees for 7 days; a 99 percent yearly payment is 29.99 rupees for 30 days (worth about 349). `create-razorpay-order` honours any active code, and the table's policy lets anyone read active codes, so a leaked high-discount code plus fresh accounts that each wait out 7 days of trial is the exposure. Today none exists. Control until fixed: keep promo codes below 76.7 percent.

**Update 2026-10-17 (migration 160 applied):** the founder set a technical ceiling of 90 percent on `promo_codes.discount_pct` (a CHECK, 1..90, replacing 1..100; live codes are 30, 20 and 15 percent). That removes the 91 to 100 percent codes and the zero-paise order, but 90 is still ABOVE the break-even: a 90 percent MONTHLY payment is 34.90 rupees for a reward of 7 days worth about 81 rupees, and a 90 percent YEARLY payment is 299.90 rupees for 30 days worth about 349 (the yearly break-even is 88.4 percent, the monthly one 76.7). The control below therefore still stands: keep promo codes below 76.7 percent until the floor in the decision below exists. Free-access codes (PRO with no payment) are a separate feature, OI-347.

Fix options: (a) capture the amount actually paid on the `subscriptions` row (a new column written by `verify-payment` and `razorpay-webhook`, both catastrophic) and let the job count a payment only above the floor; (b) a join from the payment to `promo_code_uses` on `user_id`, `plan_purchased` and time, which needs no payment-function change but is fragile (the insert is non-fatal and carries no payment id). (a) is the sound one.

**Decision 2026-10-17 (founder, in chat):** the 90 percent ceiling stays, and no floor is built. The ceiling is a permission (the highest percent a code may carry), not a discount given: the founder chooses each code's percentage, so the exposure exists only if the founder creates a code above the break-even. The operating rule that remains is the founder's own: keep each promo code below 76.7 percent (monthly break-even; the yearly one is 88.4). Live `promo_codes` read 2026-10-13 held 30, 20 and 15 percent. Re-open only if a code at or above 76.7 percent is ever created or a leaked code is found; the fix then is option (a) above (capture the paid amount in `verify-payment` and `razorpay-webhook`, catastrophic tier).

## OI-356 — Active Workout U1b: edit mode, UNDO, un-log, last-exercise emphasis and scroll for the one-LOG-per-exercise flow

- **Status**: CLOSED · 2026-10-20 · branch `log-exercise-batch2` · the commit carrying `closes-oi: OI-356` (`git log --grep='closes-oi: OI-356'`)
- **Blocked on**: — (resolved)
- **Verified**: 2026-10-20 - by behavioural, widget and pure tests on the branch (listed in the closing note); not yet on a device (flip precondition 3)
- **Identified**: 2026-10-18 · filed via mint_oi.sh from branch `active-workout-log-exercise`

Source: batch 2 of `docs/plans/active-workout-log-exercise.md` (title kept from minting; scope re-cut by the founder 2026-10-19: "go with 2 + 1 split, drop save changes").

Scope (the FLIP-READY batch): UNDO toast after LOG (snackbar recurrence class `b4e7f1`, `s1n4c0`, full diagnose template), the MIRROR mechanism (set 1's typed value copies into blank, untouched fields of the same exercise; no fading) for weight AND duration AND distance: weight is blank for a new user, and duration/distance are blank for every user (e8f95e), so timed/cardio/distance exercises block LOG on every set without it (B-pass finding 5, 2026-10-19), last-exercise emphasis ("All exercises logged." + gold FINISH WORKOUT). Dropped: "Save changes"/edit mode (U1a's validated capture-on-change saves edits) and a separate un-log button (UNDO + the `-` stepper cover it; D1 = no skipping a middle set). Moved to OI-357: auto-scroll.

Impact: the HARD flip precondition for `enable_log_exercise_button`; the flag flips after this lands.

**CLOSED 2026-10-20 (`log-exercise-batch2`, plan `docs/plans/log-exercise-batch2.md`, record `docs/plan-reviews/log-exercise-batch2.md`, ledger `docs/audit/log-exercise-batch2.closure.yaml`, diagnose `c7d2a9`):** all three scope items shipped behind `enable_log_exercise_button` (still default OFF). UNDO: an in-tree `LogUndoToast` at the top of the exercise list (not a SnackBar, so the `b4e7f1`/`s1n4c0` class cannot recur), driven by a session-only `LogUndoRecord` and the new writer `ActiveWorkoutNotifier.unlogSets` (unchecks exactly the sets the LOG checked; refuses while `completeWorkout` runs, via `_completing`). MIRROR: set 1's typed weight, duration or distance copies into the blank, untouched fields of the same exercise (`mirrorTargets`, `_mirrorFrom` in `exercise_card.dart`); a hand-edited field stops following. Last-exercise emphasis: "All exercises logged." above FINISH, and FINISH stays outline until every exercise is logged (LOG mode only). Found on the way and filed, not fixed here: OI-358 (a duplicate exercise name crashes the screen). Flip preconditions 2-5 in `docs/ship_dark_pending_review.yaml` remain.

## OI-361 — Completing a workout with zero logged sets must not be allowed

- **Status**: CLOSED · 2026-10-20 · branch `log-exercise-flip` · the commit carrying `closes-oi: OI-361` (`git log --grep='closes-oi: OI-361'`)
- **Blocked on**: — (resolved)
- **Verified**: 2026-10-20 - by behavioural, widget and pure tests on the branch (U-E1..U-E5, listed in the closing note); not yet on a device (OI-348 A12)
- **Identified**: 2026-10-20 · filed via mint_oi.sh from branch `log-exercise-flip`

Founder decision (chat, 2026-10-20): a workout with zero logged working sets must not complete. Today it does, on both flag paths. FINISH -> COMPLETE runs `ActiveWorkoutNotifier.completeWorkout` (one caller, `finish_dialog.dart` COMPLETE). That method skips every exercise with no saved set (`train_provider.dart:2045`, `if (exerciseSets.isEmpty) continue;`), and then, regardless, it:
- calls `WorkoutWriteService.markCompleted` (`:2068`), which stamps the `schedule_*` day `completed` and writes `wlog_*`;
- adds 1 to `total_workouts_done` (`:2076`);
- recomputes the daily streak (`:2089`) and the weekly streak (`:2117`);
- runs `BadgeService.instance.checkAll()` (`:2170`).

The completion sheet then celebrates `Workout Complete!` / `0 SETS LOGGED` (`completion_sheet.dart:40`). The user earns streak, badge and plan-completion credit for no work: the psychology lens "never show progress the user did not earn" is broken, and the training record is wrong.

"Zero" is what `completeWorkout` would save: no checked, non-warm-up set with values. The flip plan (`docs/plans/log-exercise-flip.md` §3) extracts this as `ActiveWorkoutData.saveableSetIndexes` / `workingSetCounts`. A workout whose only checked sets are warm-ups is zero.

To plan:
- In the FINISH dialog, COMPLETE is disabled (or replaced) when the saved working count is 0, with honest copy, plus a clear way out: keep training, or discard the session (`cancelWorkout`).
- A notifier-level guard in `completeWorkout` itself (defence in depth): return without `markCompleted`, streak or badge writes when nothing would be saved.
- Both flag paths: OFF counts `completedSets`, LOG mode counts `workingSetCounts`.
- A behavioural test drives the real `completeWorkout` with zero saveable sets and asserts no `wlog_*` row, no schedule status change, an unchanged `total_workouts_done`, and no streak change.

The coach path (`tool_dispatcher._maybeCompleteScheduledDay`) completes a day only after a `logSet`, so it always has a set. Confirm while planning.

This interacts with the flip plan: its §3 keeps COMPLETE enabled with `Nothing logged yet. Completing now saves no sets.` (ledger `ZERO-SET-COMPLETION`). If the founder folds this OI into the flip batch, that row becomes the block.

**CLOSED 2026-10-20 (`log-exercise-flip`, unit U-E of plan `docs/plans/log-exercise-flip.md`, record `docs/plan-reviews/log-exercise-flip.md` round 7, ledger `docs/audit/log-exercise-flip.closure.yaml` rows `ZERO-SET-COMPLETION` and `CHAT-DRAFT-ZERO-SET`, diagnose `e3a6c1`):** one predicate, `ActiveWorkoutData.hasSaveableSet` (over `saveableSetIndexes`, the exact sets `completeWorkout` saves). `completeWorkout` returns on its first line when nothing would be saved (review mode keeps its path), and the FINISH dialog, both flag modes, disables COMPLETE and says "No working sets logged (warm-ups don't count). Log one to complete, or cancel the workout."; it scrolls while blocked and keeps the re-opened / typed lines. Plan review round 7 found the same class on the coach chat path: `submitWorkoutDraft` completed a draft with no sets. Fixed in the same batch: `draftHasLoggableSet` guards the submit and disables the confirm card's CONFIRM. Tests: `test/contracts/log_exercise_flip_behavioral_test.dart` (U-E1, the real awaited `completeWorkout`), `test/contracts/zero_set_completion_behavioral_test.dart` (U-E4/U-E5), `test/features/train/log_exercise/log_exercise_finish_dialog_test.dart` (U-E2, U-E2b, U-E2c, U-D4), `log_exercise_logic_test.dart` (U-E3).

## OI-149 — breathing_cue holds a bare number on 136 of 292 rows; the original text is unrecoverable (P2)

- **Status**: CLOSED · 2026-10-22 · branch `library-data-repair` · the commit carrying `closes-oi: OI-149` (`git log --grep='closes-oi: OI-149'`)
- **Blocked on**: **the founder** — 136 replacement cues have to be authored, because the original
  text exists nowhere. This is a copy-writing task, not an engineering one.
- **Verified**: 2026-08-29 — counted, and the recovery paths exhausted (below).

**The defect, measured:** exactly **136** of 292 rows match `^\d+(\.\d+)?$` in `breathing_cue`,
and exactly **136** carry a null `met_value`. The intersection is 136 and neither side has a
row the other lacks — a spreadsheet column shift dropped `met_value` into `breathing_cue` and left
its own column empty. `met_value` is read nowhere in `lib/`, so only the breathing copy was lost.

**Both recovery paths were checked and both are dead:**

1. **The cloud seed migrations do not carry the field.** `074_seed_exercise_library.sql` and
   `125_reseed_exercise_library.sql` insert **20 columns**, and `breathing_cue` is not among them —
   `125`'s own header comment lists it under *"JSON-only fields"*.
2. **Git history never had it.** All **19** revisions of `assets/data/exercise_library.json` back to
   2026-04-14 carry `Lateral Raise` with `breathing_cue: "5"`. The shift predates the file's entry
   into the repo, so `git show <rev>:` recovers nothing.

**Shipped state after `exercise-plates`:** BOTH surfaces that render this field now suppress a
numeric value rather than printing "BREATHING / 5" —
`lib/shared/widgets/exercise_plate/exercise_plate_sheet.dart` and
`lib/features/train/screens/active_workout/coaching_content_panel.dart`, pinned together by
`test/contracts/breathing_cue_numeric_suppressed_test.dart`. So the symptom is gone and 136
exercises simply show no BREATHING section.

⚠ **That makes this LESS likely to be noticed, not more** — which is exactly why it is filed rather
than left to the guards. The fix is 136 lines of coaching copy.

**CLOSED 2026-10-22 (`library-data-repair`, Batch A Task 1 of plan `docs/plans/2026-10-22-library-data-repair.md`, diagnose `b7d3e1`):** the premise above was wrong. The text was never lost, only SHIFTED: on the 136 rows every field from `met_value` to `source` sat one column right in file key order, so the breathing text was in `coaching_cues`, the cues in `common_mistakes`, the mistakes in `warmup_protocol` and the warm-up in `pro_tip`. Only the original `pro_tip` and `source` fell into boolean columns and are lost. `scripts/repair_exercise_library_v12.js` (`repairText`) moved every value back and split every cue list into one cue per item; nothing had to be re-authored. Test: `test/contracts/exercise_library_text_shape_contract_test.dart`. The cloud copy is re-seeded by the same batch.

## OI-370 — Train: the expanded day row does not show a coach-logged exercise until a page reload

- **Status**: CLOSED · 2026-10-22 · branch `train-coach-log-refresh` (PR #144) · the commit carrying `closes-oi: OI-370` (`git log --grep='closes-oi: OI-370'`)
- **Blocked on**: — (resolved)
- **Verified**: 2026-10-22 - by behavioural and widget tests on the branch (listed in the closing note); not yet on a device or on the web build
- **Identified**: 2026-10-21 · filed via mint_oi.sh from branch `observations-a12-web`

Found in the founder's A12 web walk 2026-10-21. A Bench Press logged from the coach chat (legacy `WorkoutLogConfirmCard` CONFIRM, row written 13:29:36 IST) did not appear in the Train tab's expanded day row until the page was reloaded. The row write itself was correct.

Mechanism: the Train screen rebuilds on `ref.watch(currentPlanProvider)` (`lib/features/train/screens/train/screen.dart:116`), and the expanded row reads exercise logs straight from the repository on rebuild (`lib/features/train/screens/train/expanded_exercises.dart:7`, `WorkoutRepository.getExerciseLogsForDate`). The coach chat's workout paths never invalidate `currentPlanProvider`: `submitWorkoutDraft` (`lib/features/ai_coach/services/conversational_log_handler.dart:321-328`) invalidates only calendar week, streak and today's workout, and its comment says `WorkoutWriteService.onInvalidate` handles the rest, but that hook is never assigned (`lib/core/services/workout_write_service.dart:86`). The typed-intent path (`ToolDispatcher._invalidateWorkoutProviders`, `lib/features/ai_coach/services/tool_dispatcher.dart:1839-1875`) has the same gap. Reproduced in a widget test (Train visible and offstage).

Fix: plan `docs/plans/train-coach-log-refresh.md` (branch `train-coach-log-refresh`, blast radius account, tier M): one `invalidateWorkoutSurfaces` helper used by all three coach paths, plus a saved state on the workout confirm card (`✓ WORKOUT LOGGED`, about 1.5 s, haptic), founder-approved 2026-10-21.

**CLOSED 2026-10-22 (`train-coach-log-refresh`, PR #144, plan `docs/plans/train-coach-log-refresh.md` rev 11, record `docs/plan-reviews/train-coach-log-refresh.md`, ledger `docs/audit/train-coach-log-refresh.closure.yaml`, diagnose `e2a418` / `5aa251`):** the three coach write paths (tool dispatcher, chat draft `submitWorkoutDraft`, completion prompt) call one helper, `invalidateWorkoutSurfaces` (`lib/features/train/providers/workout_surface_invalidation.dart`, 7 providers including `currentPlanProvider`), through the container captured before the first await, so a card disposed mid-submit still refreshes Train. The chat workout card now reports saved / day-not-marked / partial / none-saved instead of success on a failed write. Tests: `test/contracts/workout_surface_invalidation_test.dart`, `test/ai_coach/workout_log_confirm_card_saved_signal_test.dart`. Device and web check still owed (OI-348 A12).

## OI-371 — Train: exercise names in the expanded day row are cut to about 4 characters at phone width

- **Status**: CLOSED · 2026-10-22 · branch `train-coach-log-refresh` (PR #144) · the commit carrying `closes-oi: OI-371` (`git log --grep='closes-oi: OI-371'`)
- **Blocked on**: — (resolved)
- **Verified**: 2026-10-22 - by behavioural and widget tests on the branch (listed in the closing note); not yet on a device or on the web build
- **Identified**: 2026-10-21 · filed via mint_oi.sh from branch `observations-a12-web`

Found in the founder's A12 web walk 2026-10-21 (Train tab screenshot at phone width): names show as "Barb…", "Leg…", "Benc…".

Mechanism: the expanded day row (`lib/features/train/screens/train/expanded_exercises.dart:98-121`) is `Row[Icon, SizedBox(8), Expanded(Text(name, ellipsis)), Text(detail)]`. The detail text ("3 sets 10 reps 60 kg") takes its full width first, so at 320-360 dp the name gets what is left, a few characters, and is cut with an ellipsis on one line.

Fix: same plan as OI-370. The name gets its own line with no line limit and the detail wraps under it (`ExpandedExerciseLogRow`), tested at 320 dp × 1.0/1.3/2.0 text scale with long real names.

**CLOSED 2026-10-22 (`train-coach-log-refresh`, PR #144, same plan and ledger, diagnose `2e8b8f`):** the expanded day row (`ExpandedExerciseLogRow`) gives the name its own line with no line limit and wraps the detail under it; counts read `1 set` / `N sets`, numbers stay with their units (NBSP). Tested at 320 dp × 1.0/1.3/2.0 text scale with long real names in `test/features/train/expanded_exercise_log_row_test.dart`. Cardio minutes read 0 because of a separate pre-existing bug in `logExercise` (filed separately). Device and web check still owed (OI-348 A12).

## OI-384 — Claude Code hooks fail open when the session shell sits in a subdirectory: relative 'dart run scripts/<hook>.dart' exits 255 (non-blocking), so git-safety, memory-guard, discipline and Stop hooks do not run, and the stray <subdir>/.dart_tool/ blocks worktree retirement

- **Status**: CLOSED · 2026-10-21 · diagnose `8f3e35` · branch `hook-cwd-fail-open` · the commit carrying `closes-oi: OI-384` (`git log --grep='closes-oi: OI-384'`)
- **Blocked on**: — (resolved)
- **Verified**: 2026-10-21 - by `test/scripts/claude_hooks_cwd_independent_test.dart` (every real hook command run from subdirectories, a linked worktree, a nested repo and outside any repo, under dash and bash; C11 runs the real git-safety guard from `supabase/functions` and sees it block a raw commit) plus the `precheckRoot` and retirement tests; 18/18 mutants red. Two live checks remain and are tracked, not dropped: the post-merge probe (plan 3.5: from a subdirectory, a raw `git commit --dry-run` must print `[git-safety] BLOCKED`) is run by the merging session on the VPS, and the Windows check is OI-348 W1 (same precedent as OI-361, closed with its device check on OI-348 A12).
- **Identified**: 2026-10-21 · filed via mint_oi.sh from branch `hook-cwd-fail-open`

How closed: (1) all nine `.claude/settings.json` hook commands resolve the checkout root (git toplevel holding the script, else `CLAUDE_PROJECT_DIR`, else `.`) and `cd "$r" || exit 1` before `dart run`; (2) `git_safety_hook.dart`'s plan-review precheck resolves its root through the pure `precheckRoot` instead of the payload cwd; (3) `supabase/functions/.dart_tool/` joins `regenerableIgnoredPaths` as one exact entry. Transcript audit: 253 Bash calls ran from a subdirectory across 19 transcripts; no raw git landed through the gap. Plan `docs/plans/hook-cwd-fail-open.md`.

## OI-380 — Train: the expanded day row shows 'N sets 0 reps X kg' for distance-type exercises

- **Status**: CLOSED · 2026-10-22 · branch `cardio-duration-distance` · the commit carrying `closes-oi: OI-380`
- **Blocked on**: — (resolved)
- **Verified**: 2026-10-22 - by behavioural tests on the branch (listed in the closing note); not yet on a device
- **Identified**: 2026-10-21 · filed via mint_oi.sh from branch `observations-a12-web`

`lib/features/train/screens/train/expanded_exercises.dart:78-96` has branches for timed, cardio, weight and reps-only, but a distance-type exercise falls through to the weight/reps branch and shows `N sets · 0 reps · X kg`. Found by the round-1 exposure review of `docs/plans/train-coach-log-refresh.md` (R1B-10).

To do: a distance branch (`distance_km`, with time if present), using the shared set-count helper from that batch.

**CLOSED 2026-10-22 (`cardio-duration-distance`, OI-389 Batch 1a, plan `docs/plans/cardio-duration-distance.md` rev 12, record `docs/plan-reviews/cardio-duration-distance.md`, ledger `docs/audit/cardio-duration-distance.closure.yaml`, diagnose `e7240a`).** `exerciseLogDetail` (`lib/features/train/utils/exercise_log_detail.dart`) has a distance branch through `cardioDistanceDetail`: `1 set · 40 m · 40.0 kg`, `1 set · 1.2 km · 40.0 kg`, a reps-rule row `4 sets · 40 reps · 40.0 kg`; a zero part is omitted. Tests T4, T23 in `test/contracts/cardio_duration_distance_writer_to_reader_test.dart`; mutant M20 red.

## OI-382 — WorkoutWriteService.logExercise accepts a negative durationSec (only weight and reps are validated), so a negative duration can reach an exlog row

- **Status**: CLOSED · 2026-10-22 · branch `cardio-duration-distance` · the commit carrying `closes-oi: OI-382`
- **Blocked on**: — (resolved)
- **Verified**: 2026-10-22 - by behavioural tests on the branch (listed in the closing note); not yet on a device
- **Identified**: 2026-10-21 · filed via mint_oi.sh from branch `observations-a12-web`

`WorkoutWriteService.logExercise` (`lib/core/services/workout_write_service.dart:119-121`) validates only `weightKg >= 0` and `reps >= 0`; a set with a negative `durationSec` is written to the exlog row. `markCompleted` does reject a negative `durationSec` (`fail('durationSec must be >= 0')`). Found by the round-4 ground-truth review of `docs/plans/train-coach-log-refresh.md` (probe-verified). The coach chat path can produce it from a model-emitted draft; the edit sheet will filter digits only after that batch.

Note: the `train-coach-log-refresh` behavioural test for "sets saved, day not marked done" uses exactly this gap as its seam (a timed set with `durationSecs: -100`). Fixing this OI moves that test to another `markCompleted` failure seam (said in the test comment).

To do: validate `durationSec >= 0` (and `distanceKm >= 0`) in `logExercise` alongside weight and reps; a writer test.

**CLOSED 2026-10-22 (`cardio-duration-distance`, OI-389 Batch 1a, diagnose `e7240a`).** `logExercise` and `editLog` (per set, after the `sets_detail` translation; a legacy top-level total bounded × the set count) refuse a duration outside 0..21600 s or a km outside 0..300 with `WriteResult.invalid('duration_out_of_range' | 'distance_out_of_range')`, reading the RAW values; `validateSetInputs` blocks LOG at 360 MIN / 21600 SEC / 300 KM. The chat-card fixture that used the gap (`badPlank`) now pairs a valid 60 s set with the filtered -100 s set (T22). Tests T18 in `test/contracts/cardio_duration_distance_writer_to_reader_test.dart`; mutants M18, M19, M29, M42 red.

## OI-390 — Coach and Home say 'You skip Sunday workouts 100% of the time' for a rest day: getDayOfWeekCompletionRates returns 0 for a weekday with nothing scheduled and the day-of-week pattern reads it as 0% completion

- **Status**: CLOSED · 2026-10-23 · branch `dow-skip-rate` · the commit carrying `closes-oi: OI-390`
- **Blocked on**: — (resolved)
- **Verified**: 2026-10-23 - by behavioural tests on the branch (listed in the closing note); not yet on a device
- **Identified**: 2026-10-22 · filed via mint_oi.sh from branch `dow-skip-oi`

Found by the founder on 2026-10-22 (web, PRO test account): the coach's reply to `Status check.` (the coach-log-truth S0 smoke) listed under "Notices": "You have a 100% skip rate on Sunday workouts". Sunday is a rest day on that plan, so there is no Sunday workout to skip.

Writer: `WorkoutRepository.getDayOfWeekCompletionRates` (`lib/features/train/repositories/workout_repository.dart:1246`) walks the last 8 weeks, counts `schedule['type'] == 'workout'` days per weekday and the `completed` ones, and returns `rates[name] = total > 0 ? done / total : 0;` (`:1283-1287`). A weekday with NOTHING scheduled gets `0`, the same value as "scheduled and never done". The walk starts at `i = 0`, today, so a workout planned for today and not yet done also counts as missed (`:1267-1268`).

Reader: `PatternDetector._dayOfWeekPattern` (`lib/features/ai_coach/services/pattern_detector.dart:405-428`) picks the worst day with a rate `< 0.5` and emits `coachNotice` "Skips <day> workouts <100-pct>% of the time." and `userMessage` "You tend to skip <day> workouts (only <pct>% completion). Consider swapping that day." Its own comment says "with enough data (at least some scheduled)", but the rate map cannot say "none scheduled". Severity medium, so `AiSnapshotBuilder._getCoachNotices` (`lib/features/ai_coach/services/ai_snapshot_builder.dart:998-1005`, drops only low, top 5) sends it to the model, and the Home insight card (`lib/features/home/widgets/insight_card.dart:84`) and the deep-analysis card (`lib/features/ai_coach/widgets/deep_analysis_card.dart:48`) can show the user message.

Who gets it: the default day patterns never schedule Sunday (`lib/core/services/workout_schedule_read_service.dart:2189-2201`: 3/4/5/6 days), so every user below 7 days a week has at least one weekday with nothing scheduled, and the pattern fires on the first such day in Monday-to-Sunday order (a 3-day user is told they skip Tuesday). It shows whenever no higher-severity insight crowds it out of the top 5. A user who chose their own days (`preferredDays`) or swapped a workout onto a weekday gets real rates for that day.

Class: writer/reader drift on a value's meaning (`0` = "no data" to the writer, "0% done" to the reader). Not a recurrence of an indexed bug (`docs/diagnoses/INDEX.md` has no day-of-week or skip-rate entry).

To plan (tier M: Train + coach files): the rate map omits weekdays with nothing scheduled (or carries the counts), the pattern needs a minimum sample (about 3 scheduled sessions on that weekday) before it can fire, and the window ends yesterday (today is never a miss). Behavioural tests: a 6-day plan over 8 weeks never names Sunday; a 3-day plan never names Tuesday/Thursday/Saturday/Sunday; a real 0-of-4 Monday still fires; today's unfinished workout is not counted. Check the other readers of `getDayOfWeekCompletionRates` (none today besides the pattern) and the weekend-nutrition pattern for the same "empty means zero" shape while there.

**CLOSED 2026-10-23 (`dow-skip-rate`, Batch A, plan `docs/plans/dow-skip-rate.md` rev 5, approved by the founder 2026-10-23, record `docs/plan-reviews/dow-skip-rate.md`, ledger `docs/audit/dow-skip-rate.closure.yaml`, diagnose `132315`).** `getDayOfWeekCompletionStats` replaces the rate map: one IST walk (`_eligibleDaysBack`) from yesterday back, anchored, through `classifyScheduleDay` (`lib/core/utils/schedule_day_eligibility.dart`), so a weekday with nothing due has no entry and travel / paused / pre-onboarding days are not misses while `custom_template` and `logged` completions count. The pattern fires only for a singled-out weekday (eligible ≥ 3, rate < 0.5, ≥ 2 isolated misses, recent) and says `Missed N of M scheduled <Day> workouts since <date>.`; `getWorkoutAdherence` shares the walk and omits `rate_percent` when nothing was due. Live: 0 accounts fire (22 under the old rule); upendra names no day. Tests `test/contracts/day_of_week_completion_writer_to_reader_test.dart` (T1–T16, T7/T14 on upendra's live rows) and `test/features/dev/sim_skips_day_test.dart`; 18 of 18 mutants red. Split out: OI-397 (Batch B, IST throughout), OI-398 (rolling-context re-embeds), OI-399 (`getProgressSummary` adherence). The stale-claim deletes (D3) wait for the fixed build on device (ledger). Device check: the U6 seeded account (dev button "Sim +4 wk, skip Mondays").

## OI-401 — Thin-day top-up: a generated day left with fewer than 3 exercises by injury filtering gets safe moves for its own muscles, then safe core (founder option b, 2026-10-23)

- **Status**: CLOSED
- **Blocked on**: the v14 injury re-check (`docs/plans/2026-10-23-library-injury-recheck.md`) merging first (founder order 2026-10-23: tags, then this, then B2).
- **Verified**: 2026-10-23 — `test/plan_generator/injury_floor_sweep_test.dart` over 1,728 single-injury plans (13,824 days, flag OFF): today 28 days have fewer than 3 exercises and none has 1; with the final v14 tags, 74 do and 19 have exactly one (see the measured paragraph below; the first-cut examples are not repeated because they were not re-checked on the final library).
- **Identified**: 2026-10-23 · filed via mint_oi.sh from branch `library-injury-recheck`

**Measured AFTER the v14 tags (2026-10-24, `test/plan_generator/injury_floor_sweep_test.dart`, flag OFF, final library; empty / thin / one-exercise, BEFORE in brackets):** singles 3 and 5 days 0 / 74 / 19 (0 / 28 / 0); singles 4 and 6 days 1 / 75 / 13 (0 / 24 / 0); pairs of knee, shoulder, lower_back, wrist, elbow, hip at 3 and 5 days 4 / 531 / 197 (2 / 219 / 51); pairs at 4 and 6 days 6 / 647 / 241 (2 / 228 / 66); repeat phase at 3 to 6 days 0 / 768 / 310 (0 / 506 / 147). Shoulder is most of it: 51 of the 74 single-injury thin days, and the bodyweight tier has no safe press left once every push-up variant is shoulder-tagged. The empty days: pairs 3/5 days = knee+hip and knee+lower_back (both empty before) plus lower_back+hip at 3 and 5 days (Deficit Reverse Lunge is now hip-tagged); the 4/6-day empties are bodyweight build_muscle advanced 4-day push or pull days. The sweep holds `kPairsEmptyBaseline` 4, `kPairs46EmptyBaseline` 6 and `kSingles46EmptyBaseline` 1 until this lands, then all three go to 0.

**The defect.** Injury filtering can leave a generated day with one or two exercises. `_cascadeFill` drops a slot when no safe candidate exists (the safe-omission rule), and nothing refills the day afterwards. A repeat phase also drops now-contraindicated pins with no refill (`exercise_selector.dart:994`).

**Founder decision (2026-10-23, option b).** When a day ends up with fewer than 3 exercises, top it up with safe moves for that day's own muscles from a neighbouring movement type, then with safe core moves, then stop. Industry check given at the time: Fitbod sizes a session by duration and fills it with what remains.

**Done when.** Its own plan, ×2 review and PR land. A behavioural sweep then shows 0 one-exercise days and no unsafe pick, for single injuries, pairs and repeat phases. B2's set budget counts the added moves.

**CLOSED 2026-10-24 (`thin-day-topup`, plan `docs/plans/2026-10-24-thin-day-topup.md` r3 with rulings R1 to R13, record `docs/plan-reviews/thin-day-topup.md`, ledger `docs/audit/thin-day-topup.closure.yaml`, diagnose `2d04d7`, B-pass `docs/reviews/thin-day-topup-bpass.md`).** `ExerciseSelector.topUpDays` runs on the finished day list at the three exits (the `pickV4` cascade end, the B1 `_pickCoreList` return, the `buildPinnedDays` end), injured users only, kill-switch `disable_thin_day_topup` (default ON): a variant under 3 exercises gains safe moves for the day's own muscles (own pattern, then neighbour patterns, then core) and then stops; `plan_generator.dart` is untouched. Measured on the real generator over 7,200 runs (empty / thin / one-exercise, BEFORE with the kill-switch set, then AFTER): singles 3/5 days 0/74/19 to 0/0/0; singles 4/6 days 1/75/13 to 0/0/0; pairs 3/5 days 4/531/197 to 0/2/0; pairs 4/6 days 6/647/241 to 0/6/0; repeat 0/768/310 to 0/0/0; unsafe, unresolved, unperformable and duplicate picks 0; the sweep gates all of it. The residual is one persona (shoulder + lower_back, bodyweight, beginner, 5/6 days: Plank and Dead Bug on one upper day), filed as OI-408. The full suite and the B-pass found three more things, all fixed in this batch: a swapped-out curated sub topped back in (L6), the B1 gate seeing three retired rows the top-up adds (pinned as R9 evidence; the core-list-only question is on the `enable_core_list_pool` entry of `docs/ship_dark_pending_review.yaml`), and the core stage taking `Dragon Flag` from phase 2 (now foundational-first in every phase, and a skill or olympic row is never added). The top-up runs before B2's set budget, so the budget counts the added moves.

## OI-406 — promo_codes is readable with the public anon key: every active promo code and its discount can be listed without signing in

- **Status**: CLOSED · 2026-10-25 · diagnose a6c2e9 · branch `promo-limit-7` · the commit carrying `closes-oi: OI-406`
- **Blocked on**: — (resolved)
- **Verified**: 2026-10-24 - live, not inferred. `aclexplode(relacl)` on `public.promo_codes`: `anon` and `authenticated` each hold DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE, every one granted by `postgres`; no PUBLIC entry; no column grants; `pg_policies` has one row, "Anyone can read active promo codes" (SELECT, roles public, `is_active = true`, from `20260330_create_promo_codes.sql:28`). A count-only request with the anon key answered 206 `content-range: */3`. The pre-apply run of `test/sql/promo_codes_no_client_access_live_verify.sql` read `SUMMARY ok=10 fail=6` (P1 anon read and P2 authenticated read both `VERIFY_UNEXPECTED_OK 3`; P3-P5 and P14 the grants and the policy).
- **Identified**: 2026-10-24 · filed via mint_oi.sh from branch `promo-codes-server-only`

**The defect.** Anyone with the app's public anon key (it ships in the web bundle and the APK) can list every active promo code with its discount, expiry and use counts, without signing in. No client reads the table (`lib/` and `web/` never name it); the four payment Edge Functions read it through the service role. The policy's comment ("needed for client validation") is stale: validation moved to the JWT-authenticated `validate-promo`.

**The fix (branch `promo-codes-server-only`, diagnose `a6c2e9`).** Migration 163 `promo_codes_server_only_access`: `DROP POLICY IF EXISTS` that policy and `REVOKE ALL ON TABLE public.promo_codes FROM PUBLIC, anon, authenticated`; RLS stays enabled; `service_role` keeps its grant. File `supabase/migrations/163_promo_codes_server_only_access.sql` (drafted under `docs/plans/promo-codes-server-only/` because Gate 14 fails an unledgered file in `supabase/migrations/`; moved with its ledger entry after the apply). Pins: `test/contracts/promo_codes_server_only_writer_to_reader_test.dart` (10 tests, 23 mutants red), the live verify above (16 cases) and the rehearsal `test/sql/promo_codes_server_only_rehearsal.sql` (the verify plus the migration, one aborting statement). Plan: `docs/plans/2026-10-24-payment-hardening.md` section 3 U4.

**Done when.** The migration is applied live with the founder's go; the rehearsal reads 16 `ok` and leaves nothing behind; the live verify then reads `SUMMARY ok=16 fail=0`; an anon-key count-only request answers 401/403 instead of `*/3`; a signed-in `validate-promo` call still answers; the file and its `backups/applied_migrations.json` entry are merged to `main` with CI green. Blast radius: `platform`.

**Update 2026-10-24 (live apply, the founder's go).** Rehearsal 16 of 16 ok, nothing persisted, 0 locks on `promo_codes`. Applied via MCP `apply_migration` (cloud version `20261024121637`). Post-apply verify `ok=16 fail=0` (run as three self-contained chunks: `execute_sql` refused the whole block). Anon-key `GET /rest/v1/promo_codes`: 401, code 42501 (was 206 `*/3`). `service_role` reads 3 of 3 rows (P13). Still open: the signed-in app check and the merge.

**Related.** OI-366 (order-time promo rules, the payment-hardening branch), c9b3e2 (the same class: server-only objects reachable by the client roles through default privileges).

**CLOSED 2026-10-25 (branch `promo-limit-7`, the commit carrying `closes-oi: OI-406`).** The last open condition, the founder's signed-in promo check (OI-348 item B5), passed on 2026-10-25: signed in as a free account on app.icanbefitter.com, a known active code showed its discount and an unknown code showed "Invalid promo code", so `validate-promo`'s service-role read works after migration 163 revoked the client grants. Migration 163 is merged to `main` (PR #163, the `promo_codes_server_only_access` entry of `backups/applied_migrations.json`) with CI green, and the post-apply live verify read `ok=16 fail=0`.

## OI-167 — the debugging skill's bug-class numbers collide 9×, every one is cited by number from elsewhere, and nothing gates them (P3)

- **Status**: CLOSED · 2026-10-25 · diagnose-doc `2026-10-25-bug-class-number-collisions-d5b8e3` · branch `bug-class-uniqueness` · the commit carrying `closes-oi: OI-167`
- **Blocked on**: — (resolved)
- **Verified**: 2026-09-07 — `grep -oE '^### 2\.[0-9]+' .claude/skills/debugging/SKILL.md | grep -oE '[0-9]+$' | sort -n | uniq -d` → **2.36, 2.37, 2.38, 2.39, 2.40, 2.41, 2.53, 2.54, 2.55** (NINE numbers, each naming TWO unrelated classes). True max is **2.63**. The pairs are genuinely distinct content — `2.36` is both *"a DROP + CREATE on a SECURITY DEFINER function RESETS its ACL"* and *"PostgREST builder is a thenable with NO .catch()"*
- **Identified**: 2026-09-07 · found by nearly minting a tenth — this session added a `2.61` that already existed, caught it in review, and renumbered to 2.63. **2.61 is therefore NOT in the duplicate list**; it is only how the mechanism was discovered
- **Symptom**: two unrelated bug classes answer to the same number, so a citation like "debugging skill bug-class 2.38" does not resolve to one entry. A reader following it lands on whichever occurrence they find first, which may be the wrong class entirely.

- **Root cause, worth stating precisely because it will recur**: the numbers are **not monotonic in file order** — 2.61 and 2.62 sit ABOVE 2.53–2.60 in the file. So the natural survey, `grep -nE '^### 2\.[0-9]+' | tail -1`, answers *"the last-positioned entry"* when the question was *"the highest number"*, and returns a number that is already taken. Correct form, now in the section-2 header as a guard:

      grep -oE '^### 2\.[0-9]+' .claude/skills/debugging/SKILL.md | grep -oE '[0-9]+$' | sort -n | tail -1

- **Same class as the OI-number collisions** `scripts/check_oi_numbering_unique.dart` exists to catch (six had shipped by 2026-08-16; `build_oi_index.dart:110-111` records *"OI numbers are minted by eyeballing the board's tail"*). Identical mechanism, identical cause, **no equivalent gate covers `.claude/skills/`**.

- ⚠ **RENUMBERING IS NOT SAFE FOR ANY OF THE NINE.** A first pass at this entry claimed six of them were uncited and "mechanically safe"; a context-blind review disproved it, and the census below is the corrected result. Every one of the nine is cited by number from outside the skill:

      for n in 36 37 38 39 40 41 53 54 55; do echo -n "2.$n -> "; grep -rn "2[.]$n" --include=*.md . | grep -v skills/debugging/SKILL.md | grep -vE 'docs/(audit|reviews|plan-reviews)/' | wc -l; done
      # every one NON-ZERO. Citing docs span docs/diagnoses/, docs/plans/,
      # docs/superpowers/, docs/handbook/, docs/adr/ and memory/.

  Deliberately ONE line with no backslash continuations and `2[.]N` rather than `2\.N`: three
  separate attempts to publish the multi-line form had their escapes eaten in transit, shipping a
  command with a literal newline inside `printf` and no continuations at all. A guard that
  prescribes a broken command is worse than no guard, so the form that survives copying wins over
  the form that reads more nicely.

  ⚠ **The claim is "all nine are non-zero", NOT any particular count** — and the distinction is
  not pedantry, it is the second defect this entry had to fix. The exact totals are UNSTABLE:
  2.53 reads 8, 10 or 5 depending purely on which directories the command excludes, and a bare
  `2.39` also matches version strings and decimals. Worse, the exclusions have to grow as this
  issue accumulates meta-documentation — the review and plan-review files written FOR this entry
  quote the same numbers, so the first published command started counting them within minutes
  (2.36 went 1 → 6). **A count over a corpus that includes the discussion of the count is not a
  measurement.** Non-zero-ness is the property that survives every exclusion choice, so it is the
  only thing asserted here.

- ⚠ **Two ways the first pass got this wrong, both worth keeping**:
  1. Its census filtered to lines also containing `bug.?class|debugging skill`. The real citations mostly do not say that — `docs/diagnoses/2026-06-13-referral-rls-context-d2b9e6.md:80` reads `2.36 (FunctionException not unpacked → masked errors)` and matches no keyword. **A filter narrower than the thing you are counting reports zero and looks like proof.**
  2. It attributed the citations to "CLAUDE.md, ADRs and diagnose-docs". **No CLAUDE.md cites any of these numbers** — `find . -iname CLAUDE.md -exec grep -Hn "2\.3[789]\|2\.40" {} \;` returns nothing. CLAUDE.md rule 9 cites only 2.35 / 2.31, neither of which is duplicated, so that citation is unaffected.

- ⚠ **The prescribed census must EXCLUDE this board.** This entry names the very numbers it counts, so a naive `grep -rn` scores its own text as citations — the self-matching shape `check_no_deferral_euphemism.dart` handles with a visible `deu-quote` marker. The `grep -v` exclusions above are load-bearing, not decoration.

- **Options**:
  1. ~~Renumber the uncited duplicates~~ — **there are none**; every one is cited. Any renumber requires reading all citations first, so this is not the cheap option it appears to be.
  2. Stop numbering new entries and key on the TITLE, the way `GATE_INDEX.md` keys gates on filename with the number as an optional alias — the move CLAUDE.md rule 24 already made, for this exact reason. Existing numbers stay as aliases; the collisions become harmless.
  3. Gate only, renumber nothing — blocks new collisions, leaves the nine ambiguous.

- **Recommendation**: **option 2 plus a gate.** Rule 24's precedent already exists in this repo — *"the filename is the identity; a number is an optional alias"* — and it is why `GATE_INDEX.md` stopped having this problem. Titles are what readers search for, existing numbers keep resolving as aliases, and no archaeology is needed to stop the bleeding.

- **Not urgent**: this misdirects a reader; it breaks no build and no runtime path. Filed at P3 so it is not lost — the guard now in the section-2 header stops a tenth collision, but a comment is an intention, and this repo's own §4.13 point 6 says intentions decay.

**CLOSED 2026-10-25 (branch `bug-class-uniqueness`, landing B of `docs/plans/merge-conflict-treadmill.md`; plan `docs/plans/bug-class-uniqueness.md`, two review rounds).** Option 3 was taken and then completed with the renumber the options list called expensive, because the per-citation reading it needed was done: all citations of the nine ids were read one by one (the two skill files themselves hold 18 citation lines, 10 of which follow a moved class; 8 more lines in 7 other files), the class with more citation lines kept each number (a tie went to the class introduced earlier in git), and the other class of each pair moved to 2.125-2.133 with a `(was 2.N; renumbered 2026-10-25)` marker; 18 citation lines were repointed and the legacy map for older records sits in the `bug-classes.md` header. The gate is `scripts/check_bug_class_numbers_unique.dart` (pure parser `scripts/bug_class_ids_lib.dart`), run by the pre-commit loop and the CI Audit Gates job: it fails on an id used twice in either file, an id in one file and not the other, a major other than 2, a numeric `### 2.N` heading in SKILL.md, a line that looks like a heading (even one indented up to three spaces) but does not parse, an unclosed code fence, an id whose title differs between the files (first 16 letters and digits), a missing file or index section, and a parse that finds nothing; `--next` prints the next free id numerically. On the base files (`b0735bb1`) it reported exactly the nine duplicate ids (18 lines) plus the one title mismatch (2.93), which the same commit aligned. Option 2 (key on the title) was not taken: more than 100 documents cite classes by number. Residual, by design: two PRs that mint the same next id and are both green before either merges turn the `main` push CI red; the session that merged second renumbers (landing D narrows the window).

## OI-395 — beat-my-coach: challenge query filters on capitalised categories, so every challenge comes from the fallback list

- **Status**: CLOSED · 2026-10-25 · superseded by the founder's drop decision (no diagnose-doc: a removal, nothing was fixed) · branch `drop-beat-my-coach` · the commit carrying `closes-oi: OI-395`
- **Blocked on**: — (resolved)
- **Verified**: 2026-10-23 — `supabase/functions/beat-my-coach/index.ts:195` filters `.or("category.eq.Calisthenics,category.eq.Cardio")`; the shipped library's categories are lowercase (`cardio` 12 rows, no `calisthenics` category at all), and the live table was read-only queried lowercase during the B1 review.
- **Identified**: 2026-10-23 · filed via mint_oi.sh from branch `library-batch-b`

**The defect.** The query never matches, so every challenge is drawn from the hardcoded fallback list (`index.ts:244-258`: Push-ups, Squats, Burpees, …). Nothing errors, so nothing reports it.

**Options.** (a) Make the query work (lowercase `cardio`, and decide what stands in for "Calisthenics", e.g. `discipline` once the cloud carries it) — this CHANGES the challenges users get. (b) Delete the dead query and keep the fallback list as the intended content.

**Outcome (2026-10-25).** The founder chose neither (a) nor (b): drop the whole feature. Removed on branch `drop-beat-my-coach` (PR #170; plan `docs/plans/2026-10-25-drop-beat-my-coach.md`, ledger `docs/audit/drop-beat-my-coach.closure.yaml`): the Edge Function source, the never-mounted `ChallengeCard`, `AppConstants.beatMyCoachFunction` and `beatMyCoachIntervalDays`, and the never-unlockable `challengeWon` ("Coach Slayer") badge, with the registry, test and doc entries that named them. The LIVE function (id `5c436e59-eec6-4e5b-99f5-c226dfc47152`, v15) was deleted on 2026-10-25 at 12:00:00Z after an explicit founder go; `list_edge_functions` then listed 44 functions and not this one. Its last live bundle `index.ts` is byte-identical to git `425bc63f` (sha256 `877823cd797ad4f73a16b4874c8e77f8ded8b22adef2d030037d0d9a914d851e`); rollback: `node .claude/deploy_via_api.js --rollback beat-my-coach 425bc63f --yes`. Guard against the feature coming back unnoticed: `test/contracts/beat_my_coach_removed_test.dart`.

**Done when.** Met: the founder picked a third path (drop), and the source, the badge, the registries and the live function are gone.


## OI-414 — validate-promo spends one check unit per gateway retry: at 7 per UTC-hour bucket two 502/504 taps lock a user out of promo checks until the bucket ends

- **Status**: CLOSED · 2026-10-25 · diagnose-doc `a6d2f9` (`docs/diagnoses/2026-10-25-promo-check-gateway-retry-a6d2f9.md`) · branch `oi414-promo-no-gateway-retry` · the commit carrying `closes-oi: OI-414`
- **Blocked on**: — (resolved)
- **Verified**: 2026-10-25 - by reading: `lib/core/services/supabase_service.dart` `callFunction` / `retryColdStart` retry a 502, 503 or 504 after 2 s, 6 s and 12 s (up to 4 invocations per tap; a 500 is not retried), `validate-promo/index.ts:88` spends the unit before the body is read, `paywall_sheet.dart:201-247` is the only caller (one call per APPLY tap), and `supabase/migrations/128_usage_counters.sql:95-100` counts every call that reaches the counter below the limit. NOT observed live: a gateway 502/504 after the handler ran (only the gateway emits those statuses). Seen first by the plan-review seats of `docs/plans/2026-10-25-promo-check-limit-7.md`.
- **Identified**: 2026-10-25 · filed via mint_oi.sh from branch `promo-limit-7`

**The defect.** One APPLY tap can spend up to four check units when the gateway answers 502 or 504 AFTER the handler ran (the unit is already spent), because the shared client wrapper retries those statuses. At the old limit of 20 this was harmless; at 7 per UTC-hour bucket two such taps lock a user out of promo checks until the bucket ends (at most 60 minutes). The order endpoint had the same class and was fixed by answering 500 instead of 502 (hermes H1); `validate-promo` only emits 200, 401, 405 and 500, so the extra statuses can only come from the gateway.

**Impact.** Testing phase: testers only; rare (needs a gateway 502 or 504 on this function). Not fixed in the limit-7 batch, which changes one constant.

**Fix shape.** Either the paywall's promo call opts out of the 502/504 retry (the wrapper has a per-call option for the 500 case; add the symmetric one), or the spend is made idempotent per tap (a client-generated request id the function de-duplicates). Prefer the opt-out: a failed promo check costs the user one more tap, never a unit.

**Done when.** A behavioural test shows a 502 or 504 from `validate-promo` is NOT retried by the promo call (and the 503 boot-failure retry is unchanged), and `supabase/functions/CLAUDE.md` row `promo_validate_rate_limit` names the rule.

**CLOSED 2026-10-25 (branch `oi414-promo-no-gateway-retry`; plan `docs/plans/2026-10-25-oi414-promo-no-gateway-retry.md`, two plan-review rounds and a B-pass; closure ledger `docs/audit/oi414-promo-no-gateway-retry.closure.yaml`).** A new `callFunction` / `retryColdStart` argument `spendsQuotaPerCall` (default false, so every other caller is byte-for-byte unchanged) makes a flagged call throw a gateway 502, 503 or 504 on the FIRST answer instead of sending it again, and logs `edge_function_no_retry_quota_call`. The paywall's promo check and the PRO day-swap call (`consume-day-swap`, the same defect: its own header said "nothing retries") pass it. Nothing was deployed: no Edge Function and no migration changed; it reaches testers with the next `/build-apk`.

- **The OI's wording is corrected, not met literally.** "A failed promo check costs the user one more tap, never a unit" is not something a client can guarantee: a gateway error may arrive before the handler ran or after, and the user cannot tell which. What holds is **at most one unit per tap**. The OI's "(and the 503 boot-failure retry is unchanged)" was NOT kept: a flagged call is not sent again on a 503 either, because the repo has never observed a BOOT_ERROR body (0 of 7,142 `client_errors` rows mention it), so a carve-out would have been an unverified helper that fails silently into "never send again". Cost: a cold-start 503 on APPLY shows "Network error. Try again."; the next tap is free.
- **Which halves of "done when" are behavioural.** The send-again LOOP is behavioural (group `OI-414 spendsQuotaPerCall`, 11 tests, in `test/contracts/edge_function_cold_start_retry_behavioral_test.dart`, including a sweep over every status 100-599). FORWARDING through the real `callFunction` is behavioural over real HTTP (`call_function_spends_quota_per_call_behavioral_test.dart`: one request for a flagged call, a re-send after 2 s for the unflagged control). The two call-site ARGUMENTS (paywall, day swap) are source pins only (`spends_quota_per_call_source_pins_test.dart`; presence, with comments stripped), because a widget-level run needs the paywall provider tree and the day-swap behavioural file's test seam bypasses `_callServer`. Mutation: 21 mutants plus one run apart, all red (diagnose-doc table).
- **Not observed live.** The 30-day `client_errors` read shows no `edge_function_cold_start_retry` event for either function; the defect is latent. A gateway error after the handler ran cannot be forced from a device, so the post-build check (OI-348 row A14) is only that APPLY (valid and invalid code) and one day swap still behave on normal answers.
- **Every other call that reaches `callFunction` was classified** in the closure ledger: 10 `verified_clean` (census reading, self-attested; `create-razorpay-order` is unflagged on purpose), 2 closed here, and 6 entries carried by OI-428 to OI-433 (scan_meal + cart_auditor + food_text_analysis, ai-media-proxy, prediction, delete-account, weekly-report, assess-body-composition). OI-434 is the pre-existing missing `mounted` check the B-pass found at the paywall.

**Done when.** Met as described above; `supabase/functions/CLAUDE.md` row `promo_validate_rate_limit` names the rule.

## OI-404 — Retiring 7 duplicate library rows (ad896b42) lowered the uninjured scorecard: 164 personas, volume 69.6 to 69.2, never re-baselined

- **Status**: CLOSED · 2026-10-26 · diagnose-doc `c1d7a4` (`docs/diagnoses/2026-10-26-library-batch-c1-c1d7a4.md`) · branch `library-batch-c` · the commit carrying `closes-oi: OI-404`
- **Blocked on**: — (resolved)
- **Verified**: 2026-10-24 - regenerated `test/plan_generator/generate_baseline.dart` with the CURRENT engine and only the library file swapped: library at `8ef89153` (the baseline's own commit) reproduces the committed baseline exactly (0 of 606 personas moved); library at `4514cf0c` also 0; library at `ad896b42` moves 165 (164 uninjured; all 165 lower on `volume`, 155 lower on `overall`, none higher). Nothing between those two library commits touches the score.
- **Identified**: 2026-10-24 · filed via mint_oi.sh from branch `library-injury-recheck`

**The defect.** Commit `ad896b42` (2026-10-22, Batch A: "retire 7 duplicate rows into their twins; aliases, seed prune, v12") lowered the scorecard of uninjured personas and nobody re-baselined. The retired rows (kept twin in brackets): E241 [E016 Close Grip Bench Press], E240 [E097 Overhead Tricep Cable Extension], E225 [E107 Hip Abduction Machine], E249 [E176 V-Up], E165 [E216 Standing Quad Stretch], E167 [E219 Cross-body Shoulder Stretch], E168 [E220 Chest Doorway Stretch].

**Measured (the 165 moved personas, committed baseline vs the library at `ad896b42`).** `volume` mean -1.53 (all 165 lower, none higher); `coverage`, `balance` and `realism` unchanged; `overall` mean -0.26 (worst -0.6, e.g. `build_muscle | home_dumbbells | 3d | beginner | p6`; the moved personas are phases p1, p2 and p6). The aggregate `volume` read 69.6 in the committed baseline and 69.2 fresh.

**Why it was invisible.** `scorecard_gate_test.dart` only enforces no-regression ceilings against the baseline's AGGREGATE (`overall >= baseline - 0.05`, total fallback picks `<=`), and a fall of 0.0 to 0.1 in the aggregate sits under that tolerance. The d30de7 injury re-check refreshed `baseline_scorecard.json` and `baseline_plans.md` (its own effect is 12 injured personas), which also absorbed this older drift. Without this entry the decline would be unrecorded.

**Done when.** (1) Say which of the seven retired rows the generator was picking for the moved personas (re-run the 165 with the pre-retirement library and diff the day lists). (2) Decide, with the founder, whether the volume loss is intended (a twin that fills the same slot with fewer sets or a different `rep_range`) or a defect (restore a twin's `default_sets`/`rep_range`, or carry the retired row's role in the kept twin). (3) If it is a defect, fix it with a test that fails on the library at `ad896b42` and passes after; if it is intended, record that here and in the baseline's header so the next refresh is not a surprise. Batch C's extra core rows may remove it anyway; re-measure after Batch C either way.

**CLOSED 2026-10-26 (branch `library-batch-c`, Batch C1; plan `docs/plans/2026-10-25-library-batch-c-new-rows.md`, diagnose-doc `c1d7a4` (`docs/diagnoses/2026-10-26-library-batch-c1-c1d7a4.md`)).** Re-measured after Batch C1, as this entry asked. The scorecard was regenerated on the 914-row library (`dart run test/plan_generator/generate_baseline.dart`), which is also the recorded re-baseline the title said never happened. Aggregate `volume` is 70.4, against 69.1 in the baseline this entry was filed against and 69.6 in the original (`8ef89153`) baseline. Of the 176 personas whose `volume` differs between the original and the baseline this entry was filed against, 90 are now higher than the original and 86 lower (mean +0.42); over all 606 personas 298 are higher and 230 lower (mean +0.80). This closes the entry on the AGGREGATE re-measure its own last sentence allowed, not on its Done-when steps (1) to (3), which are superseded rather than answered: no founder decision on "intended or defect" was taken, and none is needed for the defect as filed (the retirement lowered the aggregate and nobody re-baselined; both are now repaired). What the aggregate hides is recorded here so nobody reads this as "no persona is worse off": 86 of the 176 moved personas are still below the original baseline on `volume` (mean -2.72 over those 86, worst -12.0; 74 of the 86 are uninjured; by phase 36 are p6, 31 are p1 and 19 are p2), against 90 that are higher. Those 86 cannot be attributed to the seven retired rows any more, because the pool the seven rows competed in changed under them (629 rows joined it), and `volume` has no per-persona gate (the gate is on the aggregate), so a per-persona volume floor would be a new scorer feature, in the family of OI-435. The same re-baseline recorded a different finding that is NOT closed here: `progression` fell 100.0 to 62.9 because the proxy sums `default_sets` and is binary (OI-435); `coverage` +0.2, `balance` 0.0 and `realism` +5.8 moved with it.

## OI-408 — Bodyweight beginner with shoulder + lower_back injuries has 2-exercise upper days (Plank, Dead Bug) after the thin-day top-up

- **Status**: CLOSED · 2026-10-26 · diagnose-doc `c1d7a4` (`docs/diagnoses/2026-10-26-library-batch-c1-c1d7a4.md`) · branch `library-batch-c` · the commit carrying `closes-oi: OI-408`
- **Blocked on**: — (resolved)
- **Verified**: 2026-10-24 - the OI-401 top-up's FINAL code on the real library (`injury_floor_sweep_test.dart`, 7,200 runs, flag OFF; the sweep gates it: `kPairsThinBaseline` 2, `kPairs46ThinBaseline` 6, every thin key must be `shoulder+lower_back|shoulder+lower_back`): after the top-up the only thin days left are 8 scan days = 4 runs with one short day each (5-day build_muscle, and 6-day lose_fat, strength and general_fitness; shoulder + lower_back, bodyweight, beginner), each holding `Plank, Dead Bug`. Under the generator's own bodyweight capability set the library holds about 22 Beginner rows free of shoulder and lower_back tags (a reviewer's count by first movement pattern: 7 knee_dominant, 5 hip_isolation, 2 core, 5 elbow_flexion, 2 elbow_extension, 1 shoulder_isolation; 16 under the narrower `{none, bodyweight}` set), including 5 biceps and 2 triceps rows (the row counts are the plan review's, not re-run on the final code).
- **Identified**: 2026-10-24 · filed via mint_oi.sh from branch `thin-day-topup`

**The defect.** After the OI-401 top-up (`ExerciseSelector.topUpDays`), a bodyweight beginner with shoulder + lower_back injuries on a 5- or 6-day upper-body day still ends with two exercises, Plank and Dead Bug. The library is not empty for that user; the stages never reach its arm rows.

**Three ways to change it, none decided.** (1) Pass the untrimmed split's anchors to the selector (needs a `plan_generator.dart` change, rule 14, the founder's OK). (2) Add a last stage "any safe move" (an upper-body day would then hold leg work). (3) Batch C rows for the day's own muscles.

**Done when.** The founder picks one, it is built with a regression test, and `kPairsThinBaseline` and `kPairs46ThinBaseline` in `test/plan_generator/injury_floor_sweep_test.dart` go to 0.

**CLOSED 2026-10-26 (branch `library-batch-c`, Batch C1; diagnose-doc `c1d7a4` (`docs/diagnoses/2026-10-26-library-batch-c1-c1d7a4.md`)).** This entry's option (3), "Batch C rows for the day's own muscles", is what happened: on the 914-row library the five-block injury sweep (7,200 runs, flag OFF, `test/plan_generator/injury_sweep_{a..e}_*_test.dart`, named `injury_floor_sweep_*` until the B-pass renamed them for CI balance) has 0 thin days in every block and every equipment tier, including the shoulder + lower_back bodyweight beginner 5- and 6-day plans that were 2 and 6 scan days. `kPairsThinBaseline` and `kPairs46ThinBaseline` are deleted and both pairs blocks gate "no day under 3 exercises" like singles and repeat. Mutation: removing the 629 new rows from `assets/data/exercise_library.json` (working tree, restored from a saved copy) reddens the bodyweight test of each pairs block with exactly the old numbers, 2 and 6 thin scan days, all `shoulder+lower_back`. What did NOT change: `VolumeFilter.targetCount` still trims a beginner 5- or 6-day day to 4 slots before the selector runs (`volume_filter.dart:19-24`), so the structural cause stays; the hard zero is what catches a library change that brings it back, and a new OI is the place to file it if it does. SCOPE of "0 thin days": it holds for the sweep's own sample, the same one that defined OI-408: the pairs blocks run phase 1 only, the 4/6-day singles block phase 1 only, the repeat block phase 2 only with pins, the scan reads weeks 1 and 2, and a plan week with a missing day is now counted too (`wrongDayCount`, added by the B-pass; before it a day that never appeared was neither empty nor thin). The shoulder + lower_back bodyweight beginner persona is not swept at phase 2 with pairs.

## OI-413 — check_code_review_pass_exists.dart has no MERGE_HEAD stand-down: a conflicted merge of main into a branch stages main's already-merged catastrophic files and demands a review of them

- **Status**: CLOSED · 2026-10-25 · diagnose-doc `2026-10-25-branch-sync-review-gate-d1264d` · branch `sync-merge-scope` · the commit carrying `closes-oi: OI-413`
- **Blocked on**: — (resolved)
- **Verified**: 2026-10-25, live: merging `origin/main` (payment-hardening #165) into the B2 branch conflicted in four shared files; the manual merge commit ran pre-commit and `dart run scripts/check_code_review_pass_exists.dart` failed with `blast-radius=catastrophic requires a STAGED review file at docs/reviews/b128411a05da-review.md`. `git diff --cached --name-only` held 53 paths, all of them main's. `grep -n "MERGE_HEAD" scripts/check_code_review_pass_exists.dart` finds nothing.
- **Identified**: 2026-10-25 · filed via mint_oi.sh from branch `session-set-budget`

**The defect.** At a merge commit the staged diff is the OTHER side's whole content, so the gate asks for a review of code that was already reviewed and merged, and no content can satisfy it (class 6 of `feedback_gates_unsatisfiable_at_merge`). The PR flow cannot use the old workaround (resolve at the merge to main in the primary): GitHub merges server-side and cannot merge a PR with conflicts. Workaround used for B2, no hook bypassed: save the hand-resolved tree, `git merge --abort`, `git merge -X theirs origin/main` (completes without pre-commit), restore the tree with `git restore --source=<tree> --staged --worktree -- .` and commit normally.

**Fix.** Stand down while `MERGE_HEAD` exists (`git rev-parse -q --verify MERGE_HEAD` through `git rev-parse --git-path`, so it works in a linked worktree), print a SKIP line naming why, and add a negative-control test that the gate still enforces for the same staged paths without a merge in progress. CI's keystone gate derives its inputs from the pushed range, so enforcement stays. A `fix(gates)` commit needs its diagnose-doc.

**Done when.** A conflicted merge of a branch with a main that carries catastrophic paths commits through pre-commit without a review file, and the negative control reddens when the stand-down is made unconditional.

**CLOSED 2026-10-25 (branch `sync-merge-scope`, landing C1 of `docs/plans/merge-conflict-treadmill.md`; plan `docs/plans/sync-merge-scope.md`, three review rounds; diagnose `d1264d`).** The fix is NOT the unconditional stand-down this entry proposed. A stand-down while `MERGE_HEAD` exists also waves through whatever the human changed in the same commit (the negative control asked for above is `test/contracts/merge_scope_gate_e2e_test.dart` G15: the same staged paths with no merge pending are refused; the stronger one is G3, the same merge with a hand edit to a catastrophic file), and `docs/plan-reviews/review-gate-tier-gap.md` had rejected a broader stand-down (`MERGE_HEAD`, `CHERRY_PICK_HEAD`, `REVERT_HEAD`) earlier because single-parent commits skip the CI keystone. Instead, while a merge of an ancestor of `refs/remotes/origin/main` is pending, the gate (`scripts/check_code_review_pass_exists.dart`, over the pure `scripts/merge_scope_lib.dart`) grades a staged path only if its index entry (mode + object id, or absent) differs from BOTH HEAD's and origin/main's: what the branch already holds, or main already holds, is not reviewed again. Every failed precondition (no `refs/remotes/origin/main`, `MERGE_HEAD` not an ancestor of it, an octopus or unreadable `MERGE_HEAD`, disagreeing reads, any git failure) grades the full staged list as before and says why in a NOTE; the hash and the review file name still come from the FULL staged diff. Measured on this repository's history: of 46 `Merge branch 'main'` syncs the full diff reached `catastrophic` in 8 and `platform` in 24, while the rule reaches `platform` in 12 and `catastrophic` in none; over 124 syncs, 23 reach `catastrophic` by the full diff and none by the rule. Done-when check: a conflicted sync whose main carries catastrophic paths commits without a review file (`test/contracts/merge_scope_gate_e2e_test.dart` G1, G1b), the controls redden (G15: the same staged paths with no merge pending; G2: an old MERGE_HEAD whose file main has since changed; G3 / G4 / G14: a hand edit, a SECURITY DEFINER edit, an unresolved conflict; G11-G13: the fail-closed paths), and the positive cases hold (G3b: a review named for the FULL diff is accepted; G16: every graded path is listed on a FAIL). 79 mutants of the lib and the gate were run on the final tree, one per row of the plan's table (row 6a has no code to mutate) plus the B-pass additions, among them two stand-down shapes that redden 13 and 10 tests: 79 of 79 red (an earlier run had one survivor, a hex check accepting a leading dash, closed by a test). Residuals, stated: the NOTE is on stdout and the pre-commit loop discards a gate's output, so it is read by re-running the gate while the merge is pending; only `refs/remotes/origin/main` is the reference (a sync from another remote or branch is graded in full); CI's keystone gate is unchanged. The same commit made this gate read its staged paths with `-z`, `--no-renames` and `--ignore-submodules=none` and gave its glob engine `dotAll: true`, which is the gate half of OI-337 (that issue stays OPEN for `scripts/blast_radius_from_diff.dart`). OI-309 stays OPEN for C2 and D.

## OI-410 — verify-payment answers verified:true for a non-active subscription row of the caller's own payment (its second pre-select has no status filter)

- **Status**: CLOSED · 2026-10-27 · diagnose-doc `060837` (`docs/diagnoses/2026-10-26-verify-payment-non-active-row-060837.md`) · branches `oi410-verify-nonactive-row-v2` (the code: PR #179, merge `87aa7fdc`) and `oi410-post-deploy-docs` (this close) · the commit carrying `closes-oi: OI-410`
- **Blocked on**: — (resolved)
- **Verified**: 2026-10-27 - LIVE, read back after the deploy: `verify-payment` v32 deployed 2026-10-27T14:57:54Z from a full clone at main `43bd8797` (forward payload sha256 `92b50aab223e415c5a36467813a1f979d5a39a37331716989869040fc3d98e2d`, 4 files, each equal to git). Before: fresh GET v31, `verify_jwt` true, and the decoded live bundle equalled pre-merge `5794439a` on all 4 files, so the diff to main was exactly this fix (only `index.ts`; the three `_shared` imports unchanged); a 24 h baseline showed 0 `verify-payment` requests. After: GET v32, `verify_jwt` true, ACTIVE, decoded bundle equals main on all 4 files; the tool's own smoke 401; anon-key boot probe HTTP 401 `{"error":"Invalid or expired token"}` (the module's own answer, not a 503); T+0 reads: 2 requests (both 401, v32), 0 5xx, 0 boot errors, 0 `replay` lines, 0 `alerts` rows since the deploy. NOT observed live: the refusal itself (a captured payment whose row was cancelled, then replayed): waived by the founder 2026-10-26 (Q2); the signed-in smoke was replaced, in the founder's words of 2026-10-27, by "accept boot probe alone". Code-side proof: `verify-payment/index_test.ts` T0-T4 (105 Deno tests in the directory) plus the writer-to-reader test; the pre-fix handler turns 36 Deno tests red (M0); 31 mutants killed.
- **Identified**: 2026-10-24 · filed via mint_oi.sh from branch `payment-hardening`

**What.** The owner of a payment whose row was cancelled or expired (an operator cancel, a refund) gets `verified: true` and optimistic local PRO until the next server refresh. Pre-existing (outside the payment-hardening diff); found by its hermes pass (seat A, L21 F1, P3). The caller must own the payment and Razorpay must still say `captured`, so no stranger gains anything.

**Done when.** The pre-select (or the else arm) answers a non-active row as not verified, with the same shape the client already treats as a soft failure; a test for a cancelled own row (no `verified: true`, no insert) with a frozen-origin positive control. Blast radius: `catastrophic` (payment function).

**Closed by.** PR #179 (4 commits, B-pass `docs/reviews/3b55547d33d9-review.md`, hermes `docs/audit/2026-10-26-hermes-oi410.md`, ledger `docs/audit/oi410-verify-nonactive-row.closure.yaml`): one pure decision `replayVerdict` (ok only for a row read as exactly `active`) gates the three replay doors; a non-active row answers HTTP 200 `verified:false`, an absent or unreadable row answers the same status with "Could not confirm this payment yet; please retry" (founder-accepted design B2); no runtime switch (rollback = forward-deploy of the previous bundle, Q1). Then the founder's per-action go of 2026-10-27 covered the live actions and the deploy above. The 24 h watch window (to about 2026-10-28 20:30 IST) is monitoring, not a closing condition (Q2); a rollback trigger (a 503/boot failure, a 5xx-rate change, a `replay unconfirmed` for a payment whose row is active and readable, or an honest paid user shown "not activated") would open a NEW OI. Rollback payload: rebuilt from git `5794439a` with `node .claude/deploy_via_api.js --rollback verify-payment 5794439a --dry-run` from a full clone (it matches the pre-deploy live bundle on all 4 files; sha256 of the copy kept at deploy time `877c5a95a8ac4484a577dc29715dd73ac44ecc1045cd4d68bd3da33bbb729ae3`). OI-348 row C10 is the founder's optional log check ("if seen, else N/A").

## OI-309 — Merge-conflict treadmill: every >=account PR conflicts with main again and again (shared append-only + generated docs, max+1 numbering) while the 25-minute pre-push full suite re-runs on each docs-only merge; PR #73 needed 4 merge rounds in ~1 day, and its merge then turned main red on a stale plan-review tier

- **Status**: CLOSED · 2026-11-02 · plan `docs/plans/merge-conflict-treadmill.md` (landings A0 #159, A1 #160, A2 #167, B #171, C1 #176, C2 #190) and `docs/plans/merge-train.md` (landing D, branch `merge-train`, three plan-review rounds) · the commit carrying `closes-oi: OI-309`
- **Blocked on**: — (resolved)
- **Verified**: 2026-10-05 - measured on PR #73 (OI-284): 4 merge-of-main rounds in about a day (plus a red main: the plan-review record's tier was measured before main's PR #70 promoted two files it touches to platform, so the merge-to-main gate wanted `bpass: accepted`; fixed by the record-correction PR); each round = hand-resolve + gate loop + a ~25-minute pre-push full suite, during which main moved again. Commits touching each file on `origin/main` in 3 days: `OPEN_INDEX.md` 8, `bug-classes.md` 8, `open_issues.md` 8, `sot_registry.yaml` 9, `diagnoses/INDEX.md` 6, `debugging/SKILL.md` 4, `naming_conventions.md` 3. Conflicts seen: bug-class number taken twice by max+1 (2.85 then 2.87), glossary rows appended at the same spot, two generated indexes, the OI board tail, plus one non-textual interaction (PR #70's new engine-completeness test flagged the new file).
- **Root causes**: (1) every batch is REQUIRED to edit the same shared files, mostly by appending at one spot (bug classes, naming glossary, OI board, SoT registry, diagnose docs); (2) generated files (`OPEN_INDEX.md`, `diagnoses/INDEX.md`, `GATE_INDEX.md`) are committed and regenerated per commit, so they conflict on any overlap although they rebuild in seconds; (3) bug-class numbers are claimed by "max + 1" (OI numbers are not: `mint_oi.sh` reserves atomically; OI-167 already recommends keying classes on the title); (4) the pre-push full suite takes ~25 minutes and re-runs on a docs-only merge, a window in which another PR merges.
- **Options to plan** (each independent): (a) stop tracking generated indexes (build in CI / on demand) or give them a regenerate merge driver installed by `setup-hooks.sh`; (b) one file per entry for bug classes, glossary terms and diagnose entries with a generated index, so two branches never edit the same lines; (c) an allocator or title-keyed ids for bug classes; (d) pre-push policy: when the new commits are a pure merge of `origin/main` (CI-green) the delta since the last green push is docs-only, verify the delta (gates + analyze) instead of the whole suite, CI stays the full-suite source of truth; (e) a GitHub merge queue (or auto-merge) so each PR is tested on top of current main serially; (f) `git rerere` and `merge=union` for pure-append files.
- **Industry norm** (to cite in the plan): merge queues that test the merge RESULT (GitHub merge queue, Mergify, Graphite, bors in Rust, Kubernetes Tide, Zuul speculative merging, Chromium CQ); per-change fragment files with the aggregate generated at release (Changesets, Towncrier); generated artifacts not committed or rebuilt in CI; trunk-based, short-lived branches.
- **Identified**: 2026-10-05 · filed via mint_oi.sh from branch `swap-title-and-launch-refresh`

**CLOSED 2026-11-02 (landing D, branch `merge-train`).** Each option of this entry and the landing that answered it: (a) stop tracking generated indexes: A2 (#167); (b) one file per entry: not built as proposed, B (#171, the bug-class uniqueness gate) removed the max+1 collision and C2 (#190, `scripts/sync_with_main.sh`) merges the shared files by record; (c) title-keyed or allocated class ids: B; (d) pre-push policy for a pure sync: OI-275 (a BRANCH push no longer runs the local full suite) and C1 (#176, the review gate grades a branch sync by what the merge adds); (e) a merge queue or auto-merge: compared in `docs/plans/merge-train.md` section 1 and not available (GitHub's merge queue is for organization-owned repositories, this one belongs to a personal account; auto-merge would merge before CI because `main` has no required checks), replaced by `sh scripts/land_pr.sh <pr>` (sync, push, CI wait, plan-review-record replay, then `safe_pr_merge.sh`); (f) `git rerere` and `merge=union`: not built, `union` cannot refuse a number collision and `rerere` only replays a human's earlier resolution, C2's resolver covers the append-only files with a collision check. The open question on `FOUNDER_APPROVED_NO_VERIFY` for a sync push is moot: a branch push runs no local suite and a sync through the tool needs no bypass. Measured effect (parent plan section 8): of the 166 conflicted syncs among the last 600 merges, A1 + A2 clear 73 and C2 resolves 53 more completely; 40 still need a human (11 live number collisions). Residuals are stated in both plans (no mutual exclusion between two landings, the final main-moved window, Windows untested).

## OI-449 — land_pr.sh has no mutual exclusion: two runs for one PR, or two in one worktree, can interleave (wasted push and CI wait; the merge stays safe)

- **Status**: CLOSED · 2026-11-03 · decision (b) by the founder: accept the residual and document it · the commit carrying `closes-oi: OI-449`
- **Blocked on**: — (resolved)
- **Verified**: never
- **Identified**: 2026-11-03 · filed via mint_oi.sh from branch `oi-land-pr-followups`

**What happens.** `sh scripts/land_pr.sh <pr>` takes no lock (landing D, PR #193, plan `docs/plans/merge-train.md` section 3 and residual R1). Two runs for the same PR, or two runs in one worktree, can interleave: both push and both wait for CI. The merge itself stays safe, because `scripts/safe_pr_merge.sh` refuses a stale head and a PR that is not green; the cost is a wasted push and CI wait, and in the same-worktree case two sync steps racing on one index.

**Why it was not built in D.** `scripts/_git_lock.sh` (OI-92, closed 2026-08-05) deliberately has NO automatic reclaim: a dead holder's lock is refused and the person must `rm -rf` it by hand, because every automatic-reclaim design of that shape was broken in review. A lock in `land_pr.sh` built on it would leave a stuck lock after a crash or kill, which is a worse failure for a one-command landing tool than the interleaving it prevents.

**Decision needed.** (a) Reuse `_git_lock.sh` as is and accept the manual `rm -rf` after a crash (the wrapper prints the command), or (b) accept the residual and document it (today). Not a new reclaim design.

**Done when.** The decision is recorded; if (a), the lock is taken after the argument checks and released on every exit path including TERM/INT/HUP, with an e2e test for two concurrent runs (second refused) and one for a killed run (lock left, message names the path), each guard mutated. Blast radius: `platform` (`scripts/land_pr.*`).

**Closed by.** Founder decision 2026-11-03: option (b). `land_pr.sh` stays lock-free. A stuck lock after a crash is a worse failure for a one-command landing tool than an occasional wasted push and CI wait, the merge stays safe (`safe_pr_merge.sh` refuses a stale head or a non-green PR), and one person lands PRs here. The residual is stated in `docs/plans/merge-train.md` section 7 R1 (now citing this decision) and in the landing D residuals of `docs/architecture/hooks.md`. Reopen only if concurrent landings start costing real CI time; the design then is (a), reuse `_git_lock.sh` as is, with the manual `rm -rf` after a crash.

## OI-451 — land_pr.dart _out try/catch is unreachable by any test (mutant N09 survivor)

- **Status**: CLOSED · 2026-11-03 · option (a) · the commit carrying `closes-oi: OI-451`
- **Blocked on**: — (resolved)
- **Verified**: never
- **Identified**: 2026-11-03 · filed via mint_oi.sh from branch `oi-n09-dead-catch`

**What happens.** In `scripts/land_pr.dart` the `try/catch` inside `_out` (line 78) is defence for a stdout that throws synchronously. A closed stdout reports its error through `stdout.done`, not as a synchronous throw, so no test reaches the catch. In landing D's mutation run (87 mutants, B-pass `docs/reviews/b073e94ab265-review.md` Finding 4) the mutant that turns the catch into `rethrow` (N09) was the one survivor. It was kept as defence for a detached stdout and stated as not behaviourally proven. `_err` (line 70) has the same shape.

**Decision needed.** (a) Delete the catch in `_out`/`_err` and rely on the `stdout.done` / `stderr.done` handlers, or (b) add a test seam that makes the write throw, plus a test, so the catch is proven. Prefer (a) unless a synchronous throw can be provoked on a real detached stdout; check that first.

**Done when.** The decision is recorded; the chosen change ships with a mutant run on `_out` and `_err` (no survivor left unnamed). Blast radius: `platform` (`scripts/land_pr.dart`).

**Closed by.** Option (a). Probe (closed stdout `>&-`, broken pipe, `/dev/full`): `stdout.writeln` never throws synchronously; the failure is an async unhandled `FileSystemException`, so the catch was unreachable. `_out` and `_err` in `scripts/land_pr.dart` are now bare writes; the protection is `stdout.done`/`stderr.done` `.catchError` and the `runZonedGuarded` handler in `main`. Pin: `test/scripts/land_pr_source_pins_test.dart` (OI-451); mutant that restores the catch in `_out` reddens it (1 failure). Residual, not fixed: the zone handler calls `_out`, and on any early-exit path before the `done` handlers are installed (`_parse` refusals, construction errors, `scripts/land_pr.dart` main), a broken stdout could re-enter it; the run still ends because `_finish` keeps its own try/catch (it also guards `flush()`, which can throw). One more narrow window: while `_finish` runs `stdout.flush()` the sink is bound (SDK `io_sink.dart` `_isBound`), so a write then throws StateError; only a late uncaught async error reaching the zone handler could write there, and the old catch would have absorbed it.

## OI-450 — workout_log_confirm_card_saved_signal_test 'a timed set with a bad duration saves, the day mark fails' failed once in a loaded full-suite run and passes alone (52/52)

- **Status**: CLOSED · 2026-11-03 · the commit carrying `closes-oi: OI-450`
- **Blocked on**: — (resolved)
- **Verified**: never
- **Identified**: 2026-11-03 · filed via mint_oi.sh from branch `oi-land-pr-followups`

**What happens.** In the full-suite run of landing D (branch `merge-train`, `TZ=Asia/Kolkata flutter test --exclude-tags golden`, 2026-11-02, machine under load) `test/ai_coach/workout_log_confirm_card_saved_signal_test.dart` failed in "a timed set with a bad duration saves, the day mark fails ...". The same file passed 52/52 alone, no `lib/` file had changed, and the final full run on the same tree did not show it. Cause NOT established at filing; see Closed by.

**Not yet known.** Whether it is a timing assumption (a fixed delay or `pump` count), shared state with another file in the same isolate, or a real race in the confirm-card save path. Reproduce first (loop the file under CPU load, then the full suite order), then name writer and reader by file:line before any fix (CLAUDE.md 4.1).

**Done when.** Cause established by a measured experiment; fixed with a test that fails without the fix; the test passes 20 loaded runs in a row. Blast radius: `feature` (`test/ai_coach/**`; `lib/` only if the cause is a real race).

**Closed by.** Cause established by looping the whole file under CPU load (it must be the whole file: `--plain-name` skips the fonts-first test and always fails). Not a race in the save path: the file's assertions raced real clocks (the saved-card hold `Timer`, the 500 ms CONFIRM tap guard, and a fixed 20 ms wait after an auth flip), six distinct sites in all, and the OI's own test failed at its long-hold midpoint check. Fix is test-only (`test/ai_coach/workout_log_confirm_card_saved_signal_test.dart`): the hold never fires unless a test opts in, midpoint timing checks became a recorded-argument assertion, test (f) asserts only while its own stopwatch proves the guard window is open. 54/54 unloaded; 20 consecutive runs under 4 CPU burners on 4 cores green; two lib mutants reddened exactly the intended tests. Diagnose doc `docs/diagnoses/2026-11-03-confirm-card-test-real-clock-races-c4a5f0.md`. Residual (documented there): a run that stalls past 480 ms skips test (f)'s one guard assertion; `openGate`'s 400 ms settle is still a wall-clock wait.

## OI-354 — Active Workout hero tile + full-screen viewer (animated WEBP) blocked on asset pipeline and delivery architecture

- **Status**: CLOSED · 2026-11-03 · plan `docs/plans/2026-11-03-library-batch-m2b-viewer.md` (Part A: `docs/plans/2026-11-02-library-batch-m2b-tile-and-rows.md`, PR #199) · branch `library-batch-m2b-viewer` · the commit carrying `closes-oi: OI-354`
- **Blocked on**: — (resolved)
- **Verified**: 2026-10-18 - design locked in `docs/mockups/2026-10-18-active-workout-hero-tile-v5.html` and `...-tile-states-v6.html`; repo holds no GIF/WEBP today (292 static SVG plates in `assets/exercise_plates/`, `exercise_plate_thumb.dart`, `exercise_plate_sheet.dart`).
- **Identified**: 2026-10-18 · filed via mint_oi.sh from branch `active-workout-log-exercise`

Source: founder, 2026-10-18. Unit U3 of `docs/plans/active-workout-log-exercise.md`: square hero tile (about half the card width) playing the exercise animation, centred "ENLARGE" overlay, full-screen viewer (animation edge to edge, form & cues below, sticky BACK TO WORKOUT, no bottom sheet), typing-mode fold to the 44 px thumb, reduce-motion first-frame + play button. Exercises without a WEBP keep the compact header + thumb (permanent fallback during rollout).

Impact: the tile and viewer cannot ship without the assets and a delivery path; until then every exercise keeps today's 44 px thumb.

**CLOSED 2026-11-03 (Part B, branch `library-batch-m2b-viewer`).** The header tile, ENLARGE and the 44 px still of ANY card open the logging viewer: the animation, the set rows, the steppers and LOG pinned at the bottom, FORM / COMMON MISTAKES / BREATHING / WARM-UP below (founder D4, D6, D9). LOG logs the exercise and returns to the workout; the back arrow returns to the same exercise without logging. It is a non-opaque pageless route on the BRANCH navigator and a second host of the card's own controllers (`ExerciseEntryHandle`), so one LOG path serves both. Part A (PR #199) shipped the tile-led header and the rows to the card edge; the keyboard fold was dropped (D8). Closure ledger `docs/audit/library-batch-m2b-viewer.closure.yaml`. Owed on the founder's phone: the viewer on a real phone with the shell bar showing (ledger row `M2B-B-PHONE-CHECK`, `blocked_on_user`) together with OI-440's loop check.

## OI-461 — CI unit-test shards run 8 to 19 minutes against a 20-minute job limit, so a slow runner cancels a shard on a docs-only PR

- **Status**: CLOSED · 2026-11-04 · branch `ci-shard-time-fix` · the commit carrying `closes-oi: OI-461`
- **Blocked on**: — (resolved)
- **Verified**: 2026-11-04 - read `.github/workflows/test.yml` (4 whole-file shards, `timeout-minutes: 20` per shard at line 121) and the durations of the last 6 `Test & Analyze` runs on `main` (24 shard jobs, all green): 8 to 19 minutes, median about 13. The slowest was shard 1 at 19 minutes on `main`.
- **Identified**: 2026-11-04 · filed via mint_oi.sh from branch `ci-shard-time-oi`

**What.** The unit suite is split into 4 shards that run in parallel, and each shard job is cancelled at 20 minutes. The same shard varies a lot between runs (shard 1: 12, 12, 13, 13, 16 and 19 minutes on `main`), so a slow runner can push a shard over the limit with no test failing. It happened on PR #207 (a one-file docs change): `Unit Tests shard 1/4` was cancelled at 20m15s, the `Unit Tests` gate went red, and `land_pr.sh` refused with `ci-failed`. Rerunning only that job passed. Each such cancel costs a rerun of up to 20 minutes plus a second CI wait.

**Done when.** One of: shard cost rebalanced so the slowest shard has clear headroom (the workflow comment at `test.yml` lines 80 to 113 holds the history and the pre-committed abort conditions, read them first), or the limit raised with a recorded reason, or a documented rule that a time-limit cancel is rerun once. Not a test fix: no test is red in this case. (Line numbers above are as of filing; the shard limit is now at `test.yml` line 128.)

**CLOSED 2026-11-04.** Measured the last 13 `main` runs (52 shard jobs, exact seconds from the job start and end times): the four shards have medians of 13.4 to 14.1 minutes (13.8 overall; slowest completed shard 19.3), so the partition is balanced and the 8 to 19 minute spread is runner speed, not skew. A rebalance would not have helped. Raised `timeout-minutes` of the unit-test shards from 20 to 30 in `.github/workflows/test.yml` (reason recorded in the comment above the key). Second observed cancel found while measuring: `main` run 41601261744, shard 4/4 at 20 minutes. Pin: `test/contracts/ci_unit_test_matrix_shape_test.dart` now requires 30; mutated back to 20, it reddened 1 test (the mutation applied: the `grep -c` of the old value matched).

## OI-459 — safe_commit.sh and land_pr.sh do not pin TZ=Asia/Kolkata, so a merge commit on the UTC VPS fails the pre-commit regression catalog

- **Status**: CLOSED · 2026-11-04 · branch `tz-pin-catalog` · diagnose `c44dfc` · the commit carrying `closes-oi: OI-459`
- **Blocked on**: — (resolved)
- **Verified**: 2026-11-03 - observed while landing PR #204 (OI-450): `land_pr.sh` stopped at the pre-commit regression catalog on a merge commit (6 tests); the same files passed with `TZ=Asia/Kolkata` and failed without it. `grep -n 'TZ\|Kolkata' scripts/safe_commit.sh scripts/land_pr.sh` finds nothing on 2026-11-04.
- **Identified**: 2026-11-04 · filed via mint_oi.sh from branch `tz-pin-safe-commit-oi`

**What.** The VPS runs UTC and CI pins IST (CLAUDE.md section 0). The pre-commit regression catalog runs date-sensitive tests on a merge commit, so `sh scripts/safe_commit.sh ...` or `sh scripts/land_pr.sh <pr>` run without `TZ=Asia/Kolkata` fails there, and the failure looks like a flaky test. During OI-450 it cost one failed landing and a wrong "load flake" guess; the workaround was `TZ=Asia/Kolkata sh scripts/safe_commit.sh ...`, with the hook left on. A rerun of `land_pr.sh` while MERGE_HEAD existed was also refused, so the staged merge had to be concluded through `safe_commit.sh` first.

**Done when.** The scripts that run the catalog (`scripts/safe_commit.sh`, `scripts/land_pr.sh`, or the shared pre-commit entry they call) export `TZ=Asia/Kolkata` for the catalog run, with a test that fails without it (mutate and run it), and a merge commit on the UTC VPS passes the catalog with no manual `TZ`.

**Residual moved.** The test (f) tap-guard residual that was recorded here is now OI-463 (OPEN, parked until a `lib/` seam for the card is wanted).

**CLOSED 2026-11-04.** Fixed at the spawn site, not in the two wrappers: `catalogChildEnvironment` in `scripts/regression_catalog_lib.dart` applies the canonical scrub and pins `TZ=Asia/Kolkata`, and `scripts/check_regression_catalog.dart` passes it to `flutter test`. The pre-commit hook runs the walk for every way of making a merge commit (`safe_commit.sh`, `land_pr.sh`, `safe_merge.sh`, a plain `git merge`), so a wrapper-level export would have covered only two of them. The failure is time-of-day dependent: UTC and IST name different dates from 18:30 to 24:00 UTC, so the walk passes in the VPS morning (reproduced green at 06:35 UTC with `TZ` unset) and fails in the evening. Reproduced deterministically with `TZ=Etc/GMT+12` (exit 1 before the fix, exit 0 after, 59 tests green). Four mutants all reddened the new tests (3, 1, 1, 3 red). Regression tests: `test/scripts/regression_catalog_lib_test.dart`. Diagnose `docs/diagnoses/2026-11-04-catalog-child-tz-unpinned-c44dfc.md`.


## OI-456 — Exercise count per day is skewed (4 / 6 / 4 / 9) because rest time follows the day's intensity: set a 5-8 exercise band by level and rest by exercise type

- **Status**: CLOSED · 2026-11-04 · branch `oi456-b-count-band` · diagnose `e5c2a9` (piece B) and `d3b7f1` (piece A) · the commit carrying `closes-oi: OI-456`
- **Blocked on**: — (resolved)
- **Verified**: never
- **Identified**: 2026-11-03 · filed via mint_oi.sh from branch `exercise-count-band-oi`

**What happens.** A tester (build_muscle, basic_gym, 4 days, intermediate, no minutes, so the 60-minute default) got Push 4, Pull 6, Legs 4, Upper 9 exercises in week 1 (cloud `user_progress.plan_json`, reproduced exactly with the real `PlanGenerator.generate` and his onboarding inputs). Day length is 57.6 / 48.2 / 60.4 / 56.7 minutes. Cause: the 4-day split gives each day an intensity (`split_resolver.dart:10`, strength / hypertrophy / strength / endurance) and `SessionBudget.restFor` (`session_budget.dart:381`) turns that into ONE rest for every exercise of the day (150 / 75 / 38 s); the 60-minute clock then fits 4 exercises on a 150 s day and 9 on a 38 s day. Isolation work (Lateral Raise, Bench Dips, Calf Raise) is rested 150 s on a strength day and a heavy Barbell Bench Press 5x7 only 38 s on the endurance day. The week-4 deload keeps the count but cuts a Pull day to 6 sets for 6 exercises (22 minutes).

**Founder direction (2026-11-03), all recommended defaults accepted.**
1. Exercise count by level at 60 minutes: beginner 5, intermediate 6, advanced 7 to 8; hard range 5 to 8 for everyone. Evidence and app practice: Fitbod sizes the count from the chosen duration (about 7 an hour); sessions of 5 to 7 exercises are the common hypertrophy convention (research note in the 2026-11-03 session; sources not primary).
2. Rest by exercise type, not by day: heavy compound 150 s, other compound 120 s, isolation 75 s, timed or calisthenics 60 s. Day intensity changes reps and load only.
3. The 5 to 8 band holds at 30, 45 and 90 minutes; sets flex first (30 min: 5 exercises at 2 sets; 90 min: up to 8 with more sets); the count never drops below 5.
4. Only the main exercises count toward the band (warm-up, cool-down, cardio finisher do not).
5. When the weekly set band cannot be met, the count band wins and the weekly band is a soft target.
6. Week-4 deload keeps the count and cuts sets, with a floor of 2 sets per exercise.
7. OI-454 (Quads floor) is filed but its work has NOT started (PR #201 only filed the OI). Both touch the allocator, so the order is a founder call still open; recommendation: OI-456 first, because it changes the exercise counts and rest that OI-454's measurements depend on, then re-measure OI-454 on top.
8. Rule-14 waiver for the `generateV4` wiring in `plan_generator.dart` only.
9. The level self-report safeguard is OI-457 (parked); the Upper-repeats issue is OI-458.

**Done when.** Plan reviewed twice; every generated day holds 5 to 8 main exercises at every level and at 30 / 45 / 60 / 90 minutes (a sweep proves it, with named residue if any); rest follows the exercise type in the generator, the stored plan and the Home and Train "Up to N min" display (one table, display equals oracle); the generator golden and scorecard baselines change only where listed; the OI-452 3-exercise floor is subsumed or restated; mutants prove the band, the rest table and the deload floor. Blast radius: `platform` (plan_engine), tier L; full plan review x2 and B-pass.

**Progress (2026-11-04): split into two pieces.** Three plan-review rounds on the full design found 6, 6 and 4 P1 design holes, all inside the new 5-8 count-band allocator pass (CLAUDE.md 4.12.1: too large). Piece A (rest by exercise type, the same 3 base sets every day, deload floor 2, a swap re-derives rest from the incoming exercise; plan `docs/plans/2026-11-04-oi456-a-rest-by-type.md`) removes the intensity-driven cause: the tester's persona now measures 6 / 6 / 7 / 6 at 60 minutes (spread 1, was 4 / 6 / 4 / 9). Measured and still open for piece B (`docs/plans/2026-11-04-oi456-b-count-band.md`, parked, re-planned from `test/plan_generator/rest_by_type_report.md` and its review findings): at 30 minutes every 4-day day holds 3 exercises, at 45 minutes 4 to 5, at 90 minutes 6 to 9 (spread 3); beginner at 60 minutes 4 to 5. Founder decision D-A is open and only piece B needs it: at 30 minutes 5 exercises at 2 sets do not fit the clock for any normal mix (26 to 28 minutes of work in a 24 minute window), so the "never below 5" rule and the clock conflict: either a 30-minute day may show about 28 minutes of main work, or the floor at 30 minutes drops to 4. OI-456 stays OPEN until piece B lands.

**Resolution (2026-11-04).** Piece A (PR #210) made the rest follow the exercise and removed the intensity-driven skew. Piece B (this branch) made the count a band: every day seats its exercises at 2 sets up to the level's maximum (beginner 5, intermediate 6, advanced 8), meets a floor of 5 from 45 minutes, 4 from 25 and 3 below (founder decision D-A, 2026-11-04: a 30-minute day shows 4 so the session stays inside its minutes), then grows each exercise to 3 sets and on to the weekly bands. Measured (`test/plan_generator/rest_by_type_report.md`): the tester's plan holds 6 / 6 / 6 / 6 at 60 minutes (was 4 / 6 / 4 / 9), 4 at 30, 6 at 45 and 90; beginner 5, advanced 8. Residue, named: the founder's "5 to 8 at every length" is 4 at 30 minutes by D-A (and 3 below 25); a lead lift can end at 2 sets because accessories take weekly top first; six injury-sweep `pairs` blocks keep a shoulder+elbow thin-day residue (pairs 10 / 22 / 14, pairs46 12 / 8 / 4, no empty day; `kThinCeilings` ratchet). OI-454 (Quads) is next; OI-457 and OI-458 stay separate.

## OI-464 — Drop weight_logs from the supabase_realtime publication (live apply after the Realtime removal ships)

- **Status**: CLOSED · 2026-11-05 · the commit carrying `closes-oi: OI-464`
- **Blocked on**: — (resolved)
- **Verified**: 2026-11-04, read on branch `realtime-weight-off` (the removal commit).
- **Identified**: 2026-11-04 · filed via mint_oi.sh from branch `realtime-weight-off`

**What:** after the client stopped subscribing (batch realtime-weight-off), `public.weight_logs` is still in the `supabase_realtime` publication, so the server still decodes its WAL for no subscriber.

**Do:** `ALTER PUBLICATION supabase_realtime DROP TABLE public.weight_logs;` Rollback: `ALTER PUBLICATION supabase_realtime ADD TABLE public.weight_logs;`. Pair the migration with `backups/applied_migrations.json` and `backups/live_schema_columns.json` as the migrations CLAUDE.md requires; mint the number with `scripts/mint_migration.sh`.

**Acceptance:** `pg_publication_tables` no longer lists `weight_logs`; no new Realtime tenant-init lines in the logs after a new-build cold start. reopen_when: the removal build is on a device and the founder gives the apply go.

**Resolution (2026-11-05).** Migration 168 applied live after the founder's go: `pg_publication_tables` lists no `supabase_realtime` members, `weight_logs` rows intact (79). The no-new-tenant-init check after a new-build cold start is tracked as OI-470.

## OI-465 — Redeploy log-client-error Edge Function (HIGH_PRIORITY_OP_TYPES lost realtime_subscribe_skipped_free_tier)

- **Status**: CLOSED · 2026-11-05 · the commit carrying `closes-oi: OI-465`
- **Blocked on**: — (resolved)
- **Verified**: 2026-11-04, read on branch `realtime-weight-off` (the removal commit).
- **Identified**: 2026-11-04 · filed via mint_oi.sh from branch `realtime-weight-off`

**What:** the repo's `log-client-error` `HIGH_PRIORITY_OP_TYPES` dropped `realtime_subscribe_skipped_free_tier` (client twin removed, parity test `high_priority_op_types_parity_test.dart`). The deployed function still carries the old entry; behavior is unchanged until redeploy (the op type is simply never sent).

**Do:** host-shell deploy per `supabase/functions/CLAUDE.md` (`emit_payload.js` then `deploy_via_api.js`, verify_jwt per current setting), boot-verify with an anon-key Bearer.

**Acceptance:** deployed version recorded; boot-verified. reopen_when: the founder gives the deploy go.

**Resolution (2026-11-05).** `log-client-error` redeployed from main 58d0d817 as v21 (verify_jwt true) after the founder's go; deploy smoke OK (HTTP 401, function reachable).

## OI-460 — Library Batch C2a: sheet-drop removals the depth rule allows, production-name repoints, orphan plates, cloud deactivation

- **Status**: CLOSED
- **Blocked on**: none
- **Verified**: 2026-11-05 (live counts after migration 167: 921 rows, 864 active, 57 inactive, 0 removed names active)
- **Identified**: 2026-11-04 · filed via mint_oi.sh from branch `library-batch-c2`

Narrowed 2026-11-04 after two combined-plan review rounds came back not converged and the unit was split (section 4.12.1). C2a removes the sheet-drop library rows whose replacement already exists in the shipped 914-row library, repoints every exercise name production code hard-codes, deletes four orphaned plate SVGs and deactivates the removed rows in the cloud. Plan: `docs/plans/2026-11-04-library-batch-c2a-removals.md`. The twins, the E230 retag and the media are OI-462.

**Done when.** The 50 removal ids are gone from `assets/data/exercise_library.json` and from every install (seed v18 prune); every hard-coded exercise name resolves to exactly one shipped row; the depth rule holds in every cell under both `movement_pattern` and `slot_pattern`; the cloud migration is applied and the rows are `is_active = false`; the five injury sweeps keep their hard zeros; the tests are repointed, mutated and green.

**Closed by.** Branch `library-batch-c2`: removals file and generator (84171dfc), the library edit, seed v18 prune and repoints (43fbb074), the cloud seed generator (75496c80), tests and docs (fe299f12), the B-pass fixes (14cd036b, review `docs/reviews/library-batch-c2a-bpass.md`) and migration 167 (a7be5078, applied to `dedsavbjuwgarrhphgnl` on 2026-11-05 after the founder's go on the exact file). The six twin rows stay for OI-462.

## OI-179 — `alert_cron_function_dead` cannot fire across 100% of its range, and never has (P1)

- **Status**: CLOSED
- **Blocked on**: none
- **Verified**: 2026-09-26 — the R2-11 PRECONDITION is now met: migration 144 (diagnose `d6b2f9`) excludes `alert-critical-notify` inside the alert's `cron_call_log` subquery (live jobid 32 verified), pinned by `test/contracts/cron_vacuum_single_statement_test.dart`, which also requires every function on `cron_auth_adoption_test.dart`'s `_triggerDispatchedFunctions` roster that calls `logCronStart` to be excluded. The `>= 8` vs 7-day-prune defect itself is UNCHANGED (batch B2). Latent, recorded: `weekly-recalc` calls `logCronStart` (`weekly-recalc/index.ts:208`) but has no cron job and is not on the roster — a manual run would put it in the same silence-is-healthy class once the threshold is fixed. Also: with retention broken (09-22 → 09-26) this alert became reachable BY ACCIDENT, and a weekly function with one lost success row (`weekly-recap-ready`, OI-194 class) could have false-fired from 2026-09-29; 144's restored prune closes that.
  PRIOR (kept verbatim): 2026-09-10 — `min(started_at)` across `cron_call_log` is **2026-09-03**, so the maximum achievable `days_silent` is **7.46**. The alert's predicate is `days_silent >= 8`. Hermes measured **7.21** on 2026-08-16; three weeks later the ceiling is unchanged because it is set by the pruner, not by traffic.
- **Identified**: 2026-08-16 · Hermes L1-F3. **Pre-existing — not introduced by the log-retention batch.**
- **The mechanism**: `cleanup_cron_call_log` prunes `cron_call_log` at 7 days, sparing only the single *globally* newest success. The alert asks whether any function has been silent for **8** days. The table cannot hold evidence that old, so the predicate is unsatisfiable by construction. It has fired **0 times, ever**.
- ⚠ **The prior diagnose-doc records this as "cannot fire past day 7", which reads like a partial blind spot.** It is not partial: the alert is inert across its entire range. A threshold above its own data-retention ceiling is not a tuning problem, it is a dead alert that reads as coverage — which is worse than having no alert, because it occupies the slot.
- **Proposed repair**: set the threshold below the retention ceiling (or lengthen retention for the alert's own read), **and** add a test asserting `threshold < retention_window` for every alert that reads a pruned table — the class, not the instance. A one-line fix with no such test leaves the next alert free to repeat it.
- **Blast radius**: `alerts/_thresholds.yaml` + the alert's SQL; classify the written file.
- **Cited as a live backstop while inert (2026-09-13, Hermes L31 on OI-153)**: migration 131's header (immutable) and the first version of `founder-digest/index.ts`'s header both named `alert_cron_function_dead` as the fallback that "would otherwise take a week to notice" a dead digest. It would notice nothing. The digest header was corrected (v2); the registry row 131 says so; the migration comment cannot be.
- **Class**: `feedback_green_check_input_set_width` — the alert's input set is bounded by a pruner it does not know about. Also `feedback_bad_news_vs_no_news`: zero firings had two explanations (all healthy / cannot fire) and nobody asked which.
- ⚠ **Precondition on this alert's own repair (R2-11, review round 2, 2026-09-14):
  before lowering this threshold (or lengthening retention for it), the fix
  MUST exclude non-scheduled, trigger-dispatched functions — today just
  `alert-critical-notify` — from `alert_cron_function_dead`'s scope,** via
  an allowlist of real `cron.job` slugs or an explicit denylist of
  trigger-dispatched function names. Reason: `alert-critical-notify` is
  event-driven (not `cron.schedule`-dispatched), so it can legitimately go
  long stretches without running; if this alert's own OPEN threshold-below-
  retention fix (above) ever makes it fire for `alert-critical-notify`, that
  CRITICAL alert triggers `alert-critical-notify` itself to run, which
  writes a fresh success row, which resets its own death-clock — a
  self-sustaining false-critical loop. Today this is INERT only because
  this OI's own bug (the threshold sitting above the retention ceiling)
  keeps the alert from ever firing at all — fixing THIS OI without the
  exclusion would arm the loop for the first time. Cross-referenced from
  OI-199, whose fix shape (widening retention to per-function) would
  independently arm the same loop from the other side.

**UPDATE 2026-09-26 (backlog triage + `ci-green-batch-a`):** OI-224 closed as a duplicate of this entry (same `alert_cron_function_dead` `days_silent >= 8` predicate vs the 7-day `cron_call_log` prune). ⚠ LIVE 2026-09-26: the prune is currently NOT running (`db_maintenance_nightly` has failed every night since 2026-09-22, filed separately), so retained rows reach back to 09-14 and the predicate has become reachable BY ACCIDENT — a false critical for `alert-critical-notify` is armed for ~2026-10-01 06:47Z if retention is not restored first.

**Closed 2026-11-05.** Fixed by retention 7 -> 10 days (migration 169, option 1 chosen with the founder over a lower threshold, which would have paged the weekly job every week). The alert command, its 8-day threshold and 14-day lookback are unchanged. Migration 169 was applied to `dedsavbjuwgarrhphgnl` on 2026-11-05 after the founder's per-action go (Supabase version `20261105065857`) and read back live: the function body carries `interval '10 days'`, still SECURITY DEFINER with `search_path=public`, `anon`/`authenticated` cannot execute it. The behavioural pin `test/sql/cleanup_cron_call_log_retention_live_verify.sql` was proven on a disposable Postgres replica (old 7-day body red, new body green, keep-set mutants red); its run against production was stopped by the founder for time and left no residue (row count and oldest row unchanged, 0 test rows). Guard: `test/contracts/alert_threshold_below_retention_test.dart` (threshold < min(lookback, retention)). Diagnose `c9e2a7`, plan `docs/plans/oi179-cron-dead-alert.md`. Not yet observed: the first real firing (earliest about one day after apply). Residuals filed or already tracked: OI-199 (silence past 10 days), OI-194 (lost `logCronStart` rows), OI-471 (orphan 7-day delete function), OI-472 (`weekly-recalc` has no cron job).

## OI-201 — alert_cron_function_dead can burst-dispatch many critical alerts at once; Telegram send failures are silently dropped with no retry

- **Status**: CLOSED · 2026-11-05 · MOOT while Telegram is deferred (founder 2026-11-04). Its burst-dispatch half is the same defect as OI-473 edge 1 (the cap fixes it at the source); its 429/no-retry half only concerns the Telegram send path. `reopen_when: Telegram is revived as a live channel` (then retry/`Retry-After` in `_shared/telegram.ts` `sendTelegramMessage`). Branch `oi201-fold-into-oi473`
- **Blocked on**: none
- **Verified**: 2026-09-14, Hermes lens L31 (`docs/audit/2026-09-14-hermes-telegram-admin-bot.md`).
  Two compounding gaps, both pre-existing infrastructure (migration 110,
  predates this branch), materially amplified by this branch's own
  deliverable (`alert-critical-notify` is what turns a Postgres `alerts`
  row into an actual Telegram push):
  1. **Burst dispatch**: `alert_cron_function_dead`'s query
     (`110_cron_silence_per_function_and_cleanup_null_guard.sql:82-119`) is
     a SET-RETURNING `INSERT ... SELECT` — one `critical`-severity row PER
     dead function, in one statement. `133`'s trigger is `FOR EACH ROW`, so
     a single statement that flags N dead functions fires N separate
     `net.http_post` dispatches to `alert-critical-notify`, each sending
     its own Telegram message. This repo's own history has a precedent for
     "many cron jobs dead simultaneously" (the Vault `service_role_key`
     drift killed 12+ jobs at once) — that exact shape would now burst
     ~12-20 Telegram sends in one statement, against Telegram's roughly
     1 msg/sec per-chat rate limit. The other `alerts` writers
     (`076_alert_detection_crons.sql`, `086`, `087`, `109`) each carry a
     single-open-alert `NOT EXISTS` dedup guard scoped per-alert; this one
     is scoped per-`function_name` (`110:112-119`), so it does not bound a
     fleet-wide event.
  2. **No retry on Telegram send failure**: `_shared/telegram.ts:63-66`
     handles a non-2xx Telegram response gracefully (no throw, no token
     leak — `telegramErrorSummary` returns `err.name` only) but a `429`
     (rate-limited) is indistinguishable from any other failure, `Retry-
     After` is ignored, and `pg_net.http_post` is fire-and-forget with no
     retry at the Postgres layer either. A dropped send during exactly the
     burst scenario above is lost from the Telegram channel permanently —
     the founder never sees it, with no compensating signal beyond a
     `cron_call_log` `failed` row and a `client_errors` `warn` row that
     nothing surfaces proactively.
- **Scope note**: out of scope for the telegram-admin-bot batch's own fix
  diff — fixing requires either batching `alert_cron_function_dead`'s
  dispatch (one summary alert instead of N) or adding retry/backoff to
  `alert-critical-notify`'s Telegram send path (with `Retry-After`
  honored), both separate infrastructure work with their own blast radius
  and test surface. Filed here rather than fixed in-batch per the same
  reasoning as OI-199/OI-179 above.

## OI-458 — The 4-day Upper day repeats Push and Pull accessories (Bench Dips, Dumbbell Row, curls, Lateral Raise) instead of reading as a new day

- **Status**: CLOSED · 2026-11-05 · branch `oi458-upper-repeats` · diagnose `a8c3e5` · the commit carrying `closes-oi: OI-458`
- **Blocked on**: — (resolved)
- **Verified**: never
- **Identified**: 2026-11-03 · filed via mint_oi.sh from branch `exercise-count-band-oi`

**What happens.** In the same tester plan as OI-456, week 1 Upper (day 4) reuses Bench Dips, Dumbbell Row, Self-Resisted Bicep Curl, Dumbbell Alternate Bicep Curl and Lateral Raise, which Push or Pull already carry that week; week 2 Upper reuses Barbell Curl, Cable Rope Pushdown and Egyptian Lateral Raise. The day reads as leftovers rather than a new session. Likely cause (not yet established): the Upper slots are small-muscle accessory slots whose pools are shallow, so the cascade picks the same names (`pickedNames` dedups across a plan only inside one variant).

**Founder direction (2026-11-03).** Filed as its own item so it does not block OI-456. Pick up after OI-456, because the new exercise count changes which slots each day holds.

**Done when.** The cause is named by writer and reader (file:line) first; a persona sweep measures repeated names across days of one week before and after; the fix keeps the equipment and injury filters; mutants prove it. Blast radius: `platform` (plan_engine), tier L.

**Closed 2026-11-05.** Cause: `ExerciseSelector.pickV4` fills every day with no view of the week, so the Upper day's shallow pools returned the same first rows as Push and Pull. Fix: an `upper` day soft-avoids the names the earlier push, pull and shoulders_arms days hold, per variant (`_preferNovel` tiebreak only, bounded; same lines in the ship-dark `_pickCoreList`). Measured over 72 real generations: 409 repeated names in 42 plans before, 70 in 38 after. The residue is shallow cascade-attempt pools; injured users' top-up can re-add a name; the 4-day lose_fat / general_fitness and strength splits have no `upper` day. The repeat phase's one-frame fresh fill is seeded with the earlier days' names too (32 -> 0 pairs); the ship-dark core-list path is proven (155 -> 2). Golden fixture re-recorded (326 keys, all 4-day or 5-day plans). Test `test/contracts/cross_day_variety_behavioral_test.dart`, 8 of 8 mutants red.

## OI-472 — weekly-recalc calls logCronStart but has no cron job: a manual run pages a CRITICAL alert_cron_function_dead 8 days later

- **Status**: CLOSED · 2026-11-06 · migration 170 (live 2026-11-06, md5 verified), closes-diagnose f7b3d1; roster test test/contracts/cron_call_log_writers_roster_test.dart; rehearsal test/sql/alert_cron_function_dead_edges_live_verify.sql (local Postgres)
- **Blocked on**: none
- **Verified**: 2026-11-06, local-container rehearsal (old body 6 of 13 red, new body 13 of 13) and live cron.job md5 match
- **Identified**: 2026-11-05 · filed via mint_oi.sh from branch `oi179-cron-dead-alert`

Found by round 2 of the OI-179 plan review. `supabase/functions/weekly-recalc/index.ts:210` calls `logCronStart("weekly-recalc")`, but no `cron.job` command references it (live read 2026-11-05: none) and `docs/operations/CRON_REGISTRY.md` has no row for it; it has no `cron_call_log` history today. It is neither a cron-invoked nor a trigger-dispatched function in the `cron_auth_adoption_test.dart` rosters.

**Why it matters:** once migration 169 makes `alert_cron_function_dead` satisfiable, a single manual run of `weekly-recalc` writes a success row that goes 8 days without a successor, and the alert raises a CRITICAL (and a Telegram message via `alert-critical-notify`) about a function that was never scheduled.

**Do:** exclude `weekly-recalc` in the alert's `cron_call_log` sub-select with the same shape as migration 144's `function_name <> 'alert-critical-notify'` line (re-apply the 144 body plus one predicate through `cron.alter_job` by jobname), extend the roster test `cron_vacuum_single_statement_test.dart` to require it, or give the function a schedule and a CRON_REGISTRY row. Also record the accepted residual: one lost `logCronStart` insert on `weekly-recap-ready` (OI-194 class) makes the alert page at day 8.

**Acceptance:** a manual `weekly-recalc` run raises no `alert_cron_function_dead` row (SQL rehearsal in `BEGIN ... ROLLBACK`), and the roster test fails if the exclusion is removed.

## OI-473 — alert_cron_function_dead is now satisfiable and has three noise and blind-spot edges: fleet-wide page storm, 2-3 alerts per dead function, exclusion list not tied to function retirement

- **Status**: CLOSED · 2026-11-06 · migration 170 (live 2026-11-06, md5 verified), closes-diagnose f7b3d1; roster test test/contracts/cron_call_log_writers_roster_test.dart; rehearsal test/sql/alert_cron_function_dead_edges_live_verify.sql (local Postgres)
- **Blocked on**: none
- **Verified**: 2026-11-06, local-container rehearsal (old body 6 of 13 red, new body 13 of 13) and live cron.job md5 match
- **Identified**: 2026-11-05 · filed via mint_oi.sh from branch `oi179-cron-dead-alert`

Found by the Hermes pass (L31, 2026-11-05) of the OI-179 batch. Until migration 169 the alert could never fire; now it is satisfiable, and its body (migration 144, daily 06:47 UTC) has three edges that could not matter before.

**1. Fleet-wide page storm.** The body has no per-run cap and no "the whole fleet is down" guard. 17 scheduled functions call `logCronStart`; in an 8-10 day outage the 06:47 run would insert up to 17 CRITICAL rows at once, each dispatching `alert-critical-notify` (a Telegram send; Telegram is deferred, so what matters today is the `alerts` rows and the founder digest, not the sends), on top of `alert_cron_silence`. On the first recovery morning, functions scheduled after 06:47 UTC (for example `expiry-reminder` 09:00, `streak-guardian` 14:30) would page before their own first post-recovery run.

**2. Two or three alerts per dead function, not one.** The dedup is `acknowledged = false AND detected_at > now() - interval '24 hours'`, so an acknowledged alert re-fires the next day and sub-second jitter between daily runs decides whether the dedup holds; with retention 10 days the worst case is three alerts (2 for most). Noise bounded by retention, not a false fire.

**3. The exclusion list is a hard-coded name** (`function_name <> 'alert-critical-notify'`) inside the cron body, and nothing ties retiring, renaming or unscheduling a cron function to updating it: a function retired within the last 10 days pages CRITICAL for 2-3 days. (`weekly-recalc`, a function that logs runs but has no cron job, is OI-472.)

**Telegram is out of scope here:** OI-201 (a 429 with no retry on the Telegram send) is closed as moot while Telegram is deferred; it returns with Telegram.

**Do:** (1) suppress the per-function alert while `alert_cron_silence` is open, or cap the insert to a handful per run with one summary row; (2) dedup on the function name with a 36-48 h window; (3) add a contract test that every `logCronStart` caller is either on the CRON_REGISTRY schedule list or on the alert's exclusion list (extend `cron_vacuum_single_statement_test.dart`'s roster check). Alert-body change = `cron.alter_job` by jobname in a new migration (platform tier, the 144 body plus the change, live apply needs its own go).

**Acceptance:** a SQL rehearsal in `BEGIN ... ROLLBACK` with 5 seeded dead functions inserts at most the capped number, and the roster test fails when a new `logCronStart` caller is on neither list.

## OI-462 — Library Batch C2b: twins G1368 G1489 G2567 G0474 and removal of the six twin_pending rows (E084 E211 E111 E162 E169 E179); E230 moved to OI-474

- **Status**: CLOSED
- **Blocked on**: none
- **Verified**: 2026-11-05 (live counts after migration 171: 925 rows, 862 active, 63 inactive; the four twin names each have one active row)
- **Identified**: 2026-11-04 · filed via mint_oi.sh from branch `library-batch-c2`

Second half of the split of Batch C2 (the first half is OI-460). Adds the four twin rows G1368, G1489, G2567 and G0474, then removes the six `twin_pending` rows that C2a keeps (E084 E211 E111 E162 E169 E179). E230's retag and media moved to OI-474 at plan review round 2 (2026-11-05). Open: the G0474 picture decision. Needs its own plan, two review rounds, and a fresh founder go for the media upload and the migration apply.

**Done when.** The four twins ship; each `twin_pending` row is removed or kept with a stated reason; the depth rule still holds; the cloud migration is applied.

**Closed by.** Branch `library-batch-c2b`: the batch commit 222b73b2 (twins, six removals, seed v19, media table and stills, depth rule with twin rows, E043 swap repoint, migration 171 file and ledger entry); media upload of four animations (4 of 4 verified) and migration 171 applied to `dedsavbjuwgarrhphgnl` on 2026-11-05 after the founder's go on each exact artifact. B-pass `docs/reviews/library-batch-c2b-bpass.md`; closure `docs/audit/library-batch-c2b.closure.yaml`. E230 went to OI-474.

## OI-358 — An exercise name twice in one workout day: seven doors let it in, and Active Workout's name-keyed cards raised a duplicate GlobalKey

- **Status**: CLOSED · 2026-11-06 · branch `oi358-unique-exercise-names`, closes-diagnose e6a4d9; behavioral test test/contracts/exercise_name_unique_in_day_behavioral_test.dart, screen test test/features/train/exercise_name_unique_screen_test.dart
- **Blocked on**: none
- **Verified**: 2026-11-06, in tests: the crash reproduced on the real screen in a test build, 52 new tests pass and 49 of 49 mutants are killed. Device walk: OI-348 row A16 (release-build behaviour was not measured).
- **Identified**: 2026-10-20 · filed via mint_oi.sh from branch `log-exercise-batch2`

Retitled on close: the original title named only the Add path. Every door is closed: Train Add, Train Swap, the template builder, the coach `swapExercise` tool, the coach Swap quick action, the coach injury swap and coach `createCustomTemplate`; a day that is already duplicated (restore, an old template) is made safe at `startWorkout`, `assignTemplateToDate` and the template builder's load. The card key stays name-based on purpose, and `exlogKey` needs unique names anyway. A taken name is shown grey, not hidden. Two separate defects found on the way are fixed in the same batch: the swap UNDO's stale index, and the template builder showing coach-made rows as Unknown, 3 x 10. Stored rows are not healed.

Original entry: - **Status**: OPEN
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-10-20 · filed via mint_oi.sh from branch `log-exercise-batch2`

Found by the batch-2 plan review (round 1, P2-12, 2026-10-20), verified by reading, not reproduced on device. `ActiveWorkoutNotifier.addExercise` (`lib/features/train/providers/train_provider.dart:1642-1646`) appends without a name check, and the exercise picker (`lib/features/train/screens/active_workout/exercise_picker_sheet.dart:47-61`) does not exclude exercises already in the session. The screen keys every card by name: `_exerciseKeys.putIfAbsent(exercise.name, () => GlobalKey())` (`screen.dart:438`) and `key: _exerciseKeys[exercise.name]` (`screen.dart:481`), so two cards with one name share a GlobalKey, which Flutter rejects ("Multiple widgets used the same GlobalKey"). Options to plan: exclude names already in the session from the picker, or key cards by a per-session id instead of the name. The batch-2 UNDO toast's identity check (`exerciseName` at an index) also assumes unique names; it stays correct today only because a duplicate already breaks the screen.

## OI-454 — Quads sit below their weekly floor in 6-day build_muscle plans: add a Legs B quad slot AND an allocator co-group policy so a quad exercise is not removed for crediting Glutes

- **Status**: CLOSED · 2026-11-06 · branch `oi454-quads` · diagnose `cb50cb` · the commit carrying `closes-oi: OI-454`
- **Blocked on**: — (resolved)
- **Verified**: never
- **Identified**: 2026-11-03 · filed via mint_oi.sh from branch `oi-quads-floor`

**What happens.** Intermediate build_muscle, full_gym, 6 days, 90 minutes: Quads get 8 weekly sets against a band of 12 to 16 (floors 10/12/14 by level). Legs A (`Quad dominant`) holds the only quad work; Legs B (`Hamstring + glute focus`, `_get6DayV4('build_muscle')` in `lib/shared/repositories/plan_engine/split_resolver.dart`) has none. Glutes already sit at their weekly top (12/16/20), so the allocator removes any added squat or lunge because it also credits Glutes. Closure row `SBF-QUADS-FLOOR` (`docs/audit/set-budget-flip.closure.yaml`); measured at the flip in `docs/architecture/plan-engine-detail.md` (d).

**Spike (2026-11-03, reverted).** A Legs B quad slot alone changes nothing (the allocator drops it). Replacing Legs B's glute-isolation slot lifts Quads only to 9 to 12 sets against floors 10/12/14.

**Founder direction (2026-11-03).** Quads option (a), recommended path: swap the Legs B glute-isolation slot for a Quads knee_dominant compound slot AND add an allocator co-group policy (a quad-primary exercise is not refused for crediting Glutes: partial glute credit, or the cap applied to the primary muscle), in one batch. Rule-14 waiver for `plan_generator.dart` given ("ok"); the allocator file may need its own waiver. The old draft `docs/plans/2026-11-03-quads-legs-b-slot.md` (worktree `quads-legs-b`, untracked) predates the spike and must be rewritten around it.

**Done when.** Plan reviewed twice; Quads reach the band floor in the founder case and the other 6-day build_muscle personas with no group above its band top and every day inside its minutes; the generator golden changes only for 6-day build_muscle personas (changed keys listed); `kThinCeilings` and the scorecard baseline re-frozen if they move; mutants on the slot and on the policy. Blast radius: `platform` (plan_engine), tier L.

**Narrowed 2026-11-06.** Done-when clause 2 ("Quads reach the band floor in the founder case and the other 6-day build_muscle personas") is met for the founder case and shown as a 24-cell ratchet for the others (every cell rose, 10 of 24 reach their floor: 7 at 90 minutes, 3 at 60); the personas still short are OI-477.

**Closed 2026-11-06.** Cause: Legs B had no quad exercise, and a quad exercise lists Glutes too, so the allocator refused it while Glutes sat at its weekly top. Fix (option a, one batch): Legs B swaps its Glutes / hip_isolation slot for a Quads / knee_dominant / compound slot (priority 2), and `SessionBudgetContext.quadPrimaryCreditsGlutes` is false for 6-day build_muscle only, so `BudgetMuscleGroups.creditedOf` drops Glutes from an exercise whose first listed muscle is Quads (the allocator, week 2 and titration read the one flag). Founder case Quads 8 -> 12 of 12 to 16, Glutes 16 -> 13 (credited), Hamstrings 11 -> 12; at 90 minutes beginners reach their floor of 10 and intermediate bodyweight, dumbbells and full gym reach 12. Golden: 60 keys, all 6-day build_muscle (a global rule changed 745 and was rejected). The clause "the other 6-day personas reach the floor" is only PARTLY met: 5 of 12 personas are short at 90 minutes and 9 of 12 at the 60-minute default (intermediate basic gym `cap_limited`, advanced bodyweight `co_group_limited`, the rest `time_limited`), filed as OI-477. Stated cost: a squat's glute work no longer counts in this split (founder case 22 full-credit glute sets against a credited 13 and a top of 16; a beginner about 21 against 12). A hip hinge that lists Quads first (Trap Bar Deadlift) keeps its Glutes credit. Mutants: 24 of 24 red. Kill-switch `disable_quad_legs_b` restores the old Legs B and the full Glutes credit. The 3, 4 and 5-day splits are OI-475. Device check of a 6-day plan: the founder's next build.

## OI-227 — Telegram coach connect is broken (no linking token, bot says no user found) — remove UI entry points, revisit phase 2

- **Status**: CLOSED · 2026-11-06 · closed by OI-466 (branch telegram-surface-off), closes-diagnose b9d3f1
- **Blocked on**: none — UI removal is self-contained; the real fix needs the separate bot project
- **Verified**: 2026-09-21 — founder tapped "Connect @AVYACoachBot" live, bot replied "no user found". Closure check 2026-11-06: every entry point named above is gone from lib/ (scan in test/contracts/telegram_surface_removed_test.dart).
- **Identified**: 2026-09-21 · filed via mint_oi.sh from branch `claude/food-logging-observations-126ab3`

Founder tapped "Connect @AVYACoachBot" from the AI Coach tab and Telegram
replied "no user found" — the account-linking handshake between the app and
the bot doesn't work end to end.

Root cause on the app side: `_openTelegramBot()`
(`lib/features/ai_coach/screens/ai_coach/recording_body.dart:13`) opens a bare
`https://t.me/AVYACoachBot` deep link with **no linking token** — no `?start=`
param identifying the app user. Without one, the bot (a separate project on
OpenClaw VPS, NOT in this repo — root `CLAUDE.md:269`) has no way to associate
the incoming Telegram chat with an `icanbefitter` account. This repo cannot fix
the bot-side half of that handshake; it needs access to the bot project.

Confirmed while investigating: this is a **different bot** from the founder's
admin console. `@AVYACoachBot` (user-facing, meant to carry coach
conversations + proactive nudges via `telegram_connections`, referenced in
`morning-alert/index.ts:456-464` as a push fallback) is separate from
`@ICanbeFitterBot` / `@IcanbefitterBot` (root `CLAUDE.md:269`,
`supabase/functions/CLAUDE.md:55` — the `telegram-admin-bot` Edge Function,
read-only, founder-only, allowlisted to a single chat id, powers `/digest`
etc.). No relation between the two; fixing one says nothing about the other.

Live in-app entry points that let a user reach the broken flow:
- `lib/features/ai_coach/screens/ai_coach/compact_header.dart` — popup menu
  item `telegram` ("Connect @AVYACoachBot").
- `lib/features/ai_coach/screens/ai_coach/telegram_view.dart` — the
  "CONNECT @AVYACOACHBOT" CTA on the in-app Telegram card.

Founder decision 2026-09-21: full fix (proper linking token + bot-side
handling) is phase 2. **Done in this session, uncommitted:** removed the
"Connect @AVYACoachBot" menu item (`compact_header.dart`) and the matching CTA
in `telegram_view.dart` (its not-connected copy now reads "Telegram — Coming
Soon" with no button). Deliberately **kept** the `switch_channel` toggle
("Switch to Telegram" / "Switch to In-App Chat") — `channelProvider`
(`ai_coach_provider.dart:1075-1086`) persists `coach_channel` to Hive, so any
user already on `channel == 'telegram'` needs that toggle to get back to chat;
removing it too would trade this bug for a worse one (a stranded user with no
UI path back). Verified with `flutter analyze lib/` (both touched files are
`part of 'screen.dart'`, so only a whole-tree analyze is valid per this
board's own common-pitfalls note) — 0 errors/warnings, 45 pre-existing infos
unrelated to these files. `telegram_view.dart` / `channelProvider` /
`_openTelegramBot()` left in place (dead but harmless) for phase 2.

**Phase 2 must not reuse the email flow (2026-09-29, Hermes L22/L35 on `oi-182-202-subscription-state`).**
`telegram-bot/bot.py` `receive_email` (`:281-332`) links a Telegram chat to whichever `users` row
matches a typed email, with no proof of ownership: no code, no link, no token. Anyone who knows or
guesses a victim's email can link their own chat to that account, chat as that user (the coach
context is built from the victim's data via `get_user_context`), and probably replace the real
owner's `chat_id` in `telegram_connections`, which `morning-alert` uses as a push fallback. It is
dormant only because the feature is hidden and the bot is not deployed (founder, 2026-09-29). The
phase-2 linking-token handshake above (the app mints a one-time token, opened as
`t.me/AVYACoachBot?start=<token>`) removes the flaw; the email prompt must be deleted, not kept as
a fallback.

Two related items surfaced, deliberately NOT resolved by this OI:
- `lib/shared/widgets/paywall_sheet.dart:120` markets "Weekly AI nutrition
  report + Telegram push" as a PRO perk bullet. With the connect entry points
  gone, no new user can ever receive that. Founder to decide whether to reword
  it now or leave it for the phase-2 fix.
- `lib/features/ai_coach/widgets/telegram_card.dart` (`TelegramCard`) appears
  unreferenced anywhere else in `lib/` — looks like dead code predating
  `telegram_view.dart`. Not touched here; separate small cleanup if confirmed.

**Recommendation**: Phase 2 — design a real linking handshake (token minted
app-side, passed via the deep link's `start` param, exchanged by the bot for
the user's id) with whoever owns the bot project, then re-add the UI entry
points. Until then, this OI stays open as the pointer for "why is Telegram
missing from the Coach menu."

**Resolution (2026-11-06).** Closed by OI-466 under the founder's 2026-11-04 decision that Telegram is dropped. The 2026-09-21 change removed only the "Connect @AVYACoachBot" entry points and deliberately kept the channel toggle, the "Coming Soon" view, `channelProvider` and the paywall perk; OI-466 removed all of those, so a user can no longer reach any Telegram surface and no Phase 2 is planned. The warning about `telegram-bot/bot.py` `receive_email` (it links a chat to whichever account matches a typed email, with no proof of ownership) is NOT closed with this entry: it moved to OI-476, together with the question of whether the tracked `telegram-bot/` directory and the `morning-alert` Telegram fallback are kept or deleted.

## OI-466 — Telegram copy still shown in the paywall and Telegram card (Telegram permanently dropped)

- **Status**: CLOSED · 2026-11-06 · branch telegram-surface-off (commit SHA stamped in docs/audit/telegram-surface-off.closure.yaml), closes-diagnose b9d3f1; pin test/contracts/telegram_surface_removed_test.dart
- **Blocked on**: none
- **Verified**: 2026-11-04, `paywall_sheet.dart:122` and the Telegram card copy read on branch `realtime-weight-off`. Closure check 2026-11-06: mutation table run on the final code after the B-pass, 23 of 24 mutants red and 1 known residue (adjacent string literals), see the diagnose doc.
- **Identified**: 2026-11-04 · filed via mint_oi.sh from branch `realtime-weight-off`

**What:** user-facing copy still sells Telegram ("Weekly AI nutrition report + Telegram push" in the paywall, and the Telegram card). Founder 2026-11-04: Telegram is permanently dropped.

**Acceptance:** copy removed or reworded (Wardroom brand soul loaded first; psychology pass if a paywall line changes); tests/pins that cite the old strings repointed.

**Resolution (2026-11-06).** The paywall perk is now `Weekly AI nutrition report` (`lib/shared/widgets/paywall_sheet.dart`, `_proBenefits`), and everything else that sold or linked Telegram to a user is gone from the app: the AI Coach "Switch to Telegram" menu item and the "Telegram - Coming Soon" view it opened, the dead `TelegramCard`, `channelProvider`, `telegramConnectionProvider` and `_openTelegramBot`. The overflow menu is now the pure function `coachHeaderMenuItems` (`Clear conversation`, plus `Upgrade to PRO` on a free account). Tests that cited the old strings were repointed, not loosened: `measurement_flag_off_identity_test.dart` now pins the chip slot by its neighbours, `coach_chat_reply_sanitization_test.dart` slices to a stable anchor, and `initial_scroll_to_bottom_test.dart` lost only the test of the retired OI-232 channel-switch listener. New pin: `test/contracts/telegram_surface_removed_test.dart` (a paywall pump for every feature label, a menu pump with each value tied to its `case`, and an exact-line source scan of `lib/`, `assets/` and `web/` with the chat area pinned as unconditional). The copy line went through the `psychology-pass-fitness` pass (verdict: keep the plain cut; the feature's NAME stays OI-325's open question). Diagnose doc `docs/diagnoses/2026-11-06-telegram-promise-removed-b9d3f1.md`; batch ledger `docs/audit/telegram-surface-off.closure.yaml`. Left on purpose: `pullRecentCrossChannelLogs` and its `source: 'telegram'` (OI-467), the `telegram_connected` / `coach_channel` names in the migrator key list, and the founder-ops `telegram-admin-bot`. The tracked `telegram-bot/` directory is OI-476. The B-pass found that the `Clear conversation` menu item does nothing (pre-existing, byte-identical before this batch): OI-479.

## OI-199 — cleanup_cron_call_log() spares only TWO global rows, not each function's latest — true >7d cron silence still goes invisible to /cron

- **Status**: CLOSED
- **Blocked on**: none
- **Update 2026-11-05 (OI-179, migration 169)**: retention is 10 days once 169 is applied, so every "7d" below reads 10 days for the purge (the `/cron` 7-day `.gte()` window is unchanged); the per-function keep-set remains this OI's fix.
- **Also owned here (Hermes pass 2026-11-05, OI-179, two seats)**: `telegram-admin-bot` `/cron` (`index.ts` `sevenDaysAgoIso`, a 7-day `.gte()`) cannot show a function silent for 7-10 days, which is exactly when `alert_cron_function_dead` now pages, so the founder cannot corroborate the page there. Align the window with the retention (or with the per-function keep-set) when this OI is fixed: that is an Edge Function change (Deno assertion in `index_test.ts:1215-1219`, `deno check`, a redeploy with its own go).
- **Verified**: 2026-09-14, live read of the function body — corrected same
  day (R2-06/R2-07, review round 2) to cite migration **110**
  (`110_cron_silence_per_function_and_cleanup_null_guard.sql:30-47`), the
  LAST `CREATE OR REPLACE` and therefore the LIVE definition — the original
  filing below quoted the SUPERSEDED migration 109 body (one spared row);
  110 already widened that to two, and this OI's core finding (still not
  PER-FUNCTION) survives the correction unchanged.
- **Identified**: 2026-09-14 · filed via mint_oi.sh from branch `telegram-admin-bot`
- **How found**: B-pass review of telegram-admin-bot's F4 fix (`/cron`'s
  `.limit(200)` row-window → `.gte()` 7-day time-window). The fix's own
  code comment claimed `cleanup_cron_call_log()` "always spares each
  function's most recent row" — the B-pass read the live function body and
  found this false. The LIVE (migration 110) definition:
  ```sql
  CREATE OR REPLACE FUNCTION public.cleanup_cron_call_log()
  RETURNS void LANGUAGE sql SECURITY DEFINER SET search_path TO 'public'
  AS $fn$
    DELETE FROM public.cron_call_log
    WHERE started_at < now() - interval '7 days'
      AND id NOT IN (
        SELECT id FROM (
          (SELECT id FROM public.cron_call_log
            WHERE status = 'success' ORDER BY started_at DESC LIMIT 1)
          UNION
          (SELECT id FROM public.cron_call_log
            ORDER BY started_at DESC LIMIT 1)
        ) AS keep_rows
      );
  $fn$;
  ```
  This spares exactly TWO rows globally (the single most-recent
  `status='success'` row table-wide, AND the single most-recent row of any
  status table-wide), not one per function. (109's ORIGINAL one-row body,
  for the record, was `id IS DISTINCT FROM (SELECT id ... WHERE
  status='success' ORDER BY started_at DESC LIMIT 1)`.)
- **Consequence**: a cron-dispatched function silent for longer than 7 days
  has ALL its `cron_call_log` rows purged by the next nightly
  `cron_call_log_cleanup_daily` run and becomes invisible to
  `/status`/`/cron`'s 7-day `.gte()` window — the same class of blind spot
  F4 fixed (a genuinely-stale function silently missing), re-manifesting
  past 7 days instead of past 200 rows. `alert_cron_silence` (also
  migration 109) is a real absence-backstop for total-fleet silence, but
  doesn't cover a single function going silent while others keep running.
- **Fix shape (not decided)**: widen `cleanup_cron_call_log()`'s exemption
  from two global rows to a per-`function_name` `DISTINCT ON` — e.g. spare
  the latest row for EVERY `function_name` present, not just the two
  fleet-wide ones. Needs a new migration (110 is applied and immutable) and
  its own live-verify pass (confirm the DISTINCT ON exemption doesn't
  defeat the 7-day retention's original storage-growth purpose for
  functions that run frequently). **Precondition (R2-11, review round 2):
  before this fix ships, it MUST exclude non-scheduled, trigger-dispatched
  functions (`alert-critical-notify` today) from
  `alert_cron_function_dead`'s scope** — see the cross-reference in that
  alert's own OI (OI-179) for why: a per-function retention exemption would
  arm the exact false-critical-alert loop that OI-179's own threshold
  currently keeps inert by accident.
- **Scope note**: pre-existing production infrastructure (migration 110
  predates this branch), out of scope for the telegram-admin-bot batch's
  own fix diff — the comment claiming this behavior was corrected in that
  same commit (`diagnose 82b018`), and this OI tracks the deeper fix.

**Closed by.** Branch `cron-log-retention-oi199-oi471`: migration 172 (`cleanup_cron_call_log()` keeps, per function_name, the newest success row and the newest row of any status, ties to the higher id; 10-day retention unchanged), applied to the live project 2026-11-06 20:47 IST after the founder's explicit go, ledger entry 172, diagnose `b3e7d2`. Verified live right after the apply: `md5(prosrc)` 6597e3e24f91126b6268b3d54aa7ea57, length 460, ACL identical, `anon` and `authenticated` cannot execute, job 41 unchanged. The keep-set itself is not observable live until a function is quiet for more than 10 days (the first deletions are about 2026-11-09 03:30 UTC). Behaviour change, measured and told to the founder: `alert_cron_function_dead` now pages a dead function twice (day 8 to 9, then day 11 to 13), never three times. The `/cron` 7-day window, the alert's own message text and a reader for silence beyond 14 days were split off with the founder's "Ok" (2026-11-06, Telegram deferred): OI-478, parked `upstream_blocked`.

## OI-471 — Orphan cron_call_log_cleanup_7d(): an unconditional 7-day DELETE with no caller that would undo the OI-179 retention fix if ever scheduled

- **Status**: CLOSED
- **Blocked on**: none
- **Verified**: 2026-11-06, live read after the apply (to_regprocedure of the orphan is null; the migration 172 request committed; harness case I and the Dart drop-form fixtures D1 to D3)
- **Identified**: 2026-11-05 · filed via mint_oi.sh from branch `oi179-cron-dead-alert`

Found by round 2 of the OI-179 plan review (migrations 090:43 and 091:22 name it) and confirmed LIVE 2026-11-05 with `pg_proc` / `cron.job` / `pg_trigger` reads: `public.cron_call_log_cleanup_7d()` exists with the body `DELETE FROM public.cron_call_log WHERE started_at < now() - interval '7 days'` (no keep-set, `SECURITY DEFINER`, search_path public/extensions/vault/private). No cron job calls it, no function body references it, no trigger. It is inert today. It is the pre-109 pruner that `cleanup_cron_call_log()` replaced.

**Why it matters:** OI-179's fix (migration 169, retention 10 days) is undone the moment anyone schedules or calls this function: it prunes at 7 days again and keeps nothing.

**Do:** a migration `DROP FUNCTION IF EXISTS public.cron_call_log_cleanup_7d();` (Destructive: yes, so the founder's go and a dry run). The file-based `test/contracts/security_definer_revoke_migration_test.dart` reads migrations 090/091 and is unaffected. Re-check `pg_proc`/`cron.job`/`prosrc` references immediately before the drop.

**Acceptance:** the function is gone live (`to_regprocedure` is null) and no migration after the drop references it.

**Closed by.** Branch `cron-log-retention-oi199-oi471`: migration 172 (`DROP FUNCTION IF EXISTS public.cron_call_log_cleanup_7d();`, no CASCADE), applied live 2026-11-06 20:47 IST in the same request as the OI-199 fix after the founder's explicit go. Pre-apply read: no dependent, no `cron.job` or function body naming it, one overload, 97 rows older than 7 days still in the table (so it had not run). The orphan's live body and ACL stay recoverable from rollback block 2 of the migration (not advised).

## OI-468 — Three unit-test CI failures returned an impossible subprocess exit status (254, 1668163832, 1752491432) that passed on re-run: find the cause or add stderr capture

- **Status**: CLOSED · 2026-11-06 · branch `oi468-spawn-status` · diagnose `b7e2d9` · the commit carrying `closes-oi:` for this entry
- **Blocked on**: — (resolved)
- **Verified**: never
- **Identified**: 2026-11-04 · filed via mint_oi.sh from branch `ci-flake-exit-garbage-oi`

**What.** Three unit-test failures on GitHub CI, each a spawned child process whose exit status is not a valid one, each green on `gh run rerun --failed`, none reproducible locally, none ever with its stderr printed: (1) 2026-10-04, `sot` gate test, exit 254 (memory `reference_ci_flake_sot_gate_subprocess_exit254_2026_10_04.md`); (2) 2026-10-25, main run `40178030547` (docs-only PR), `oi_numbering_gate_e2e_test` fixture `git push` returned 1668163832 (0x636e28f8) with empty output; (3) 2026-11-04, PR #212 run `41889308206`, shard 4/4, `test/scripts/token_path_resolver_test.dart` ("VPS shape: linked worktree has nothing, primary has BOTH") failed at `_repoWithLinkedWorktree` (line 98) with exit {1752491432} (0x6874e5a8) while the shard was also running the heavy injury sweeps, stdout and stderr empty. The PR changed only plan-engine code and docs, so no code path of it reaches that test. Three instances of "impossible exit status in a loaded shard" is the threshold the memory note set for filing this.

**Done when.** The cause is MEASURED (not guessed): either the runner's process handling under load is shown to return a corrupt status, or the harness reads a status it should not; or every spawn helper in the fixtures prints stdout, stderr and the status on a non-zero result (the token-path fixture already does, and still showed nothing) and retries a status outside 0..255 once with a recorded note. Blast radius: `feature` (test infrastructure).

**Closed (2026-11-06, branch `oi468-spawn-status`, diagnose `b7e2d9`, plan `docs/plans/2026-11-06-oi468-spawn-status.md`).** Claim, by Done-when branch. Branch 1 (cause measured) for sighting 1 (the 2026-10-04 sot test): `dart run` rewrites `<cwd>/.dart_tool/native_assets.yaml` in place and every dart child reads `<script's package>/.dart_tool/native_assets.yaml` while it starts; a reader inside another `dart run`'s 0.3 ms empty-file window exits 254 before `main`. That sighting is a reader-only victim (its working directory was a temp repo, its script in the repo): the mechanism predicts its empty stdout, but its stderr was never printed, so it is attributed, not confirmed. Branch 2 for the three result-returning helpers in `test/helpers/spawn.dart` (`runSpawn`, `runSpawnAsync`, `runSpawnWithInput`): every attempt is reported whole, a status above 255 or below -255 (off Windows) is retried once with a printed `[spawn-retry]` note carrying the failed attempt's exit, time, stdout and stderr, and the measured 254 signature is retried at most twice for a dart child. Carve-outs: `startSpawn` callers, `sh -c` wrapper children and nested spawns are not retried. Sightings 2 and 3 (the impossible statuses from quiet `git`): cause NOT established (the VM's wait path; source not available here; both values are multiples of 8, a hypothesis); the retry cures an idempotent child (`git push`) and only diagnoses a non-idempotent one (`git worktree add` fails a second time with "already exists"). Reopen when: a `[spawn-retry]` lost-status line appears in two different CI runs (job logs are kept about 90 days: `gh api repos/<owner>/<repo>/actions/jobs/<id>/logs | grep '\[spawn-retry\]'`), or an impossible status the retry did not cure, or a 254 WITHOUT the signature text on any spawn. The same race in the git hooks is OI-482.

## OI-311 — A spawned `dart run` exited 254 in CI with no stderr in the log (run 37203140849, 2026-10-04; second sighting after a7f3d1): cause not established, not reproducible locally

- **Status**: CLOSED · 2026-11-06 · branch `oi468-spawn-status` · diagnose `b7e2d9` · the commit carrying `closes-oi:` for this entry
- **Blocked on**: — (resolved)
- **Verified**: 2026-10-06 - read from `docs/audit/sot-gate-test-stderr.closure.yaml` row C3 and the 2026-10-04 CI log (run 37203140849, attempt 1: `Expected: <0> Actual: <254>` from the `dart run` of `scripts/check_sot_registry_citations.dart`, then green on re-run). `dart run` exits 254 when the Dart VM cannot compile or load the script (255 = an uncaught exception); the reason is on stderr, which that test did not print. Neighbouring causes excluded by reading: `4f2a9e` (a `GIT_*` leak), `c3f8e1` (the CI environment), `c3f9a7` (a timeout). Untested hypotheses: a concurrent implicit `pub get` / `.dart_tool` rewrite, and launcher races under load.
- **Identified**: 2026-10-06 · filed via mint_oi.sh from branch `spawn-tests-env-and-stderr` (founder decision 2026-10-06, item 2: "Put the 254 on the issue board: yes"; the first sighting was `a7f3d1`, July 2026)

Five sightings so far: July 2026 (`a7f3d1`), 2026-10-04 (the run in the heading), and the three with output below, which are numbered "second", "third" and "fourth" counting from 2026-10-04 (cross-references elsewhere use those names). The cause is UNESTABLISHED. This entry exists so the board, not only a closure ledger, tracks it (answers row C4 of the `sot-gate-test-stderr` ledger).

**Second sighting, with output (2026-10-13).** PR #114 (`referral-pay-on-conversion`), CI run `38408674251`, job `Unit Tests shard 4/4` (job `115334924907`), attempt 1: ONE failure in `+2474 ~5 -1`, `test/contracts/blast_radius_sync_engine_platform_test.dart` "the real CLI agrees, and prints the MAX tier of a mixed diff", a DIFFERENT test and gate from the first sighting. The failing test prints each spawned child's exit code, stdout and stderr, and its log reads: `blast_radius_from_diff CLI on [lib/core/services/template_service.dart]  exit=0  stdout=Running build hooks...Running build hooks...Blast-radius: account` and, immediately after, `blast_radius_from_diff CLI on [lib/core/services/sync_queue.dart]  exit=254  stdout=Running build hooks...Running build hooks...  stderr=File not formatted as yaml: .`. The re-run of the failed shard passed; the same file passed in the author's local full suite and in `main`'s last run. What it shows and does not show: the 254 comes with a one-line stderr (`File not formatted as yaml: .`) printed after `Running build hooks...`, which is the Dart tool's start-up step, so the failure is in `dart run` before or around loading the script, not in an assertion; an uncaught exception inside the script would exit 255, not 254. The message string was searched for in the Dart SDK tree (`3.41.4`) and the pub cache and not found in any text file, so its origin is NOT located. The diff under test (referral migration 159, docs, backups) touches no blast-radius script or registry file, so the failure is not caused by it. Hypotheses still untested: a concurrent implicit package resolution or `.dart_tool` rewrite by another test's spawn in the same checkout, and a launcher race under load.

**Third sighting, with the same output (2026-10-17).** `main` push CI run for merge `45250e91` (PR #122, a docs-only change), job `Unit Tests shard 2/4`, attempt 1: ONE failure, `test/contracts/blast_radius_content_rule_wired_all_scripts_test.dart` "registry tiering - a change to the reviewer is not exempt: the real classifier agrees: promoted set is platform, control is not": the CONTROL spawn `blast_radius_from_diff` on `[docs/diagnoses/x.md]` exited 254 with `stderr=File not formatted as yaml: .`, the same line as the second sighting. The re-run of the failed jobs passed. Same classifier script as the earlier sighting with output, in a different test file, which is consistent with the failure being in the script's registry or yaml loading rather than in any one test; the origin of the message is still not located and the failure is still not reproduced locally.

**Fourth sighting, with the same output (2026-10-19).** PR #128 (`active-workout-log-exercise`), CI run `39302147119` on head `c83d3d5`, job `Unit Tests shard 4/4` (job `118229813964`), attempt 1: ONE failure in `+2512 ~1 -1`, `test/contracts/blast_radius_sync_engine_platform_test.dart` "the real CLI agrees, and prints the MAX tier of a mixed diff" (the same test as the second sighting). The three single-path spawns exited 0 with the expected tiers; the fourth, on the mixed diff `[lib/features/home/screens/home_screen.dart, lib/core/services/backend_probe.dart, lib/core/services/template_service.dart]`, exited 254 with `stderr=File not formatted as yaml: .`. The diff under test touched no blast-radius script, registry, test or `pubspec.yaml`. The session could not re-run the job (`rerun-failed-jobs` returned 403 to the integration); the next push of the same branch (`1827a72`, run `39369437254`) was green in all four shards. One new fact for the next investigation: `scripts/ci_test_partition.dart` deals whole files round-robin, and both CLI-spawning blast-radius files (`blast_radius_data_deleting_paths_catastrophic_test.dart`, `blast_radius_sync_engine_platform_test.dart`) are adjacent in the sorted list, so they share a shard on `main` (3/4 at `53f327b`) and on this branch (4/4); in this log the sibling file's same-named CLI test was running at the same moment the failing spawn ran, which fits the untested concurrent-`dart run` hypothesis without proving it.

**Fifth sighting, with the same output (2026-11-06).** PR #224 (`oi454-quads`, the OI-454 Quads floor), CI run `42201692989` on head `948f06a9` (a sync merge of `origin/main` into the branch), job `Unit Tests shard 1/4` (job `127838267652`), attempt 1: ONE failure in `+3627 -1`, `test/contracts/blast_radius_data_deleting_paths_catastrophic_test.dart` "the real CLI agrees, and prints the MAX tier of a mixed diff" (the data-deleting twin of the second and fourth sightings' test). The first two spawns exited 0 with the expected tiers (`user_owned_buckets.ts` platform, `rolling-context/index.ts` catastrophic); the third, on `supabase/functions/_shared/purge_user_storage.ts`, exited 254 with `stdout=Running build hooks...Running build hooks...` and `stderr=File not formatted as yaml: .`, so the test's own message was `no tier printed for [supabase/functions/_shared/purge_user_storage.ts]`. The same shard, same file and same three paths passed on the previous head of this branch (`775be7da`, run `42195588267`, all four shards green), and the only difference between the two heads is the merge of `origin/main` (PR #223, OI-358: train, ai_coach and core/utils files). Neither head's diff touches a blast-radius script, `docs/blast_radius.yaml`, `pubspec.yaml` or `scripts/`, so the failure is not caused by it. The job log shows `blast_radius_progress_map_writer_paths_test.dart` running at the same second (10:20:03Z), which keeps the untested concurrent-`dart run` hypothesis alive (that test reads the registry; it was not shown to spawn). Five sightings in 33 days, all on a spawn of `dart run scripts/blast_radius_from_diff.dart` or another `dart run` gate; the origin of the message string is still not located and the failure is still not reproduced locally (the author's full local suite on `775be7da` ran 13182 passed, 0 failed, including this file).

**Sixth sighting, with the same output (2026-11-06).** PR #227 (`cron-log-retention-oi199-oi471`, migration 172), CI run `42246629429` on head `297832c6` (a sync merge of `origin/main` into the branch made by `land_pr.sh`), job `Unit Tests shard 1/4` (job `127990434057`), attempt 1: ONE failure in `+3185 ~5 -1`, `test/contracts/blast_radius_progress_map_writer_paths_test.dart` "blast_radius.yaml — progress-map writer paths are >= account the hoist did not move the progress write into a weaker tier (Unit B / OI-84)". The spawn on `lib/shared/services/pro_phase_advance.dart` exited 0 and printed `Blast-radius: account`; the spawn on `lib/features/train/widgets/phase2_preview_card.dart` exited 254 with `stdout=Running build hooks...Running build hooks...` and `stderr=File not formatted as yaml: .`, so the test's own message was `classifier printed no tier for lib/features/train/widgets/phase2_preview_card.dart`. The same test file passes locally (5 of 5) on the same tree, and this PR's diff touches no blast-radius script, no `docs/blast_radius.yaml`, no `pubspec.yaml` and nothing under `scripts/`, so the failure is not caused by it. This is the first sighting in which the failing test is the one the fifth sighting named as the possible concurrent reader of the registry; that keeps the untested concurrent-`dart run` hypothesis alive without establishing it. Six sightings in 33 days, all on a spawn of `dart run scripts/blast_radius_from_diff.dart` or another `dart run` gate; the origin of the message string is still not located and the failure is still not reproduced locally. Handled as before: a push to the PR superseded the stale run (the workflow cancels in-progress runs of a PR branch) and the next run decides.

**Closed (2026-11-06, branch `oi468-spawn-status`, diagnose `b7e2d9`).** Cause measured for the five sightings that carry the text (2026-10-13, 10-17, 10-19 and two on 2026-11-06, the sixth arriving on `main` from PR #227 while this branch was open: it fits the measured mechanism, a writer and a reader `dart run` from the repo root in one shard, and was cut before this fix) and, by prediction, for 10-04: the race on `.dart_tool/native_assets.yaml` described in OI-468's closing note and the diagnose doc (the `File not formatted as yaml` string lives in the Dart front end's native-assets validator, found with `grep -a` in the SDK binaries; reproduced 40 of 40 under a truncating process and, with none, 1 of 265 and 1 of 554 `dart run` and 1 of 195 real gate scripts under load; the child never reaches `main`). The helper now retries that signature (a dart child, exit 254, the text on stderr) at most twice and prints a `[spawn-retry]` line, so this entry's caution "do NOT add a retry first" is superseded: the cause is known and the evidence is kept. NOT explained: the July 2026 `a7f3d1` (the plain form of a script copied into a throwaway repo; it reads nothing of the repo's file). The hook sites carry the same race and are OI-482 (platform tier). Reopen when: a 254 WITHOUT the signature text on any spawn, or a signature failure after three attempts.

## OI-117 — a SIGKILLed gate and a violated gate print the same `GATE FAIL` line (P2)

- **Status**: CLOSED · 2026-11-06 · branch `oi482-hook-dart-run-race` · diagnose `c4e2a8` · the commit carrying `closes-oi:` for this entry
- **Blocked on**: — (resolved)
- **Verified**: 2026-08-13 — observed live. The backgrounded gate invocation is
  `scripts/pre-commit.sh:315` (`if ! dart run "$GATE" >/dev/null 2>&1; then`, inside a subshell
  closed by `) &` at `:318`); bash's async job-control notice printed
  `3950 Killed  dart run "$GATE"` — note it appears despite the `>/dev/null 2>&1` redirect, because
  the notice comes from the shell's job control, not the gate. Immediately followed by
  `[pre-commit] GATE FAIL: check_adr_index_fresh.dart`, and the same for
  `check_app_version_matches_pubspec.dart`. Both gates then **PASSED when run individually**
  (exit 0; "OK: docs/adr/INDEX.md is up to date"; "OK — both at 1.0.0+38").
- **Identified**: 2026-08-13.
- **Risk class**: it spends the no-bypass discipline on evidence that does not exist. §4.4 rule 20
  and `feedback_mistake_no_verify_reflex.md` both forbid bypassing a red gate — correctly. A gate
  that reports failure when it was actually KILLED trains the reader to doubt the next real red.
- **What's wrong**: the hook branches on the gate's non-zero exit code without distinguishing a
  normal non-zero (violation found) from death by signal (128+N, e.g. 137 = SIGKILL). Under memory
  pressure the OS kills a `dart run` and the pipeline reports it as a finding.
- **Fix shape**: detect `exit >= 128` and print a distinct line. "Gate could not be RUN" is a
  different sentence from "gate FAILED", and only the second should block.
  **Amended 2026-11-06 (OI-482 plan reviews; closed with OI-482):** the line is printed for exit 129 to 192 (death by signal 1..64; a real SIGKILLed `dart run` returns 137, measured), not for every status of 128 or more: 254 and 255 are Dart's own statuses (compile error or an exhausted native-assets race, and an uncaught exception). A killed gate STILL blocks (a gate that could not run is not a pass), so "only the second should block" is NOT adopted. The loop also keeps each gate's output and exit status and prints a failing gate's. Third instance in three
  days of the bad-news-vs-no-news class (`d4f9b2`, `a7e3c1`, `c3f9a7`).
- **Blast-radius estimate**: `platform` (`scripts/pre-commit.sh` is pinned).

**Closed (2026-11-06, branch `oi482-hook-dart-run-race`, diagnose `c4e2a8`, with OI-482).** The pre-commit gate loop now keeps each gate's output in a temp dir (a second `mktemp -d`, never the marker dir) and its exit status in `<gate>.rc`, and `_gate_diag || true` prints, BEFORE the `GATE FAIL` lines: the output of the FIRST 8 failing gates in name order (all of it up to 60 lines, else the first 20 and the last 30, each line cut at 2000 characters; a later failing gate gets a one-line `output not printed` and still its status), `--- <gate> exited N ---`, and for N in **129..192** (death by signal N-128; a real SIGKILLed `dart run` returns 137, measured) the sentence "was KILLED by signal N (from outside: memory pressure, a timeout or an interrupt?): the gate could NOT BE RUN, it did not find a violation. Re-run it alone before suspecting the change." A gate that exited 254 gets its own sentence (the Dart front end could not load it, or the native-assets race outlived the retries). 254 and 255 are Dart's own statuses, not signals, so the killed range stops at 192. **DEVIATION from this entry's text, deliberate:** the text asked that only the second sentence block. That is NOT adopted: a gate that could not run is not a pass, so a killed gate STILL BLOCKS the commit; the loop explains it instead. Proof: `test/scripts/hooks_dart_run_retry_e2e_test.dart` (attribution of two failing gates, head 20 + tail 30, statuses 127/128/129/137/192/193/254/255 at the boundaries, order, both temp dirs empty on the pass and the fail path, an unreadable output that must not change the verdict) plus the mutation table in the diagnose doc.

## OI-482 — The same dart run native-assets race hits every git-hook dart run site: the parallel pre-commit gate loop fails a different gate under load with its output discarded (six at once on 2026-11-06), and prepare-commit-msg can silently drop the Blast-radius line

- **Status**: CLOSED · 2026-11-06 · branch `oi482-hook-dart-run-race` · diagnose `c4e2a8` · the commit carrying `closes-oi:` for this entry
- **Blocked on**: — (resolved)
- **Verified**: 2026-11-06 - the mechanism and its reproduction are measured in the OI-468 diagnose doc (`b7e2d9`): 1 failure in 195 `dart run` of real gate scripts in this worktree under load, no adversary, identical stderr; the pre-commit loop's own failures are NOT reproduced here (item 5 of the quirks note is the only record, with output discarded).
- **Identified**: 2026-11-06 · filed via mint_oi.sh from branch `oi468-spawn-status`

**What happens.** OI-468 / OI-311 explained the exit-254 test flake: `dart run` rewrites `<cwd package>/.dart_tool/native_assets.yaml` in place (truncate, then write, with the file empty for about 0.3 ms) and every dart child reads `<script's package>/.dart_tool/native_assets.yaml` while it starts; a reader that opens it inside another `dart run`'s window exits 254 with `File not formatted as yaml: .` before `main` runs (diagnose `docs/diagnoses/2026-11-06-spawn-status-native-assets-race-b7e2d9.md`, reproduced 1 of 195 real gate scripts under load with no adversary). That batch contained it in the TEST spawn helper only. The git hooks run the same command in the same package with nothing to contain it: `scripts/pre-commit.sh:392` runs `"$DART_BIN" run "$GATE" >/dev/null 2>&1` for every gate in parallel (`PRE_COMMIT_GATE_JOBS`, default 4, `:344`), cwd the repo root, so each gate is a writer AND a victim, and the loop throws the failure text away. The memory note `reference_vps_quirks.md` item 5 records the symptom: 2026-09-29 and 2026-11-05 a DIFFERENT gate failed each run (green alone, green with `PRE_COMMIT_GATE_JOBS=1`), and 2026-11-06 SIX gates failed at once at load about 10 (`check_ai_tool_dispatcher_coverage`, `check_analyze_narrower_than_lib_in_tooling`, `check_doc_internal_consistency`, `check_edge_function_auth_pattern`, `check_equipment_audit`, `check_gate_scripts_wired`), each green alone; the mechanism there is written as "INFERRED, not proven", and a writer descheduled inside its empty-file window fails every concurrent reader at once, which fits "six at once". The whole class is every hook `dart run`: `pre-commit.sh` 192, 220, 236, 246, 270, 280, 298, 315, 326, 392, 432, 441, 456; `commit-msg.sh` 74, 108, 110; `prepare-commit-msg.sh` 55 (stderr to `/dev/null` and an empty tier exits 0, so a lost race silently drops the `Blast-radius:` line); `pre-push.sh` 135, 226 (an empty tier fails safe into the full suite); `pre-merge-commit.sh` 182, 195, 227; plus the harness hooks in `.claude/settings.json` (`dart run` per prompt and tool call, which also write the file while a suite runs in the same checkout). **Scope narrowed 2026-11-06 (plan review round 1):** the harness hooks and the dart launchers moved to OI-483 (a different failure shape: exit 2 blocks the tool call, backgrounded PIDs, `exec`); this OI covers the five git hooks and the gate loop.

**Done when (amended 2026-11-06 by the plan reviews, `docs/plans/2026-11-06-oi482-hook-dart-run-race.md`).** The 22 `"$DART_BIN" run` sites of the FIVE git hooks retry the race and no longer lose it silently (a shell function `_dart_run_retrying` in `scripts/_dart_bin.sh`, set as `DART_BIN` by `use_dart_race_retry`; at most TWICE, the test helper's budget, not once; the retry is silent at the four sites that discard stderr); the pre-commit gate loop prints a failing gate's output, its retry notes and a distinct line for a KILLED gate (also closes OI-117); a behavioural test proves the retry with the REAL SDK (an empty `native_assets.yaml` gives the real 254; a heal-after-failure shim), not a timing test against a truncating process; the kill switch `AVYA_DART_RUN_RETRY=0` restores today's call; the harness hooks and the launchers moved to OI-483. Blast radius `platform`, own plan, two review rounds, plan-review record, B-pass. Operational step AFTER the merge, NOT part of this Done-when (the installer refuses a tree behind `origin/main`): re-install the hook copies from the primary (`sh scripts/setup-hooks.sh`). Not in scope: the test spawn helper (done in OI-468).

**Closed (2026-11-06, branch `oi482-hook-dart-run-race`, diagnose `c4e2a8`, plan `docs/plans/2026-11-06-oi482-hook-dart-run-race.md`, three plan-review rounds).** The 22 `"$DART_BIN" run` sites of the five git hooks retry the race: `scripts/_dart_bin.sh` gained `_dart_run_retrying` (re-runs a `run` that exits 254 with `File not formatted as yaml` on stderr, at most twice, one second apart, one `[dart-run-retry]` note per retry, stdout and stdin untouched, the child's exact status otherwise) and `use_dart_race_retry` (sets `DART_BIN` to the function's name; kill switch `AVYA_DART_RUN_RETRY=0`), and each hook calls it through one guarded line after its `DART_BIN=` assignment; the call sites did not change. The pre-commit loop prints a failing gate's output, every retry note and the killed/254 sentences (OI-117 closed with it). Proven with the REAL SDK (an empty `native_assets.yaml` in a zero-dependency package gives the real 254 + signature through `dart bin/x.dart` and `dart run <abs>`; a shim that heals the file after the first real failure; the kill-switch twin) and against the five real hooks with a stub dart (each hook with a switch-off twin and an installed-copy matrix of old and new copies). **Stated limits (the claim is NOT wider):** (1) the retry is SILENT at the four sites that discard stderr (`prepare-commit-msg.sh` tier extraction, `pre-commit.sh` tier extraction, `pre-push.sh` tier extraction, `commit-msg.sh` quiet diagnose pre-check), pinned as a closed inventory; (2) stderr is delivered when the child's stderr closes, not live; (3) NOT established that the historical "different gate each run" pre-commit failures were this race (their output was discarded; the loop now keeps it, so the next occurrence carries its text); (4) Windows and macOS are not measured (`AVYA_DART_RUN_RETRY=0` gives the A/B; the founder's clone check is `blocked_on_user` in the closure ledger); (5) the harness hooks, the dart launchers and the plain-form Dart scripts are OI-483. **Operational step after the merge, not part of the claim:** re-install the hook copies from the primary (`sh scripts/setup-hooks.sh`, on a tree equal to `origin/main`); until then an old copy runs the real dart exactly as before (tested: the old-copy-on-new-tree cell). Reopen when: a `[dart-run-retry]` note is followed by a failure (the budget of 2 is too small), or a gate fails in the loop with retained output that lacks the signature (another cause).

## OI-483 — The harness hooks in .claude/settings.json (9 dart run commands) and the dart launchers (land_pr.sh, sync_with_main.sh, safe_pr_merge.sh, safe_merge.sh) have no containment for the dart run native-assets race (split from OI-482)

- **Status**: CLOSED · 2026-11-07 · branch `oi483-harness-dart-race` · diagnose `e4c1b7` · the commit carrying `closes-oi:` for this entry
- **Blocked on**: — (resolved; it was OI-482, merged as PR #229 on 2026-11-07, which added `_dart_run_retrying`)
- **Verified**: 2026-11-06 - read from the OI-482 plan reviews (round 1, two fresh readers): the 9 harness hook commands are `.claude/settings.json` lines 12, 20, 28, 38, 49, 58, 67, 77 and 87 (each `dart run [--verbosity=error] scripts/<hook>.dart` after a root-resolving `cd` (line 12, `check_alerts.dart`, has no `--verbosity`), bare `dart`, i.e. the Flutter wrapper); the launchers are `scripts/land_pr.sh:65` and `scripts/sync_with_main.sh:56` (plain form, child BACKGROUNDED and signalled by PID, TERM/INT/HUP forwarded), `scripts/safe_pr_merge.sh:44,46` (`exec "$DART_BIN"`), `scripts/safe_merge.sh:286,308` (resolved as `_PRE_DART`, not `DART_BIN`); and the Dart scripts that spawn dart in the plain form, which are readers: `scripts/batch_close_hook.dart:159`, `scripts/land_pr.dart:521`, `scripts/sync_with_main.dart:665`. Not reproduced for these sites; the mechanism is measured in diagnose `b7e2d9`.
- **Identified**: 2026-11-06 · filed via mint_oi.sh from branch `oi482-hook-dart-run-race`

**What is missing.** OI-482 contains the native-assets race (a `dart` child that starts while another `dart run` has `.dart_tool/native_assets.yaml` truncated exits 254 with `File not formatted as yaml: .` before `main`) at the five git hooks. It was split, by CLAUDE.md 4.12.1 (a unit whose plan reviews keep widening is too large), from the other dart consumers, which have a different failure shape and need their own plan:
- **The harness hooks** (`.claude/settings.json`, 9 commands). A lost race exits 254. The harness treats any exit other than 2 as non-blocking, so on `git_safety_hook.dart` (settings line 58) a lost race lets a raw `git commit` / `git push` through, and on the other hooks the discipline reminder, the CI reconcile or the batch-close check silently does not run. They also WRITE the file on every prompt and tool call while a test suite runs in the same checkout (the writer side of the test flake, OI-468). A hook command that exits 2 BLOCKS the tool call, so a broken edit to these commands is more dangerous than the race: the plan must run each command string for real (stub dart, a throwaway repo), parse-check the helper it calls (`sh -n`) and fall back to today's `dart run` when the helper is absent.
- **The launchers.** `land_pr.sh` and `sync_with_main.sh` run the child in the background and forward signals to its PID, `safe_pr_merge.sh` uses `exec`: a shell function or wrapper in that position changes what the PID names or fails outright (`exec` of a function). `safe_merge.sh` resolves its binary as `_PRE_DART` and uses the plain form `dart <script>` for `version_bump_range.dart`, so the retry must also recognise a first argument that is a `.dart` file.

**Done when.** Every site above runs through the retry (or has a stated reason it cannot, with a test of that reason), the harness commands are covered by a test that executes each command string, the kill switch `AVYA_DART_RUN_RETRY=0` restores today's call at each site, and the launchers keep their signal behaviour (a test sends TERM to the launcher and shows the child dies). Blast radius `platform`, tier L.

**Closed (2026-11-07, branch `oi483-harness-dart-race`, diagnose `e4c1b7`, plan `docs/plans/2026-11-07-oi483-harness-dart-race.md` v4, three plan-review rounds and a B-pass, record `docs/plan-reviews/oi483-harness-dart-race.md`).** Founder call: all sites stay here, no split. The Done-when, branch by branch. **Every site runs through the retry:** the 9 harness commands through `_dart_run_retrying` behind a PROBE subshell (not the `sh -n` this entry asked for: a helper that parses and fails at run time escaped `sh -n`, measured); `safe_merge.sh` at both calls (silent, they discard stderr); `land_pr.sh`, `sync_with_main.sh`, `safe_pr_merge.sh` through one shared `run_dart_cli`; the Dart spawns through `scripts/dart_race_retry_lib.dart`. **The list above was incomplete:** the sweep found five more spawns (`git_safety_hook.dart:217`, `check_adr_index_fresh.dart:26`, `check_gate_index_fresh.dart:34`, `check_incident_index_fresh.dart:17`, `check_two_user_cross_account.dart:27`); four are wrapped. **One stated reason, with its test:** `git_safety_hook.dart:217`, an advisory precheck, is left alone, because importing the lib would add a file to the guard's compile closure and a compile error there is a silent 254. **`land_pr.dart:521` is a victim:** dart walks UP, so the replay clone under `.git/` reads the primary's yaml; the design note that called it safe was wrong. **The harness commands are executed** by `test/scripts/claude_hooks_cwd_independent_test.dart` under dash and bash, with a helper, without one, and against a table of hostile helpers. **The kill switch** `AVYA_DART_RUN_RETRY=0` restores today's call at every site, with a twin test at each. **The launchers keep their signal behaviour:** TERM, INT and HUP tests show the child dead and no further attempt, for each launcher under both shells. Residues, in the ledger `docs/audit/oi483-harness-dart-race.closure.yaml`: three straight lost races at the guard still exit 254, by choice; the hooks remain writers; Windows Git Bash is not measured (founder check).

## OI-474 — Library Batch C2c: E230 Standing Single Leg Curl retag to bodyweight, cue rewrite, animation 0795 and its cloud change

- **Status**: CLOSED
- **Blocked on**: none
- **Verified**: 2026-11-06 (live read-back after migration 173: 925 rows, 862 active, 63 inactive; E230 reads equipment bodyweight; animation 0795 uploaded and verified, bucket 759 to 760 objects)
- **Identified**: 2026-11-05 · filed via mint_oi.sh from branch `library-batch-c2b`

Third piece of the Batch C2 split (OI-460 removals, OI-462 twins, this). Split out of C2b at plan review round 2 (CLAUDE.md §4.12.1: the unit kept surfacing new material findings). E230 Standing Single Leg Curl: library says cables, the founder's 2026-10-17 export decided bodyweight and gif 0795 shows no cable. Needs: the retag (`equipment_needed`, `equipment_tier`, and a decision on `logging_type` / `gym_availability` / `standard_swap`, which the 92 other bodyweight strength rows set differently from a cable row), cue and `pro_tip` rewrite, a re-recorded frozen-reference hash for E230, the old-rows media input moved from `retag_waits` to `entries` (rule P7), the media upload (founder go on the exact artifact), seed v20 and one cloud change (founder go), and the flag-OFF golden effect measured on its own because a hamstring row entering the bodyweight and home pools changes beginner plans.

**Done when.** E230 is bodyweight in the library, the seed and the cloud, with its animation in the bucket; the golden effect is recorded; sweeps and scorecard are green.

**Closed by.** Branch `library-batch-c2c`, PR 226: the batch commit 0577f760 (E230 retag record `scripts/data/library_e230_retag.json` applied by the importer stage, animation 0795 in the media table, seed v20, generator golden and plan-scorecard baseline re-recorded, migration 173 file and ledger entry), plus two merges of `main` (46121738, 30ed28d0). Live steps on 2026-11-06 after the founder's go on each exact artifact: the 252,438-byte animation uploaded and verified; migration 173 rehearsed in a rolled-back transaction, drift-checked 16 of 16 buckets and applied to `dedsavbjuwgarrhphgnl`. B-pass `docs/reviews/library-batch-c2c-bpass.md`; closure `docs/audit/library-batch-c2c.closure.yaml`; regression tests `test/contracts/library_e230_retag_test.dart` and `test/contracts/library_seed_v20_upgrade_behavioral_test.dart`. Cost, stated in the diagnose doc: in gym plans a loaded cable curl became an unloaded bodyweight curl logged by reps, and in 6-day build_muscle bodyweight and home plans E230 takes the Hamstrings slot a Quads-crediting lunge filled (Quads 1 to 3 sets lower in 10 cells; widened onto OI-477).

## OI-147 — remove Donkey Calf Raise: a one-row deletion that touches the cloud seed, a live apply, and the frozen generator baseline (P2)

- **Status**: CLOSED · 2026-11-10 · branch `generator-step1-s1b3` · diagnose `c3e8f1` · the commit carrying `closes-oi:` for this entry
- **Blocked on**: — (resolved; the generator question was answered by G1373 Bodyweight Standing Calf Raise, added in Batch C1, and the live apply had the founder go on 2026-11-10)
- **Verified**: 2026-08-29 — every claim below re-derived from the named file in this worktree.

**Founder decision (brainstorm, exercise-plates):** Donkey Calf Raise is *"not feasible generally"*
and should leave the library. It carries no drawing, so it was originally bundled into the
exercise-plates batch, which is where its real cost surfaced.

**Split out of `exercise-plates` on 2026-08-29** after review round 2 returned `not converged`:
three of that round's five blockers came from this one row removal and none of them from the
plates feature. Removing it from that batch dissolved all three. This is a separable unit with its
own blast radius, not a deferral — the plates work never touched any of these surfaces.

**What a one-row deletion actually requires:**

| # | Surface | Why it fires | Evidence |
|---|---|---|---|
| 1 | `test/contracts/exercise_library_schema_contract_test.dart:84-85` | asserts `rows.length == 292` and `ids.toSet().length == 292` | read 2026-08-29; the file has **five** tests, not four |
| 2 | `test/contracts/exercise_library_cloud_seeded_test.dart` | asserts the newest seed migration's tuple count equals the bundled JSON row count | `125_reseed_exercise_library.sql` = **292** tuples, JSON = **292** rows. 291 turns it red |
| 3 | `supabase/migrations/` | that test's own guidance is that a library change **mints the NEXT seed migration** rather than rewriting one | re-mint via `scripts/seed_exercise_library.js` |
| 4 | `backups/applied_migrations.json` | §4.5 — a migration apply pairs with a ledger update in the same commit | |
| 5 | **live prod apply** | §4.3 — needs its own explicit founder go, separate from plan approval | |
| 6 | `test/plan_generator/baseline/baseline_plans.md:235` | the frozen baseline shows the generator **picking this row**: `\| Calves/knee_dominant \| Donkey Calf Raise \| attempt2DropSubFocus \| Calves \| bodyweight \|` | |
| 7 | `test/plan_generator/scorecard_gate_test.dart` | 606-persona matrix with a hard fallback ceiling | |

**⚠ The generator question, which must be answered BEFORE the row goes:**

Donkey Calf Raise is the **only bodyweight-tier calf isolation row in the library**. Verified by
scanning all 292 rows for a calf `primary_muscles` entry:

| row | tiers |
|---|---|
| **Donkey Calf Raise** | `bodyweight`, `home_dumbbells`, `basic_gym`, `full_gym` |
| Standing Calf Raise | `basic_gym`, `full_gym` — **not bodyweight** |
| Seated Calf Raise | `full_gym` only |
| Dumbbell Calf Raise | `home_dumbbells`+ — **not bodyweight** |

The remaining bodyweight `knee_dominant` rows (Baithak, Jump Squat, Broad Jump) are `calisthenics`,
not `isolation`. So removing this row leaves a bodyweight user with **no calf isolation option at
all**, and the `Calves/knee_dominant` slot — already resolving at `attempt2DropSubFocus` — falls
through to `attempt3DropTypeAndTarget`, which the baseline itself flags `⚠`.

`fallback_by_tier.bodyweight` is already 1630 of a 2862 ceiling. One extra fallback pick makes
2863 > 2862 and the suite goes red on `main`.

**This is a prediction from mechanism and citation, NOT a measurement** — the 606-persona matrix
has not been run against a 291-row library. Run it first:
`flutter test test/plan_generator/scorecard_gate_test.dart` against the post-removal JSON.

**Three ways it can end, all terminal:**
1. The matrix does not move → remove the row, fix surfaces 1–5, done.
2. The matrix moves → **add a replacement bodyweight calf isolation row in the same batch**
   (the honest fix — the founder's objection is to this exercise, not to training calves), then
   remove.
3. Re-baseline with the attribution written into the comment, following the precedent at
   `scorecard_gate_test.dart:114-141`. Weakest option; only if 1 and 2 both fail.

**Until then** the row stays in the library and simply shows a monogram in the plates feature
(127 monogram rows instead of 126). Nothing about plates depends on its removal.

**Closed (2026-11-10, branch `generator-step1-s1b3`, Library Batch S1b-3, diagnose `c3e8f1`, plan `docs/plans/2026-11-10-library-batch-s1b3-retire-donkey-calf-raise.md` v5, five plan-review rounds and a B-pass `docs/reviews/generator-step1-s1b3-bpass.md`, record `docs/plan-reviews/generator-step1-s1b3.md`).** The generator question this entry left open was answered before this batch: Batch C1 added G1373 Bodyweight Standing Calf Raise (same muscle, pattern, tiers and levels), so the bodyweight Calves slot keeps a calf isolation row (ending 2 without a new row). E053 is merged into G1373 through a record-driven importer merge stage (`scripts/data/library_s1b3_merges.json`): G1373 gains `merged_ids [E053]` and `name_aliases [Donkey Calf Raise]`, so a saved plan or template naming it resolves to G1373. The media table drops its row and file entry with the bundled still (builder `--drop-unmapped`); seed v24 prunes E053 from every install; migration 175 deactivated it in the cloud with G1373's cues and set the alias, applied live 2026-11-10 after the founder go (934 / 870 / 64, md5 `3170849a…`, equal to the local rehearsal; inline rollback restores E053's own cues from 174). The frozen generator golden was re-recorded with every changed key attributed: 76 of 999 (51 bodyweight, 16 home_dumbbells, 9 injury), both counterfactuals (E053 restored; alias removed) 0. Found in the build and fixed: the injury builder's original-sibling pool shrank by E053 (now a frozen original). Regression tests: `test/contracts/library_seed_v24_upgrade_behavioral_test.dart`, the merge-stage group in `test/scripts/library_media_importer_test.dart`, the `--drop-unmapped` group in `test/scripts/library_media_builder_test.dart`, `exercise_library_cloud_seeded_test.dart`; closure `docs/audit/library-batch-s1b3.closure.yaml`.

## OI-379 — Coach-logged workouts never add to total_workouts_done or run the rank promotion check

- **Status**: CLOSED
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-10-21 · filed via mint_oi.sh from branch `observations-a12-web`

`total_workouts_done` (rank and lifetime stats) is incremented by the Active Workout completion path, but a workout logged from the coach chat (`submitWorkoutDraft` → `WorkoutWriteService.logExercise` + `markCompleted`, or the typed `logSet` path) never increments it and never runs the rank promotion check. Invalidating `userStatsProvider` would not help: nothing writes the count. Found by the round-1 exposure review of `docs/plans/train-coach-log-refresh.md` (R1B-6b). Monotonic field: any new writer must use the only-increment guard (`lib/core/services/CLAUDE.md`, "Writer unconditionally overwrites a lifetime field").

To do: decide whether a coach-logged day counts as a completed workout (founder), then route the count and the rank check through the same writer the Active Workout uses.

**Closed (2026-11-10, branch `coach-workout-parity`, coach workout parity slice 1a, diagnose `0ebfcb`, plan `docs/plans/coach-workout-parity-1a.md` rev 4, three plan-review rounds, record `docs/plan-reviews/coach-workout-parity.md`).** Founder decisions 2026-11-10: a coach-logged day counts the same as an Active Workout day, two sessions on one day count once. One shared step, `WorkoutCompletionBookkeeping.afterCompletion` (`lib/features/train/services/workout_completion_bookkeeping.dart`), now runs for all four completion doors (Active Workout, the chat card, the all-logged backstop, the tap) after a successful `markCompleted`: the count (+1 only on the day's first completion, `WriteResult.newlyCompleted`, healed upward to the distinct completed days on record, never down), the daily and weekly streak, the streak row, badges and the rank check, with the owner captured at each door's start. Regression tests: `test/contracts/workout_completion_bookkeeping_behavioral_test.dart`, `test/contracts/coach_completion_counts_behavioral_test.dart`, the `newlyCompleted` group in `test/workout_write_service/mark_completed_test.dart` (16 mutations, each red). It merges together with slice 1b (OI-490). Follow-ons: OI-490 (1b), OI-491 (1c), OI-492 (server, incl. the rank cron's distinct-date count).

## OI-490 — Coach workout parity 1b: chat card stricter completion rule, Train Logged so far + Complete workout button, rest/terminal guards on the card and tap, plan-day name

- **Status**: CLOSED
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-11-10 · filed via mint_oi.sh from branch `coach-workout-parity`

**Problem.** Slice 1a (diagnose `0ebfcb`) makes every completion door count the workout. The chat workout card still marks the day done as soon as anything from it saves, so with counting on, one exercise logged through the card would earn a whole day's credit, permanently (the count is monotonic). The card and the completion tap also have no rest-day / moved-day / terminal-row guards, and the card names the day "Chat Workout" instead of the plan day.

**Scope (founder decisions 2026-11-10: 2, A, D).** The card marks the day only when every planned exercise is logged; otherwise the "X of Y · [Complete workout]" tile. Train's today row shows "Logged so far" and a Complete workout button (phone and web). Rest/terminal guards on the card and the tap. The plan-day name on a planned day. The tile's address uses the real rank (`completion_prompt_card.dart:88` hard-codes "Recruit", see OI-375). New card copy needs founder approval (the 2026-10-21 card copy changes).

**Merge-order constraint.** 1a and 1b merge in ONE PR (plan `docs/plans/coach-workout-parity-1a.md` §4, D4.6); the branch `coach-workout-parity` is not pushed until the 1b commit exists. Own plan, ×2 review, recorded in `docs/plan-reviews/coach-workout-parity.md`.

**Closed (2026-11-10, branch `coach-workout-parity`, coach workout parity slice 1b, diagnose `24e630`, plan `docs/plans/coach-workout-parity-1b.md` rev 4, three plan-review rounds, record `docs/plan-reviews/coach-workout-parity.md`).** One pure rule, `decideCoachDay` (`lib/features/train/services/coach_day_completion.dart`, fed the stored row), now decides every coach door: the chat card marks the day (with the plan day's name) only when every planned exercise is logged; a partial day today shows "Saved X of Y" and the tile; a past partial day stays not done; a future day is never marked; rest, moved, dropped and no-plan days are saved but never counted. The tile tap and Train's new COMPLETE WORKOUT share one tap path, `CoachDayCompletion.completeOnTap` (today only). Train shows IN PROGRESS and LOGGED SO FAR on today's partial row, a counted rest-type row as DONE, a rest day's logs as LOGGED, and a past unfinished day's logs in its sheet. The tile body is rank-neutral ("Log more exercises, or complete the workout?", founder-approved), so the hard-coded "Recruit" is gone from the tile (OI-375 stays open for the FC2 acknowledgement). Regression tests: `test/contracts/coach_day_completion_behavioral_test.dart`, `test/contracts/train_logged_so_far_behavioral_test.dart` and the reseeded `test/ai_coach/workout_log_confirm_card_saved_signal_test.dart` (41 mutations, each red; table in the diagnose doc). Merges together with slice 1a (OI-379). Follow-ons: OI-491 (1c), OI-492 (server), OI-493 (nutrition parity).

## OI-491 — Coach workout parity 1c: Active Workout opens with coach-logged exercises shown as done

- **Status**: CLOSED
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-11-10 · filed via mint_oi.sh from branch `coach-workout-parity`

**Problem.** Active Workout opens a day as if nothing were logged, even when the coach already logged some of its exercises, so the user can log the same exercise twice.

**Scope (founder decision B, 2026-11-10).** Active Workout opens with coach-logged exercises shown as done, with no double entry. Own plan, reviews and PR after 1a+1b (OI-490).

**Closed (2026-11-11, branch `coach-workout-parity-1c`, coach workout parity slice 1c, plan `docs/plans/coach-workout-parity-1c.md` rev 7, six plan-review rounds, record `docs/plan-reviews/coach-workout-parity-1c.md`, B-pass `docs/reviews/coach-workout-parity-1c-bpass.md`).** `startWorkout` takes one name-keyed snapshot of the exercises the coach logged in chat for the session date (`ActiveWorkoutData.loggedInChat`, `lib/features/train/services/chat_logged_exercises.dart`); such an exercise opens DONE with LOGGED IN CHAT and the coach's chips. RE-OPEN adds rows after the coach's sets and only the new rows save, appended to the coach's `exlog_` row; KEEP AS LOGGED undoes a re-open while nothing is checked. A sticky Hive-local `coach_logged` marker survives app appends, moves and key migration and is never pushed. Header and FINISH counts include the coach's sets; three FINISH blocked lines (founder copy). Tests: `test/contracts/active_workout_logged_in_chat_behavioral_test.dart`, `test/features/train/log_exercise/log_exercise_card_logged_in_chat_test.dart`, `test/sync/exlog_coach_logged_push_behavioral_test.dart`; 82 mutants red. Device check: with the Landing 1 check (L1-13), after a founder-started build.

## OI-492 — Coach workout parity 2 (server): I'm done re-shows the X of Y tile, evening partial-day reminder, rank cron counts distinct completed days

- **Status**: CLOSED
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-11-10 · filed via mint_oi.sh from branch `coach-workout-parity`

**Scope (founder decisions C, E, 3; 2026-11-10).**
- Saying "I'm done" to the coach re-shows the "X of Y · [Complete workout]" tile; voice alone never completes.
- The evening reminder on a partial day says "1 exercise left, finish and tap Complete", counted from `user_progress.plan_json` + `workout_log_exercises`, with a fallback line when it cannot count.
- The rank cron (`evaluate-rank-promotions`) counts distinct completed DATES, as the client now does (`WorkoutReadService.completedWorkoutDayCount`, diagnose `0ebfcb`), so two sessions on one day count once on the server too.

Each Edge Function deploy needs its own founder go (§4.3).

**Closed (2026-11-11, branches `coach-workout-parity-server` (S0-S2, PR #241, merge `72862b2f`, diagnoses `f9bf1c` and `c97729`, all six Edge Functions deployed from main with the founder's go) and `coach-workout-parity-tile` (S3), plan `docs/plans/coach-workout-parity-2-server.md` rev 13, record `docs/plan-reviews/coach-workout-parity-tile.md` (seven rounds)).** C: the FREE tool `requestCompletionTile` (capability `request_completion_tile`) re-shows the app's own tile through an auto-run intent; the client writes it only for a part-logged IST today and never completes (ADR-0012 amendment). The tile's `created_at` is UTC (diagnose `f3d704`). E and 3 landed in #241. Open after the merge: the `ai-proxy` deploy of S3 (its own founder go), and the device check after the next build.

## OI-489 — Core-list pool ON: four advanced bodyweight 30-min 3-day plans hold a zero-set muscle their live twin does not

- **Status**: CLOSED · 2026-11-12 · branch `generator-step1-1bf` · Unit 1B-F · diagnose `39eb2a` · the commit carrying `closes-oi:` for this entry
- **Blocked on**: — (resolved by Unit 1B-F)
- **Verified**: never
- **Identified**: 2026-11-10 · filed via mint_oi.sh from branch `generator-step1-1b`

**What happens.** With the core-list pool ON (`enable_core_list_pool`, ship-dark, default OFF, so no tester sees it), the 2,304-plan audit (`test/plan_generator/plan_audit/plan_audit_dump_test.dart`) shows four plans with a muscle at 0 sets that their live (OFF) twin does not have. All four were present on main cc8286ad before Unit 1B-Q; 1B-Q removed the Quads half of the first two.
- `build_muscle|3|advanced|bodyweight|30|2` and `|3`: week 2 (variant B) has no Chest set; the B Push day seats no chest row ON.
- `lose_fat|3|advanced|bodyweight|30|1` and `general_fitness|3|advanced|bodyweight|30|1`: weeks 1 to 3 hold no Hamstrings set; the day's hip_dominant row is Single Leg Glute Bridge E291 (primary Glutes, target_focus Glutes), so the core-list `target()` filter alone cannot seat it in a Hamstrings slot. The path that leaves the Hamstrings slot empty is NOT established yet. Possibly the same class as OI-485's bodyweight weeks with no hamstring work (intermediate there, advanced here): check OI-485's mechanism first so the two are not fixed twice.

**Done when.** Each mechanism is measured (writer and reader by file:line), fixed, and the audit shows 0 ON plans with a zero-set muscle their live twin lacks; a test pins the four keys in the ON world. This is item 1B-12 of the step-1 plan (`docs/plans/2026-11-08-generator-step1-core-list.md` section 9) and an entry criterion of the 1B-1 flip ("no plan worse than its live twin"). Blast radius `platform` (plan engine), tier L.

**Closed (2026-11-12, branch `generator-step1-1bf`, Unit 1B-F, diagnose `39eb2a`, plan `docs/plans/2026-11-10-generator-1bf-flip.md` (v19 plus Ruling 5c, 18 review rounds, B-pass in `docs/plan-reviews/generator-step1-1bf.md`); closure `docs/audit/generator-step1-1bf.closure.yaml` `1B-12_OI-489`).** Read on MAJOR muscles (the parent plan's flip row), stated in the plan's section 4; the minor-muscle residue is OI-496 (d14). Corrections to the text above, measured: the Hamstrings zero was weeks 1-4 (not 1 to 3) and the Chest zero weeks 2 and 4 (not week 2 only); the first hypothesis (the Single Leg Glute Bridge `target()` filter) is superseded: the picker chose Bodyweight Good Morning, and the allocator spent every library timed hold's time before seating it (plan section 2). Fix: Ruling 5 (a hold ranked after a slot the clock alone refuses gives way when the slot brings the week a first credit; guards a-e) and Ruling 5c (the empty-day guard's forced lead gets the same scan without the first-credit condition). Final-tree audit: 0 plans with a major at 0 in weeks 1-3 where live has sets; the four keys hold Chest weeks 2 and 4 / Hamstrings weeks 1-4 at 2 sets. Tests: `test/contracts/allocator_timed_hold_eviction_behavioral_test.dart`, `test/plan_generator/oi489_timed_hold_real_engine_test.dart`.

## OI-485 — Core-list pool flip blockers found by the 2,304-plan audit: Jump Squat or Lunge with Jump leads advanced home and bodyweight leg days, and bodyweight intermediate plans have weeks with no hamstring work

- **Status**: CLOSED · 2026-11-12 · branch `generator-step1-1bf` · Unit 1B-F · diagnose `39eb2a` · the commit carrying `closes-oi:` for this entry
- **Blocked on**: — (resolved by Unit 1B-F)
- **Verified**: 2026-11-08 — same 2,304-plan audit as OI-484, core-list run (`enable_core_list_pool` ON), library of 862 rows.
- **Identified**: 2026-11-08 · filed via mint_oi.sh from branch `generator-step1-core-list`

**What happens.** Two data gaps in the core lists, plus one ordering gap. (1) For an advanced home_dumbbells or bodyweight user the only knee_dominant rows core at `advanced` that they can perform are E193 Jump Squat (`discipline: plyometric`, `high_impact: true`), G3582 Lunge with Jump (same) and a calf raise. Goblet Squat, Dumbbell Squat, Dumbbell Lunge and Dumbbell Rear Lunge are core at beginner and intermediate only, and Pistol Squat, Skater Squat and Dumbbell Single Leg Squat are on no list, and a lower level's core row never fills (D6). So Jump Squat leads 573 week-1 days of advanced home and bodyweight plans, and with Lunge with Jump fills 1,273 week-1 rows; the same rows are why days that open with a non-compound rose from 4 (live) to 310 (Jump Squat is typed `calisthenics`, not `compound`). (2) For a bodyweight user the only hamstring rows on a core list are E253 Bodyweight Good Morning, N11 Backpack Romanian Deadlift and E292 Sliding Leg Curl, all `core_levels: [beginner]`, so intermediate and advanced bodyweight plans have weeks with no hamstring set: weeks with 0 sets for a major muscle rose from 84 plans live to 309 under the core list, mostly Hamstrings in 3-day lose_fat / general_fitness and 4-day strength bodyweight plans. (3) `rankedPool` has no key that ranks a high-impact row below a strength row in a strength slot.

**Done when.** The core lists carry non-plyometric knee_dominant rows for advanced home and bodyweight users and hamstring rows for intermediate and advanced bodyweight users (row choice approved by the founder), a high-impact row ranks below a strength row in a strength slot, and the re-run audit shows no plyometric lead lift, no zero-hamstring week and no isolation-first day caused by these rows. Together with OI-436 these are the flip blockers of `enable_core_list_pool`. Planned in step 1 of the generator overhaul. Blast radius: `platform` (plan_engine), tier L.

**Step 1A (2026-11-08, branch `generator-step1-core-list`, diagnose 44d40a; pool still OFF).** Code half done: a jump row leaves a mixed pool (R2, a partition, because `_preferNovel` walks past an ordering key), the gym Glutes hinge prefers a glute-first row (R5: E047 Hip Thrust over E021 Deadlift / E045 Romanian Deadlift), and the top-up under the pool prefers core rows at the user's level or easier (R4; the gate's retired top-up additions E261 / E271 are gone). The data half (R1: non-plyometric advanced home / bodyweight squats, bodyweight hinges above beginner) waits on the founder's signature of the R1 level table, so the re-run audit still shows 1,273 week-1 jump rows (573 leads) and 310 isolation-first plans: those pools are jump-only until R1 lands. Plans with a zero-set week their live twin does not have: 246 (Hamstrings 322 muscle-weeks, all bodyweight: R1; Quads 122, all week 2 of gym and home_dumbbells plans: the variant-B leg day seats no quad slot, OI-475; Chest 5, bodyweight / home_dumbbells advanced: R7 and OI-475).

**Closed (2026-11-12, branch `generator-step1-1bf`, Unit 1B-F, diagnose `39eb2a`, plan `docs/plans/2026-11-10-generator-1bf-flip.md` (v19 plus Ruling 5c, 18 review rounds, B-pass in `docs/plan-reviews/generator-step1-1bf.md`); closure entries `OI-485_1` to `OI-485_3`).** (1) Jump rows: the final-tree audit holds 0 jump rows in week 1 (0 leads) for uninjured users (step 1A's R2 partition and S1a's levels); for hip-injured users the 14 lower-body jump rows gain `hip` (Ruling 12, founder d19, seed v25), and the CI hard test and the floor sweep assert 0 jump rows for every hip-injured run. (2) 0 plans with a week of 0 Hamstrings sets (main ON 2). (3) `iso_first`: the 12 strength 4-day advanced bodyweight Squat Days were an audit artefact (the classifier read E143 Skater Squat's library type, `calisthenics`, where the built type is `compound`); the audit now records and reads the built type: 12 -> 0.

## OI-436 — B1 core-list flip criteria still unmet after Batch C1: emergencyAnyLevel in 2 golden personas and 58 of 576 multi-injury runs, refilled in 34 of 576

- **Status**: CLOSED · 2026-11-12 · branch `generator-step1-1bf` · Unit 1B-F · the commit carrying `closes-oi:` for this entry
- **Blocked on**: — (resolved by Unit 1B-F)
- **Verified**: 2026-10-26 - by running `WRITE_CORE_LIST_REPORT=1 TZ=Asia/Kolkata flutter test test/plan_generator/core_list_pool_gate_test.dart` on the Batch C1 tree (914 rows), compared with the report committed at `HEAD` (285 rows): the golden-persona `emergencyAnyLevel` personas are the same 2 (`injury|shoulder|bodyweight|build_muscle|4d|intermediate|p1` and `p2`); the multi-injury sweep (576 runs, every pair of knee / shoulder / lower_back / wrist) went from `emergencyAnyLevel` in 74 runs to 58 and stayed at `refilled` in 34; the retired rows in the built lists of that sweep went from E261, E234 to E144, E261, E254, E294, E271, E234; skill and olympic rows: none in either. The hard zeros of the gate (998 personas, the file's 12 tests: four tiers plus the extra group, R9, five classifyBuilt cases and the report) pass.
- **Identified**: 2026-10-26 · filed via mint_oi.sh from branch `library-batch-c`

**What.** The `enable_core_list_pool` entry in `docs/ship_dark_pending_review.yaml` lists the flip criteria: `emergencyAnyLevel` 0 after Batch C, and `refilled` 0 with no retired or skill / olympic id in the BUILT lists over the multi-injury sweep too. The plan of Batch C1 (R6 and Task 5.5) says that if `emergencyAnyLevel` stays above 0, C1 ships anyway and the gap is filed with a `reopen_when`. It stays above 0, so this is that entry. The 629 new rows moved the sweep's `emergencyAnyLevel` down by 16 runs and did not touch the shoulder-injured bodyweight 4-day intermediate persona or the 34 refilled runs.

**Done when.** The flip review either adds the missing bodyweight shoulder-safe pool rows (a library batch, with the sweep re-run) or records, per remaining persona, why the emergency path is acceptable; the numbers above are re-measured on that tree and written into the flip entry. Blast radius: `feature` (ship-dark path, default OFF).

**Re-measured 2026-11-08 (generator step 1A, branch `generator-step1-core-list`, same gate command).** `emergencyAnyLevel`: the same 2 golden personas, 40 sweep runs; `refilled` 16 sweep runs; retired ids in the sweep's built lists E261 only (E271, E254, E234 gone); top-up retired additions none (R4; were E271 x4, E261 x8); skill / olympic none. Step 1A's ledger carries these as `OI-436-R6` (`upstream_blocked`, reopen at the Unit 1B plan, which owns the last-resort fallback 1B-6).

**Closed (2026-11-12, branch `generator-step1-1bf`, Unit 1B-F, plan `docs/plans/2026-11-10-generator-1bf-flip.md` (v19 plus Ruling 5c, 18 review rounds, B-pass in `docs/plan-reviews/generator-step1-1bf.md`); closure entry `OI-436`).** Read as a class with counts per block, not run by run (the wider blocks hold about a thousand runs and the round-10 extension another 1,465; the run keys are in the eight `r6_removed_runs_*` fixtures): an injured bodyweight user whose slot has no core row at their level takes a core row of any level. `refilled` has no subject (the R6 refill is deleted); the regenerated gate report (2026-11-12): `emergencyAnyLevel` 0 golden personas, 16 of the 576 multi-injury runs (reported, not gated), retired and skill / olympic picks in the built lists none. Counts per block: plan section 4.

## OI-494 — Food search log passes istNow() into logMeal, which applies istDateStr again (IST double shift, nutrition_provider.dart:1056)

- **Status**: CLOSED
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-11-10 · filed via mint_oi.sh from branch `coach-workout-parity`

**Problem.** The food-search log (`lib/features/nutrition/providers/nutrition_provider.dart:1056`) passes `istNow()` as `date` into `NutritionWriteService.logMeal`, which applies `istDateStr` (UTC + 5:30) again: an already-shifted instant is shifted twice, so a meal logged late in the IST evening can land on the next day's key (the Test #11.1 double-shift trap). Found during the coach workout parity survey, 2026-11-10.

**To do.** Pass the wall-clock instant (`nowWall()` / `DateTime.now()`) as every other `logMeal` caller does; a behavioural test with a late-evening clock that fails before the fix. Check the other `istNow()` arguments passed into WriteServices in the same edit.

**Closed (2026-11-12, branch `oi494-food-search-date`, diagnose `4f9b2e`, plan `docs/plans/oi494-ist-double-shift.md`, record `docs/plan-reviews/oi494-food-search-date.md` (two plan-review rounds; it names the B-pass review, two seats))** The bug was wider than filed: `istNow()` is UTC-flagged, so the double shift hit every device, an IST phone included, from 18:30 IST. `FoodLogNotifier.logFood` (food search and the coach food card) passes `nowWall()`; the coach snapshot's `this_week_workouts` window and `step_history_7d` work on the wall instant with the IST weekday from `istDateOf`. The last `istNow()` uses in `lib/` (profile `updated_at`, snapshot photo `taken_at`, both a `Z` string 5:30 ahead) now write the UTC instant, and the `istNow()` doc comment says what the value is. Test: `test/contracts/ist_now_double_shift_behavioral_test.dart` (A, B, B2, C, E behavioural, under four host zones; D bans any `istNow` token in `lib/` outside `ist_date.dart`, D0 pins its scanner); 9 mutants red. One cloud row from a tester sits on the next day and was not healed (pre-launch). Device check: log a food-search meal after 18:30 IST and see it under today, after the next founder-started build.

## OI-385 — Generator: 27 library rows in slot patterns are unreachable on attempts 1-2 (exercise_type has neither compound nor isolation)

- **Status**: CLOSED · 2026-11-12 · branch `step1-oi-closeout` · the commit carrying `closes-oi:` for this entry
- **Blocked on**: — (resolved)
- **Verified**: 2026-10-23 — with the flag ON, `test/contracts/core_list_pool_behavioral_test.dart` `OI-385: a calisthenics-typed compound row is typed compound` (E264 Table Row, `["calisthenics","compound"]`, fills a bodyweight beginner compound slot typed `compound`); the ON-world gate `test/plan_generator/core_list_pool_gate_test.dart` holds 0 equipment, level and improvised-pick violations over 998 personas.
- **Identified**: 2026-10-22 · filed via mint_oi.sh from branch `library-data-repair`

**The defect.** `queryV4` matches `exercise_type` exactly against the slot's `compound` / `isolation` on attempts 1-2 (`lib/shared/repositories/exercise_repository.dart` ~:365), and every `MuscleSlot` in `split_resolver.dart` asks for one of those two. 27 rows in the 11 slot patterns carry neither: 25 are typed only `calisthenics`, 4 include `cardio`. They include E022 Pull Up, E020, E054, E055, E064, E066, E069, E071-E073, E075, E077, E101-E103, E134-E136, E143, E177, E179, E180 and E193-E197. They are reachable only through the attempt-3 pattern-only fallback. (Counted 2026-10-22; an earlier figure of 57 also included rows outside the slot patterns.)

**Done when.** Batch B's pool selects by `discipline` / core lists, and a behavioural test shows a calisthenics-typed core row filling an on-target slot.

**Closed (2026-11-12, branch `step1-oi-closeout`, after Unit 1B-F (PR #248, merge 9bbae8a6) deleted the `enable_core_list_pool` flag and the 5-attempt cascade, so the core-list pool is the only picker).** The defect lived in `queryV4`'s exact `exercise_type` match on cascade attempts 1-2; that cascade is deleted. Every slot now picks from `CoreListSelector.rankedPool` (hard filter on `slot_pattern ?? movement_pattern`, no `exercise_type` match), and the one remaining `queryV4` caller, the thin-day top-up (`exercise_selector.dart:656-666`), passes no `exerciseType`. A calisthenics-typed core row is typed by its slot (`CoreListSelector.typeFor`). Proof on main with no flag: `test/contracts/core_list_pool_behavioral_test.dart` `OI-385: a calisthenics-typed compound row is typed compound` green (run 2026-11-12, with the OI-386 / 387 / 388 cases: 6 of 6).

## OI-386 — Generator: 11 of 13 attempt-1 sub-focus strings match 0 rows (slot long_head vs data 'Long Head')

- **Status**: CLOSED · 2026-11-12 · branch `step1-oi-closeout` · the commit carrying `closes-oi:` for this entry
- **Blocked on**: — (resolved)
- **Verified**: 2026-10-23 — with the flag ON, `test/contracts/core_list_pool_behavioral_test.dart` `OI-386 unit: a Triceps (Long Head) row ranks first for Triceps / long_head` and `OI-386 real data: a Core / obliques slot picks an obliques row`; the ON-world gate `test/plan_generator/core_list_pool_gate_test.dart` holds 0 equipment, level and improvised-pick violations over 998 personas.
- **Identified**: 2026-10-22 · filed via mint_oi.sh from branch `library-data-repair`

**The defect.** Attempt 1 builds the string "<targetMuscle> (<subFocus>)" (`exercise_selector.dart:1088-1090`) from snake_case slot tokens (`long_head`, `short_head`, `lateral_head`…), while the data says "Long Head". Only "Lats (width)" (5 rows) and "Mid Back (thickness)" (16) can ever match, so 11 of 13 attempt-1 strings fall straight through to attempt 2. Humanising the tokens would make attempt 1 live and reshape many plans, which needs the generator batch's review.

**Done when.** Slot sub-focus and row `target_focus` share one vocabulary, attempt 1 matches for every sub-focus that has rows, and the scorecard pick diff is reviewed.

**Closed (2026-11-12, branch `step1-oi-closeout`, after Unit 1B-F (PR #248, merge 9bbae8a6) deleted the `enable_core_list_pool` flag and the 5-attempt cascade, so the core-list pool is the only picker).** The `"<targetMuscle> (<subFocus>)"` string match was cascade attempt 1, deleted with the cascade; the top-up passes no sub-focus. The core-list pool ranks a row whose first-listed muscle names the slot's head first (the vocabulary the rows carry, "Triceps (Long Head)"). Proof on main with no flag: `core_list_pool_behavioral_test.dart` `OI-386 unit: a Triceps (Long Head) row ranks first for Triceps / long_head` and `OI-386 real data: a Core / obliques slot picks an obliques row`, green 2026-11-12. The scorecard pick diff named in "Done when" is the flip's own record (golden re-recorded once over 1,010 personas, 2,304-plan audit, plan `docs/plans/2026-11-10-generator-1bf-flip.md`).

## OI-388 — Generator: gym plans serve bodyweight-only self-resisted curls and triceps extensions (150 of 165 full_gym and 140 of 150 basic_gym matrix plans)

- **Status**: CLOSED · 2026-11-12 · branch `step1-oi-closeout` · the commit carrying `closes-oi:` for this entry
- **Blocked on**: — (resolved)
- **Verified**: 2026-10-23 — with the flag ON, `test/contracts/core_list_pool_behavioral_test.dart` `OI-388: a full_gym beginner gets no self-resisted curl or extension` and `owned equipment turns the implement preference on`; the ON-world gate `test/plan_generator/core_list_pool_gate_test.dart` holds 0 equipment, level and improvised-pick violations over 998 personas.
- **Identified**: 2026-10-22 · filed via mint_oi.sh from branch `library-data-repair`

**The defect.** E268 Self-Resisted Bicep Curl and E270 Self-Resisted Triceps Extension (OI-89 wave 1, `equipment_needed: ["bodyweight"]`) carry `priority_tier: 1`, `is_foundational: true` and every `equipment_tier`, so they sort ahead of Barbell Curl (E031, `priority_tier: 2`) and the cable/dumbbell rows. In the matrix, 150 of 165 full_gym plans and 140 of 150 basic_gym plans hold a bodyweight-only E262+ row: Self-Resisted Bicep Curl 290 picks, Self-Resisted Triceps Extension 234, Single Leg Glute Bridge 28, Standing Single Leg Hinge 16, Prone Y Raise 1 (gym tiers). `test/plan_generator/sample_plans_output.md` shows it for build_muscle full_gym (Pull day: Self-Resisted Bicep Curl, then Barbell Curl).

**Done when.** A gym user's arm slots draw equipment rows first (bodyweight-only rows only when nothing else fits), bodyweight users with no implement keep their current picks, and a behavioural test covers both sides on the real generator. Under the core-list pool the preference is keyed on CAPABILITY, not the tier label, so home_dumbbells users (who have dumbbells) and bodyweight users who OWN an implement also leave the improvised rows wherever an implement row fits (amended 2026-10-23, Batch B1).

**Closed (2026-11-12, branch `step1-oi-closeout`, after Unit 1B-F (PR #248, merge 9bbae8a6) deleted the `enable_core_list_pool` flag and the 5-attempt cascade, so the core-list pool is the only picker).** The improvised filter (`core_list_selector.dart` step 4, `_implementPatterns` includes `elbow_flexion` / `elbow_extension`) removes E268 / E270 from an implement user's arm slot whenever the pool holds an implement row; it is keyed on capability (`needsImplementPreference`), so home_dumbbells users and bodyweight users who own an implement get it too, and bodyweight users with nothing keep their picks. Measured on main 775b99f4 (2,304-plan audit, `audit.json` sha256 9fe860fa6b700ea5..., byte-identical to the flip's final run): 0 days in weeks 1-3 of any home_dumbbells / basic_gym / full_gym plan hold Self-Resisted Bicep Curl or Self-Resisted Triceps Extension (was 150 of 165 full_gym and 140 of 150 basic_gym matrix plans). Behavioural proof: `core_list_pool_behavioral_test.dart` `OI-388: a full_gym beginner gets no self-resisted curl or extension`, green 2026-11-12.

## OI-146 — three duplicate exercise rows, two of them dead, one skewing selection (P2)

- **Status**: CLOSED · 2026-11-12 · branch `step1-oi-closeout` · the commit carrying `closes-oi:` for this entry
- **Blocked on**: — (resolved)
- **Verified**: 2026-08-29 — name-normalised (case, punctuation, word order) across all 292 rows of
  `assets/data/exercise_library.json`, then each name grepped against `lib/` for live references.

- **The three pairs**:

  | dead row | live twin | reference count in `lib/` |
  |---|---|---|
  | E167 `Cross Body Shoulder Stretch` (flexibility) | E219 `Cross-body Shoulder Stretch` (cooldown) | 0 vs **5** |
  | E168 `Doorway Chest Stretch` (flexibility) | E220 `Chest Doorway Stretch` (cooldown) | 0 vs **6** |
  | E016 `Close Grip Bench Press` | E241 `Close-Grip Bench Press` | 0 vs 0 — see below |

- **Why the first two are not symmetric**: `warmup_cooldown.dart` selects cool-downs from
  HARDCODED name lists (`_cooldownStretches`, `warmup_cooldown.dart:142-146`), not from the
  library `category`. Only the `cooldown`-category spelling is named there, so the
  `flexibility`-category twin is unreachable through that path and duplicates a row that is live.
- **Why E016/E241 is the worse one**: both are byte-identical in `category`, `logging_type`,
  `equipment_needed` and `primary_muscles`, and neither is hardcoded anywhere — so BOTH sit in the
  generator's selectable pool. That gives one exercise **double the selection probability** of
  every neighbour in its slot, silently skewing variety. This is a selection-fairness bug, not
  cosmetic.
- **What to check before deleting anything**: whether a plan already generated for a live user
  pins the dead spelling (`schedule_*` rows store the NAME), and whether
  `exlog_*` history keyed on the dead name would orphan. The exlog key is
  `exercise_name.hashCode`, so a rename is NOT free — see `lib/features/train/CLAUDE.md`
  `exercise_logs_read_path`.
- **Found by**: the founder, eyeballing the plate-assignment review — his note on
  Captain's Chair Leg Raise read "this is same as knee raise. duplicate", which prompted the audit.

### WIDENED 2026-08-29 — it is EIGHT pairs, not three

The original audit compared names to names. A second audit, run because the founder said
"there were repetitions again" for the third time, compared them **by the drawing each one
claims** — two library rows fighting over one catalogue drawing is the same duplicate, found
by a different route. That surfaced five more:

| pair | why the name audit missed it |
|---|---|
| E?? `V-Up` / `V-Ups` | plural only — normalised the same, but they are two rows |
| `Hip Abduction Machine` / `Hip Abductor Machine` | one letter |
| `Standing Quad Stretch` / `Quad Stretch` | one is a prefix of the other |
| `Battle Ropes` / `Battle Rope Wave` | different word count |
| `Overhead Tricep Cable Extension` / `Overhead Cable Extension` | one word dropped |

⚠ **The lesson for the next audit is the method, not the count.** Name-normalisation and
drawing-claim-collision find DIFFERENT duplicates, and neither is a superset of the other. Run
both. The claim-collision audit is only possible because the plates work assigns a drawing per
exercise — before that, these five were invisible to any check in the repo.

- **Related**: `docs/plans/exercise-plates-spec.md`, OI-145, and
  `memory/feedback_green_check_input_set_width.md` (the check whose input set was too narrow —
  it compared contested-vs-proposed and never looked at the confirmed tier).

**Closed (2026-11-12, branch `step1-oi-closeout`; step-1 plan R8, `docs/plans/2026-11-08-generator-step1-core-list.md`).** Already fixed by seed v12 (commit ad896b42), which merged the duplicates: re-checked on main 775b99f4, `assets/data/exercise_library.json` holds E016 `Close Grip Bench Press` (with `merged_ids ['E241']`), E219 `Cross-body Shoulder Stretch` and E220 `Chest Doorway Stretch`, and no row E241, E167 or E168. The step-1 plan recorded this as `verified_clean` (R8); the entry was left on the board by mistake and is archived here.

## OI-484 — Exercise ranking ignores the user's equipment: ties fall to library order, so Pike Push Up beats Barbell Overhead Press, Leg Press is never picked, and 1,700 of 1,728 equipped plans hold an unloaded pick where a loaded one fits

- **Status**: CLOSED · 2026-11-12 · branch `step1-oi-closeout` · the commit carrying `closes-oi:` for this entry
- **Blocked on**: — (resolved by Unit 1B-F)
- **Verified**: 2026-11-12 — 2,304-plan audit on main 775b99f4 (`plan_audit_dump_test.dart`, `audit.json` sha256 9fe860fa6b700ea5..., byte-identical to Unit 1B-F's final run).
- **Identified**: 2026-11-08 · filed via mint_oi.sh from branch `generator-step1-core-list`

**What happens.** Neither picker asks whether a candidate uses equipment the user owns. The live cascade sorts `queryV4` results by compound, `priority_tier`, `is_foundational` (`exercise_repository.dart:427-438`) and `_preferNovel` returns `pool.first` with no history (`exercise_selector.dart:1589`), so a tie falls to library row order. The core-list pool sorts by its keys a-e and then by id (`core_list_selector.dart:272-289`), so a tie falls to id order. Its improvised filter (`:254-266`) covers only five arm, shoulder and pull patterns. Measured: in the 56 four-day Strength gym plans the OHP Day's overhead slot holds Pike Push Up (E010) instead of Barbell Overhead Press (E011) in 36 live and all 56 under the core list (equal keys, E010 sorts first); Leg Press is chosen 0 times live; a full-gym advanced user sees 63 of 862 exercises; 1,700 equipped plans live (1,505 core-list) hold a no-load row in a loadable pattern while a loaded row the user can perform exists at their level.

**Done when.** The core-list ranking (the path that ships, OI-485) prefers a row that uses an implement the user has over an improvised one in every strength pattern, before `priority_tier`; the re-run audit shows every Strength OHP Day's overhead slot is a real press and the unloaded count falls to a named residue with each remaining row explained. Planned in step 1 of the generator overhaul (founder approval 2026-11-08). Blast radius: `platform` (plan_engine), tier L.

**Step 1A (2026-11-08, branch `generator-step1-core-list`, diagnose c756b4; the pool is still OFF, so users see it at the 1B flip).** `rankedPool` now reduces an equipped user's isolation slot to like-for-like implement rows (R3 (a)), ranks a row that uses a non-household item the user has first in non-core compound slots (R3 (b)), and treats `vertical_push` as an implement pattern (plan v7: the key alone lost variant B's press to the foundational Pike Push Up). Re-run audit, core-list world, before -> after: household substitute 58 -> 44 plans, unloaded pick 1,505 -> 468, Strength gym OHP Day with Pike Push Up 56 of 56 -> 0 of 56. The residue (44, 468) is rows the R1 data and the 1B equipment variants (OI-148) cover. Live (OFF) numbers are unchanged by design.

**After the flip (2026-11-12, Unit 1B-F, PR #248; measured on main).** Strength 4-day gym OHP Day with Pike Push Up: 0 of 56 (live before the flip 36, core list before step 1A 56). Plans with an `unloaded` flag: 440 (695 issues; live before the flip 1,700 plans / 6,225 issues). Plans with an `improvised` flag: 275 (307 issues; live 3,016 issues). The residue by row:

| row | tier (issues) | where | explanation |
|---|---|---|---|
| E042 Walking Lunge | home_dumbbells 367, basic_gym 6 (373 plans) | intermediate / advanced every phase, beginner phase 3 | N16 Dumbbell Walking Lunge is core at intermediate / advanced; in phase 1 the foundational key (key d, ahead of the R3 (b) fit key) ranks E042 (foundational) over N16 (not). every phase: the 4-day Legs A Quads slot is typed `isolation`, where the fit key does not apply and no loaded quad isolation row exists at home, so `is_foundational` decides (OI-497) |
| E291 Single Leg Glute Bridge | home_dumbbells 82, basic_gym 20, full_gym 20 (122 plans) | phase 1 only | phase-1 foundational key (key d) ahead of the fit key; N19 / N20 / E047 are not foundational (OI-497) |
| E253 Bodyweight Good Morning | home_dumbbells 50, basic_gym 4, full_gym 4 (58 plans) | phase 1 only | same phase-1 foundational key (OI-497) |
| N08 Hamstring Walkout | home_dumbbells 48 | build_muscle, intermediate phases 1-3, beginner phase 3 | the Hamstrings curl slot (`knee_dominant` isolation): no loaded leg-curl row for home_dumbbells; N08 / E292 are the pool (d12 kept the sliding curl as the home hamstring curl) |
| E257 Glute Kickback | home_dumbbells 46 | advanced | hip_isolation slot, R3 (a) like-for-like: the Hip slot needs a row naming the Hip region (abductors / adductors); home_dumbbells has none, and N19 is the same day's Glutes slot pick, so the pool is E257 plus one |
| E046 Nordic Curl | home_dumbbells 36 | build_muscle advanced, every phase | the same Hamstrings curl slot at advanced (pool of 3, no loaded curl at home) |
| G1373 Bodyweight Standing Calf Raise | home_dumbbells 12 | advanced build / strength | the Calves (soleus) slot: G0409 is the same day's Calves pick and E258 is not core at advanced, so same-day dedup leaves G1373 |
| E292 Sliding Leg Curl (`improvised`) | home_dumbbells 253, basic_gym 22 (275 plans) | every level | kept by the founder (d12: "Sliding Leg Curl stays the home-dumbbell hamstring curl") |
| E273 Towel Lateral Raise (`improvised`) | home_dumbbells 16, basic_gym 16 (16 plans) | 5-day beginner build, phases 1-2 | same-day dedup of the second Lateral Delts slot, OI-387 |

**Closed (2026-11-12, branch `step1-oi-closeout`).** Every clause of "Done when" is met on main: an equipped user's implement row outranks an improvised one in every strength pattern (the improvised filter and R3 (a) / (b)); every Strength OHP Day's overhead slot is a real press (Pike Push Up 0 of 56); the unloaded residue is named row by row above, each cause traced with `CoreListTrace` on the real generator (probe of four home_dumbbells plans, 2026-11-12). What remains is not an equipment-blind tie but a ranking choice (the fit key's reach and phase 1's foundational key), filed as OI-497 for the founder; the hamstring-curl, hip and soleus rows are the absence of a loaded row the user can use, and the Towel Lateral Raise row is OI-387.

## OI-387 — Library: 6 kept bodyweight rows (E272 E273 E276 E277 E289 E290) invisible to their slot label

- **Status**: CLOSED · 2026-11-12 · branch `generator-step1-1br` · the commit carrying `closes-oi:` for this entry
- **Blocked on**: — (resolved by Unit 1B-R)
- **Verified**: 2026-11-12 — 2,304-plan audit on main 775b99f4 (`plan_audit_dump_test.dart`, `audit.json` sha256 9fe860fa6b700ea5..., byte-identical to Unit 1B-F's final run); `core_list_pool_behavioral_test.dart` `OI-387` group green on main with no flag.
- **Identified**: 2026-10-22 · filed via mint_oi.sh from branch `library-data-repair`

**The defect.** E272, E273, E289 and E290 carry `target_focus: ["Shoulders"]`, and E276 and E277 carry "Upper Back". Neither is a slot label, and their `primary_muscles` ("Side/Rear Deltoid", "Rhomboids") contain none, so attempts 1-2 never return them. A bodyweight Lateral Delts slot is empty today.

Batch A did NOT relabel them. `_preferNovel` (`exercise_selector.dart:1054-1066`) walks past the first sorted entries whenever `avoidNames` is non-empty, so a Phase 2+ home user's Lateral Delts pool would become [E013, E273, E289] and flip from Lateral Raise to Towel Lateral Raise. E276/E277 would stay inert anyway, because every Mid Back slot is `compound`.

**Done when.** Batch B's equipment-aware pool offers these rows to no-equipment users only, their `target_focus` carries the slot label, and a behavioural test covers the bodyweight hit and the home/gym miss with `previousPhaseByDay` set.

**After the flip (2026-11-12).** The flip made the fix live: the core-list pool reads the rows' `slot_focus` overlay ("Lateral Delts", copied into `target_focus` by OI-495), a bodyweight beginner's Lateral Delts slot gets E273 / E289, and an implement user's `shoulder_isolation` pool drops improvised rows (step 4 of `rankedPool`). Residue, measured: 16 plans (32 day-weeks) still show E273 Towel Lateral Raise to a user with dumbbells: every one is `build_muscle|5|beginner|home_dumbbells or basic_gym|*|1 or 2`, the Shoulders + Arms day, which has TWO Lateral Delts slots. E013 Lateral Raise takes the first; same-day dedup (`pickedNames`) removes it before the improvised filter runs, and no other loaded lateral-raise row is core at beginner (G0355 Dumbbell Single Arm Lateral Raise and G0178 Cable Lateral Raise are core at intermediate and advanced only; G0311 / G0396 / G0356 are on no core list), so the filter's `nonImprovised > 0` test fails and Towel Lateral Raise is picked. The fix is data: one loaded lateral-raise row core at beginner (G0355 is `suitable_for` Beginner already). Adding a core level is the founder's call (the level table, d8 / d12).

**Closed (2026-11-12, Unit 1B-R, branch `generator-step1-1br`, diagnose `e4b7a2`).** Founder d24: G0355 Dumbbell Single Arm Lateral Raise is core at beginner (seed v26). Correction: the residue above is 32 plans / 96 day-weeks (5-day AND 6-day `build_muscle|*|beginner|home_dumbbells or basic_gym`, phases 1-2, 4 per cell), not 16 / 32. Measured on the final tree: equipped plans showing Towel Lateral Raise 32 -> 0; a bodyweight beginner's Lateral Delts slot still gets E273 / E289.

## OI-497 — A loaded version loses to its bodyweight original where the equipment-fit key does not reach: isolation-typed Quads slot and phase 1

- **Status**: CLOSED · 2026-11-12 · branch `generator-step1-1br` · the commit carrying `closes-oi:` for this entry
- **Blocked on**: — (resolved by Unit 1B-R)
- **Verified**: 2026-11-12 — 2,304-plan audit on main 775b99f4 (`audit.json` sha256 9fe860fa6b700ea5..., byte-identical to Unit 1B-F's final run) plus a `CoreListTrace` probe of four home_dumbbells plans (build_muscle 4-day intermediate phases 1-2, advanced phase 2; strength 4-day advanced phase 2).
- **Identified**: 2026-11-12 · filed via mint_oi.sh from branch `step1-oi-closeout`

**What happens.** `CoreListSelector.rankedPool` ranks by keys a-e then id (`core_list_selector.dart`, step 5). The R3 (b) fit key ("a row using an implement the user has") applies only in a COMPOUND slot (`fitApplies`), and it sits after key d, `phase == 1 && !foundational`. The nine S1b-2 loaded versions (N14 to N22) are not `is_foundational`; their bodyweight originals are. Two places follow:
- The 4-day Legs A day's Quads slot is typed `isolation` (subFocus `isolation`, `knee_dominant`). For home_dumbbells there is no loaded quad isolation row, so R3 (a)'s like-for-like reduction finds nothing, the fit key does not apply, the exercise-type key ties (both lunges are compound), and `is_foundational` decides: E042 Walking Lunge over N16 Dumbbell Walking Lunge. 373 plans (367 home_dumbbells issues, 6 basic_gym), every phase, intermediate and advanced (beginner from phase 3, where the effective level rises).
- In phase 1 key d ranks every foundational bodyweight row over a non-foundational loaded one in compound slots too: E291 Single Leg Glute Bridge (122 plans) and E253 Bodyweight Good Morning (58 plans), all tiers with equipment, phase 1 only.

**Why it is a choice, not a defect.** Phase 1 preferring foundational rows is deliberate (step 1A kept key d; a beginner learns the pattern first), and a lunge in an isolation-typed slot is the split's own typing. Moving either changes many plans (at least the 373 + 180 above) and is a coaching call.

**Done when.** The founder chooses, with the measured plan count for each: (a) the fit key also applies in an isolation-typed slot to compound rows (dumbbell lunge in the Legs A Quads slot), (b) a loaded version outranks its own foundational original in phase 1 (`same_movement_as` pair only), or neither; the chosen rule is built with the 2,304-plan audit and golden re-run. Owner: step 1 (the step-1 OI board close-out found it). Blast radius `platform` (plan engine).

**Closed (2026-11-12, Unit 1B-R, branch `generator-step1-1br`, diagnose `e4b7a2`).** Founder d25: the loaded move wins, on the leg day and in phase 1. Built as both of the options above, generalised: (a) the R3 (b) fit key applies in every non-core slot (Ruling 2), and (b) in phase 1 a bodyweight row gives way to the loaded row the walk will reach when that row matches the slot at least as well (Ruling 3; not limited to `same_movement_as` pairs). 2,304-plan audit: equipped plans with Walking Lunge 373 -> 0; equipped phase-1 plans with Single Leg Glute Bridge / Bodyweight Good Morning 122 / 58 -> 0 / 0; 443 plans change (0 bodyweight); `unloaded` plans 440 -> 116, the rest library gaps (no loaded home leg curl, hip or soleus row left for the slot; plan section 4). Kill switch `disable_loaded_wins`; its deletion is OI-499.


## OI-493 — Nutrition logging parity: coach-logged and screen-logged meals differ in 20 places (survey 2026-11-10)

- **Status**: CLOSED · 2026-11-12 · Landing A PR #251 (merge e1becc8d, closes-diagnose ec6f6c), Landing B PR #253 (merge 692cb371, closes-diagnose 4cb58f), ai-proxy v101 deployed and recorded in PR #254; closure ledger `docs/audit/oi493-nutrition-parity.closure.yaml` 21 of 21 terminal; behavioral tests test/contracts/coach_vs_screen_meal_log_parity_test.dart and test/contracts/nlog_repeat_adds_entry_behavioral_test.dart. The device check moved to OI-348 row A18 (founder decision 2026-11-12, as OI-358, OI-414 and OI-466 did).
- **Blocked on**: none
- **Verified**: 2026-11-12, by the closure ledger (21 of 21 terminal), CI green on main for both merges, and the decoded ai-proxy v101 files compared with git 692cb371 byte for byte; the founder's device check is OI-348 A18
- **Identified**: 2026-11-10 · filed via mint_oi.sh from branch `coach-workout-parity`

**Problem.** The 2026-11-10 survey for coach workout parity found 20 differences between a meal logged from the coach and one logged from the Nutrition screen (what is stored, counted and shown). Founder decision 1 (2026-11-10): the same stored and counted result whichever way you log; only the entry UI differs. Decision 4: nutrition parity is the next unit after workouts.

**To do.** Re-run the survey against the current code, then plan, review and fix every difference in one unit.

Added 2026-11-11 (OI-494 review): the coach `logMeal` path in `lib/features/ai_coach/services/tool_dispatcher.dart` (the `DateTime.tryParse('<YYYY-MM-DD>')` passed as `date:`) parses the coach's date string as LOCAL midnight, so on a device east of IST (for example UTC+9) the meal lands on the previous IST day. It is one of the differences this unit must fix, with a behavioural test under a non-IST zone.

Added 2026-11-12 (Landing A, branch `oi493-nutrition-parity`, diagnose ec6f6c): the unit was split under §4.12.1 (plan `docs/plans/oi493-nutrition-parity.md`). Landing A fixes differences 1-6, 9, 10, 12 and 14 (one coach meal writer `CoachMealLog.write`; day and slot from the reported instant, slot by the screen's clock rule; parsed items with fibre; the tag's own estimate; no AI-text unit; the server refuses a non-today date; six `food_name` readers read `items[]`, with a source guard). 11's `source` half is verified clean (no such cloud column). Landing B (`docs/plans/oi493b-duplicate-meals.md`: the same meal twice adds an entry, the zero-override fallback, concurrent dispatch) closes this OI with the closure ledger. Open after A merges: the `ai-proxy` deploy (founder go) and the device check after the next build.

Added 2026-11-12 (Landing B, branch `oi493b-duplicate-meals`, diagnose 4cb58f): the same meal logged twice is two entries (first free occurrence key in `logMeal`, `moveMealLog`, both UNDO paths and `NlogKeyMigrator`); UNDO restores only its own row and never across accounts; a double tap, a remounted AI-text / scan card or a remounted coach tag card saves once (`SingleFlight`, the handler's in-flight map); an AI total of 0 falls back to the items. Every one of the 14 differences is terminal in `docs/audit/oi493-nutrition-parity.closure.yaml`. Still open (why this OI stays OPEN): the `ai-proxy` deploy from `main` (founder go; D3's server-side date rule is live only after it) and the device check after the next build (coach and screen meals, a repeat, UNDO).

Added 2026-11-12 (deploy, founder go): `ai-proxy` v101 is live from `main` 692cb371 (verify_jwt false; the deployed `index.ts`, `logMealByText.ts` and `food_parser.ts` match git byte for byte through the decoded `/body`; smoke and anon boot-verify 401 from the module). The web app (Vercel production, `app.icanbefitter.com`) serves the same commit. Still open: the device check, which can start on the web app now and repeats on the phone after the next build.

Closed 2026-11-12 (founder): the code is merged, the server deploy is live and recorded, and the web app serves both landings. The remaining founder check (coach and screen meals, a repeat, a double tap, UNDO, the non-IST zone and the one-time key conversion on the phone) is OI-348 row A18; its result is recorded there.

## OI-500 — session_date_and_home_start test fails on a non-IST host (CI pins IST, so main stays green)

- **Status**: CLOSED · 2026-11-12 · branch `oi500-session-date-tz` · the commit carrying `closes-oi:` for this entry
- **Blocked on**: — (resolved: test fixture fix, no product change)
- **Verified**: 2026-11-12 — the test run under Asia/Kolkata, UTC, Asia/Tokyo, America/Los_Angeles, Etc/GMT+12 and Pacific/Kiritimati: 10/10 green in each; before the fix it was red under UTC and America/Los_Angeles only
- **Identified**: 2026-11-12 · filed via mint_oi.sh from branch `oi493b-duplicate-meals`

**What happens.** `TZ=UTC flutter test test/contracts/session_date_and_home_start_behavioral_test.dart` fails one test, "scheduled day IS today -> unchanged (healthy path byte-identical)": Expected the same `DateTime` instance (2026-07-20 06:00) back from `resolveSessionDate`, Actual a new 2026-07-20 19:30. Reproduced on `main` `e1becc8d` at 05:59 UTC 2026-11-12, so it is not caused by the branch that found it (OI-493 Landing B ran the targeted tests under both Kolkata and UTC). CI pins `TZ=Asia/Kolkata`, so the CI suite and `main` stay green; any developer or CI leg on a non-IST host sees a red test.

**Likely shape (not yet traced).** The fixture's `now` and `todayScheduled` are host-local `DateTime(...)` values while `resolveSessionDate` compares IST days, so off IST "today" is judged a different day and the clamp path returns `now`. Writer/reader names to be confirmed by reading `resolveSessionDate` before any fix.

**Done when.** The test passes under UTC, Asia/Kolkata and a zone east of IST, with either the fixture built in IST terms or the function fixed if the host zone leaks into a real decision (in which case it is a product bug: a diagnose doc and a behavioural test). Blast radius `feature` (Train).

**Resolution (2026-11-12).** A fixture defect, not a product bug. `resolveSessionDate` (`lib/features/train/providers/train_provider.dart`) compares IST days through `formatDateKey` -> `istDateStr`, which converts through UTC. The test built `now` as host-local `DateTime(2026, 7, 20, 19, 30)`: on a host at least 5 h 30 min behind IST that instant is IST 21 July 01:00 while `todayScheduled` (06:00 local) is IST 20 July, so the healthy path was judged a different day and returned `now`. The four fixtures of the group are now UTC instants with their IST time in a comment (`now` = `DateTime.utc(2026, 7, 20, 14, 0)`, IST 19:30), plus a precondition test that pins each fixture's IST day. Mutation: reverting the clamp to `return scheduledDate ?? now;` reddens 2 tests (stale day, future day) under Asia/Kolkata, UTC and Pacific/Kiritimati; restored, `lib/` unchanged. The production side of the east-of-IST shape (a `yyyy-MM-dd` parsed as LOCAL midnight reads as the previous IST day on a device east of IST) is not reachable as a wrong result here (the clamp then returns `now`, on the same IST day) and is recorded on OI-397 with the `train_provider.dart:929` site.

## OI-486 — The day's main lift can get fewer sets than its accessories (876 of 2,304 plans; Strength Bench Day bench 2 sets, Bench Dips 5), and day order follows a name table, not the day's slot priority

- **Status**: CLOSED · 2026-11-13 · branch `generator-step2-allocator` · the commit carrying `closes-oi:` for this entry
- **Blocked on**: — (resolved by Unit 2A)
- **Verified**: 2026-11-08 — same 2,304-plan audit as OI-484, live run.
- **Identified**: 2026-11-08 · filed via mint_oi.sh from branch `generator-step1-core-list`

**What happens.** (1) The allocator seats every exercise at 2 sets and then grows them (OI-456 piece B, `session_set_allocator.dart`; the stated consequence in `plan_engine/CLAUDE.md` is that a lead can end at 2 sets). A compound credits several muscle groups, so it reaches a session cap or weekly top first, while an isolation keeps growing. Measured: in 876 plans live (1,073 under the core list) a day's first compound gets at least 2 fewer sets than an isolation on the same day, e.g. Strength Bench Day: Barbell Bench Press 2 sets, Bench Dips 5; Pull: Lat Pulldown, Chin Up and Barbell Row 2 each, Self-Resisted Bicep Curl 4. (2) `SequencingEngine._reorderDay` (`sequencing_engine.dart:59-95` on main 9fc3b043; `_reorderDay` and its shared `_sorted` since Unit 2A) orders compounds by a bilateral flag and a name-keyed CNS table, so a day's priority-1 slot is not guaranteed to lead (the Strength OHP Day opened with Barbell Bench Press in 27 of 56 gym plans live).

**Done when.** The lead lift grows to 3 sets (4 with the Strength focus of OI-487) before any accessory grows past 2, no accessory ends with more sets than its day's lead, the day's priority-1 slot leads the day, and the re-run audit shows 0 starved leads. Planned in step 2 of the generator overhaul, together with OI-452, OI-453, OI-475 and OI-477 (same allocator). Blast radius: `platform` (plan_engine), tier L.

**Closed (2026-11-13, Unit 2A, branch `generator-step2-allocator`, diagnose `d4a7e2`, plan `docs/plans/2026-11-12-generator-step2-allocator.md`).** "Done when" re-worded by the founder (d26, d27, d29): no accessory more than 1 set above its day's lead, focus exercises excepted; the day keeps the sequencer's order (the priority-1 clause dropped, d29); "0 starved leads" becomes the named residue; "4 sets with the Strength focus of OI-487" moves to step 3 (goals). Built: the lead is the row the sequencer opens with (`SequencingEngine.openerOf`), seated at 3 when it fits (R1); every other budgeted row held to the lead + 1 in pass C and week 2 (R2, R5; focus exempt); per variant, the lead, capped or main world, whichever is first not worse than main (R3). 2,304-plan audit: starved-lead plans 1,084 -> 47 (residue: 57 flags, all holds: 43 Hollow Body Hold, 14 Doorway Isometric Row), suitable 513 -> 789, days with an exercise at the lead + 2 2,676 -> 58 (week 1), first exercise changed on 0 days; costs accepted (d26, d28): 12,090 days lose an exercise, some 30-minute days reach the count floor's 300 s bound, Calves -3,374 sets. Kill switch `disable_lead_first`; its deletion after the device check is tracked on the board. Findings for later units: OI-501 (focus, Calves / Glutes / Core, beginner quads) and OI-452 (a pinned repeat a day thinner).

## OI-452 — A day can end with 1 or 2 exercises when its muscle groups' weekly band is spent (6-day beginner weeks, injured pools): add a 3-exercise day floor

- **Status**: CLOSED · 2026-11-13 · branch `generator-step2b-day-floor` · the commit carrying `closes-oi:` for this entry
- **Blocked on**: — (resolved by Unit 2B)
- **Verified**: never
- **Identified**: 2026-11-03 · filed via mint_oi.sh from branch `oi-thin-days-repeat-phase`

**What happens.** After the session set budget flip (PR #195, 2026-11-03) the allocator can leave a day with 1 or 2 exercises when the weekly band of that day's muscle groups is already spent by earlier days (6-day beginner general_fitness weeks, top 10 sets per group; injured pools). Measured by the 20 injury-sweep blocks (`test/helpers/injury_floor_sweep_lib.dart`, `kThinCeilings`, exact counts): 14 to 197 days under 3 exercises and 0 to 24 one-exercise days per block of 2,160 to 3,888 days; no empty day. Closure row `SBF-THIN-DAYS` (`docs/audit/set-budget-flip.closure.yaml`). A user should not go to the gym for a 10-minute, two-exercise session.

**Founder direction (2026-11-03).** File and pick up later. Recommended design: a hard floor of 3 exercises per day; a day below the floor may exceed the weekly band by a few sets, only for those days (a guard with its own stats). A first attempt (restore removed slots over the weekly top) fixed the sweeps but broke `session_set_allocator_behavioral_test` (weekly top 16 to 26) and the budget gate, so it was reverted: this needs a plan, not a tweak.

**Done when.** Plan reviewed twice; the allocator keeps every day at 3 or more exercises (or says why a day cannot); the weekly-top invariant is restated for the exception; `kThinCeilings` for days under 3 drops to 0 (or to a named residue); mutants prove it. Blast radius: `platform` (plan_engine), tier L.

**Measured at the Unit 1B-F flip (2026-11-12, `generator-step1-1bf`; the core-list pool is the only picker).** The 15-pair injured grid (phases 1-3 plus the pinned repeat, weeks 1-2, 103,680 day-weeks per session length), live = main's OFF world before the flip, flip = the final tree's plan engine (the B-pass allocator change, a 1e-6 tolerance and a stats counter, moved no plan in the 2,304-plan audit or the golden):

| day-weeks | 30 min live -> flip | 45 min live -> flip | 60 min live -> flip |
|---|---|---|---|
| empty | 0 -> 0 | 0 -> 0 | 0 -> 0 |
| thin (1-2 exercises) | 427 -> 520 | 341 -> 344 | 341 -> 352 |
| one-exercise | 8 -> 20 | 8 -> 20 | 8 -> 20 |
| thin phase 1 / 2 / 3 / repeat | 70/70/20/267 -> 70/70/44/336 | 70/70/20/181 -> 70/70/44/160 | 70/70/20/181 -> 70/70/44/168 |
| thin bodyweight / home / basic / full | 109/137/109/72 -> 62/189/182/87 | 66/104/103/68 -> 26/113/128/77 | 66/104/103/68 -> 26/113/134/79 |
| one-exercise bodyweight / home / basic / full | 8/0/0/0 -> 8/6/6/0 | 8/0/0/0 -> 8/6/6/0 | 8/0/0/0 -> 8/6/6/0 |
| hip-pair day-weeks with a jump row | 1,529 -> 0 | 1,321 -> 0 | 1,318 -> 0 |

The flip equals prototype H3 and main's pre-flip ON world on every count above (30 min: 292 lines differ from H3, all Ruling 5c's timed-hold evictions on 30-minute days, no count moves; 45 min: identical to H3). The whole injured grid on the final tree (46,512 runs, 418,608 day-weeks, nine blocks): 0 empty, 0 unsafe or unperformable, 0 hip jump rows, 2,286 thin day-weeks and 94 one-exercise days, most in `quads_all` (basic gym 476 thin / 24 one, full gym 312, home 194 / 12) and `triples_eq` (basic 316 / 16, full 208, home 182 / 12). The CI hard test's ratchets (r9 284 thin / 16 one-exercise; the d17 extension, all nine injuries on bodyweight, 182 / 6) and `kThinCeilings` hold these as ceilings until this item's floor lands (founder d16 / d23: ship the flip, OI-452 next).

**Unit 2A (2026-11-13, diagnose `d4a7e2`), input to unit 2B.** The 15-pair pinned repeat at 30 minutes is a day thinner in three blocks: `f_repeat_pairs30` home_dumbbells 120 -> 121, basic_gym 94 -> 96, full_gym 21 -> 22 (every added day a lower_back + elbow pair; one-exercise and empty days unchanged). Cause measured: the pins come from the uninjured phase-1 plan, which 2A changed (pins from a switch-off phase 1 give exactly the old counts); within one generation 2A never holds fewer rows than main or the count floor.

**Closed (2026-11-13, Unit 2B, branch `generator-step2b-day-floor`, diagnose `b3f1d8`, plan `docs/plans/2026-11-13-generator-step2b-day-floor.md`).** Founder decisions d30-d33: no limit on the weekly excess, the floor in every phase (deloads included), a day floored to its reach, not bound by the clock. After pass A2 a day under min(3, its reach) rows seats remaining slots at 2 sets past a group's weekly top, never past a session cap; seats named in `AllocationStats.floorSeats`; the budget invariant restated in one shared test oracle (`test/helpers/budget_invariant_oracle.dart`). `kThinCeilings` and the eight r6 removed-runs ratchets measure 0 / 0 (369 thin day-weeks in the probe's blocks -> 0); the whole-engine gate (`day_floor_gate_*_test.dart`) holds no day under 3 and loses no exercise against the floor-off plan; uninjured golden (1,010) unchanged. Kill switch `disable_day_floor`; its deletion after the device check: OI-506.

## OI-438 — getFormCues reads exercise_library with no is_active filter, so a deactivated row (the Batch C1 rollback, the C2 removals) still serves its cues

- **Status**: CLOSED · 2026-11-14 · branch `oi469-formcues-active`, PR #265 (merge `1715456d`), `ai-proxy` v104 deployed · diagnose `9c4b1e`
- **Blocked on**: — (resolved: the filter is merged and deployed)
- **Update 2026-11-13**: the same defect as OI-469 (`getFormCues` with no `is_active` filter); both are fixed by one change on branch `oi469-formcues-active` (diagnose `9c4b1e`), and both close after the `ai-proxy` deploy. The founder chose the strict `.eq("is_active", true)` filter, so a row deactivated by a rollback stops being served at once.
- **Verified**: 2026-10-26 - by reading `supabase/functions/_shared/tools/exercise/getFormCues.ts:65-67` and `:92-94`: both stages select from `exercise_library` with `.ilike("name", ...)` and no `is_active` condition (the tool is bundled into the AI coach through `_shared/tools/registry.ts`, listed in `ALL_TOOLS`). Not observed live.
- **Identified**: 2026-10-26 · filed via mint_oi.sh from branch `library-batch-c`

**What.** `getFormCues` answers the AI coach's form-cue question from the cloud `exercise_library` table. It never filters `is_active`. Batch C1's migration rollback (`UPDATE exercise_library SET is_active = false WHERE source = 'exercise-gif-set'`) and Batch C2's removals both deactivate rows rather than delete them, so after either, the coach can still quote a row the app no longer shows. A same-name pair (C2's four name-collision rows) makes it ambiguous which row `.limit(1).maybeSingle()` returns.

**Done when.** Both queries add `.eq("is_active", true)`, a test with an inactive row and an active row of the same name shows only the active row is returned, the Edge Function is checked with `deno check --node-modules-dir=none`, and the deploy follows the `edge-function-deploy-rollback` skill with the founder's go. Blast radius: `platform` (Edge Function).

**Closed (2026-11-14).** `getFormCues.ts` now filters `.eq("is_active", true)` on both queries (OI-438 and OI-469 were the same defect; founder chose the strict filter over prefer-active, 2026-11-13). Deployed as `ai-proxy` v104 on 2026-11-14 from a full-history throwaway clone at `1715456d` with `verify_jwt=false` stated, rollback payload built first from `c4234db5` (SHA-pinned, kept outside the clone). Proof: the decoded live source hashed against git, 63 of 64 files identical and `getFormCues.ts` identical with 2 filters (the 64th, type-only `_shared/tools/types.ts`, is stored empty live, as it was on v103); smoke with no credentials answered the function's own 401. Live data read: the filtered query reads exactly 1 row for each of the 4 same-name pairs (Ankle Circles, Seated Piriformis Stretch, Sissy Squat, Toes to Bar) and 0 rows for the retired-only "Pigeon Pose". Tool results are not logged, so a coach question was not used as evidence; the founder's next device session may ask the coach for a retired-only name (expect no cues from the database).

## OI-469 — getFormCues matches exercise_library by name with no is_active filter: a deactivated row can answer for a live name

- **Status**: CLOSED · 2026-11-14 · branch `oi469-formcues-active`, PR #265 (merge `1715456d`), `ai-proxy` v104 deployed · diagnose `9c4b1e`
- **Blocked on**: — (resolved: the filter is merged and deployed)
- **Verified**: 2026-11-13, live read-only on `dedsavbjuwgarrhphgnl`: 934 rows = 870 active + 64 inactive (0 NULL `is_active`); 4 names exist as both an active and an inactive row (Ankle Circles, Seated Piriformis Stretch, Sissy Squat, Toes to Bar), so the exact stage could return the retired copy; 56 of the 64 retired rows have no live equal-or-containing name and would answer `found: false` after the fix (founder chose the strict filter over prefer-active, 2026-11-13). The reader itself was read at `getFormCues.ts:65-69` and `:92-96` on `c6b1ee48`.
- **Identified**: 2026-11-05 · filed via mint_oi.sh from branch `library-batch-c2`

**What happens.** `supabase/functions/_shared/tools/exercise/getFormCues.ts` (lines 63-69, stage 1 exact `ilike`, and 90-96, stage 2 partial `ilike`) selects from `exercise_library` by name with no `is_active` filter and `limit(1)`. Since Batch C2a (migration 167) 57 cloud rows are `is_active = false`; a name that a deactivated row shares with, or contains, a live name can answer from the deactivated row. C2a handled the same-name case in the seed (a removed row that shares its name with a kept row takes that row's cues, `scripts/seed_exercise_library.js`), but not the partial stage, nor any later deactivation.

**Done when.** Both stages filter `is_active = true` (a regression test that fails without the filter), deployed through the Edge Function protocol; or the filter is shown to be unnecessary by a query that finds no live name matched by a deactivated row.

**Closed (2026-11-14).** `getFormCues.ts` now filters `.eq("is_active", true)` on both queries (OI-438 and OI-469 were the same defect; founder chose the strict filter over prefer-active, 2026-11-13). Deployed as `ai-proxy` v104 on 2026-11-14 from a full-history throwaway clone at `1715456d` with `verify_jwt=false` stated, rollback payload built first from `c4234db5` (SHA-pinned, kept outside the clone). Proof: the decoded live source hashed against git, 63 of 64 files identical and `getFormCues.ts` identical with 2 filters (the 64th, type-only `_shared/tools/types.ts`, is stored empty live, as it was on v103); smoke with no credentials answered the function's own 401. Live data read: the filtered query reads exactly 1 row for each of the 4 same-name pairs (Ankle Circles, Seated Piriformis Stretch, Sissy Squat, Toes to Bar) and 0 rows for the retired-only "Pigeon Pose". Tool results are not logged, so a coach question was not used as evidence; the founder's next device session may ask the coach for a retired-only name (expect no cues from the database).

## OI-214 — Diet plan Option A: curated Indian meal-template layer (recipe-first selection + portion scaling)

- **Status**: CLOSED · 2026-11-14 · branch `diet-food-quality` · diagnose `83ac8a`
- **Blocked on**: — (resolved: the curated generator replaces the scored pick on the Diet Plan screen; the legacy path's deletion is OI-508, after the founder's device check)
- **Verified**: 2026-11-14, `flutter test test/nutrition/curated_diet_plan_test.dart` on the real v4 asset, 12 archetypes x 50 seeds (calories within [0.96, 1.09] of target at >=1500 kcal, fiber minimum >=23 g, no processed or branded food, family caps and one grain per meal hold on every plan); 16 mutations each reddened at least one test
- **Identified**: 2026-09-17 · filed via mint_oi.sh from branch `diet-plan-quality`

**Closed (2026-11-14).** `CuratedDietPlanGenerator` (`lib/features/nutrition/services/curated_diet_plan_generator.dart`) fills a fixed template per slot (breakfast main + protein, lunch protein + one grain + sabzi + side, dinner protein + one grain + sabzi, fruit/snack snacks) ONLY from `kDietPlanCatalog` (151 everyday Indian foods with roles, day-capped families and allowed portions, `diet_plan_catalog.dart`), scales each item to an allowed portion and keeps the best of 40 sampled days on calories, protein and fiber. The swap sheet is catalog-only (`diet_plan_swap.dart`). Food library v4 adds 7 home dishes (F1442-F1448), re-tags 66 processed rows (Thums Up among them) and mirrors catalog membership into `is_everyday`. Kill switch `configBox['disable_curated_diet_plan']` routes back to the legacy generator; its deletion is OI-508. Plan `docs/plans/diet-food-quality.md` (3 review rounds, converged).

## OI-257 — Onboarding diet_preference default 'veg' doesn't match Edit Profile's chip vocabulary (non_veg/vegetarian/vegan/pescatarian/keto)

- **Status**: CLOSED
- **Blocked on**: — (resolved: the founder decided on 2026-11-14: five food types, default Non-veg)
- **Verified**: `lib/features/onboarding/screens/plan_screen.dart:520` writes the literal `'veg'` (documented product decision, `lib/features/onboarding/CLAUDE.md`: "diet_preference defaults to 'veg' (Indian-first default)"); `lib/features/profile/screens/edit_profile_screen.dart:1253-1259`'s `_buildDietPreferenceChips` options map is `{non_veg, vegetarian, vegan, pescatarian, keto}` — 'veg' matches NONE of them. A user who never visits Edit Profile carries `diet_preference: 'veg'` forever; the first time they DO open Edit Profile, `_dietPreference` loads as `'veg'` (line 225) and every chip renders unselected (`isSelected` false for all 5), which reads as a UI bug even though the underlying value is fine.
- **Discovered**: 2026-09-27, single-owner a2b-2 batch, while fixing the protein-gap-alert `isVeg` vocabulary bug (which checked only `"veg"`/`"vegan"`, never the REAL `"vegetarian"` value Edit Profile writes). Out of scope for that fix (isVeg now correctly accepts BOTH `'veg'` and `'vegetarian'`, so this is no longer a live correctness bug for that alert) — filed because the underlying vocabulary mismatch is real and independent of it.
- **Impact**: cosmetic (no chip highlighted) for any user who hasn't yet visited Edit Profile since onboarding, plus latent risk that a FUTURE reader of `diet_preference` assumes the 5-value Edit Profile vocabulary and mishandles `'veg'` the way `isVeg` used to. Not a data-loss or crash bug.
- **Reopen when**: a founder product decision is made — either change `plan_screen.dart:520`'s default to `'vegetarian'` (closing the vocabulary gap at the source) or explicitly accept `'veg'` as a permanent third vegetarian-family value everywhere `diet_preference` is read.
- **Identified**: 2026-09-27 · filed via mint_oi.sh from branch `single-owner-a2b`

**Closed (2026-11-14).** Diet plan Unit 2a (`diet-food-type`, diagnose `6f5aaa`, plan `docs/plans/diet-food-type.md`, 4 review rounds, converged). One vocabulary in `lib/core/constants/food_types.dart`: `veg`, `non_veg`, `eggetarian`, `pescatarian`, `vegan`, default `non_veg`; every reader goes through `foodTypeOf`, which maps `veg`/`vegetarian` to Veg, null to Non-veg and `keto` to Non-veg. Onboarding writes `non_veg`; Edit Profile and the Diet Plan screen share `FoodTypeChips` (no Keto chip), so a stored `veg` or `vegetarian` highlights Veg. The server readers (protein-gap-alert, daily-snapshot, weekly-report, captain manual, suggestMeal) move to the same table in Unit 2b, deployed before this PR merges.

## OI-496 — Minor-muscle zero weeks on the core-list pool (Triceps / Core / Biceps / Calves), owned by step 2's weekly floor (d14)

- **Status**: CLOSED
- **Blocked on**: none
- **Verified**: 2026-11-15, the 2,304-plan audit on the generator-step2e tree: Biceps / Triceps / Core zero-week pairs 0, Calves 49 (accepted, d45 / d49); the 2E block of `test/plan_generator/weekly_minimum_gate_test.dart`
- **Identified**: 2026-11-11 · filed via mint_oi.sh from branch `generator-step1-1bf`

**What happens.** On the core-list pool (the only picker since Unit 1B-F, 2026-11-11) some plans hold a MINOR muscle at 0 sets in a week where the deleted cascade's twin held sets. Measured over the 2,304-plan audit (prototype H, the shipped allocator): Triceps 308 cells / 86 plans, Core 132 / 52, Biceps 116 / 36, Calves 18 / 9. The pool-ON world had them before the flip too (main ON: Biceps 124 / 38); Unit 1B-F creates none (0 zero cells newly against main's ON world) and heals few. Founder d14 (2026-11-10): ship the flip with this residue, fix in step 2.

**Mechanism (measured with a temporary allocator print, `docs/plans/2026-11-10-generator-1bf-flip.md` section 4).** Writer: `SessionSetAllocator._variant` pass A (`session_set_allocator.dart`, `// 3. Pass A`): the count band, the clock refusal and Ruling 5's guards. Reader: the week's per-muscle sets of the periodized plan. Per cause (Triceps / Core / Biceps / Calves cells): the clock alone 128 / 60 / 0 / 18; a hold ranked ahead of the slot 160 / 64 / 20 / 0; guard (a) only-credit 20 / 8 / 18 / 0; the count band 0 / 0 / 78 / 0. None is OI-489's defect. It needs a weekly minimum per muscle that outranks a day's rank order: step 2's weekly floor.

**Done when.** Step 2's weekly floor lands and the 2,304-plan audit shows 0 minor-muscle zero weeks the live twin (as recorded at the flip) did not have, or the founder accepts a stated residue. Owner: step 2 (d14). Blast radius `platform` (plan engine).

**Closed (2026-11-15).** Generator Unit 2E (`generator-step2e`, diagnose `c6a2e8`, plan `docs/plans/2026-11-15-generator-step2e-arm-swap.md`, founder d51). Unit 2C-b's weekly minimum (e9b3d7) had already taken Core to 0 and Triceps / Biceps to 9 / 13 pairs (main 0c383703). 2E's arm swap closes those 22 pairs in 21 plans. The 49 Calves pairs at 30 minutes are the founder's stated residue (d45 / d49: Calves under 45 minutes is never a target). This meets the "Done when" clause: 0 minor-muscle zero weeks except the founder-accepted residue.

## OI-453 — A repeat phase keeps its exercise list when the user's minutes go up: keep pinned compounds, spend the spare time on extra sets then appended accessories

- **Status**: CLOSED
- **Blocked on**: none
- **Verified**: 2026-11-15, PR #280 merged (708f9049): `test/plan_generator/repeat_minutes_gate_test.dart` (768 personas, 0 invariant failures), the golden and the three kill-switch goldens unchanged, CI green
- **Identified**: 2026-11-03 · filed via mint_oi.sh from branch `oi-thin-days-repeat-phase`

**What happens.** A repeat phase pins the previous phase's exercise list (faithful repeat). When the user's session minutes go up between phases, the extra time stays unused because the allocator adds sets but never exercises. Closure row `SBF-REPEAT-PHASE-MINUTES` (`docs/audit/set-budget-flip.closure.yaml`).

**Founder direction (2026-11-03).** File and pick up later. Chosen design (hybrid): keep the pinned compounds; when minutes rise, spend the spare time first on extra sets (up to the per-session cap), then on appended accessories chosen by the normal selector; do not reshuffle the whole list. Rationale: exercise-specific progression and load tracking favour keeping the main lifts across a block, while recoverable extra volume is added as accessories or sets.

**Done when.** Plan reviewed twice; a repeat phase with more minutes fills the extra time as above and a repeat with the same minutes stays byte-identical to today; pins of compounds survive; the repeat gate still tests adherence; mutants prove both branches. Blast radius: `platform` (plan_engine), tier L.

**Unit 2D (2026-11-15, branch `generator-step2d`, diagnose `a7d2f4`, plan `docs/plans/2026-11-15-generator-step2d-repeat-minutes.md` v4; founder d50, d52).** Built: `last_phase_profile` stores the resolved minutes; a repeat whose minutes rose appends budgeted library isolations from the normal pick into the plain leftover time after the allocator's own set growth (d52: sets first means the allocator's targets, not the 5-set maximum) and after week 2's +1 sets are reserved. Gate over 768 personas: 0 failures (pins keep their sets and reps in all four weeks); reach per tier of 48: 30 -> 45 25-41 plans, 30 -> 60 all 41 measured, 45 -> 60 2-8, 60 -> 90 1-6. Same minutes and every fresh phase: byte-identical. Closes on the merge of that branch.

**Closed (2026-11-15).** Unit 2D merged as PR #280 (main `708f9049`). Its B-pass (`docs/reviews/generator-step2d-bpass.md`, 0 P0/P1) fixes are in the merge. Each "Done when" leg is met:
- the plan was reviewed four times;
- a repeat at more minutes fills the extra time (sets first, then appended accessories);
- a repeat at the same minutes is byte-identical (the flag-false goldens);
- pins and their sets survive in all four weeks (the gate);
- the repeat gate still runs;
- 38 mutants were run, all red except one shown equivalent.
The only leg left is a device check of a real repeat phase, which rides the generator board's device-check cards.

## OI-477 — 6-day build_muscle personas still under the Quads floor after OI-454: intermediate basic gym (cap), advanced bodyweight (co-group rows that keep crediting Glutes), advanced and 60-minute days (time)

- **Status**: CLOSED
- **Blocked on**: none
- **Verified**: 2026-11-15, measured on main 708f9049 plus Unit 2E (real generateV4, week 1 and 2, allocator credit, `AllocationStats.belowFloor`)
- **Identified**: 2026-11-06 · filed via mint_oi.sh from branch `oi454-quads`

**What happens.** OI-454 lifted Quads in every 6-day build_muscle persona and brought the founder case to its floor (8 -> 12 of 12 to 16), but not every persona reaches its floor (10 / 12 / 14 by level). Week 1, phase 1, real `generateV4`, allocator credit, Quads weekly sets and the allocator's label (`AllocationStats.belowFloor['Quads']`, pinned at 90 minutes by `quads_floor_6day_behavioral_test.dart`). At 90 minutes, 5 of 12 personas are short: intermediate basic gym 10 of 12 (`cap_limited`: the squat holds the 5-set per-exercise maximum on both leg days), advanced bodyweight 12 of 14 (`co_group_limited`: Lateral Lunge, Sumo Squat and Curtsey Squat list another muscle before Quads, so `creditedOf` leaves them crediting Glutes, which sits at its top), advanced dumbbells 13, basic gym 9 and full gym 12 of 14 (`time_limited`: the day is full). At the 60-minute default, 9 of 12 are short (intermediate 9 / 10 / 7 / 10, advanced 8 / 8 / 5 / 8 for bodyweight / dumbbells / basic gym / full gym; beginner basic gym 9 of 10): the day has no time for a second quad hit and the 6-day split spends its minutes elsewhere. OI-454 added no minutes and widened no credit beyond "first listed muscle is Quads and no Hamstrings". Why a soft cross-day avoid (the OI-458 mechanism) does not close the intermediate basic gym gap: both leg days already hold a budgeted quad compound at the 5-set per-exercise maximum (5 + 5 = 10) and Legs A's quad isolation slot resolves to Wall Sit, a timed row the allocator does not budget, so a different squat on Legs B changes nothing; reaching 12 needs a third budgeted quad exercise, which is a slot, not an avoid.

**Widened by Batch C2c (OI-474, 2026-11-06).** E230 Standing Single Leg Curl became a bodyweight row, so in bodyweight and home_dumbbells plans it fills the Hamstrings / knee_dominant / isolation slot that a lunge (crediting Quads) filled before. Measured on the merged tree, same method as above, and cross-checked with the same plans built on main's library (cable E230: Quads in all 24 cells equal the OI-454 tables, so the fall is E230's alone): Quads fall 1 to 3 sets in 10 cells (beginner bodyweight and home 60 minutes 10 to 9; intermediate bodyweight 9 to 7 at 60 and 12 to 10 at 90; intermediate home 10 to 7 and 12 to 10; advanced bodyweight 8 to 6 and 12 to 10; advanced home 8 to 6 and 13 to 10), while Hamstrings rise 2 to 5 sets in 11 of the 24 cells (beginner bodyweight 5 to 9 and home 6 to 9, floor 10; intermediate bodyweight 7 to 10 at 60 and 8 to 12 at 90, home 9 to 11 at 60, floor 12; advanced bodyweight 6 to 9 and 7 to 12, home 9 to 11 at 60 and 11 to 14 at 90, floor 14). Four 90-minute cells (intermediate and advanced, bodyweight and home) now stop on `cap_limited`. Personas short of the Quads floor go from 5 to 7 of 12 at 90 minutes and from 9 to 11 of 12 at 60 minutes (the advanced bodyweight and home 90-minute cells moved from `co_group_limited` and `time_limited` to `cap_limited`, so the causes above no longer describe them). The new figures are pinned as overrides in `quads_floor_6day_behavioral_test.dart` (`_quadsAfterC2c`, `_quadsOffC2c`, `_quadsLabel90C2c`); a fix for this item re-pins them and should count Hamstrings as well as Quads.

**Done when.** Each short persona's cause is confirmed from its allocator stats; a fix is chosen per cause (for example credit by movement pattern instead of first listed muscle for the lunge and sumo rows, or a leg-day slot order that keeps the second quad hit at 60 minutes); the generator golden changes only for the 6-day build_muscle keys; and Quads reach the floor wherever the day's minutes allow. Blast radius: `platform` (plan_engine), tier L.

**Unit 2C-a (2026-11-14).** Does not touch the 6-day split (byte-identical over the 1,010 golden personas and the 2,304-plan audit). The 6-day advanced cells at 90 minutes stay at 36 of 36 under the bottom (`balanced_week_gate_test.dart` pins them).

**Unit 2C-b (2026-11-14, diagnose `e9b3d7`).** At 60 / 90 minutes 2C-b seats only a group missing from one variant; no 6-day build_muscle cell at 60 / 90 changes on the audit grid. Below 60 minutes 6-day plans take the allowance like every other plan (sets, never rows). The Quads floor cells of this OI are unchanged.

**Closed (2026-11-15), founder d54: accepted as is.** Measured on main 708f9049 plus Unit 2E, all 48 cells (6-day build_muscle, 3 levels x 4 tiers x 30 / 45 / 60 / 90 minutes, phase 1):
- **Below 90 minutes,** every cell short of its floor stops on `time_limited`: six day types share the user's minutes. For example, intermediate gets 9-10 of 12 at 60.
- **At 90 minutes,** intermediate reaches 12 (13 in week 2, except bodyweight), and advanced stays 1-3 short on `time_limited`.
- **Beginners** at 60 / 90 stop at 8-9 of 10 on `cap_limited` on bodyweight, home_dumbbells and basic_gym (full_gym reaches 10):
  - the B leg day's lead is the hinge (Good Morning or Romanian Deadlift at 3 sets), so 2A's rule (d26-d29) holds the quad lift at lead + 1 = 4;
  - Wall Sit, a timed hold, fills a slot without crediting the floor band.
- Every week holds real quad work, which is step 2's pass mark.

The founder chose to keep the plans as they are, over two alternatives:
- the quad compound leading 6-day leg days;
- crediting timed holds toward the floor.

## OI-475 — Quads sit below their weekly floor in 3, 4 and 5-day build_muscle plans (basic_gym and full_gym, 60 and 90 minutes): different splits, different limits than the 6-day case fixed in OI-454

- **Status**: CLOSED
- **Blocked on**: none
- **Verified**: 2026-11-15, measured on main 708f9049 plus Unit 2E (real generateV4, build_muscle 3 / 4 / 5 days, 60 / 90 minutes, phase 1, weeks 1-2, allocator credit with the plan's quad rule, `AllocationStats.belowFloor`)
- **Identified**: 2026-11-06 · filed via mint_oi.sh from branch `oi454-quads`

**What happens.** Measured on the OI-454 tree (week 1, phase 1, real `generateV4`, allocator credit, Quads weekly sets against the band floor 10 / 12 / 14 by level): 3-day intermediate basic_gym 3 (60 and 90 minutes), full_gym 7 and 8; 3-day advanced basic_gym 2, full_gym 5 and 7; 4-day intermediate basic_gym 3, full_gym 7 and 8; 4-day advanced basic_gym 3, full_gym 6 and 8; 5-day beginner basic_gym 2, full_gym 6; 5-day intermediate basic_gym 3, full_gym 7 and 8; 5-day advanced basic_gym 3, full_gym 6 and 8. The floor labels are mixed (`cap_limited`, `co_group_limited`, `time_limited`) and Glutes sit at 6 to 10, far below their top, so the 6-day cause (Glutes at the top refusing a squat) is NOT the general one. These splits have one or two leg days and their own slot lists. OI-454 changed only the 6-day build_muscle split (a Legs B quad slot plus `SessionBudgetContext.quadPrimaryCreditsGlutes`, set false for that split only; a global credit rule changed 745 of 999 generator-golden keys and was rejected).

**Done when.** Each affected split's cause is named from its own allocator stats (which slot or group stopped the next set), a fix is chosen per cause (a leg-day slot, a session cap, or the credit flag for that split), the golden changes only for the splits named, and Quads reach the floor where the day's time allows. Blast radius: `platform` (plan_engine), tier L.

**Core-list world, measured 2026-11-08 (generator step 1A audit, 2,304 plans, pool forced ON).** 122 Quads muscle-weeks in 2,304 plans have 0 Quads sets where the live twin has some, every one in week 2 (variant B): gym 56 (32 of them 30-minute), home_dumbbells 66; mostly build_muscle 3 / 4 / 5-day. Example `build_muscle|3|beginner|full_gym|30|3` week 2 Legs: Sumo Deadlift, Romanian Deadlift, Glute Kickback (Cable), Machine Seated Leg Curl. The B leg day's Quads compound slot ranks after the posterior slots and is not seated at short durations. Step 1A's removal of Box Jump from the B Calves slot (R2) added 21 week-2 Quads zeros to the core-list world (Box Jump credited Quads; 11 of the 21 plans are at 0 live too), so the cause is this allocator's ordering, not the core list's rows. Same class: one home_dumbbells advanced plan's week-2 Chest zero after Pike Push Up (which credited Chest) left the pool. Step 2 of the generator overhaul owns it.

**Live world, Library Batch S1b-2 (measured 2026-11-09).** Eight more live plans now have 0 Quads sets in week 2, all `build_muscle|5|beginner|basic_gym|{30,45,60,90}|{1,2}`. Once E045 Romanian Deadlift is open to beginners, it takes variant A's hinge in weeks 1 and 3. Variant B then no longer excludes Bodyweight Good Morning and picks it over Trap Bar Deadlift, the week's only Quads credit. The cause is the same as above (an even week with no knee-dominant slot); S1b-2 only changes which plans show it (plan `docs/plans/2026-11-09-library-batch-s1b2-loaded-versions.md`, Results).

**Unit 1B-Q, level L1 landed (2026-11-10, branch `generator-step1-1b`, diagnose `cf970c`, founder d13; the three levels: L1 = a slot-only change to the B leg day, L2 = the credit rule, L3 = a quad hit on another day; step 1 takes L1, step 2 the rest).** The B leg day of the 3-day (build_muscle and strength), 4-day and 5-day splits carries a priority-1 Quads compound second, after the Hamstrings hinge (third left 8 advanced bodyweight / home 30-minute ON plans without quads: the Glutes session cap), and its Glutes isolation slot sits behind the Calves slot (4-day: and Core), so Calves and Core keep their week-2 sets. Kill-switch `disable_variant_b_quad` (default ON) restores the old lists; it and the old lists are deleted by the L2 change named at the end of this paragraph, which re-records these splits. Measured over the 2,304-plan audit against main: ON plans worse than their live twin 186 -> 4 (Quads 184 -> 0; the 4 left are OI-489), zero-set plans live 92 -> 28 and ON 278 -> 32, and no muscle of any kind gains a zero-set week in either world. Costs (none reaches 0): fewer week-2 sets for Quads in 52 live build_muscle 4/5-day full_gym plans (a Wall Sit seat became a loaded compound) and 14 ON plans, Glutes in 94 live / 116 ON plans (the isolation row drops at short minutes; both hinge rows still credit Glutes), Hamstrings in 74 live / 73 ON plans; plan section 2 has the full table. Still open here, for step 2: one leg day cannot reach the weekly floor, because the Glutes session cap refuses quad rows that credit Glutes (L2, the credit rule), and a quad hit on another day (L3). Status stays OPEN.

**Unit 2A (2026-11-13, diagnose `d4a7e2`), input to unit 2C.** In the 6-day build_muscle beginner plans the leg days open with a bilateral hinge (Bodyweight Good Morning on bodyweight), the sequencer's opener, at 3 sets, and the lead cap (lead + 1) holds the unilateral quad compound at 4: Quads fall in four cells, bodyweight 60: 9 -> 8, 90: 10 -> 8, home_dumbbells and basic_gym 90: 10 -> 9 (floor 10; `quads_floor_6day_behavioral_test.dart` 2A layer, the three 90-minute cells now `cap_limited`). Loaded versions (same-movement gate personas, weeks 1-2, switch set vs unset): days holding one 992 -> 719. N19 Dumbbell Glute Bridge 633 -> 379; N16 Dumbbell Walking Lunge 8 -> 0, so it reaches no persona day. The picker is unchanged: the home_dumbbells Glutes isolation leaves short leg days, the same Glutes cost (B review, seat 2).

**Unit 2C-a (2026-11-14, diagnose `c7e5a1`, plan `docs/plans/2026-11-14-generator-step2c-balanced-week.md`; L2 and L3).** build_muscle 3 / 4 / 5-day plans at 60+ minutes get balanced splits with a second leg day and the quad-first credit (a squat no longer spends the Glutes cap). Measured over the 2,304-plan audit, one credit rule on both sides: Quads plan-weeks under the band bottom at 60 / 90 minutes 384 / 336 -> 296 / 120. Pinned per (days, level) by `balanced_week_gate_test.dart`. Still short: at 60 minutes, 3-day intermediate / advanced and 5-day intermediate / advanced (36 of 36 each, unchanged) and 4-day advanced; at 90 minutes, 3-day and 5-day advanced (36 each). 30 / 45-minute plans are unchanged (d40). Unit 2C-b (the 2-set weekly minimum, d35 / d38) is the next step against this OI; it stays OPEN until 2C-b's measurement.

**Unit 2C-b (2026-11-14, diagnose `e9b3d7`, plan `docs/plans/2026-11-14-generator-step2c-b-weekly-minimum.md`).** The weekly minimum (a target: the allocator tries to seat 2 sets each week for a group the plan trains in the other variant, d35; 134 -> 71 zero-week pairs, not 0) and the under-60 allowance (285 s, d42 / d47). Quads never newly reach 0 against merged main (the gate, 1,152 plans at 30 / 45 minutes: only Calves at 30 does, d45); at 60 / 90 minutes 2C-b changes only plans with a weekly-minimum target (one strength plan per length on the audit grid), so the 2C-a Quads table (`balanced_week_gate_test.dart`) is unchanged. The OI's remaining cells are not addressed by 2C-b.

**Closed (2026-11-15), founder d55: accepted as is, as d54 did for the 6-day twin (OI-477).** Measured on main 708f9049 plus Unit 2E at 60 / 90 minutes, 33 of 72 cells (3 / 4 / 5 days x 3 levels x 4 tiers x 2 lengths) are below the Quads floor in week 1 or 2:
- **31 stop on `time_limited`.** For example, advanced 3-day at 60 gets 7-8 of 14, with one leg day per variant; advanced 5-day at 90 gets 11-13 of 14.
- **2 stop on `cap_limited`.** These are 5-day beginner bodyweight at 60 / 90, 9 of 10 in week 1: 2A's lead rule (d26-d29), as for the 6-day beginners.
- **30 / 45 minutes:** Quads never newly reach 0 (the 2C-b gate).
- **Every week holds real quad work,** which is step 2's pass mark.
The founder chose to keep the plans as they are, over a unit that would give quad compounds priority over accessories on 60+ minute balanced weeks.

## OI-175 — a regeneration past the phase's 4th week (`rawWeek > 4`) has no well-defined behaviour (P2)

- **Status**: CLOSED
- **Closed**: 2026-11-16 — generator step 3D (Unit 3D-a, PR #289, 63af8c63; Unit 3D-b, branch `generator-step3d`). Founder d57: "switch 'Keep training Phase 1' to the Monday-aligned holdWeek, delete the old redoWeek4 in the same batch, and make the NOW marker follow the 4-week cycle past week 4"; d80: holds keep Peak, Peak, Peak, Deload, and only the "you are here" marker changes. The WINDOW-ALIGNMENT half is closed: `redoWeek4` is deleted and every free-tier repeat is the Monday-aligned `holdWeek` (plan_end always a Sunday). The NOW-marker half is closed by `weekChipLit` (during a hold only today's H chip is gold; the phase-arc strip itself was deleted 2026-11-02). The content half was closed by OI-166 Unit 2 (cycling). Diagnoses `d3b7e5` (client) and `c4e8b1` (server copy); ledger `docs/audit/generator-step3d.closure.yaml`. Founder device check: board t308.
- **Blocked on** (historical): FOUNDER — what a regeneration should DO for a user in the extended "keep training Phase 1" state. AND sequenced after **OI-174**: round 2 of the OI-166 plan review proved the two are not separable
- **Verified**: 2026-09-06 — `getCurrentWeekNumber()` clamps to 1..4 (`workout_schedule_read_service.dart:1263`); `redoWeek4()` extends `plan_end` without moving `plan_start` (`workout_schedule_write_service.dart:178-215`, esp. `:213-214`) and is the live free-tier write while `enable_hold_weeks` is OFF (`keep_training_phase1_action.dart:29-36`, `plan_engine_flags.dart:63-69`); `isPhaseExpired()` gates the Home expired card (`home_screen.dart:771`), the Train surface (`train/screen.dart:169`) and both PRO advance paths (`pro_phase_advance.dart:144`, `workout_schedule_read_service.dart:546`)
- **Identified**: 2026-09-06 · split out of OI-166 under §4.12.1 (successive reviews surfacing new material issues ⇒ split and ship the smallest converged piece). Round 1 produced 11 findings; round 2 produced 5 NEW P1s **inside round 1's own corrections**, and three of them (P1-A, P2-F, P2-H) were all this one branch
- **The state**: two routes put a user past their 4th plan week without `plan_start` moving. (1) `redoWeek4()` — the free-tier "keep training Phase 1" tap — extends `plan_end` by 7 days. (2) A mid-phase regen writes 4 fresh weeks from the current Monday, so rows reach `plan_start+34` (week-2 regen) or `+41` (week-3) while `plan_end` stays `+27`
- **Why OI-166 does not fix it**: OI-166 makes a regen lay `weekPlans[rawWeek-1 .. 3]` on plan weeks `rawWeek..4`. That is well-defined only for `1 ≤ rawWeek ≤ 4`. **For `rawWeek > 4` OI-166 deliberately falls back to today's behaviour verbatim** — no data loss, no regression, and no new claim about a state that is not well-defined until OI-174 prunes. This issue owns the improvement
- ⚠ **Three candidate behaviours, none yet chosen — this is the founder question**:
  1. Regenerate the current extended window (`today..plan_end`) carrying week 4's character, since `redoWeek4` is by construction a week-4 repeat. ⚠ Round 2 found this is NOT week-aligned in the normal case: `rollStart = todayMidnight` when today is past `plan_end` (`workout_schedule_write_service.dart:186-188`), which is the gated-on case, so the window starts on an arbitrary weekday and `dayPattern.contains(dayOfWeek)` would place sessions on the wrong days
  2. Refuse outright. ⚠ Round 2 (P1-A) showed a plain refusal REGRESSES route (2): `plan_end (+27) < today (+30)` makes the window empty, so the goal change is silently discarded, and the orphan rows keep `isPhaseExpired()` false so no recovery surface is reachable for 7 days. Today's code at least honours the goal change
  3. Treat it as a phase boundary — hand off to phase advance / the paywall
- ⚠ **Whatever is chosen must not stamp `'week': 5`**: `hold_week_labels.dart:133` renders `row['week']` straight to the Home card, and that file's own header (`:93`) calls `copy['week'] = 4 + n` "the dishonest number, persisted" — it exists to suppress exactly that string
- **Invariant that holds regardless**: a regeneration never deletes a row it does not replace. ⚠ Note this is already violated in a narrow way — `workout_schedule_read_service.dart:373-376` deletes `displaced_*` keys unconditionally with no `completed` check and no replacement (pre-existing, round 2 P3-N)
- **PARTIALLY RESOLVED 2026-09-11 — a FOURTH candidate behaviour was chosen and shipped, none of the three above**: OI-166 Unit 2 (`docs/audit/oi166-unit2-plan-v10.md`, diagnose `d7f3b2`) implements CYCLING — `contentFlavorIndex((w-1)%4)` repeats the baseline→overreach→peak→deload wave past week 4 rather than freezing on week 4's character (candidate 1), refusing (candidate 2), or handing off to phase advance (candidate 3). This closes the "no well-defined behaviour" complaint for the CONTENT/LABELING half: `rawWeek > 4` now stamps its real week number and picks well-defined content, verbatim, for any `rawWeek`. It does NOT close the WINDOW-ALIGNMENT half this entry also raises — whether `redoWeek4`'s own extension window is week-grid-aligned is untouched (`redoWeek4`/`holdWeek` themselves were explicit out-of-scope for Unit 2). Leaving this OPEN rather than closing it: the founder-blocked question above was "what should a regen DO", and cycling answers it for content but the sequencing-after-OI-174 note and the `redoWeek4` non-alignment concern (candidate 1's own rejection reason) still stand.
- ⚠ **A THIRD residual surfaced the same day by the Unit 2 B-pass (Finding 2, P1), distinct from window-alignment: the phase-arc strip's "NOW" highlight does not cycle even though content now does.** `getCurrentWeekNumber()` (`workout_schedule_read_service.dart:1334`, unchanged by Unit 2) clamps to `[1,4]`, so past real week 4 the strip permanently highlights index 3 — "deload" per Unit 2's own splice — regardless of which of baseline/overreach/peak/deload the real current week actually cycles to. Reachable TODAY via the live `redoWeek4`, no flag required. Not strictly a NEW regression (pre-fix, `current_plan` was also unconditionally rewritten to the same canonical order every regen, so the clamp already existed against different, frozen content) — but Unit 2 makes the mismatch visible and variable for the first time. A real fix means routing the highlight through a cycle-aware index or otherwise making `hold_week_identity`'s clamp itself past-week-4-aware, which is a redesign of a DIFFERENT SoT concept (`hold_week_identity`, own tests, own explicit "do NOT branch inputs where the clamped 4 is HONEST" warning for its other consumers) — correctly out of scope for the already-9-round-converged Unit 2, tracked here instead of left implied-fixed.

## OI-60 — Flip `enable_hold_weeks`

- **Status**: CLOSED
- **Closed**: 2026-11-16 — the flag is gone and every flip-on blocker is terminal. Generator step 3D (OI-175, founder d57) deleted `enable_hold_weeks`, its dev toggle and `redoWeek4`: Unit 3D-a (PR #289, 63af8c63) and Unit 3D-b (PR #290, branch `generator-step3d`). The blockers this entry named: FOB-3 verified live (ai-proxy serves HOLD WEEKS), FOB-4 code in 3D-a and deployed 2026-11-16 (founder go: weekly-recap-ready v29, weekly-report v41, ai-proxy v109), FOB-7(a)/(b) closed 2026-09-26, FOB-8 gone with the strip. Ledger `docs/audit/generator-step3d.closure.yaml`; `docs/ship_dark_pending_review.yaml` rows resolved. FOB-6 stays a separate feature, OI-125. Archived in the 3D-b B-pass (seat B F2).
- **Verified**: 2026-09-26 — blocker list re-derived: FOB-7(a)/(b) are CLOSED (`d8b90e86`, merged `280fd810`, `docs/audit/oi60-client-blockers.closure.yaml`); FOB-8 is open and was missing from this list (`train_provider.dart:959` `phaseArcProvider` still reads `getCurrentWeekNumber()` directly).
  PRIOR (kept verbatim): 2026-08-20 — the blocker list re-derived from the AUTHORITATIVE ledger
  (`docs/ship_dark_pending_review.yaml:251-382` + `docs/audit/oi60-streak-identity.closure.yaml`),
  not carried from this entry's own text, which was wrong. The three `enable_hold_weeks` rows were
  read directly and all still carry `flip_reviewed: false`. FOB-1's six surfaces were each read in
  source before being fixed — one (`phase_roadmap_screen.dart`) reaches the clamp through
  `getProgramWeek`, so the FOB's own file list understated it rather than overstating it, and one
  (`profile_content.dart`) is a consumer the FOB named only via its provider.
- **Identified**: 2026-07-26
- ⚠ **Corrected 2026-08-20.** This entry read *"7 unstarted flip-on-blocker items (FOB-1…FOB-7)"*
  and `OPEN_INDEX.md` repeated it. That was stale on three counts as of 2026-08-13, and the index
  is generated from this line, so the whole board carried the wrong number: **FOB-2 CLOSED**
  (`docs/audit/oi60-streak-identity.closure.yaml`, diagnose `a3f8d1`), **FOB-7(c) verified clean**
  (the report was stale — ai-media-proxy already carries both the 10K cap and the FC7 nonce fence),
  **FOB-7(d) CLOSED**, and **FOB-6 SPLIT OUT to OI-125** by founder decision as a FEATURE that is
  explicitly *not* a flip blocker. "Unstarted" was also wrong for the two that had already shipped.
- **Blocked on**: **3 remaining flip-on blockers** in `docs/ship_dark_pending_review.yaml` —
  **FOB-3, FOB-4, FOB-7(a)/(b)**. The coach snapshot and the Sunday push / weekly report still tell
  every holder a false week-4 story; `currentPhaseCompletionRate` still folds hold days into the
  PRO-advance gate input and `PlanIntegrityReconciler` still scans weeks 1-4 only. FOB-3/FOB-4
  require ai-proxy + weekly-recap-ready + weekly-report EF redeploys — each its own explicit
  authorization (§4.3), plan approval ≠ deploy approval.
- ✅ **FOB-3 CODE LANDED 2026-08-21** — branch `claude/oi-pending-hold-weeks-1od97o`, diagnose
  `b6e1f4`, closure `docs/audit/fob3-coach-hold-block.closure.yaml`, behavioral test
  `test/contracts/hold_snapshot_block_behavioral_test.dart` (7 cases, mutation-proven on five legs,
  each reddening exactly one test). The snapshot gains a facts-only `hold` block through a new
  `holdSnapshotBlock()` seam, emitted with a null-aware element so a non-holder's snapshot gains no
  key at all, and `hold` joins `trimSnapshotToBudget`'s keep set. The INSTRUCTION half — a HOLD
  WEEKS section in `captain_manual.ts` telling the coach to read `snapshot.hold`, quote
  `hold.label`, IGNORE both projected week fields BY NAME and NEVER say final-week-of-Phase-I —
  is **INERT until ai-proxy is redeployed** (credentials, not permission; see
  `docs/operations/FOUNDER_LAPTOP_HANDOFF.md` §2-4).
  ⚠ Two things nearly shipped broken and are worth carrying forward: 20 **unescaped backticks**
  inside the `CAPTAIN_MANUAL` template literal would have terminated it and boot-failed ai-proxy
  on the next deploy without failing loudly (deploy-skill 6.5); and the first **keep-set test
  proved nothing** — dropping `'hold'` from the keep set left every test green, because the
  trimmer shrinks the LARGEST non-kept field and two giant bloat fields absorbed the whole overage
  before the ~110-char block was ever reached.
  Deliberately NOT done: suppressing the two week fields. They are read by non-hold logic, and
  OI-60's own `do_not` forbids the obvious replacement.

  ⚠ **FOB-4 needs MORE than a redeploy, and the ledger's `why:` does not say so.** Measured
  2026-08-20 against the live schema: `information_schema.columns` in schema `public` contains
  **zero** columns matching `%hold%`, and `user_progress` carries no hold field of any spelling
  (23 columns, listed live). `is_hold` is written by `holdWeek()` onto local schedule rows and
  **never reaches the cloud** — there is no `workout_schedule` table in `public` at all. So
  `weekly-recap-ready` and `weekly-report` cannot branch on a hold no matter what is deployed:
  the signal does not exist on their side of the wire. Whoever takes FOB-4 must decide how hold
  state crosses that boundary FIRST (a `user_progress` column, or a derived RPC), which means a
  MIGRATION and its own live-apply authorization on top of the two redeploys. Do not schedule
  FOB-4 as a redeploy-only unit.
- ✅ **FOB-5 CLOSED 2026-08-20** — diagnose `c7a3b9`, closure `docs/audit/fob5-hold-telemetry.closure.yaml`,
  migration **120 applied live** (founder-authorized). `holdWeek()` now emits `hold_week_started`,
  consumed by three new `hold_*` columns on `founder_metrics_engagement()` that reach the founder
  dashboard with no EF redeploy. ⚠ FOB-5's own prescribed fix (`where channel = 'app'`) was
  **wrong and was not applied** — it matches 7 of 116 rows. The metric now reads **22 instead of
  116**. One self-inflicted regression was caught and closed inside the batch: the required
  `DROP`+`CREATE` reset the function's ACL and briefly made it anon-executable (finding FOB-5-E).
  ⚠ Read `oi60-streak-identity.closure.yaml` before attempting FOB-7(b): widening the 1..4 scan is
  already REFUTED (the scan IS the re-anchor trigger, so widening buys no healing and only makes
  the re-anchor fire more often — the P0-11 concern `d7f3a9` rejected). The shape is *split the
  trigger from the write.* OI-127 is routed to whichever batch takes FOB-7(a)/(b), so one batch
  holds the reconciler context.
- ✅ **FOB-1 CLOSED 2026-08-20** — branch `claude/oi-pending-hold-weeks-1od97o`, diagnose `f4c8e1`,
  behavioral test `test/contracts/hold_week_identity_behavioral_test.dart` (16 cases, mutation-proven
  on both protective legs: neutering the hold arm reddens 3, removing the flag gate reddens 5 across
  this file and `hold_display_read_path_test.dart`). Adopted "a hold suppresses the week number; Hn
  is the identity" on all **six** in-repo surfaces that printed the clamped week 4 to a holder
  (home eyebrow, profile subtitle, journey timeline ×2, phase-roadmap header, share-as-video stamp
  + its Remotion composition), behind a new single-gate seam
  `WorkoutScheduleReadService.weekIdentity()`. Two named residuals, neither deferred:
  `ai_snapshot_builder.dart` is **FOB-3's** by the board's own division (it rewrites the same lines
  to add the `hold` block and needs the ai-proxy redeploy — touching it twice would ship a
  half-changed snapshot contract), and `telegram-bot/bot.py` is **upstream_blocked**, the OpenClaw VPS
  deployment (§2; the tracked copy is `telegram-bot/`, dormant, OI-476).
- **What's missing**: Own full ×2 per §4.12.4 (flip-on is where real user risk starts) — the four
  remaining FOB items closed first. The flip-on commit must clear **all four** `enable_hold_weeks`
  rows in the ledger (`hold-mechanic`, `hold-display`, `hold-display-fixes`, and
  `claude/oi-pending-hold-weeks-1od97o`) in one commit — corrected from "three" on 2026-08-21 when
  FOB-1+FOB-3 added the fourth.

**UPDATE 2026-09-26 (backlog triage + `ci-green-batch-a`):** The `Blocked on` line below predates this and still lists FOB-7(a)/(b) — they are CLOSED (`d8b90e86`, merged `280fd810`, diagnoses `b9d4c2` / `e7c4a2`). What really remains: **FOB-4** (how the Sunday push + weekly report learn a user is on hold — founder design choice: (a) a `user_progress` hold column/RPC + 2 EF redeploys, or (b) drop the week number from those two EFs' copy for everyone, no migration) and **FOB-8** (`train_provider.dart:959`, `phaseArcProvider` reads `getCurrentWeekNumber()` directly — NOT previously on this list). FOB-3's code is on main; archived ai-proxy payload `backups/edge_function_payloads/ai-proxy/v3_57b0b07.json` (2026-09-24) contains 'HOLD WEEKS', so it is probably deployed — confirm with `get_edge_function` before relying on it.

## OI-53 — Flip the remaining 2 workout-generator ship-dark flags (was 13; equipment-exclusions flipped 2026-08-05; readiness + triggered-deload flipped 2026-09-01; phase-arc flipped 2026-09-05; deload-reason-line flipped 2026-09-06; exercise_id_history + injury_substitute_pref + cross_phase_variety flipped 2026-09-16 batch 1; graded_progression + session_detraining_cut + physique_focus_bringup + adherence_gate flipped 2026-09-16 batch 2)

- **Status**: CLOSED
- **Closed**: 2026-11-16 — the last two flags flipped by generator step 4 (founder d82: plateau escalation ships whole, the +1 set and the rotation): `enable_volume_titration` and `enable_plateau_escalation` are retired for kill switches `disable_volume_titration` / `disable_plateau_escalation` (default ON, dev-panel toggles). The readiness gap this entry recorded (`_recovered()` had no readiness gate) is closed in code (step 4 T4). Titration and the plateau +1 now keep 2A's lead-first rule and d65's trim order (T1 / T2), measured over a simulated history (`titration_plateau_gate_test.dart`). Plan `docs/plans/2026-11-16-generator-step4-titration-plateau.md`, record `docs/plan-reviews/generator-step4.md`, diagnose `7c4e2a`, branch `generator-step4`. All 13 flags are now flipped.
- **Verified**: 2026-08-05 — flag inventory, dependency order and the data lag all re-derived from
  source this session (`plan_engine_flags.dart`, `deload_evaluator.dart:170,173`,
  `ship_dark_pending_review.yaml:76-101`), not carried from the entry's original text.
- **Identified**: 2026-07-26 · workout-generator overhaul complete `7bb766fa`
- **Blocked on**: FOUNDER — but read the shape below before treating this as one decision.
  ⚠ **DATED FOUNDER DECISION 2026-09-01: readiness + triggered deload were approved and
  flipped together** (branch `readiness-flip`, record `docs/plan-reviews/readiness-flip.md`).
  Recorded here because a repo-only reader cannot otherwise reconcile `Blocked on: FOUNDER`
  with those two flips existing. ⚠ **DATED FOUNDER DECISION 2026-09-05: `enable_phase_arc`
  approved and flipped** (branch `phase-arc-flip`, record `docs/plan-reviews/phase-arc-flip.md`).
  ⚠ **DATED FOUNDER DECISION 2026-09-06: `enable_deload_reason_line` approved and flipped** as Unit B (branch
  `unitb-deload-reason`, record `docs/plan-reviews/unitb-deload-reason.md`) — the piece split
  out of the phase-arc flip the day before, once its stale-reason defect was fixed (diagnose
  `c5a8f3`).
  ⚠ **DATED FOUNDER DECISION 2026-09-16: `exerciseIdHistoryEnabled` + `injurySubstitutePreferenceEnabled`
  + `crossPhaseVarietyEnabled` approved and flipped together** as Batch 1 of a founder-directed
  release-blocker triage (branch `oi53-batch1-flip`, record `docs/plan-reviews/oi53-batch1-flip.md`)
  — the three lowest-risk of the remaining flags (bounded/preference-only re-ranks with no ability
  to widen a slot's candidate pool beyond what queryV4's injury/equipment filters already permit).
  ⚠ **DATED FOUNDER DECISION 2026-09-16: `gradedProgressionEnabled` + `sessionDetrainingCutEnabled`
  + `physiqueFocusBringupEnabled` + `adherenceGateEnabled` approved and flipped together** as
  Batch 2 of the same triage (branch `oi53-batch2-flip`) — the founder's own scoping question
  ("all 6 remaining, or the 4 clean ones") surfaced that `volumeTitrationEnabled`'s readiness
  dependency is, unlike its siblings `triggeredDeloadEnabled`/`plateauEscalationEnabled`, NOT
  enforced in code (`volume_titration.dart:116-136`'s `_recovered()` has no readiness gate at
  all — it is inert today only because the flag itself short-circuits first); that flag and
  `plateauEscalationEnabled` (which depends on it) were deliberately excluded from this batch.
  **2 remain.**
- **What this actually is — 13 product decisions, not one toggle.** The ledger is explicit:
  *"there is no batch discount, and flipping thirteen flags in one commit would be one review
  pretending to be thirteen."* Each flip-on commit needs its own **full ×2 + `bpass: accepted`**
  (§4.12.4 — the lighter `ship_dark_build` tier does NOT apply to a flip). Nothing is broken by
  leaving them OFF: every shipped APK to date has run with all 13 dark, so OFF *is* the current
  product. What is owed is a decision per flag, not a flip.
- ✅ **`enable_readiness` + `enable_triggered_deload` — FLIPPED 2026-09-01.** Together, and the
  coupling was mechanical: `plan_generator.dart` gates `stashWorkingBase` on the deload flag at
  GENERATION time, so a plan generated with it OFF can never be lifted — flipping deload later
  would have helped no existing plan. Sleep is now MEASURED from Health Connect
  (`SLEEP_SESSION`) rather than self-reported, so the check-in is 2 taps when sleep is known.
  Readiness trends are FREE for all (the Reports paywall branch was removed, not gated).
  ⚠ Three Android-side defects were caught in review, each invisible to `flutter test`:
  the wrong data type (`SLEEP_ASLEEP` matches STAGES, not the session), `READ_SLEEP` declared
  in no manifest, and a permission-request function with no caller.
- ✅ **`enable_phase_arc` — FLIPPED 2026-09-05.** Display-only, no engine coupling. Taken
  first deliberately: it changes nothing about prescribed training, so it was the cheapest
  ×2 and it put `week_character` on screen before anything that alters load.
  ⚠ **It did NOT ship alone — the batch was SPLIT.** The week-4 deload-"why" line lives
  INSIDE the same widget, so the flip would have lit it too. Plan-review round 2 found the
  stamped `deload_reason_phase_<P>` is never deleted anywhere in `lib/` while a mid-phase
  regen re-stamps week 4 as `deload`, so the strip would render DELOAD above "Working week
  — you've recovered", permanently. That line now sits behind its own ship-dark
  `enable_deload_reason_line` and is Unit B, with its own ×2.
  ⚠ Three defects were fixed in the flip itself, none of them the flag: the fifth wave token
  `working` was unmapped; the label lookup trimmed while its fallback did not; and the
  `length < 2` guard let a 2-3 week blob render a strip whose clamped-to-4 highlight could
  mark no node at all. Also raised FOB-8 against OI-60 — the strip reads
  `getCurrentWeekNumber()` directly, so it is a seventh week-identity surface.

- **The order is forced by code, not preference.** `enable_readiness` had to flip FIRST:
  - `enable_triggered_deload`'s evaluator **early-returns** on readiness
    (`deload_evaluator.dart:56` — `if (!PlanEngineFlags.readinessEnabled) return;`; the
    ledger's `&& readinessEnabled` phrasing describes the effect, not the code shape) —
    so it does literally nothing until readiness is ON.
  - `enable_plateau_escalation` self-gates (`plateauedGroups` checks `readinessEnabled`).
  - `enable_volume_titration`'s **+1** direction needs positive readiness recovery evidence, so
    with readiness OFF it can only ever TRIM. Flipping it alone gives users a one-way volume cut.
- ⚠ **A data lag no review can shortcut.** Even with readiness flipped, `deload_evaluator.dart:173`
  requires **≥3 readiness rows inside a 14-day IST window** (`:170`) before the dependent flags can
  act; below that it returns `good: false` and keeps the deload (safe, but inert). So three of the
  thirteen sit dead for **at least two weeks** after any flip, waiting on check-in data only real
  users generate. "Flip all 13 at once" is therefore not merely risky — it is ineffective, and it
  destroys attribution: 13 simultaneous changes to prescribed load/volume/selection with one
  bug report and no way to isolate the cause. Attribution is the entire point of ship-dark.
- ✅ **`enable_equipment_exclusions` — FLIPPED 2026-08-05 (diagnose `e2d6b8`), so this issue is
  now TWELVE flags, not thirteen.** It was the exception: its *collection* UI shipped lit while
  its *consumption* stayed dark, so the app saved an equipment preference it then ignored — a
  live broken promise rather than a dormant feature. That promise is now kept. The counts and
  quotes above ("13", "thirteen") describe the pre-flip state and are left as the ledger's own
  wording; the live number is **12**. Related: OI-89 (its condition (a) closed with this flip),
  and OI-95 (the flip's kill-switch is reachable only in debug builds).
- ✅ **`exerciseIdHistoryEnabled` + `injurySubstitutePreferenceEnabled` + `crossPhaseVarietyEnabled`
  — FLIPPED 2026-09-16 (branch `oi53-batch1-flip`, record `docs/plan-reviews/oi53-batch1-flip.md`,
  ×2 review converged).** All three are bounded re-ranks of an already-safe candidate list (the
  injury/equipment filters run first and are unaffected by any of these three) — none can widen
  what a user is prescribed beyond what the pre-flip cascade could already produce, only change
  which already-eligible pick wins. `exerciseIdHistoryEnabled` is forward-only (new `exlog_*` rows
  start carrying a matchable `exercise_id`; a later kill-switch reverts the CODE path verbatim but
  does not retro-strip already-stamped ids — harmless, since an OFF resolver never reads them).
  Review found zero code-correctness issues across two independent rounds; both rounds' documentation
  findings (a stale flag-name cross-reference in `plan_engine/CLAUDE.md`, three untouched
  `docs/sot_registry.yaml` concept entries, and this board entry itself) are fixed in the same
  branch. `ship_dark_pending_review.yaml`'s three `pending:` entries move to `resolved:` in this
  branch's follow-up records commit, per this repo's established split-commit convention for that
  file. **6 remained at the time this bullet was written; superseded by Batch 2 below — 2 remain now.**
- ✅ **`gradedProgressionEnabled` + `sessionDetrainingCutEnabled` + `physiqueFocusBringupEnabled` +
  `adherenceGateEnabled` — FLIPPED 2026-09-16 (branch `oi53-batch2-flip`, ×2 review converged).**
  All four INCREASE prescribed load/volume or change the interactive UI (unlike Batch 1's bounded
  re-ranks), matching the founder's original "not the safe direction" ship-dark framing for each.
  `adherenceGateEnabled` is the most architecturally involved: it gates a `last_phase_profile`
  Hive write, a G5 faithfulness re-ranking gate, AND the actual `repeatContent`/`repeat` trigger
  computation at TWO independent call sites (`pro_phase_advance.dart`'s automatic low-adherence
  repeat, `graduation_screen.dart`'s explicit choice sheet). The automatic path re-checks the flag
  a SECOND, redundant time immediately before `_buildRepeatPins` (confirmed by mutation — neutering
  either check alone left the relevant test green; only neutering both reddened it). That trigger
  computation had NO behavioral test coverage before this batch — the pre-existing
  `repeat_phase_pinned_selection_behavioral_test.dart` tests the pinning MECHANISM directly
  (`pinnedExercisesByDay`) and never touches the flag; `repeat_content_scheduling_test.dart`
  covers the `last_phase_profile` write half only. Closed by a new
  `pro_phase_advance_behavioral_test.dart` group driving the actual gating decision end-to-end
  (real expired phase, real completion rate, real G5-matching baseline), mutation-proven. A
  second, unrelated stale comment was found and fixed in the same investigation:
  `workout_schedule_read_service.dart`'s `autoGenerateNextPhaseIfNeeded` doc called the
  `repeatContent` trigger "not yet wired" — it had been wired by Units 3-a2/3-b for weeks; the
  prose was never updated when they landed.
  **B-pass finding (2026-09-16), fixed same batch:** unlike the automatic path, the choice-sheet
  path had NO re-check at all — `runGraduationPhaseAdvance` took the user's already-made
  `repeat: true` choice and called through to `_buildRepeatPins` unconditionally, so a kill-switch
  flip during the human-time gap between the choice sheet opening and the tap was silently not
  honored, contradicting the flag's own "byte-identical when killed" guarantee. Fixed by moving the
  check into `_buildRepeatPins` itself — the ONE method both callers funnel through — so it is now
  genuinely universal rather than caller-dependent; mutation-confirmed (reverting the check reddened
  exactly the new graduation-path kill-switch test, nothing else). `ship_dark_pending_review.yaml`'s
  four `pending:` entries move to `resolved:` in this branch's follow-up records commit. **2 remain**
  (`volumeTitrationEnabled`, `plateauEscalationEnabled` — see the DATED FOUNDER DECISION above for
  why they were excluded).

## OI-514 — Delete the disable_goal_training kill switch and its OFF fixtures after the 3A device check

- **Status**: CLOSED · 2026-11-17 · branch `generator-killswitch-3a3c` · the commit carrying `closes-oi:` for this entry
- **Blocked on**: — (resolved: the founder's partial device check of 2026-11-17 covered 3A's reps; the founder moved the remaining t308 checks to OI-348 row A20 on 2026-11-17 and told the merge to proceed)
- **Verified**: 2026-11-17 — the switch and its OFF paths deleted (plan `docs/plans/2026-11-17-generator-killswitch-3a3c.md`); the two-tree oracle: every re-recorded OFF fixture of the other units recorded on 421cd2d2 (commit c16ce1ea) and reproduced byte for byte after the deletion; `generator_golden_test` unchanged; the goal-training gate compares against the frozen pre-3A baseline; the 8 crafted fixtures re-derived on the goal bands, each with a mutation
- **Identified**: 2026-11-15 · filed via mint_oi.sh from branch `generator-step3a`

**What it is.** Unit 3A (diagnose `675d02`, plan `docs/plans/2026-11-15-generator-step3a-goal-training.md`, founder d58-d65) ships the goal training (Cut / Maintain main-lift reps from `GoalReps`, the 10-15 accessory clamp, `_goalBands`, the 4-day Maintain quad-first Glutes credit, the Strength focus at the range floor with +30 s rest on H / M at 60+ minutes) default ON behind the kill switch `disable_goal_training` (`PlanEngineFlags.goalTrainingEnabled`, read by `goalTrainingFromProfile` into `SessionBudgetContext.goalTraining`, and by `weeklyBand(goalTraining:)`). Its OFF world is pinned by `test/fixtures/generator_golden_hashes_goal_training_off.json` (1,010 golden personas, main's hashes) through `test/plan_generator/goal_training_kill_switch_golden_test.dart`, and by the OFF side of `test/plan_generator/goal_training_gate_test.dart`. The older switches' OFF tests set it too (`lead_first_kill_switch_golden_test`, `loaded_wins_kill_switch_golden_test`, `balanced_week_kill_switch_golden_test`, `day_floor_kill_switch_test`, `test/helpers/day_floor_gate_lib.dart` `goalTrainingOff`), and five crafted allocator fixtures run on `Fx(goalTraining: GoalTraining.off)` (their expectations predate the goal bands). The d65 day-floor amendment (S8) is NOT behind the switch.

**Done when.** The founder's device check passes (a lose_fat intermediate plan shows main lifts at 8 / 6 / 8 reps by week and accessories at 10-15; a general_fitness plan shows 10 / 8 / 10 and fewer weekly sets than build_muscle; a build_muscle plan with the Strength focus at 60 minutes shows main lifts at their range floor and 30 s more rest), then one commit deletes the flag getter, `GoalTraining.off` / `enabled` (the focus stays), the `goalTraining` parameter of `weeklyBand` (the goal bands become the only bands), the fixture, the kill-switch golden test, the gate's OFF world, the switch's lines in the older OFF tests and `day_floor_gate_lib.dart`, and the `naming_conventions.md` row; the crafted fixtures are re-pinned on the goal bands. Inventory (review round 2, `git grep` of `GoalTraining.off`, `goalTrainingOff`, `disable_goal_training`, `goalTraining: false`, `goalTrainingEnabled` over `test/`): `Fx(goalTraining: GoalTraining.off)` at 8 sites (`day_floor_behavioral_test.dart` 3, `session_set_allocator_behavioral_test.dart` 2, `exercise_count_band_behavioral_test.dart`, `session_set_budget_consumers_test.dart`, `allocator_timed_hold_eviction_behavioral_test.dart`); `test/helpers/session_budget_fixtures.dart` (`Fx.goalTraining`); `test/helpers/day_floor_gate_lib.dart` (`goalTrainingOff`, the pins and OFF digests); the four older kill-switch OFF tests (`balanced_week_`, `lead_first_`, `loaded_wins_kill_switch_golden_test.dart`, `day_floor_kill_switch_test.dart`); `lead_first_gate_test.dart`; `generator_golden_test.dart` (header); `goal_training_gate_test.dart` and `goal_training_kill_switch_golden_test.dart` (deleted or reduced to ON); `goal_reps_behavioral_test.dart` (the switch cases: `GoalTraining.off`, `enabled: false`, `goalTraining: false`); `swap_exercise_rest_follows_incoming_archetype_test.dart` (writes the switch); `session_budget_test.dart` (`weeklyBand(goalTraining:)`); `balanced_week_behavioral_test.dart` (`goalTraining: false` in the credit table); `plan_audit/plan_audit_dump_test.dart` (`PLAN_AUDIT_DISABLE` and the band's `goalTrainingEnabled`). In `lib/`: `PlanEngineFlags.goalTrainingEnabled`, `GoalTraining.enabled` / `.off`, `weeklyBand(goalTraining:)`, `SplitResolver.quadPrimaryCreditsGlutes(goalTraining:)`, `GoalReps.base(enabled:)`. Blast radius `platform` (plan engine).

## OI-516 — Delete the disable_cardio_finisher_shown kill switch and its OFF fixture after the 3C device check

- **Status**: CLOSED · 2026-11-17 · branch `generator-killswitch-3a3c` · the commit carrying `closes-oi:` for this entry
- **Blocked on**: — (resolved: the founder's partial device check of 2026-11-17 covered 3C's finisher days; the founder moved the remaining t308 checks to OI-348 row A20 on 2026-11-17 and told the merge to proceed)
- **Verified**: 2026-11-17 — the switch and its OFF branches deleted in the same commit as OI-514 (same plan); gates that measured another unit use `CardioFinisher.debugReserve = false` and reproduce their base-tree digests
- **Identified**: 2026-11-16 · filed via mint_oi.sh from branch `generator-step3c`

**What it is.** Unit 3C (diagnose `f3c9a6`, plan `docs/plans/2026-11-16-generator-step3c-cardio-finisher.md`, founder d56, d61, d74-d79) ships the shown, injury-safe, timed cardio finisher behind `disable_cardio_finisher_shown` (`PlanEngineFlags.cardioFinisherShownEnabled`, default ON). Set, the engine builds today's finisher (no round rest, injuries ignored, nothing reserved) and no screen shows one.

**Done when.** After the device check: the switch, its OFF branches (`CardioFinisher.plan`'s `!enabled` path, `FinisherShowContext.enabled`), `test/fixtures/generator_golden_hashes_finisher_off.json`, `finisher_kill_switch_golden_test.dart` and the switch lines the gates set for their OFF worlds are removed in one batch (CLAUDE.md §4.6 step 4); `CardioFinisher.debugReserve` stays (a test seam). Gates that measure another unit and set the switch (`goal_training_gate_test`, `weekly_minimum_gate_test`, `oi489_timed_hold_real_engine_test` Ruling 5c, `repeat_minutes_gate_lib.dart`, and `day_floor_gate_lib.dart` for its main-equal OFF digest and pins) re-record their digests in the finisher world in that batch.

## OI-191 — target_weight_kg can contradict the chosen goal's direction, making the reach-your-goal projection false (P2)

- **Status**: CLOSED · 2026-11-18 · branch `oi191-goal-target` · the commit carrying `closes-oi: OI-191`
- **Blocked on**: — (resolved: plan `docs/plans/oi191-goal-target-weight.md`, diagnose `b5d2e8`; the device check of the Edit Profile and coach doors is on the board row of the batch memory)
- **Verified**: 2026-09-13 — reproduced live on the newly-created Play Store review account
  (`googleplay-review@icanbefitter.com`, `public.user_profile`: `current_weight_kg=75`,
  `target_weight_kg=71`, `primary_goal='build_muscle'`) and confirmed by reading all 4 files
  below directly, not from a subagent summary.
- **Identified**: 2026-09-13 · founder noticed the account's own goal/target combo looked
  backwards while spot-checking the onboarding flow, asked "goal is also to reduce weight
  right? check."
- **What**: two writers save `target_weight_kg` with zero cross-field validation against
  `primary_goal`:
  - `lib/features/onboarding/screens/stats_screen.dart` `_onCalibrate` (~line 387-424) —
    seeds the field goal-aware (`build_muscle` → current+3kg, `lose_fat` → current-5kg,
    `recomp` → current-2kg; the comment at line 42-46 spells this out), but it's a free
    `TextEditingController` and the submit handler validates only that weight/height parse
    as numbers. A user can overwrite the sensible seed with anything.
  - `lib/features/profile/screens/edit_profile_screen.dart` (`target_weight_kg` write at
    line 1825) — same gap, second door: a user can set a sensible target during onboarding,
    then contradict it later via Edit Profile with no warning either.

  Three independent render sites then trust the raw, unvalidated pair and produce an actively
  false projection when goal-direction and target-direction disagree:
  `lib/features/profile/screens/profile/nutrition_targets.dart:15-31`,
  `lib/features/nutrition/screens/nutrition_screen.dart:520-548` (`_projectionLine`),
  `lib/features/profile/screens/profile/pace_detail_sheet.dart:5-13` — all three gate on
  `goal ∈ {lose_fat, build_muscle}` + both weights present + gap > 0.1kg, then call
  `BmrCalculator.projectGoalDate` (`lib/core/utils/bmr_calculator.dart:258-288`), which computes
  `gap = (currentKg - targetKg).abs()` — an **unsigned magnitude**, blind to which direction the
  diet is actually pushing the user.
- **What this does NOT affect**: the calorie/macro numbers themselves. Checked
  `BmrCalculator.calculateTargets` specifically — for `goal == 'build_muscle'`,
  `target_weight_kg` is never read at all; it's consulted only inside the `goal == 'lose_fat'`
  branch, to pick the protein baseline. So a contradictory target doesn't corrupt the diet
  prescription, only the projection text describing it.
- **Consequence**: a user on a `build_muscle` surplus (weight trending up) with a target below
  current sees "At this pace, you'll reach 71 kg on \<date\>" — a promise the prescribed diet
  cannot keep, since the diet is moving them the opposite direction. Symmetric failure exists
  for `lose_fat` + a target set above current. Not hypothetical to this one test account: any
  real user who mistypes or misunderstands the target-weight field the same way hits the
  identical wrong message.
- **Bug-history check**: grepped `docs/diagnoses/INDEX.md` + `open_issues.md` +
  `closed_issues.md` for `projectGoalDate` / target-goal direction conflicts — no hits. Not a
  recurrence of the existing onboarding-calc-drift class (c3f2d8/f1b6d4/f19a7c/c7a1f5), which are
  all preview-vs-commit or missing-input bugs, not a direction contradiction.
- **Fix shape (not decided, sketched for whoever picks it up)**: (a) validate at both writers —
  block or auto-correct a contradictory target before save; needs enforcing at TWO sites, and a
  third if any other writer of this field is found; or (b) make `projectGoalDate` (or its 3
  call sites) direction-aware — suppress or reword the projection when direction disagrees with
  goal, so a bad input degrades gracefully instead of lying. (b) is a single-point fix versus
  (a)'s multi-writer enforcement, but is a genuine design call, not decided here.
- **Blast radius**: `feature` — UI/calc-only, no schema/migration/payment/auth/sync path
  touched (per `docs/blast_radius.yaml`'s account-tier trigger list, none apply).
- **Related**: none of the existing calorie-drift diagnoses; found while investigating a
  founder observation on the same test account that also produced
  [[feedback_mistake_subscription_status_vs_subscriptions_table]] (unrelated mechanism, same
  investigation session).
- **Resolution (2026-11-18)**: the pair is now validated and kept consistent at EVERY door that changes the goal. The shared rule lives in `lib/features/onboarding/target_weight_check.dart` (Cut strictly below current, Build strictly above, Maintain within 3 kg; an empty or non-positive target is missing). Edit Profile prefills the onboarding seed when a goal change breaks the target, and Save refuses a contradictory pair with the onboarding popup. The coach `switchGoal` writes goal, seeded target and the recomputed calorie / protein targets in one owner-checked write and previews both. The date projections (Nutrition, Profile targets, pace sheet, Weekly Report callout, Journey ETA) ask the same rule. Correction to the text above: the calorie and macro numbers DO follow the goal only on Edit Profile before this batch; the coach door left them stale (the "What this does NOT affect" paragraph covers the numbers a contradictory target changes, not a goal change). The Weekly Report's Maintain wording is OI-518.

## OI-518 — Weekly Report weight card treats Maintain as a gain goal: wrong on-track warning and a projection date to a hold-weight target

- **Status**: CLOSED · 2026-11-18 · branch `oi518-maintain-callout` · the commit carrying `closes-oi: OI-518`
- **Blocked on**: — (resolved: plan `docs/plans/oi518-maintain-callout.md`, diagnose `8b48f1`; the device check of the Weekly Report card on a Maintain profile is on the board row of the batch memory)
- **Verified**: 2026-11-18, source only: `lib/features/profile/screens/reports_screen.dart` `_buildProjectionCallout` read directly; not run on a device.
- **Identified**: 2026-11-18 · found while investigating OI-191; founder asked for it as its own OI.
- **What**: the Weekly Report's weight-trend card decided "moving the right way" with `goal.contains('lose')`, so every goal that is not Cut read as "wants to gain". For Maintain (`general_fitness`, target within 3 kg of current) a small drift down showed "Adjust your nutrition to stay on track" (orange warning) and a drift up showed "At current rate, you'll reach <target> kg in ~N weeks (around <month year>)" as if the user were building.
- **Resolution**: a Maintain goal is judged by the DISTANCE of the last weigh-in to the target (the 3.0 kg window `kMaintainWindowKg`, integer tenths), never by trend, and never gets a date: `onTarget` reads `Holding the line · 1.2 kg from your 75 kg target` (green), `offTarget` reads `3.4 kg above your 75 kg target · adjust your nutrition to hold the line` (orange). The pure rule `projectionCalloutKind` (`lib/features/onboarding/target_weight_check.dart`) gained the two kinds and `weightGapTenths` (the one gap expression, shared with `validateTargetWeight`); the words are `lib/core/copy/weight_callout_copy.dart`; the callout left `ReportsScreen` as `WeightProjectionCallout` (`lib/features/profile/widgets/weight_projection_callout.dart`, `goal` required, exhaustive switch). Found on the way and fixed in the same function: a flat Cut / Build series with the target exactly 0.5 kg away divided by a zero rate and threw inside `build`; it now shows no callout.
- **Regression tests**: `test/contracts/maintain_weight_callout_behavioral_test.dart`, `test/onboarding/target_weight_check_test.dart`, `test/contracts/weight_callout_copy_test.dart`, `test/contracts/projection_gate_single_source_test.dart`; 15 mutants, every one reddened at least one test (record in the diagnose doc).
- **Blast radius**: `account` by path (the shared rule is read by Edit Profile and the coach door); the behaviour change is one display widget.
- **Related**: OI-191 (the same card, other half; diagnose `b5d2e8`).

## OI-517 — Diet chart: Portions / Grams display toggle (4th control) and a per-food weight and unit audit

- **Status**: CLOSED · 2026-11-19 · PRs #298 (feature) and #300 (switch polish) · the commit carrying `closes-oi: OI-517`
- **Blocked on**: — (resolved: plan `docs/plans/diet-grams-toggle.md`, record `docs/plan-reviews/diet-grams-toggle.md`, B-pass `docs/reviews/diet-grams-toggle-bpass.md`; the on-device check is row A21 of OI-348)
- **Verified**: never
- **Identified**: 2026-11-17 · filed via mint_oi.sh from branch `diet-chart-v3`

**What it is.** Founder idea 2026-11-17 (Diet chart v3 brainstorm). The Diet chart shows portions only ("1 cup", "2 idli", "1 roti"); the founder wants a user choice between a **Portions** view and a **Grams** view (raw weight), as a 4th control in the settings row under the title (food type, strategy, supplements, + this one). Counted foods stay counted ("2 eggs"), and macros are always taken from the food row.

**Measured at filing (assets/data/food_database.json, 1444 rows).** Every row already has `standard_serving_g` (0 missing) and per-100 g macros, so a gram figure for a plan item is `servingG` x portion with no new data. What is NOT settled: 462 rows have a countable serving ("1 samosa"), 773 a volume or vague one ("1 cup", "1 serving"), 209 a gram/ml one; the catalog (170 rows) splits 59 countable / 102 volume / 9 gram. 126 row names say "cooked" and 48 "raw", so "raw weight" is ambiguous (uncooked vs just grams): the founder's wording needs a ruling, rice 100 g cooked is not 100 g dry.

**Done when.** (1) The founder rules cooked vs raw, and which foods are counted (egg, roti, idli, samosa) vs weighed (chicken, paneer, rice). (2) Each catalog row (and every row the Diet chart "Search any food" picker can return) carries an explicit weight basis and a unit kind, audited row by row, not inferred from the description text. (3) The Grams / Portions toggle (stored per user, Hive profile key) switches every plan row, the swap sheet, the portion picker and the PDF, with a test that the macros are identical in both views. (4) The portion picker built in Diet chart v3 already takes grams as input, so this issue only adds the display and the audit. Related: Diet chart v3 plan `docs/plans/diet-chart-v3.md`.
- **Outcome**: Portions / Grams view shipped: switch in the calorie card, one `diet_serving_view` profile key (existing = Portions, new = Grams), 145 liquid rows marked `weight_unit: "ml"` (seed v9), five readers through `servingLabel`. SoT concepts `diet_serving_view`, `food_weight_unit`.


## OI-479 — AI Coach 'Clear conversation' menu item does nothing: onSelected only invalidates chatHistoryProvider, whose build re-reads every row from coachBox

- **Status**: CLOSED · 2026-11-19 · PR #257 (merge 0b87f5bb, 2026-11-12) · the commit carrying `closes-oi: OI-479`
- **Blocked on**: — (resolved: migration 177 applied and ledgered in `backups/applied_migrations.json`, PR merged; the on-device check is row A23 of OI-348, moved there by the founder 2026-11-19)
- **Verified**: 2026-11-06, by reading (nothing run): `lib/features/ai_coach/screens/ai_coach/compact_header.dart:130-132` (`case 'clear': ref.invalidate(chatHistoryProvider);`, byte-identical at `d27bf032`), `lib/features/ai_coach/providers/ai_coach_provider.dart:167-190` (`ChatHistoryNotifier.build` loops `coachBox.keys` and rebuilds the list from Hive), and `git grep -n -iE "coachBox\.(clear|delete|deleteAll)|clearChat|clearHistory|clearConversation" -- lib` returns only `lib/shared/repositories/user_repository.dart:1212` (the account wipe).
- **Identified**: 2026-11-06 · filed via mint_oi.sh from branch `telegram-surface-off`; found by the OI-466 B-pass (a fresh Sonnet reviewer; pre-existing, not caused by that batch)

**What.** The AI Coach three-dot menu offers `Clear conversation`. Choosing it only calls `ref.invalidate(chatHistoryProvider)`. Invalidating the provider makes it rebuild, and the rebuild re-reads every chat row from the local `coachBox`, so the conversation comes back exactly as it was and nothing is cleared. Nothing else in `lib/` clears or deletes chat rows except the whole-account wipe. After OI-466 removed the Telegram switch, this is the only menu entry a PRO account has (a free account also has `Upgrade to PRO`), so the menu now consists of one item that does nothing for them. The new `test/contracts/telegram_surface_removed_test.dart` pins that the entry EXISTS and is wired to its `case`; it does not claim it works.

**Why it is not fixed in OI-466.** "Clear" has no single obvious meaning here: deleting local rows alone would be undone by a cloud restore if the chat rows are backed up (not investigated here), and deleting cloud rows is a Destructive call. That is a product decision plus a sync/restore design, not a Telegram removal.

**Options for the founder (pick one):** (a) clear the local `coachBox` chat rows (keep the `coaching_notes` singleton) and make sure a restore does not resurrect them; (b) clear local and cloud; (c) remove the menu entry until (a) or (b) is wanted. The app is not live (testers only), so there is no user-facing urgency.

**Acceptance:** the item either clears what the decision says (behavioral test: write chat rows to a real Hive box, trigger the action, read the box and the provider back, and, for (a) and (b), run a restore and assert the rows stay gone) or is removed and `coachHeaderMenuItems` and its pin in `test/contracts/telegram_surface_removed_test.dart` are updated in the same change.

Added 2026-11-12 (founder decisions, plan `docs/plans/2026-11-12-oi479-clear-conversation.md`, diagnose `5970aa`):
D1 clear = HIDE, never delete (cloud chat rows feed coach memory, the weekly report and server jobs; a local delete
comes back on restore); D2 the coach's short-term history starts fresh, long-term memory kept; D3 today's unresolved
completion tile stays until the day is done; D4 the clear time syncs to the cloud (`user_preferences.coach_chat_cleared_at`,
migration 177, RPC `raise_coach_chat_cleared_at`); D5 semantic recall of past conversations kept (no Edge Function
change). Implemented on branch `oi479-clear-conversation` (plan converged after three review rounds). Done when:
migration 177 applied live and ledgered, the PR merged, and on a device: clear the chat, the thread empties, the coach
does not refer to the hidden turns, and after a sign-out and sign-in (online) the thread stays empty.
- **Outcome**: Clear conversation hides the thread (a synced clear time, never a delete); diagnose `5970aa`.

## OI-173 — no cold-start weight estimate: a brand-new user, every free user, and any newly-introduced exercise get NO weight guidance at all (P2)

- **Status**: CLOSED · 2026-11-21 · declined by the founder (no code change) · the commit carrying `closes-oi: OI-173`
- **Blocked on**: none — founder approved 2026-09-06 as free for all tiers. Needs its own small design decision (what seeds the first estimate) before speccing
- **Verified**: 2026-09-06 — `plan_generator.dart:234` (`if (weights == null && phase >= 2)`); `progression_resolver.dart:169` (`if (top == null) continue;`); `periodization_engine.dart:112-117` (`suggestedWeight`/`weightCue` set ONLY when `previousWeights` holds the key); `exercise_card.dart:91` (the active-workout prefill needs `lastPerf.lastWeight`)
- **Identified**: 2026-09-06 · split out of OI-166's brainstorm at founder's direction. It is a NEW FEATURE, never shipped — not a bug — so scoping it separately is a product-scope split, **not** a §4.2 deferral. OI-166 must not depend on it
- **Symptom — three faces, one cause**:
  1. **A brand-new user** has no `exlog_*` history, so every exercise is skipped by `progression_resolver.dart:169` and the weight field is blank
  2. **Every free user, forever** — not because his logs are missing but because the whole progression stage is gated `phase >= 2` and a free user is phase 1 only. His logs are never consulted at plan time at all
  3. **Any newly-introduced exercise, for any tier** — e.g. a PRO user switching goal in week 4 gets new movements with no history, so they are skipped exactly like a new user's
- **Today's actual behaviour, for the record**: sets/reps come from the periodization wave for everyone; `suggested_weight` is PRO-and-phase≥2 only; the active-workout card prefills `lastWeight × effectiveLoadFactor` for everyone **but only once history exists**. So the gap is precisely the FIRST session of any exercise — where a beginner is least equipped to guess and most at risk
- **Founder decision**: free for all tiers. Reason: zero infrastructure cost — no AI, no Edge Function, no API; pure local Dart over Hive (coding rule 8). In practice this means lifting the `phase >= 2` gate at `plan_generator.dart:234` so phase 1 gets plan-time weights too
- **Two candidate designs (founder offered both; not yet chosen)**:
  1. Recommend from day 1, seeded from onboarding (experience level / bodyweight / goal). Covers all three faces above
  2. Leave week 1 blank and calibrate from week-1 logs. ⚠ This is roughly today's behaviour already (the prefill does it at training time), and it structurally **cannot** cover face 3 — an exercise introduced in week 4 has no week-1 history to calibrate from
- **Open before speccing**: what the exercise library actually carries (load metadata? archetype tagging?) versus deriving purely from onboarding fields — **not yet investigated, do not assume**
- ⚠ **Safety**: recommending a load to someone who has never lifted carries real injury risk. A cold-start estimate must be deliberately conservative and framed as a starting point, not a prescription
- **Outcome**: founder decision 2026-11-21: NO cold-start weight estimate. A brand-new user, a free user and any first-time exercise keep the blank weight box and log their own first comfortable weight; from then on the last logged session drives the prefill. Why: a guessed load for someone who has never lifted carries injury risk, and there is no calibration data (live read-only check 2026-11-21: 5 tester accounts, no real beginner, one woman entry, some stored weights look like summary-row aggregates, OI-307). The `phase >= 2` gate in `plan_generator.dart` stays as it is. Nothing was built; the design questions above are moot.


## OI-353 — Plan suggested_weight (ProgressionResolver) is never read by the Active Workout screen

- **Status**: CLOSED · 2026-11-21 · resolved as option (a), documentation only · the commit carrying `closes-oi: OI-353`
- **Blocked on**: none (pick up after the `active-workout-log-exercise` batch, founder 2026-10-18)
- **Verified**: 2026-10-18 - by code read: the plan engine stamps `suggested_weight` / `weight_cue` (`lib/shared/repositories/plan_engine/models.dart` ~:168-233, `periodization_engine.dart` ~:111-117; ProgressionResolver, phase 2+). Outside plan_engine the only readers are `lib/features/ai_coach/widgets/log_workout_sheet.dart:139` and dev tools (`simulation_service.dart`, `plan_xls.dart`). `lib/features/train/**` never reads it: the card prefill uses the first set of the last logged session (`train_provider.dart` `_getLastPerformance` ~:63-116) and the TRY hint is last weight + 2.5 kg.
- **Identified**: 2026-10-18 · filed via mint_oi.sh from branch `active-workout-log-exercise`

Source: found while planning the Active Workout redesign. Possible writer/reader drift (see `docs/sot_registry.yaml`, `lib/features/train/CLAUDE.md`), or intended behaviour (last session's actual as the prefill) that is simply undocumented.

Impact: the graded, Epley-capped progression prescription reaches only the AI coach log sheet; a phase 2+ user never sees it on the workout screen, and the TRY hint can disagree with the plan.

Fix options (to be planned, not decided): (a) document that last-session values are authoritative and retire the unused plan field from the Train contract; (b) feed `suggested_weight` into the prefill / TRY hint for phase 2+. Do not touch `plan_generator.dart` (rule 14). Needs a diagnose-doc and a behavioural test if (b).
- **Outcome**: resolved as option (a), founder 2026-11-21. The Active Workout screen reads only the last logged session (the prefill is that session's first set weight x `effectiveLoadFactor`, the `TRY:` line is that weight + 2.5 kg); `lib/features/train/**` never reads the plan's `suggested_weight`. This is now written down in `lib/features/train/CLAUDE.md` (row `active_workout_weight_prefill`). The plan field is NOT deleted from the engine: `models.dart`, `periodization_engine.dart`, the AI coach `log_workout_sheet.dart` (`:139`) and the dev tools still read it, so removing it would be a plan-engine change with no benefit here. No code changed.

## OI-435 — Scorecard progression dimension is a binary one-set proxy: 75 of 213 families fail it on the 914-row library (each by 1 set at phase 1 to 2), so progression fell 100.0 to 62.9 and overall 86.1 to 81.1 with no user-visible change

- **Status**: CLOSED · 2026-11-21 · obsolete: the scorer was deleted · the commit carrying `closes-oi: OI-435`
- **Blocked on**: none
- **Verified**: 2026-10-26 - by running the scorecard matrix on the Batch C1 tree and a throwaway probe over the same plans (output kept with the batch's evidence, not committed). `plan_scorecard.dart:287-321` (`computeProgression`) groups the personas into families `goal|equipment|days|experience|injury`, sums the library `default_sets` of every picked exercise per phase (1, 2, 6) and scores the family 100 only if the totals never fall (tolerance 0.001), else 0. On the 285-row library every family scored 100 (0 of 606 personas at 0). On the 914-row library 225 of 606 personas score 0, which is 75 of 213 families, and every failure is the phase 1 to phase 2 step. The sizes: `build_muscle|home_dumbbells|3|intermediate` 82 to 81 sets, `build_muscle|basic_gym|3|intermediate` 87 to 86, `build_muscle|basic_gym|5|beginner` 75 to 74, `build_muscle|basic_gym|5|intermediate` 109 to 108: one set in a hundred, and phase 6 then rises by 22 to 66 sets over phase 2 in those four families.
- **Identified**: 2026-10-26 · filed via mint_oi.sh from branch `library-batch-c`

**The defect.** The scorecard's `progression` dimension is a binary test on a proxy. The proxy is the sum of each picked row's `default_sets`, which is what the selector picks, not the set count the periodization prescribes (`volume_titration.dart:43-46` says the same of the volume bands: the scorecard scores "a `default_sets` selection proxy"). It moved when the library grew for a reason that has nothing to do with progression: the 629 new rows carry `default_sets` 3 (mean 3.00 over the 2,183 picks the matrix makes of them) while the older rows the matrix picks average 3.57 over 17,363 picks, and in phase 2 (when `foundationalOnly` ends) one 3-set row displaces one 4-set row. The result is `progression` 100.0 to 62.9 and `overall` 86.1 to 81.1, from this dimension alone: over coverage, balance, volume and realism together (personalization and safety stay 100) 416 personas rose and 121 fell (410 and 121 beyond 0.2), `coverage` +0.2, `balance` 0.0, `volume` +1.3, `realism` +5.8, fallback picks 2,864 to 1,679. Batch C1 regenerated `baseline_scorecard.json` and `baseline_plans.md` with these numbers so the gate (`scorecard_gate_test.dart`, `overall >= baseline - 0.05`) passes against an honest baseline; it did not change the scoring.

**Why it matters.** A baseline whose `progression` is 62.9 hides the next real progression regression under a number already low, and `overall` is the figure the gate watches. No user-visible change was found: the matrix cannot see the real periodization, and the real engine's weekly sets come from the wave, not from `default_sets` sums.

**Fix shape.** Score the family on the prescribed sets (the `PlannedExercise.sets` after periodization, which the matrix does not run) or give the test a tolerance that a one-set swap cannot cross (for example, a fall of more than 2 percent of the week's sets), then re-baseline and show `progression` back near 100 on the 914-row library.

**Done when.** The scorer is changed; a test builds a family whose phase 2 total is 10 percent below phase 1 and shows it scores 0, and the 75 one-set families score 100; `baseline_scorecard.json` is regenerated and the diagnose doc of that batch names the before and after. Blast radius: `feature` (test tooling only).
- **Outcome**: obsolete, closed with no fix. Unit 1B-F (`e93d7278`, 2026-11-11, OI-489) deleted the scorecard (`test/plan_generator/plan_scorecard.dart`, `scorecard_gate_test.dart`, `generate_baseline.dart`, `baseline/baseline_scorecard.json`, `baseline/baseline_plans.md`), so the `progression` dimension this entry describes no longer exists and there is no score to fix. Verified 2026-11-21 on `origin/main`: `git ls-tree` shows none of those files and `git grep computeProgression` finds nothing. NOT checked: whether the current core-list gates cover a phase-to-phase set-volume drop; if that is wanted it is a new entry, not this one.

## OI-520 — A Dependabot pub PR regenerates pubspec.lock under an SDK other than the pinned Flutter 3.41.4 and nothing in CI notices, because CI re-resolves with a plain flutter pub get

- **Status**: CLOSED · 2026-11-22 · option (a), implemented as pub get + a tracked-file check + git diff rather than the literal flag · the commit carrying `closes-oi: OI-520`
- **Blocked on**: none
- **Verified**: 2026-11-21 against `main` `20c0e40b`: `flutter pub get --enforce-lockfile` exits 0 on the lock `main` held at `2c2b3496` (before the Dependabot PRs) and exits 65 ("Would change 31 dependencies") at `a6c1825d` (the PR #20 merge) and on the committed lock since, and exits 0 on the regenerated lock of branch `lock-resolve-3414`; the committed lock asks for `riverpod` and `flutter_riverpod` 3.4.3, which pub.dev lists with `sdk: ^3.12.0` while Flutter 3.41.4 bundles Dart 3.11.1, so the file was written by a resolver that accepts Dart 3.12 (inferred from the pub.dev API, not recorded in the lock, whose own `sdks.dart` still reads `>=3.11.1 <4.0.0`; Dart 3.12 is not the pinned toolchain); the committed lock also contradicts itself (`sdks.flutter` `>=3.38.4` while it carries `image_picker` 1.2.4 and `onesignal_flutter` 5.8.0, whose pubspecs declare `flutter: ">=3.41.0"`) and carries `analyzer` 14.7.0 although `.github/dependabot.yml:33-34` ignores `analyzer`; it also asks for `meta` 1.19.0 where the SDK's own `packages/flutter/pubspec.yaml:18` pins `meta: 1.17.0`; the commits that changed the lock were authored by `dependabot[bot]` (PRs #20, #21 and #9, all merged 2026-11-21, a Saturday; the lock-changing commits are dated 03:55, 03:57 and 04:47 UTC that day, and the branch names `dependabot/pub/image_picker-1.2.3` and `dependabot/pub/onesignal_flutter-5.6.7` carry older versions than the commits they merged, so a Dependabot rebase also regenerates the lock; when each PR was opened is not established); CI stayed green because every job runs a plain `flutter pub get` (`.github/workflows/test.yml:60,144,321,436,533,618`) and `scripts/vercel_build.sh:41` does the same; `.github/dependabot.yml:13-19` runs the pub ecosystem weekly on Mondays at 06:00 IST, so the next scheduled run is 2026-11-23
- **Identified**: 2026-11-21 · filed via mint_oi.sh from branch `lock-resolve-3414`

**What it is.** Dependabot rewrites `pubspec.lock` with its own resolver, and the Dependabot exemption of the merge gate checks the branch prefix, the commit authors and that every changed path is a manifest (`scripts/check_plan_review_record_exists.dart:611-621`, `scripts/plan_review_record_lib.dart:189,200-202`), and nothing about whether the lock still satisfies the pinned SDK. A lock that Flutter 3.41.4 cannot honour passes every CI job, because each job re-resolves, so the first symptom is a dirty working tree after `pub get` on a developer machine (a build, a pre-push analyze, a worktree that then fails `retire_worktree.dart`). Branch `lock-resolve-3414` re-commits the lock the pinned SDK resolves; this entry is the recurrence guard that branch does not add.

**Done when.** One of: (a) CI runs `flutter pub get --enforce-lockfile` on the pinned SDK so a lock that would change fails the PR (a new gate, with the mutation proof of CLAUDE.md §4.4 rule 24, and the Dependabot exemption must keep working for a manifest-only PR); (b) the Dependabot pub configuration is changed so it cannot regenerate the lock outside the pinned SDK; (c) the founder states here that the lock is regenerated by hand after each Dependabot pub merge. Close with the commit of the chosen guard.
- **Outcome**: option (a), chosen by the founder on 2026-11-22 ("Yes, add CI check"), implemented in PR 317 as the step `Verify pubspec.lock is unchanged after pub get (OI-520)` of the required `Analyze` job, NOT as the literal `--enforce-lockfile` flag. Measured on Flutter 3.41.4, the flag exits 0 on a metadata-only drift and on an added `collection: any`, and a following plain `pub get` then dirties the lock. The step runs `flutter pub get` and then `git ls-files --error-unmatch -- pubspec.lock && git diff --exit-code -- pubspec.lock`; the first half exists because `pub get` regenerates a deleted lock untracked and `git diff` ignores an untracked file (measured exit 0). Proven on a real runner: red on a pre-PR-314 lock (throwaway PR 319, flag version), on an edited `sdks` floor (PR 320) and on a deleted lock (PR 321), green on the good lock (runs 44990058448, 44993118794, 44998296576, all five required jobs); the three throwaway PRs were closed unmerged. `test/contracts/ci_lockfile_enforced_test.dart` (71 cases: a hand-written reader that fails closed on any line it cannot parse, 61 in-memory mutants, 7 controls, the required-check list read by importing `requiredSuccessJobs`) pins the step and the job around it; 55 real mutations of the test's own helpers and of the workflow reddened it exactly as intended, 0 survivors (plan F14). No `scripts/check_*.dart` gate was added, so the rule 24 ledger does not apply. Cost: a Dependabot pub PR whose lock `pub get` would change goes red and cannot be repaired on its `dependabot/*` branch, because a human commit there loses the merge gate's Dependabot exemption (`scripts/check_plan_review_record_exists.dart:611-619`); the routes are a normal-named branch with a platform-tier plan-review record, moving the Flutter pin everywhere in one batch (`scripts/check_ci_flutter_version.dart` pins the literals), or a Dependabot `ignore` rule (`docs/architecture/hooks.md`, section "CI lockfile guard"). A merge through the GitHub web UI is NOT blocked, because `main` has no required status checks and only `scripts/safe_pr_merge.sh` reads the check. NOT covered: a `pubspec.lock` that is a symlink (UNVERIFIED, this Windows machine cannot create one), and the plain `pub get` of the five other jobs (they run on whatever lock the `Analyze` job has just accepted).


## OI-523 — Library v28: drop the Forward Lunge -> Reverse Lunge alias (and decide the Donkey Calf Raise alias) before OI-507's alias stage ships

- **Status**: CLOSED · 2026-11-24 · the lunge alias removed (library v28, migration 183, applied live 2026-11-24); the Donkey Calf Raise alias KEPT · the commit carrying `closes-oi: OI-523`
- **Blocked on**: none
- **Identified**: 2026-11-23 · filed via mint_oi.sh from branch `oi507-formcues`
- **Identified**: 2026-11-23 · filed via mint_oi.sh from branch `oi507-formcues`

**What it is.** Unit B of OI-507 (plan `docs/plans/2026-11-23-oi507-formcues-followups.md` section 6). OI-507's alias stage makes `getFormCues` answer a name through `name_aliases`. Two alias rows would then give the WRONG movement's cues: `Forward Lunge -> {Reverse Lunge}` (the true reverse lunges are Barbell/Dumbbell Rear Lunge; recorded decision E144, Batch C2a) and `Bodyweight Standing Calf Raise -> {Donkey Calf Raise}` (E053 merged by Library Batch S1b-3; a donkey calf raise is bent-over). Founder decision 2026-11-23: remove the lunge alias so "Reverse Lunge" answers `found: false` and the coach uses general knowledge. The donkey alias is put to the founder at the start of this unit.

**Done when.** Own branch `oi507-lunge-alias`, own plan and review rounds: change `REPLACEMENT.E144.alias` in `scripts/library_batch_c2_removals_gen.js:50`, regenerate `scripts/data/library_batch_c2_removals.json`, re-run the importer (`scripts/add_library_batch_c_v15.js:297-302` derives `name_aliases`; a bare JSON edit would drift), update the contract tests that pin the alias (at least `library_batch_c2_removals_file_test.dart`, `exercise_library_merge_contract_test.dart`, `library_batch_c2_name_readers_test.dart`, `exercise_alias_lookup_behavioral_test.dart`, `library_batch_c_rows_contract_test.dart:46-52`, `exercise_library_cloud_tuples_match_test.dart`), bump `_exerciseLibraryVersion` 27 to 28 (`lib/core/services/seed_service.dart:189`) with a v28 upgrade behavioural test (pattern `library_seed_v24_upgrade_behavioral_test.dart`), mint the re-seed migration with `sh scripts/mint_migration.sh <slug>` (UPSERT of all 870 rows, `Destructive?: yes`, inline rollback restoring the alias) with its `backups/applied_migrations.json` entry, and apply it live on its own explicit founder go. **BINDING ORDER:** this unit merges and its migration is applied live BEFORE OI-507's unit A merges to main or `ai-proxy` is deployed. Client effect (tester-only, app not live): the Hive name "Reverse Lunge" in an old template or log stops resolving to Forward Lunge (`exercise_repository.dart:45`).
- **Outcome**: Scope narrowed by the founder on 2026-11-23: only the lunge alias was removed. The Donkey Calf Raise alias is KEPT, because removing it would break the client name lookup for old plan rows, 4 logged sets, the OI-147 merge decision, its pinning tests and migration 175. Delivered in PR 331 (branch `oi507-lunge-alias`): `REPLACEMENT.E144.alias` false in `scripts/library_batch_c2_removals_gen.js`, the removals JSON regenerated, G3470 loses `name_aliases` in `assets/data/exercise_library.json` (`add_library_batch_c_v15.js --check` green), `_exerciseLibraryVersion` 27 to 28 with `test/contracts/library_seed_v28_upgrade_behavioral_test.dart`, and re-seed migration 183 (UPSERT of 870 rows, one changed tuple, `Destructive?: yes`, inline rollback). Applied live on the founder's explicit go ("Go", 2026-11-24) through `.claude/apply_migration_via_api.js`: HTTP 201; afterwards 934 rows, 870 active, 13 active rows with an alias, G3470 `name_aliases` NULL, and the fingerprint of the 870 active rows equals the pre-apply fingerprint once G3470's alias is put back, so only that tuple changed. Accepted consequence (CLAUDE.md section 1, app not live): the name "Reverse Lunge" is stored in 4 stale testing-account saved plans (`user_progress.plan_json`) and possibly in on-device Hive rows; those slots lose cues, media and lookups, and the readers skip them without an error. This entry was copied from unit A's board (branch `oi507-formcues`); unit A drops its copy before it syncs with main.

## OI-507 — getFormCues follow-ups: stage 2 has no tie-break, ilike wildcards are not escaped, the tool never reads name_aliases, and 10 logged sets name a retired-only exercise

- **Status**: CLOSED · 2026-11-24 · unit A (PR 329) merged, `ai-proxy` v112 deployed on the founder's explicit go, post-deploy smoke passed · the commit carrying `closes-oi: OI-507`
- **Blocked on**: none
- **Verified**: 2026-11-14: live read-only on `dedsavbjuwgarrhphgnl` (870 active rows, 0 unique indexes on `exercise_library.name`, 0 active same-name pairs, `%squat%` matches 68 active rows, `ilike '%%%'` matches all 870, 848 `workout_log_sets` rows of which 10 name a retired-only exercise) and the code at `getFormCues.ts:69-71, 97-99` and `promote-community-item/index.ts:191-204` on `main` 0121960d.
- **Identified**: 2026-11-14 · filed via mint_oi.sh from branch `oi-formcues-followups`

**What it is.** Four defects in the coach tool `getFormCues` (`supabase/functions/_shared/tools/exercise/getFormCues.ts`), found while fixing OI-438 and OI-469 (diagnose `9c4b1e`, PR #265, `ai-proxy` v104) and left out of that unit because none of them is the retired-row filter. They are one family: the lookup resolves a name to a row and has three open ends.

1. **Stage 2 has no tie-break.** `.ilike("name", `%${name}%`).eq("is_active", true).limit(1)` has no ORDER BY, so a query that matches several live rows returns an arbitrary one: "squat" matches 68 of the 870 active rows, "Quad Stretch" matches two (Standing and Banded). `exercise_library` has no unique index on `name`, and `promote-community-item/index.ts:191-204` inserts `is_active: true` rows with no name check, so an active same-name pair can appear (none today).
2. **`ilike` wildcards are not escaped.** Stage 1 passes the name as the pattern and stage 2 wraps it in `%`; a name of `%` matches all 870 active rows and answers `found: true` (stage 1 labels it `exact`), and `_` matches any one character. The argument is model-supplied, so the reach is small, but the answer is silently wrong rather than `found: false`.
3. **The tool never reads `name_aliases`.** The column exists live and 14 rows of `assets/data/exercise_library.json` carry it; nothing under `supabase/functions` reads it. A retired name that the Hive client resolves through an alias (about 14 of the 56 retired-only names, per diagnose `9c4b1e`) answers `found: false` on the server, the accepted cost of the strict filter.
4. **The history names retired exercises.** `workout_log_sets.exercise_id` is text holding the exercise NAME (no foreign key; none of the 848 rows matches a library id). 10 sets name an exercise that exists only as a retired row. Diagnose `9c4b1e` says "0 rows point at an inactive row", which is true for the id-keyed tables (`template_exercises`, `workout_logs`, `workout_log_exercises`) and was never measured for this name-keyed one. The app is not live, so these are tester rows; it is the same `found: false` cost as item 3, on exercises a tester really logged.

**Done when.** One L-tier unit with its own plan (an Edge Function in the `ai-proxy` bundle, so a deploy with its own founder go): stage 2 orders deterministically (for example shortest name, then name) and a test lists the candidates in the wrong order; both stages escape `\`, `%` and `_` before the call and a test sends `%` and `_`; the tool resolves a name through `name_aliases` before it answers `found: false`, and the plan states which of the 10 history names an alias covers and records the rest as an intended `found: false`. Each new protection is mutated (CLAUDE.md section 4.4 rule 21), and the diagnose says what was mutated.
- **Outcome**: all four defects and the custom-exercise residual closed by unit A (plan `docs/plans/2026-11-23-oi507-formcues-followups.md` rev 5, four plan-review rounds, B-pass `docs/reviews/oi507-formcues-bpass.md`, diagnose `d7e3a9`, closure ledger `docs/audit/oi507-formcues.closure.yaml`). Item 1: `ORDER BY name, id` on all three reads. Item 2: `_shared/like_escape.ts` `escapeLike` on both `getFormCues` ilike stages and on `getExerciseHistory` / `getPRTimeline`. Item 3: an alias stage between exact and partial (fails open, 200-row cap). Item 4 and 5: a miss answers `found:false` with a hint to give brief general cues; the 10 retired-only history names are answered by the alias (Donkey Calf Raise, 4 sets) or by the hint (Negative Pull Up, 6 sets). The Forward Lunge alias was removed first by OI-523 (PR 331, migration 183); the Donkey Calf Raise alias was kept. Deployed 2026-11-24 as `ai-proxy` v112 (live v111 before; only unit A changed the bundle, plus an unused export `isFloorRank` in `_shared/rank_engine.ts` from another merged change). Smoke against the live data with the merged code: "Quad Stretch" gives `matched_via: alias` (Standing Quad Stretch), "Donkey Calf Raise" gives an alias answer (Bodyweight Standing Calf Raise), "Reverse Lunge" and `%` and `_` answer `found:false` with the hint, "squat" answers partial deterministically. Rollback: `node .claude/deploy_via_api.js dedsavbjuwgarrhphgnl ai-proxy .claude/_payload_ai-proxy_rollback_d0d53f8.json false --yes` after `node .claude/deploy_via_api.js --rollback ai-proxy d0d53f89 --dry-run` rebuilds that payload (live `verify_jwt` is false). NOT covered: a custom exercise whose name is a substring of a library name still gets that row's cues (accepted, recorded in the diagnose).

## OI-527 — Supabase Integration Tests run only on a push to main, so a break is found after the merge (6 of 12 main runs red)

- **Status**: CLOSED · 2026-11-25 · PR 341 · the commit carrying `closes-oi: OI-527`
- **Blocked on**: none
- **Verified**: 2026-11-24 - `gh run list --workflow test.yml`: of the last 12 `main` runs, 6 failed, each in the job `Supabase Integration Tests` only (runs 45326076127, 45320916004, 45319467400, 45313402791, 45227053138, 45195149928); in 45326076127 the red test was `test/supabase/sync_service_test.dart` T4. The job's `if:` is `github.event_name == 'push' && github.ref == 'refs/heads/main'` (`.github/workflows/test.yml`, job `supabase-tests`).
- **Identified**: 2026-11-24 · filed via mint_oi.sh from branch `ci-sweep-split`

The job never runs on a pull request, so a change that breaks an integration test is green on its PR and red on `main` after the merge. It was left out of `docs/plans/2026-11-24-ci-sweep-split.md` (section 6) as a separate defect: the job signs in to the live project with ONE shared test account and runs with `--concurrency=1`, so two pull requests running it at once would write over each other. A fix needs a workflow `concurrency` group for the job (one run at a time across pull requests), a clean skip for Dependabot pull requests (they get no secrets), and the job added to `skippedOkJobs` / `requiredSuccessJobs` in `scripts/safe_pr_merge_lib.dart` as decided. About 2 minutes per run.
- **Outcome**: the job runs on every pull request of this repository and on a push to `main`, one job at a time (one literal concurrency group, `cancel-in-progress: false`, `queue: max`); Dependabot and fork runs are skipped by the `if:`, a missing secret fails the job on a pull request. Decided for the merge wrapper: NEITHER existing list. The job is in a new class `prTimeSkippableJobs` (`scripts/safe_pr_merge_lib.dart`): success or skipped pass, a failure refuses, a missing check-run or only-cancelled runs are "not finished". Limit: the job tests the pull request against the LIVE backend, so an additive migration is applied before the pull request that needs it lands (`supabase/migrations/CLAUDE.md`). Plan `docs/plans/2026-11-25-ci-integration-on-pr.md`, diagnose `b7e3c1`, review `docs/reviews/ci-integration-on-pr-bpass.md`, ledger `docs/audit/ci-integration-on-pr.closure.yaml` (one row open there: that a second job waits is read on the first overlap after the merge).

## OI-528 — SyncCli.create fixture setup fails once on CI with a git 'already exists' error (second occurrence: remote origin, then branch feature)

- **Status**: CLOSED · 2026-11-25 · PR 341 · the commit carrying `closes-oi: OI-528`
- **Blocked on**: none
- **Verified**: 2026-11-24 - two CI occurrences read from the job logs. (1) 2026-11-23, PR #329 shard 3/4, `test/scripts/land_pr_e2e_test.dart` "main moves during CI: a second round": `git remote add origin ...: error: remote origin already exists` (exit 3). (2) 2026-11-24, PR #338 run 45361275474 core shard 2/4, `test/scripts/sync_with_main_e2e_test.dart` "E7 refusals change nothing a bad fetch timeout 0": `setup: git checkout -q -b feature: fatal: a branch named 'feature' already exists` (exit 128), raised at `test/helpers/merge_scope_repo.dart:94` from `SyncCli.create` (`test/helpers/sync_cli_fixture.dart:68`).
- **Identified**: 2026-11-24 · filed via mint_oi.sh from branch `ci-sweep-split`

Both failures are a NON-IDEMPOTENT git command in the `SyncCli.create` fixture setup reporting that its effect already exists, in a fresh temp repo, once, with the same test green locally and on a rerun. Mechanism MEASURED for occurrence (2), not for (1): the same job log carries `[spawn-retry] lost-status retry 1 of 1 merge_scope_repo: git checkout -q -b feature | exit=-523296808 (0xe0cf1fd8) | 3 ms | stdout(0)= | stderr(0)=`. So the first `git checkout -b feature` reported an out-of-range status after it had already created the branch, the OI-468 retry in `runSpawn` (`test/helpers/spawn.dart`) ran it again, and the second run failed because the branch existed. The retry is safe only for an idempotent child; `checkout -b` and `remote add` are not. Occurrence (1)'s log was not re-read for the same line. Why the status is lost is still NOT established (OI-468 closed on that note). Neither branch touched the fixture. The flakes catalogue asked for an OI on a second occurrence; this is it.
- **Outcome**: `test/helpers/spawn.dart` counts lost-status retries from both retry loops and `rebuildOnLostStatus` repeats the whole fixture build once when the counter moved during it, whatever the first outcome; `SyncCli.create` (and so the start of `LandFixture.create`) builds through it. Not covered: a status lost after the fixture is built, and other fixtures (no sighting). Why the status is lost stays NOT established (OI-468). Diagnose `f2a8d6`, bug-class 2.172, test `test/contracts/spawn_retry_test.dart` group "OI-528" (16 mutants red).

## OI-447 — Train roadmap screen is stuck in Deployment 01 and clamps to 12 weeks: a PRO user past week 12 sees the wrong deployment number, WK n/12 and % complete, and no you-are-here marker on the rank ladder

- **Status**: CLOSED · 2026-11-25 · the commit carrying `closes-oi: OI-447`
- **Blocked on**: none
- **Verified**: 2026-11-01 - by reading the code (not on a device): `lib/features/train/screens/phase_roadmap_screen.dart:220` hardcodes `DEPLOYMENT 01`; `WorkoutScheduleReadService.programWeekFor` (`workout_schedule_read_service.dart:1610`) is `((phase-1) % 3) * 4 + weekInPhase`, so every deployment maps back onto weeks 1 to 12; the rank markers (CPO wk 26, MCPO wk 52 ...) are a static list with no current-position marker. The same eyebrow on the Train screen was already fixed by diagnose `b7f1c8` and then removed from that screen on 2026-11-01.
- **Identified**: 2026-11-01 · filed via mint_oi.sh from branch `onboarding-train-nutrition-compact` (founder: "mark this as OI for later session, do both")

**What.** For a PRO user past week 12 (for example month 5, phase 5, program week about 17 to 21) the roadmap shows `DEPLOYMENT 01 · <phase name>`, `WK 5/12` and about 42% complete with the Phase II block highlighted, as if they were in week 5 of their first deployment. Nothing says Deployment 01 is complete, and the long-term rank ladder (YEAR 1, YEAR 2, YEARS 3 to 5) has no "you are here" marker at the user's absolute program week.

**Fix shape (founder chose both).** (a) Derive the real deployment number from the phase (`(phase - 1) ~/ 3 + 1`), show earlier deployments as complete, keep the 12-week layout for the current one; (b) put a "you are here" marker on the rank ladder at the user's absolute program week. Keep the hold-week behaviour of `_DeploymentHeader` (counter suppressed while holding; percent and bar keep the program week).

**Done when.** A user in phase 5 sees `DEPLOYMENT 02` with Deployment 01 marked complete and a marker on the ladder; behavioural tests cover phases 1, 4, 5 and 12 and the hold arm. Blast radius: `feature` (`lib/features/train/**` only).
- **Outcome**: `phase_roadmap_screen.dart` derives the deployment number from the phase (`roadmapDeploymentNumber`), lists each earlier deployment as `DEPLOYMENT NN · COMPLETE`, keeps the 12-week layout and the hold behaviour of the header, and shows `YOU ARE HERE · PROGRAM WEEK n` (HOLDING AFTER WEEK n while holding) on the rank ladder past week 12. The marker keys on PROGRAM weeks as the OI says; the ladder labels are weeks of service. Diagnose `d214ed`; test `test/features/train/phase_roadmap_deployment_test.dart`. Open: the founder's device check on a phase 4+ account.


## OI-532 — A stale per-row schedule restore undoes an unpushed day swap

- **Status**: CLOSED · 2026-11-27 · the commit carrying `closes-oi: OI-532`
- **Blocked on**: none
- **Verified**: 2026-11-27 - by behavioural test on real Hive + the stub server: `test/sync/sched_restore_unpushed_swap_test.dart` T1 is red without the guard (Sat comes back `type: rest`, no exercises).
- **Identified**: 2026-11-26 · filed via mint_oi.sh from branch `oi348-landing3d`

Found while planning OI-348 Landing 3d (P3, the missed-day rescue, `docs/plans/oi348-landing3d.md` section 3.5); verified in plan review rounds 1 and 2; split out under CLAUDE.md 4.12.1 because a correct fix is its own design. It is NOT new with the rescue: every day swap has it today.

**Writer (local)** (line cites in this entry are pre-fix, main `9472de6f`): `SwapService.swapDays` -> `WorkoutWriteService.swapScheduledDays` writes both swapped `schedule_<date>` rows (status and type travel with the content, `DaySwapRules.landed`), then pushes in the background.
**Reader that undoes it:** `lib/core/services/sync/sync_workout.dart` `_restoreScheduledWorkouts` (:2542; status merge from :2611: the cloud status wins unless the local row is `completed` or terminal; `type: 'rest'` forced when the cloud status is rest :2810; rest-content strip :2860). The cloud `scheduled_workouts` row has no timestamp column (`backups/live_schema_columns.json`), and this restore runs AFTER `_restoreWorkoutPlan` (`sync_service.dart:1936-1962`), so it is the last writer of `schedule_<date>`.
**Failure:** swap Fri (workout) <-> Sat (rest) offline, relaunch before the push lands: the restore turns Sat's local workout row into `rest` and strips its exercises (the workout is lost), and gives Fri `type rest` + `status planned`.
**Why the obvious guard is wrong (round 2):** keeping a local row that has `arranged_at_ms` (a) re-adds `template_id` on template days (the b6e1c8 hybrid), and (b) is permanent per row, because `upsertScheduled`'s `carriesArrangement` re-stamps `arranged_at_ms` on every later rewrite, so after a CONFIRMED push the two devices would diverge for good. A correct fix needs "is this row's change still unpushed?" from the sched `SyncSkipIndex` (or an equivalent last-pushed stamp), plus its own plan review x2.
- **Outcome**: a positive per-date marker (`lib/core/services/sync/sched_unpushed_swaps.dart`, `workoutBox['sched_swap_unpushed']`): `swapScheduledDays` marks both dates in flight before its first row write and again after its last; `_syncScheduledWorkouts` clears a date only when the cloud confirmed that row and the mark still holds the token read with it; `_restoreScheduledWorkouts` keeps a pending date's local row byte-identical (also one marked or cleared since its cloud rows were fetched; the single-call restore takes its fetch mark before `restore-user-snapshot`). A cloud completion still lands; after the push lands the cloud wins again, so devices converge. Kill switch `disable_sched_unpushed_swap_guard`. Plan `docs/plans/oi532-sched-restore-unpushed-swap.md` (3 review rounds), diagnose `f5a2c8`, test `test/sync/sched_restore_unpushed_swap_test.dart`. Sibling through `unscheduleTemplateFromDate` filed as OI-533. Open: a device check (swap offline, relaunch, the swap stays).

## OI-315 — ProgressPhotoRepository.cleanupOrphanedStorage has zero callers, and the 5/day progress-photo cap is client-side only: a PRO caller can upload unlimited 8 MiB objects

- **Status**: CLOSED · 2026-11-26 · the commit carrying `closes-oi: OI-315`
- **Blocked on**: none
- **Verified**: 2026-10-06 - `git grep -n cleanupOrphanedStorage -- lib test supabase` finds no caller in `lib/` or `supabase/` (the definition is `progress_photo_repository.dart:240`; the only other hits are source-grep assertions in `test/sync/closeout_maintenance_test.dart`); `capture()` uploads first (`:128`) and inserts the row second (`:137`), so an object whose row insert fails is an orphan that nothing removes. The 5/day cap is a client-side count before the pick (`:85-99`); no trigger or policy enforces it.
- **Identified**: 2026-10-06 · filed via mint_oi.sh from branch `progress-photos-b0`

Residuals (i) and (iii) of the B1 plan's D1: a PRO caller can upload an unbounded number of objects of up to 8 MiB each, and failed captures leave orphan objects. Found by the B1 plan review round 1 (finding 12).
- **Outcome**: OI-348 Landing 3c. (i) The cap: founder call 2026-11-26 replaced the client-only 5/day PRO cap: PRO has NO upload cap (storage cost accepted by the founder), free and lapsed users hold one photo per IST week, enforced SERVER-side at both doors (a BEFORE INSERT trigger on `storage.objects` for the bucket and the `progress_photos` row trigger; `supabase/migrations/193_progress_photos_free_weekly_cap.sql`, applied live 2026-11-29, diagnose `f3c9a1`); the 5/day client code is deleted. (ii) Orphans: `capture` removes its own object when the row insert fails and a read shows no row (`removeIfNoRow`); `cleanupOrphanedStorage` is rescoped to this IST week's objects at least an hour old with no row (rows read by path, any read failure removes nothing; the old version compared ALL objects with ALL rows) and now runs on every Add (inside the free slot check, unawaited for PRO). Orphans from an EARLIER week are not swept: deliberately bounded, a free user's slot never depends on them, and the cost is one object of at most 8 MiB per killed capture. Tests `progress_photo_free_slot_test.dart`, `progress_photos_free_weekly_cap_rule_test.dart`.

## OI-268 — contract_sweep sets TZ=Asia/Kolkata for its flutter child; on Windows the CRT reads that IANA name as UTC, so date contracts fail falsely

- **Status**: CLOSED · 2026-11-28 · diagnose `d0b7e4` · the commit carrying `closes-oi: OI-268`
- **Blocked on**: none
- **Verified**: 2026-09-29 — same test, TZ unset PASS vs TZ=Asia/Kolkata FAIL
- **Identified**: 2026-09-29 · filed via mint_oi.sh from branch `day-swapper-sync-load`

Measured 2026-09-29 on the Windows dev machine (system timezone IST):
`flutter test test/contracts/logout_login_round_trip_test.dart --plain-name "Local ISO string"`
passes with `TZ` unset and FAILS with `$env:TZ='Asia/Kolkata'` (`Expected: '2026-05-09'
Actual: '2026-05-10'` — the fixed local input `2026-05-09T21:00:00.000` was read as UTC and
shifted into the next IST day). The Windows C runtime parses `TZ` as a POSIX `tzn[+|-]hh[:mm]`
string; an IANA name like `Asia/Kolkata` is not one, and the process silently runs as UTC.

- **Where it bites**: `scripts/contract_sweep.dart:30` passes `..['TZ'] = 'Asia/Kolkata'` in
  the Dart `Process` environment for its `flutter test` child. In the day-swapper-sync-load
  pre-push runs, the sweep reported failures in `logout_login_round_trip_test.dart` T1,
  `ai_snapshot_building_behavioral_test.dart`, `coaching_notes_behavioral_test.dart` (2),
  `coach_interaction_repository_only_test.dart` and `coach_memory_service_only_test.dart` —
  all of which passed in the same hook's full suite minutes later.
- **Why the full suite is unaffected here**: `scripts/pre-push.sh:151` sets
  `TZ=Asia/Kolkata flutter test …` from Git's `sh`, and those same tests pass there; the
  MSYS layer evidently does not hand the literal IANA string to the native process. Not proven
  beyond that observation.
- **Why it matters now**: the sweep is `--warn-only || true` today, so these are noise. OI-220's
  planned flip to hard-fail would turn them into a push-blocker on every Windows push.
- **CI is unaffected**: Linux glibc understands `Asia/Kolkata` (`test.yml:28`).
- **Fix shape (not designed)**: on Windows, do not set `TZ` in `contract_sweep.dart`'s child
  env (the system zone is already IST on the dev box), or set a POSIX form the CRT accepts
  (`IST-5:30`), and add a test that runs one IST-sensitive contract through the sweep's own
  spawn path on Windows. Check `pre-push.sh:151` with the same experiment before relying on it.
- **Source**: day-swapper-sync-load pre-push run, 2026-09-29.
- **Outcome**: one shared rule, `applySuiteZone` (`scripts/regression_catalog_lib.dart`), used by the sweep and by the
  merge-commit regression walk (which had the same pin since `c44dfc`): India time off Windows, no `TZ` on Windows.
  The `pre-push.sh` question above is answered: measured 2026-11-28, Git's `sh` drops a `TZ` value that contains a
  slash before a native Windows program starts, so its pin never arrives there and it runs in the machine's zone
  (unchanged). The test asked for above is met in two halves: `contract_sweep_e2e_test.dart` records the `TZ` the
  sweep's real spawn hands `flutter` (none on Windows), and `regression_catalog_lib_test.dart` shows a real Dart
  child under that rule reading the machine's offset. No named IST contract is run through the sweep.

## OI-270 — PendingTemplateDeletes shares PendingExlogDeletes' fixed const-list mutation crash

- **Status**: CLOSED · 2026-12-01 · diagnose `9d4e1b` · the commit carrying `closes-oi: OI-270`
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-09-29 · filed via mint_oi.sh from branch `oi-245-246-restore-fixes`

From the `oi-245-246-restore-fixes` batch (OI-246). `PendingExlogDeletes.add`/`.remove`
(`lib/core/services/pending_exlog_deletes.dart`, new this batch) initially called `.add()` /
`.removeWhere()` directly on `read()`'s return value, which is the `const []` literal
(immutable) on a fresh box — the very first exercise-log delete for any user would have thrown
`UnsupportedError` and failed the whole `deleteLog` call. Caught by this batch's own new test
on its first run, fixed by copying to a growable list first
(`List<Map<String, dynamic>>.of(read())`) before mutating.

The pre-existing sibling `PendingTemplateDeletes` (`lib/core/services/pending_template_deletes.dart`)
shares the IDENTICAL `return const []` shape in its own `read()`, and its `add`/`remove` still
mutate that return value directly — the same latent crash, unfixed, deliberately left out of
this batch's approved OI-245/OI-246 scope. Confirmed still present as of this filing (round-2
review re-checked and confirmed unchanged).

**Reopen when:** picked up as a dedicated fix — the repair is a one-line copy-to-growable-list
change, identical to `pending_exlog_deletes.dart`'s own fix, in each of `add`/`remove`.

- **Outcome**: the three mutators (`add`, `remove`, `removeByName`) copy the queue to a growable list first
  (`_growable()`), as `PendingExlogDeletes` does. Measured before the fix, in a temporary test on a fresh box: the
  first `deleteTemplate` returned `Unsupported operation: Cannot add to an unmodifiable list` AFTER its local delete
  and left the queue empty, so no cloud tombstone was ever sent for a device's first deleted template. Found again
  while building Landing 2b, whose rollback of a failed multi-day create deletes through this queue. Test
  `test/sync/pending_template_deletes_fresh_box_test.dart`; mutant b26 (the copy removed) turns it red.

## OI-553 — Cart Auditor shows no score, no verdicts and no swaps: the ai-proxy cart prompt's reply shape is not the shape the screen reads

- **Status**: CLOSED · 2026-12-01 · diagnose `e5e737` · the commit carrying `closes-oi: OI-553`
- **Blocked on**: none
- **Verified**: 2026-12-01 - by reading (found by the 3d-iii forcing test's word check, `test/contracts/server_text_snapshot_paths_test.dart`): not observed on a device.
- **Identified**: 2026-12-01 · filed via mint_oi.sh from branch `coach-parity-l3d-iii`

**The defect (writer/reader drift).** Writer: `supabase/functions/ai-proxy/index.ts` `cartPrompt` (the `cart_auditor` branch) asks the model for `{"items":[{name, category, quantity, calories_per_serving, protein_per_serving, carbs_per_serving, fat_per_serving, is_healthy, concern}], "summary":{total_items, healthy_count, unhealthy_count, total_estimated_calories, total_estimated_protein, health_score, top_suggestion}}` and returns the parsed JSON unchanged. Reader: `CartAuditorNotifier.analyseCart` (`lib/features/nutrition/providers/nutrition_provider.dart`) stores it as `result`; `lib/features/nutrition/widgets/cart_auditor_section.dart` reads `result['items']` (`item['name']`, `item['verdict']`), `result['health_score']` (top level) and `result['swap_suggestions']` (`from` / `to` / `reason`). So the PRO screen shows item names only: no score (nested under `summary`), an empty verdict per item (never asked for) and no swaps (never asked for). Not on the board before (only OI-428, the re-send quota). Fixed in its own piece of this run (OI-538 board).

- **Outcome**: fixed on the server (no app build needed; the screen is unchanged). The cart prompt asks for exactly the
  screen's shape (`_shared/cart_reply.ts` `CART_PROMPT_NEW`) and `normalizeCartReply` maps any reply into it (an
  old-shape reply too: `is_healthy` to `verdict`, `summary.health_score` to the top level). Writer and reader are pinned
  against one fixture, `_shared/testdata/cart_reply_fixture.json` (`_shared/cart_reply_test.ts`,
  `test/widgets/cart_auditor_reply_shape_test.dart`). Kill switch `DISABLE_CART_REPLY_SHAPE_RULE` (exactly `"true"`:
  the old prompt and reply byte for byte); its removal is OI-555. Diagnose `e5e737`. Device check (founder): a PRO
  Cart Auditor run shows a score ring, green / amber icons and swap lines.


## OI-559 — Re-sent client error reports lose their original time and error type, and a report that fails again on re-send is dropped

- **Status**: CLOSED
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-12-01 · filed via mint_oi.sh from branch `food-logging-observations`
- **Path** (`lib/core/services/sync_service.dart`, code read 2026-12-01 at `2c881b4d`): when the `log-client-error` post fails, `_reportSyncFailure` calls `_enqueueTelemetryFailure`, which keeps `op_type`, the error TEXT and `queued_at` in `syncBox['pending_telemetry_failures']`. `drainTelemetryQueue` (from `checkAndSync`) sends each text back through `_reportSyncFailure`.
- **(1) Time and type are lost.** `queued_at` is not sent, so `client_errors.created_at` is the send time. `error_code` is `error.runtimeType`, so a re-sent row reads `String` instead of the original type.
- **(2) A report that fails again is dropped (from the code, not reproduced).** `_reportSyncFailure` does not throw when its post fails; it queues the entry again. `drainTelemetryQueue` then writes its own `remaining` list (empty, because nothing threw) over the queue.
- **(3) Also from the code.** `UserRepository.clearAllData` clears `syncBox`, so reports still queued at sign-out are deleted. **Corrected 2026-12-01:** this entry also said a re-sent report counts as a new failure for the retry controller and the restore failure collector. That is wrong: `SyncRetryController.noteFailure` returns early for a `String` error (the re-send), and the collector acts only inside a restore, which the re-send is not.
- **Seen 2026-12-01:** `restore_water_logs` and `restore_nutrition_logs` rows (`HiveUserSession not opened`, `error_code` `String`) were saved at 19:40:15 and 19:40:52 IST and first read as failures after a new sign-in. For these two call sites a `String` code can only come from the re-send. Inferred, not reproduced: the loads were still running during the sign-out at about 19:38 IST.
- **Done when:** a re-sent report carries its original time and error type (or is marked as re-sent with the queued time), a report that fails again stays queued, and a test proves both.

- **Outcome**: fixed in the app (no server change). A new queue (`lib/core/services/sync/telemetry_resend_queue.dart`) keeps each failed report with its original type, version, retry count, UTC queue time and account, and sends it again with `[re-sent; queued <UTC>]` appended to the text (`; signed out` when it was). An entry leaves the queue only when the server inserted it; a failed re-send stays; a failure queued during a pass survives; one pass at a time; another account's report is held until that account is live. The extra, always-refused subscription refresh post is removed (its `recordNonFatal` report remains). Kill switch `disable_telemetry_resend_fix`, removal OI-560. Sign-out still clears the queue (kept on purpose: keeping it would hold one account's error text while another is signed in). Accepted effects (at-least-once delivery, old reports dated at send time in the migration 147 alert, separate web tabs, a server rate limit ends a pass, a refused report stays until a wipe in practice): `docs/plans/oi559-error-resend.md` section 5. Diagnose `8c53f1`. Tests: `test/sync/telemetry_resend_queue_behavioral_test.dart`, `test/sync/telemetry_resend_sync_service_behavioral_test.dart` (59 mutations, all red). Device check (founder): skipped on 2026-12-02 ("in real scenario nobody is going to turn their phone on airplane"); the switch removal waits on telemetry only, see OI-560.

## OI-545 — Web: refreshing on an inner screen skips the splash, so Supabase never starts and a saved sign-in lands on the sign-in screen

- **Status**: CLOSED
- **Blocked on**: none
- **Verified**: 2026-11-30 · local release build of the web app, backend unreachable, fabricated saved sign-in
- **Identified**: 2026-11-30 · filed via mint_oi.sh from branch `oi526-teardown-gap` (suspected by the second code review of PR #371, then reproduced)

**What happens (measured):** with a saved sign-in, loading `/#/home` landed on `#/sign-in` and the start screen never appeared; the same saved sign-in loaded at `/` went on to `#/restoring`. A cross-tab sign-out message then caused no reload on the `/#/home` tab, while it did on tabs loaded at `/`: the listener is attached when the Supabase client starts, so by this signal the client never started.

**Cause (read from the code):** go_router takes a non-root address over `initialLocation: '/splash'` (`lib/core/router/app_router.dart`), and only the splash (`splash_screen.dart:122`) and `AuthNotifier.ensureSupabaseReady` (`auth_provider.dart:164`) start the client. PR #371 does not change the router, `main.dart` or the splash; its own cross-tab reload goes to the bare pathname, so it does not hit this.

**Not established:** what the live site does with a real saved sign-in (not tried), and whether any user report, including the 28 November iPhone hang, came from this. **Done when:** a web load or refresh on any route starts the client before the router decides on sign-in, shown on the built app with a saved sign-in; the confirmation and password-recovery links keep working.

- **Outcome**: fixed in the app (no server change), programme step 2, plan `docs/plans/oi545-web-start.md`. `_authRedirect` sends a location nobody has started the client for through `/splash` (`AppRouter.coldStartRedirectFor`, keyed on the sticky `SupabaseService.initStarted`; `/splash`, `/reset`, `/confirm` exempt by the order of the early returns; `/admin` kept through `/splash?next=%2Fadmin` and `SplashScreen.destinationFor`). A cold `/restoring` is covered too. The cold `/#/reset` that still throws in the reset screen is OI-562. Kill switch `disable_cold_start_via_splash`, removal OI-561. The friend's iPhone report is most likely this, NOT proven (the founder thinks he opens app.icanbefitter.com directly in Safari). Diagnose `a5d3c8`. Tests: `test/router/cold_start_redirect_behavioral_test.dart`, `cold_start_redirect_test.dart`, `test/auth/splash_destination_test.dart` (36 distinct mutants over the batch, all red). Device check (founder, bunched at the end of the programme): a saved sign-in opened at `/#/home` and `/#/restoring` on iPhone Safari, Android Chrome and desktop reaches Home, see OI-561.

## OI-542 — A splash start slower than 12 s makes the rest of deferred init fail with 'Using ref when a widget has been unmounted', so seeding, first sync and the boot entitlement check are skipped

- **Status**: CLOSED
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-11-30 · filed via mint_oi.sh from branch `oi526-teardown-gap`

**Seen 2026-11-30** in a local run of the built web app (branch `oi526-teardown-gap`) with every Supabase host blocked, tab never signed in: `[Splash] deferred init exceeded 12s — navigating anyway` at 15.8 s, then `[Splash] deferred init error: Bad state: Using "ref" when a widget is about to or has been unmounted is unsafe.` at 18.6 s. The same run with a saved sign-in did not print the error line. Cause read from the code, not isolated further: `_initAndNavigate` (`lib/features/auth/screens/splash_screen.dart`) navigates when `_runDeferredInit` passes the 12 s limit, but the future keeps running and its next `ref.read` (the seed step, sync, `evaluateEntitlementAtBoot`, the subscription refresh) throws on the unmounted widget, and `catchError` swallows it. Not established: which of those reads threw in this run, and whether a real slow network skips first-launch seeding. Same class as diagnose `c4b8d2` (capture the provider container before the first await). **Done when:** a test holds init past the limit and every later init step still runs.

- **Outcome**: fixed in the app (no server change), programme step 2. The splash reads its services through a `ProviderContainer` captured in `initState` (`_read`; `advanceProPhaseIfExpiredIn` for the phase advance), so every late init step runs after the 12 s ceiling. Two overlapping seeds lose nothing (pinned). Kill switch `disable_splash_container_reads`, removal OI-561. Diagnose `e2f6b9`. Tests: `test/auth/splash_late_init_container_test.dart`, `test/contracts/advance_pro_phase_in_container_behavioral_test.dart`, `test/contracts/seed_overlap_behavioral_test.dart`. Reproduced first on the unchanged code (empty call log, `deferred init error: This widget has been unmounted`).

## OI-541 — Remove the web sign-out kill switch disable_web_wipe_without_delete and its OFF path (OI-526 piece 1)

- **Status**: CLOSED
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-11-30 · filed via mint_oi.sh from branch `oi526-teardown-gap`

CLAUDE.md 4.6 step 4: OI-526 piece 1 (diagnose 9d5d5e, plan `docs/plans/oi526-teardown-gap.md`) shipped one kill switch, `migrationBox['disable_web_wipe_without_delete']`, default OFF (fix ON). Remove in one batch, after the founder's two-tab check on the live fix and an iPhone Safari sign-out / sign-in pass: `HiveUserSession.webWipeKillSwitchKey` and `isWebWipeKillSwitchOn`, the `!isWebWipeKillSwitchOn` half of `wipeInPlace`, the `disabled` parameter of `shouldReloadForSignOut` / `attachCrossTabSignOutReload` and its wiring in `SupabaseService._attachCrossTabSignOutReload`, the OFF tests (T5, T6, T9 and the switch clauses of T10-T12) in `test/contracts/hive_web_signout_wipe_behavioral_test.dart`, and the key's row in `docs/naming_conventions.md`.

**Preconditions, 2026-12-01:** both founder checks passed as far as the founder checked (details under OI-526, "Device checks of piece 1"). The removal was done by this entry (see Outcome).

- **Outcome**: removed in the app (no server change), programme step 8, plan `docs/plans/oi541-web-switch-removal.md`, branch `oi541-web-switch-removal`. Gone: `HiveUserSession.webWipeKillSwitchKey` and `isWebWipeKillSwitchOn`, the `!isWebWipeKillSwitchOn` half of the wipe decision (`wipeInPlace = _isWeb`), the `disabled` parameter of `shouldReloadForSignOut` / `attachCrossTabSignOutReload` and its wiring in `SupabaseService`, the telemetry reason `hive_user_session_web_wipe_switch_unreadable`, tests T5 / T6 / T9 and the switch clauses of T10-T12, the switch's rows in `docs/naming_conventions.md`, `lib/core/services/CLAUDE.md` and the registry prose. Native delete untouched. Regression tests in `test/contracts/hive_web_signout_wipe_behavioral_test.dart`: T5' (a stored legacy `true` under the old key is ignored), T9' (the wipe does not depend on `migrationBox`), and two source pins that nothing under `lib/` names the switch and that no `disabled` input is left on the cross-tab path; written and run first against the unchanged code (all four red), then 7 mutants all red on a named test. Preconditions were the founder's two live-web checks of 2026-12-01 (OI-526 "Device checks of piece 1").

## OI-212 — Custom foods unsearchable from the main food search bar (search never reads customBox)

- **Status**: CLOSED
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-09-17 · filed via mint_oi.sh from branch `custom-picker-fix`
- **Detail**: `FoodRepository.search` (food_repository.dart:37-43) queries only the seeded ~5K foodBox, never customBox — a custom food is unreachable from the main search box and only surfaces via the dedicated "Your Foods" section. No filter-drop bug (no analogous equipment-style regression found in custom-food or saved-meal readers), but the same "I can't find it when I search" confusion as the exercise picker bug. Decide: fold customBox into search results with a custom badge, or keep the section split deliberately.

- **Outcome**: closed with OI-557 (same batch, programme step 3, diagnose `a59977`). The founder decision this entry waited for is the programme decision of 2026-12-01 ("Go with your recommendations"): UNIFIED search, the user's own foods are searched with the library and marked "Yours" (the custom-badge option named above); the separate YOUR FOODS section stays. `FoodRepository.search` now reads the guarded `customBox` first (`custom_food_` key prefix alone, so a cloud-restored row with no `type` / `is_custom` is found). Test `test/contracts/food_search_own_foods_writer_to_reader_test.dart`, `test/widgets/food_search_own_food_mark_test.dart`.

## OI-557 — Custom food added on a device stays searchable by other accounts on that device (shared foodBox copy), and a restored custom food is missing from food search

- **Status**: CLOSED
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-12-01 · filed via mint_oi.sh from branch `food-logging-observations`
- **Severity**: user-entered data visible to another account on the same device. All accounts are testing accounts today (CLAUDE.md section 1), so fix before the store launch.
- **Evidence**: code read 2026-12-01 at `2c881b4d`; NOT reproduced with two accounts. `CustomFoodNotifier.addCustomFood` (`lib/features/nutrition/providers/nutrition_provider.dart:1349`) writes every custom food, shared or not, into `foodBox` as well as `customBox`. `foodBox` is not in `HiveUserSession.userScopedBoxRoots`, and `UserRepository.clearAllData` lists it as never cleared. `FoodRepository.search` reads all of `foodBox` with no owner filter. `_restoreCustomFoods` (`lib/core/services/sync/sync_community.dart`) writes only `customBox`.
- **Effect**: (1) after account A signs out, account B on the same phone or browser should find A's custom food in food search. (2) On a new device or after a reinstall, a restored custom food has no `foodBox` copy, so food search does not find it (this is the case OI-212 describes; on the device where the food was created it IS searchable through the copy).
- **Not caused by OI-526**: `foodBox` was never part of the sign-out wipe.
- **Done when**: food search shows the signed-in user's own custom foods (restored ones included) and never another account's; copies already in `foodBox` are removed; a test switches accounts and proves both.

- **Outcome**: fixed in the app (no server change, no schema change), programme step 3, plan `docs/plans/foodsearch-own-foods.md`, diagnose `a59977`, branch `foodsearch-own-foods`. `FoodRepository` is the ONE reader: it ignores every account-owned `foodBox` row (`is_custom == true` or a `user_id`) and `search` lists the signed-in user's own foods (`customBox`, newest per id, read through the guarded box, total) before the bundled library, as copies tagged `is_custom` (the Search tab's "Yours" tag); `addCustomFood` no longer writes `foodBox`; `SeedService._removeOwnFoodCopies` deletes the copies already on a device once (`migrationBox['food_box_own_copies_removed_v1_done']`). Both effects of this entry are proven by `test/contracts/food_search_own_foods_writer_to_reader_test.dart` (a second account on the same device never finds the first one's food; a restored food is found first; 34 mutants, all red). **NOT claimed closed:** the community pull (`sync_community.dart`) still writes the user's OWN approved food into `foodBox` (own-only RLS), invisible to every reader, and its exercise leg writes into `exerciseBox` where another account CAN see it: that is OI-568 (programme step 3b, before step 4). Stated loss: a legacy copy that was the only surviving copy of a food never pushed (owner's `customBox` cleared at sign-out) is gone; rare, testing accounts only. Device check added to the programme's bunched list: restore on a second device finds the food; a second account on one device does not.


## OI-564 — pushSnapshotNow sends a snapshot compiled for user A under user B's token when the account swaps between the compile and the send (pre-existing window; OI-542 B-pass)

- **Status**: CLOSED
- **Blocked on**: none
- **Verified**: 2026-12-02 · read from the code, not run (B-pass seat B of PR #389, `grep -c ownerChangedSince` over `sync_service.dart:1305-1358` prints 0): `SyncService.pushSnapshotNow` does `_ensureSessionOpen()`, a synchronous `compileDailySnapshot()` from the open owner's Hive, then `await _supabase.callFunction('daily-snapshot', ...)`, which refreshes the token first. The only owner check is on the RESPONSE mirror (`:1357`, `currentUser?.id != userId`), which guards the `coach_memory` write-back, not the send.
- **Identified**: 2026-12-02 · filed via mint_oi.sh from branch `oi545-web-start` (found by a B-pass reviewer)
- **What**: if the signed-in account changes to B between the compile and the send, A's compiled snapshot is posted with B's token and lands in B's `user_daily_snapshots`. The window exists for every `pushSnapshot` caller, before OI-542 too (the late splash tail adds one more reachable instance: the push fires about one seed-length after a late start while the user can sign in as B on `/sign-in`). A check after the compile does not close it (the swap can land inside `callFunction`'s token refresh): the owner must be re-checked at the sink, after the refreshed token is read, or the body bound to the uid that compiled it (a server-side check of `snapshot_json` against the token's uid is the other half). Catastrophic-tier file (sync), so its own plan.
- **Done when**: a swap between compile and send sends nothing under the new account, pinned by a behavioural test with a fake `callFunction` that swaps the owner mid-flight (mutated), and the other `await _supabase.callFunction` push callers are listed as checked or fixed.

- **Outcome**: fixed in the app (no server change, no deploy), branch `oi564-push-snapshot-owner`, plan `docs/plans/oi564-push-snapshot-owner.md` (design Y, chosen by the founder 2026-12-03), diagnose `c5e8a2`. `SyncService._ownerBearerFor(userId)` refreshes, then in one synchronous step reads the auth session and returns A's `Bearer` token (null = skip, LOW `owner_token_pin_skip`; under 60 s of token life left = reported failure, no send); `pushSnapshotNow` passes it as the `Authorization` header on both branches, so every send of the push, cold-start re-sends included, carries the compiling user's token (the SDK's `putIfAbsent` never replaces a caller header). Done-when met more strictly than written: real HTTP against a loopback server that records the received header, the real auth session as the swap lever (`test/sync/owner_token_pin_behavioral_test.dart`, 17 tests, 13 mutants killed, plus a two-seat B-pass). The founder added the one unguarded sibling, `merge_notification_preferences` in `_syncUserPreferences`, pinned the same way. Every other caller is listed in the plan (section 3 and 3b) and the closure ledger `docs/audit/oi564-push-snapshot-owner.closure.yaml`: checked clean, or filed as OI-571 (guarded RPC sinks), OI-572 (coach calls), OI-573 (subscription / billing / referral / body assessment), OI-574 (day swap, weekly report, delete account), OI-575 (server owner binding, needs a deploy go). Kill switch `configBox['disable_owner_token_pin']`, removal OI-576. Owed: the founder's phone check (OI-576).

## OI-568 — Community pull writes the signed-in user's own approved custom FOODS and EXERCISES into the shared foodBox / exerciseBox, visible to other accounts on the device (second writer of OI-557; sibling for exercises)

- **Status**: CLOSED
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-12-03 · filed via mint_oi.sh from branch `foodsearch-own-foods`
- **Sequencing**: programme step "3b", right after step 3 merges and before step 4 (founder 2026-12-01: "Go with your recommendations"); its own plan, two review rounds, B-pass. It is ONE unit for BOTH legs of the pull (the food leg `sync_community.dart:469-502` into `foodBox`, the exercise leg below into `exerciseBox`): a `platform`-tier sync-engine change (`docs/blast_radius.yaml:115`) that needs a kill switch, a decision on its new engine import (`test/contracts/blast_radius_sync_engine_platform_test.dart`), a repoint of `test/sync/restore_legacy_paging_behavioral_test.dart:339-377` (its fixtures carry `user_id`) and an inventory of every reader of `exerciseBox`. Split out of step 3 by plan-review round 2 (CLAUDE.md 4.12.1); step 3 (`docs/plans/foodsearch-own-foods.md`) already makes every reader of `foodBox` ignore an account-owned row (`is_custom == true` or a `user_id`), so the FOOD leg is invisible until this lands, and this unit also removes the pulled rows written after step 3's one-shot delete (its own versioned flag).
- **Evidence (exercises)**: found by the plan review of step 3 (OI-557), mirror probe of the food leg. `SyncService.syncCommunityItems` exercise leg (`lib/core/services/sync/sync_community.dart:504-545`) reads `user_custom_exercises` where `approved_for_library = true` and puts each row into the DEVICE-WIDE `exerciseBox` (`source: 'community'`, equipment normalised, only when the id is absent). Live `pg_policies` 2026-12-03: `user_custom_exercises_select_own`, `(SELECT auth.uid()) = user_id`, no other SELECT policy, so the user's JWT reads ONLY the user's own rows (the repo says the same: `docs/sot_registry.yaml` `community_review_queue`: the cross-user read must go through a service-role Edge Function). `exerciseBox` is shared and never cleared at sign-out (`UserRepository.clearAllData`). NOT reproduced with two accounts; code read at `ff530608`.
- **Effect**: account A's approved custom exercise (name, equipment, muscles) lands in the shared exercise library of the device, so account B on the same phone or browser can find it in the exercise library and swaps, and the plan engine's readers of `exerciseBox` can see it. All accounts are testing accounts today (CLAUDE.md section 1), so fix before the store launch.
- **Fix shape (BOTH legs)**: same rule as OI-557 (`docs/plans/foodsearch-own-foods.md`). FOOD leg (`sync_community.dart:469-502`): the put at `:491-493` skips an account-owned row (`FoodRepository.isAccountOwnedRow`: `is_custom == true` or a `user_id`), and a second, VERSIONED one-shot delete (its own `migrationBox` flag, not step 3's) removes the pulled rows written after step 3's delete. EXERCISE leg (`:504-545`): the put at `:529` skips a row that carries a `user_id`, a one-shot delete removes the copies already in `exerciseBox`, and every reader of `exerciseBox` goes through one filter; the readers of `exerciseBox` (exercise library, swap, plan engine, `community_equipment_normalize_behavioral_test.dart`) must be inventoried first. NOTE for the plan: under own-only RLS every row either leg can read carries the caller's own `user_id`, so "skip a row with `user_id`" makes the WHOLE pull a no-op; the right fix may be to remove the pull (both legs) or to feed it from a service-role Edge Function that strips `user_id` (the `community_review_queue` pattern). Decide that in the 3b plan, do not rediscover it.
- **Done when**: no account-owned row is written into `foodBox` OR `exerciseBox`; the pulled rows already there are removed (a versioned flag for each box); a test switches accounts for BOTH boxes and proves another account never sees the first one's custom food or exercise. **OI-557 and OI-212 close with step 3** (their done-when is the read side: every reader ignores an account-owned `foodBox` row, the search shows the signed-in user's own foods, a test switches accounts); the pull leak is NOT claimed closed by them, it stays OPEN here until this entry's done-when holds. Programme step "3b", before step 4.

- **Outcome**: fixed in the app (no server change, no schema change, no live write), programme step 3b, plan `docs/plans/community-pull-own-rows.md` (two review rounds, converged), diagnose `ac8d4a`, branch `community-pull-own-rows`. DECISION: the pull is REMOVED, not fed from a service-role function. Under own-only access rules (live `pg_policies`, 2026-12-03) it only ever read the signed-in user's OWN approved rows, so it fetched nothing the user did not already hold in `customBox`, and all it did was copy that row into the device-wide `foodBox` / `exerciseBox`. `SyncService.syncCommunityItems` now returns first thing (no request, no write, no `last_community_sync` stamp); the old body stays behind `configBox['disable_community_pull_removal']` (`SyncFlags.communityPullRemovedEnabled`, opt-out polarity, debug-build-only) until OI-570 removes it. `SeedService._removePulledCommunityCopies` deletes what the pull already copied, once per device (`migrationBox['community_pulled_copies_removed_v1_done']`): account-owned `foodBox` rows (`FoodRepository.isAccountOwnedRow`) and account-owned `exerciseBox` rows (`ExerciseRepository.isAccountOwnedExerciseRow`: `source == 'community'` AND a `user_id`; a community row with no `user_id` is shared data and stays). Proven by `test/contracts/community_pull_own_rows_behavioral_test.dart` and `community_pulled_copies_removal_behavioral_test.dart` (25 mutants, all red). AMENDED done-when (stated reasons): ONE flag for both boxes, not one per box (a single try, both deletes finish before the flag), NO per-reader filter on `exerciseBox` (25 sites read it as one shared pool; the writer is gone, so a filter would only guard a rollback), and the "test switches accounts for BOTH boxes" became "the shared pool holds no row of the account after the pull" asserted on RAW box keys (the stub harness has no real sign-out and the pull is account-agnostic over shared boxes). **NOT claimed closed:** an old-build tab that pulls after the delete re-writes a row that is never cleaned (exercises have no read filter; a testing-account-only window before the store launch); setting the kill switch re-opens the exercise leak; delivery of OTHER users' approved items is OI-96's product decision. Device check added to the programme's bunched list: a second account on one device never sees the first account's custom exercise in the library or the swaps.

## OI-563 — The splash's late init tail opens the Hive session for a user parked on /sign-in after a start slower than 12 s, so a later address-bar navigation skips the /restoring gate (OI-542 B-pass)

- **Status**: CLOSED
- **Blocked on**: none (it is the next step of the programme's app-start line; tier L, so it takes its own plan review x2)
- **Verified**: 2026-12-02 · read from the code, not run (B-pass seat B of PR #389, re-read by the author): `_runDeferredInit` keeps running after the 12 s ceiling; its first awaited step `SubscriptionService.evaluateEntitlementAtBoot` calls `HiveUserSession.ensureOpenedForCurrentSession()` (`subscription_service.dart` ~592) and the sync, advance and rank steps do the same, which sets `HiveUserSession.currentOwnerFullId`. At that point the user was sent to `/sign-in` (the ceiling fired while `isAuthenticated` was still false). `_authRedirect` then sees an authenticated user with an OPEN owner, so `shouldGateOnSessionOpen` is false (`app_router.dart:637-647`, call at `:805`); there is no `refreshListenable` on auth state, so nothing re-routes the parked user, and `AuthNotifier` does not follow the late start either.
- **Identified**: 2026-12-02 · filed via mint_oi.sh from branch `oi545-web-start` (found by a B-pass reviewer)
- **What**: before OI-542's fix the late tail died at its first `ref.read`, so the session stayed unopened and any later navigation to a gated address went through `/restoring` (b8e3f1). After it, the tail opens the session with no restore. Reach: a start that hangs or crawls past 12 s, AND a saved sign-in, AND a local store that holds no onboarding flag (cleared site data, a new browser profile on a signed-in account), AND the user then navigates by address bar or Back to a gated address: the redirect reads the empty `onboarding_completed` and returns `/onboarding` (the c2e9f4 / 1bfeed misroute class). A returning user with local data is not affected. Two fixes, each a design change: (a) when the late start completes with a session while the router sits on `/sign-in`, route as `SplashScreen.destinationFor` would (to `/restoring`); (b) skip the session-opening steps (entitlement, advance, sync, rank) of the tail once the splash has unmounted with no owner open (they run at the next launch or at `/restoring`, which is today's behaviour for them). Option (a) needs the router from `initState` and a private-router test with the late release.
- **Done when**: with a start held past 12 s and released with a saved sign-in on an empty store, a later navigation to a gated address ends at `/restoring`, not `/onboarding`, pinned by a behavioural test in the OI-542 harness (mutated), and the diagnose `e2f6b9` `cross_account_guard` field names the outcome.

- **Outcome**: fixed in the app (no server change), plan `docs/plans/oi563-late-tail-session.md`, diagnose `b9d3f7`. Option (b) of the entry: `_navigateNext` records where it routed (`_routedToGate`), and the late tail skips its session-opening steps (`pushSnapshot` through `pruneOld`) when the splash routed away from `/restoring` (or never routed and is gone) and no owner is open (`SplashScreen.lateTailMayOpenSession`). A user routed to `/restoring` after a slow seed still gets the whole tail. Kill switch `disable_late_tail_session_guard` (removal OI-561, extended). A held start released with a saved sign-in on an empty store now ends a later navigation at `/restoring`, pinned by `test/auth/splash_late_tail_session_guard_test.dart` (mutated). The boot entitlement check (its only caller is the splash) now waits for the next cold start in this narrow case; the cost table is in the diagnose.

## OI-577 — Custom food delete (programme step 4b): local delete, durable cloud-delete queue and drain, no-resurrection filter, switch; cross-device and sign-out residuals

- **Status**: CLOSED
- **Blocked on**: none (programme step 4b, runs right after step 4a merges: `docs/plans/custom-food-manage.md` is 4a, `docs/plans/custom-food-delete.md` is this unit)
- **Verified**: never
- **Identified**: 2026-12-03 · filed via mint_oi.sh from branch `custom-food-manage`
- **Why a separate unit**: step 4's plan went through two review rounds that each produced P1s from the delete mechanism's own additions (CLAUDE.md 4.12.1): round 1 five P1 (id collision after a rename, a restore after a finished drain, a drain that deletes a re-created food, no cross-device delete, the id source), round 2 three more in what the folds added. The view and edit half has no cloud delete and no queue, so it converges first (4a). This OI names every leg of the delete half so none is dropped.
- **Legs (all in this unit)**: (1) `NutritionWriteService.deleteCustomFood` (queue FIRST, then remove every local key of the id; the id resolved from the STORED row, a non-uuid id minted v5 with the held-id check, never the repository's injected key suffix; a drain drops an entry whose id is not a uuid). (2) `PendingCustomFoodDeletes` (userBox `pending_custom_food_deletes`, a GROWABLE copy on every write: OI-270), its `docs/blast_radius.yaml` platform entry AND the `_engine` list of `test/contracts/blast_radius_sync_engine_platform_test.dart`. (3) The drain inside `_syncCustomItems`: a re-check immediately before each DELETE that no local key holds the id; `ownerChangedSince` at the sink; `DELETE ... WHERE id AND user_id`; the entry leaves only on success; failure reported with `unawaited(_reportSyncFailure(...))`, its own try/catch so the push loop still runs; `delete_custom_food` in `kNotSweptOpTypes` with the forcing test; the `food:<id>` fingerprint dropped by the drain itself. (4) A `SerialSlot` single-flight around `_syncCustomItems` (the user id read after the ticket; the `_onUserChanged` reset overlap pinned by a test). (5) No resurrection: `_restoreCustomFoods` skips a queued id and a per-user in-memory `drainedCustomFoodIds` set (the queue read fresh in the loop, only while non-empty; a restore whose rows were fetched before a drain finished, incl. the single-call pre-fetched path); a create or edit of a queued id cancels the entry and the set. (6) Switch `disable_custom_food_delete` (opt-out, debug-only, OI-95), its removal OI, the exact claim: no delete button, no drain, restore as before (the slot is NOT claimed byte-identical unless it sits behind the switch too). (7) UI: DELETE FOOD with a confirm dialog whose copy branches on the food (shared and not approved: withdrawn from the review queue, votes already cast stay; approved: the library copy stays; all: logged meals keep it; a pre-Unit-2a saved diet plan holding the food stops loading, a test). (8) Stated residuals with their own rows: a hard DELETE gives no cross-device delete (the table has no `deleted_at`; a tombstone is a migration and a pull change, the founder's call); an undrained delete is lost at sign-out (OI-253's class; an optional bounded best-effort drain in `auth_provider.dart`'s pre-wipe pushes, L-tier); votes in `community_reviews` survive a delete and a same-name re-create inherits them (server side). (9) Device checks on a FRESH second device: a deleted synced food does not return after restore; a delete made offline reaches the cloud on reconnect.
- **Done when**: every leg above is built, mutated (rule 21) and merged, the two plan-review rounds are recorded, and the device checks are on the programme's end list.
- **Plan reconciliation (review rounds 1 and 2, 2026-12-03; plan v3)**: where this entry and `docs/plans/custom-food-delete.md` disagree, the plan rules. Leg 1: the cloud id comes from the STORED row only; no stored uuid means the food never reached the cloud and NOTHING is queued (no v5 is minted for a delete). Leg 3: the drain does not judge "a local key holds the id" itself; it calls `settleQueuedCustomFoodDelete` under the writer lock (a key at or after the entry's `deleted_at_ms` is a re-create, an older key is the remainder of the delete and is removed); an entry whose id is not a uuid is dropped; the user id is read AFTER the ticket; the queue is removed by the (id, deleted_at_ms) pair. Leg 7: a saved diet plan stamped with `food_type` always loads (its items render from stored name and macros); an unstamped plan cannot hold a custom food; both pinned by tests. No `SyncSkipIndex` API is added (the pass's own `commit(liveKeys)` prunes the fingerprint). Residual OIs: OI-580 (cross-device), OI-581 (votes), OI-582 (retry), OI-583 (switch removal), OI-253 (sign-out). Round 2 changes: settle classifies a key by its digits (`custom_food_<digits>` with ms at or after `deleted_at_ms` is a re-create; every other key is a remainder), not by `created_at`; a synchronous pre-send check; the drained set is added BEFORE the entry is removed and lives in the queue file; the slot captures the user id before `enter()`; every request in the pass is bounded by a 20 s timeout; a failed key removal cancels the entry. Leg 9's "a delete made offline reaches the cloud" is: after a RELAUNCH or the next custom write (OI-582).

- **Outcome**: built and merged as programme step 4b, plan `docs/plans/custom-food-delete.md` (three review rounds, converged), diagnose `b3c7d4`, bug class 2.186, branch `custom-food-delete`. All legs built: `NutritionWriteService.deleteCustomFood` (queue FIRST, stored uuid only, every local key), `settleQueuedCustomFoodDelete` under the writer's lock (the key decides, no clock), `PendingCustomFoodDeletes`, the drain inside the single-flight `_syncCustomItems` (every request bounded), create / edit cancel a queued entry, the restore skips a queued or drained id, the sheet's DELETE FOOD with one neutral confirm, switch `disable_custom_food_delete`. 66 mutants, all red (the first run's three survivors were real test gaps, fixed). Residuals each have their own row: OI-580 (no cross-device delete), OI-581 (votes), OI-582 (retry, late-landing requests; blocked on the founder), OI-583 (switch removal), OI-253 (sign-out). The device check is on the programme's end list: delete a custom food, relaunch, it is gone from Your foods and the Search tab.


## OI-399 — getProgressSummary adherence_pct reports 0 when nothing planned, counts today before done, counts travel days (getProgressSummary.ts:63-65,138-140)

- **Status**: CLOSED
- **Blocked on**: its own L-tier batch (Edge Function) and a deploy go (§4.3)
- **Verified**: 2026-12-04 (the fixture both sides run, the handler tests; live after the 4e-ii-b deploy)
- **Identified**: 2026-10-23 · filed via mint_oi.sh from branch `dow-skip-rate`

Server coach tool `supabase/functions/_shared/tools/progress/getProgressSummary.ts:63-65,138-140` `adherence_pct`: reports 0 when nothing was planned (OI-390 class (a), empty means zero), counts today before it is done, counts travel days (`_shared/workout_statuses.ts`). FREE tool answering "how am I tracking". Live exposure: none of 357 interactions mention adherence. Found by the sweep `(adherence|rate)_?(pct|percent)` with `> 0 ? … : 0` (OI-390 round 4 B P2-1).

- **Outcome**: closed by OI-538 Landing 4e-ii-b (diagnose `4e2b7d`, branch `l4e2b-adherence`). `getProgressSummary` now states adherence by the app's rule (`_shared/adherence.ts`, a port of `getWorkoutAdherence`): no `adherence_pct` when nothing was planned (never 0), today counted only once completed, the app's `classifyScheduleDay` (the old status set `_shared/workout_statuses.ts` is deleted; travel and pause statuses were already removed by ADR-0023, an unknown status is due as in the app), floor rate; a failed or late read says `adherence_unavailable`.


## OI-612 — Server PR / history readers skip rows whose IST day does not resolve; check the app's treatment and align (one rule, OI-538 4f)

- **Status**: CLOSED
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-12-04 · filed via mint_oi.sh from branch `l4f-one-rule`

- **Outcome**: verified_clean at the OI-538 4f-i build (`docs/audit/coach-parity-l4f.closure.yaml`). Every server PR / history reader skips a row whose IST day does not resolve (`supabase/functions/_shared/exercise_day.ts` `resolveDay`), and the app's restore dates rows by the same rule (`lib/core/services/sync/exlog_restore_rules.dart:17-21`); the PR series skips an undated row too (`lib/features/train/services/exercise_pr_series.dart:200`). The app never holds a row the server would skip, so there is no difference to align.


## OI-596 — Sunday recap push and weekly report name the week from user_progress.current_week, which the app always writes as 1 (one rule, OI-538 4f)

- **Status**: CLOSED
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-12-04 · filed via mint_oi.sh from branch `l4f-one-rule`
- **Surfaces**: `fn:weekly-report`, `fn:weekly-recap-ready`

- **Evidence** (4f inventory, verified by reading both sides): App writers of `user_progress.current_week`: `lib/shared/repositories/user_repository.dart:1022`, `lib/shared/services/pro_phase_advance.dart:482`, `lib/features/onboarding/providers/onboarding_provider.dart:660,979` (all `1`); the coach snapshot projects the program week instead (`ai_snapshot_builder.dart:185-192`). Readers: `supabase/functions/weekly-recap-ready/index.ts:235,269` ("Week N debrief ready") and `supabase/functions/weekly-report/index.ts:233` (`reportWeekLine`). Every non-hold push says "Week 1".

- **Outcome**: verified_clean at the OI-538 4f-i B-pass (seat C finding 1; `docs/audit/coach-parity-l4f.closure.yaml`). The evidence above read the Hive writers only. The CLOUD column is filled by the sync, which projects the program week: `lib/core/services/sync/sync_profile.dart:406-424` `_buildUserProgressRpcParams` -> `WorkoutScheduleReadService.currentWeekColumnProjection` (`workout_schedule_read_service.dart:1707-1712`, `getProgramWeek(phase)` unless `disable_program_week_projection`; diagnose 2026-07-21), pinned by `test/contracts/program_week_projection_behavioral_test.dart`. Live 2026-12-04: `user_progress.current_week` holds weeks 1 to 9 across users, not a constant 1. The recap push and the weekly report state the app's program week; the doc rows are `test:` rows.

## OI-609 — Constants parity table (OI-538 4f-ii): prices paise/rupees, plan days 30/365, day swap 1/3, referral 7 pinned TS<->Dart

- **Status**: CLOSED
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-12-04 · filed via mint_oi.sh from branch `l4f-one-rule`
- **Surfaces**: `fn:create-razorpay-order`, `fn:razorpay-webhook`, `fn:verify-payment`, `fn:redeem-referral`, `fn:consume-day-swap`, `fn:assess-body-composition`

- **Evidence** (4f inventory, verified by reading both sides): 4f-ii constants table (OI-538): every number both sides state with no test reading both. TS twins: `create-razorpay-order/index.ts:71-72`, `razorpay-webhook/index.ts:73-74` and `verify-payment/index.ts:70-71` (34900 / 299900 paise), plan days 30 / 365 (`razorpay-webhook/index.ts:689,691,769`, `verify-payment/index.ts:572,574,696`), `consume-day-swap/logic.ts:12-13` (free 1 / PRO 3; app `day_swap_allowance.dart:30-31`; `founder_digest_caps_mirror_test.dart:394` compares index.ts with logic.ts only), `redeem-referral/index.ts:38-39` (7 days; app `lib/core/copy/referral_copy.dart:11`), and the founder-only price literals `admin-dashboard-data/index.ts:48-49`, `_shared/founder_digest_content.ts:235-238`, `telegram-admin-bot/index.ts:176-177`. The Dart tests that name 34900 (`razorpay_checkout_options_test.dart:10`, `payment_end_estimate_test.dart:154`) read the Dart side only. Also: the app's own fallback text "Try again in 30 days." (`lib/features/profile/screens/edit_profile_screen.dart:1947`) beside the server's 30-day interval (`assess-body-composition/index.ts:101-117`).

- **Outcome**: closed_in_commit at OI-538 4f-ii (`docs/audit/coach-parity-l4f2.closure.yaml`). `test/contracts/server_constants_parity_test.dart` pins every number both sides state: the paise prices of the three payment functions and `_shared/payment_writer_harness.ts` against `AppConstants` x 100 (with the plan each price means, at every ternary and `=== price` return, use counts pinned); the founder-only rupee prices and the OFF-path coach text; the plain-path plan days against `estimatePaidEndDate` and the stacked days in migration 161 `record_paid_subscription`; the day-swap limits (the enforcing `index.ts` pair, `logic.ts`, the coach routing line, `DaySwapCopy.spentBodyFree`); the referral window, grant, conversion window, vesting and rewards (`redeem-referral`, migration 182 `process_referral_conversions`, `ReferralEligibility.computeDaysRemaining`, `ReferralCopy`, the welcome line) with two scans over every referral and swap string, counts pinned; and the 30-day body-composition interval against the app fallback. Beside each value its uses are pinned (the plan a price or a day count is applied to, `isPro ? PRO : FREE`, the referral window compare and grant, the SQL interval uses). No value differed on the base tree. The OI-609 rows of the six surfaces are `test:` rows (prices and plan days split into two rows each).

## OI-536 — AI coach: a plan change that only partly worked is shown as a full success

- **Status**: CLOSED
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-11-29 · filed via mint_oi.sh from branch `coach-partial-success`

**What.** Six coach tools return success with `data['partial_errors']` when some items succeed and others fail (`tool_dispatcher.dart`: modifyWorkoutForInjury, rescheduleWeek, generateHotelWorkout, regeneratePlanBlock, switchGoal, scheduleTemplate). No code under `lib/` or `supabase/functions/` reads it. All six are `destructive`, so the user sees the confirm sheet close and an `Applied: <preview>` pill; no partial branch logs telemetry. The coach is not sent the execution result.
**Probed 2026-11-29 at d0c667de (temporary test, real dispatcher).** All six return `success: true` with one item failed. Reachable without synthetic data: scheduleTemplate on a PAUSED date (the planner marks it `willReplace`, the apply rejects it). Injury and reschedule need a row to change between preview and confirm. hotel / regenerate / switchGoal fill `partial_errors` only from a bad date string, which their planners do not produce.
**Same family, found by the probe.** (a) hotel, regenerate and switchGoal ignore `upsertScheduled`'s `WriteResult` (reschedule ignores it for the destination row; `swapExerciseInDay` and `assignTemplateToDate` ignore it too), so a failed write is listed as done with no `partial_errors` (hotel / regen / template-deleted probed with an unwritable value; reschedule probed: reported moved, neither row written). (b) scheduleTemplate counts `templateMissing` as scheduled (probed). (c) switchGoal's apply loop skips only `completed`, so it overwrites a PAUSED day with a planned one (probed at the dispatcher; its planner `RegeneratePlanPlanner` filters only completed, read not run). Commit 9be64579 (C3, d6b9c7) added the paused guard to hotel, regenerate and scheduleTemplate, not to switchGoal.
**Not this.** OI-403 (injury tags).
**Landing 2a built 2026-11-30 22:43 IST (branch `coach-parity-l2`, plan `docs/plans/2026-11-30-coach-parity-l2a-truthful-results.md`, two review rounds, diagnoses `7c2e91` + `b3d5f8`).** The on-screen half: every offered change that was not made is recorded with a reason (`not_applied`, read only by `tool_outcome.dart`); the confirm sheet announces a partial result with the days left out; the pill reads `Applied in part: <days>` in amber and stays 30 minutes; a failure now means nothing changed. Family items: (a) fixed for every coach handler, `assignTemplateToDate`, `unscheduleTemplateFromDate`, `swapExerciseInDay`, `shortenDay` (the app-side sites that remain are OI-543); (b) fixed; (c) is moot since pause was removed (Landing 1). Founder approval of the UI is by the standing 2026-11-30 instruction to run the board; device checks are listed in the plan, section 9. **Still open here:** the coach is not told the result of its last action; that is Landing 3 (snapshot).
**Landing 3c built 2026-12-01 11:20 IST (branch `coach-parity-l3c`, plan `docs/plans/2026-12-01-coach-parity-l3c-recent-actions.md`, six review rounds, diagnose `a7e3c9`).** The coach half: after APPLY or a dismiss of one of the six list-applying cards, the outcome is recorded on the device (`CoachActionLog`) and sent in the chat snapshot as `recent_actions` (applied / applied in part / changed, not finished / nothing changed / failed / declined, with the card's own line and the pill's words for the days left out); both proxies tell the model to answer from it (switch `DISABLE_COACH_RECENT_ACTIONS_RULE`, removal OI-551). Also: an empty reshuffle or hotel plan now reads "No changes were made" on the card, not "Week reshuffled". Live after the merge, the two proxy deploys and the next APK; founder device checks listed in the plan-review record.
**Done when.** Founder-approved UI and coach-reply behaviour for a partial apply is built, with tests; the founder rules on (a)-(c).

- **Outcome**: closed_in_commit at the OI-538 close (`docs/audit/coach-parity-close.closure.yaml`, entry A8-partial-success-shown-as-success). Landing 2a (PR 373) made a coach action report only what it did; Landing 3c (PR 377) tells the coach the outcome of its last action. Device checks of 3c wait on the next APK and are tracked by OI-551.

## OI-538 — Coach tools and app screens follow different rules for the same job (audit 2026-11-29)

- **Status**: CLOSED
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-11-29 · filed via mint_oi.sh from branch `coach-partial-success`

**What.** Audit of the 22 coach tools against the app's own routes for the same job. Probed 2026-11-29 22:11 IST at d0c667de with a temporary test (real services, real planners, real exercise library; same seeded week for every path: +1 paused via `pauseRange`, +3 completed, +5 `moved`). Read tools compared by code reading only.
**Schedule writers (probed).**
- (1) Edit Profile rebuild (`WorkoutScheduleReadService.generateAndScheduleFromDate`, deletes every non-completed row from today, :420-432) turns the paused day into planned and overwrites the `moved` row. Coach switchGoal does the same (real planner). Recurrence of d6b9c7 and e8f4a3 on paths those fixes did not cover.
- (2) Coach regenerate and hotel keep the paused day at apply, but their previews mark it `replacing=true`; all three coach rebuilds overwrite the `moved` row (the apply loops skip only completed/paused).
- (3) `copyWeek` (`workout_schedule_write_service.dart:513`) overwrites a COMPLETED target day back to planned, plus paused and moved. It has no screen caller (only `train_provider.dart:1079`), although business-rules.md lists "copy week to week" as a free feature.
- (4) `assignTemplateToDate` (shared by Train SCHEDULE, Template Builder and the coach) refuses paused/completed/missing but overwrites a `moved` row. Train SCHEDULE (`schedule_template.dart:173-180`) reports only `alreadyCompleted`, so a paused or missing-template day is announced as scheduled; Builder counts `AssignTemplateOk` and explains only a zero count, blaming the phase end. The coach preview marks a paused date `willReplace`.
- (5) `swapExerciseInDay` / `shortenDay` edit a paused or moved row at the service level; the coach's swap handler blocks terminal rows (today only), its shorten handler takes a date and has no terminal guard.
- (6) A coach multi-day template appears in Train as separate "<name> - <day>" templates; Train schedules one day, the coach schedules the whole group from any one id.
- (7) No route un-pauses a day; Travel Mode (`swap_service.dart:939`) has no caller; pause exists only as a coach tool.
**Read tools (code read, sub-agent; two claims re-read by me).** getPromotionStatus counts a streak of back-to-back calendar days (`getPromotionStatus.ts:223-238`, gap ≤1.5 d) while the app uses the schedule-aware walk with rest days and freezes (`workout_repository.dart:296`), and its streak ETA uses 1 day per streak day (:304-307). PRs: the coach reads the stored `is_pr`, set from weight only (`workout_write_service.dart:479-499`), so bodyweight / timed / cardio PRs shown on the PR chart are invisible to the coach (`getPRTimeline.ts:93`). Not re-verified by me: nutrition averages include partial days the History screen drops; volume = best weight × total reps vs the app's per-set sum; weeks-since-signup source; form cues omit breathing/warmup and miss custom exercises.
**Read tools, re-read by me 2026-11-30 (code read, not run).** Confirmed: getNutritionHistory averages over every day with a log (`getNutritionHistory.ts:242-255`) while the History screen leaves out partial days under 25 % of the target or 300 kcal (`nutrition_history.dart:216-242`); getExerciseHistory / getProgressSummary volume is best weight x total reps (`getExerciseHistory.ts:104-106`, deliberate since L1b T2: the cloud summary row has no per-set weights) while the app sums each set, so it is higher when set weights differ; getFormCues has no breathing or warm-up text (the cloud `exercise_library` has no such columns, `getFormCues.ts:9-11`) though its description offers breathing, and finds no custom exercise. getExerciseHistory and suggestMeal are PRO tools; no PRO gate was found on the app's per-exercise chart (not run). Earlier audits (L1b coach history tools 2026-10-06, coach workout parity 2026-11-10, OI-493 meal log) fixed named defects in these tools; none compared every tool's rule with the app's rule. The app already sends its own streak in the snapshot (`ai_snapshot_builder.dart:202-207`, `:1632`), so getPromotionStatus gives a second, different one.
**Three further areas, audited 2026-11-30 17:34 IST at d0c667de (code read by three sub-agents; items marked [me] re-read by me on both sides; nothing was run).**
- *Coach instructions (`_shared/captain_manual.ts`).* [me] The rank ladder text (:188-205) is not the app's: 10 rungs vs 11 (`Lt` missing), LS 16 / PO 60 / CPO 100 streak vs 14 / 30 / 50 (`rank_ladder_data.dart:200-212`), a "workout-count track" (SubLt 100 ... Capt 500 workouts) where the app gates on weeks of service plus completion rate (`:224-`), no deployments gate; `ceremony_text.ts` already states weeks, not workouts. [me] "Voice notes to coach" listed as a PRO unlock (:119), free since 2026-05-03. Price stated as 349 / 2,999 for every build (:110); the Play price is decided as 449 / 3,499 (not checked against a store build). The manual states no rule for streaks, freezes, the phase-unlock rule or "on target", so those answers are the model's own. No test pins the manual's rank numbers.
- *Snapshot (`ai_snapshot_builder.dart`).* [me] `today_workout.type` is `schedule['type'] ?? workout_name` (:1281) and the generator stamps `type: 'workout'` (`workout_schedule_read_service.dart:304`), so the coach is told today's workout is "workout"; `_getCurrentPlanSummary` (:1505-1519) keys sessions by the same field and skips only uppercase `REST`, so the week collapses to one "workout" entry plus "rest" (the test fixture uses `type: 'PUSH A'`, which no writer produces). [me] Two streak numbers in one snapshot: stored `current_streak_days` (:206) and the live walk (:1632). [me] `personal_records` is max `weight_kg`, top 5 by kilos (:1046-1072), so reps / timed / distance PRs never reach the coach. [me] `daily_targets` falls back to 0 (:226-236) where the screens use `resolveNutritionTargets`. Not re-read by me: rank weeks from the first `wlog_` vs `phase_started_at`; `this_week_workouts` counts paused / moved / dropped rows as planned; program week 1-12 vs week-in-phase.
- *Server jobs.* [me] `streak-guardian` reads no schedule row, so the 8 pm streak push goes out on a rest day. [me] `workout-window-closing/index.ts:137` excludes only completed / paused / skipped / rest, so a `moved`, `dropped` or `travel` row draws the 9 pm push. [me] MCPO gap rule: server tests days since the last workout (`rank_engine.ts:84`), the app tests `longest_gap_days` (`rank_service.dart:452`), which no code writes. Not re-read by me: rank weeks from `users.created_at` vs `phase_started_at`; `plateau-alert` (weight flat + calories over target, SQL in migration 028) vs the app's `plateau_scan.dart` (flat e1RM), with a third version in `weekly-report`; nutrition "on target" in `weekly-report` (calories only), `morning-alert` (flat 100 kcal), `protein-gap-alert` (60 %) vs the app's 10 % + 90 % protein rule; `weekly-recalc` completion denominator counts rest / paused / moved / dropped; `i-see-you-callout` "deep streak" = 14 days in 28; UTC day windows in `rank_engine.ts:144-148,283`, `re-engagement`, `future-prediction`, the plateau SQL; PR pushes follow the weight-only `is_pr`. Reported as agreeing: ladder + gates between `rank_engine.ts` and the app, partial day, completed-day count, PRO decision, hold weeks.
**Founder rulings 2026-11-30 17:26 IST.** (a) Remove pause: streaks and freezes are the only protection (reverses the 2026-09-18 "paused days x streak" decision). (b) Delete the uncalled `copyWeek` code and correct the free feature list (hold week is what a free user has). (c) Coach and app must follow one rule (standing instruction). (d) Remove Travel Mode together with pause (`swap_service.dart` `activateTravelMode`, no caller). Removal footprint by grep, before any plan: `paused` / pause tool in 20 `lib/` files, `travel` in 11, 23 test files, plus `sot_registry.yaml`, `business-rules.md`, `functionality-flow.md`, `ai.md`, `sync.md`, `lib/features/ai_coach/CLAUDE.md`, `scripts/check_workout_schedule_split.dart` and the server tool. No plan written yet; no code changed.
**Rulings and checks 2026-11-30 18:08 IST.** (e) MCPO gap rule: the app adopts the server's rule (days since the last workout > 14, `evaluate-rank-promotions/index.ts:267-275`); the app's `longest_gap_days` read (`rank_service.dart:452`, `:511`) has no Hive writer (`user_repository.dart:427-432`) and goes. (f) Rank weeks count from onboarding (`phase_started_at`), on the server and in the snapshot too. (g) Plateau, checked: ONE definition exists in the app since generator step 4 (2026-11-16, founder d82): a compound lift whose best-set e1RM is flat within 5 % over >= 3 sessions spanning >= 28 days in a 63-day window (`plateau_scan.dart`, `plan-engine-detail.md:210`), used by the generator and by the coach notice (`pattern_detector.dart:154`, the same scan). The server has two older rules under the same word: the PRO "Plateau Check" push (weight range < 0.3 kg over 10 days AND average calories > target + 100, migration 028 `:181-226`; message "weight hasn't moved in a while") and the weekly report (no PR this week AND weight within 0.3 kg, `weekly-report/index.ts:427-435`). Founder ruling 2026-11-30: the defined plateau is the only plateau; the push and the weekly report use it and the two older weight-based rules go.
**Landing 1 of 4, removals (built 2026-11-30 19:00 IST on branch `coach-partial-success`).** Rulings (a), (b), (d): the pause tool and `paused` status, Travel Mode and the `travel` status, and the uncalled copy-week code are removed from the app and the server; streak freezes are the only protection for a missed day; `moved` / `dropped` stay invisible to the streak and the rank rate. Plan `docs/plans/2026-11-30-coach-parity-l1-removals.md` (three review rounds), decision record ADR-0023, tests `test/contracts/pause_travel_copy_week_removed_test.dart` and `test/contracts/streak_terminal_rows_invisible_test.dart`. Still open on this entry: landings 2 (schedule changes and honest messages), 3 (coach matches the app) and 4 (server jobs).
**Landing 1 merged and deployed 2026-11-30.** PR #370 merged 20:44 IST (main `cdf6ab95`; CI green on `f64577ce`, sweeps run; B-pass `docs/reviews/coach-parity-l1-bpass.md`, four seats, no P0/P1, 16 findings folded). Six Edge Functions deployed 20:45-20:47 IST from the merged source, each with its live `verify_jwt` flag stated and a rollback payload rebuilt from `13bf45fe` beforehand: `ai-proxy` v115 -> v116, `weekly-report` v45 -> v46, `evaluate-rank-promotions` v29 -> v30, `future-prediction` v25 -> v26, `proactive-coach-promotion` v23 -> v24, `workout-window-closing` v25 -> v26. Boot check: every module answered with its own 401 (the two gateway-protected ones with the public key), no BOOT_ERROR. Live bundle check: the deployed `ai-proxy` body holds 21 tool definitions and the strings `pausePlan` / `pause_plan` zero times. NOT done by me (needs a signed-in test account, which only the founder opens): one real chat turn asking the coach to pause the plan; it is on the founder's check list for the close of this work.
**Landing 2a of 4 (built 2026-11-30 22:43 IST on branch `coach-parity-l2`).** Schedule writers (4), (5) and the honest-result half of (1), (2): a coach action never reports more than it did (diagnoses `7c2e91`, `b3d5f8`; OI-536 has the detail). `assignTemplateToDate` reports a failed write and both Train routes show every refusal in one wording (`TemplateAssignCopy`); `swapExerciseInDay` / `shortenDay` refuse a moved or dropped row at the service; the three coach previews no longer say "replaces" for a workout that had moved. NOT changed, by the recorded decision in `d6b9c7`: a rebuild, hotel workout or template still replaces a `moved` row. Found on the way and filed: OI-543, OI-544. Item (6) is Landing 2b.
**Landing 2b of 4 (built 2026-12-01 00:40 IST on branch `coach-parity-l2b`).** Item (6): a template is ONE day for the coach as for Train (diagnose `9d4e1b`). Measured first: the "group" of a coach split lived in five Hive-local fields that only `createTemplate` wrote and the next template restore dropped, so after a relaunch the coach put ONE day on every date and the same split could be created twice. `scheduleTemplate` now names a template for each date, the group fields are gone, `createTemplate` writes through `upsertTemplate` with one name rule shared with the Template Builder (`TemplateNames`), and Train and the coach's snapshot list templates in one order. Also fixed: OI-270 (a device's first template delete queued no cloud delete). Filed: OI-546 (a Builder save unschedules a template's days put there by SCHEDULE or the coach). Template sets as one card in Train: not built, recorded in the plan for the founder.
**Not this.** OI-536 (partial success shown as full success), OI-403.
**Done when.** The founder rules which jobs must behave identically on both routes and which coach-only abilities get a manual route; each ruled item is fixed with a behavioral test, or closed by that ruling.

- **Outcome**: closed_in_commit at the OI-538 close (`docs/audit/coach-parity-close.closure.yaml`, 78 entries). Every audit finding, ruling (a) to (g) and issue filed on the way has a terminal entry there: the audit's schedule writers, read tools, coach instructions, snapshot keys and server jobs are fixed by landings 1 to 4f (PRs 370 to 430), each with a regression test and a per-landing ledger. Rule 25 and `docs/architecture/coach-one-rule.md` keep the coach and the app on one rule. The differences the later measurement found are open issues of their own (OI-591 to OI-616), each in the ledger with what it waits on.

## OI-548 — The stored is_pr flag is weight-only while the PR list ranks each logging type in its own unit

- **Status**: CLOSED
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-12-01 · filed via mint_oi.sh from branch `coach-parity-l3a`

**What.** The stored `is_pr` flag on a workout log is decided by weight alone: `_rescanPrFor` (`workout_write_service.dart:479-500`, called at line 301) compares `weight_kg` strictly (`maxWeight > bestBefore`). The PR list ranks each logging type in its own unit (`WorkoutRepository.loadAllExercisePRs`, `workout_repository.dart:947`). So a bodyweight-reps or time PR never sets the flag, and a weight increase on a reps-type log can set it. Readers of the flag: the receipt card (`workout_receipt_card.dart:428`), the expanded exercises and the exercise preview (`expanded_exercises.dart:44,114`, `exercise_preview_sheet.dart:44,259`), sync (`sync_workout.dart:456`) and the coach snapshot (`ai_snapshot_builder.dart:1371,1774`).
**Done when.** The flag is decided by the same per-logging-type rule as the PR list, with a test per logging type (weight, reps, time).

- **Outcome**: closed_in_commit at the OI-538 close (`docs/audit/coach-parity-close.closure.yaml`, entry G-OI-548). Landing 4e-i removed the stored flag instead of fixing its rule: no device code writes or reads `is_pr`, and the PR rule (`prFlagsOf`) decides every surface (`test/contracts/exlog_is_pr_read_ban_test.dart`, diagnoses b3a2f7 and b3b2c9).

## OI-550 — morning-alert names yesterday's workout as today's: it reads yesterday's pushed snapshot

- **Status**: CLOSED
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-12-01 · filed via mint_oi.sh from branch `coach-parity-l3a`

**What.** `morning-alert` reads the user's YESTERDAY pushed daily snapshot (`supabase/functions/morning-alert/index.ts:236-244`) and prints "<today_workout_name> is scheduled today." (`message.ts:19,73-74`). The name is yesterday's day. Today the value is only the type word ("workout" / "rest"), so the line is vague rather than wrong; any change that puts a real name in `today_workout_name` makes it a confident wrong-day claim. Landing 3a deliberately left the key byte-identical for that reason.
**Assigned.** OI-538 Landing 4 (server jobs).
**Done when.** The alert names today's planned day from a source dated today (or drops the line), with a Deno test on a snapshot dated yesterday.

- **Outcome**: closed_in_commit at the OI-538 close (`docs/audit/coach-parity-close.closure.yaml`, entry G-OI-550). Landing 4c (PR 388) builds the morning push's today line from the schedule rows (`supabase/functions/morning-alert/today_facts.ts`) and never falls back to yesterday's snapshot name (diagnose 4c7e1a).

## OI-624 — community_reviews has no owner check: an owner's own vote counts toward the 10th approve (and a reviewer may rewrite their vote), found by the step 4c Hermes security seat

- **Status**: CLOSED
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-12-05 · filed via mint_oi.sh from branch `custom-food-approve-guard`
- **Founder decision (2026-12-06)**: refuse the owner's own vote with a server rule AND make a vote immutable after insert (no UPDATE of a vote row). Sybil accounts are out of scope. Next: own plan under the rule 25 pipeline, a migration (catastrophic by content if it touches the trigger function or a policy on `community_reviews`), draft first, the founder's go at the live apply.
- **What**: found by the Hermes security seat of step 4c (2026-12-05, live SELECTs on `pg_policies`): `community_reviews` has three policies, `Users can insert own review` (`auth.uid() = reviewer_id`), `Users can read own reviews` and `Users can update own review` (`auth.uid() = reviewer_id`, USING and CHECK), and nothing relates the voter to the food's owner. So (1) an owner can vote `approve` on their OWN food and that vote counts toward the 10th (`auto_approve_community_item` counts every approve row of the item); (2) a reviewer can UPDATE their own vote row afterwards (an approve row flipped to reject lowers the next INSERT's count, a reject row flipped to approve raises it without firing the trigger, which is AFTER INSERT only); (3) the UNIQUE `(reviewer_id, item_type, item_id)` stops one account voting twice, not ten accounts (a sybil vote is a product risk, not a defect of this OI). The review screen in the app does not offer a food to its owner, but a direct PostgREST insert is not stopped. Pre-launch only testers exist; live 2026-12-05: 1 row in `community_reviews`, 0 approve votes. Step 4c's trigger guard (migration 201) does not change any of this; the owner PATCH of `approved` itself is OI-619.
- **Done when**: the founder decides how much vote integrity the launch needs (own-vote refused by a server rule, the vote row made immutable after insert, a minimum reviewer age or trust rule); then a plan under the rule-25 pipeline with a SQL rehearsal in local docker (catastrophic tier if it touches RLS or a SECURITY DEFINER function), or this entry is closed with the decision recorded.

- **Outcome**: closed_in_commit at the OI-624 apply commit. Migration 203 (`supabase/migrations/203_community_vote_integrity.sql`, applied live 2026-12-06 17:37 IST with the founder's explicit go, diagnose `02f70d`, plan `docs/plans/community-vote-integrity.md`): a BEFORE INSERT trigger refuses the owner's own vote (42501) and a vote on a missing or ownerless item (23503); the votes of an id no item row holds are purged when an item row is inserted or its id changes; `UPDATE` on `community_reviews` is revoked from the client roles (a vote is immutable after insert); `DELETE` on `public.users` is revoked from the client roles (a scope extension the review found: a client deleting its own `users` row NULLed its items' owner and its votes' reviewer, so its own votes passed and repeated). Rehearsed by `test/sql/community_vote_integrity_local.sh` (118 checks after the Hermes fold, 50 mutants red); the client drops a refused item (`isCommunityVoteItemRefusal`, ships with the next APK). Not covered, by the founder's decision or by design: sybil accounts (a second account made after delete-account), an owner who can PATCH `approved` (OI-619), votes the purge already deleted cannot be restored by the rollback.

## OI-623 — Should the coach suggestMeal tool offer the user's own saved foods? (programme step 7 question for the founder)

- **Status**: CLOSED
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-12-05 · filed via mint_oi.sh from branch `saved-food-values`
- **Founder decision (2026-12-06)**: yes, the coach `suggestMeal` offers the user's own saved foods, using the step 7 rule (`saved_foods.ts`; a blank macro is unknown, not 0). Next: plan under the rule 25 pipeline, `coach-one-rule.md` row updated, a Deno test and a Dart parity test on one fixture; the ai-proxy deploy needs its own go.
- **What**: step 7 makes the AI food log and the coach's `logMealByText` use the values of the user's own saved foods. The coach tool `suggestMeal` (`supabase/functions/_shared/tools/nutrition/suggestMeal.ts`) still suggests from the shared food library only; the app's own food search lists the user's own foods first (`food_search_own_foods`). Whether `suggestMeal` should offer the user's own foods is a product question, not a defect fix: it would put a user-typed name into a model reply and bring in the unknown-value rule (a blank macro is unknown, not 0).
- **Surfaces**: `tool:suggestMeal`
- **Done when**: the founder decides yes or no; yes = a plan under the rule 25 pipeline that reuses `saved_foods.ts`; no = this entry is closed with the decision recorded in `docs/architecture/coach-one-rule.md`.

- **Outcome**: closed_in_commit at the OI-623 build commit (PR to be merged; the `ai-proxy` deploy that makes it live is `blocked_on_user`: it needs the founder's own go). The founder decided yes on 2026-12-06. `suggestMeal` (default handler) now offers the user's own saved foods through ONE shared read and rule (`supabase/functions/_shared/saved_foods.ts` `loadSavedFoodRows`, `ownFoodCandidatesOf`, `ownFoodServingValues`; plan `docs/plans/coach-suggest-own-foods.md`, two review rounds, four seats): the values of a serving are the app's own rule (`customFoodStdFields`, fixture `own_food_serving_fixture.json`), a blank macro is unknown and never 0 (`null`, named in `unknown`, no protein-target hit, left out under a carbs cap), an own pick is marked `own`, the food type is judged from the name only (OI-599 class), no cuisine tag, the newest 200 only. Kill switch `DISABLE_SUGGESTMEAL_OWN_FOODS`, removal OI-639.

## OI-579 — A device that holds a custom food never adopts another device's edit of it on restore (step 4a residual)

- **Status**: CLOSED
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-12-03 · filed via mint_oi.sh from branch `custom-food-manage`
- **Founder decision (2026-12-06)**: yes, a device that holds a food adopts a newer cloud edit on restore without ever overwriting an edit it has not pushed (the per-row pushed marker design in Done when; the delete/tombstone call stays with OI-577). Next: own plan, x2 review, two-device test.
- **What**: found by the step 4a B-pass (seat B, finding 8). `_restoreCustomFoods` (`lib/core/services/sync/sync_community.dart`) skips a cloud row whose id any local key holds (step 4a, so a food renamed on this device and not yet pushed is not written a second time by its old-name cloud row). The old code wrote the cloud row over `custom_food_<id>` whenever the NAME was not held locally, so a rename made on another device reached a device whose local key was the restored one; the new code never adopts it. The push is a whole-row upsert, so device 1, still holding "Dal", that edits the calories later pushes "Dal" over device 2's rename "Dal Fry": the rename is lost without a message. Edits and renames of a custom food only exist since step 4a (before it a food could not be edited), so no behaviour a user had is lost; the gap is that a second device is not kept in step.
- **Done when**: a device that holds a food adopts a newer cloud version of it on restore without ever overwriting an edit it has not pushed (e.g. a per-row `pushed_fingerprint` written by the push, and the restore adopts the cloud row only when the local row still equals its last pushed state), with a two-device test (real Hive, paging stub): rename on device 2, restore on device 1, device 1's later edit keeps the rename. Decide together with the delete/tombstone design (OI-577).

- **Outcome**: closed_in_commit at the OI-579 merge. A device that holds a custom food adopts another device's newer edit on a restore, never over an edit it has not pushed. Built as `NutritionWriteService.adoptCloudFoodEdits` (under the writer lock, per food id over all keys, one `putAll`) with pure rules in `custom_food_rules.dart`; NOT the per-row `pushed_fingerprint` the Done-when sketched: the existing `customItem` skip index already holds the last confirmed fingerprint, and the plan review found that "the cloud moved" cannot be a fingerprint comparison (the cloud and the writer format `created_at`, nulls and numbers differently), so the cloud difference is normalised content, the fingerprint only proves "no unpushed edit". The restore reads a baseline (stored fingerprint and edit stamp) BEFORE its fetch, so a push confirmed or an edit made in between is never adopted over. Plan `docs/plans/custom-food-adopt-cloud-edit.md` v3 (two review rounds, four fresh seats), diagnose `0addc4`, tests `test/sync/custom_food_adopt_edit_test.dart` (the Done-when two-device test is T13), `test/contracts/custom_food_adopt_edit_rules_test.dart`, `custom_food_adopt_edit_switch_reads_test.dart`; 27 mutants all red. Switch `disable_custom_food_adopt_edit`, removal OI-640. Delete and tombstone stay OI-580. Reaches users with the next APK; the founder's device check is in OI-640.

## OI-638 — Four 'target weight reached' rules disagree: Home chart (within 0.2 kg either way), Weekly Report callout (within 0.5 kg), morning alert (within 2 kg), goal-reached card (at or past the target)

- **Status**: CLOSED
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-12-06 · filed via mint_oi.sh from branch `weight-photo-goal-reached`
- **Surfaces**: `lib/shared/widgets/weight_trend_chart.dart`, `lib/features/onboarding/target_weight_check.dart`, `lib/features/profile/services/goal_reached.dart`, `supabase/functions/morning-alert/message.ts`, `supabase/functions/streak-guardian/message.ts`
- **What**: found by review round 1 of the weight photo timeline's goal-reached card plan (2026-12-06, `docs/plans/weight-photo-goal-reached.md` section 8.5). Four places say or act on "the target weight is reached", each with its own window: (1) the Home weight chart prints "You've reached your goal weight!" when the latest weigh-in is within 0.2 kg of the target in either direction, whatever the goal; (2) the Weekly Report callout's `ProjectionCalloutKind.reached` is within 0.5 kg (Cut or Build, at least half a week of history); (3) the morning alert says "within 2 kg of goal weight" (also OI-607's rows in `docs/architecture/coach-one-rule.md`); (4) the Home goal-reached card (slice 3b) needs the latest weigh-in AT or PAST the target in the goal's direction, in tenths. So with a Cut target of 78.0 a weigh-in of 78.2 prints the chart line and shows no card, and a weigh-in of 77.0 shows the card while the chart prints nothing. The card's PR changes none of the other three.
- **Progress (2026-12-07)**: the founder decided "one rule: within 0.5 kg". Unit 1 (app, diagnose `7c2e9b`, plan `docs/plans/oi638-target-reached-one-rule.md`): `targetReached` is the one rule (within 0.5 kg short of the target or anywhere past it in the goal's direction), asked by the Home chart, the Weekly Report callout, the Home card and the date gate; `test/contracts/target_reached_one_rule_test.dart` reads them all. Still open: the two server push lines ("within 2 kg of your goal weight", morning alert and streak reminder) fire for a user who has reached the target; unit 2 ports the rule to `_shared` and needs two deploys on the founder's go.
- **Done when**: the founder picks the one rule for "target reached" (or confirms that the four lines mean different things and may differ), and every surface that keeps the word uses that rule through one shared function, with a test that reads them all.

- **Outcome**: closed_in_commit at the unit 2 commit (diagnose `a91d4f`, plan `docs/plans/oi638-server-lines.md`). Founder decision 2026-12-07: "one rule: within 0.5 kg". Unit 1 (PR 464, diagnose `7c2e9b`): `targetReached` (`lib/features/onboarding/target_weight_check.dart`: within 0.5 kg short of the target or anywhere past it in the goal's direction; goals with no direction on either side) is asked by the Home chart footer, the Weekly Report callout, the Home card and the date gate; `test/contracts/target_reached_one_rule_test.dart` reads them all. Unit 2: the server port `_shared/target_reached.ts`, pinned to the app by one shared fixture, stops the morning alert and the streak reminder from sending "within 2kg of your goal weight" to a user whose target already counts as reached. What stays, on purpose: a user 0.6 to 1.99 kg short still gets "within 2kg", a true statement that is not a "reached" claim (the 2 kg number is OI-607's); the server asks the rule about the snapshot's profile weight, not the latest weigh-in. Live only after the `morning-alert` and `streak-guardian` deploys, each `blocked_on_user` (the founder's own go).

## OI-643 — Web favicon and app icons are the Flutter scaffold defaults: the browser tab and the installed web app show no AVYA icon

- **Status**: CLOSED
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-12-07 · filed via mint_oi.sh from branch `web-obs-1207`
- **Surfaces**: `web/favicon.png`, `web/icons/Icon-192.png`, `web/icons/Icon-512.png`, `web/icons/Icon-maskable-192.png`, `web/icons/Icon-maskable-512.png`
- **What**: founder web observation 2 of 2026-12-07 (board `docs/plans/web-observations-2026-12-07.md`, unit C). `web/favicon.png` (16 x 16) and the four files under `web/icons/` are the Flutter scaffold's own images, so the browser tab, a bookmark and an installed web app show the Flutter logo. The Android icons were replaced long ago (`flutter_launcher_icons.yaml` names `assets/avya_icon.png`); the web files never were. **Writer:** the files in `web/`. **Readers:** `web/index.html` (`rel="icon"`, `apple-touch-icon`) and `web/manifest.json` (`icons`).
- **Done when**: the five files are made from `assets/avya_icon.png` (founder decision W5), the maskable two on the app background `#02070F` with the artwork inside the safe area, and a test fails if a scaffold default comes back. Reaches users with the next web deploy.

- **Outcome**: closed_in_commit at the unit C commit of branch `web-obs-1207` (founder decision W5, 2026-12-07). The five files are made from `assets/avya_icon.png`: the favicon at 32 px, the two plain icons at 192 and 512 px, the two maskable icons with the artwork at 80% on the app background `#02070F`. `test/contracts/web_icons_are_avya_test.dart` pins each file's size and fails when a file has the scaffold default's byte length again (mutated once: the scaffold favicon restored, 1 test red). Presence only: no test can see what a picture shows. Reaches users with the next web deploy.

## OI-644 — Reports Workout Frequency and This Week count use rolling 7-day windows and count rows: 'This Week 1' on a Monday morning; the rest of the app uses IST Monday to Sunday weeks

- **Status**: CLOSED
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-12-07 · filed via mint_oi.sh from branch `web-obs-1207`
- **Surfaces**: `lib/features/train/repositories/workout_repository.dart`, `lib/features/profile/screens/reports_screen.dart`
- **What**: founder web observation 4 of 2026-12-07 (board `docs/plans/web-observations-2026-12-07.md`, unit B). On a Monday morning Reports showed "Workout Frequency: This Week 1" with no workout logged that week. **Writer:** the `workout_log` rows of the workout box. **Reader:** `WorkoutRepository.getWeeklyWorkoutCounts` (the Reports "This Week" tile and the four Workout Frequency bars): it buckets by rolling 7-day windows (0 to 6 days ago is "this week") and counts rows, while every other weekly surface uses IST Monday to Sunday weeks (`istWeekMondayOf`). Earlier fixes on the same function, neither of which touched the boundary: `c2e8b4` (lifetime total under a "This Week" label), `e7a2c4` (device clock instead of the IST date). The bar labels also read "This Week / Last Week / 3w ago / 4w ago" for the weeks 0, 1, 2 and 3 back.
- **Done when**: the counts are per IST Monday to Sunday week and count DAYS trained, not rows (founder decision W4); the bar labels name the right week; the diagnose doc says whether two workout logs can exist for one IST day (the founder asked); a behavioural test covers Sunday 23:59 / Monday 00:00 IST.

- **Outcome**: closed_in_commit `d8b2f57be` on branch `web-obs-frequency` (diagnose `8b6b26`, plan `docs/plans/web-obs-workout-frequency-weeks.md`, two plan review rounds, both converged; founder decision W4). `getWeeklyWorkoutCounts` calls the pure `weeklyTrainedDayCounts`: days trained per IST Monday-to-Sunday week, a day counted once whatever the rows, days after today counted nowhere. The bars read This Week / Last Week / 2w ago / 3w ago. The founder's question: one IST day holds one workout log by key (`wlog_<IST date>`); the only per-instant writer has no caller, and a legacy double row counts once. Tests `test/contracts/weekly_workout_counts_ist_test.dart` (10 cases, incl. Sunday 23:59 / Monday 00:00 IST), `reports_this_week_count_test.dart` (+1); 6 mutants, all red. Bug class 2.196. Reaches the web app with the next web deploy and phones with the next APK.

## OI-626 — Library food rows whose calories contradict their macros: F1211 Parle G biscuit has 3.4 kcal per 100 g and ranks first in every coach suggestMeal answer (found while checking the step 6e device check)

- **Status**: CLOSED
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-12-06 · filed via mint_oi.sh from branch `oi-food-calories-contradict-macros`
- **Surfaces**: `data:assets/data/food_database.json`
- **What**: found 2026-12-06 while checking where an ml drink could appear in the coach's `suggestMeal` answer (the step 6e device check). A scan of `assets/data/food_database.json` (1444 rows) for rows whose `calories_per_100g` is under half or over 1.6 times the Atwater estimate from their own macros (4 x protein + 4 x carbs + 9 x fat, estimate at least 30) finds three, all from the import `openfoodfacts_india_v2`: **F1211 `Parle G biscuit`** (3.4 kcal and 6.9 g protein per 100 g, 77.3 g carbs, 13 g fat, serving text `180`, `standard_serving_g` 100; its macros imply about 454 kcal; the sibling rows F0676 `Parle G` is 450 and F1333 `Parle g dark biscuits` 457), F1346 `Haldiram khatta mitha` (530 kcal against an estimate of 301) and F1388 `Cadbury CHOCOBAKES CHOC- LAYERED CAKES` (466 against 274). The cloud `food_database` holds the same F1211 values (read live 2026-12-06: `calories_std` 3.4, `protein_std` 6.9).
  **Reader that surfaces it:** `suggestMeal` (`supabase/functions/_shared/tools/nutrition/suggestMeal.ts`, ranking by `protein_std * 100 / calories_std`) gives F1211 a protein-per-100-kcal of 202.9, so it is the FIRST pick for every vegetarian (and vegan-allowed, it has no meat word) caller at every calorie budget; read live at 150, 250 and 400 kcal: Parle G biscuit, then four protein powders. The app reads the same row through the diet plan food search and the free-pick arithmetic (`calories_per_100g`, `calories_std`), so a user who picks it logs about 3 kcal for 100 g of biscuits. **Writer:** the import that produced the rows (`openfoodfacts_india_v2`), then the seed asset, `seed_service` into Hive, and the migration seeds into the cloud table; no gate compares a row's calories with its macros.
- **Done when**: each of the four rows (F1211, F1346, F1388 and the macro-sum sibling F1219, found by the plan review) is decided (the calories corrected from the package label or the row removed; F1211 is not a rounding case, its calories are off by two orders of magnitude), with the asset, a seed version bump, a cloud UPDATE migration for the live rows, and a contract test that scans the asset for the same shape (calories outside the Atwater band of the macros), whose allowlist names every row it accepts and why. The scan above is the test's first draft. Needs the founder's go for the live UPDATE (draft, rehearsal and two plan reviews first, `supabase/migrations/CLAUDE.md`); the app and the coach read the corrected values after the next seed bump and the migration.

- **Outcome**: closed_in_commit at the OI-626 PR B merge (closes-oi: OI-626). Four rows, one wrong column each (F1211 calories 3.4 for 454, F1346 carbs 0.1 for 57.4, F1388 fat 0.1 for 21.9, F1219 protein 75 for 7.5), corrected in the asset with the seed at version 10 (PR 467, merge `43cab2879`, diagnose `a26d20`, plan `docs/plans/food-library-calories-macros-repair.md`) and in the live `food_database` by migration 205 (applied 2026-12-07 with the founder's go, cloud version 20261207065606; read back: the four rows hold the corrected values, the live band and macro-sum scan flags 0 rows, 1431 rows). A pure scanner (`test/contracts/food_library_calories_macros_test.dart`) runs over the whole asset with an empty allowlist; related classes are OI-641 and OI-642.

## OI-646 — Home shows REST DAY while a PRO user's next phase is being built after login: Home never reads the phase-advance in-flight signal

- **Status**: CLOSED
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-12-07 · filed via mint_oi.sh from branch `web-obs-1207`
- **Surfaces**: `lib/features/home/screens/home_screen.dart`, `lib/shared/services/pro_phase_advance.dart`
- **What**: founder web observation 1 of 2026-12-07 (board `docs/plans/web-observations-2026-12-07.md`, unit D). Right after a web login a PRO user whose phase had ended saw REST DAY with "WK 1 PHASE 5" on Home while the Workout tab said "generating"; a moment later Home showed the workout. The next phase is built at login (`ensureProPhaseAfterRestore`, from the day rollover and the background heal). **Writers:** the advance (`_runAdvanceWith`: the plan window, the day rows, then the phase counter) under `withPhaseAdvanceLock`. **Reader:** Home `_buildTodayRow`, which shows its expired-phase card only for `schedule == null && isPhaseExpired()` and otherwise draws a null today as a rest day; it never reads `phaseAdvanceInFlight`. Train waits on that signal (d9b3e7). Related: `a4e2d9` (the one-tap card), `d9b3e7`. The live sequence was NOT confirmed from telemetry (no `pro_phase_ensure` event was found for that morning): the unit's plan traces the write order first.
- **Done when**: while a phase advance is running for a PRO user, Home's today card (and whatever else on Home reads today's row) says the next phase is being prepared instead of REST DAY, repaints by itself when the build ends, and falls back to the existing one-tap card when it fails (founder decision W6); Home does not start a build itself; a behavioural test holds an advance open and reads Home.

- **Outcome**: closed_in_commit `fa59129a5` on branch `web-obs-home-preparing` (PR 473; diagnose `a7c3d1`, plan `docs/plans/web-obs-home-preparing-phase.md`, four plan review rounds, the fourth converged; code review `docs/reviews/web-obs-home-preparing-bpass.md` accepted, no P0, P1 or P2). A per-user in-memory phase-build signal (`phaseBuildRunningFor`, raised in `_runAdvanceWith` after its guards, lowered in a `finally` after the commit) and its bridge `phaseBuildRunningProvider`; Home's today slot asks the pure `homeTodaySlot` and shows the PRO card in a new preparing state (`HomePhaseSlotCard`), the header prints `NEXT PHASE`, today's row, the calendar week and the insight re-read on both edges, the plan provider when a build ends. Tests `test/contracts/phase_build_running_signal_test.dart` (the real advance held at the plan push: the founder's state reproduced), `test/home/home_today_provider_phase_build_test.dart`, `test/contracts/home_today_slot_test.dart`, `test/home/home_phase_slot_card_test.dart`, `test/features/train/phase_generating_card_preparing_test.dart`; 24 mutants, all red. Bug class 2.197. Train and four rarer states are NOT changed: OI-647. Reaches the web app with the next web deploy and phones with the next APK; the founder's device check is to log in as a PRO user on the first day after a phase ends.

## OI-645 — Three different weight graphs (Home, Reports, photo viewer): overlapping axis labels, averaged points and 'avg' tooltips, gold rings; founder wants one shared graph with every real weigh-in, a gold dot for a weigh-in and a green dot for one with a photo

- **Status**: CLOSED
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-12-07 · filed via mint_oi.sh from branch `web-obs-1207`
- **Surfaces**: `lib/shared/widgets/weight_trend_chart.dart`, `lib/shared/widgets/weight_trend_photo_markers.dart`, `lib/features/profile/screens/reports_screen.dart`, `lib/features/profile/widgets/photo_timeline_graph_view.dart`, `lib/features/profile/services/photo_timeline_graph.dart`, `lib/features/profile/services/report_photo_rings.dart`
- **What**: founder web observations 3 and 5 to 10 of 2026-12-07 (board `docs/plans/web-observations-2026-12-07.md`, unit A). The weight graph is built three times: Home (`WeightTrendChart`: date-proportional, weekly or monthly AVERAGE points on longer ranges, tooltip "avg 78.0 kg Aug 2026", weight labels printed on top of each other at the axis ends), Reports (`_buildLineChart`: every stored row at equal spacing, "3/5" date labels, a large default touch circle) and the photo viewer (`PhotoTimelineGraphView`). Photo days are gold rings on all three. Founder decisions W1 to W3: ONE shared graph; every range shows every real weigh-in (no averages; reverses D7 of `docs/plans/weight-photo-timeline.md`); a gold dot for a weigh-in and a green dot (`AppColors.ok`) for a weigh-in with a photo, no rings; clear axes; a tap on a green dot on Home still opens the photo, Reports dots are display-only. (The "display-only" Reports dots of this text were superseded by founder decision W7 of 2026-12-07: a tap on a green dot opens the photo on Reports too.)
- **Done when**: Home, Reports and the photo viewer draw the weight line through one shared widget with the same points, dots, axes and touch behaviour; no averaged point or "avg" text is left; the axis labels cannot overlap (tested at the sizes the founder saw); the nested CLAUDE.md files and `docs/plans/weight-photo-timeline.md` say what changed.
- **Progress 2026-12-07**: PR A1 (branch `web-obs-weight-graph`) moves Home and the photo viewer onto one widget, `WeightTrendGraph` (`lib/shared/widgets/weight_trend_graph.dart`): every real weigh-in day, gold and green dots, no averaged point, axis ends on step multiples (diagnose `12df59`). STILL OPEN: Reports (`_buildLineChart`, `report_weight_chart_rings.dart`, `report_photo_rings.dart`) moves in PR A2, which waits on two founder answers (plan `docs/plans/web-obs-shared-weight-graph.md`, Q1 and Q2). A2 also rewords the one comment that still says "gold ring" (`lib/core/copy/progress_photo_copy.dart:66`, an account-tier file, left out of A1 so a comment did not change A1's review tier) and the Reports ring caption.
- **Outcome**: closed by PR A1 (PR 472, merge `5f6a03c6b`, diagnose `12df59`: Home and the photo viewer on `WeightTrendGraph`) and PR A2 (branch `web-obs-reports-graph`, plan `docs/plans/web-obs-reports-weight-graph.md`, two plan review rounds, both converged; founder decisions W7, W8, W9 of 2026-12-07). Reports now mounts Home's own card (`ReportWeightTrendCard` -> `HomeWeightTrendCard`): the same weigh-ins, the range counted back from the latest weigh-in, gold and green dots (a photo on a day with no weigh-in included), a tap on a green dot opens the photo, a 200 px plot. The projection sentence is the card's footer and uses only the weigh-in days inside the chosen range (`weightTrendWindowParts`), never the joined-in older point. Reports' own chart, chips, ring overlay, ring caption and its looser weigh-in reader (`NutritionRepository.getWeightEntries`) are deleted; the "gold ring" comment is reworded. 18 mutants, all red. Reaches users with the next APK and web deploy (the founder's); the founder's check on a device is the three graphs side by side.

## OI-649 — A failing screen load shows skeleton boxes for about 50 s: Riverpod 3 retries a failed FutureProvider ten times with backoff and nothing overrides it, so /admin (a final 403) waits out the retries, and SupabaseService.callFunction has no overall time limit (a 110-150 s function hang left the page on skeletons)

- **Status**: CLOSED
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-12-07 · filed via mint_oi.sh from branch `web-obs-1207-oi-filing`
- **Surfaces**: `lib/features/admin/providers/admin_dashboard_provider.dart`, `lib/features/admin/screens/admin_dashboard_screen.dart`, `lib/core/services/supabase_service.dart`, `pubspec.yaml`
- **What**: found 2026-12-07 in the founder's web checks. Opening `/admin` with an account that is not on the admin list showed skeleton boxes for about 53 s before the clean "Not authorized" screen, although the server answered 403 within 0.2 to 1.5 s. The cloud log shows the SAME request sent 9 times in 37 s (gaps about 0.4, 2, 2, 2, 3.5, 7, 7, 13 s), the shape of an automatic retry with backoff. `pubspec.yaml` pins `flutter_riverpod ^3.3.1` (Riverpod 3 retries a provider whose future throws, by default, up to 10 times with backoff), `grep "retry:" lib` finds no override, and `adminDashboardProvider` (`admin_dashboard_provider.dart:12-15`) throws `AdminNotAuthorizedException`, a final answer, so each retry only prolongs `ScreenLoadingSkeleton` (`admin_dashboard_screen.dart:58`). INFERRED from the log pattern and the library version: confirm with a probe test that reads the provider state during the retries. Second part: `SupabaseService.callFunction` (`supabase_service.dart` `_invokeRaw`, `client.functions.invoke`) has no overall time limit; on the first attempt the function hung 111 s and 150 s and died with `WORKER_RESOURCE_LIMIT` (546), and the page stayed on skeletons throughout. Likely systemic: every screen that renders `.when(loading: skeleton)` over a provider that can throw may show its skeleton for the whole retry ladder before its error and retry button (root CLAUDE.md rule 13). Related: OI-657 (the slow database made the first call hang).
- **Done when**: a stated retry rule for providers (no retry for a final answer such as `AdminNotAuthorizedException`; a bounded retry for network errors), applied to the admin provider and checked for every provider behind a skeleton screen (list them in this entry); an overall time limit on `callFunction` that ends in the screen's error state with its retry button; a behavioural test that reads the provider state at t=0 and after the first failure and sees the error state, not loading.
- **Outcome**: closed_in_commit at the OI-649 merge (diagnose `c9a4e7`, plan `docs/plan-reviews/oi649-load-error-timeout.md`, two review rounds). Cause confirmed by reading the library: Riverpod 3.2.1 `ProviderContainer.defaultRetry` asks 10 times over 38.2 s for any thrown Exception, and no `ProviderScope` set `retry:`. `lib/core/services/provider_retry.dart` `appProviderRetry` (wired at `lib/main.dart`, `main_dev.dart`, `main_prod.dart`): a final answer is never asked again, anything else at most twice (0.5 s, 1 s). `lib/core/services/function_call_timeout.dart` + `SupabaseService.callFunction(timeout:)`: a limit per attempt (explicit wins, a coach-budget call has none, any other call 120 s); the admin call names 20 s and one gateway re-send (52 s worst case, 20 s for the observed hang); the weekly report and delete-account name their own limits. Audit of every async provider is in the diagnose doc. Tests `test/contracts/provider_retry_{rule,behavioral,wiring_pins}_test.dart`, `function_timeout_rule_test.dart`, `call_function_timeout_behavioral_test.dart`; five mutants, all red. Residue: direct `functions.invoke` sites and `callFunctionAnonymous` have no limit (OI-660); the two switches go in OI-661; device check owed by the founder: open /admin with a non-admin account and see "Not authorized" at once.

## OI-648 — Weight graph photo marker: the green dot does not read as tappable and is overshadowed by neighbouring gold dots when weigh-ins are dense; founder idea: a small pin or bubble on photo days (brainstorm first)

- **Status**: CLOSED
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-12-07 · filed via mint_oi.sh from branch `web-obs-photo-marker-note`
- **Surfaces**: `lib/shared/widgets/weight_trend_graph.dart`, `lib/shared/widgets/weight_trend_photo_markers.dart` (the one graph Home, Reports and the photo viewer draw)
- **What**: founder observation 11 of 2026-12-07 (board `docs/plans/web-observations-2026-12-07.md`), made after units A1 and A2 (OI-645) put one graph on Home, Reports and the photo viewer. Decisions W1 and W3 made a photo day a green dot (`AppColors.ok`) of the same size as the gold weigh-in dots. Two things the founder saw: (1) nothing about a green dot says it can be tapped to open the photo; (2) when weigh-ins are dense the green dot is overshadowed by the gold dots next to it. Founder's idea: a small pin or bubble on the days where a photo was uploaded, so the user sees a picture is there; it must look decent. Not designed yet: the founder asked for a brainstorm first, after the 2026-12-07 batch is complete.
- **Done when**: the founder has chosen a marker in a brainstorm (Wardroom design file read first; options shown as a before / after mock-up); the chosen marker is on the one shared graph, so on all three surfaces; a photo day is still visible between dense weigh-ins; the tap target and the tap rule on dense points (unit A's plan) still hold; a test pins it.
- **Outcome**: closed 2026-12-07 by landing 1 of `docs/plans/weight-photo-lane.md` (branch `weight-photo-lane`). The founder chose the photo lane from a mock-up of four options (pin, photo bubble, lane, camera badge): a 26 px row of camera chips above the plot on the one shared graph, so on Home, Reports and the photo viewer; a dashed line from each chip down to its day; chips under 22 px apart merge into one chip with the photo count on the latest day; a tap opens the latest photo with the chip's photos as the viewer's group; the legend reads `PHOTO · TAP TO VIEW`. The green dot and its 14 px tap are unchanged. Tests `test/contracts/weight_trend_lane_test.dart` and the lane groups of `test/widgets/weight_trend_chart_markers_test.dart`, `test/home/home_weight_trend_card_test.dart`, `test/profile/report_weight_trend_card_test.dart`, `test/profile/photo_timeline_viewer_test.dart`; 14 mutants, all red. Also fixed on the way: the card's header row overflowed at a large system font (65 px at 1.5x). The photo screen's taller graph is OI-659.

## OI-659 — Photo viewer: the weight graph is only 120 px high, so the journey looks flat; founder wants half the screen for the graph, the whole photo visible, and the goal (kg to go) and the start (filled progress) drawn on it

- **Status**: CLOSED
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-12-07 · filed via mint_oi.sh from branch `weight-photo-lane`
- **Surfaces**: `lib/features/profile/screens/photo_timeline_viewer.dart`, `lib/features/profile/widgets/photo_timeline_graph_view.dart`, `lib/features/profile/services/photo_timeline_stats.dart`, `lib/shared/widgets/weight_trend_graph.dart`
- **What**: founder observation of 2026-12-07 (evening), made while choosing the photo marker of OI-648. On the photo viewer the graph is fixed at 120 px with a 75 to 85 kg scale and no goal line, so months of weigh-ins look like a gentle slope. Founder decisions (plan `docs/plans/weight-photo-lane.md`, L5 and L6): half and half (photo half, graph half); the whole photo stays visible, no crop and no blur at its sides; a tap on the photo shows it full screen; the graph draws the goal with the distance left ("kg to go") and the start with the progress filled in; no trend line and no per-kilo marks. Home and Reports graph heights are fine and stay.
- **Done when**: on a 720 dp phone the viewer's graph is at least twice today's height and the photo keeps at least 200 px; a Cut or Build goal whose target agrees with the first weigh-in shows the goal line, the start line, the filled progress and the kg to go, and the kg to go agrees with the "of total kg done" line; Maintain or no target shows the plain graph; a tap on the photo shows it alone and a second tap or back restores the screen; tests pin the height rule, the progress rule and the photo-only state.
- **Outcome**: closed 2026-12-07 by landing 2 of `docs/plans/weight-photo-lane.md` (branch `weight-photo-lane`). The viewer's graph box is `photoTimelineGraphHeight(bodyHeight)`: 320 px on an 800 px body and 278 on a 696 px one (it was 120), with the photo keeping 200 px or more from a 542 px body up; the whole photo stays visible. For a Cut or Build goal whose target agrees with the first weigh-in the graph draws the goal line, a START line, the progress filled in and the kg to go at the latest weigh-in (total minus done, the stats line's own numbers); Maintain or no target draws the plain graph. A tap on the photo shows it alone; a second tap or back restores. Tests `test/contracts/photo_viewer_goal_drawing_test.dart`, `test/widgets/weight_trend_graph_progress_test.dart`, the OI-659 group of `test/profile/photo_timeline_viewer_test.dart`; 20 mutants, all red. Owed by the founder: a device check of the photo screen on a small phone (the photo's size at about 520 px of body height).

## OI-654 — The Coach's Queued. Tap APPLY to log it. bubble stays in the chat after the card turns to Logged

- **Status**: CLOSED
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-12-07 · filed via mint_oi.sh from branch `web-obs-1207-oi-filing`
- **Surfaces**: `lib/features/ai_coach/widgets/tool_confirm_card.dart`, `lib/features/ai_coach/models/tool_intent.dart`, `lib/features/ai_coach/services/executed_message.dart`
- **What**: found 2026-12-07 in the founder's web checks. After "log Amul shake" the Coach replied "Queued. Tap APPLY to log it." and showed the Log Meal card. After APPLY the card turned to a green "Logged" chip, but the "Queued. Tap APPLY to log it." bubble stayed in the chat (founder confirmed it remains). After the founder signed out and in again the green "Logged" chip was gone and only the old bubble remained, telling the user to tap APPLY with nothing to tap. The cloud log shows the tool call as `logMealByText` status `queued`. The source of the "Queued" text and where the card's applied state is stored are not yet located.
- **Done when**: the writer of the bubble text and of the card's applied state are named by file and line; after APPLY (and after DISMISS) the bubble no longer asks the user to tap, and the Logged state survives a sign-out and sign-in (or the bubble says what happened); a behavioural test that applies the card, restarts the session and reads the bubble.
- **Outcome**: closed_in_commit at the OI-654/655 merge (diagnose `5e8b3a`, plan `docs/plan-reviews/oi654-655-coach-queued-line-caption.md`, two review rounds, B-pass accepted). The bubble text is the MODEL's own reply, prescribed by `write_claim_prompt.ts` (writer: `updateInteractionWithResponse` stores it as is; reader: `chat_area.dart`). The reply row now carries a local-only link `tool_intents` written in the same put as the reply, the queued cards are registered before the bubble is built, and `settledReplyText` words the prescribed sentence from the card's state: `Applied.`, `Applied in part.`, `Dismissed.`, `Not applied.`, or, while the card is live, unchanged. A reply with no link (older rows, a restore from the cloud after a sign-out) reads `That card is no longer open.` The Logged chip itself cannot survive a sign-out without a cloud record of the outcome: filed as OI-663 for the founder's decision. Other stale-shape texts: OI-664. Kill switch `configBox['disable_queued_line_settle']`. Reaches users with the next APK or web deploy.


## OI-655 — The AI breakdown card cuts its unknown-values caption to one line with an ellipsis (Protein, carbs and fat u...), so the user cannot read it

- **Status**: CLOSED
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-12-07 · filed via mint_oi.sh from branch `web-obs-1207-oi-filing`
- **Surfaces**: `lib/features/nutrition/widgets/ai_breakdown_card.dart`, `lib/features/nutrition/widgets/edit_macros_sheet.dart`
- **What**: found 2026-12-07 in the founder's web checks of step 7. An AI-tab row for a saved food whose protein, carbs and fat are unknown shows "?" for each, correct, and a caption under the food name that reads "Protein, carbs and fat u..."; after the founder typed a protein value it reads "Carbs and fat unknow...". The row's text widgets are forced to one line with an ellipsis (`ai_breakdown_card.dart`, `maxLines: 1` with `TextOverflow.ellipsis`, around lines 252-275) so the sentence cannot be read. The source of the caption string is not yet located (`edit_macros_sheet.dart:108` `editMacrosUnknownCaption` builds a similar sentence).
- **Done when**: the caption is readable (shorter wording or wrapping) on a 390 px wide phone for the longest case (three unknown fields), with a widget test that renders it and finds no ellipsis.
- **Outcome**: closed_in_commit at the OI-654/655 merge (diagnose `5e8b3a`). The caption wraps with no clamp: on the AI breakdown card it moved out of the squeezed name column onto its own full-width line under the row (name and quantity keep their single line, the Obs#7 guard), in the coach meal view the clamp was removed (fixed macro columns). Tests `test/widgets/unknown_caption_wrap_test.dart` (390 px, text scale 1.0 and 1.3; structure under the Ahem test font, the DM Sans estimate is in the diagnose doc).

## OI-652 — Custom food created_at is the phone's local time stamped as UTC (16:50 stored at 11:20 UTC), so the cloud row is dated hours in the future and any reader that orders or windows by it (the Coach reads the newest 200 saved foods) is wrong

- **Status**: CLOSED
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-12-07 · filed via mint_oi.sh from branch `web-obs-1207-oi-filing`
- **Surfaces**: `lib/core/services/nutrition_write_service.dart`, `lib/shared/repositories/food_repository.dart`, `lib/core/services/sync/sync_community.dart`, `supabase/functions/_shared/saved_foods.ts`
- **What**: found 2026-12-07 in the founder's web checks. A custom food created at 16:50 IST on 2026-12-07 is stored in `user_custom_foods` with `created_at = 2026-12-07 16:50:14.938+00` while the server clock read 11:20 UTC: the cloud row is dated 5.5 hours in the future. **Writer:** `nutrition_write_service.dart:1217` `final now = DateTime.now();` and `:1291` `'created_at': now.toIso8601String()` (local time, no offset; the sibling writers at `:154` and `:899` use `.toUtc()`), pushed unchanged by `sync_community.dart:444`; `custom_food_rules.dart:389` already notes that the cloud returns `created_at` as `+00:00` where the writer stored local time with no offset. **Readers:** `food_repository.dart:59-108` (the newest `created_at` wins when keys of one id collapse) and the Coach's saved-food read (`_shared/saved_foods.ts`, the newest 200 rows). A phone in another time zone stamps a different shift, so ordering across devices is wrong. Root CLAUDE.md pitfall: a timestamp built from the local clock without an offset.
- **Done when**: every custom-food `created_at` writer (`:978` has the same shape) stamps UTC (`now.toUtc()`), existing rows are decided (a cloud UPDATE migration with the founder's own go, or left with a stated reason), and a behavioural test sets a non-UTC clock and reads the stored value.
- **Outcome**: closed_in_commit at the OI-652 merge (diagnose `9c1e4b`, plan `docs/plan-reviews/oi652-custom-food-created-at-utc.md`, two review rounds, B-pass accepted). The custom food (create, and the edit of a row with no stamp) and saved meal writers of `NutritionWriteService` stamp `utcInstantStamp(now)` (UTC, ends in Z); the three readers that order or collapse by `created_at` (`food_repository.dart`, the edit winner, the diet chart's newest-own-by-id) use `compareCustomFoodCreatedAt` (instants). The push is unchanged and sends the stored string verbatim: a push-time heal was rejected in review (a changed fingerprint makes a legacy row look like an unpushed local edit and re-pushes stale content over another device's edit). Tests `test/contracts/custom_food_created_at_utc_behavioral_test.dart`, `custom_food_created_at_compare_test.dart`, `test/sync/custom_food_created_at_push_shape_test.dart`; ten mutants, all red. Rows already stored by an older build stay as they are: parked in OI-662 (`upstream_blocked`, `reopen_when: store launch`), together with the sibling writers of the same class. Reaches users with the next APK or web deploy.


## OI-663 — The outcome of a coach card (Applied, Dismissed) does not survive a sign-out and sign-in: the cloud keeps no record of it

- **Status**: CLOSED
- **Blocked on**: none
- **Verified**: never
- **Identified**: 2026-12-07 · filed via mint_oi.sh from branch `oi654-655-coach-queued-line-caption`
- **Surfaces**: `lib/features/ai_coach/services/queued_line_settlement.dart`, `lib/core/services/sync/sync_coach.dart` (`coachRowFromCloud`), `lib/features/ai_coach/widgets/tool_confirm_card.dart`, `ai_coach_interactions` (cloud)
- **What**: found by the OI-654 plan review (2026-12-07). A sign-out wipes the coach box (the intent markers and the reply's link), and the next sign-in rebuilds the chat from the cloud, which holds the reply text and no record that its card was applied or dismissed (the tool call stays `queued`). OI-654 therefore words a restored "Queued. Tap APPLY" bubble as "That card is no longer open." (true, but it does not say whether the action happened), and the green "Logged" chip cannot come back.
- **Done when**: the founder decides between recording the outcome in the cloud row (a column or a field the server writes when an intent is applied or dismissed, read back by the restore) and accepting the neutral line; if recorded, a behavioural test applies a card, signs out and in and reads the bubble.
- **Outcome**: closed_in_commit at the OI-663 merge (diagnose `6c3d9e`, plan `docs/plan-reviews/oi663-coach-card-outcome.md`, three review rounds, B-pass). Founder decision 2026-12-08: record the outcome in the cloud, on the message, in the existing `tool_calls` column (no new column). `ai-proxy` stores the card's `intent_id` / `intent_type` on its `queued` record; the app keeps each outcome (applied, applied in part, nothing changed, dismissed) in an outbox and sends it through the function `set_coach_card_outcome` (first write wins); the restore builds the row's link with each card's recorded outcome and the bubble reads `Applied.` / `Applied in part.` / `No changes were made.` / `Dismissed.`. A card with no recorded outcome keeps `That card is no longer open.` (the cloud cannot tell "never tapped" from "the push did not land"). The behavioural test of the Done-when is `test/contracts/coach_card_outcome_writer_to_reader_test.dart` (apply through the real notifier, push through the real client, wipe the box, restore, read the bubble). Reaches users once the migration is applied, `ai-proxy` is deployed (each with the founder's own go) and the next APK / web build is out; the founder's device check and the switch removal are OI-665.

## OI-287 — Day-swap allowance is per-device: a swap on web leaves the phone showing the full weekly allowance; usage_counters has no client read path (needs EF read mode or RLS policy)

- **Status**: CLOSED
- **Blocked on**: none
- **Verified**: 2026-10-03 - live: phone daily snapshot `swaps_left`=3 after a web swap while `usage_counters` day_swap used=1; `DaySwapAllowance` (`day_swap_allowance.dart:47-62`) reads only the per-device userBox copy, corrected only by its own `consume-day-swap` reply.
- **Identified**: 2026-10-03 · filed via mint_oi.sh from branch `swap-cross-device-reconcile`
- **Outcome**: closed_in_commit at the oi287-swap-allowance-read merge (diagnose `1e852c`, plan `docs/plan-reviews/oi287-swap-allowance-read.md`, four review rounds). Founder observation and decision 2026-12-08: two swaps on the server, "3 swaps left" on the web app; fetch the count in the restore. `consume-day-swap` gained a read mode (`{mode: "read"}`, `read_mode.ts`; nothing spent, the caller's own rows, `used` raw) and its consume reply names the tier of its limit; `DaySwapAllowance.refreshFromServer` makes the account's counts the phone copy on every launch restore, sign-in restore (both in a `finally`) and app resume (2-minute throttle), server wins both ways, kill switch `disable_day_swap_allowance_read`. Tests `test/contracts/day_swap_allowance_writer_to_reader_test.dart` (group refreshFromServer), `test/sync/day_swap_allowance_restore_triggers_test.dart`, `consume-day-swap/read_mode_test.ts`; 33 mutants, all red. Reaches users once `consume-day-swap` is deployed (founder go; before that the read gets 400 and changes nothing) and the next web deploy / APK; device check owed: swap on one device, open another.

## OI-665 — Remove the kill switch disable_card_outcome_sync (coach card outcome in the cloud, OI-663) after the device check

- **Status**: CLOSED
- **Blocked on**: none
- **Verified**: 2026-12-09 - founder web check: apply and dismiss, sign out, sign in, the bubble read "Applied." / "Dismissed."
- **Identified**: 2026-12-08 · filed via mint_oi.sh from branch `oi663-coach-card-outcome`
- **Surfaces**: `lib/core/services/coach_card_outcome_outbox.dart` (`cardOutcomeSyncEnabled`, `kDisableCardOutcomeSyncKey`), `lib/core/services/sync/sync_coach.dart` (`pushCoachCardOutcomes`), `test/contracts/coach_card_outcome_writer_to_reader_test.dart` (the three-reads pin), `test/sync/coach_card_outcome_push_test.dart`
- **What**: OI-663 ships the coach card outcome record behind `configBox['disable_card_outcome_sync']` (CLAUDE.md §4.6: default ON, the switch set to `true` records nothing, pushes nothing and restores no link, so the restored bubble is the one before OI-663). The old path it keeps reachable is "no link on a restored row". The switch is read in exactly three places (`CoachCardOutcomeOutbox.record`, `pushCoachCardOutcomes`, `coachRestoredCardLink`).
- **Done when**: after the founder's device check (apply a coach card, sign out, sign in, the bubble reads "Applied."; dismiss one, same check, "Dismissed.") with migration `set_coach_card_outcome` applied and `ai-proxy` deployed, the switch, its constant, its three reads and the switch cases of the two tests are removed in one commit, and the nested docs stop naming it.
- **Outcome**: closed_in_commit at the oi665-remove-card-outcome-switch merge. The switch `disable_card_outcome_sync`, its constant `kDisableCardOutcomeSyncKey`, its getter `cardOutcomeSyncEnabled` and its three reads are removed; the two switch cases and the read-count pin of the tests are removed; the nested docs, the registry entry and `sync.md` say no switch.

## OI-600 — modifyWorkoutForInjury promises mild/moderate/severe behaviours; the app's InjurySwapPlanner ignores severity (one rule, OI-538 4f)

- **Status**: CLOSED
- **Blocked on**: none
- **Verified**: 2026-12-09 - the live `ai-proxy` v139 bundle read back through MCP `get_edge_function`: the new severity text present twice (tool file and parity pair), the old text only in the switch-off copy; smoke answered the module's own 401. NOT run on a device: whether the coach quotes the new wording is a model behaviour.
- **Identified**: 2026-12-04 · filed via mint_oi.sh from branch `l4f-one-rule`
- **Surfaces**: `tool:modifyWorkoutForInjury`

- **Evidence** (4f inventory, verified by reading both sides): `supabase/functions/_shared/tools/workout/modifyWorkoutForInjury.ts:22-24` promises mild / moderate / severe behaviours; `lib/features/ai_coach/services/injury_swap_planner.dart:68` takes `severity` and never reads it. `severity: mild` and `severity: severe` for one body part give the same swap list.
- **Outcome**: closed_in_commit at the PR 486 merge `1a727703f` (diagnose `d8f4b2`), deployed 2026-12-09 as `ai-proxy` v139 on the founder's go. Founder chose the wording fix, not planner levels: the coach is told severity changes no swap, and to advise rest and a doctor when severe (best effort). The old text is restored by `DISABLE_COACH_PARITY_TEXT_RULES=true` together with every other parity text. The registry now holds `test/contracts/coach_injury_severity_one_rule_test.dart`. If the planner ever gets severity levels, that test reds and the text must change with it.

## OI-653 — Snackbars do not go away on their own on the founder's iPhone web app (the Added to your foods message has no action and no duration, so Flutter's 4 s default should apply); 233 SnackBar sites in 63 files, cause unknown

- **Status**: CLOSED
- **Blocked on**: none
- **Verified**: 2026-12-12 - not reproduced: the founder saw the bar dismiss itself within minutes (2026-12-07); the only confirmed persistent-bar cause (SnackBars with an action, Flutter 3.41.4 `persist` default) was fixed by OI-676.
- **Identified**: 2026-12-07 · filed via mint_oi.sh from branch `web-obs-1207-oi-filing`
- **Surfaces**: `lib/features/nutrition/widgets/custom_food_sheet.dart`
- **What**: found 2026-12-07 in the founder's web checks, UNCONFIRMED. After saving a custom food on the iPhone web app the message "Added ... to your foods" stayed until the founder dragged it away, and the founder had seen the same in other places; a few minutes later the founder said it does go away on its own. The code gives this message Flutter's default 4 s (`custom_food_sheet.dart:830-838`: no action, no duration), and the app has 233 `SnackBar(` sites in 63 files (Flutter 3.41.4 per `test.yml`). Not reproduced; no cause found.
- **Done when**: reproduced on the iPhone web app with a stopwatch (open the app, save a custom food, time the message) or closed as not reproduced; if it reproduces, the cause is named by file and line and one fix covers the sites.
- **Note 2026-12-11 (OI-676)**: Flutter 3.41.4 keeps a SnackBar WITH an action on screen for ever (`persist` defaults to `action != null`). That explains the UNDO bars, not this case: "Added to your foods" has no action, so the 4 s default applies. OI-676 fixed the six action sites; this entry stays open for the iPhone case.
- **Outcome**: closed as not reproduced on the founder's call 2026-12-12 (18:45 IST). No code change. Reopen with a stopwatch timing on the iPhone web app if it recurs.

## OI-685 — Diet chart Grams view: ghee and cooking oils should read ml like the other liquids (16 rows missing weight_unit ml; asset, seed v11, cloud migration, tests)

- **What**: founder 2026-12-13 (build +51): the Grams view shows Coconut Milk 60 ml but Ghee 10 g. 16 library rows (ghee F0402 F1345; oils F0717-F0722 F0945-F0947 F1172-F1175 F1354) lacked `weight_unit: "ml"`. Plan `docs/plans/ghee-oils-ml.md`, diagnose `a6c3e8`.
- **Done in code (branch `ghee-oils-ml`)**: asset flag on the 16 rows, seed v11, tests (behavioural v10 box test, mutation-proven), migration 210 `supabase/migrations/210_food_database_weight_unit_fats_oils.sql` rehearsed in docker and APPLIED LIVE 2026-12-13 on the founder go (post-apply read: 161 ml rows, 16 of them these ids). `standard_serving_g` untouched.
- **Rule 25 gap CLOSED by the apply**: the coach (`suggestMeal` via `servingUnitOf`) reads the cloud column and states grams for these 16 rows while the app states ml. Closed when migration 210 was applied.
- **Flagged to the founder, not changed**: oils about 0.92 g/ml and ghee about 0.91 g/ml, so stored 14 reads "14 ml" (true ~15) and 5 reads "5 ml" (true ~5.5). Adjacent liquids left in grams for a decision: creams F0406 F1098, honey F0723 F1320, maple syrup F0724, sauces and dressings, vinegars.
- **Done when**: the PR merges, the build ships and the founder device check passes.
- **Status**: CLOSED
- **Verified**: 2026-12-13 - code, tests, migration 210 (live read: 161 ml rows, 16 of them these) and B-pass `docs/reviews/f0515e10b-review.md`; the founder device check after the next build is still owed (Grams view ghee and oils in ml, calories and macros unchanged, shopping and log rows match)
- **Identified**: 2026-12-13 · filed via mint_oi.sh from branch `ghee-oils-ml`
- **Outcome**: closed 2026-12-13 by PR 510. If the device check fails, reopen with the symptom.

## OI-476 — telegram-bot/ is tracked and dormant: bot.py receive_email links a Telegram chat to any account by typed email with no proof of ownership, and morning-alert still reads telegram_connections

- **Status**: CLOSED
- **Blocked on**: the founder: keep or delete `telegram-bot/` and the `morning-alert` Telegram fallback (Telegram is dropped from the app, OI-466). Ledger row `TG-BOT-FATE` in `docs/audit/telegram-surface-off.closure.yaml`.
- **Verified**: 2026-11-06, by reading (nothing run): `git ls-files telegram-bot` lists `bot.py`, `requirements.txt` and `.env.example`; `telegram-bot/bot.py:281-332` (incl. `:295-330`), `supabase/migrations/006_create_monetisation_tables.sql:58` and `supabase/functions/morning-alert/index.ts:456-465` as described below.
- **Identified**: 2026-11-06 · filed via mint_oi.sh from branch `telegram-surface-off`

**What.** Root `CLAUDE.md` and `README.md` said the Telegram bot is "Separate project (OpenClaw VPS, @ICanbeFitterBot) — NOT in this repo". It is in this repo: `telegram-bot/` is tracked. Its `receive_email` handler (`bot.py:281-332`) takes whatever email a Telegram user types and looks the account up with `get_user_by_email`. An unknown email is answered "No ICANBEFITTER account found with that email" (`:295-301`), so anyone can test whether an email has an account. For a known email it upserts `telegram_connections` (`:305-312`: `user_id`, `chat_id`, `is_active: true`, no `on_conflict`), sets `users.telegram_chat_id` and `users.telegram_connected` (`:315-320`) and replies with the account's `full_name`, the email and the PRO or FREE plan (`:322-330`), with no code, link or token that proves the person owns that email. So anyone who knows or guesses an email can (1) plant a link from their own chat to any account that has no `telegram_connections` row (every account today, since the app no longer offers a way to link) and read that account's name and plan, and (2) receive what `morning-alert` sends to `telegram_connections` rows (`morning-alert/index.ts:456-465`, `sendTelegramMessage` at `:168`): a message built from the user's snapshot (name, streak, today's workout, weight, a recent PR, yesterday's calories: `morning-alert/message.ts:17-26`). Whether it could instead REPLACE the chat of an account that already has a row is NOT established: the table has `UNIQUE (user_id)` (`supabase/migrations/006_create_monetisation_tables.sql:58`) and the upsert names no `on_conflict`, so by reading it would hit a unique violation before the `users` update; the live constraint was not checked and nothing was run (the earlier OI-227 text said "probably replace"). The bot also answers as the linked user: the coach context is built from that account's data (`get_user_by_chat_id`, `bot.py:84`). This is the warning OI-227 carried; OI-227 is closed by OI-466 and the text moved here.

**Why it is not live today.** The bot is not deployed (founder, 2026-09-29) and, since OI-466 (2026-11-06), nothing in the app shows or links Telegram. This entry did not check whether `TELEGRAM_BOT_TOKEN` is set in the Edge Function secrets; if it is, `morning-alert` sends to any row that exists.

**Options for the founder (pick one):** (a) delete `telegram-bot/`, the `morning-alert` Telegram branch, the `telegram_connections` table and the dead `users.telegram_connected` / `telegram_chat_id` columns (a migration, Destructive: yes, so a go and a dry run first); (b) delete the code only and leave the tables; (c) keep it dormant, add a `telegram-bot/README.md` saying "do not deploy: receive_email has no proof of ownership", and keep this OI open as the pointer. If the bot ever returns, the handshake must be a one-time token minted by the app and passed as `t.me/<bot>?start=<token>`; the email prompt must be deleted, not kept as a fallback.

**Acceptance:** the decision is recorded here; for (a) or (b) the deletion lands with its own plan, review and closure ledger.
- **Outcome**: closed in the OI-683 batch (branch `remove-telegram-coach`, founder 2026-12-13, option (a)): `telegram-bot/` deleted and the `morning-alert` fallback removed. The table and the two `users` columns drop with the migration, which OI-683 tracks until it is applied. The function change is live only after the `morning-alert` deploy (OI-683).

## OI-278 — Telegram bot chat cap parity: bot is disabled; when re-enabled its cap (business-rules says 10/day) must follow the new free 7 / PRO 20 chat caps

- **Status**: CLOSED
- **Blocked on**: the Telegram bot (the founder's OpenClaw VPS deployment; the tracked copy is `telegram-bot/`, OI-476) is DISABLED as of 2026-10-01 per the founder; this is `upstream_blocked` until it is re-enabled. **reopen_when**: the founder re-enables the bot.
- **Verified**: 2026-10-01 — `docs/architecture/business-rules.md:26` says the bot has "the same 10/day forever cap"; `enforce_chat_app_daily_limit` (live) counts only `channel='app'`, so a Telegram cap, if any, lives outside this repo.
- **Identified**: 2026-10-01 · filed via mint_oi.sh from branch `gemini3-limits-caching`

**What:** when the bot is re-enabled, its chat cap and its model path must match the app's (free 7 / PRO 20, 3.1 Flash-Lite, shared `usage_counters` key or an explicit separate budget).

**Acceptance:** re-enable checklist run (cap source located, model constants, quota key, copy); business-rules line corrected; reopen_when: the founder re-enables the bot.
- **Outcome**: closed as moot in the OI-683 batch: the bot's code is deleted and the coach lives in the app only (founder 2026-12-13).

## OI-196 — `morning-alert`'s Telegram sender logs the raw fetch error, whose message embeds the bot token (P2, latent)

- **Status**: CLOSED
- **Blocked on**: none — one-line change in one function; ships with the next `morning-alert` redeploy
- **Verified**: 2026-09-13 — read `supabase/functions/morning-alert/index.ts` `sendTelegramMessage` (the `catch (err) { console.error(\`Telegram error for ${chatId}:\`, err); }` arm); confirmed the URL shape at the `fetch(\`https://api.telegram.org/bot${TELEGRAM_BOT_TOKEN}/sendMessage\`` call two lines above it
- **What**: Deno's `fetch` rejects a network-level failure with `TypeError: error sending request for url (https://api.telegram.org/bot<TOKEN>/sendMessage): …` — the request URL, token included, is INSIDE `.message`. `sendTelegramMessage` logs the error object whole, so on any DNS/TLS/connection failure the bot token lands in the Edge Function logs (retained by the platform, visible to anyone with dashboard access). A `console.error(err)` is not a leak on a 4xx/5xx (`response.ok` false takes the OTHER branch and logs Telegram's body, which never echoes the token) — only the thrown path leaks, which is why it has stayed invisible: it fires only when Telegram is unreachable.
- **Why P2 and not P0**: the token has not been observed in a log (no unreachable-Telegram incident is recorded); the audience of function logs is the founder's dashboard; and the fix is trivial. It is filed rather than fixed in OI-153 because `morning-alert` is a different function with a different blast radius (per-user PRO delivery) and OI-153 did not touch it.
- **Widened 2026-09-13 (Hermes L40)**: the SAME two lines (`:382` `console.error(\`Telegram send failed for ${chatId}:\`, errorBody)` and `:388`) also print a USER's Telegram `chatId` — a persistent identifier from `telegram_connections` — on every failure, and `:382`'s `errorBody` is unbounded. The repair must cover all three: token (never log `err`), chat id (log a user-id prefix or nothing), body (slice to 200 chars as the digest does). Fixing only the `err.name` line would fix the instance, not the class (`feedback_mistake_guard_without_its_mirror`).
- **Repair**: log `err instanceof Error ? err.name : typeof err` only — `founder-digest/index.ts` `telegramErrorSummary` is the working twin (`supabase/functions/founder-digest/index.ts`, pinned by its `index_test.ts` "carries the error NAME only" test). Redeploy `morning-alert`. Consider hoisting the guarded sender into `_shared/telegram.ts` so a third Telegram caller cannot re-introduce the shape; `supabase/functions/CLAUDE.md` carries the pitfall row.
- **Blast radius**: `supabase/functions/morning-alert/**` — platform (cron EF; PRO push + Telegram delivery).
- **Related**: OI-153 (where the class was found while writing the digest's sender).
- **Outcome**: closed in the OI-683 batch: the sender that logged the raw error and the chat id is deleted from `morning-alert`. Live only after the `morning-alert` deploy (OI-683).

## OI-78 — 3 more public-schema RPCs retain the PUBLIC-default-ACL anon/authenticated EXECUTE gap (P3)

- **Status**: CLOSED
- **Blocked on**: none
- **Verified**: 2026-07-31 (round-1 review of Unit 5, re-engagement-prefilter) — live
  `has_function_privilege` query against `dedsavbjuwgarrhphgnl` for every non-trigger
  `public`-schema function.
- **Identified**: 2026-07-31 · round-1 review of Unit 5 (OI-48, re-engagement-prefilter), while
  independently re-verifying migration 117's claim that `find_orphan_chat_media` was the only
  instance of the migrations-090/091 gap class still live. The same `has_function_privilege`
  query applied repo-wide surfaced 3 more.
- **What's wrong**: none of these three ever had their PUBLIC-default grant revoked. Migrations
  090/091 (2026-06-11) fixed 9 SECURITY DEFINER functions (live-verified prosecdef=true); migration
  117 fixed the sibling `find_orphan_chat_media` (created by migration 071, 2026-05-17 — ~25 days
  BEFORE 090/091, not after as an earlier draft of this entry said). None of the 4 functions this OI
  and migration 117 cover were missed for timing reasons — 090/091's REVOKE pass specifically
  targeted SECURITY DEFINER functions, and all 4 (these 3 plus `find_orphan_chat_media`) are plain
  SQL/STABLE, categorically outside that scope regardless of creation order:
  - `get_users_with_message_count(int)` — created `010_...sql:76`, never revoked. Sole caller:
    `rolling-context/index.ts:137` (service_role).
  - `match_memories(uuid,vector,int,float8)` — created `20260331000001_...sql:70`, never
    revoked. Sole caller: `_shared/memory_retrieval.ts:114` (service_role).
  - `morning_alert_pick_quarter(...)` — `046_...sql:50` grants `authenticated, service_role`
    explicitly but never revokes the PUBLIC-default grant anon still inherits. Sole caller:
    `morning-alert/index.ts:577` (service_role).
  None are `SECURITY DEFINER` (all run with the caller's own privileges), and each table they
  touch has an RLS backstop consistent with the reasoning migration 117 documents for
  `find_orphan_chat_media` (verify per-function before treating that as established rather than
  assumed) — so this is unwanted attack surface, not a confirmed live data leak. Severity is P3
  for that reason, matching the pre-fix `find_orphan_chat_media` classification.
  **Not in scope, seen and deliberately excluded (round-2 review N7):** `email_is_registered`
  is also anon+authenticated-executable and SECURITY DEFINER, but that is an intentional,
  reviewed exception (migration 106, pre-auth sign-in flow — `revoke all from public; grant
  execute to anon, authenticated;` explicitly) documented as the "15/16" carve-out in the
  2026-06-11 audit closure. Noted here so a future sweep doesn't rediscover it as a "4th
  instance" of this OI's class.
- **Fix shape**: same pattern as migrations 090/091/117 — `REVOKE EXECUTE ... FROM PUBLIC, anon,
  authenticated` + `GRANT EXECUTE ... TO service_role` (or `TO authenticated, service_role` where
  a real authenticated caller exists — confirm per function, don't assume service-role-only).
  Given this is the fourth time this exact gap class has been found by whichever unit happens to
  be using one of these functions as a reference pattern, the more durable fix is a structural
  gate: a live query enumerating every `public`-schema function's `anon`/`authenticated` EXECUTE
  privilege against an explicit allowlist (mirroring how `check_schema_column_refs.dart` already
  does this for column references), run at `/build-apk` or in CI, so a 5th instance can't ship
  silently. Whether to fix the 3 functions one-by-one or build the gate first is a scoping call
  for whoever picks this up — not pre-decided here.
- **Blast radius estimate**: likely `platform` (migration touching 3 existing functions' grants
  only, no DDL/table change) — confirm via `scripts/blast_radius_from_diff.dart` at diff time;
  the `SECURITY DEFINER` content-rule will NOT fire here since none of these are SECURITY
  DEFINER, so don't assume catastrophic without checking.
- **Outcome**: closed 2026-12-15 by migration 211 (`revoke_client_grants_oi184_oi78`, diagnose `c4d9e1`, commit on branch `oi184-oi78-revoke-grants`; applied to prod with the founder's go, live verify 0 violations from 102). Measured live first, and it widened the scope: 6 tables (the 4 above plus `subscriptions` and `promo_code_uses`, `authenticated` keeps SELECT on those two), the 2 serial sequences behind them, and 4 functions (the 3 here plus `cleanup_usage_counters`). Default privileges for future objects and 3 more sequences are OI-690.

## OI-184 — 4 tables rely on RLS-zero-policy default-deny alone; the raw grants under it were never narrowed (P2, systemic, pre-existing)

- **Status**: CLOSED
- **Blocked on**: none — mechanically straightforward (a `REVOKE` batch), but
  sized as its own reviewed unit (4 live tables, needs the same live
  before/after ACL diff discipline this batch used for migration 130), not a
  drive-by edit inside slice 4.
- **Verified**: 2026-09-11 — LIVE, via the Management API (read-only queries,
  no DDL): for all 4 tables, `pg_class.relrowsecurity = true`,
  `count(*) from pg_policies = 0`, and `has_table_privilege('anon'|
  'authenticated', <table>, 'SELECT'|'INSERT'|'UPDATE'|'DELETE'|'TRUNCATE')`
  all return `true`. Re-derive with the query in "Proposed repair" below
  rather than trusting this snapshot.
- **What**: `usage_counters`, `account_deletion_log`, `admin_metrics_daily`,
  and `cron_call_log` each have RLS ENABLED with ZERO policies — Postgres's
  implicit default-deny is CURRENTLY the only thing stopping `anon`/
  `authenticated` from reading/writing them, because all 4 ALSO hold full
  raw table-level grants (SELECT/INSERT/UPDATE/DELETE/TRUNCATE) for both
  roles. Two of the four are more precisely wrong than "pre-existing since
  128": `admin_metrics_daily`'s OWN creating migration
  (`102_admin_metrics_daily_snapshot.sql:54-55`) explicitly ran
  `revoke all on public.admin_metrics_daily from public; grant select,
  insert, update on public.admin_metrics_daily to service_role;` — but live
  state shows the narrowing did not take: `anon`/`authenticated` hold full
  CRUD anyway. This is the exact class `feedback_revoke_from_public_not_role.md`
  names: revoking from the PUBLIC pseudo-role does not touch a privilege a
  named role (`anon`/`authenticated`) holds directly (Supabase's platform
  provisioning grants broadly to those roles at schema level, not through
  PUBLIC) — the same trap diagnose a9d3f1 documents for function EXECUTE,
  here on tables. That same migration's comment (`102:45-48`) also called
  `account_deletion_log` "the documented exception" with RLS NOT enabled —
  but live state shows RLS IS enabled on it. No migration file anywhere runs
  `ENABLE ROW LEVEL SECURITY` on either `account_deletion_log` or
  `cron_call_log` (checked: `grep -rin "row level security"
  supabase/migrations/*.sql` returns zero hits naming either) — RLS on both
  was turned on by an action this repo's migration history does not trace,
  which is itself worth noting independent of the grants question.
- **Consequence**: SAFE TODAY (RLS's default-deny blocks SELECT/INSERT/
  UPDATE/DELETE for any non-`rolbypassrls` role) but fragile on two axes:
  (1) it would weaken the instant any future policy is added to any of
  these 4 tables for an unrelated reason — a narrow, well-intentioned
  own-row policy for one command opens exactly that command up to the FULL
  breadth the un-narrowed grant allows, with no narrower backstop behind it,
  because the raw grant was never reduced to match the intended access
  pattern; (2) RLS does not cover `TRUNCATE` at all in Postgres, and all 4
  tables grant it to `anon`/`authenticated` directly. (2) is NOT reachable
  through the app's actual client surface today — PostgREST's REST API
  exposes only SELECT/INSERT/UPDATE/DELETE verbs, never TRUNCATE — so this
  requires a direct Postgres wire-protocol connection under one of these
  roles, which the app's clients do not have; noted as excess privilege
  worth closing, not as a live exploit path.
- **Surfaced by**: Hermes L2 (findings 2 + 6), OI-162 slice 4 hermes-pass,
  2026-09-11 — while investigating `usage_counters`' own RLS-zero-policy
  posture for migration 130's B-pass. The compacted summary this session
  inherited named these same 4 tables and this same shape from EARLIER
  session work; re-verified live rather than trusted, because the earlier
  claim turned out to need correction on exactly the two points above
  (migration 102's own narrowing attempt, and account_deletion_log's RLS
  provenance) that a memory-only citation would have missed.
- **Proposed repair**: mirror migration 130's own pattern — for each table,
  `REVOKE ALL ON <table> FROM anon, authenticated;` (naming the ROLES
  directly, not `PUBLIC` — the exact fix `feedback_revoke_from_public_not_role.md`
  prescribes), keeping `service_role`'s grant. Re-verify live before/after
  via the query in "Verified" above (same discipline as this batch's
  `test/sql/oi162_slice4_quota_boundary_and_acl_live_verify.sql` Part B).
  Not done here: 4 tables × before/after ACL diff × its own B-pass is a
  properly separable unit, not a drive-by inside slice 4's delete-account/
  verify-payment scope.
- **Blast radius**: `supabase/migrations/**` — platform tier (live grants on
  4 tables, one of them, `usage_counters`, load-bearing for two rate limits
  this batch just shipped).
- **Related**: OI-162 (parent), diagnose a9d3f1 (the function-EXECUTE
  sibling of this same class), `feedback_revoke_from_public_not_role.md`.


**Note 2026-10-25 (payment-hardening hermes pass, seat C, L2).** Also measure `promo_code_uses` and `subscriptions`: no migration revokes their table privileges, so the platform default (all eight privileges, TRUNCATE included, for `anon` and `authenticated`, as migration 163 measured on `promo_codes`) is inferred, not measured. RLS blocks row access on both; TRUNCATE ignores RLS but PostgREST does not expose it.
**Note 2026-11-06 (migration 172 Hermes pass, seat C, L2).** `cron_call_log` is one of the four tables above, and from migration 172 the bound "at most two rows per `function_name` past 10 days" rests on this default-deny alone: where RLS is off (migration 068 says it stays disabled, so any fresh replay of the migrations) or a policy appears, a client with the anon key could insert arbitrary names and each would now be kept for good. The 172 apply therefore reads `relrowsecurity` and the policy count before and after (the plan's Live apply section). Revoking `anon` and `authenticated` on this table is still this OI's job, not 172's.
- **Outcome**: closed 2026-12-15 by migration 211 (`revoke_client_grants_oi184_oi78`, diagnose `c4d9e1`, commit on branch `oi184-oi78-revoke-grants`; applied to prod with the founder's go, live verify 0 violations from 102). Measured live first, and it widened the scope: 6 tables (the 4 above plus `subscriptions` and `promo_code_uses`, `authenticated` keeps SELECT on those two), the 2 serial sequences behind them, and 4 functions (the 3 here plus `cleanup_usage_counters`). Default privileges for future objects and 3 more sequences are OI-690.
