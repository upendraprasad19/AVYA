/**
 * The app's "on target" rule for a day of eating, ported for the server (OI-538 Landing 4c, plan
 * docs/plans/2026-12-01-coach-parity-l4.md 4c; founder decision 3: "Nutrition on target" = on-target days over
 * complete days).
 *
 * The app judges a day in Nutrition History (lib/features/nutrition/services/nutrition_history.dart) over the
 * LOCAL `nlog_` rows, which on a restored device are built from the cloud `nutrition_logs` rows by the slot engine
 * (lib/core/services/sync/nutrition_slot_remote.dart, nutrition_slot_engine.dart). This file ports, in order:
 *
 *   1. the restore: `NslotCloudRow.fromJson` (a string `id`, a string `date`, a numeric `rev`, else the row is
 *      skipped), slot admission (`meal_type` one of breakfast / lunch / dinner / snacks), the winner per
 *      (date, meal_type) by the highest `rev`, then `toLocalEntries` (a legacy row with no `entries` = ONE entry
 *      holding the row's totals; a new row = one entry per `entries[]` element with a non-empty string `id`, its
 *      totals from `entries[].t`), then the restore clamp on each entry's five totals (`clampRestored`: whole numbers
 *      in [0, ceiling]);
 *   2. `countedRow` + `buildNutritionDays` (a strict day key; per day the sum of the five totals, non-numbers as 0;
 *      `logged` when any entry carries a meal type, which every restored entry does, or calories > 0);
 *   3. `TargetEntry.tryParse` + `TargetHistoryService.parse` / `targetFor` (lib/core/services/target_history_service.dart)
 *      and the History provider's day target (a calorie target <= 0 judges nothing);
 *   4. `dayStatusOf` / `isComplete` and the constants (25 % partial share, 300 kcal floor, 10 % band, 90 % protein).
 *
 * Stated divergences: the server reads only cloud rows, so a meal the phone has not pushed yet reads low; cloud
 * `date` columns are canonical, so the app's acceptance of odd keys (`int.tryParse` of a signed or hex part) never
 * arises here.
 *
 * Fixture shared with the Dart test: `_shared/testdata/on_target_fixture.json`.
 */

export const NSLOT_MEAL_TYPES: ReadonlySet<string> = new Set(["breakfast", "lunch", "dinner", "snacks"]);
export const PARTIAL_DAY_SHARE = 0.25;
export const PARTIAL_DAY_FLOOR_KCAL = 300;
export const ON_TARGET_CALORIE_BAND = 0.10;
export const ON_TARGET_PROTEIN_SHARE = 0.90;

export interface MealEntry {
  date: string;
  mealType: string;
  calories: number;
  protein: number;
  carbs: number;
  fat: number;
  fiber: number;
}

export interface NutritionDay {
  date: string;
  logged: boolean;
  calories: number;
  protein: number;
  carbs: number;
  fat: number;
  fiber: number;
}

export interface TargetEntry {
  from: string;
  calories: number;
  protein: number;
  carbs: number;
  fat: number;
}

export interface DayTarget {
  calories: number;
  protein: number;
  carbs: number;
  fat: number;
  assumed: boolean;
}

export type DayStatus =
  | "notLogged"
  | "inProgress"
  | "partial"
  | "logged"
  | "onTarget"
  | "lowProtein"
  | "under"
  | "over";

/** Dart `_n`: a number as a double, anything else 0. */
function n(v: unknown): number {
  return typeof v === "number" && Number.isFinite(v) ? v : 0;
}

/**
 * The restore clamp every restored entry passes through before it is stored
 * (`nutrition_slot_engine.dart:575,1259` -> `NutritionWriteService.clampRestoredNutritionRow` ->
 * `clampMealPayloadValues`, `nutrition_write_service.dart:254-273`): a non-number is 0, then clamped into
 * [0, ceiling], then rounded to a whole number (Dart `round()`, half away from zero; the value is >= 0 here).
 * So a cloud 64.9 g reads 65 g in the app, and a 20 000 kcal entry reads 15 000.
 */
