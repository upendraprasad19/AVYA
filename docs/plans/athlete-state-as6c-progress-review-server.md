# AS6c: the Progress Review, server side

Status: v3, 2026-12-24 (converged after round 2, section 11). Branch `as6c-progress-review-server`. Execution: inline, one session (§4.12.7). Blast radius: platform (a new table, a new Edge Function).
Design: `docs/superpowers/specs/2026-12-19-athlete-state-personalisation-design.md` section 5 (AS6c) and section 9; October design `docs/superpowers/specs/2026-10-03-progress-review-design.md` L3.
OI: OI-300. **Built switched off.** Nothing under `lib/`.

## 1. What it does

The app sends the facts it already computed ("findings"). The server checks them, chooses and orders them, writes the review from our own sentences, stores it once and returns it. A free user gets one review for life, a PRO user one per IST month. A review is kept until the account is deleted (founder, 2026-12-23), so there is no clean-up job.

**The AI model is not in this landing.** It may only word sentences, and only when the server's own safety checks say "clear". Those checks are AS6d, so model code here could not run for anybody and could only be tested with fakes. AS6d brings both together. This landing is complete without it: a review from our own sentences is what every design version falls back to.

## 2. What changes against the design, and why

| Design | Here | Why |
|---|---|---|
| Reserve a row, call the model, complete it; take-over, attempts, 202 "pending" | One insert of the finished review, `ON CONFLICT DO NOTHING`, then read the row | Without a model call there is nothing to wait for. **For AS6d:** without a reservation, several requests at once each cost a model call, and a failing insert repeats it, so AS6d adds a limit per user (`consume_quota`) in front of the model |
| The model writes headline, wins, watch-outs, next steps | Our own sentences | Above. Next steps stay ours in AS6d too: no check can tell good advice from bad |
| `kind` is sent by the device | It follows from `code` | Two fields that could disagree become one |
| The server reads tier, goal, target, weigh-in count | Tier. The rest comes with AS6d, its only reader | A read without a reader is dead code |
| `state_json`, `forecast_json`, window dates | Dropped | The state is on the device; a forecast is a finding |
| `very_low_intake` is advisory; a user with another flag gets the template, and it is the period's review | Every flag makes a **reduced** review, returned but not stored, so it uses nothing up. One rule for all flags | "One full review for life" (founder). A user without a date of birth can add it and then get the full one |

## 3. The request and the answer

`POST progress-review` with the user's token (`verify_jwt=true`; the function also asks `auth.getUser(token)`, contract e8a1c3).

```json
{ "contract_version": 1,
  "findings": [ { "code": "lift_up", "values": { "lift": "Bench Press", "from": {"kg": 60, "reps": 8}, "to": {"kg": 65, "reps": 8} } } ],
  "safety_flags": [] }
```

**Refused with 400** (a code from a closed list, never an echo): a body over 10,000 characters or not a JSON object with exactly these keys; another version; `findings` not a list of 1 to 20 objects with exactly `code` and `values`; an unknown code; `safety_flags` with an unknown or repeated flag. These are programming errors.
**Dropped, the rest goes on:** a finding with a known code whose values are missing, extra, of another type or out of range; a second finding of one group; a fourth lift, or a lift named twice. The first one stays. A review with a dropped finding is returned but **not stored**: a mistake in one app version must not become somebody's only review. The log counts drops by reason.

**The order of the checks:** method, token, switch, structure of the body; then the safety flags and the server check. Reduced: compose from this request, return, done (no subscription read, no look at a stored review: a stored one could talk about goal and weight). Not reduced: subscription, period, stored review of the period (returned whatever this request says), compose, store, read back.

| Answer | When |
|---|---|
| 200 `{status:"ready", stored:true, review}` | written now, or earlier in this period (the same content every time) |
| 200 `{status:"ready", stored:false, review}` | a reduced review (section 5), or one with a dropped finding |
| 200 `{status:"insufficient_data"}` | after all of this no win and no watch-out is left (notes alone are no review); nothing stored |
| 200 `{status:"disabled"}` | the switch is off |
| 503 `{error:"try_later"}` | the subscription could not be read; never treated as free, which would use up the free review |
| 200 to OPTIONS; 400, 401, 405, 500 | the browser's question; bad request, no valid token, wrong method, anything unexpected (request id only) |

`review`: `contract_version`, `source` (`template`), `reduced`, `headline`, `wins[]`, `watchouts[]`, `notes[]`, `next_four_weeks[]` (all `{finding_id, text}`), `findings[]` (`id`, `code`, `kind`, `values`), `numbers_from: "device"`, `doctor_line: true` (the app shows its standing line). A stored one also has `id`, `period_key`, `created_at`. Texts carry `{{name}}` placeholders; the app fills them from the typed values in the user's units (AS6e). The app reads old reviews straight from the table.

(AS6e-1b, 2026-12-24, adds two keys to the request, `ask` and `for_user`, and the answers `state`, `confirm_free` and 409 `other_user`. Plan `athlete-state-as6e1b-review-app.md`, section 2.)

## 4. The findings contract, version 1

Closed list, one row per code: `kind`, `group`, values, our sentence, our next step (or none). Every fact exists in the app today.

