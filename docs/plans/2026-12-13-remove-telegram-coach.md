# Remove the Telegram coach channel (OI-683, closes OI-476)

Founder: 2026-11-04 (coach channel dropped), 2026-12-13 (remove it completely). Branch `remove-telegram-coach`, base `47f900bef`. Tier L (Edge Function, schema, CLAUDE.md, sync).

## 1. Two features share the word. Only one goes.

**Goes: the user coach channel** (a user chatting with the coach over Telegram, and pushes sent to a user's Telegram).

**Stays: founder operations.** The same bot token also carries the founder's alerts and statistics, so these stay byte-identical: `supabase/functions/telegram-admin-bot/`, `founder-digest/`, `alert-critical-notify/`, `_shared/telegram.ts` (+test), and every comment, doc, registry row, test and migration describing them (`founder_digest_content.ts`, `payment_alert.ts`, `gemini_failure_alert.ts`, `CRON_REGISTRY.md`, `naming_conventions.md` "founder digest", `coach-one-rule.md:156,164`, `alerts/_thresholds.yaml:120`, `.claude/deploy_via_api.js:701`, code-review and hermes-pass SKILL.md lessons).

So the literal "grep returns nothing outside history and `telegram-admin-bot`" cannot hold: `founder-digest` is what sends the daily message. The end state is "no match outside the allow-list in section 6", with product code pinned by a test (section 5).

**What founder operations read (proof before any delete):**
- Secrets `TELEGRAM_BOT_TOKEN`, `FOUNDER_TELEGRAM_CHAT_ID`, `TELEGRAM_WEBHOOK_SECRET`: `telegram-admin-bot/index.ts:114-116`, `founder-digest/index.ts:154-155`, `alert-critical-notify/index.ts:67-68`. **All secrets stay.** `morning-alert/index.ts:109` is the only other reader and goes.
- Tables: the admin bot's `.from()` calls are `subscriptions` (208, 282, 438), `users` (342, 396, 424; selects `id,email,full_name,created_at,last_active_at` only), `alerts` (476), `client_errors` (508), `cron_call_log` (584), plus RPCs `founder_metrics_for_admin_api`, `founder_metrics_ops` (182-183). It reads neither `telegram_connections` nor either `users.telegram_*` column. `founder-digest`, `alert-critical-notify` and the `_shared` modules they import were grepped too: no read of any of the three.
- Live prod (read-only, 2026-12-13): `telegram_connections` 0 rows; 0 of 55 users have `telegram_connected` or `telegram_chat_id`; no function, view, matview, policy on another table, FK, index or cron job references them.
- Client: every `from('users')` read in `lib/` selects named columns (`auth_session_bootstrapper.dart`, `sync_profile.dart:1065`); no writer names a `telegram_*` column.

## 2. Code changes

| # | Where | Change |
|---|---|---|
| A | `telegram-bot/` (3 files) | Delete. Closes OI-476 (and makes OI-278 moot). |
| B | `supabase/functions/morning-alert/index.ts` | Remove `TELEGRAM_BOT_TOKEN` (:109), `sendTelegramMessage` (:189-223), the fallback block after the push (:518-538, including the now-unused `alertMsg`), the `telegramSent` counter (:398, 410, 544, 626, 639) and the `telegram_sent` response field (:649; no reader in the repo), and the "push + Telegram" comment (:619). Push delivery unchanged. Move `docs/sot_registry.yaml:1432` (`morning-alert` `line: 476`) to the new line. |
| B | `morning-alert/handler_test.ts` | Remove the two Telegram tests (:604-630) and the fake table (:196). Add one behavioral test: a delivered `morning_brief` run queries no `telegram_connections`. No fetch assertion: the token is read at module load and the fake has no row, so it would pass on the old code too. |
| C | `lib/core/services/sync_service.dart` | `'source': 'telegram'` at :2978, :2999, :3027 becomes `'cloud_pull'`; comments :1301, :2895-2899 reworded. |
| D | `lib/core/services/user_config_migrator.dart:77-79` | Drop `'telegram_connected', 'coach_channel'` from `userScopedKeys`. |
| E | `compact_header.dart:245`, `measurements_card.dart:57`, `lib/features/ai_coach/CLAUDE.md:20` | Comment/doc wording only. |

**Why `cloud_pull`, not `cloud_restore`:** no reader compares `source` to `telegram`, but several special-case `cloud_restore` (`sync_coach.dart:383,405,888`, `sync_nutrition.dart:844,1170`), and `isNutritionPullCopy` returns false for it, so reusing it would change what gets pushed and cleaned. Rows already on a device keep the old string; nothing reads it. The method keeps its name (`pullRecentCrossChannelLogs`): renaming is OI-467's per-leg decision, which waits on OI-279. OI-467 is updated, not closed.

**Legacy local keys (old installs).** Writers: none since OI-466 (the channel notifier is gone); only `UserConfigMigrator.runIfNeeded` (`:179-205`) copies them `configBox`→`userBox`. Readers: none. Sign-out clears both boxes whole (`user_repository.dart:1292,1302`), so no new clearing code. Restore never writes them (no `users.telegram_*` read). After D, a device that has not yet run the migrator leaves the value in `configBox`, unread, until sign-out.

## 3. Schema (draft only, applied only on the founder's separate go)

`test/sql/remove_telegram_schema_draft.sql`: in one transaction with `SET LOCAL lock_timeout`, a guard that aborts if `telegram_connections` has a row or any user has `telegram_connected` true / a chat id, then `DROP TABLE public.telegram_connections` (no CASCADE; policies and index go with it) and `ALTER TABLE public.users DROP COLUMN telegram_chat_id, DROP COLUMN telegram_connected`. `Destructive?: yes`, so `supabase/migrations/CLAUDE.md:64` also requires a dry run on a Supabase branch plus founder sign-off before the prod apply (a branch costs money; at apply time the founder chooses the branch or waives it). Rollback is the inline re-create from migrations 001, 006, 008 (a fifth policy, `users_own_telegram`), 055, 100 (no data to restore); `pg_policies` for the table is read live just before the apply. The draft carries the four-tag header. OI-683 stays open until the apply, so the code commit has no `closes-oi:` for it.

Rehearsal in local Docker (never prod), following `test/sql/streak_settle_local.sh`: build the pre-state, apply, assert objects gone and the admin bot's `users` select still runs; assert the guard refuses a seeded row. `founder_metrics_for_admin_api` and `founder_metrics_ops` read `select * from public.users` (093:52, 152:21), so both are called (read-only) right after the live apply. Docker was not found on this machine at planning time; if it cannot be started, the rehearsal is reported as not done and the apply waits.

Order, each step needing its own go: (1) deploy `morning-alert`; (2) apply the migration. In that same commit: `mint_migration.sh` number, move the draft to `supabase/migrations/`, `applied_migrations.json`, `live_schema_columns.json`, `docs/reference/database-schema.md`, `docs/architecture/database.md:25`, and the table counts (root `CLAUDE.md:68` "47 tables", `database.md:25` "Monetisation (7)", `database-schema.md:142` "Monetisation (5)", each recounted against its list). Until then those stay true to the live schema, so they keep naming the table. Code does not depend on the order (the old deployed function gets an error object from a dropped table, reads it as "not connected" and sends nothing).

`supabase/seed_qa.sql:60-61` stops inserting the two columns (works before and after the drop: both have defaults or are nullable).

## 4. Docs and agent files

Root `CLAUDE.md:74` (row removed), `docs/architecture/hooks.md:559,624`, `functionality-flow.md:249` (retired id kept, word removed), `ai-coach-detail.md:9`, `SECRET_INVENTORY.md:43` (drop `morning-alert`), `supabase/functions/CLAUDE.md` / `functions-detail.md` only where a line describes the user channel, `.claude/tasks/{BUILD_ORDER,phase-1,phase-5,phase-6b}`, `.claude/memory/feature_decisions.md:25,74`, the sentences naming the dormant bot at `subscription.md:100` and `database.md:61`, the "`morning-alert`'s sender" clause of the token pitfall at `supabase/functions/CLAUDE.md:267` and `functions-detail.md:259-266` (the pitfall itself stays, it is about founder operations), delete `.claude/d8_patch.py` (stale one-off patch script) after confirming no reference. OI board: close OI-476, OI-278 and OI-196 (the unguarded `morning-alert` token log, gone with its sender), narrow OI-467, fix the two entries that cite `telegram-bot/`. Closure ledger `docs/audit/remove-telegram-coach.closure.yaml` (§4.2; OI-476 acceptance asks for one), with deploy and apply as `blocked_on_user`.

**History, not edited:** applied migrations and `all_migrations_combined.sql`, `backups/edge_function_payloads/`, `backups/applied_migrations.json` notes, `docs/{diagnoses,plans,plan-reviews,reviews,superpowers}/`, `docs/audit/` except the live board, `docs/adr/`, the frozen `tuning-history.md`, `debugging/bug-classes.md`, `.claude/tasks/phase-8-qa-report.md` (dated report), `docs/ship_dark_pending_review.yaml:891`.

Coach prose: the manual, the prompts and `ai-proxy` have no Telegram mention (`CoachChannel` in `captain_manual.ts:718` is chat/morning/weekly/proactive). Nothing to change, no `ai-proxy` deploy.

No feature flag (§4.6 covers sync; `blast_radius.yaml` lists it at platform): the relabelled value is read by nothing and the removed branch is dormant, so there is no behaviour to switch back to.

`sync_service.dart` comment rewording keeps the line count (`sot_registry.yaml` pins lines in it).

## 5. Tests

- `test/contracts/telegram_surface_removed_test.dart`: both allow-lists emptied; `coach_channel` expected 0 everywhere; add: `telegram-bot/` absent; `seed_qa.sql` matches nothing; no non-test file under `supabase/functions/**` matches `telegram` except the founder-operations files named exactly: `telegram-admin-bot/index.ts`, `founder-digest/index.ts`, `alert-critical-notify/index.ts`, `_shared/{telegram,founder_digest_content,payment_alert,gemini,gemini_failure_alert,prediction_quota_switch,subscription,tool-loop,cron_auth}.ts`, `CLAUDE.md`. Test files are not scanned (they assert absence).
- Legacy keys: behavioral test that seeds both keys in `configBox`, runs `runIfNeeded`, and asserts neither reaches `userBox`; and that the sign-out clearing path empties both boxes of them. `test/safety/config_to_user_migration_test.dart:127-128` loses the two fixtures.
- Repoint: `nutrition_pull_copy_cleanup_writer_to_reader_test.dart:6,68,87`, `body_measurement_push_merge_safe_test.dart:224,235,466,501-509`, `nutrition_pull_removed_behavioral_test.dart:66`, `subscription_columns_dropped_test.dart:64` (drop the `telegram-bot` root), comment-only lines in `body_measurement_readers_behavioral_test.dart:5`, `coach_chat_reply_sanitization_test.dart:284`, `no_client_realtime_subscription_test.dart:4`, `measurements_card_test.dart:800`, `initial_scroll_to_bottom_test.dart:106`.
- No diagnose-doc: this is a removal, not a `fix:` commit (`chore:`).
- Mutations to run: re-add one key to `userScopedKeys`; restore one `'telegram'` label; restore the `morning-alert` table read. Each must redden.

## 6. Done

`git grep -il telegram` matches only:
- history (section 4);
- founder operations: the files named in section 5 (including `supabase/functions/CLAUDE.md`), their `_test.ts` files, `_shared/gemini_backoff_retry_test.ts`, `_shared/payment_log_safe_test.ts`, `test/contracts/{server_constants_parity,cron_auth_adoption,cron_telemetry_adoption,admin_metrics_functions_role_revoke,founder_digest_caps_mirror,usage_quota_ledger_writer_to_reader}_test.dart`, `test/sql/founder_metrics_ops_*_live_verify.sql`, `docs/{naming_conventions.md,sot_registry.yaml,ship_dark_pending_review.yaml}`, `docs/architecture/{functions-detail.md,coach-one-rule.md}`, `docs/operations/{CRON_REGISTRY,SECRET_INVENTORY}.md`, `docs/runbooks/edge-function-rollback.md`, `alerts/_thresholds.yaml`, `.claude/deploy_via_api.js`, the code-review and hermes-pass `SKILL.md`, `docs/audit/open_issues.md`;
- the absence tests of this batch (the pin test, `morning-alert/handler_test.ts`, the legacy-key test, `subscription_columns_dropped_test.dart` if a comment still names it);
- the migration rehearsal script;
- until the apply commit: the schema docs of section 3, `live_schema_columns.json` and the migration draft.

After the `morning-alert` deploy: a `dry_run` deliver call returns 200 with no `telegram_sent` field (the digest is `founder-digest`, not redeployed, so its arrival proves nothing about this change; check it anyway the next morning). A17 re-run on the next build (founder).