export const RESTORE_CEILING = { calories: 15000, protein: 2000, carbs: 2000, fat: 2000, fiber: 500 } as const;

function clampRestored(v: unknown, ceiling: number): number {
  let x = n(v);
  if (x > ceiling) x = ceiling;
  if (x < 0) x = 0;
  return Math.round(x);
}

function restoredTotals(calories: unknown, protein: unknown, carbs: unknown, fat: unknown, fiber: unknown) {
  return {
    calories: clampRestored(calories, RESTORE_CEILING.calories),
    protein: clampRestored(protein, RESTORE_CEILING.protein),
    carbs: clampRestored(carbs, RESTORE_CEILING.carbs),
    fat: clampRestored(fat, RESTORE_CEILING.fat),
    fiber: clampRestored(fiber, RESTORE_CEILING.fiber),
  };
}

/** `parseDayKey`: ten characters, `YYYY-MM-DD`, a real calendar date. */
export function isDayKey(key: unknown): key is string {
  if (typeof key !== "string" || !/^\d{4}-\d{2}-\d{2}$/.test(key)) return false;
  const y = Number(key.slice(0, 4)), m = Number(key.slice(5, 7)), d = Number(key.slice(8, 10));
  const dt = new Date(Date.UTC(2000, 0, 1));
  dt.setUTCFullYear(y, m - 1, d);
  return dt.getUTCFullYear() === y && dt.getUTCMonth() === m - 1 && dt.getUTCDate() === d;
}

/** Calendar arithmetic on day keys (no time zone). */
export function addDays(key: string, days: number): string {
  const y = Number(key.slice(0, 4)), m = Number(key.slice(5, 7)), d = Number(key.slice(8, 10));
  const dt = new Date(Date.UTC(2000, 0, 1));
  dt.setUTCFullYear(y, m - 1, d + days); // years 0..99 stay literal (Date.UTC would map them to 19xx)
  const p = (x: number, w = 2) => String(x).padStart(w, "0");
  return `${p(dt.getUTCFullYear(), 4)}-${p(dt.getUTCMonth() + 1)}-${p(dt.getUTCDate())}`;
}

interface Winner {
  rev: number;
  row: Record<string, unknown>;
  date: string;
  mealType: string;
}

/** `nslotNormLoggedAt` (nutrition_slot_merge.dart): `logged_at` as comparable `YYYY-MM-DDTHH:MM:SS.mmm`, else "". */
export function normLoggedAt(v: unknown): string {
  if (typeof v !== "string" || v.length < 19) return "";
  const head = v.slice(0, 19);
  let frac = "";
  if (v.length > 19 && v[19] === ".") {
    let i = 20;
    while (i < v.length && v.charCodeAt(i) >= 48 && v.charCodeAt(i) <= 57) i++;
    frac = v.slice(20, i);
  }
  frac = frac.length >= 3 ? frac.slice(0, 3) : frac.padEnd(3, "0");
  return `${head}.${frac}`;
}

/**
 * The meal entries a set of cloud `nutrition_logs` rows restores to on the phone (steps 1 of the file comment).
 * A row needs `id` (non-empty string), `date` (string), `rev` (number) and an admitted `meal_type`.
 *
 * One entry id counts once per date, as the restore leaves it (B-pass seat B F1): inside one slot row the LAST entry
 * with an id wins (`cloudRows[entry_id] = e`, nutrition_slot_engine.dart), and an id held in two slots of one date keeps
 * the copy with the newer `logged_at` (`la`), the day pass `nslotDayPass` (a meal moved between slots keeps its
 * `entry_id`, and the two slot pushes are separate, so the cloud can briefly hold both copies). Stated divergence: on an
 * exact `logged_at` tie the app keeps the larger content SIGNATURE (a v5 uuid of the canonical text), the port the
 * larger totals text; two different contents with one `logged_at` need two writes in the same millisecond (every app
 * writer of a meal stamps `logged_at` anew). A legacy row's synthetic id is unique per row and never collides.
 */
