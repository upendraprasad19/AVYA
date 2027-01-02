---
paths:
  - "_shared/exercise_day.ts"
  - "_shared/live_exercise_rows.ts"
  - "_shared/paged_fetch_bounded.ts"
  - "_shared/partial_day_loader.ts"
  - "_shared/recent_prs.ts"
  - "_shared/tools/progress/getExerciseHistory.ts"
  - "_shared/tools/progress/getPRTimeline.ts"
  - "_shared/tools/progress/getProgressSummary.ts"
  - "_shared/uuid_v5.ts"
  - "_shared/wle_window_read.ts"
  - "future-prediction/**"
  - "i-see-you-callout/**"
  - "pr-detection/**"
  - "weekly-recalc/**"
  - "weekly-report/week_rows.ts"
---

# Server reads of workout_log_exercises

## Single-source-of-truth contracts

| Concept | Writer | Reader |
|---|---|---|
| `wle_live_summary_read_contract` | migration 155 `single_live` trigger + the client sync (`workout_log_id` = v5 of `workout_<IST date>`, `completed_at` = write time) | every server reader of `workout_log_exercises`: coach progress tools, `weekly-report`, `weekly-recalc`, `partial_day_loader.ts` (names only), `pr-detection`, `i-see-you-callout`, `future-prediction` — through `_shared/live_exercise_rows.ts` (dedupe BEFORE any `is_pr` filter), day windows selected by `workout_log_id IN (v5 ids)` never by `completed_at` (`_shared/exercise_day.ts`), long reads paged with `_shared/paged_fetch_bounded.ts`, recency PRs via `_shared/recent_prs.ts`. A NEW reader of this table must use these, not `completed_at` windows or a bare `.select()`. Pins: `_shared/live_exercise_rows_test.ts`, `pr-detection/window_test.ts`. |
