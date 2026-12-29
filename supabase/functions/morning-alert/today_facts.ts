/**
 * What the morning push may say about TODAY, read from the app's own rows with the app's own rules (OI-538 Landing 4c,
 * plan docs/plans/2026-12-01-coach-parity-l4.md 4c "morning-alert", defect C3: it used to read YESTERDAY's snapshot
 * as today, and fell back to `streakWeeks * 7` and a cached week line).
 *
 *   - today: the week strip's day (`_shared/strip_day.ts`) from the week rows (`_shared/schedule_rows.ts`, migration
 *     196), with 4a's vetoes (`_shared/schedule_vetoes.ts`: a `scheduled_workouts` status that is not planned, a
 *     deleted template): a planned day is named from its row, a rest day says so, anything else says nothing. A
 *     failed read says nothing (the snapshot's `today_workout_name` is never a fallback).
 *   - streakDays: `user_progress.current_streak_days`, only when `streakIsCurrent` proves it is the walk's value
 *     today (`_shared/streak_fresh.ts`, the 8 pm push's guard); otherwise null (no streak line, no milestone).
 *   - yesterdayOnTarget: yesterday judged as Nutrition History judges it (`_shared/on_target.ts`), against the target
 *     in force that day; only `onTarget` is true. A failed read is false.
 *
 * Every read is batched for a page of users and wrapped (`safely`), so none throws; each failure is reported, and only
 * makes the message say less. The rules applied after the reads (`stripDayStatusOf`, `streakIsCurrent`,
 * `nutritionWindow`) are pure and type-guard every field they read.
 */
import { fetchAllByIds } from "../_shared/paged_fetch.ts";
import { NSLOT_MEAL_TYPES, nutritionWindow } from "../_shared/on_target.ts";
import { partialDayWorkoutName } from "../_shared/partial_day_count.ts";
import {
  addDaysToKey,
  type loadScheduleRequests,
  SCHEDULE_ROWS_MAX_USERS,
  type ScheduleRequest,
} from "../_shared/schedule_rows.ts";
import {
  completedInCloud,
  isGhostDay,
  type loadDayVetoes,
  vetoedByCloudStatus,
} from "../_shared/schedule_vetoes.ts";
import { STREAK_FRESH_MAX_SPAN_DAYS, streakIsCurrent } from "../_shared/streak_fresh.ts";
import { isMutedDay, stripDayStatusOf } from "../_shared/strip_day.ts";

export type TodayLine = { kind: "workout"; name: string } | { kind: "rest" } | null;

export interface MorningFacts {
  today: TodayLine;
  streakDays: number | null;
  yesterdayOnTarget: boolean;
}

export const NO_FACTS: MorningFacts = { today: null, streakDays: null, yesterdayOnTarget: false };

export interface MorningFactsResult {
  facts: Map<string, MorningFacts>;
  progressFailed: boolean;
  scheduleFailed: boolean;
  vetoFailedUsers: number;
  nutritionFailed: boolean;
}

export interface MorningFactsDeps {
  loadScheduleRequests: typeof loadScheduleRequests;
  loadDayVetoes: typeof loadDayVetoes;
}

const DATE_KEY = /^\d{4}-\d{2}-\d{2}$/;

function lastWorkoutKey(v: unknown): string | null {
  if (typeof v !== "string") return null;
  const k = v.slice(0, 10);
  return DATE_KEY.test(k) ? k : null;
}

async function safely<T>(label: string, f: () => Promise<T>): Promise<T | null> {
  try {
    return await f();
  } catch (e) {
    console.error(`[morning-alert] ${label} read failed: ${e instanceof Error ? e.name : "unknown"}`);
    return null;
  }
}

