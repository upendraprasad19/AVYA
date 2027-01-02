# Secret Inventory

> Tech-debt audit 2026-05-20 finding I7 — bus-factor-1 mitigation.
> Every local-only secret / credential needed to develop, build, or deploy
> from a fresh machine is listed here with its source/restore path.
>
> **This file is committed to the repo and intentionally PUBLIC** — it
> contains NO secret values, only the names + retrieval procedure. The
> actual values live in a password manager (1Password / Bitwarden) under
> the vault entry `icanbefitter-secrets`.

## On-disk secret files (gitignored)

| Path | Purpose | How to recreate on a new machine |
|---|---|---|
| `.env` | Dev-mode runtime defines (Supabase URL, anon key, Razorpay test key) | Copy template from `.env.example` + paste values from password manager → `icanbefitter-secrets > env-dev` |
| `.env.dev` | Same as `.env` but flavor-specific | Same as `.env` |
| `.env` `REVENUECAT_GOOGLE_API_KEY` | RevenueCat PUBLIC Google SDK key (`goog_...`, public by design; OI-519). Read by `AppConstants.revenueCatGoogleKey` in a `play_billing` build; `/build-apk --purchase-mode play_billing` refuses without it (`scripts/resolve_purchase_mode.dart`). | RevenueCat dashboard -> Project -> API keys -> the Google Play app's public SDK key. Not a secret, but kept out of git with the rest of `.env`. |
| `.env.prod` | Production runtime defines — must use `rzp_live_*` Razorpay key | Password manager → `icanbefitter-secrets > env-prod`. **GATE:** `scripts/check_razorpay_key_flavor.dart` asserts `rzp_live_` prefix. |
| `android/key.properties` | Android signing — stores keystore path + password | Password manager → `icanbefitter-secrets > android-keystore`. Plaintext password is fine on a single-machine setup; just NEVER commit. Gate: `scripts/check_secrets_gitignored.dart`. |
| `android/app/release.jks` | Android signing certificate (binary) | Password manager → `icanbefitter-secrets > android-keystore-jks` (binary attachment). Losing this = lose ability to publish updates → must publish under a new package name → lose all installed users. **Make TWO offsite backups.** |
| `.supabase/supabase access token.txt` (repo root, read first by the tools; the older `supabase/.supabase/` copy on the VPS holds a REVOKED token, HTTP 401, 2026-10-02) | Supabase Management API Personal Access Token (account `myfitnessjourney1988@gmail.com`, org `hwwukmntixflgbxkwavm`) | Supabase Dashboard → top-right avatar → Account → Access Tokens → "Generate new token". Save to password manager `icanbefitter-secrets > supabase-pat`. |
| `SUPABASE_SERVICE_ROLE_KEY` (a shell environment variable for one run, optional; never a file) | Read by `scripts/upload_exercise_media.js` for the private bucket `exercise-media` (Batch M1). The tool never prints, logs or writes it; without the variable it fetches the key in-process from the Management API with the Supabase access token FILE above (the `SUPABASE_ACCESS_TOKEN*` variables are not read). Full procedure: `docs/operations/EXERCISE_MEDIA.md` section 5. | Supabase Dashboard → Project Settings → API Keys → `service_role`; or let the tool fetch it (`--probe-key` shows which key names the endpoint returns, never the key). Set it in the shell for the run only. |

## Edge Function secrets (set in Supabase Dashboard, NOT on disk)

These are stored in Supabase Vault and injected into Edge Function runtimes
via `Deno.env.get()`. To rotate or verify, go to Supabase Dashboard →
Project `dedsavbjuwgarrhphgnl` → Edge Functions → Secrets.

