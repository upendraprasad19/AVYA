/**
 * First month 5: the free user's Sunday recap message (docs/plans/2026-12-29-first-month-5-sunday-recap.md). PRO users
 * have their Sunday Brief. `weekly-recap-ready` sends it at 20:00 IST; it is the one message of that evening.
 * `streak-guardian`, at the same minute, asks `freeRecapTonight` whom it is for; `workout-window-closing`, at 21:00, asks
 * `recapSentTo` who really had it, so nobody loses that nudge to a recap that did not go. No model.
 */
import { type CloudDay, classifyScheduleDay, daysToAsk, overlayVetoes } from "./adherence.ts";
import { countLabel } from "./count_label.ts";
import { fetchNotificationPrefsDetailed, isNotificationEnabled } from "./notification_prefs.ts";
import { mealEntriesOfCloudRows, nutritionDays } from "./on_target.ts";
import { fetchAllByIds, fetchAllPages } from "./paged_fetch.ts";
import { addDaysToKey, loadScheduleDays, type ScheduleDayRow } from "./schedule_rows.ts";
import { cloudRowsOf, loadDayVetoes } from "./schedule_vetoes.ts";
import type { PushScreen, sendPushNotification } from "./send_notification.ts";
import { fetchSickTodayOrThrow } from "./sick_today.ts";
import { isMutedDay, rowAsShown } from "./strip_day.ts";
import { fetchProUserIdsOrThrow } from "./subscription.ts";
import { within } from "./missed_question.ts";

const AT_ONCE = 20;
/** Somebody who has not opened the app for longer is `re-engagement`'s. */
const ACTIVE_DAYS = 14;
/** How long `streak-guardian` waits to hear whom to leave out. */
const TONIGHT_DEADLINE_MS = 30_000;

/** On, unless `DISABLE_FREE_RECAP` is exactly lowercase `"true"`. */
export function freeRecapOn(killSwitch: string | undefined = Deno.env.get("DISABLE_FREE_RECAP")): boolean {
  return killSwitch !== "true";
}

export interface RecapDeps {
  loadScheduleDays?: typeof loadScheduleDays;
  loadDayVetoes?: typeof loadDayVetoes;
}

export interface RecapWeek {
  name: string | null;
  workouts: number;
  /** Days with food logged, today's included. */
  meals: number;
}

export function isSunday(dayIST: string): boolean {
  return new Date(`${dayIST}T00:00:00Z`).getUTCDay() === 0;
}

/**
 * The workouts of the week the app's strip draws done, and all it draws as a workout, today's open one included. A sick
 * day that was not trained on asks for nothing, streak protected or not.
 */
export function weekCounts(
  rows: ReadonlyMap<string, ScheduleDayRow> | undefined,
  mondayIST: string,
  todayIST: string,
  cloud: ReadonlyMap<string, CloudDay>,
): { done: number; due: number } {
  let done = 0, due = 0;
  for (let d = mondayIST; d <= todayIST; d = addDaysToKey(d, 1)) {
    const shown = rowAsShown(overlayVetoes(rows?.get(d), d, cloud.get(d)), d);
    const kind = classifyScheduleDay(shown);
    if (kind !== "excluded" && (kind === "completed" || !isMutedDay(shown))) due++;
    if (kind === "completed") done++;
  }
  return { done, due };
}

export function recapText(week: RecapWeek): { title: string; message: string; screen: PushScreen } {
  const name = week.name ? `, ${week.name}` : "";
  const meals = week.meals > 0 ? ` and ${countLabel(week.meals, "day")} of meals` : "";
  return {
    title: "Your week",
    message: week.workouts > 0
      ? `${countLabel(week.workouts, "workout")}${meals}${name}. See your week.`
      : `Your plan is still here${name}. One workout restarts it.`,
    screen: "/profile/recap",
  };
}

/**
 * Whom the recap goes to on the Sunday `todayIST`, with their week: free, on an app that has the screen
 * (`user_day_cards` has rows from build 55 on), active in the last 14 days, `weekly_recap` on, no sick day today, and a
 * workout due this week. Throws on a failed read.
 */
