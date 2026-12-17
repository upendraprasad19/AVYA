import { z } from "npm:zod@3.25.76";
import type { ToolContext, ToolDefinition } from "../types.ts";
import {
  buildDayMap,
  chunkIds,
  inWindow,
  istDatesEnding,
  MISSING_DATE_BUCKET_ID_PROMISE,
  resolveDay,
} from "../../exercise_day.ts";
import { liveSummaryRows, type SummaryRow } from "../../live_exercise_rows.ts";
import { fetchPagesBounded } from "../../paged_fetch_bounded.ts";
import { fetchWleWindow } from "../../wle_window_read.ts";
import { type Adherence, anchorKeyOf, type CloudDay, daysToAsk, workoutAdherence } from "../../adherence.ts";
import { loadCompletionInputs } from "../../schedule_completion.ts";
import type { ScheduleDayRow } from "../../schedule_rows.ts";
import { cloudRowsOf, loadDayVetoes } from "../../schedule_vetoes.ts";
import { withDeadline } from "../../with_deadline.ts";
import { nutritionWindow } from "../../on_target.ts";
import { restoredExerciseLogs, SET_COLUMNS, SUMMARY_COLUMNS, type SummaryRow as RestoreSummaryRow } from "../../plateau_scan.ts";
import { inPool, prNameKey } from "../../pr_value.ts";
import { countPrRows, type PrCountRow } from "../../pr_count.ts";
import { type CloudSetRow, volumeOfLog } from "../../set_rows.ts";
import { roundChange, weighIns, weightChangeOver, weightChangeText } from "../../weight_change.ts";
import { workoutLogIdForDate } from "../../uuid_v5.ts";

const schema = z.object({
  periodDays: z.number().int().min(7).max(365).describe(
    "How many days back to summarize. Use 30 for monthly review, 90 for quarterly, 7 for last week.",
  ),
});

type Args = z.infer<typeof schema>;

interface ProgressSummary {
  period_days: number;
  // OI-538 Landing 4e-ii-b: the app's adherence (`getWorkoutAdherence` over the period, `_shared/adherence.ts`):
  // planned training days and how many of them were completed; null when it could not be read.
  workouts_completed: number | null;
  workouts_planned: number | null;
  adherence_pct?: number | null; // floor(completed * 100 / planned); ABSENT when nothing was planned; null unavailable
  adherence_unavailable?: true; // a schedule, profile, log or cloud-status read failed or ran out of time
  workout_days_logged: number; // days with a live logged exercise in the period, planned or not
  // OI-538 4e-ii-a1: the app's rule, the sum of weight x reps over every set of the logs the app holds after its
  // restore (one per day and exercise name), `volumeOfLog`; null when the set rows could not be read.
  total_volume_kg: number | null;
  volume_estimated?: true; // at least one log had no set rows: its summary row's weight x total reps was used
  volume_unavailable?: true; // the set read failed or hit its page budget: total_volume_kg is null, never 0
  // OI-538 4e-ii-a2-i: the app's rule (Nutrition History, `weightChangeOver`): the last weigh-in in the period minus
  // the last one BEFORE it (any age), else first to last inside when there are two or more; one decimal, as the app
  // rounds; null when no change can be stated or the window read was cut.
  weight_change_kg: number | null;
  weight_change_text: string; // the app's text ("+1.2 kg", "−0.4 kg", "0.0 kg", "—")
  weight_change_since?: string; // the anchor's day when the change is measured from a weigh-in before the period
  weight_logs_count: number; // weigh-in DAYS inside the period (the anchor is never counted)
  // OI-538 Landing 4c: the app's rule (Nutrition History): the average over COMPLETE days only (a day judged against
  // the target in force on it; partial days and today-in-progress left out). null when no day is complete or the
  // targets could not be read.
  avg_daily_calories: number | null;
  complete_nutrition_days: number | null; // null when the targets could not be read
  nutrition_log_days: number; // dates with at least one admitted meal (the restore's admission)
  targets_unavailable?: true; // the target history read failed: nothing is judged
  truncated: boolean; // true when any read hit its page budget (numbers are a lower bound)
  pr_count: number; // PRs in the period as the app counts them: one per exercise per day (the app's PR rule); the app's own total is over all history
}

