// supabase/functions/_shared/tools/nutrition/getNutritionHistory.ts
//
// B-7: nutrition family READ tool that exposes nutrition_logs +
// nutrition_log_items for past date ranges. Today's data is never queried
// here — that lives on the snapshot under meals_today / today_nutrition
// (per Captain Manual "Today's nutrition" section). For past dates the
// coach calls this tool with a YYYY-MM-DD inclusive range.
//
// OI-538 Landing 4c (founder decision 3, 2026-12-01): every number is the app's Nutrition History rule
// (`_shared/on_target.ts` `nutritionWindow`): a day's totals are the restore's admitted slot rows (the same totals
// the app shows), each day carries the History status against the target in force on it, and the averages are over
// COMPLETE days only (a partial day and today are never averaged), so the coach and the app never disagree about
// "your protein average last week". `meal_count` stays the raw row count. A failed target read answers the logged
// days and their totals with `targets_unavailable: true` and no status, average or on-target count. A log read cut by
// its page budget (`logs_truncated: true`) also judges nothing, and the answer's `note` tells the model so.
import { z } from "npm:zod@3.25.76";
import { ISO_DATE, isRealCalendarDate, REAL_DATE_MESSAGE } from "../iso_date.ts";
import type { ToolContext, ToolDefinition } from "../types.ts";
import { chunkIds } from "../../exercise_day.ts";
import { fetchPagesBounded } from "../../paged_fetch_bounded.ts";
import { addDays, type DayStatus, nutritionWindow } from "../../on_target.ts";
import { istDateStr } from "../../ist_date.ts";

/** per_day attaches items only up to this many days (B5); longer ranges return totals only. */
export const MAX_ITEM_RANGE_DAYS = 31;
export const ITEMS_OMITTED_NOTE = "items omitted for ranges over 31 days";
/** The model-facing words for `logs_truncated` (staged review F2): a cut read is not "no data". */
export const LOGS_TRUNCATED_NOTE =
  "The food log for this range was too long to read in full, so no day is judged and no average is given; ask for a shorter range.";
/** The app's History never builds more than ten years (`kHistoryMaxDays`); days before the floor are neither read nor
 * listed (the answer names `judged_from`). */
export const MAX_JUDGED_DAYS = 3653;

/** The answer's `note`: the items note and / or the truncation note, or no key. */
function noteOf(itemsNote: string | null, logsCut: boolean): { note?: string } {
  const parts = [itemsNote, logsCut ? LOGS_TRUNCATED_NOTE : null].filter((x): x is string => x !== null);
  return parts.length === 0 ? {} : { note: parts.join(" ") };
}

function rangeDays(from: string, to: string): number {
  return Math.round((Date.parse(`${to}T00:00:00Z`) - Date.parse(`${from}T00:00:00Z`)) / 86_400_000) + 1;
}

const schema = z.object({
  date_from: z
    .string()
    .regex(ISO_DATE, "date_from must be YYYY-MM-DD")
    .refine(isRealCalendarDate, { message: REAL_DATE_MESSAGE })
    .describe(
      "Start date (inclusive) in YYYY-MM-DD format, IST. Must be in the past — today's data is in the snapshot, not this tool.",
    ),
  date_to: z
    .string()
    .regex(ISO_DATE, "date_to must be YYYY-MM-DD")
    .refine(isRealCalendarDate, { message: REAL_DATE_MESSAGE })
    .describe(
      "End date (inclusive) in YYYY-MM-DD format, IST. Same value as date_from for a single day.",
    ),
  aggregation: z
    .enum(["per_day", "total"])
    .default("per_day")
    .describe(
      "per_day returns one row per logged date with totals, the day's status and items (items only for ranges up to 31 days; longer ranges return per-day totals without items); total returns a single aggregate over the range. Both return the averages over complete days and how many complete days hit the target.",
    ),
});

type Args = z.infer<typeof schema>;

interface DayItem {
  food_name: string;
  meal_type: string;
  calories: number;
  protein_g: number;
  carbs_g: number;
  fat_g: number;
}

interface DayRow {
  date: string;
  total_calories: number;
  total_protein: number;
  total_carbs: number;
  total_fat: number;
  total_fiber: number;
  meal_count: number;
  /** The app's History status of the day; null when the targets could not be read. */
  status: DayStatus | null;
  items: DayItem[];
}

/** Averages over complete days (the app's rule); every value null when there is none. */
interface CompleteDayAverages {
  calories: number | null;
  protein: number | null;
  carbs: number | null;
  fat: number | null;
  fiber: number | null;
}

