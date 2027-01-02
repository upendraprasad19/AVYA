// pr-detection/run_mode.ts — OI-538 Landing 4e-i-a B-pass (seat B finding 1, diagnose 4e1a7c).
//
// What a request body asks of one run, as a pure rule the tests can reach: the hourly real run (`{}` / empty, the cron
// body), its dry run (`{"dry_run": true}`), and a dry run over the last week (`{"dry_run": true, "mode": "week"}`:
// 168 hours of rows, PRs on the last 8 IST days) that values and lists what WOULD be sent. A week-wide REAL run is
// refused (it would announce old PRs again), as is any body `readCronRunBody` refuses.

import type { CronRunBody } from "../_shared/cron_run_body.ts";

export const RUN_MODES = ["hour", "week"] as const;
export const WEEK_HOURS = 168;
export const WEEK_RECENT_DAYS = 8;
/** IST yesterday and today: `recentLivePrs`' default. */
export const HOUR_RECENT_DAYS = 2;

export type RunMode =
  | { refused: string }
  | { refused: null; dryRun: boolean; week: boolean; recentDays: number; windowHours: number | null };

/** The run a body asks for; `refused` names why a body is refused (a log line: key names only, never values). */
export function runModeOf(body: CronRunBody): RunMode {
  if (!body.ok) return { refused: `bad body keys=${body.keys}` };
  const week = body.mode === "week";
  if (week && !body.dryRun) return { refused: "mode week is a dry run only" };
  return {
    refused: null,
    dryRun: body.dryRun,
    week,
    recentDays: week ? WEEK_RECENT_DAYS : HOUR_RECENT_DAYS,
    // null = the tick-aligned hour (`window.ts`).
    windowHours: week ? WEEK_HOURS : null,
  };
}
