/**
 * Whose day today is `planned` on the app's week strip, with 4a's vetoes (OI-538 Landing 4a, diagnose 85e99f): the one
 * server answer to "is there still a workout to do today", for both workout reminders. A sick day has none. A day logged under
 * `workout_logs` is the caller's own question.
 */
import type { loadScheduleDays, ScheduleDayRow } from "./schedule_rows.ts";
import { isGhostDay, loadDayVetoes, vetoedByCloudStatus } from "./schedule_vetoes.ts";
import { isMutedDay, stripDayStatusOf } from "./strip_day.ts";

export interface PlannedToday {
  /** Today's row of every user whose day is planned and not vetoed. */
  rows: Map<string, ScheduleDayRow>;
  /** Schedule rows read, planned or not. */
  rowsRead: number;
  /** The schedule read failed: nobody is planned. */
  scheduleFailed: boolean;
  /** Users whose veto read failed (they are not in `rows`), and whether that is every planned one. */
  vetoFailed: number;
  vetoAllFailed: boolean;
}

export const NOT_READ: PlannedToday = {
  rows: new Map(),
  rowsRead: 0,
  scheduleFailed: true,
  vetoFailed: 0,
  vetoAllFailed: false,
};

export async function loadPlannedToday(
  // deno-lint-ignore no-explicit-any
  supabase: any,
  userIds: string[],
  todayIST: string,
  deps: { loadScheduleDays: typeof loadScheduleDays; loadDayVetoes?: typeof loadDayVetoes },
  label: string,
): Promise<PlannedToday> {
  const rows = new Map<string, ScheduleDayRow>();
  if (userIds.length === 0) return { ...NOT_READ, rows, scheduleFailed: false };
  const schedule = await deps.loadScheduleDays(supabase, userIds, todayIST, todayIST);
  let rowsRead = 0;
  for (const m of schedule.days.values()) rowsRead += m.size;
  if (schedule.failed) return { ...NOT_READ, rows, rowsRead };
  const stripPlanned = new Map<string, ScheduleDayRow>();
  for (const [uid, days] of schedule.days) {
    const row = days.get(todayIST);
    if (row && !isMutedDay(row) && stripDayStatusOf(row, todayIST, todayIST) === "planned") stripPlanned.set(uid, row);
  }
  // H-2: today's `scheduled_workouts` status and the deleted templates (pushed at once; the week row lags).
  const vetoes = await (deps.loadDayVetoes ?? loadDayVetoes)(
    supabase,
    [...stripPlanned].map(([userId, row]) => ({ userId, dates: [todayIST], templateIds: [row.template_id] })),
    { label },
  );
  for (const [uid, row] of stripPlanned) {
    if (vetoes.failedUsers.has(uid)) continue;
    if (vetoedByCloudStatus(vetoes, uid, todayIST) || isGhostDay(vetoes, uid, row)) continue;
    rows.set(uid, row);
  }
  const vetoFailed = vetoes.failedUsers.size;
  return {
    rows,
    rowsRead,
    scheduleFailed: false,
    vetoFailed,
    vetoAllFailed: stripPlanned.size > 0 && vetoFailed === stripPlanned.size,
  };
}
