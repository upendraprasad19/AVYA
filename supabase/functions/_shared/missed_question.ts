/**
 * First month 3e: the server's side of "What got in the way?" (docs/plans/2026-12-29-first-month-3e-question-messages.md).
 * `streak-guardian` asks the morning people at 20:00 about today, `morning-alert` everybody else the next morning about
 * yesterday, in the morning message itself. Whom, and once a week, is the database's rule (`missed_question_due`,
 * `missed_question_claim`); the week it takes is the one the app's card takes. Every failure means "not asked": nothing
 * here may stop or silence another message.
 */
import { fetchNotificationPrefsDetailed, isNotificationEnabled } from "./notification_prefs.ts";
import { fetchAllByIds } from "./paged_fetch.ts";
import { PARTIAL_DAY_FALLBACK_NAME, partialDayWorkoutName } from "./partial_day_count.ts";
import type { loadPartialDays } from "./partial_day_loader.ts";
import { loadPlannedToday } from "./planned_today.ts";
import { addDaysToKey, type loadScheduleDays } from "./schedule_rows.ts";
import type { loadDayVetoes } from "./schedule_vetoes.ts";
import { fetchSickToday } from "./sick_today.ts";
import type { PushScreen, sendPushNotificationDetailed } from "./send_notification.ts";

const PAGE = 1000;
const MAX_PAGES = 200;
/** Users asked at the same time. */
const AT_ONCE = 20;
const PUSH_TIMEOUT_MS = 10_000;
/** How long the evening's step may hold back the streak messages, and one page of the morning its messages. */
export const EVENING_DEADLINE_MS = 45_000;
export const MORNING_DEADLINE_MS = 15_000;

/** On, unless `DISABLE_MISSED_QUESTION` is exactly lowercase `"true"`. */
export function missedQuestionOn(killSwitch: string | undefined = Deno.env.get("DISABLE_MISSED_QUESTION")): boolean {
  return killSwitch !== "true";
}

export interface MissedQuestionDeps {
  loadScheduleDays: typeof loadScheduleDays;
  loadDayVetoes?: typeof loadDayVetoes;
  loadPartialDays: typeof loadPartialDays;
}

/** 20:00: true also for somebody who is training right now. */
export function eveningQuestion(workout: string): { title: string; message: string; screen: PushScreen } {
  return {
    title: `No ${workout === PARTIAL_DAY_FALLBACK_NAME ? "workout" : workout} yet today`,
    message: "What got in the way? Tap and tell me. We'll find it a place.",
    screen: "/home",
  };
}

/** The end of the morning message. */
export function morningQuestion(workout: string): string {
  const name = workout === PARTIAL_DAY_FALLBACK_NAME ? "Your workout" : workout;
  return `${name} didn't happen yesterday. What got in the way? Tap and tell me.`;
}

/**
 * The workout's name of everybody to ask about [day]: due by the database, the day planned and not logged at all, and
 * workout reminders on. Throws on any failed read, with its name.
 */
export async function missedOn(
  // deno-lint-ignore no-explicit-any
  supabase: any,
  deps: MissedQuestionDeps,
  ask: { day: string; evening: boolean; users: string[] | null },
): Promise<Map<string, string>> {
  const { day, evening } = ask;
  const due: string[] = [];
  for (let page = 0;; page++) {
    if (page === MAX_PAGES) throw new Error("due_too_many_pages");
    // oi79-ok: paged by the last id until an empty page
    const { data, error } = await supabase.rpc("missed_question_due", {
      p_day: day,
      p_evening: evening,
      p_users: ask.users,
      p_after: due.at(-1) ?? null,
      p_limit: PAGE,
    });
    if (error || !Array.isArray(data)) throw new Error("due_read_failed");
    if (data.length === 0) break;
    due.push(...data.map((r: { user_id: string }) => r.user_id));
  }
  const planned = await loadPlannedToday(supabase, due, day, deps, "missed-question");
  if (planned.scheduleFailed || planned.vetoAllFailed) throw new Error("schedule_read_failed");
  const ids = [...planned.rows.keys()];
  if (ids.length === 0) return new Map();
  const logged = new Set(
    (await fetchAllByIds<Record<string, unknown>>(
      (chunk) => supabase.from("workout_logs").select("user_id").in("user_id", chunk).eq("date", day),
      ids,
      { orderBy: "id", label: "missed-question logs" },
    )).map((r) => r.user_id as string),
  );
  // Yesterday is asked about this morning: not of somebody who fell sick since (an evening's day is today, muted above).
  const sick = evening ? new Set() : await fetchSickToday(supabase, ids, addDaysToKey(day, 1));
  const open = ids.filter((id) => !logged.has(id) && !sick.has(id));
  const { prefs, degraded } = await fetchNotificationPrefsDetailed(supabase, open);
  if (degraded) throw new Error("prefs_read_failed");
  // A day that was begun did happen: the evening's "2 exercises left" says it better.
  const begun = await deps.loadPartialDays(supabase, open, day);
  return new Map(
    open.filter((id) => !begun.has(id) && isNotificationEnabled(prefs, id, "workout_reminders"))
      .map((id) => [id, partialDayWorkoutName({ workout_name: planned.rows.get(id)!.workout_name })]),
  );
}

