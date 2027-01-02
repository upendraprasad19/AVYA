---
bug_id: 4d3a1f
date: 2026-12-02
batch: coach-parity-l4d-iii
status: fixed
blast_radius: platform
symptom: >
  Found by audit (OI-538, the coach/app one-rule initiative), not reported by a user. The PRO plateau push
  (plateau-alert, 19:00 IST) used to fire on coach_memory.plateau_risk_score >= 0.7, a score built from flat body
  weight plus calories over target, which is not the app's plateau; Landing 4d-i (65d0a1) nulled the score and made the
  job send nothing. Its dedup was the one proactive slot (coach_memory.last_proactive_type judged against
  coach_memory.updated_at, which the nightly compute bumps for every active user): after one plateau push the slot
  blocked later days only until another push type overwrote it, and a second flat lift could never be named. Founder
  decision 5: the plateau push fires once per lift per plateau.
concept: >
  A second derivation of what the app already decides (the initiative's class), plus a dedup that cannot express the
  decision. Landing 4d-iii rebuilds the push on the ONE server plateau (_shared/plateau_scan.ts, ruling (g)) with its
  own per-lift record, public.plateau_notices.
sot_registry_entry: >
  server_plateau_notices (new concept): writer and reader plateau-alert (claim, release, cleanup; day stamp, pick);
  behavioral_test_path supabase/functions/plateau-alert/index_test.ts. server_plateau_scan gains plateau-alert as a
  reader. canonical_pro_predicate: fetchProUserIds is now the empty-set wrapper of fetchProUserIdsOrThrow.
writers:
  - { file: supabase/functions/plateau-alert/index.ts, method: "noticeClears / deleteNotice — the cleanup rule and the one-row delete", line: 114 }
  - { file: supabase/functions/plateau-alert/index.ts, method: "handler oneUser — claim (upsert, onConflict user_id,lift_key, ignoreDuplicates, select) before the send; release on a failed or throwing send", line: 214 }
  - { file: lib/core/services/workout_write_service.dart, method: "logExercise — the exercise rows the scan reads (unchanged)", line: 136 }
readers:
  - { file: supabase/functions/plateau-alert/index.ts, method: "handler — notices read per chunk (paged, ordered by the PK), day stamp, pick", line: 291 }
  - { file: supabase/functions/_shared/plateau_scan.ts, method: "loadPlateauScan / plateauNoticeText — the scan and the app's notice text (unchanged)", line: 475 }
  - { file: supabase/functions/_shared/subscription.ts, method: "fetchProUserIdsOrThrow — the one PRO predicate, throwing", line: 81 }
  - { file: lib/features/ai_coach/services/pattern_detector.dart, method: "pickPlateauLift / plateauInsightFor — the app's order and text the push must equal", line: 167 }
hive_key_prefix: none (server only).
hive_key_formula: none.
sync_methods: none changed.
restore_methods: none changed.
cloud_table: plateau_notices (new); reads subscriptions, the scan's tables, notification preferences.
cloud_columns: plateau_notices.user_id (uuid, FK users ON DELETE CASCADE), lift_key (text), pushed_at (timestamptz default now()); PK (user_id, lift_key).
contract_test_path: supabase/functions/plateau-alert/index_test.ts
related_bugs: [65d0a1, 7b3e9d, 85e99f]
recurrence: >
  The initiative's class ("a coach or server value must use the app's own rule"; founder standing rule 2026-11-30), not
  a recurrence of a fixed bug. Nearest priors: 65d0a1 (4d-i retired the old score and silenced this job), 7b3e9d (4d-ii
  built the server scan this push reads), 85e99f (4a: a server push on the app's own day rules). Known-good fix: read
  the shared port, never a second rule.
ist_handling: >
  The run's day is istDateStr(now); the day stamp is the IST date of the newest pushed_at; the recency cut is
  istDatePlus(today, -14) over IST date keys (the scan's own); the rotation ordinal is whole days since 1970-01-01 of
  the IST date key.
cross_account_guard: >
  Every notices read is .in("user_id", <a chunk of PRO ids>); every write and delete is .eq("user_id", u) for the user
  being processed; the table is service-role only (RLS on, no policy, every privilege revoked from PUBLIC, anon and
  authenticated; proven in docker and by the migration's own self-check).
provider_invalidations: none (server only).
telemetry_op_types: >
  The cron_call_log row carries the counters in error_summary (pro_users, reached, users_not_reached,
  notices_read_failed, prefs_degraded, scan_unavailable, cleaned, cleanup_failed, opted_out, day_rule, no_new_lift,
  claim_failed, claim_lost, sent, push_failed, claim_release_failed, user_failed; dry runs would_send / would_clean). No
  user id or lift name is logged.
forbidden_patterns_checked: >
  plateau_risk_score, proactive_dedup / shouldSendProactive and a local subscriptions query (pinned absent in
  index_test.ts); an in.(...) delete by names (one eq/eq delete per row, tested with a name holding , ( ) ");
  sanitising the lift name (the claim key and the body use the raw stored name, as the app's notice); localeCompare
  (the rotation sorts by code unit). No user id or score in the repo (public).
proposed_fix: >
  (1) Migration 199_plateau_notices (reviewed as the draft test/sql/plateau_notices_draft.sql, not committed; rehearsed by
  test/sql/plateau_notices_local.sh: applied twice, the claim and re-arm, grants, cascade, 12 mutants). (2)
  _shared/subscription.ts: fetchProUserIdsOrThrow holds the predicate, fetchProUserIds wraps it unchanged. (3)
  plateau-alert/index.ts rebuilt: PRO users rotated by the IST day under a 45 s budget, the library once, per chunk the
  notices and preferences, per user day stamp -> scan -> cleanup -> preferences -> day rule -> pick -> claim -> send.
  (4) the prefs guard pin restored.
regression_test_planned: >
  supabase/functions/plateau-alert/index_test.ts (32 tests: the real supabase-js client over plateau-alert/fake_postgrest.ts);
  supabase/functions/_shared/subscription_test.ts (the throwing core and the unchanged wrapper);
  test/contracts/notification_prefs_server_guard_test.dart (plateau_alert guarded again);
  test/sql/plateau_notices_local.sh (the table in docker, with mutants).
touched_layers_checked:
  - { tier: 1, name: client_code, status: verified, evidence: "No app code changes. The push text is plateauNoticeText, already parity-tested against pattern_detector.dart (plateau_scan_test.ts); the pick is the scan's flat order, already pickPlateauLift's (server_plateau_scan_parity_test.dart)." }
  - { tier: 2, name: hive_local_state, status: not_applicable, evidence: "Server only; the app never reads plateau_notices." }
  - { tier: 3, name: postgres_schema, status: fixed_in_this_batch, evidence: "New table plateau_notices; live default ACL read 2026-12-02 (pg_default_acl: new public tables grant ALL to anon and authenticated), so the REVOKEs are load-bearing; the docker replica reproduces that grant and its mutants prove each REVOKE. Live apply recorded below." }
  - { tier: 4, name: postgres_data, status: verified, evidence: "A new, empty table; no existing row touched." }
  - { tier: 5, name: migrations_applied, status: fixed_in_this_batch, evidence: "Migration 199 applied 2026-12-02 20:00:33 IST (API, HTTP 201, self-check passed); ledger entry and live_schema_columns.json in the same commit (Live record below)." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: fixed_in_this_batch, evidence: "plateau-alert redeployed from main after the merge (verify_jwt false, read from the live function first); every other bundle importing _shared/subscription.ts listed at deploy (behaviour unchanged for them: fetchProUserIds keeps its contract)." }
  - { tier: 7, name: cron_jobs, status: verified, evidence: "proactive_plateau_alert 30 13 * * * sends '{}' (031_proactive_triggers_cron.sql:71); readCronRunBody accepts it. The first tick after the deploy is read from cron_call_log." }
  - { tier: 8, name: rls_policies, status: fixed_in_this_batch, evidence: "RLS enabled, no policy; service_role bypasses RLS; the migration's self-check raises if anon or authenticated keeps SELECT, INSERT or DELETE or if RLS is off." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "None touched." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "None touched; OneSignal through the existing sendPushNotification." }
  - { tier: 11, name: external_services, status: verified, evidence: "OneSignal: the same sender, title 'Plateau check' and screen /ai_coach as the job before 4d-i; a 2xx push to a user with no device spends the lift (stated)." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "The notification switch plateau_alert (the app's prefs key, notification_prefs_parity_test.dart:35-52) is honoured through isNotificationEnabled; the tap opens /ai_coach as before." }
impact_analysis: >
  Platform tier (EF + _shared + a new table without SECURITY DEFINER). Effects: PRO users with a flat compound lift the
  app's insight also calls flat get one push per lift per plateau, at most one a day; on the first deploy a user with N
  flat lifts gets N pushes on N consecutive days. Users the old score caught get nothing unless the scan agrees.
  Rollback: redeploy the previous plateau-alert payload (the 4d-i no-op), then DROP TABLE public.plateau_notices.
---

# The plateau push, once per lift per plateau (OI-538 Landing 4d-iii)

## What was wrong
Since 4d-i the job sent nothing (its old score was not the app's plateau). Its dedup, the one `last_proactive_type`
slot, could not say which lift had been told: after one push every later day was blocked until another push type
overwrote the slot, and a second flat lift was never named. Founder decision 5 wants one push per lift per plateau.

## The fix
- `public.plateau_notices` (service role only): one row per (user, lift) told.
- `plateau-alert` per user, in this order: the day stamp (newest `pushed_at`, read before any change), the scan,
  cleanup (before the preference gate, so an opted-out user's rows still clear; never a row stamped today), preferences
  (a degraded read sends nothing), the `plateau_alert` switch, the day rule (one plateau push a day), the pick (the
  first lift in the scan's `flat` order without a row), the claim (an insert that ignores a duplicate key; only a
  returned row may push, so two overlapping runs cannot both push a lift; a lost claim ends the user's turn), the send
  (the app's notice text, title "Plateau check", `/ai_coach`), and a release when the send fails or throws.
- A row clears when its lift has no session in the 63-day window, is evaluated and not flat, or is not evaluated and
  was last trained more than 14 days ago (a real break re-arms; a sparse trainer between sessions does not, so the
  same plateau is not pushed again when the window dips below three sessions). A flat but gated lift (stale or under
  fatigue) keeps its row.
- PRO users come from `fetchProUserIdsOrThrow`, the one predicate split out of `fetchProUserIds` (which keeps its
  empty-set contract for every other caller), so a failed read fails the run instead of reading "nobody is PRO".
- Users are sorted and rotated by the IST day ordinal under a 45 s budget; when it cuts, the unreached users are
  counted and a different tail is reached the next day.
- A lost whole read (PRO, library, a notices or preference chunk, or every reached scan), a budget spent before any
  user was reached, or every reached user's turn throwing ends the cron row `failed`;
  a dry run writes nothing and stays `success`, naming the would-be status in its response.

## Stated
- Tier: `plateau-alert/index.ts` now deletes rows (`deleteNotice`), so the derived scan in
  `test/contracts/blast_radius_data_deleting_paths_catastrophic_test.dart` names it. It stays platform and is on that
  test's allowlist: the rows are this job's own dedup bookkeeping (migration 199, service_role only, never written by a
  user), and deleting one re-arms one push. (CI on PR 398 found this; the local loop ran targeted tests only.)
- A 2xx push to a user with no device spends the lift; a lost claim response or a process kill between claim and send
  leaves the lift silent until its row clears; a lapsed PRO user gets no cleanup until they are PRO again.
- On a day the push names a second flat lift, the app's insight still names `pickPlateauLift`'s first lift.
- Two overlapping runs whose scans differ (a log written between them) can push two different lifts the same day.
- Re-arming follows the scan, so e1RM noise around the 5 % line can re-arm a lift, as the app's own insight appears and
  disappears the same way.
- When the budget cuts, a user is reached on r consecutive days, then skipped for n-r.
- The migration's self-check reads table privileges (`has_table_privilege`), which do not see a column-level grant or
  the PG17 `MAINTAIN` privilege (fix-round seat C, shown in docker). Migration 199 is applied and immutable; live has
  no column privilege and no `MAINTAIN` for anon or authenticated (`has_any_column_privilege` and `has_table_privilege`
  read 2026-12-02 after the apply, all false). A later migration that touches this table's grants checks
  `has_any_column_privilege` too.
- Build deviation from the plan's seams: `loadLibrary`, `scan`, `clockMs`, `budgetMs` and `chunkSize` are seams too (the scan's own
  reads are tested in `plateau_scan_test.ts`; the handler tests drive its result), and `wouldFail` has no separate
  library term (a null library makes every reached scan unavailable, which the other term already counts; the mutant
  removing it was equivalent, so the term was removed).

## Mutations (rule 21)
| Test | Mutation | Result |
|---|---|---|
| `plateau-alert/index_test.ts` | 29 handler mutants (`scratchpad/l4d3/mutate_ts.py`): degraded-prefs gate, opt-out gate, day rule, `ignoreDuplicates: false`, a lost claim ignored, no release, a throwing send uncaught, a today row cleared, no-entry kept, evaluated never clears, not-evaluated always / never clears, recency `<=`, dry run cleans / sends, the pick ignores rows, never failed, a dry run can fail, notices / prefs / all-unavailable terms dropped, no rotation, no budget, no per-user catch, a swallowing PRO read, the body as the bare name, a delete by user only, the oldest stamp as the day stamp, a claim before the preference gate | 29 killed (the first run left 3 alive: a dry run on a failing read, every scan unavailable with the library fine, two rows with different stamps; each got a test and is red now) |
| `plateau-alert/index_test.ts` (B-pass seat A round) | the zero-reached term dropped, the chunk-level budget cut uncounted (both survived the B-pass seat's run: no test reached them), the every-user-failed term dropped (new), the PRO read without its `status` filter, without its `end_date` filter (the free-user test now seeds an expired row and a past end date) | 5 killed (the chunk size became a seam, `chunkSize`, so a 3-user run can cut between chunks; the dead `held.delete` after a cleanup was removed: a cleared lift is never in `flat`) |
| `plateau-alert/index_test.ts` (fix-round seat C) | the run-status term without `user_failed`, without `scan_unavailable`, and dropped (seat C showed a run with one user unavailable and one throwing ended `success`: the two "every reached user" terms became one sum) | 3 killed (a mixed test added) |
| `_shared/subscription_test.ts` | the throwing core swallows its error | killed (1 test red) |
| `test/sql/plateau_notices_local.sh` | PK dropped, REVOKE from anon dropped, REVOKE from authenticated dropped, RLS off, no cascade, service_role grant revoked; B-pass seat B added: service_role granted SELECT only, service_role keeping the default ALL (no REVOKE), UPDATE + TRUNCATE granted to anon, a partial REVOKE from authenticated, `pushed_at` nullable `timestamp`, the PK reordered | 12 killed (the first run left the two REVOKE mutants alive: a database created in the container lacks Supabase's default grants; the replica now sets them, as live `pg_default_acl` shows. Seat B then showed the self-check read only 3 privilege types and that the additive service_role GRANT narrowed nothing; the draft now REVOKEs ALL from service_role first and the self-check loops over every table privilege and asserts the PK and `pushed_at` shape) |

## Live record
- **Migration 199** applied 2026-12-02 20:00:33 IST through `.claude/apply_migration_via_api.js` (one POST, HTTP 201; the
  in-transaction self-check passed), the reviewed draft byte for byte (`cmp`), rehearsed once more as the minted file.
  Live read after the apply: `user_id uuid`, `lift_key text`, `pushed_at timestamptz`, all NOT NULL; RLS on, 0 policies;
  across anon / authenticated / service_role only `service_role` SELECT, INSERT, DELETE; FK on delete cascade; 0 rows.
  The claim in `BEGIN ... ROLLBACK` as `service_role` for one real `users.id`: first insert 1 row, the `ON CONFLICT DO
  NOTHING` repeat 0, delete 1; 0 rows afterwards. Ledger and `live_schema_columns.json` in the same commit.
- **Deploy** 2026-12-02 about 21:57 IST from `main` ed2d7a8a (the PR 398 merge, CI green), host-shell
  `emit_payload.js` / `deploy_via_api.js`, each `verify_jwt` read from the live function first: plateau-alert v22 -> v23
  (its own 401 to the unauthenticated smoke: booted), and the nine other functions whose import graph holds
  `_shared/subscription.ts` (from `deno info`, not the importer grep): telegram-admin-bot v17, weekly-recap-ready v34,
  morning-alert v45, admin-dashboard-data v16, expiry-reminder v33, consume-day-swap v9, alert-critical-notify v12,
  clean-orphan-media v21, founder-digest v20. Each answered with its own body (the two `verify_jwt` true ones and
  alert-critical-notify checked with an anon Bearer: "Authentication required", "Admin only", "Unauthorized").
- **Live dry run** (`{"dry_run": true}` from SQL with the cron's own key helper): HTTP 200, pro_users 2, reached 2,
  scan_unavailable 0, no_new_lift 2, would_send 0, would_status success; nothing written.