export async function freeRecapWeeks(
  // deno-lint-ignore no-explicit-any
  supabase: any,
  deps: RecapDeps,
  todayIST: string,
): Promise<Map<string, RecapWeek>> {
  const out = new Map<string, RecapWeek>();
  const monday = addDaysToKey(todayIST, -6);
  const since = new Date(Date.parse(`${addDaysToKey(todayIST, -ACTIVE_DAYS)}T00:00:00+05:30`)).toISOString();
  const active = await fetchAllPages<{ id: string; full_name: string | null }>(
    () => supabase.from("users").select("id, full_name").gte("last_active_at", since),
    { orderBy: "id", label: "free-recap users" },
  );
  const pro = await fetchProUserIdsOrThrow(supabase);
  const names = new Map(active.filter((u) => !pro.has(u.id)).map((u) => [u.id, u.full_name]));
  const cards = await fetchAllByIds<{ user_id: string }>(
    (chunk) => supabase.from("user_day_cards").select("user_id").in("user_id", chunk),
    [...names.keys()],
    { orderBy: "user_id", label: "free-recap app" },
  );
  let ids = cards.map((c) => c.user_id);
  if (ids.length === 0) return out;
  const { prefs, degraded } = await fetchNotificationPrefsDetailed(supabase, ids);
  if (degraded) throw new Error("prefs_read_failed");
  const sick = await fetchSickTodayOrThrow(supabase, ids, todayIST);
  ids = ids.filter((id) => !sick.has(id) && isNotificationEnabled(prefs, id, "weekly_recap"));

  const schedule = await (deps.loadScheduleDays ?? loadScheduleDays)(supabase, ids, monday, todayIST);
  if (schedule.failed) throw new Error("schedule_read_failed");
  const asks = ids.map((userId) => ({ userId, dates: daysToAsk(schedule.days.get(userId), monday, todayIST) }));
  const vetoes = await (deps.loadDayVetoes ?? loadDayVetoes)(supabase, asks, {
    label: "free-recap",
    withCompletedAt: true,
  });
  if (ids.length > 0 && ids.every((id) => vetoes.failedUsers.has(id))) throw new Error("veto_read_failed");
  const done = new Map<string, number>();
  for (const { userId, dates } of asks) {
    if (vetoes.failedUsers.has(userId)) continue;
    const cloud = new Map(dates.flatMap((d) => {
      const c = cloudRowsOf(vetoes, userId, d);
      return c ? [[d, c] as const] : [];
    }));
    const week = weekCounts(schedule.days.get(userId), monday, todayIST, cloud);
    if (week.due > 0) done.set(userId, week.done);
  }

  const food = new Map<string, unknown[]>();
  const logs = await fetchAllByIds<Record<string, unknown>>(
    (chunk) =>
      supabase.from("nutrition_logs")
        .select("id, user_id, date, rev, meal_type, entries, total_calories, total_protein, total_carbs, total_fat, total_fiber")
        .in("user_id", chunk).gte("date", monday).lte("date", todayIST),
    [...done.keys()],
    { orderBy: "id", label: "free-recap food" },
  );
  for (const r of logs) food.set(r.user_id as string, [...(food.get(r.user_id as string) ?? []), r]);
  for (const [id, workouts] of done) {
    out.set(id, {
      name: (names.get(id) ?? "").trim().split(/\s+/)[0] || null,
      workouts,
      meals: nutritionDays(mealEntriesOfCloudRows(food.get(id) ?? []), monday, todayIST).filter((d) => d.logged).length,
    });
  }
  return out;
}

/** For `streak-guardian`: whom the recap is for. A failed read leaves nobody out. */
export async function freeRecapTonight(
  // deno-lint-ignore no-explicit-any
  supabase: any,
  todayIST: string,
  deps: RecapDeps = {},
): Promise<Set<string>> {
  if (!isSunday(todayIST) || !freeRecapOn()) return new Set();
  const weeks = await within(TONIGHT_DEADLINE_MS, freeRecapWeeks(supabase, deps, todayIST), () => {});
  return new Set(weeks?.keys() ?? []);
}

/**
 * Who had the recap on `todayIST`: a row of kind `recap` in `workout_reminder_sends` (migration 236), which also makes
 * `workout_reminder_claim` refuse a reminder later that evening. Throws on a failed read.
 */
// deno-lint-ignore no-explicit-any
export async function recapSentTo(supabase: any, userIds: string[], todayIST: string): Promise<Set<string>> {
  const rows = await fetchAllByIds<{ user_id: string }>(
    (chunk) =>
      supabase.from("workout_reminder_sends").select("user_id").in("user_id", chunk)
        .eq("sent_day", todayIST).eq("kind", "recap"),
    userIds,
    { orderBy: "user_id", label: "free-recap sent" },
  );
  return new Set(rows.map((r) => r.user_id));
}

export interface RecapRun {
  due: number;
  sent: number;
  errors: number;
  /** A name for the cron row; it ends the run `failed`. */
  problem?: string;
}

/** The message itself. Never throws: the PRO messages do not depend on it. */
export async function sendFreeRecaps(
  // deno-lint-ignore no-explicit-any
  supabase: any,
  deps: RecapDeps & { sendPushNotification: typeof sendPushNotification },
  run: { todayIST: string; dryRun: boolean },
): Promise<RecapRun> {
  const out: RecapRun = { due: 0, sent: 0, errors: 0 };
  if (!freeRecapOn() || !isSunday(run.todayIST)) return out;
  try {
    const all = await freeRecapWeeks(supabase, deps, run.todayIST);
    const had = await recapSentTo(supabase, [...all.keys()], run.todayIST);
    const weeks = [...all].filter(([id]) => !had.has(id));
    out.due = weeks.length;
    if (run.dryRun) return out;
    const sendOne = async ([userId, week]: [string, RecapWeek]) => {
      if (!await deps.sendPushNotification({ userId, ...recapText(week) })) {
        out.errors++;
        return;
      }
      out.sent++;
      const { error } = await supabase.from("workout_reminder_sends").upsert(
        { user_id: userId, sent_day: run.todayIST, kind: "recap", claimed_at: new Date().toISOString() },
        { onConflict: "user_id" },
      );
      if (error) out.problem = "free_recap_mark_failed";
    };
    for (let i = 0; i < weeks.length; i += AT_ONCE) {
      const results = await Promise.allSettled(weeks.slice(i, i + AT_ONCE).map(sendOne));
      out.errors += results.filter((r) => r.status === "rejected").length;
    }
    if (out.errors > 0 && out.sent === 0) out.problem = "free_recap_pushes_failed";
  } catch (e) {
    const name = e instanceof Error && /^[a-z_]+$/.test(e.message) ? e.message : "read_failed";
    console.error(`[free-recap] ${name}`);
    out.problem = `free_recap_${name}`;
  }
  return out;
}