interface WindowSummary {
  days_with_logs: number;
  /** Full days of eating (a partial day and today are not); null when the targets could not be read. */
  complete_days: number | null;
  averages_over_complete_days: CompleteDayAverages | null;
  /** Complete days with a target, and how many of them were on target; null when none could be judged. */
  on_target: { days: number; judged: number } | null;
  targets_unavailable?: true;
  /** The log read hit its page budget: nothing is judged (statuses, complete days, averages and on_target are null). */
  logs_truncated?: true;
  /** Set when the range is longer than MAX_JUDGED_DAYS: only days from here are judged and averaged. */
  judged_from?: string;
}

interface TotalRow {
  total_calories: number;
  total_protein: number;
  total_carbs: number;
  total_fat: number;
  total_fiber: number;
  meal_count: number;
}

interface Result {
  range: { from: string; to: string };
  aggregation: "per_day" | "total";
  days?: DayRow[];
  total?: TotalRow;
  summary: WindowSummary;
  note?: string;
  truncated?: boolean; // a read hit its page budget: totals are a lower bound
}

interface NutritionLogRow {
  id: string;
  date: string;
  rev: number | null;
  entries: unknown;
  total_calories: number | null;
  total_protein: number | null;
  total_carbs: number | null;
  total_fat: number | null;
  total_fiber: number | null;
  meal_type: string | null;
}

const round1 = (v: number | null) => (v === null ? null : Math.round(v * 10) / 10);

interface NutritionItemRow {
  log_id: string;
  food_name: string | null;
  calories: number | null;
  protein: number | null;
  carbs: number | null;
  fat: number | null;
}

