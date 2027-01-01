---
bug_id: 7b3e9d
date: 2026-12-02
batch: coach-parity-l4d-ii
status: fixed
blast_radius: platform
symptom: >
  Found by audit (OI-538, the coach/app one-rule initiative), not reported by a user. The weekly report's STRATEGIC
  tone ("No PRs this week, weight stable") fired on a plateau the app never shows: no PR in the 7-day week and the
  newest and oldest of the last 14 weigh-ins within 0.3 kg. The app's one plateau (founder ruling (g), 2026-11-30) is
  the coach insight's scan: a compound lift whose best-set Epley e1RM stayed within 5 % over at least 28 days and
  three sessions in the last 63 days, last trained within 14 days, and no persistent readiness fatigue
  (plateau_scan.dart flatCompoundLifts, pattern_detector.dart). The server could not even run the app's compound test:
  the cloud exercise_library.exercise_type is TEXT holding only the first element of the asset's list, and 23 asset
  rows are compound but not first (Burpee, Ab Wheel Rollout, ...).
concept: >
  A second derivation of what the app already decides (the initiative's class). Landing 4d-ii ports the app's scan to
  the server (one rule, one fixture run by both sides), gives the cloud the whole type list, and moves weekly-report's
  STRATEGIC tone onto the port. 4d-iii rebuilds the plateau push on the same scan.
sot_registry_entry: >
  server_plateau_scan (a new concept in docs/sot_registry.yaml): writers the app's exercise logs and readiness check-ins
  and the 198 backfill; readers _shared/plateau_scan.ts (the port) and weekly-report/plateau_tone.ts;
  behavioral_test_path test/contracts/server_plateau_scan_parity_test.dart.
writers:
  - { file: lib/core/services/workout_write_service.dart, method: "logExercise — the summary and set rows the scan reads", line: 136 }
  - { file: lib/core/services/health_write_service.dart, method: "logReadiness — readiness_daily, the fatigue gate's input", line: 118 }
  - { file: supabase/migrations/198_exercise_library_types_cues_backfill.sql, method: "exercise_types / breathing_cue / warmup_protocol backfill by the seed's v5 ids (reviewed as the draft test/sql/exercise_library_types_cues_backfill_draft.sql, never committed; applied 2026-12-02)", line: 23 }
readers:
  - { file: supabase/functions/_shared/plateau_scan.ts, method: "selectLiveSummaries / restoredExerciseLogs / plateauScanOf / loadPlateauScan — the port", line: 167 }
  - { file: supabase/functions/weekly-report/plateau_tone.ts, method: "plateauToneLine — STRATEGIC names the first flat lift", line: 13 }
  - { file: supabase/functions/weekly-report/plateau_tone.ts, method: "toneInstructionFor — CEREMONIAL, MIRROR, then the scan (called only then), else BRIEFING", line: 23 }
  - { file: supabase/functions/weekly-report/index.ts, method: "toneInstructionFor({..., plateauTone: () => plateauToneLine(loadPlateauScan(...))})", line: 378 }
  - { file: lib/shared/repositories/plan_engine/plateau_scan.dart, method: "PlateauScan.flatCompoundLifts — the app's rule the port must equal", line: 150 }
hive_key_prefix: exlog_ / readiness_ (the app's boxes the parity test restores into; the server reads none)
hive_key_formula: "exlog: '<IST date>|<lower(trim(exercise_name))>' (the restore's key); readiness: 'readiness_<IST date>'."
sync_methods: none changed.
restore_methods: none changed (the port mirrors restoreExerciseLogsForSyncDomain, sync_workout.dart:2919, and restoreReadinessForSyncDomain, sync_health.dart:694).
cloud_table: exercise_library (three new columns), and the scan's reads (workout_log_exercises, workout_log_sets, readiness_daily, exercise_library, user_custom_exercises where approved_for_library).
cloud_columns: exercise_library.exercise_types (text[]), exercise_library.breathing_cue (text), exercise_library.warmup_protocol (text); all nullable, read-only to clients through the existing public-read policy.
contract_test_path: test/contracts/server_plateau_scan_parity_test.dart
related_bugs: [65d0a1, 4c7e1a, 85e99f]
recurrence: >
  The initiative's class ("a coach or server value must use the app's own rule"; founder standing rule 2026-11-30), not
  a recurrence of a fixed bug. Nearest priors: 65d0a1 (4d-i: the old coach_memory plateau score removed), 4c7e1a (4c:
  the server's nutrition and completion rules ported with one shared fixture), 85e99f (4a). Known-good fix: port the
  app's rule over the rows the app holds after a restore, with ONE fixture both sides run.
ist_handling: >
  Window and recency dates are IST calendar dates (istDatePlus over date keys; the app parses at local midnight under
  TZ=Asia/Kolkata, no DST). A row's day is the v5 id's date, else the IST date of completed_at (dart_datetime.ts: a
  value without a zone is IST wall time), else today. The readiness window is the trailing 14 IST days.
cross_account_guard: >
  Every read is .eq("user_id", userId) for the caller weekly-report already authenticated (getUser on the JWT); the
  library is shared public data. Migration 198 adds nullable columns to a table whose only policy is public read.
provider_invalidations: none (server only).
telemetry_op_types: none new; an unavailable scan logs one warn line with its reason (no user data).
forbidden_patterns_checked: >
  Date.parse on stored timestamps (the port uses dart_datetime.ts, microsecond precision, never Date.parse);
  localeCompare in the lift order (a plain code-unit compare, as Dart's compareTo); exercise_type in the scan's code
  (pinned absent); a lift name entering the prompt raw (sanitizeIdentifier). No user id or score in the repo (public).
proposed_fix: >
  (1) Migration 198 (one file, one POST): ADD COLUMN IF NOT EXISTS exercise_types text[], breathing_cue text,
  warmup_protocol text, then one idempotent UPDATE per asset row keyed by the seed's v5 id, and an in-transaction
  self-check (872 rows filled, all active, the cue / warmup counts, the 23 compound-but-not-first). (2)
  _shared/plateau_scan.ts + set_rows.ts + dart_datetime.ts: the port. (3) weekly-report: plateauToneLine replaces the
  no-PR / weight-stable branch.
regression_test_planned: >
  test/contracts/server_plateau_scan_parity_test.dart (the app's own restore and scan over the shared fixture);
  supabase/functions/_shared/plateau_scan_test.ts and dart_datetime_test.ts (the port, its reads and failures);
  supabase/functions/weekly-report/plateau_tone_test.ts (the tone and its wiring);
  test/contracts/exercise_library_types_backfill_guard_test.dart (the backfill equals the asset; the scan reads
  exercise_types); test/sql/exercise_library_types_backfill_local.sh (the migration in docker, with mutants).
touched_layers_checked:
  - { tier: 1, name: client_code, status: verified, evidence: "No app code changes; the app's scan is the reference the parity test runs (plateau_scan.dart, pattern_detector.dart, exlog_restore_rules.dart, sync_workout.dart restore)." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "The parity test restores the fixture into the app's exlog and readiness boxes through restoreExerciseLogsForSyncDomain / restoreReadinessForSyncDomain and runs the app's scan on them; nothing is written to Hive by this change." }
  - { tier: 3, name: postgres_schema, status: fixed_in_this_batch, evidence: "exercise_library gained exercise_types text[], breathing_cue text, warmup_protocol text (migration 198, applied 2026-12-02 13:29 IST); live information_schema read after the apply: 29 columns, the three new ones last, nullable; backups/live_schema_columns.json updated in the same commit. Before: none of the three existed; table grants table-level only, no trigger, one public-read policy." }
  - { tier: 4, name: postgres_data, status: fixed_in_this_batch, evidence: "Counts only after the apply: 872 of 872 active rows have exercise_types (936 rows in all; the 64 inactive stay NULL); 872 breathing_cue, 139 warmup_protocol; 23 compound-but-not-first, 327 compound in all." }
  - { tier: 5, name: migrations_applied, status: fixed_in_this_batch, evidence: "Migration 198 applied 2026-12-02 13:29:37 IST via .claude/apply_migration_via_api.js (one POST, HTTP 201; the in-transaction self-check passed), the reviewed draft byte for byte; ledger entry in the same commit." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: fixed_in_this_batch, evidence: "weekly-report is redeployed from main after the merge and after the backfill (the scan reads exercise_types; before the backfill the library read would fail and the scan be unavailable, quieter); recorded at deploy time." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "weekly-report is client-invoked; no cron row (CRON_REGISTRY.md has none). plateau-alert stays the 4d-i no-op until 4d-iii." }
  - { tier: 8, name: rls_policies, status: verified, evidence: "exercise_library_public_read is the only policy; new columns inherit the table-level grants (no column ACLs, read 2026-12-02)." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "None touched." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "None touched." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "No push or external call changes; Gemini receives a different tone line only." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "The weekly report's response shape is unchanged; only the tone instruction inside the prompt changes. The shared fixture binds the server scan to the app's (Dart and Deno run it)." }
impact_analysis: >
  Platform tier (scripts/blast_radius_from_diff.dart over the branch's paths; migration 198 carries no SECURITY
  DEFINER and matches no catastrophic glob; an earlier draft of this doc said catastrophic, inherited from the 4d-i
  base, corrected in the B-pass round). Effects: the
  weekly report says STRATEGIC only for a lift the app would also call a plateau, naming it; users the old rule caught
  (no PR + flat weight) get the default or adherence tone. The library gains three columns no app build reads (the
  cue columns are read by 4e-iii). Rollback: redeploy the previous weekly-report payload first, then drop the columns.
---

# Server plateau scan; the weekly report's STRATEGIC tone follows it (OI-538 Landing 4d-ii)

## What was wrong
The weekly report picked its STRATEGIC tone from "no PRs this week" and "weight stable" (newest vs oldest of the last
14 weigh-ins within 0.3 kg). That is not the app's plateau, which the coach insight computes per compound lift from
the e1RM history (`plateau_scan.dart` `flatCompoundLifts(recentWithinDays: 14)`, the readiness gate and
`pickPlateauLift` in `pattern_detector.dart`). The server also lacked the input for the app's compound test: the cloud
`exercise_library.exercise_type` is the first element of the asset's list only.

## The fix
- Migration 198 (`exercise_library_types_cues_backfill`): `exercise_types text[]`, `breathing_cue`, `warmup_protocol`,
  filled from the asset by the seed's v5 ids (an empty warmup is NULL), one UPDATE per row on one line, a self-check.
  The cue columns' reader is 4e-iii.
- `_shared/plateau_scan.ts` (with `set_rows.ts` and `dart_datetime.ts`): the rows the app holds after a sync-domain
  restore, then the app's scan, returning `{status, fatigue, lifts, flat}` or `unavailable` on any failed or cut read.
- `weekly-report/plateau_tone.ts` `plateauToneLine`: STRATEGIC names the first flat lift with the app's notice text
  (the name through `sanitizeIdentifier`); `noPrsThisWeek` / `weightStalled` / `isOnPlateau` are removed.
- B-pass round: the tone order lives in `toneInstructionFor` (CEREMONIAL, MIRROR under 80 %, STRATEGIC, BRIEFING; the
  texts byte-identical to `origin/main`), and the scan's reads run only when the first two tones do not apply. A failed
  read logs its label (`plateau_scan:wle#0`, `plateau_scan:library`, ...), never the error message (a PostgREST
  message can echo row data). Tests added for the summaries and readiness cuts and the library reads.

## Stated divergences
- Two active library rows with one name: the server takes the lowest `id`, an approximation of the app's box order
  (the asset has no duplicate names).
- The cross-group collision winner follows the sync-domain restore's read order; the sign-in single-call bundle reads
  oldest first, so on such a collision the app's winner can depend on the restore path. The fixture pins the
  sync-domain path only.
- A failed per-set read makes the server scan unavailable; the app falls back to summary-only (the server is quieter).
- A lift known only from a community row is never compound on the server.
- **2026-12-18:** the community-name rule below was removed (OI-610, diagnose `b5f610`): the app's box holds the
  bundled rows only since OI-568, and the server reads the library alone.
- **Community names (B-pass seat A F2).** The app's exercise box also holds the approved community rows
  (`sync_community.dart`: keyed by their UUID, no `exercise_type`), and `getByExactName` takes the first row in key
  order, so a community row whose UUID sorts before the bundled row makes a library lift NOT compound in the app (the
  parity test shows it: case F, "Shadow Press Z"). The cloud library's ids are the seed's v5 UUIDs, not the app's box
  keys, so the server cannot reproduce that order. Rule: a name an approved community row carries (trimmed, any case)
  is never compound on the server. Equal to the app when the community key sorts first, quieter when it sorts after.
  One case is louder (fix-round seat): a device keeps a community row it pulled after that row is un-approved or
  deleted in the cloud (the pull adds, never removes), so for that name the app may say "not compound" while the server,
  no longer seeing the row, says compound. Rare (approval is an admin action) and not reproducible from the cloud;
  accepted and stated. The opposite drift (a row approved after a device's last pull, which the app's `created_at >=
  since` pull never fetches) makes the server quieter.
  `loadActiveLibrary` reads `user_custom_exercises` `approved_for_library = true` beside the library; either read failing
  is unavailable.
- A library with no cloud row (an empty read) is unavailable, never "nothing is compound" (B-pass seat A F5).
- Unreachable with today's column types (B-pass seat A F7), stated rather than ported: JS `trim` / `toLowerCase` differ
  from Dart's on a few code points (U+0085, U+180E, a dotted capital I); "Infinity" / "NaN" strings parse differently
  (the set columns are numeric); the app's restore leaves out rows with `completed_at` before 2020-01-01 (its `since`
  filter) and readiness rows with a null `created_at`, which the port reads. The last two can only make the server
  quieter (an older row adds a session, a readiness row adds fatigue), never call a plateau the app would not.
- The fixture's zone-less `completed_at` row is IST wall time; the Dart test asserts the host zone is IST first and
  says so instead of failing on a lift's numbers (seat B F6).

## Mutations (rule 21)
| Test | Mutation | Result |
|---|---|---|
| `_shared/plateau_scan_test.ts` + `dart_datetime_test.ts` | 34 port mutants (`scratch` runner: tombstones, read order, ms vs µs, the created_at tie, the Hive key winner and case, the set join, the rank cut, the bucket day, the fallback reps, every window / span / session / flatness / recency / readiness constant and comparison, alias order, the compound element match, fatigue, the pick order, the e1RM grouping case, axis rounding, the readiness read window, truncation, the notice weeks, the fraction digits, the zone-less instant, the cut end) | 33 killed; 1 equivalent and stated: "reads keep tombstones" (`.is("deleted_at", null)` dropped) survives because the selection skips deleted rows itself |
| `test/contracts/server_plateau_scan_parity_test.dart` | a fixture-side change (one expected lift) | red in Dart and Deno |
| `test/contracts/server_plateau_scan_parity_test.dart` | the app side: a tombstone kept in `exlog_restore_rules.dart` | red |
| `weekly-report/plateau_tone_test.ts` | an unavailable scan returns a line; the last flat lift instead of the first; the name without `sanitizeIdentifier`; the tone branch removed from `index.ts` | red each (1 of 4 tests each) |
| `test/contracts/exercise_library_types_backfill_guard_test.dart` | E005's types order swapped; a NULL warmup written `''`; E002's UPDATE dropped; the scan selecting `exercise_type` | red each |
| B-pass round (`plateau_scan_test.ts`, `set_rows`, `weekly-report/`; fixture case F) | rank cut -> `set_number <= count` filter; `count <= 0` keeps-all removed; community rule off; community match case-sensitive; `is_active` filter dropped; `approved_for_library` filter dropped; community rows not read; summaries cut ignored; readiness cut ignored; empty library accepted; the read label replaced by the error message; tone MIRROR before CEREMONIAL; MIRROR at `<= 80`; the scan run eagerly | 14 of 14 red. Two survived the first run and showed test gaps, fixed before the second: case F's gapped set list had exactly `count` rows, so `rankedSetRows` returned before its cut (a fifth, heavier set added: the cut must drop it); the community fixture's UUID sorted before the library id, so the id-ordered lookup answered false without the rule (the unit test now uses v5-shaped ids where the community UUID sorts after). An equivalent line (`library.filter(community !== true)` before the lookup) was removed rather than kept unkillable |
| Fix-round seat (fresh, on `b5c393a2`; `plateau_tone_test.ts`, `plateau_scan_test.ts`) | the seat's survivor `hadRankPromotion = ... == null`; `adherencePct: 100` and `hadRankPromotion: false` passed in the call; a throwing scan no longer caught (it aborted the report; now BRIEFING); `readLabelOf` returning the message, now checked against the REAL paged-fetch errors of each read | 4 of 4 red after the fix (the first survived on `b5c393a2`: the wiring had only string pins); the 14 earlier mutants re-run, all red |
| `server_plateau_scan_parity_test.dart` | run under `TZ=UTC` | the IST guard test fails first with "run this file with TZ=Asia/Kolkata" |
| `test/sql/exercise_library_types_backfill_local.sh` | M1 a wrong id, M2 a row dropped, M3 an empty warmup, M4 a compound lost, M5 a cue NULL, M6 an asset row inactive (fixture) | 6 killed, each by the self-check leg it names; the migration applies twice (idempotent) and equals the asset row for row |

## Live apply and deploy record

**Migration 198 (2026-12-02), applied before the code that reads it.** The schema-column gate refuses a select of a
column absent from `backups/live_schema_columns.json`, which may list only live columns; the additive migration
therefore goes first, as OI-530's migration 192 did.
- Before (read-only): 936 rows, 872 active; none of the three columns; table-level grants only, no trigger, one
  public-read policy.
- `supabase/migrations/198_exercise_library_types_cues_backfill.sql` = the reviewed draft byte for byte (`cmp`),
  rehearsed once more in docker (applies twice, equals the asset, 6 mutants killed); the draft was never committed.
- Applied 13:29:37 IST in one POST (`.claude/apply_migration_via_api.js`, HTTP 201; the in-transaction self-check
  passed).
- After (counts only): the three columns nullable; 872 of 872 active rows have `exercise_types`; 872 `breathing_cue`,
  139 `warmup_protocol`; 23 compound-but-not-first, 327 compound in all; grants unchanged, no column ACLs.
- `weekly-report` is deployed from `main` after the merge (recorded below when it happens).

**`weekly-report` deploy (2026-12-02, after PR #395 merged as `56eb9a67`).** From the primary worktree on `main` at
`56eb9a67` (fast-forwarded to `origin/main` first): `deno check` clean; `emit_payload.js --auto` (276,167 bytes) and
`deploy_via_api.js` -> HTTP 201, version 49, `verify_jwt: true`, status ACTIVE (around 18:20 IST). The payload is
archived at `backups/edge_function_payloads/weekly-report/v4_56eb9a6.json` (the rollback, beside the earlier
archives). Boot check with an anon-key Bearer: HTTP 401 `{"error":"Invalid or expired token"}`, the module's own
answer (a boot failure would be a 503), so the new bundle loads.