/** Takes the week for this day, right before the message. Only `true` may ask; null = not known. */
export async function claimMissed(
  // deno-lint-ignore no-explicit-any
  supabase: any,
  userId: string,
  day: string,
  dryRun: boolean,
): Promise<boolean | null> {
  return await oneValue(supabase, "missed_question_claim", { p_user: userId, p_day: day, p_dry: dryRun });
}

/** After a message that surely did not go. */
export async function releaseMissed(
  // deno-lint-ignore no-explicit-any
  supabase: any,
  userId: string,
  day: string,
): Promise<void> {
  await oneValue(supabase, "missed_question_release", { p_user: userId, p_day: day });
}

// deno-lint-ignore no-explicit-any
async function oneValue(supabase: any, name: string, args: Record<string, unknown>): Promise<boolean | null> {
  try {
    // oi79-ok: returns one value, not rows
    const { data, error } = await supabase.rpc(name, args);
    if (!error && typeof data === "boolean") return data;
    console.error(`[missed-question] ${name} failed: ${error?.code || "no_code"}`);
  } catch (e) {
    console.error(`[missed-question] ${name} failed: ${e instanceof Error ? e.name : "unknown"}`);
  }
  return null;
}

/** [work]'s value, or null when it throws or takes longer than [ms]; `onProblem` gets the reason. */
export async function within<T>(ms: number, work: Promise<T>, onProblem: (name: string) => void): Promise<T | null> {
  let timer: ReturnType<typeof setTimeout> | undefined;
  try {
    return await Promise.race([
      work,
      new Promise<never>((_, reject) => timer = setTimeout(() => reject(new Error("deadline")), ms)),
    ]);
  } catch (e) {
    const name = e instanceof Error && /^[a-z_]+$/.test(e.message) ? e.message : "failed";
    console.error(`[missed-question] ${name}`);
    onProblem(`missed_question_${name}`);
    return null;
  } finally {
    clearTimeout(timer);
  }
}

export interface EveningRun {
  /** Asked, or perhaps asked: no other evening message. */
  told: Set<string>;
  sent: number;
  /** Names for the cron row; any of them ends it `failed`. */
  problems: string[];
}

/** The 20:00 step, without who is in `not`. Never throws, and comes back when its time is up. */
export async function askThisEvening(
  // deno-lint-ignore no-explicit-any
  supabase: any,
  deps: MissedQuestionDeps & { sendDetailed: typeof sendPushNotificationDetailed; eveningDeadlineMs?: number },
  ask: { todayIST: string; dryRun: boolean; not?: ReadonlySet<string> },
): Promise<EveningRun> {
  const run: EveningRun = { told: new Set(), sent: 0, problems: [] };
  const { todayIST: day, dryRun } = ask;
  let up = false, claims = 0, claimErrors = 0, pushed = 0, refused = 0;
  const askOne = async (userId: string, workout: string) => {
    claims++;
    const claim = await claimMissed(supabase, userId, day, dryRun);
    if (claim === null) {
      // Perhaps written, and surely not told.
      claimErrors++;
      if (!dryRun) await releaseMissed(supabase, userId, day);
      return;
    }
    // Nobody is told once the streak messages are on their way.
    if (claim && up) return dryRun ? undefined : await releaseMissed(supabase, userId, day);
    if (!claim) return;
    run.told.add(userId);
    if (dryRun) return;
    pushed++;
    const result = await deps.sendDetailed({ userId, ...eveningQuestion(workout), timeoutMs: PUSH_TIMEOUT_MS });
    if (result === "sent") run.sent++;
    if (result === "refused") {
      refused++;
      run.told.delete(userId);
      await releaseMissed(supabase, userId, day);
    }
  };
  const step = async () => {
    const users = [...await missedOn(supabase, deps, { day, evening: true, users: null })]
      .filter(([id]) => !ask.not?.has(id));
    for (let i = 0; i < users.length && !up; i += AT_ONCE) {
      await Promise.allSettled(users.slice(i, i + AT_ONCE).map(([id, workout]) => askOne(id, workout)));
    }
  };
  await within(deps.eveningDeadlineMs ?? EVENING_DEADLINE_MS, step(), (p) => run.problems.push(p));
  up = true;
  if (claims > 0 && claimErrors === claims) run.problems.push("missed_question_claims_failed");
  if (pushed > 0 && refused === pushed) run.problems.push("missed_question_pushes_refused");
  return run;
}

/** Who was asked about [day] by a message today: no second message this evening. A failed read = nobody. */
export async function askedAbout(
  // deno-lint-ignore no-explicit-any
  supabase: any,
  userIds: string[],
  day: string,
): Promise<Set<string>> {
  try {
    const rows = await fetchAllByIds<Record<string, unknown>>(
      (chunk) =>
        supabase.from("missed_workout_questions").select("user_id, told_at").in("user_id", chunk).eq("missed_on", day),
      userIds,
      { orderBy: "user_id", label: "missed-question asked" },
    );
    return new Set(rows.filter((r) => r.told_at).map((r) => r.user_id as string));
  } catch (e) {
    console.error(`[missed-question] asked read failed: ${e instanceof Error ? e.name : "unknown"}`);
    return new Set();
  }
}