export async function loadMorningFacts(
  // deno-lint-ignore no-explicit-any
  supabase: any,
  userIds: string[],
  todayIST: string,
  yesterdayIST: string,
  deps: MorningFactsDeps,
): Promise<MorningFactsResult> {
  const ids = [...new Set(userIds.filter((u) => typeof u === "string" && u.length > 0))];
  const facts = new Map<string, MorningFacts>();
  for (const u of ids) facts.set(u, { ...NO_FACTS });
  const out: MorningFactsResult = {
    facts,
    progressFailed: false,
    scheduleFailed: false,
    vetoFailedUsers: 0,
    nutritionFailed: false,
  };
  if (ids.length === 0) return out;

  // 1. The stored streak and the last workout day.
  const progress = await safely("progress", () =>
    fetchAllByIds<Record<string, unknown>>(
      (c) => supabase.from("user_progress").select("id, user_id, current_streak_days, last_workout_date").in("user_id", c),
      ids,
      { orderBy: "id", label: "morning-alert progress" },
    ));
  out.progressFailed = progress === null;
  const lastByUser = new Map<string, string>();
  const streakByUser = new Map<string, number>();
  const floorKey = addDaysToKey(todayIST, -STREAK_FRESH_MAX_SPAN_DAYS);
  for (const r of progress ?? []) {
    if (typeof r.user_id !== "string") continue;
    const last = lastWorkoutKey(r.last_workout_date);
    if (last !== null && last >= floorKey && last <= todayIST) lastByUser.set(r.user_id, last);
    const s = r.current_streak_days;
    if (typeof s === "number" && Number.isInteger(s) && s > 0) streakByUser.set(r.user_id, s);
  }

  // 2. The week rows from each user's last workout day (or today) through today, in 100-user chunks sorted by that
  //    start, each chunk read from its own earliest date (as the 8 pm push reads them).
  const starts = ids.map((u) => ({ u, from: lastByUser.get(u) ?? todayIST }))
    .sort((a, b) => (a.from < b.from ? -1 : a.from > b.from ? 1 : 0));
  const requests: ScheduleRequest[] = [];
  for (let i = 0; i < starts.length; i += SCHEDULE_ROWS_MAX_USERS) {
    const chunk = starts.slice(i, i + SCHEDULE_ROWS_MAX_USERS);
    requests.push({ userIds: chunk.map((x) => x.u), fromIST: chunk[0].from, toIST: todayIST });
  }
  const schedule = (await safely("schedule", () => deps.loadScheduleRequests(supabase, requests))) ??
    { days: new Map(), failed: true };
  out.scheduleFailed = schedule.failed;

  if (!schedule.failed) {
    // 3. The vetoes for today and the last workout day (a day completed on the phone, a deleted template).
    //    A throw is a failed veto read for every user (the loader catches per chunk; this is the backstop).
    const vetoes = await safely("vetoes", () =>
      deps.loadDayVetoes(
        supabase,
        ids.map((u) => ({
          userId: u,
          dates: lastByUser.has(u) ? [todayIST, lastByUser.get(u)!] : [todayIST],
          templateIds: [schedule.days.get(u)?.get(todayIST)?.template_id ?? null],
        })),
        { label: "morning-alert" },
      ));
    out.vetoFailedUsers = vetoes === null ? ids.length : vetoes.failedUsers.size;
    for (const u of ids) {
      if (vetoes === null || vetoes.failedUsers.has(u)) continue;
      const days = schedule.days.get(u);
      const row = days?.get(todayIST);
      const f = facts.get(u)!;
      const status = stripDayStatusOf(row, todayIST, todayIST);
      if (isMutedDay(row)) {
        // First month 3b: nothing is said about a sick day.
      } else if (status === "planned" && !vetoedByCloudStatus(vetoes, u, todayIST) && !isGhostDay(vetoes, u, row)) {
        f.today = { kind: "workout", name: partialDayWorkoutName({ workout_name: row?.workout_name }) };
      } else if (status === "rest") {
        f.today = { kind: "rest" };
      }
      const last = lastByUser.get(u);
      const stored = streakByUser.get(u);
      if (
        last !== undefined && stored !== undefined &&
        streakIsCurrent(last, todayIST, days ?? null, { lastDayCompletedInCloud: completedInCloud(vetoes, u, last) })
      ) {
        f.streakDays = stored;
      }
    }
  }

  // 4. Yesterday's nutrition, judged against the target in force that day.
  const [logs, profiles] = await Promise.all([
    safely("nutrition", () =>
      fetchAllByIds<Record<string, unknown>>(
        (c) =>
          supabase.from("nutrition_logs")
            .select("id, user_id, date, rev, meal_type, entries, total_calories, total_protein, total_carbs, total_fat, total_fiber")
            // The four slots the restore admits only (hermes 4c HA F3).
            .in("user_id", c).eq("date", yesterdayIST).in("meal_type", [...NSLOT_MEAL_TYPES]),
        ids,
        { orderBy: "id", label: "morning-alert nutrition" },
      )),
    safely("targets", () =>
      fetchAllByIds<Record<string, unknown>>(
        (c) => supabase.from("user_profile").select("user_id, target_history").in("user_id", c),
        ids,
        { orderBy: "user_id", label: "morning-alert targets" },
      )),
  ]);
  out.nutritionFailed = logs === null || profiles === null;
  if (!out.nutritionFailed) {
    const logsByUser = new Map<string, Record<string, unknown>[]>();
    for (const r of logs!) {
      if (typeof r.user_id !== "string") continue;
      (logsByUser.get(r.user_id) ?? logsByUser.set(r.user_id, []).get(r.user_id)!).push(r);
    }
    const historyByUser = new Map<string, unknown>();
    for (const p of profiles!) if (typeof p.user_id === "string") historyByUser.set(p.user_id, p.target_history);
    for (const u of ids) {
      const rows = logsByUser.get(u);
      if (!rows) continue;
      const win = nutritionWindow(rows, historyByUser.get(u) ?? null, false, yesterdayIST, yesterdayIST, todayIST);
      facts.get(u)!.yesterdayOnTarget = win.judged?.[0]?.status === "onTarget";
    }
  }
  return out;
}