export const getNutritionHistoryTool: ToolDefinition<Args, Result> = {
  name: "getNutritionHistory",
  family: "nutrition",
  kind: "read",
  tier: "free",
  description:
    "Returns nutrition data for a PAST date range, judged as the app's Nutrition History judges it: each day's status (onTarget, lowProtein, under, over, logged, partial) and averages over complete days only. Quote those averages, never a sum divided by logged days. Use this when the user asks about food on past dates (e.g. 'what did I eat last Tuesday', 'protein average last week', 'compare yesterday vs day before'). Do NOT use for today — today's data is in your snapshot under meals_today and today_nutrition (calories_logged, protein_g, carbs_g, fat_g).",
  selectionHints:
    "Use ONLY for past dates. For today, read meals_today and today_nutrition directly from the snapshot.",
  schema,
  maxLatencyMs: 3000,
  handler: async (ctx: ToolContext, args: Args): Promise<Result> => {
    const { sb, userId } = ctx;
    // At most MAX_JUDGED_DAYS days are read, built and judged (B-pass seat B F4: one object per calendar day, so an
    // unbounded range from the model would build millions); the last ones of the range, as the app's History stops at
    // ten years. The READ starts at the floor too (hermes 4c delta F5): ascending pages from an older start would fill
    // the page budget with rows that are never judged and cut the judged ones.
    const floor = addDays(args.date_to, -(MAX_JUDGED_DAYS - 1));
    const judgeFrom = args.date_from < floor ? floor : args.date_from;
    // Paged (B4): a wide range of logs exceeds PostgREST's 1,000-row cap.
    const logsRes = await fetchPagesBounded<NutritionLogRow>(
      (withCount) =>
        sb
          .from("nutrition_logs")
          .select(
            "id, date, rev, meal_type, entries, total_calories, total_protein, total_carbs, total_fat, total_fiber",
            withCount ? { count: "exact" } : undefined,
          )
          .eq("user_id", userId)
          .gte("date", judgeFrom)
          .lte("date", args.date_to),
      {
        orderBy: [{ column: "date" }, { column: "id" }],
        maxPages: 10,
        label: "getNutritionHistory:logs",
      },
    );
    const logs: NutritionLogRow[] = logsRes.rows;
    let truncated = logsRes.truncated;

    // The targets in force on each day (`target_history`); a failed read judges nothing.
    const profileRes = await sb.from("user_profile").select("target_history").eq("user_id", userId).maybeSingle();
    const targetsUnavailable = !!profileRes.error;
    // A log read cut by its page budget judges nothing (round 2 R2B F6): the cut falls on the newest days, so their
    // statuses, the averages and the on-target share would come from part of a day. The totals stay (a lower bound).
    const logsCut = logsRes.truncated;
    const win = nutritionWindow(
      logs,
      targetsUnavailable ? null : profileRes.data?.target_history ?? null,
      targetsUnavailable || logsCut,
      judgeFrom,
      args.date_to,
      istDateStr(),
    );
    const statusByDay = new Map<string, DayStatus>();
    for (const j of win.judged ?? []) statusByDay.set(j.day.date, j.status);
    const av = win.averages;
    const summary: WindowSummary = {
      days_with_logs: win.logged.length,
      complete_days: win.completeDays,
      averages_over_complete_days: av === null || av.days === 0 ? null : {
        calories: round1(av.calories),
        protein: round1(av.protein),
        carbs: round1(av.carbs),
        fat: round1(av.fat),
        fiber: round1(av.fiber),
      },
      on_target: win.compliance === null ? null : { days: win.compliance.onTarget, judged: win.compliance.judged },
      ...(targetsUnavailable ? { targets_unavailable: true as const } : {}),
      ...(logsCut ? { logs_truncated: true as const } : {}),
      ...(judgeFrom !== args.date_from ? { judged_from: judgeFrom } : {}),
    };

    // B5: items are never read for `total`; for `per_day` only when the range
    // is <= 31 days. Longer per_day ranges return totals plus a note (no
    // rejection: `aggregation` defaults to per_day, so the default call must work).
    const wantItems = args.aggregation === "per_day" &&
      rangeDays(args.date_from, args.date_to) <= MAX_ITEM_RANGE_DAYS;
    let items: NutritionItemRow[] = [];
    if (wantItems && logs.length > 0) {
      const chunks = await Promise.all(
        chunkIds(logs.map((r) => r.id)).map((ids, i) =>
          fetchPagesBounded<NutritionItemRow>(
            (withCount) =>
              sb
                .from("nutrition_log_items")
                .select(
                  "log_id, food_name, calories, protein, carbs, fat",
                  withCount ? { count: "exact" } : undefined,
                )
                .in("log_id", ids),
            {
              orderBy: [{ column: "id" }],
              maxPages: 5,
              label: `getNutritionHistory:items#${i}`,
            },
          )
        ),
      );
      items = chunks.flatMap((c) => c.rows);
      truncated = truncated || chunks.some((c) => c.truncated);
    }

    // One row per day the app shows as logged, with the app's totals; meal_count = the raw rows of that date.
    const rawCount = new Map<string, number>();
    for (const log of logs) rawCount.set(log.date, (rawCount.get(log.date) ?? 0) + 1);
    const byDate = new Map<string, DayRow>();
    for (const d of win.logged) {
      byDate.set(d.date, {
        date: d.date,
        total_calories: d.calories,
        total_protein: d.protein,
        total_carbs: d.carbs,
        total_fat: d.fat,
        total_fiber: d.fiber,
        meal_count: rawCount.get(d.date) ?? 0,
        status: statusByDay.get(d.date) ?? null,
        items: [],
      });
    }

    // Index logs by id so we can attach items + carry meal_type onto items.
    const logById = new Map<string, NutritionLogRow>();
    for (const log of logs) logById.set(log.id, log);

    for (const item of items) {
      const log = logById.get(item.log_id);
      if (!log) continue;
      const day = byDate.get(log.date);
      if (!day) continue;
      day.items.push({
        food_name: item.food_name ?? "",
        meal_type: log.meal_type ?? "",
        calories: Number(item.calories ?? 0),
        protein_g: Number(item.protein ?? 0),
        carbs_g: Number(item.carbs ?? 0),
        fat_g: Number(item.fat ?? 0),
      });
    }

    const days = Array.from(byDate.values()).sort((a, b) =>
      a.date.localeCompare(b.date)
    );

    if (args.aggregation === "per_day") {
      return {
        range: { from: args.date_from, to: args.date_to },
        aggregation: "per_day",
        days,
        summary,
        ...(noteOf(wantItems ? null : ITEMS_OMITTED_NOTE, logsCut)),
        ...(truncated ? { truncated: true } : {}),
      };
    }

    const raw = logs.length;
    const total = days.reduce(
      (acc, d) => ({
        total_calories: acc.total_calories + d.total_calories,
        total_protein: acc.total_protein + d.total_protein,
        total_carbs: acc.total_carbs + d.total_carbs,
        total_fat: acc.total_fat + d.total_fat,
        total_fiber: acc.total_fiber + d.total_fiber,
        meal_count: acc.meal_count,
      }),
      {
        total_calories: 0,
        total_protein: 0,
        total_carbs: 0,
        total_fat: 0,
        total_fiber: 0,
        meal_count: raw,
      },
    );
    return {
      range: { from: args.date_from, to: args.date_to },
      aggregation: "total",
      ...(truncated ? { truncated: true } : {}),
      ...(noteOf(null, logsCut)),
      total,
      summary,
    };
  },
};
