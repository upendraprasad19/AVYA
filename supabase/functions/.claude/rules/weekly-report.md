---
paths:
  - "_shared/age_years.ts"
  - "_shared/hold_week.ts"
  - "_shared/paged_fetch.ts"
  - "_shared/review_safety.ts"
  - "_shared/testdata/capture_review_safety_fixture.ts"
  - "_shared/weight_trend.ts"
  - "progress-review/**"
  - "weekly-recap-ready/**"
  - "weekly-report/**"
---

# Weekly report, Progress Review, hold week

## AI Architecture (canonical)

| Function | Model | Tier | Notes |
|---|---|---|---|
| `weekly-report` | Gemini 3.1 Flash Lite (`MODEL_PRO`, `thinking: "on"`) | **1 free LIFETIME report, then PRO** | The Weekly Report deep-dive; the thinking-on Gemini function (not `weekly-recap-ready`, which calls no model). Free gate: `if (!hasPro && !isFirstReport) return 403`; metered on `usage_counters` (quota_key `weekly_report_free`, `'epoch'` window). |

## Single-source-of-truth contracts

| Concept | Writer | Reader |
|---|---|---|
| `weekly_report_free_gate` | `consume_quota('weekly_report_free', 'epoch')` in `weekly-report/index.ts`, `!hasPro`, AFTER the `ai_coach_interactions` insert | the function's advisory `usage_counters` read → `isFirstReport` → 403. **TWO writes, both required.** Read uses **`.maybeSingle()`, never `.single()`** (absent row = `used = 0` = GRANT; only a populated `error` fails closed). Pins: `weekly_report_lifetime_meter_test.dart`, `weekly_report_pro_gate_writer_to_reader_test.dart`. |
| `server_progress_reviews` (AS6c, OI-300) | `progress-review` alone: one `upsert` with `ignoreDuplicates` per user and period (`free_lifetime`, `pro_YYYY-MM` IST), then the stored row is read back; it can neither change nor delete one | the function; the owner through RLS (own rows; the app does not use it: it asks the function for the `status`, AS6e-1b, and gets the period, whether its review is written and the stored one, or only `reduced: true`; asked for the `list`, all of them, or the same `reduced: true`). A new review gets `since` (what changed from the oldest one that is 56 to 370 days old and differs, `since.ts`) and every second one the `other` words; `DISABLE_REVIEW_COMPARISON` = `true` turns off alone the `list` (answers `disabled`), `since` (a stored one too), the other words and `several` (AS6e-2a). A free user's one review is written only for `ask: "free_review"`; `for_user` is not the token's user = 409. The app's facts come in as `findings` (`contract.ts`, fixture `_shared/testdata/progress_review_contract.json`); the texts are ours, the numbers the app's. Safety is judged BEFORE the stored review is read, by the app's flags and by `serverSafety` (AS6d-1): the app's rule (`_shared/review_safety.ts`, fixture `review_safety_fixture.json`) over the server's own copy; a failed read is 503. A reduced review, or one with a finding left out, is returned and not stored. `sections` (OI-793, `sections.ts`, fixture `progress_review_sections.json`) is an optional key: a line that cannot be right is left out and counted on its own; when not one can be read the review has no sections, and a free user's one review is then shown and not stored; a reduced one keeps only `SECTIONS_WHEN_REDUCED` (an allow list); over 19,000 bytes the review is stored without them; `DISABLE_REVIEW_SECTIONS` = `true` takes them out of every answer. A new line gets its longest value in `sections_test.ts` `longest`. Off switch: `DISABLE_PROGRESS_REVIEW` = `true`. Pins: `progress-review/*_test.ts`, `test/contracts/progress_reviews_migration_test.dart`, `test/sql/progress_reviews_local.sh`. |
| `weekly_report_week_before` (AS6b-3, OI-754; plans `docs/plans/athlete-state-as6b3-week-before.md`, `docs/plans/weekly-report-line-by-code.md`; `weekly-report/week_before.ts`, `weekly-report/own_lines.ts`) | the same two reads as the report's own week, over 14 dates instead of 7 (`weekReads`) | the model is told nothing about the 7 days before and not asked for a headline: `own_lines.ts` writes both around its finished text, the headline with the IST date above it and one dated line at the end, only when there is a number. The adherence rule's fourth argument is TODAY, so the earlier window is a subtraction, never a call with an earlier end. Tests `weekly-report/week_before_test.ts`, `own_lines_test.ts` |
| `hold_week_server_signal` (Unit 3D-a, OI-175 / FOB-4) | the app's hold rows, pushed as `scheduled_workouts.week_number = 4 + n` (no `is_hold` column in the cloud) | `_shared/hold_week.ts`: `fetchHoldOrdinals` (never throws; `{map, failed}`; `week_number > 4` in an IST date window, paged by `fetchAllByIds`), `phaseOneUserIds` (FAILS CLOSED: only a present row with `current_phase === 1`), `istWeekBounds`, and the two text builders. `weekly-recap-ready` reads the Phase-I PRO users' holds for the IST Monday-Sunday of the run and says `Hold H<n> debrief ready` (through `recapHoldsForBatch`; `hold_read_failed` in its response, summary line and `cron_call_log.error_summary`); `weekly-report` reads the hold for TODAY's IST date (`reportWeekLineFor`) and prints `Current week: hold week H<n> (...)`. No kill switch: the change ships with the deploy (founder go), and the previous payloads in `backups/edge_function_payloads/` are the rollback. Pins: `_shared/hold_week_test.ts` (behavioural), `weekly-recap-ready/index_test.ts` and `weekly-report/index_test.ts` (the calls and the map hand-off, presence only; the two helpers are behavioural). |