const SET_CHUNKS_IN_FLIGHT = 4;
const SET_MAX_PAGES = 10;

// deno-lint-ignore no-explicit-any
type Db = any;

/** The label of a failed set read, never its message (a PostgREST message can echo row data). */
function setReadLabelOf(e: unknown): string {
  if (!(e instanceof Error)) return "error";
  return /^paged_fetch(?:_bounded)?\[(getProgressSummary:[\w:#-]+)\]:/.exec(e.message)?.[1] ?? e.name;
}

type SetPage = { rows: CloudSetRow[]; truncated: boolean };

/**
 * Set rows over `chunks` (<= 4 in flight), each chunk a paged read (`fetchPagesBounded`, written at each call site);
 * `null` when any chunk failed or was cut.
 */
async function readSetChunks(
  chunks: string[][],
  label: string,
  readChunk: (chunk: string[], i: number) => Promise<SetPage>,
): Promise<CloudSetRow[] | null> {
  try {
    const parts = await inPool(chunks, SET_CHUNKS_IN_FLIGHT, readChunk);
    if (parts.some((p) => p.truncated)) {
      console.error(`[getProgressSummary] set read cut at its page budget: ${label}`);
      return null;
    }
    return parts.flatMap((p) => p.rows);
  } catch (e) {
    console.error(`[getProgressSummary] set read failed: ${setReadLabelOf(e)}`);
    return null;
  }
}

/** The window days' set rows by their v5 day ids (no missing-date bucket). */
async function readDaySets(sb: Db, userId: string, dates: string[]): Promise<CloudSetRow[] | null> {
  let ids: string[];
  try {
    ids = await Promise.all(dates.map((d) => workoutLogIdForDate(d)));
  } catch (e) {
    console.error(`[getProgressSummary] set read failed: ${e instanceof Error ? e.name : "error"}`);
    return null;
  }
  return readSetChunks(chunkIds(ids), "getProgressSummary:sets", (chunk, i) =>
    fetchPagesBounded<CloudSetRow>(
      (withCount) =>
        sb.from("workout_log_sets")
          .select(SET_COLUMNS, withCount ? { count: "exact" } : undefined)
          .eq("user_id", userId)
          .in("workout_log_id", chunk),
      { orderBy: [{ column: "id" }], maxPages: SET_MAX_PAGES, label: `getProgressSummary:sets#${i}` },
    ));
}

/**
 * Window volume by the app's rule. `kg` null when a set read failed or was cut (never 0); `estimated` when a counted
 * log had no set rows.
 */
async function windowVolume(
  sb: Db,
  userId: string,
  summaries: RestoreSummaryRow[],
  daySets: CloudSetRow[] | null,
  dayMap: Map<string, string>,
  dates: string[],
  today: string,
): Promise<{ kg: number | null; estimated: boolean }> {
  if (daySets === null) return { kg: null, estimated: false };
  let sets = daySets;
  const bucketId = await MISSING_DATE_BUCKET_ID_PROMISE;
  // B-pass A-F1: every bucket summary the restore may place in the window (a bucket row with an unreadable
  // completed_at lands on today there, while resolveDay leaves it out of the live rows), not only the live ones.
  const bucketKeys = [
    ...new Set(
      summaries
        .filter((r) => r.workout_log_id === bucketId)
        .map((r) => r.exercise_id ?? r.exercise_name)
        .filter((k): k is string => typeof k === "string" && k !== ""),
    ),
  ];
  if (bucketKeys.length > 0) {
    const bucketSets = await readSetChunks(chunkIds(bucketKeys), "getProgressSummary:bucketSets", (chunk, i) =>
      fetchPagesBounded<CloudSetRow>(
        (withCount) =>
          sb.from("workout_log_sets")
            .select(SET_COLUMNS, withCount ? { count: "exact" } : undefined)
            .eq("user_id", userId)
            .eq("workout_log_id", bucketId)
            .in("exercise_id", chunk),
        { orderBy: [{ column: "id" }], maxPages: SET_MAX_PAGES, label: `getProgressSummary:bucketSets#${i}` },
      ));
    if (bucketSets === null) return { kg: null, estimated: false };
    sets = [...sets, ...bucketSets];
  }
  // B-pass A-F2: a throw in the pure fold is volume unavailable, never the whole tool.
  try {
    const inWindowDates = new Set(dates);
    let kg = 0;
    let estimated = false;
    for (const log of restoredExerciseLogs(summaries, sets, dayMap, today)) {
      if (!inWindowDates.has(log.date)) continue;
      const v = volumeOfLog(log);
      kg += v.kg;
      if (v.estimated) estimated = true;
    }
    return { kg, estimated };
  } catch (e) {
    console.error(`[getProgressSummary] volume fold failed: ${e instanceof Error ? e.name : "error"}`);
    return { kg: null, estimated: false };
  }
}

/** The soft budget of the adherence reads, inside the tool's 6000 ms (they run beside the other reads). */
export const ADHERENCE_READ_DEADLINE_MS = 4500;
// Shorter than the cron readers' SCHEDULE_ROWS_RETRY_MS (2000): a chat turn cannot wait 2 s for one retry inside its
// 4.5 s budget. A retry inside the same blip fails quietly (adherence unavailable), never a wrong number (B-pass B-F5).
const ADHERENCE_RETRY_DELAY_MS = 300;
/** The asked dates per cloud-status request (B-pass B-F4: 365 dates in one `.in()` list is ~4.7 KB of URL). */
const VETO_DATES_PER_REQUEST = 100;

interface AdherenceInputs {
  rows: Map<string, ScheduleDayRow>;
  cloud: Map<string, CloudDay>;
  earliestLogDate: unknown;
}

/**
 * The adherence reads (OI-538 Landing 4e-ii-b): the week rows over the period (`loadCompletionInputs`), the earliest
 * workout-log date (the anchor's log half) and the cloud statuses of the days the week rows read due plus today
 * (`loadDayVetoes`, with `completed_at`). Resolves `null` (adherence unavailable) on any failure or once the deadline
 * passed; never rejects. After the deadline no further read starts.
 */
function readAdherenceInputs(ctx: ToolContext, userId: string, fromIST: string, todayIST: string, periodDays: number) {
  let cancelled = false;
  const retryDelayMs = ctx.readRetryDelayMs ?? ADHERENCE_RETRY_DELAY_MS;
  const work = (async (): Promise<AdherenceInputs | null> => {
    try {
      const [inputs, earliest] = await Promise.all([
        loadCompletionInputs(ctx.sb, [userId], todayIST, Math.ceil(periodDays / 7), { retryDelayMs }),
        (async () => {
          try {
            const r = await ctx.sb.from("workout_logs").select("date").eq("user_id", userId)
              .order("date", { ascending: true }).limit(1);
            if (r.error) return { failed: true as const };
            return { failed: false as const, date: Array.isArray(r.data) ? r.data[0]?.date ?? null : null };
          } catch {
            return { failed: true as const };
          }
        })(),
      ]);
      if (cancelled) return null;
      if (inputs.failedUsers.has(userId) || !inputs.bounds.has(userId) || earliest.failed) {
        console.error("[getProgressSummary] adherence read failed: schedule or log");
        return null;
      }
      const rows = inputs.rows.get(userId) ?? new Map<string, ScheduleDayRow>();
      const asked = daysToAsk(rows, fromIST, todayIST);
      const parts: string[][] = [];
      for (let i = 0; i < asked.length; i += VETO_DATES_PER_REQUEST) parts.push(asked.slice(i, i + VETO_DATES_PER_REQUEST));
      const vs = await Promise.all(parts.map((dates) =>
        loadDayVetoes(ctx.sb, [{ userId, dates }], { label: "getProgressSummary", retryDelayMs, withCompletedAt: true })
      ));
      if (cancelled) return null;
      if (vs.some((v) => v.failedUsers.has(userId))) return null;
      const cloud = new Map<string, CloudDay>();
      for (const v of vs) {
        for (const d of asked) {
          const c = cloudRowsOf(v, userId, d);
          if (c !== undefined) cloud.set(d, c);
        }
      }
      return { rows, cloud, earliestLogDate: earliest.date };
    } catch (e) {
      console.error(`[getProgressSummary] adherence read failed: ${e instanceof Error ? e.name : "error"}`);
      return null;
    }
  })();
  return withDeadline(work, ctx.softDeadlineMs?.adherence ?? ADHERENCE_READ_DEADLINE_MS, null)
    .then((r) => {
      if (r === null) cancelled = true;
      return r;
    })
    .catch(() => {
      cancelled = true;
      return null;
    });
}

async function handler(ctx: ToolContext, args: Args): Promise<ProgressSummary> {
  const { sb, userId } = ctx;
  // The window is exactly `periodDays` IST dates ending today (B3). The
  // `date` columns are IST-keyed; summary rows are selected by the UUID v5 of
  // each window date (their `workout_log_id`), NOT by `completed_at`, which is
  // the write time (an edited old log carries a recent one).
  const dates = istDatesEnding(args.periodDays, ctx.now);
  const sinceDate = dates[0];
  const today = dates[dates.length - 1];
  const dayMap = await buildDayMap();
  // OI-538 Landing 4e-ii-b: started BEFORE the other reads and NOT one of the `Promise.all` entries: it never rejects,
  // and it is awaited on both paths below, so no read of it STARTS after the handler returns (a read already in flight
  // when the deadline fires, or its retry sleep, may finish later; its answer is dropped).
  const adherenceP = readAdherenceInputs(ctx, userId, sinceDate, today, args.periodDays);

  // Bug t1m5b0 (APK Test #16.2) — the independent SELECTs run via Promise.all
  // so wall clock is the slowest single query, not the sum (3500 -> 6000 ms
  // budget). Pinned by test/contracts/get_progress_summary_parallel_queries_test.dart.
  // L1b: every read is paged (B4) so a long period never stops at PostgREST's
  // 1,000-row cap; summary rows come through the day-window reader (B3).
  let reads;
  try {
    reads = await Promise.all([
      // 1. Workouts completed + volume + PRs (per-exercise summary rows). OI-538 4e-ii-a1: the restore port's columns
      //    (`SUMMARY_COLUMNS`) plus `is_pr` and `user_id`.
      fetchWleWindow<SummaryRow & RestoreSummaryRow>((ids, withCount) =>
        sb
          .from("workout_log_exercises")
          .select(
            `${SUMMARY_COLUMNS}, is_pr, user_id`,
            withCount ? { count: "exact" } : undefined,
          )
          .eq("user_id", userId)
          .in("workout_log_id", ids)
          .is("deleted_at", null), dates, { maxPages: 10, label: "getProgressSummary:wle" }),
      // 1b. OI-538 4e-ii-a1: the window days' set rows (the v5 day ids, WITHOUT the missing-date bucket), so volume is
      //     the app's per-set sum. Never throws: a failure or a cut read makes volume unavailable, nothing else.
      readDaySets(sb, userId, dates),
      // 3. Weight delta — period-window weight history.
      fetchPagesBounded<{ date: string; weight_kg: number }>(
        (withCount) =>
          sb
            .from("weight_logs")
            .select("date, weight_kg", withCount ? { count: "exact" } : undefined)
            .eq("user_id", userId)
            .gte("date", sinceDate)
            .lte("date", today),
        {
          orderBy: [{ column: "date" }, { column: "id" }],
          maxPages: 5,
          label: "getProgressSummary:weight",
        },
      ),
      // 4. Nutrition: avg daily calories + days logged.
      // OI-538 Landing 4c: the columns the restore's admission reads (on_target.ts `mealEntriesOfCloudRows`).
      fetchPagesBounded<Record<string, unknown>>(
        (withCount) =>
          sb
            .from("nutrition_logs")
            .select(
              "id, date, rev, meal_type, entries, total_calories, total_protein, total_carbs, total_fat, total_fiber",
              withCount ? { count: "exact" } : undefined,
            )
            .eq("user_id", userId)
            .gte("date", sinceDate)
            .lte("date", today),
        {
          orderBy: [{ column: "date" }, { column: "id" }],
          maxPages: 10,
          label: "getProgressSummary:nutrition",
        },
      ),
      // 5. The targets in force on each day (OI-538 Landing 4c); a failed read judges nothing (it does not throw).
      //    OI-538 Landing 4e-ii-b: also the onboarding stamp, the anchor's profile half (a failed read = adherence unavailable).
      sb.from("user_profile").select("target_history, onboarding_completed_at").eq("user_id", userId).maybeSingle(),
      // 6. OI-538 4e-ii-a2-i: the last weigh-in BEFORE the period (any age; a non-positive row is never one), the
      //    anchor of the app's weight-change rule. A failed read throws (Unit C).
      sb
        .from("weight_logs")
        .select("date, weight_kg")
        .eq("user_id", userId)
        .lt("date", sinceDate)
        .gt("weight_kg", 0)
        .order("date", { ascending: false })
        .limit(1),
    ]);
  } catch (e) {
    await adherenceP;
    throw e;
  }
  const [wle, daySets, weights, nutrition, profile, weightAnchor] = reads;
  const adherenceInputs = await adherenceP;
  if (weightAnchor.error) throw new Error("getProgressSummary: weight anchor query failed");

  // Unit C (§2.24) — a query failure THROWS (fetchPagesBounded does) instead of
  // being coerced to empty arrays; the tool-loop turns the throw into
  // {error:"execution_failed"} and Gemini narrates honestly.

  // 1. One live row per (user, workout_log_id, exercise_id) (B1), then drop
  //    rows whose RESOLVED day is outside the window (an edited-old row, a
  //    rescheduled-forward row, a missing-date-bucket row from another day).
  const live = liveSummaryRows(wle.rows, dayMap).filter((r) =>
    inWindow(r, dayMap, dates)
  );
  const workoutDates = new Set<string>();
  const prRows: PrCountRow[] = [];
  for (const r of live) {
    const day = resolveDay(r, dayMap);
    if (day) workoutDates.add(day);
    // OI-602: a nameless row falls back to its id, so two nameless PR rows of one day do not collapse into one.
    prRows.push({ isPr: r.is_pr === true, nameKey: prNameKey(r.exercise_name || r.exercise_id), day: day ?? null });
  }
  const workoutDaysLogged = workoutDates.size;

  // 1c. Volume (OI-538 4e-ii-a1): the logs the app holds after its restore (`restoredExerciseLogs`: one per day and
  //     exercise name, the set rows joined and cut), those whose day is in the window, each valued by `volumeOfLog`
  //     (the app's per-set sum; no set rows = weight x total reps, estimated). The bucket's set rows are read only
  //     when a live in-window summary carries the bucket id.
  const volume = await windowVolume(sb, userId, wle.rows, daySets, dayMap, dates, today);

  // 2. Adherence, the app's rule (OI-538 Landing 4e-ii-b, `_shared/adherence.ts`): the week rows with the cloud's
  //    newer statuses, the anchor from the onboarding stamp and the earliest log. Any failed read = unavailable.
  let adherence: Adherence | null = null;
  if (adherenceInputs !== null && !profile.error) {
    try {
      const anchor = anchorKeyOf(profile.data?.onboarding_completed_at ?? null, adherenceInputs.earliestLogDate);
      adherence = workoutAdherence(adherenceInputs.rows, anchor, sinceDate, today, adherenceInputs.cloud);
    } catch (e) {
      console.error(`[getProgressSummary] adherence fold failed: ${e instanceof Error ? e.name : "error"}`);
      adherence = null;
    }
  }

  // 3. Weight change, the app's rule (OI-538 4e-ii-a2-i, `_shared/weight_change.ts`): one weigh-in per day, the
  //    anchor before the period, one decimal. A window read cut by its page budget drops the LAST weigh-ins, so it
  //    states no change.
  const weighed = weighIns([...(weightAnchor.data ?? []), ...weights.rows]);
  const weightLogsCount = weighed.filter(([d]) => d >= sinceDate && d <= today).length;
  const wc = weights.truncated ? null : weightChangeOver(weighed, sinceDate, today, 10);
  const weightChange = wc ? roundChange(wc.change) : null;

  // 4. Nutrition, as the app's Nutrition History judges it (OI-538 Landing 4c, decision 3): the restore's admitted
  //    rows, each day against the target in force on it; the average over complete days only.
  //    A nutrition read cut by its page budget judges nothing (staged review F1, as getNutritionHistory).
  const targetsUnavailable = !!profile.error;
  const win = nutritionWindow(
    nutrition.rows,
    targetsUnavailable ? null : profile.data?.target_history ?? null,
    targetsUnavailable || nutrition.truncated,
    sinceDate,
    today,
    today,
  );
  const nutritionLogDays = win.logged.length;
  const avgDailyCalories = win.averages?.calories == null ? null : Math.round(win.averages.calories);

  // 5. PR count (OI-602, rule 25): the app's count, one per exercise per day with a live is_pr summary row (from
  //    query 1's deduped rows — no separate PR query to disagree with it). It was the number of PR DAYS.
  const prCount = countPrRows(prRows);

  return {
    period_days: args.periodDays,
    workouts_completed: adherence === null ? null : adherence.completed,
    workouts_planned: adherence === null ? null : adherence.planned,
    ...(adherence === null
      ? { adherence_pct: null, adherence_unavailable: true as const }
      : adherence.ratePercent !== undefined
      ? { adherence_pct: adherence.ratePercent }
      : {}),
    workout_days_logged: workoutDaysLogged,
    total_volume_kg: volume.kg === null ? null : Math.round(volume.kg),
    ...(volume.estimated ? { volume_estimated: true as const } : {}),
    ...(volume.kg === null ? { volume_unavailable: true as const } : {}),
    weight_change_kg: weightChange,
    weight_change_text: weightChangeText(weightChange),
    ...(wc?.anchorKey ? { weight_change_since: wc.anchorKey } : {}),
    weight_logs_count: weightLogsCount,
    avg_daily_calories: avgDailyCalories,
    complete_nutrition_days: win.completeDays,
    nutrition_log_days: nutritionLogDays,
    ...(targetsUnavailable ? { targets_unavailable: true as const } : {}),
    pr_count: prCount,
    truncated: wle.truncated || weights.truncated || nutrition.truncated,
  };
}

export const getProgressSummaryTool: ToolDefinition<Args, ProgressSummary> = {
  name: "getProgressSummary",
  family: "progress",
  kind: "read",
  tier: "free",
  description:
    "Fetch an aggregated summary of the user's progress over the last N days (7-365). Returns planned training days in the period and how many were completed, with adherence_pct (the app's own count: rest days, moved or dropped days, days before the user joined, and today until it is done are not counted; no adherence_pct means nothing was planned, never 0 %; adherence_unavailable means it could not be read, so say so), workout_days_logged (days the user logged any workout, planned or not), total volume lifted (sum of weight × reps over every set; call it approximate when volume_estimated is true; when volume_unavailable is true say it could not be read, never 0), weight change (weight_change_text: the last weigh-in in the period minus the last one before it, or first to last when there is none, as Nutrition History computes it; weight_change_since names the earlier day: say that day when you quote the change; a dash means no change can be stated), average calories over complete days only (as the app's Nutrition History judges them; quote that, never a sum divided by logged days), days nutrition was logged, and count of PRs hit. Use when the user asks 'how am I tracking', 'show me my progress', 'last month', etc. The user's snapshot already has TODAY and LAST 7 DAYS — only call this tool for periods >7 days.",
  schema,
  // Bug t1m5b0 (APK Test #16.2) — bumped 3500 -> 6000 ms. With Promise.all
  // the wall clock drops to ~1-1.5 s typical, but cold-Postgres-cache
  // rebuilds (the case the founder hit at 08:34 IST) can take 3-5 s for
  // the largest of the 5 SELECTs. 6 s ceiling preserves headroom without
  // letting genuinely-stuck tool calls block the chat turn indefinitely.
  maxLatencyMs: 6000,
  handler,
};
