/**
 * First month 2a-2: whoever trains so early that no reminder fits before the morning message gets ONE early message
 * that carries both, in place of the morning message. Plan: docs/plans/2026-12-29-first-month-2a2-early-message.md.
 *
 * Runs in deliver mode before the morning messages, which then leave out everybody who was told. Nothing here may stop
 * them: every failure means "no early message", and the step has a deadline. Who and when is the database's rule
 * (`workout_reminder_open`, kind `morning`), asked by the pick and again by the claim right before each push.
 */
import type { SupabaseClient } from "https://esm.sh/@supabase/supabase-js@2.39.3";
import { fetchCoachMemory } from "../_shared/coach_memory.ts";
import { fetchNotificationPrefsDetailed, isNotificationEnabled } from "../_shared/notification_prefs.ts";
import { fetchAllByIds } from "../_shared/paged_fetch.ts";
import { PARTIAL_DAY_FALLBACK_NAME, type PartialDayInfo, partialDayWorkoutName } from "../_shared/partial_day_count.ts";
import type { loadPartialDays } from "../_shared/partial_day_loader.ts";
import { loadPlannedToday } from "../_shared/planned_today.ts";
import { sanitizeIdentifier } from "../_shared/sanitize_for_prompt.ts";
import type { loadScheduleDays } from "../_shared/schedule_rows.ts";
import type { loadDayVetoes } from "../_shared/schedule_vetoes.ts";
import type { PushScreen, sendPushNotificationDetailed } from "../_shared/send_notification.ts";
import { claimReminder, clock12, partialDayLine, pickDue, releaseReminder } from "../_shared/workout_reminder.ts";
import { MONDAY_REMINDER_TEXT } from "./monday_reminder.ts";

/** Users told at the same time. */
const AT_ONCE = 20;
/** How long the whole step may hold back the morning messages. */
export const EARLY_DEADLINE_MS = 45_000;
/** How long one push may wait for its answer. */
const PUSH_TIMEOUT_MS = 10_000;
/** How long one read of the claims may take. */
export const SKIP_READ_TIMEOUT_MS = 5_000;

export interface EarlyWorkoutDeps {
  loadScheduleDays: typeof loadScheduleDays;
  loadDayVetoes: typeof loadDayVetoes;
  loadPartialDays: typeof loadPartialDays;
  sendDetailed: typeof sendPushNotificationDetailed;
  /** Tests only; absent = the constants above. */
  earlyDeadlineMs?: number;
  skipReadTimeoutMs?: number;
}

/** What the step did, still filled in by a claim that lands after the deadline. */
export interface EarlyRun {
  /** Told, or perhaps told: no morning message. */
  told: Set<string>;
  /** Claimed, or perhaps claimed, but surely not told: the morning message goes, whatever the claim row says. */
  givenBack: Set<string>;
  sent: number;
  wouldSend: number;
  /** Names for the cron row's `error_summary`. */
  problems: string[];
  /** The run ends `failed`: a whole read, every claim or every push failed, or the time ran out. */
  failed: boolean;
}

export const newEarlyRun = (): EarlyRun => ({
  told: new Set(),
  givenBack: new Set(),
  sent: 0,
  wouldSend: 0,
  problems: [],
  failed: false,
});

/**
 * The words. The sentence about today is what this day's Home showed: `card` is the app's own entry for today
 * (`user_day_cards`), used only while it names the workout that is stored now. Every part that is missing is left out.
 */
export function earlyWorkoutPush(input: {
  usualMinute: number;
  /** Cleaned; null = no name. */
  firstName: string | null;
  /** Today's stored `workout_name`. */
  storedName: unknown;
  card: unknown;
  partial: PartialDayInfo | null;
  /** IST Monday, and the weekly reminder is on. */
  weekly: boolean;
}): { title: string; message: string; screen: PushScreen } {
  const { usualMinute, firstName, storedName, partial, weekly } = input;
  const left = partialDayLine(partial, firstName);
  const name = left !== null ? partial!.workoutName : partialDayWorkoutName({ workout_name: storedName });
  const title = `${name === PARTIAL_DAY_FALLBACK_NAME ? "Workout" : name} at ${clock12(usualMinute)}`;
  if (left !== null) {
    return { title, message: weekly ? `${left} ${MONDAY_REMINDER_TEXT}` : left, screen: "/train" };
  }
  return {
    title,
    message: [
      firstName ? `Good morning, ${firstName}.` : "Good morning.",
      todaySentence(input.card, storedName),
      weekly ? MONDAY_REMINDER_TEXT : "Don't overthink it, just show up.",
    ].filter((s) => s !== null).join(" "),
    screen: "/home",
  };
}