| Secret name | Used by | Last verified |
|---|---|---|
| `ONESIGNAL_APP_ID` | All push-notification senders | 2026-05-20 |
| `ONESIGNAL_REST_API_KEY` | Same | 2026-05-20 |
| `GEMINI_API_KEY` | `ai-proxy`, `ai-media-proxy`, `assess-body-composition` | 2026-05-20 |
| `CEREBRAS_API_KEY_1`, `_2`, `_3` | Legacy fallback (now disused; safe to retain) | 2026-05-20 |
| `RAZORPAY_KEY_SECRET` | `verify-payment`, `razorpay-webhook` (it is ALSO the webhook signing secret: the dashboard webhook secret must equal it, `razorpay-webhook/index.ts` header), `create-razorpay-order` (Orders API Basic auth; row corrected by OI-341 Piece B2a, the function always used it) | 2026-10-21 — consumers corrected (OI-341 Piece B2a); the live pair is the `rzp_live_` one (founder, 2026-10-21). |
| `service_role_key` (Vault row, NOT env var) | All cron-dispatched functions via `private.morning_alert_get_service_key()` | 2026-05-20 (drift-fixed 2026-05-15 — see `supabase/functions/CLAUDE.md`) |
| `REVENUECAT_SECRET_KEY` | `_shared/revenuecat_mirror.ts` (the REST read behind `revenuecat-webhook`, `revenuecat-sync`, `revenuecat-reconcile`, and the defer calls) and `delete-account` (the Play cancel + customer delete). A RevenueCat V1 SECRET key: never in the app, never in chat. Missing while the mirror is on = a critical `revenuecat_secret_missing` alert. | 2026-11-23 — set by the founder (OI-519 S1). |
| `REVENUECAT_WEBHOOK_AUTH` | `revenuecat-webhook` (the `Authorization` header RevenueCat sends, compared with `timingSafeEqual`, accepted bare or as `Bearer <value>`). The SAME value is set in the RevenueCat webhook settings (production + sandbox); no leading or trailing whitespace. | 2026-11-23 — set by the founder in both dashboards (OI-519 S2). |
| `ENABLE_PLAY_BILLING_MIRROR` (a switch, not a secret) | The three `revenuecat-*` functions: exactly `true` turns the RevenueCat read-and-write on; unset = off (the webhook still records its ledger row, the reconcile still raises its stall alert). `delete-account` does NOT read it. | Unset until the live step L4 (OI-519). |
| `CRON_SECRET` | Every cron-dispatched function, through `_shared/cron_auth.ts` `isAuthorizedCronCall` (the `Authorization: Bearer` a pg_cron job sends via `private.cron_get_secret()`) | 2026-09-11 — 27 cron calls logged through this gate that day (`cron_call_log`). **Retroactive addition** (live since the 2026-07-26 CRON_SECRET migration, never inventoried). |
| `TELEGRAM_BOT_TOKEN` | `founder-digest` (the founder's daily digest, OI-153), `telegram-admin-bot` (webhook replies to every command, telegram-admin-bot batch 2026-09-14), `alert-critical-notify` (pushes a critical alert immediately on dispatch, same batch). ⚠ A Deno fetch error's `.message` embeds the request URL, which carries this token — `founder-digest` logs `err.name` only; never log or `String()` a Telegram fetch error. | 2026-09-14 — updated for the telegram-admin-bot batch's two new consumers (row added retroactively; see R2-13). |
| `FOUNDER_TELEGRAM_CHAT_ID` | `founder-digest` (the chat the digest is sent to), `telegram-admin-bot` (the single allowlisted chat id `isAuthorizedTelegramSender` checks every webhook against), `alert-critical-notify` (the chat a critical alert is pushed to). Not a credential on its own, but paired with the token it addresses the founder, so it stays a secret rather than a constant. | 2026-09-14 — updated for the telegram-admin-bot batch's two new consumers (row added retroactively; see R2-13). |
| `ADMIN_USER_IDS` | `promote-community-item` (since 2026-05-11), `admin-dashboard-data` (2026-07) | Comma-separated Supabase `auth.users.id` UUIDs. Was live in production for `promote-community-item` since diagnose `7ad0c5` but never inventoried until the admin-dashboard batch found it during reuse — **retroactive addition, not a new secret.** Fail-secure: unset or caller not listed → 403 on every request. |
| `ENABLE_SUBSCRIPTION_STACKING` | `verify-payment`, `razorpay-webhook` (the writers' stacked end, OI-341 Pieces A/B1), `create-razorpay-order` (half of the purchase-door rule, Piece B2a). An ENABLING switch, not a credential: only the exact string `true` turns it on; anything else is off. Changing it needs a REDEPLOY of every reader so no warm isolate keeps the old value (plan `docs/plans/oi341-piece-b2-door.md` section 4). | 2026-10-21 — row added by OI-341 Piece B2a (the secret predates it, unset so far; set as B2a live step 3). |
| `ENABLE_TRIAL_PURCHASE` | `create-razorpay-order` only (the purchase door opens when it AND `ENABLE_SUBSCRIPTION_STACKING` are exactly `true`). Rollback = unset it and redeploy the door; stacking stays on. | 2026-10-21 — new, OI-341 Piece B2a; unset until B2a live step 4. |
| `DISABLE_DELETE_BILLING_GATE` | `delete-account`: a KILL switch, not a credential. Exactly lowercase `true` = a subscription that could not be stopped no longer holds a deletion up; it is deleted, alerted and tried again every hour. Absent or anything else = the user is asked first. Set only by the founder in the Dashboard. | 2027-01-02: new; unset. |
| `DISABLE_WRITE_CLAIM_RULE` | `ai-proxy`, `ai-media-proxy` (coach-log-truth, OI-368/369): a KILL switch, not a credential. Exactly `true` turns the write-claim rule off (the prompt pieces and the queued functionResponse are then byte-identical to before); absent or anything else = rule ON. Read once per request; the `ai-proxy` size log line carries `write_claim_rule=<bool>`, which is how a flip is confirmed (plan `docs/plans/coach-log-truth.md` §5.6). If a warm isolate still logs the old value after a flip, redeploy both functions. Set only by the founder in the Dashboard, each flip with its own go. Removal: OI-374. | 2026-10-21 — new, coach-log-truth; unset (rule ON). |
| `DISABLE_PARTIAL_DAY_REMINDER` | `workout-window-closing`, `streak-guardian` via `_shared/partial_day_loader.ts` (coach-workout-parity-2 S2, diagnose c97729): a KILL switch, not a credential. Exactly lowercase `true` turns the partial-day lines off (every user then gets today's "not logged" push, byte-identical, and `/ai_coach`); absent or anything else (`TRUE`, `1`) = enabled. Read once per run in `loadPartialDays`; the `[partial-day] users=… counted=… null=…` log line is how a flip is confirmed. Set only by the founder in the Dashboard, each flip with its own go. | 2026-11-11 — new, coach-workout-parity-2; unset (partial lines ON). |
| `DISABLE_WORKOUT_REMINDER_TIMING` | `_shared/workout_reminder.ts`, read by `workout-window-closing` (AS7, OI-708) and `morning-alert` (first month 2a-2: also stops the early message): a KILL switch, not a credential. Exactly lowercase `true` turns the reminder at the usual training time off: the early run answers `disabled` (a dry run still looks, writes and sends nothing) and the 21:00 run reminds everyone, as before AS7. Absent or anything else = the reminder is on (in version 31 of the function a constant keeps it off whatever this says). Set it BEFORE the job `workout_reminder_early` is unscheduled, never after. Goes with OI-739. Set only by the founder in the Dashboard. | 2026-12-24: unset; the switch-on (AS7). |
| `DISABLE_MISSED_QUESTION` | `_shared/missed_question.ts`, read by `streak-guardian` and `morning-alert` (first month 3e): a KILL switch, not a credential. Exactly lowercase `true` = nobody is asked about a missed workout by a message; the card on Home still asks. Set only by the founder in the Dashboard. | 2026-12-29: unset. |
| `DISABLE_PROGRESS_REVIEW` | `progress-review` (AS6c, OI-300): a KILL switch, not a credential. Exactly lowercase `true` makes every signed-in call answer `disabled`: nothing is read or written, and the app's page is the one line "Reviews are paused for now." (check it with one `status` call after a change: an instance that is still warm can hold the old value, and "True" is not off). Absent or anything else = on, from the deploy of `docs/plans/flip-progress-review-server.md` (the version before it answers `disabled` to everybody). Set only by the founder in the Dashboard. | 2026-12-24: new, AS6c; unset. |
| `DISABLE_REVIEW_COMPARISON` | `progress-review` (AS6e-2a): a KILL switch, not a credential. `true` turns off the list of all reviews, what changed since an earlier one and the other wording. Absent or anything else = on. Set only by the founder in the Dashboard. | 2026-12-31: written down here; unset by default. |
| `DISABLE_REVIEW_SECTIONS` | `progress-review` (OI-793): a KILL switch, not a credential. `true` takes the six sections out of every answer and writes none; a free user's one review is then shown and not stored. Absent or anything else = on. Set only by the founder in the Dashboard. | 2026-12-31: new, OI-793; unset. |
| `DISABLE_WEEKLY_CHECKIN_REMINDER` | `morning-alert` deliver mode (weight photo timeline slice 4, founder decision D15): a KILL switch, not a credential. Exactly lowercase `true` turns the Monday weigh-in and photo sentence off for everyone (every user then gets exactly the morning push of any other day, and nobody gets a Monday-only push); absent or anything else (`TRUE`, `1`) = enabled. Read once per deliver run in the handler; the `[morning-alert.deliver] weekly_checkin_reminder=on|off` log line is how a flip is confirmed. Also the rollback of the slice without a redeploy. Set only by the founder in the Dashboard, each flip with its own go. | 2026-12-06 — new; unset (the sentence is ON once `morning-alert` is deployed). |
| `DISABLE_COMPLETION_TILE_TOOL` | `ai-proxy` (coach workout parity S3, OI-492): a KILL switch, not a credential. Exactly lowercase `true` removes the `request_completion_tile` capability from the request (`applyCompletionTileKillSwitch`, before the prompt blocks and the tool loop), so every app build is treated like an old build: no `requestCompletionTile` tool, no tile routing block, no addendum, and an execution-time `capability_blocked` if the model names it; absent or anything else (`TRUE`, `1`) = enabled. Read once per request. Set only by the founder in the Dashboard, each flip with its own go. | 2026-11-11 — new, coach-workout-parity S3; unset (tile tool ON for builds that declare it). |
| `DISABLE_COACH_CAPTAINS_LOG_RULE` | `ai-proxy` (AS6a): a KILL switch, not a credential. Exactly lowercase `true` drops the key `captains_log` and the text about it from the prompt (`isCoachCaptainsLogRuleDisabled`, `_shared/captains_log_prompt.ts`; the app still sends the key). Absent or anything else = text ON when the key is there. Read once per request. |
| `DISABLE_COACH_OPEN_SUGGESTION_RULE` | `ai-proxy` (AS6b-1): a KILL switch, not a credential. Exactly lowercase `true` drops the key `open_suggestion` and the text about it from the prompt (`isCoachOpenSuggestionRuleDisabled`, `_shared/captains_log_prompt.ts`; the app still sends the key). Absent or anything else = text ON when the key is there. Read once per request. |
| `DISABLE_COACH_CRISIS_LINE` | `ai-proxy`, `ai-media-proxy` (OI-765): a KILL switch, not a credential. Exactly lowercase `true`: the reply goes out as the model wrote it (`withCrisisLine`, `_shared/crisis_line.ts`). Absent or anything else = a missing helpline is added. |
| `DISABLE_COACH_FORGET_RULE` | `ai-proxy` (OI-746): a KILL switch, not a credential. Exactly lowercase `true` drops the paragraph about forgetting (`forgetRule`, `_shared/forget_rule.ts`) from the prompt. Absent or anything else = the paragraph is there. Read once per request. |
| `DISABLE_COACH_HEALTH_FIRST` | `ai-proxy` (OI-767): a KILL switch, not a credential. Exactly lowercase `true`: after the user told of a health condition the model is shown the app's card and numbers, its prompt has no word about their health, no doctor is added, and earlier days are not looked up (`_shared/health_first.ts`). Absent or anything else = held back. |
| `DISABLE_COACH_PLAN_CLAIM_CHECK` | `ai-proxy`, `ai-media-proxy` (OI-767): a KILL switch, not a credential. Exactly lowercase `true`: an answer that claims a plan change without a card goes out as it is (`_shared/plan_change_claim.ts`). Absent or anything else = in `ai-proxy` asked again, and in both a line that nothing has changed. |
| `DISABLE_COACH_EMERGENCY_LINE` | `ai-proxy`, `ai-media-proxy` (OI-777): a KILL switch, not a credential. Exactly lowercase `true`: for chest pain, trouble breathing or a faint no line, no paragraph (the standing rule neither), the tools stay open, and the refusal or the error where there is no answer; the helpline for self-harm there has its own switch, `DISABLE_COACH_CRISIS_LINE` (`_shared/emergency_line.ts`). Absent or anything else = all of it. |
| `DISABLE_COACH_MEMORY_USER_ONLY` | `ai-proxy` (OI-775): a KILL switch, not a credential. Exactly lowercase `true` shows the coach its kept chat turns with its own answers again (`userWordsOnly`, `_shared/memory_retrieval.ts`). Absent or anything else = only what the user said. Read once per request. |
| `DISABLE_CHAT_TURN_LIMIT` | `ai-proxy` (scale 2c): a KILL switch, not a credential. Exactly lowercase `true`: a coach turn has no time limit of its own again (`chatDeadlineAt`, `_shared/chat_turn_limit.ts`). Absent or anything else = limit ON. Read once per request. | 2026-12-23, new; unset. |
| `DISABLE_CHAT_PENDING_GUARD` | `ai-proxy` (scale 2c, diagnose d7c41e): a KILL switch, not a credential. Exactly lowercase `true`: the same-words query looks back 30 s and a `pending` row is processed again (a second unit). Absent or anything else = guard ON. Read once per request. | 2026-12-23, new; unset. |
| `DISABLE_WEBHOOK_CAPTURE_RECOVERY` | `razorpay-webhook` only (payment-hardening U2, OI-351): a KILL switch, not a credential. Exactly `true` turns the already-captured recovery off: a refused capture of an authorized payment then answers today's 502 "Capture failed, will retry" with no re-read (pinned by a golden against the frozen origin/main handler). Absent or anything else = recovery ON (a refused capture re-reads the payment once, bounded at 1.5 s, and records the row when Razorpay says it is captured for the same id and amount). Read once per request. Set only by the founder in the Dashboard, each flip with its own go. Removal: OI-407. | 2026-10-24 — new, payment-hardening; unset (recovery ON). |
| `DISABLE_ORDER_ABUSE_GUARDS` | `create-razorpay-order` and `validate-promo` (payment-hardening U3, OI-366): a KILL switch, not a credential. Exactly `true` turns OFF, in both functions together, the per-user hourly limits (30 order attempts, 7 promo checks) AND the strict promo rule at order time (an expired or exhausted code is then honoured again, an unknown or inactive one gives a full-price order): that coupling is deliberate and stated. Absent or anything else = guards ON. The name is one constant, `_shared/order_abuse_guards.ts`; while it is on the founder digest marks `create_order` and `promo_validate` UNMETERED, so redeploy `founder-digest` and `telegram-admin-bot` with the two functions. Read once per request; each request logs `order_abuse_guards=<on|off>`, which is how a flip is confirmed; if a warm isolate still logs the old value after a flip, redeploy both functions. Set only by the founder in the Dashboard, each flip with its own go. Removal: OI-407. | 2026-10-24 — new, payment-hardening; unset (guards ON). |
| `TELEGRAM_WEBHOOK_SECRET` | `telegram-admin-bot` only — the `secret_token` Telegram echoes back on every webhook POST (registered via `setWebhook`'s `secret_token` param). Checked in-handler against `X-Telegram-Bot-Api-Secret-Token`, alongside a single allowlisted chat id (`FOUNDER_TELEGRAM_CHAT_ID`) — both must match; neither alone is sufficient (`isAuthorizedTelegramSender`). Generated 2026-09-14 via `openssl rand -hex 32`, same standard as `CRON_SECRET`. | 2026-09-14 — webhook registered, `/status` smoke test confirmed live. |

## Firebase / OneSignal / Razorpay credentials

| System | Account / Project | How to access |
|---|---|---|
| Firebase | Project `AVYA` | Firebase Console → log in as `myfitnessjourney1988@gmail.com` |
| OneSignal | App `fd37a411-121e-4022-9929-2af68c2371f5` | OneSignal Dashboard → log in as `myfitnessjourney1988@gmail.com` |
| Razorpay (test) | Test mode — keys start `rzp_test_` | Razorpay Dashboard → Settings → API Keys → Test mode |
| Razorpay (live) | Live mode — keys start `rzp_live_` | Razorpay Dashboard → Settings → API Keys → Live mode |
| Twilio | Account created 2026-04-24, NOT yet wired (per `project_pending_twilio_setup.md`) | Twilio Console → log in as `myfitnessjourney1988@gmail.com` |

## New-machine setup checklist

When provisioning a fresh dev box (or restoring after laptop loss), run
through this in order:

1. Clone the repo: `git clone https://github.com/upendraprasad19/icanbefitter.git`
2. Install hooks: `sh scripts/setup-hooks.sh` (gate: `check_hooks_installed.dart`)
3. `npm install` at repo root (deploy scripts in `.claude/` use these deps)
4. Restore `.env`, `.env.dev`, `.env.prod` from password manager
5. Restore `android/key.properties` and `android/app/release.jks` from password manager
6. Restore `.supabase/supabase access token.txt` (repo root) from password manager
7. `flutter pub get`
8. `flutter run --dart-define-from-file=.env --flavor dev -t lib/main.dart` — smoke test
9. Confirm Supabase MCP works: deploy a no-op test (use `--dry-run` flag in `.claude/deploy_via_api.js`)

## Rotation cadence

| Secret | Cadence | Last rotated |
|---|---|---|
| Razorpay live key secret | When team composition changes | n/a (solo-founder) |
| Supabase PAT | Annually | 2026-04-20 |
| `service_role_key` (Vault) | When Supabase platform forces it (rare) | last drift detected 2026-05-15 |
| Android signing key | NEVER rotate (would break upgrades for existing users) | original |
| OneSignal REST API key | Annually | not yet — initial provision |
| Gemini API key | When Google rotates it | initial provision |

## Audit history

- 2026-05-20: inventory created, audit closure I7.
