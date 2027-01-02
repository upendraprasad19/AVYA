---
reviewed_at: 2026-11-28T23:30:00+05:30
branch: oi530-plan-json-measure
review_type: b-pass
blast_radius: platform
reviewer: claude-sonnet-via-agent (one fresh context-blind seat, commit 97a25f1a vs origin/main)
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror, missing_input, asserted_fixture_value]
findings_count: 3
verdict: accepted
---

# B-pass review - OI-530 Landing B (schedule sync by week row, ship-dark)

Scope: migration 192 (`user_schedule_weeks`, `user_workout_plan`), the client week-row push and restore
(`sync_sched_weeks.dart`, `sync_workout.dart` `_applyCloudPlanAndWindow`, `sync_service.dart` single-call
`week_rows` flag), `restore-user-snapshot` (`readFlagsBody`, `EXTRA_PAGED_READS`), `_shared/partial_day_loader.ts`
(env `PARTIAL_DAY_WEEK_ROWS`), tests and the registry. Plan: `docs/plans/oi530-per-day-schedule-sync.md`.
Every new path is behind a default-OFF switch (`enable_sched_week_push`, `enable_sched_week_restore`,
`PARTIAL_DAY_WEEK_ROWS`).

Verdict: no P0/P1. Three P2, all verified against the code; two fixed in this batch, one by design with its
precondition written on the switch.

## Findings + disposition

| # | Sev | Finding | Verified | Disposition |
|---|---|---|---|---|
| 1 | P2 | With `PARTIAL_DAY_WEEK_ROWS` on during the dual write, a week row that HAS today's key but is older than the bundle (the week upsert failed after the bundle push) is read as is; the loader comment claimed the bundle is "never older than the week row" | yes: `bundleIds` keeps only users with no today row from the week read | BY DESIGN + DOC FIXED: the env turns on only with Landing C step 3, which removes the bundle push, so the week rows are then the one copy. The over-claim in the `weekRowRead` doc comment is reworded, and a PRECONDITION comment sits on the `PARTIAL_DAY_WEEK_ROWS` entry in `docs/ship_dark_pending_review.yaml`. `sync.md`, `supabase/functions/CLAUDE.md` and the registry row make no equivalence claim (grepped) |
| 2 | P2 | A failed week read reached the loader's outer catch, so every user lost the partial-day line although the bundle read would have worked | yes | FIXED: the week read has its own try/catch (`[partial-day] week-rows read failed: <name>; plan read for all`), then every user falls back to the plan read. Test "a failed week read falls back to the plan read for every user" + "a failed PLAN read still degrades to the empty map" |
| 3 | P2 | The launch plan-row pull stored `plan_row_pull_wm` even when `_applyCloudPlanAndWindow` declined the window writes under `planWindowPinnedByAdvance`, so the declined window was not re-evaluated on later launches | yes | FIXED: `_applyCloudPlanAndWindow` returns `settled` (false when the window was pinned at the decision or a write was skipped); the watermark advances only when settled. Test "B-pass 3: a launch while a phase advance pins the window keeps the plan watermark" (holds `withPhaseAdvanceLock` on a Completer) |

## Mutations (mine, cp/cmp-restored after each)
- F2: removed the inner try/catch around the week read: the fallback test reddened.
- F3: stored the watermark unconditionally: the B-pass 3 test reddened.
- F3: `settled = true` at the start: the B-pass 3 test reddened.
- F3 SURVIVOR: removing the `else if (reStart != null) settled = false` legs (the window is pinned between the
  decision and the write) leaves every test green. That race has no test seam (the pin flips inside one async
  gap); the legs are defence in depth behind the `pinnedAtDecision` check, which is killed above. Recorded, not
  claimed covered.
- The literals `localWindowPinned: planWindowPinnedByAdvance` and `reStart != null && !planWindowPinnedByAdvance`
  are kept unchanged because `test/contracts/plan_window_reanchor_test.dart` pins them.

## Checked clean (reviewer, re-read by me)
- Writer/reader: the columns of migration 192 match `_pushScheduleWeeks`, `_kSchedWeekColumns`,
  `_kPlanRowColumns`, `EXTRA_PAGED_READS` and the EF `user_workout_plan` select; keys-index, manifest and
  `SyncSkipIndex.clearAll` agree. Registry cites of the diffed files were remapped through difflib per commit.
- Exception swallow: the one new invoke validates both week-row keys and fails closed to the legacy restore;
  `_restoreScheduleWeeksReported` reports through `_reportSyncFailure` + `recordNonFatal(skipServerPost)`.
- Blast radius platform is right; no secrets; the new `unawaited` calls have their own sinks.
- Missing input: an ON reconcile with a plan row and no weeks merges nothing; `parseManifest` / `dateOfKey`
  reject dates that do not round-trip.
- Build-review closure ledger P2-1..P2-5: no disposition looked wrong.

## Tuning entry
- **2026-11-28** - blast-radius platform - 3 findings; 0 false_alarm; tuning: a fallback fix written for ONE
  stale shape (a week row missing today's key) invites its mirror (a week row that has today's key but is
  stale), and a new read added inside an enrichment loader's single try turns its failure into "feature off
  for everyone". Brief the reviewer with: for every new fallback, name the present-but-stale case and the
  read-failure case, and check that a watermark advances only when the apply it records actually wrote.
