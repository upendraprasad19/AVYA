/**
 * OI-538 Landing 4e-ii-a2-i: the weekly report's weight line, by the app's ONE weight-change rule (Nutrition History,
 * `_shared/weight_change.ts`; founder ruling (c)). The report covers the trailing 7 IST days (`istDatesEnding(7)`), so
 * the line says so; a change measured from an earlier weigh-in names that day. Both reads live here, not in
 * index.ts: a read error, or a thrown read, is "unavailable", never an empty week (the old 14-row read dropped its
 * error and printed "N/A").
 */
import { weighIns, weightChangeOver, weightChangeText } from "../_shared/weight_change.ts";

type WeightRow = { date?: unknown; weight_kg?: unknown };

export interface WeekWeights {
  windowRows: WeightRow[];
  anchorRows: WeightRow[];
  windowFailed: boolean;
  anchorFailed: boolean;
}

// deno-lint-ignore no-explicit-any
type Db = any;

async function readRows(build: () => PromiseLike<{ data: unknown; error: unknown }>): Promise<
  { rows: WeightRow[]; failed: boolean }
> {
  try {
    const { data, error } = await build();
    // A list is the only answer that can say "no weigh-in"; anything else (an error, null data) is a failed read.
    if (error || !Array.isArray(data)) return { rows: [], failed: true };
    return { rows: data as WeightRow[], failed: false };
  } catch {
    return { rows: [], failed: true };
  }
}

/**
 * The window's weigh-ins (one row per day, unique (user_id, date)) and the last one BEFORE it (any age; a
 * non-positive row is never one). Never throws.
 */
export async function readWeekWeights(sb: Db, userId: string, from: string, to: string): Promise<WeekWeights> {
  const [win, anchor] = await Promise.all([
    readRows(() =>
      sb
        .from("weight_logs")
        .select("date, weight_kg")
        .eq("user_id", userId)
        .gte("date", from)
        .lte("date", to)
        .order("date")
        .order("id")
        .limit(7)
    ),
    readRows(() =>
      sb
        .from("weight_logs")
        .select("date, weight_kg")
        .eq("user_id", userId)
        .lt("date", from)
        .gt("weight_kg", 0)
        .order("date", { ascending: false })
        .limit(1)
    ),
  ]);
  return { windowRows: win.rows, anchorRows: anchor.rows, windowFailed: win.failed, anchorFailed: anchor.failed };
}

/** The line under WEIGHT TREND in the report prompt. */
export function weeklyWeightLine(w: WeekWeights & { from: string; to: string }): string {
  const head = "Weight change over the last 7 days:";
  if (w.windowFailed || w.anchorFailed) return `${head} unavailable (the weigh-in read failed)`;
  const ins = weighIns([...w.anchorRows, ...w.windowRows]);
  const inside = ins.filter(([d]) => d >= w.from && d <= w.to);
  if (inside.length === 0) return `${head} no weigh-in in the last 7 days`;
  const wc = weightChangeOver(ins, w.from, w.to, 10);
  if (wc === null) return `${head} one weigh-in (${inside[0][1].toFixed(1)} kg), none earlier to compare`;
  if (wc.anchorKey) {
    return `Weight change since the last weigh-in before these 7 days (${wc.anchorKey}): ${weightChangeText(wc.change)}`;
  }
  return `${head} ${weightChangeText(wc.change)} (within the 7 days)`;
}