| Code | Kind | Group | Values | From (app) |
|---|---|---|---|---|
| `goal_reached`, `goal_held` | win | goal | none | `goalForecast` `reached`, `maintainOnTarget` |
| `goal_on_track`, `goal_behind` | win, watchout | goal | `date`, the only optional value: left out when the app itself says "more than a year" (then our sentence without a date) | `onTrack`, `behind`. `planOnly` is not a finding: it says nothing about the user |
| `goal_not_moving` | watchout | goal | none | `notMoving` |
| `goal_drifted` | watchout | goal | `gap` (kg; above or below is not said) | `maintainOffTarget` |
| `lift_up`, `lift_down`, `lift_steady` | win, watchout, note | lifts (3 in all) | `lift` (name), `from`, `to` (kg and reps) | `liftProgressOf` |
| `training_days` | win | days | `days` (ISO weekdays) | `trainingPattern` |
| `logging_good`, `logging_thin` | win, watchout | logging | `good_days` 0 to 366, `window_days` 1 to 366 | the good-day rule |
| `protein_even`, `protein_short` | win, watchout | protein | none (protein on target); `slot` (breakfast, lunch, dinner) | `proteinShortFact` |
| `weight_down`, `weight_up`, `weight_steady` | note | weight | `per_week` (kg, without a sign: the code says the direction); none | `weightMovementOf`, the fast kinds too |
| `usual_sleep` | note | sleep | `minutes` 1 to 1440, `nights` 1 to 366 | `usualSleep` (hours there: the app sends whole minutes) |
| `usual_steps` | note | steps | `steps` 1 to 100,000, `days` 1 to 366 | `usualSteps` |

Types: `date` (`yyyy-MM-dd` that exists, from 2 days back to 400 days ahead of the IST day), `kg` (above 0, at most 500; the server rounds to 2 decimals), `reps` (whole, 0 to 1000: a set can be stored without reps, an older row holds their sum), `lift` (`{` and `}` taken out, then `sanitizeIdentifier`, cut at 60 characters; empty is dropped), `days` (1 to 7 different whole numbers from 1 to 7, stored ascending), other numbers whole and finite. `good_days` is not above `window_days`. `lift_up` with `to` lower in both kg and reps is dropped (mirror for `lift_down`).

The catalogue lives in `progress-review/contract.ts` and is written to `_shared/testdata/progress_review_contract.json`; a Deno test compares the two. AS6e's Dart side reads the same file.
Our sentences and next steps contain no digit and no number word: every number the user sees comes from a typed value, and every rule ("two meals", "three days") stays in the app (rule 25). Outside the groups `goal` and `weight` they contain no word about weight, goals, calories or diet.

## 5. Safety

Flags from the device: `minor`, `age_unknown`, `underweight_now`, `underweight_target`, `safety_unknown`, `rapid_loss`, `very_low_intake`. Any of them, or a server check that does not say "clear" (a failure included), makes the review **reduced**: no finding of the groups `goal`, `weight`, `logging` and `protein` (no forecast, no weight talk, no remark about eating; the last two since the code review), and not stored.

(AS6d-1, 2026-12-24, changes two things here: the real check exists, and a check that fails is `try_later`, not a reduced review. Plan `athlete-state-as6d-review-safety.md`, section 3.)

The server check is a function passed in. In this landing the real one always answers `unknown`, so until AS6d replaces it every review of the live function would be reduced and nothing would be stored, even if the switch were turned on by mistake. The answer says `reduced: true`, never which flag; the log names the number of flags only.

## 6. Writing the review

The catalogue's order is the priority. At most 3 wins, 3 watch-outs, 4 notes. Headline: the first win, else the first watch-out, else the first note. Next steps: those of the shown watch-outs, then of the shown wins, at most 3. `findings` holds the shown ones. Pure function, no clock.

## 7. The table

`public.progress_reviews`: `id` uuid key with a default; `user_id` → `users` ON DELETE CASCADE; `period_key` (`free_lifetime` or `pro_YYYY-MM`, checked); `review` jsonb (an object with a headline, at most 20,000 bytes; it holds `contract_version` and `source`, so no columns repeat them); `created_at`. `UNIQUE (user_id, period_key)` is the quota.

Not there, on purpose: `updated_at`, `deleted_at` and a change index. The founder's rule asks for them on a table the phone pulls; this one is written once by the server, never changed, and read on demand when the user opens the screen (at most 13 small rows a year).

Access: anon nothing; authenticated SELECT on own rows; service_role SELECT and INSERT only, everything else revoked (deletion comes from the cascade). No SQL function. The file ends with a check of these privileges, like migration 218, and can run twice (the drafts folder asks for it). File name `progress_reviews` (not one of the names that make a migration catastrophic).

The period is taken once, at the start, from the IST date. PRO is `readProState`. Two requests at once: one insert wins, both read and return its row. The write is `upsert` with `onConflict: "user_id,period_key"` and `ignoreDuplicates: true` (round 2 ran exactly this against a real PostgREST: it works with SELECT and INSERT only, and a plain upsert is refused). No row after the insert, or an insert error (a user without a `users` row): 500. The service role cannot change or delete a stored review; if a wrong one ever has to go, the owner role deletes it by hand.

