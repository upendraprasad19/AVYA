// OI-538 Landing 4e-i-a B-pass (seat B finding 1): what a body asks of a pr-detection run, and that a week-wide dry
// run reaches a PR the hourly run does not (the recency days flow through `celebratablePrsInWindow`).

import { assertEquals } from "https://deno.land/std@0.224.0/testing/asserts.ts";
import { parseCronRunBody } from "../_shared/cron_run_body.ts";
import { buildDayMap } from "../_shared/exercise_day.ts";
import { workoutLogIdForDate } from "../_shared/uuid_v5.ts";
import { celebratablePrsInWindow } from "./live_pr_filter.ts";
import { RUN_MODES, runModeOf } from "./run_mode.ts";

const of = (text: string) => runModeOf(parseCronRunBody(text, { modes: RUN_MODES }));

Deno.test("the cron body and an hourly dry run read the tick's hour and IST yesterday/today", () => {
  for (const [text, dryRun] of [["", false], ["{}", false], ['{"dry_run": false}', false], ['{"dry_run": true}', true]] as const) {
    assertEquals(of(text), { refused: null, dryRun, week: false, recentDays: 2, windowHours: null }, text);
  }
  assertEquals(of('{"mode": "hour"}'), { refused: null, dryRun: false, week: false, recentDays: 2, windowHours: null });
});

Deno.test("a week dry run reads 168 hours and 8 IST days", () => {
  assertEquals(of('{"dry_run": true, "mode": "week"}'), { refused: null, dryRun: true, week: true, recentDays: 8, windowHours: 168 });
});

Deno.test("a week REAL run is refused (it would announce old PRs again); so is a bad body", () => {
  assertEquals(of('{"mode": "week"}'), { refused: "mode week is a dry run only" });
  assertEquals(of('{"mode": "week", "dry_run": false}'), { refused: "mode week is a dry run only" });
  assertEquals(of('{"mode": "day"}').refused !== null, true);
  assertEquals(of('{"dry_run": "true"}').refused !== null, true);
});

Deno.test("the run's recency days reach the filter: a PR 6 IST days old is in a week dry run, not in the hour run", async () => {
  const now = new Date("2026-12-02T12:00:00+05:30");
  const dayMap = await buildDayMap(now);
  const at = "2026-11-26T10:00:00+05:30";
  const row = {
    id: 1, user_id: "u1", workout_log_id: await workoutLogIdForDate("2026-11-26"), exercise_id: "Push Up",
    set_number: 2, is_pr: true, completed_at: at, deleted_at: null,
  };
  const since = new Date(Date.parse("2026-12-02T12:00:00+05:30") - 168 * 3_600_000).toISOString();
  const until = "2026-12-02T12:00:00+05:30";
  const pick = (body: string) => {
    const r = of(body);
    if (r.refused !== null) throw new Error(r.refused);
    return celebratablePrsInWindow([row], dayMap, now, since, until, r.recentDays).length;
  };
  assertEquals(pick('{"dry_run": true, "mode": "week"}'), 1);
  assertEquals(pick('{"dry_run": true}'), 0);
});