function todaySentence(card: unknown, storedName: unknown): string | null {
  if (typeof card !== "object" || card === null) return null;
  const { w, m, x } = card as { w?: unknown; m?: unknown; x?: unknown };
  if (typeof w !== "string" || w !== storedName) return null;
  const minutes = typeof m === "number" && Number.isInteger(m) && m >= 1 && m <= 300
    ? `${m} minute${m === 1 ? "" : "s"}`
    : null;
  const first = typeof x === "string" ? sanitizeIdentifier(x, { maxLen: 80, fallback: "" }) : "";
  if (minutes && first) return `${minutes} today, ${first} first.`;
  if (minutes) return `${minutes} today.`;
  return first ? `${first} first today.` : null;
}

/** Runs the step and comes back when it is done or its time is up, whatever hangs. Never throws. */
export async function runEarlyWorkout(
  supabase: SupabaseClient,
  deps: EarlyWorkoutDeps,
  ask: { todayIST: string; dryRun: boolean; isMonday: boolean; reminderOff: boolean },
): Promise<EarlyRun> {
  const run = newEarlyRun();
  const clock = { up: false };
  const step = tellEverybody(supabase, deps, ask, run, clock).catch((e) => {
    console.error(`[early-workout] step failed: ${e instanceof Error ? e.name : "unknown"}`);
    problem(run, "early_step_failed");
  });
  let timer: ReturnType<typeof setTimeout> | undefined;
  await Promise.race([
    step,
    new Promise<void>((resolve) => {
      timer = setTimeout(() => {
        clock.up = true;
        problem(run, "early_deadline");
        resolve();
      }, deps.earlyDeadlineMs ?? EARLY_DEADLINE_MS);
    }),
  ]);
  clearTimeout(timer);
  return run;
}

function problem(run: EarlyRun, name: string) {
  run.problems.push(name);
  run.failed = true;
}