## 8. Switches

`PROGRESS_REVIEW_BUILT = false` in the function; env `DISABLE_PROGRESS_REVIEW` = exactly `true` turns it off after the flip. Off is answered after the token check and before the body is read. In `docs/ship_dark_pending_review.yaml`; conditions for the flip: AS6d, AS6e, the founder's go, two reviews.
Log line: request id, outcome, `free` or `pro`, reduced, codes, dropped, milliseconds. No user id, value or name.

## 9. Tests (each new protection broken once on purpose)

- **SQL** (`test/sql/progress_reviews_local.sh`, docker, with mutants): the quota and the insert that does nothing on a conflict; own rows only; no insert, update or delete for clients; no update or delete for the service role; cascade; every CHECK; applied twice.
- **Contract**: every code accepted; for every value of every code: missing, extra, wrong type, each limit, each dropped and not refused; groups, lifts, sign; the fixture equals the code; the words our sentences may not use; every placeholder of a sentence is a value of its code.
- **Compose**: order, limits, headline, next steps; the sentence without a date; reduced; notes alone.
- **Handler** (fake client; seams for clock, switch and safety): each answer of section 3 and the order of the checks; nothing is stored on 400, 503, `insufficient_data`, reduced or dropped; a flagged user with a stored review never gets it; free and PRO periods, the IST month edge; a second request returns the stored review whatever it sends; a lost insert returns the winner's row; an insert error and a missing row are 500; the log carries no value.
- **Dart** contract test: the migration text, the constant is false, the real safety check answers `unknown`, the exact form of the write.

## 10. Order of work, files, limits

1. This plan: two reviews. 2. Draft migration in `supabase/local/drafts/`, code, all local gates and the server tests; an independent code review of the whole diff, not yet committed. (A commit with this function is refused until the column list has the table, and the column list may only name a table that is live.) 3. Migration live (founder's go of 2026-12-23: one new empty table and one new function, switched off, after reviews and tests); the numbered file, ledger, column list and code in one commit, the draft deleted. 4. Pull request, CI, merge; deploy from merged `main` with `verify_jwt=true`; smoke: no token 401, a test user's token `disabled`. Undo: delete the function, then the table (no user data while off).
OI-310 (the privacy policy) does not block this: its code half and the policy are published.

New: `supabase/functions/progress-review/` (`index.ts`, `contract.ts`, `compose.ts`, tests), `_shared/testdata/progress_review_contract.json`, the migration, `test/sql/progress_reviews_local*`, `test/contracts/progress_reviews_migration_test.dart` (reads the draft, then the numbered file).
Changed: `test/contracts/runbook_deploy_verify_jwt_test.dart` (`expectedVerifyJwt`) together with `supabase/local/config.toml`; `supabase/functions/CLAUDE.md`, `docs/architecture/{ai,database,coach-one-rule}.md`, `docs/sot_registry.yaml`, `docs/naming_conventions.md`, `docs/operations/SECRET_INVENTORY.md`, `docs/ship_dark_pending_review.yaml`, `docs/plan-reviews/as6c-progress-review-server.md`, OI-300 (stays open: no closing trailer), `backups/applied_migrations.json`, `backups/live_schema_columns.json`.
Coach-one-rule row for `fn:progress-review`: `none:` (every number comes from the device and is stored as sent).

Known limits: the numbers are the phone's, so a forged request gives a wrong review of the forger's own data. The texts are English, and are shown to the founder with AS6e, before anybody sees them. A free user who becomes PRO can have the free review and one PRO review in the same month; a user whose PRO ends still has the free one if it was never used.

## 11. Review log

**Round 1** (independent seat, 2026-12-24, on v1; it rehearsed the SQL with parallel sessions and tried the wording checks on 94 sentences): needs-changes; 0 P0, 4 P1, 6 P2, 7 P3. The limits would have refused what the app really sends (a falling weight, a far date, three decimals): now dropped or rounded, never a refusal of the whole request. 28 of 42 harmful sentences passed the model's word checks, and the model could not run before AS6d anyway: the model, the reservation functions and the wording checks are out of this landing. For AS6d the reviewer's advice stands: let the model choose among sentences we wrote, not write its own. Missing registrations added (section 10), OPTIONS added, `very_low_intake` back to advisory, a reduced review no longer uses up the free one.

**Round 2** (fresh seat, 2026-12-24, on v2; it built the table and sent the real requests through PostgREST with signed tokens, and raced two sessions): needs-changes; 0 P0, 2 P1, 5 P2, 6 P3; "fixes are small, no redesign". P1: a thin review, or one from a faulty app version, could use up the free review for life (now a win or watch-out is required, and a review with a dropped finding is not stored); the order of work would have met Gate 14 (now live first, then one commit). P2: the order of the checks is written down (safety before the stored review), every flag counts the same, the forbidden words outside goal and weight, the note for AS6d on the cost of parallel requests, the records. P3 taken: limits of reps, name, date; no doubled columns; the write pinned; what to do with a wrong stored review.