export function mealEntriesOfCloudRows(rows: ReadonlyArray<unknown>): MealEntry[] {
  const winners = new Map<string, Winner>();
  for (const raw of rows) {
    if (raw === null || typeof raw !== "object" || Array.isArray(raw)) continue;
    const r = raw as Record<string, unknown>;
    const id = r.id, date = r.date, rev = r.rev;
    if (typeof id !== "string" || id.length === 0 || typeof date !== "string" || typeof rev !== "number") continue;
    const mealType = r.meal_type === null || r.meal_type === undefined ? "" : String(r.meal_type);
    if (!NSLOT_MEAL_TYPES.has(mealType)) continue;
    const day = date.length >= 10 ? date.slice(0, 10) : date;
    const k = `${day}|${mealType}`;
    const prev = winners.get(k);
    if (!prev || rev > prev.rev) winners.set(k, { rev, row: r, date: day, mealType });
  }
  const out: MealEntry[] = [];
  // date -> entry id -> the copy kept so far (the day pass).
  const byDay = new Map<string, Map<string, { entry: MealEntry; loggedAt: string; text: string }>>();
  for (const w of winners.values()) {
    const entries = w.row.entries;
    if (!Array.isArray(entries)) {
      out.push({
        date: w.date,
        mealType: w.mealType,
        ...restoredTotals(w.row.total_calories, w.row.total_protein, w.row.total_carbs, w.row.total_fat, w.row.total_fiber),
      });
      continue;
    }
    // Inside one row the last entry with an id wins.
    const inRow = new Map<string, Record<string, unknown>>();
    for (const e of entries) {
      if (e === null || typeof e !== "object" || Array.isArray(e)) continue;
      const entry = e as Record<string, unknown>;
      if (typeof entry.id !== "string" || entry.id.length === 0) continue;
      inRow.set(entry.id, entry);
    }
    let day = byDay.get(w.date);
    if (!day) byDay.set(w.date, day = new Map());
    for (const [eid, entry] of inRow) {
      const t = entry.t !== null && typeof entry.t === "object" && !Array.isArray(entry.t)
        ? entry.t as Record<string, unknown>
        : {};
      const me: MealEntry = {
        date: w.date,
        mealType: w.mealType,
        ...restoredTotals(t.calories, t.protein, t.carbs, t.fat, t.fiber),
      };
      const cand = {
        entry: me,
        loggedAt: normLoggedAt(entry.la),
        text: `${me.calories}|${me.protein}|${me.carbs}|${me.fat}|${me.fiber}`,
      };
      const prev = day.get(eid);
      if (
        !prev || cand.loggedAt > prev.loggedAt || (cand.loggedAt === prev.loggedAt && cand.text > prev.text)
      ) day.set(eid, cand);
    }
  }
  for (const day of byDay.values()) for (const c of day.values()) out.push(c.entry);
  return out;
}

/** `buildNutritionDays`: one day per IST date key in [fromDay, toDay], a day with no entry not logged. */
export function nutritionDays(entries: ReadonlyArray<MealEntry>, fromDay: string, toDay: string): NutritionDay[] {
  if (!isDayKey(fromDay) || !isDayKey(toDay) || toDay < fromDay) return [];
  const acc = new Map<string, NutritionDay & { meal: boolean }>();
  for (const e of entries) {
    if (!isDayKey(e.date) || e.date < fromDay || e.date > toDay) continue;
    let a = acc.get(e.date);
    if (!a) {
      a = { date: e.date, logged: false, calories: 0, protein: 0, carbs: 0, fat: 0, fiber: 0, meal: false };
      acc.set(e.date, a);
    }
    a.calories += e.calories;
    a.protein += e.protein;
    a.carbs += e.carbs;
    a.fat += e.fat;
    a.fiber += e.fiber;
    a.meal = true; // every restored entry carries its slot as meal_type (a String)
  }
  const out: NutritionDay[] = [];
  for (let d = fromDay; d <= toDay; d = addDays(d, 1)) {
    const a = acc.get(d);
    if (!a) {
      out.push({ date: d, logged: false, calories: 0, protein: 0, carbs: 0, fat: 0, fiber: 0 });
      continue;
    }
    out.push({
      date: d,
      logged: a.meal || a.calories > 0,
      calories: a.calories,
      protein: a.protein,
      carbs: a.carbs,
      fat: a.fat,
      fiber: a.fiber,
    });
  }
  return out;
}