async function tellEverybody(
  supabase: SupabaseClient,
  deps: EarlyWorkoutDeps,
  ask: { todayIST: string; dryRun: boolean; isMonday: boolean; reminderOff: boolean },
  run: EarlyRun,
  clock: { up: boolean },
): Promise<void> {
  const { todayIST, dryRun } = ask;
  const due = await pickDue(supabase, "workout_morning_due");
  if (due.failed) return problem(run, "early_due_read_failed");
  const planned = await loadPlannedToday(supabase, [...due.usualMinute.keys()], todayIST, deps, "early-workout");
  if (planned.scheduleFailed || planned.vetoAllFailed) return problem(run, "early_schedule_read_failed");
  if (planned.vetoFailed > 0) run.problems.push(`early_veto_read_failed users=${planned.vetoFailed}`);
  if (planned.rows.size === 0) return;

  const read = (table: string, columns: string, idColumn: string, ids: string[]) =>
    fetchAllByIds<Record<string, unknown>>(
      (chunk) => supabase.from(table).select(columns).in(idColumn, chunk),
      ids,
      { orderBy: idColumn, label: `early-workout ${table}` },
    );
  const logged = new Set(
    (await fetchAllByIds<Record<string, unknown>>(
      (chunk) => supabase.from("workout_logs").select("user_id").in("user_id", chunk).eq("date", todayIST),
      [...planned.rows.keys()],
      { orderBy: "id", label: "early-workout today-logs" },
    )).map((r) => r.user_id as string),
  );
  const open = [...planned.rows.keys()].filter((id) => !logged.has(id));
  if (open.length === 0) return;
  const { prefs, degraded } = await fetchNotificationPrefsDetailed(supabase, open);
  if (degraded) return problem(run, "early_prefs_read_failed");
  const users = open.filter((id) => isNotificationEnabled(prefs, id, "workout_reminders"));
  if (users.length === 0) return;
  const names = new Map((await read("users", "id, full_name", "id", users)).map((r) => [r.id, r.full_name]));
  const cards = new Map(
    (await read("user_day_cards", "user_id, days", "user_id", users))
      .map((r) => [r.user_id, (r.days as Record<string, unknown> | null)?.[todayIST]]),
  );
  const partial = await deps.loadPartialDays(supabase, users, todayIST);

  let asked = 0, claimErrors = 0, pushed = 0, refused = 0;
  const tell = async (userId: string) => {
    const memory = await fetchCoachMemory(supabase, userId);
    const called = (memory?.private_mode ? null : memory?.preferred_name) ?? names.get(userId);
    const firstName = typeof called === "string"
      ? sanitizeIdentifier(called.trim().split(/\s+/)[0], { maxLen: 32, fallback: "" }) || null
      : null;
    const push = earlyWorkoutPush({
      usualMinute: due.usualMinute.get(userId)!,
      firstName,
      storedName: planned.rows.get(userId)!.workout_name,
      card: cards.get(userId),
      partial: partial.get(userId) ?? null,
      weekly: ask.isMonday && !ask.reminderOff && isNotificationEnabled(prefs, userId, "weekly_checkin_reminder"),
    });
    // Read right before every claim: nobody is claimed once the morning messages are on their way.
    if (clock.up) return;
    asked++;
    const of = { userId, day: todayIST, mode: "morning" as const };
    const claim = await claimReminder(supabase, {
      ...of,
      morningOn: isNotificationEnabled(prefs, userId, "morning_checkin"),
      dryRun,
    });
    if (claim === "error") {
      // The claim may have been written, and nothing was pushed: give it back once, best effort.
      claimErrors++;
      if (dryRun) return;
      run.givenBack.add(userId);
      await releaseReminder(supabase, of);
      return;
    }
    if (claim !== "ok") return;
    // From here on the person counts as told, until the push is definitely refused.
    run.told.add(userId);
    if (dryRun) {
      run.wouldSend++;
      return;
    }
    pushed++;
    const result = await deps.sendDetailed({ userId, ...push, timeoutMs: PUSH_TIMEOUT_MS });
    if (result === "sent") run.sent++;
    if (result === "refused") {
      refused++;
      run.told.delete(userId);
      run.givenBack.add(userId);
      await releaseReminder(supabase, of);
    }
  };
  for (let i = 0; i < users.length && !clock.up; i += AT_ONCE) {
    const done = await Promise.allSettled(users.slice(i, i + AT_ONCE).map(tell));
    const threw = done.filter((d) => d.status === "rejected").length;
    if (threw > 0) run.problems.push(`early_user_failed users=${threw}`);
  }
  if (asked > 0 && claimErrors === asked) problem(run, "early_claims_failed");
  if (pushed > 0 && refused === pushed) problem(run, "early_pushes_refused");
}

/**
 * Who gets no morning message because an early one carried it today, in this run or in an earlier quarter. A read that
 * fails or hangs twice leaves only this run's own: a second message rather than none.
 */
export class EarlyTold {
  private unreadable = false;

  constructor(
    // deno-lint-ignore no-explicit-any
    private readonly supabase: any,
    private readonly run: EarlyRun,
    private readonly todayIST: string,
    private readonly timeoutMs: number = SKIP_READ_TIMEOUT_MS,
  ) {}

  async among(userIds: string[]): Promise<Set<string>> {
    let claimed: string[] = [];
    for (let attempt = 0; attempt < 2 && !this.unreadable; attempt++) {
      const rows = await this.read(userIds);
      if (rows) {
        claimed = rows;
        break;
      }
      if (attempt === 1) {
        // Not asked again this run: every further group would wait as long.
        this.unreadable = true;
        this.run.problems.push("claims_read_failed");
      }
    }
    return new Set([...claimed.filter((id) => !this.run.givenBack.has(id)), ...this.run.told]);
  }

  private async read(userIds: string[]): Promise<string[] | null> {
    let timer: ReturnType<typeof setTimeout> | undefined;
    try {
      const answer = await Promise.race([
        // oi79-ok: at most one row per user, for one group of 20 users
        this.supabase.from("workout_reminder_sends").select("user_id").in("user_id", userIds)
          .eq("sent_day", this.todayIST).eq("kind", "morning"),
        new Promise<null>((resolve) => timer = setTimeout(() => resolve(null), this.timeoutMs)),
      ]);
      if (answer && !answer.error && Array.isArray(answer.data)) {
        return answer.data.map((r: { user_id: string }) => r.user_id);
      }
      console.error(`[early-workout] claims read failed: ${answer ? answer.error?.code || "no_code" : "timeout"}`);
    } catch (e) {
      console.error(`[early-workout] claims read failed: ${e instanceof Error ? e.name : "unknown"}`);
    } finally {
      clearTimeout(timer);
    }
    return null;
  }
}