/** Dart `num.round()`: half away from zero. */
function dartRound(x: number): number {
  return x < 0 ? -Math.round(-x) : Math.round(x);
}

/** `TargetHistoryService.parse`: `TargetEntry.tryParse` per element, malformed skipped, sorted by `from`. */
export function parseTargetHistory(raw: unknown): TargetEntry[] {
  if (!Array.isArray(raw)) return [];
  const out: TargetEntry[] = [];
  for (const e of raw) {
    if (e === null || typeof e !== "object" || Array.isArray(e)) continue;
    const m = e as Record<string, unknown>;
    if (typeof m.from !== "string" || m.from.length !== 10) continue;
    const { calories, protein, carbs, fat } = m;
    if (
      typeof calories !== "number" || typeof protein !== "number" || typeof carbs !== "number" ||
      typeof fat !== "number"
    ) continue;
    out.push({
      from: m.from,
      calories: dartRound(calories),
      protein: dartRound(protein),
      carbs: dartRound(carbs),
      fat: dartRound(fat),
    });
  }
  // Stable sort by code unit (Dart compareTo on strings). No dedupe by `from` (the app's merge picks the winner by
  // `compareRank`): every cloud writer (`merge_target_history`, migration 190, over `mergedHistories` / `reconcile`)
  // stores one entry per `from`, so the cloud list never holds two (round 2 R2B F5, read, not tested).
  return out.map((e, i) => ({ e, i }))
    .sort((a, b) => (a.e.from < b.e.from ? -1 : a.e.from > b.e.from ? 1 : a.i - b.i))
    .map((x) => x.e);
}

/** The app's history cap (`TargetHistoryService.maxEntries`). */
export const TARGET_HISTORY_MAX_ENTRIES = 400;

/**
 * The history the app holds after a restore (`TargetHistoryService.mergedHistories`, hermes 4c HB F4): entries dated
 * after `todayKey` dropped (a clock-ahead device's entry is not the app's yet), the newest `maxEntries` kept. Input is
 * `parseTargetHistory`'s sorted list.
 */
export function historyAsOf(entries: ReadonlyArray<TargetEntry>, todayKey: string): TargetEntry[] {
  const kept = entries.filter((e) => e.from <= todayKey);
  return kept.length > TARGET_HISTORY_MAX_ENTRIES ? kept.slice(kept.length - TARGET_HISTORY_MAX_ENTRIES) : kept;
}

/** `targetFor`: the last entry with `from <= day`; before the first, the first with `assumed`. */
export function targetFor(day: string, entries: ReadonlyArray<TargetEntry>): { entry: TargetEntry; assumed: boolean } | null {
  if (entries.length === 0) return null;
  let hit: TargetEntry | null = null;
  for (const e of entries) {
    if (e.from <= day) hit = e;
    else break;
  }
  if (hit) return { entry: hit, assumed: false };
  return { entry: entries[0], assumed: true };
}

/** The History provider's `targetOf`: a calorie target <= 0 judges nothing. */
export function dayTargetOf(day: string, entries: ReadonlyArray<TargetEntry>): DayTarget | null {
  const hit = targetFor(day, entries);
  if (!hit || hit.entry.calories <= 0) return null;
  return {
    calories: hit.entry.calories,
    protein: hit.entry.protein,
    carbs: hit.entry.carbs,
    fat: hit.entry.fat,
    assumed: hit.assumed,
  };
}

/** `dayStatusOf` (nutrition_history.dart). */
export function dayStatusOf(day: NutritionDay, target: DayTarget | null, todayKey: string): DayStatus {
  if (!day.logged) return "notLogged";
  if (day.date === todayKey) return "inProgress";
  const floor = target === null ? PARTIAL_DAY_FLOOR_KCAL : target.calories * PARTIAL_DAY_SHARE;
  if (day.calories < floor) return "partial";
  if (target === null) return "logged";
  const band = target.calories * ON_TARGET_CALORIE_BAND;
  const diff = day.calories - target.calories;
  if (diff > band) return "over";
  if (diff < -band) return "under";
  if (day.protein >= target.protein * ON_TARGET_PROTEIN_SHARE) return "onTarget";
  return "lowProtein";
}

/** `DayStatus.isComplete`: a full day of eating. */
export function isComplete(status: DayStatus): boolean {
  return status === "logged" || status === "onTarget" || status === "lowProtein" || status === "under" ||
    status === "over";
}

export interface JudgedDay {
  day: NutritionDay;
  target: DayTarget | null;
  status: DayStatus;
}

export function judgeDays(days: ReadonlyArray<NutritionDay>, entries: ReadonlyArray<TargetEntry>, todayKey: string): JudgedDay[] {
  return days.map((d) => {
    const t = dayTargetOf(d.date, entries);
    return { day: d, target: t, status: dayStatusOf(d, t, todayKey) };
  });
}

/**
 * Founder decision 3: on-target days over the complete days that HAVE a target. `null` when no such day (never 0).
 */
export function onTargetShare(judged: ReadonlyArray<JudgedDay>): { onTarget: number; judged: number } | null {
  let on = 0, total = 0;
  for (const j of judged) {
    if (!isComplete(j.status) || j.target === null) continue;
    total++;
    if (j.status === "onTarget") on++;
  }
  return total === 0 ? null : { onTarget: on, judged: total };
}

/** Averages over complete days only; `null` per metric when there is no complete day. */
export function completeDayAverages(judged: ReadonlyArray<JudgedDay>): {
  days: number;
  calories: number | null;
  protein: number | null;
  carbs: number | null;
  fat: number | null;
  fiber: number | null;
} {
  const full = judged.filter((j) => isComplete(j.status));
  if (full.length === 0) return { days: 0, calories: null, protein: null, carbs: null, fat: null, fiber: null };
  const avg = (f: (d: NutritionDay) => number) => full.reduce((s, j) => s + f(j.day), 0) / full.length;
  return {
    days: full.length,
    calories: avg((d) => d.calories),
    protein: avg((d) => d.protein),
    carbs: avg((d) => d.carbs),
    fat: avg((d) => d.fat),
    fiber: avg((d) => d.fiber),
  };
}

/**
 * A window of days as the app's Nutrition History judges it (OI-538 Landing 4c, the coach's nutrition tools): the
 * cloud rows through the restore's admission and totals, each day judged against the target in force on it.
 * `targetsUnavailable` (the profile read failed): no day can be judged and "complete" cannot be told from "partial",
 * so `judged`, `completeDays`, `averages` and `compliance` are `null` and only the logged days and their totals stand.
 */
export interface NutritionWindow {
  /** Every day of [fromDay, toDay] with at least one meal, oldest first. */
  logged: NutritionDay[];
  /** Every day of the window with its target and status; `null` when the targets are unavailable. */
  judged: JudgedDay[] | null;
  completeDays: number | null;
  averages: ReturnType<typeof completeDayAverages> | null;
  compliance: { onTarget: number; judged: number } | null;
  targetsUnavailable: boolean;
}

export function nutritionWindow(
  rows: ReadonlyArray<unknown>,
  targetHistory: unknown,
  targetsUnavailable: boolean,
  fromDay: string,
  toDay: string,
  todayKey: string,
): NutritionWindow {
  const days = nutritionDays(mealEntriesOfCloudRows(rows), fromDay, toDay);
  const logged = days.filter((d) => d.logged);
  if (targetsUnavailable) {
    return { logged, judged: null, completeDays: null, averages: null, compliance: null, targetsUnavailable: true };
  }
  const judged = judgeDays(days, historyAsOf(parseTargetHistory(targetHistory), todayKey), todayKey);
  const averages = completeDayAverages(judged);
  return {
    logged,
    judged,
    completeDays: averages.days,
    averages,
    compliance: onTargetShare(judged),
    targetsUnavailable: false,
  };
}
