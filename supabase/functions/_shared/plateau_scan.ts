// supabase/functions/_shared/plateau_scan.ts
//
// The app's ONE plateau definition on the server (OI-538 Landing 4d-ii, diagnose 7b3e9d; founder ruling (g),
// 2026-11-30): `PlateauScan.flatCompoundLifts(recentWithinDays: 14)` as the coach's plateau insight calls it
// (`pattern_detector.dart` `_plateauDetector`), over the exercise logs the app would hold after restoring the same
// cloud rows. Readers: `weekly-report` (its tone line); 4d-iii's plateau push.
//
// Ported, each from the app file named:
// - the restore (`sync_workout.dart` `_restoreExerciseLogs` + `exlog_restore_rules.dart`): rows read newest first
//   (`completed_at desc, created_at desc, id desc`, nulls last, as the sync-domain restore reads them);
//   `selectLiveSummaries` (one live row per `workout_log_id|exercise_id`, the winner by `_beats` at microsecond
//   precision, groups in first-seen order); the day = the date whose v5 id is the `workout_log_id`, else the IST date
//   of `completed_at`, else today; one Hive row per (day, lower-cased trimmed name), the first group in order wins
//   (the restore writes only when the key is absent); the per-set join `<workout_log_id>|<exercise_id ?? name>` against
//   set rows keyed `<workout_log_id>|<exercise_id ?? "">`, cut by `rankedSetRows` (`_shared/set_rows.ts`).
//   The sign-in single-call bundle reads oldest first, so on a cross-group key collision the app's winner can depend
//   on the restore path; the server follows the sync-domain order (stated).
// - `e1rm.dart` `sessionMaxE1rm` (best Epley over the sets with a positive weight; else the top-level weight with the
//   summary's CUMULATIVE reps); `e1rm_history.dart` `buildE1rmByDate` (exact stored name, a row dated on or after
//   today-63, NO upper bound: a log the coach moved forward counts, as in the app).
// - `plateau_scan.dart`: >= 3 sessions spanning >= 28 days, `isFlat` ((max-min)/max <= 5 %), the recency cut (last
//   session on or after today-14), the compound test (`ExerciseRepository.isCompoundByExactName`: the first ACTIVE
//   library row whose trimmed lower-cased name matches, else the first whose `name_aliases` lists it, ordered by `id`;
//   an element of its types equal to "compound", case-insensitive), the readiness gate (`fatiguePresent`: >= 3
//   check-ins dated on or after today-14, no upper bound, a strict majority not green; axes as
//   `ReadinessCheckin.fromMap` coerces them).
// - `pattern_detector.dart`: the insight is empty under fatigue (`readinessEnabled`, default ON on the server);
//   `pickPlateauLift` order (span desc, then a plain code-unit name compare); the notice text.
//
// Stated divergences: the server reads only the window's `workout_log_id`s (today-63 .. today+400) and the
// missing-date bucket, so a row under any other id never reaches it; a community-only lift is never compound (the
// cloud library holds bundled rows only); a failed or cut read is `unavailable` (the app falls back to summaries
// when its per-set read fails: the server is quieter).

import { dartInstantMicros, dartTryParseMicros } from "./dart_datetime.ts";
import { chunkIds, DAY_MAP_FUTURE_DAYS, buildDayMap, windowLogIds } from "./exercise_day.ts";
import { istDateStr } from "./ist_date.ts";
import { fetchAllPages } from "./paged_fetch.ts";
import { fetchPagesBounded } from "./paged_fetch_bounded.ts";
import { fetchWleWindow } from "./wle_window_read.ts";
import { appSetOf, type AppSet, type CloudSetRow, rankedSetRows, setGroupKeyOf } from "./set_rows.ts";

export const PLATEAU_WINDOW_DAYS = 63;
export const PLATEAU_MIN_SESSIONS = 3;
export const PLATEAU_MIN_SPAN_DAYS = 28;
export const PLATEAU_FLAT_REL_RANGE = 0.05;
export const PLATEAU_RECENT_DAYS = 14;
export const READINESS_WINDOW_DAYS = 14;
export const READINESS_MIN_CHECKINS = 3;

export interface SummaryRow {
  id?: string | number | null;
  workout_log_id?: string | null;
  exercise_id?: string | null;
  exercise_name?: string | null;
  set_number?: unknown;
  reps?: unknown;
  weight_kg?: unknown;
  completed_at?: string | null;
  created_at?: string | null;
  deleted_at?: string | null;
  // Read by the PR value rule (OI-538 4e-i-a, `pr_value.ts`); the plateau scan never reads them.
  logging_type?: unknown;
  is_pr?: unknown;
  duration_seconds?: unknown;
  distance_km?: unknown;
}

export interface LibraryRow {
  id: string;
  name?: string | null;
  name_aliases?: unknown;
  exercise_types?: unknown;
  /** An approved community exercise (`user_custom_exercises`): a name only, no type (B-pass 4d-ii seat A F2). */
  community?: boolean;
}

export interface ReadinessRow {
  date?: unknown;
  sleep?: unknown;
  soreness?: unknown;
  energy?: unknown;
}

/**
 * One exercise log as the app's Hive row holds it after the restore (`sync_workout.dart` `_restoreExerciseLogs`,
 * `:1080-1156`): the fields the plateau scan reads (`weight_kg`, `reps_completed`, `sets`) and, since OI-538 4e-i-a,
 * the ones the PR value rule reads (`_shared/pr_value.ts`).
 */
export interface RestoredLog {
  exercise_name: string;
  date: string;
  weight_kg?: number;
  reps_completed?: unknown;
  sets?: AppSet[];
  /** `map['logging_type'] ?? 'weight_reps'` (a null column is `weight_reps`). */
  logging_type: unknown;
  /** `map['is_pr'] ?? false`. */
  is_pr: unknown;
  /** `completedAt` as the restore stamps it (`map['completed_at'] ?? ''`). */
  created_at: unknown;
  /** The raw value, only when the column is not null. */
  set_number?: unknown;
  /** The raw value, only when the column is not null. */
  duration_seconds?: unknown;
  /** A number, only when the column is not null. */
  distance_km?: number;
}

/** The fields the e1RM scan reads (a restored log, or a hand-built one in a test). */
export type E1rmLog = Pick<RestoredLog, "exercise_name" | "date" | "weight_kg" | "reps_completed" | "sets">;

export interface PlateauLift {
  name: string;
  sessions: number;
  spanDays: number;
  /** >= 3 sessions spanning >= 28 days in the window. */
  evaluated: boolean;
  /** evaluated AND flat, before the recency cut and the readiness gate. */
  flatRaw: boolean;
  lastDate: string;
  compound: boolean;
  /** The highest per-session best Epley e1RM in the window, kg. */
  bestE1rm: number;
}

/** `FlatLift` (`plateau_scan.dart`). */
export interface FlatLift {
  name: string;
  sessions: number;
  spanDays: number;
  bestE1rm: number;
  lastDate: string;
}

export type PlateauScanResult =
  | { status: "ok"; fatigue: boolean; lifts: PlateauLift[]; flat: FlatLift[] }
  | { status: "unavailable"; reason: string };

const ONE_DAY_MS = 24 * 60 * 60 * 1000;

/** The IST date key `n` days after `date` (negative = before). */
export function istDatePlus(date: string, n: number): string {
  // IST noon of `date`, plus whole days (IST has no DST), read back as an IST date key.
  return istDateStr(new Date(Date.parse(`${date}T12:00:00+05:30`) + n * ONE_DAY_MS));
}

/** Whole days from `a` to `b` (IST date keys); the app's `DateTime.parse(..).difference(..).inDays` (IST has no DST). */
export function daysBetween(a: string, b: string): number {
  return Math.round((Date.parse(`${b}T00:00:00Z`) - Date.parse(`${a}T00:00:00Z`)) / ONE_DAY_MS);
}

function compareDescNullsLast(a: number | string | null, b: number | string | null): number {
  if (a === null && b === null) return 0;
  if (a === null) return 1;
  if (b === null) return -1;
  return a < b ? 1 : a > b ? -1 : 0;
}

function instantOrNull(v: unknown): number | null {
  return typeof v === "string" ? dartInstantMicros(v) : null;
}

/** The sync-domain restore's read order: `completed_at desc, created_at desc, id desc`, nulls last. */
export function restoreReadOrder(rows: SummaryRow[]): SummaryRow[] {
  return [...rows].sort((a, b) =>
    compareDescNullsLast(instantOrNull(a.completed_at), instantOrNull(b.completed_at)) ||
    compareDescNullsLast(instantOrNull(a.created_at), instantOrNull(b.created_at)) ||
    compareDescNullsLast(a.id ?? null, b.id ?? null)
  );
}

function countOf(r: SummaryRow): number {
  return typeof r.set_number === "number" && Number.isFinite(r.set_number) ? Math.trunc(r.set_number) : 0;
}

/** `_beats` (`exlog_restore_rules.dart`). */
function beats(a: SummaryRow, b: SummaryRow): boolean {
  let c = countOf(a) - countOf(b);
  if (c !== 0) return c > 0;
  c = dartInstantMicros(a.completed_at) - dartInstantMicros(b.completed_at);
  if (c !== 0) return c > 0;
  c = dartInstantMicros(a.created_at) - dartInstantMicros(b.created_at);
  if (c !== 0) return c > 0;
  const ai = typeof a.id === "string" ? a.id : "";
  const bi = typeof b.id === "string" ? b.id : "";
  return ai > bi;
}

/** `selectLiveSummaries`: live rows, one per `workout_log_id|exercise_id` (name when no id), first-seen order. */
export function selectLiveSummaries(rows: SummaryRow[]): SummaryRow[] {
  const best = new Map<string, SummaryRow>();
  const order: string[] = [];
  for (const m of rows) {
    if (m.deleted_at != null) continue;
    const key = `${m.workout_log_id ?? ""}|${m.exercise_id ?? m.exercise_name ?? ""}`;
    const cur = best.get(key);
    if (cur === undefined) {
      best.set(key, m);
      order.push(key);
    } else if (beats(m, cur)) {
      best.set(key, m);
    }
  }
  return order.map((k) => best.get(k)!);
}

/**
 * The exercise logs the app holds after `_restoreExerciseLogs` over `summaries` and `sets` (rows in any order: they
 * are put in the restore's read order here). `dayMap` = `buildDayMap`; `today` = the IST date key the restore would
 * fall back to for a row with no readable `completed_at`.
 */
export function restoredExerciseLogs(
  summaries: SummaryRow[],
  sets: CloudSetRow[],
  dayMap: Map<string, string>,
  today: string,
): RestoredLog[] {
  const setsByGroup = new Map<string, CloudSetRow[]>();
  for (const s of sets) {
    const k = setGroupKeyOf(s);
    const list = setsByGroup.get(k);
    if (list) list.push(s);
    else setsByGroup.set(k, [s]);
  }
  const out: RestoredLog[] = [];
  const written = new Set<string>();
  for (const row of selectLiveSummaries(restoreReadOrder(summaries))) {
    const name = typeof row.exercise_name === "string" ? row.exercise_name : "";
    let day = row.workout_log_id ? dayMap.get(row.workout_log_id) : undefined;
    if (day === undefined) {
      // `DateTime.parse(completed_at)`, else (empty or unparseable) the restore's `DateTime.now()` = today.
      const t = typeof row.completed_at === "string" && row.completed_at !== ""
        ? dartTryParseMicros(row.completed_at)
        : null;
      day = t === null ? today : istDateStr(new Date(Math.floor(t / 1000)));
    }
    const hiveKey = `${day}|${name.toLowerCase().trim()}`;
    if (written.has(hiveKey)) continue; // the restore writes only an absent key
    written.add(hiveKey);
    out.push(restoredLogOf(row, setsByGroup.get(`${row.workout_log_id ?? ""}|${row.exercise_id ?? name}`), day));
  }
  return out;
}

/**
 * ONE summary row as `_restoreExerciseLogs` writes it into the Hive row (`sync_workout.dart:1080-1156`), given its
 * joined set rows (`<workout_log_id>|<exercise_id ?? name>`, any order) and its day. The caller decides the day and
 * the one-row-per-key rule (`restoredExerciseLogs`).
 */
export function restoredLogOf(row: SummaryRow, joined: CloudSetRow[] | undefined, day: string): RestoredLog {
  const name = typeof row.exercise_name === "string" ? row.exercise_name : "";
  const log: RestoredLog = {
    exercise_name: name,
    date: day,
    logging_type: row.logging_type ?? "weight_reps",
    is_pr: row.is_pr ?? false,
    created_at: row.completed_at ?? "",
  };
  if (typeof row.weight_kg === "number") log.weight_kg = row.weight_kg;
  if (row.reps != null) log.reps_completed = row.reps;
  if (row.set_number != null) log.set_number = row.set_number;
  if (row.duration_seconds != null) log.duration_seconds = row.duration_seconds;
  if (typeof row.distance_km === "number") log.distance_km = row.distance_km;
  if (joined && joined.length > 0) {
    log.sets = rankedSetRows(joined, countOf(row)).map(appSetOf);
  }
  return log;
}

function toDouble(v: unknown): number | null {
  if (typeof v === "number") return Number.isFinite(v) ? v : null;
  if (typeof v === "string") {
    const t = v.trim();
    if (t === "" || !/^[+-]?(\d+\.?\d*|\.\d+)([eE][+-]?\d+)?$/.test(t)) return null;
    return parseFloat(t);
  }
  return null;
}

function toInt(v: unknown): number | null {
  if (typeof v === "number") return Number.isFinite(v) ? Math.trunc(v) : null;
  if (typeof v === "string") {
    const t = v.trim();
    return /^[+-]?\d+$/.test(t) ? parseInt(t, 10) : null;
  }
  return null;
}

/** `sessionMaxE1rm` (`e1rm.dart`): best Epley over the sets; else the top-level weight; null with no positive load. */
export function sessionMaxE1rm(log: E1rmLog): number | null {
  let best = 0;
  if (Array.isArray(log.sets)) {
    for (const s of log.sets as unknown as Record<string, unknown>[]) {
      if (s === null || typeof s !== "object") continue;
      const w = toDouble(s.weight_kg);
      if (w === null || w <= 0) continue;
      const reps = toInt(s.reps_completed ?? s.reps) ?? 0;
      const e = reps > 0 ? w * (1 + reps / 30.0) : w;
      if (e > best) best = e;
    }
  }
  if (best <= 0) {
    const w = toDouble(log.weight_kg);
    if (w === null || w <= 0) return null;
    const reps = toInt(log.reps_completed) ?? 0;
    best = reps > 0 ? w * (1 + reps / 30.0) : w;
  }
  return best > 0 ? best : null;
}

/** `buildE1rmByDate` (`e1rm_history.dart`): exact name -> (date -> the day's best e1RM), dates on/after `cutoff`. */
export function buildE1rmByDate(logs: E1rmLog[], cutoff: string): Map<string, Map<string, number>> {
  const byExercise = new Map<string, Map<string, number>>();
  for (const log of logs) {
    if (log.date < cutoff) continue;
    const e = sessionMaxE1rm(log);
    if (e === null) continue;
    let dated = byExercise.get(log.exercise_name);
    if (!dated) byExercise.set(log.exercise_name, dated = new Map());
    const prev = dated.get(log.date);
    if (prev === undefined || e > prev) dated.set(log.date, e);
  }
  return byExercise;
}

/** `PlateauScan.isFlat`. */
export function isFlat(values: number[]): boolean {
  if (values.length === 0) return false;
  let lo = values[0], hi = values[0];
  for (const v of values) {
    if (v < lo) lo = v;
    if (v > hi) hi = v;
  }
  if (hi <= 0) return false;
  return (hi - lo) / hi <= PLATEAU_FLAT_REL_RANGE;
}

function fieldContains(field: unknown, value: string): boolean {
  const v = value.toLowerCase();
  if (Array.isArray(field)) return field.some((e) => String(e).toLowerCase() === v);
  return typeof field === "string" && field.toLowerCase() === v;
}

/** `ExerciseRepository.getByExactName` over the active cloud library (rows ordered by `id`). */
export function libraryRowByExactName(name: string, library: LibraryRow[]): LibraryRow | null {
  const target = name.trim().toLowerCase();
  if (target === "") return null;
  const rows = [...library].sort((a, b) => (a.id < b.id ? -1 : a.id > b.id ? 1 : 0));
  for (const r of rows) {
    if (typeof r.name === "string" && r.name.trim().toLowerCase() === target) return r;
  }
  for (const r of rows) {
    if (Array.isArray(r.name_aliases) && r.name_aliases.some((a) => String(a).trim().toLowerCase() === target)) {
      return r;
    }
  }
  return null;
}

/**
 * `ExerciseRepository.isCompoundByExactName`. The app's exercise box also holds the approved community rows (keyed by
 * their UUID, no `exercise_type`), and its exact-name lookup takes the first row in key order: a community row whose
 * UUID starts with a digit is read before the bundled `E...` row and makes the lift not compound. The server cannot see
 * a device's key order, so a name an approved community row carries is never compound here: equal to the app, or
 * quieter (B-pass 4d-ii seat A F2).
 */
export function isCompoundByExactName(name: string, library: LibraryRow[]): boolean {
  const target = name.trim().toLowerCase();
  if (library.some((r) => r.community === true && typeof r.name === "string" && r.name.trim().toLowerCase() === target)) {
    return false;
  }
  // A community row past this point names another lift and carries no aliases: the lookup cannot pick it.
  const row = libraryRowByExactName(name, library);
  return row !== null && fieldContains(row.exercise_types, "compound");
}

/** `ReadinessCheckin._axis`: a number truncates, text parses as an int, anything else is 1; clamped to [0, 2]. */
export function readinessAxis(v: unknown): number {
  let n: number;
  if (typeof v === "number") n = Number.isFinite(v) ? Math.trunc(v) : 1;
  else {
    const t = String(v).trim();
    if (/^[+-]?\d+$/.test(t)) n = parseInt(t, 10);
    else if (/^[+-]?0x[0-9a-f]+$/i.test(t)) n = parseInt(t.replace(/^([+-]?)0x/i, "$1"), 16);
    else n = 1;
  }
  return n < 0 ? 0 : n > 2 ? 2 : n;
}

/** `PlateauScan.fatiguePresent` over the readiness rows the restore writes (one per date). */
export function fatiguePresent(rows: ReadinessRow[], today: string): boolean {
  const cutoff = istDatePlus(today, -READINESS_WINDOW_DAYS);
  const seen = new Set<string>();
  let n = 0, flagged = 0;
  for (const r of rows) {
    if (typeof r.date !== "string") continue;
    if (seen.has(r.date)) continue; // one Hive row per date (local wins)
    seen.add(r.date);
    if (r.date === "" || r.date < cutoff) continue;
    n++;
    let flags = 0;
    if (readinessAxis(r.sleep) >= 2) flags++;
    if (readinessAxis(r.soreness) >= 2) flags++;
    if (readinessAxis(r.energy) >= 2) flags++;
    if (flags >= 1) flagged++; // yellow or red: not green
  }
  return n >= READINESS_MIN_CHECKINS && flagged * 2 > n;
}

/** `pickPlateauLift`'s order: the longest span first, ties by a plain code-unit name compare. */
export function comparePlateauLifts(a: { spanDays: number; name: string }, b: { spanDays: number; name: string }) {
  const c = b.spanDays - a.spanDays;
  if (c !== 0) return c;
  return a.name < b.name ? -1 : a.name > b.name ? 1 : 0;
}

/** The scan over restored logs: every lift with an e1RM session in the window, and the insight's flat list. */
export function plateauScanOf(input: {
  logs: RestoredLog[];
  library: LibraryRow[];
  readiness: ReadinessRow[];
  today: string;
}): { status: "ok"; fatigue: boolean; lifts: PlateauLift[]; flat: FlatLift[] } {
  const cutoff = istDatePlus(input.today, -PLATEAU_WINDOW_DAYS);
  const recentCutoff = istDatePlus(input.today, -PLATEAU_RECENT_DAYS);
  const lifts: PlateauLift[] = [];
  for (const [name, dated] of buildE1rmByDate(input.logs, cutoff)) {
    const dates = [...dated.keys()].sort();
    const values = dates.map((d) => dated.get(d)!);
    const spanDays = daysBetween(dates[0], dates[dates.length - 1]);
    const evaluated = dates.length >= PLATEAU_MIN_SESSIONS && spanDays >= PLATEAU_MIN_SPAN_DAYS;
    lifts.push({
      name,
      sessions: dates.length,
      spanDays,
      evaluated,
      flatRaw: evaluated && isFlat(values),
      lastDate: dates[dates.length - 1],
      compound: isCompoundByExactName(name, input.library),
      bestE1rm: values.reduce((a, b) => (a > b ? a : b)),
    });
  }
  lifts.sort(comparePlateauLifts);
  const fatigue = fatiguePresent(input.readiness, input.today);
  const flat: FlatLift[] = fatigue ? [] : lifts
    .filter((l) => l.compound && l.flatRaw && l.lastDate >= recentCutoff)
    .map((l) => ({
      name: l.name,
      sessions: l.sessions,
      spanDays: l.spanDays,
      bestE1rm: l.bestE1rm,
      lastDate: l.lastDate,
    }));
  return { status: "ok", fatigue, lifts, flat };
}

/** `plateauInsightFor(lift).userMessage` (`pattern_detector.dart`), the app's notice text. */
export function plateauNoticeText(lift: FlatLift): string {
  const weeks = Math.floor(lift.spanDays / 7);
  const best = Math.round(lift.bestE1rm * 2) / 2;
  const bestText = Number.isInteger(best) ? best.toFixed(0) : String(best);
  return `${lift.name}: no real progress over your last ${weeks} weeks (est. 1RM ~${bestText} kg). Time to adjust!`;
}

// ---------------------------------------------------------------------------------------------------------------
// Reads. Each failure or cut read makes the whole result `unavailable` (never a partial scan).

export const SUMMARY_COLUMNS =
  "id, workout_log_id, exercise_id, exercise_name, set_number, reps, weight_kg, completed_at, created_at, deleted_at";
export const SET_COLUMNS = "id, workout_log_id, exercise_id, set_number, weight_kg, reps, duration_secs, distance_km";

// deno-lint-ignore no-explicit-any
type Db = any;

/**
 * The read's own label from a paged-fetch error (`paged_fetch_bounded[plateau_scan:sets#2]: ...`), never the message:
 * a PostgREST message can echo row data (B-pass 4d-ii seat A F4).
 */
export function readLabelOf(e: unknown): string {
  if (!(e instanceof Error)) return "error";
  return /^paged_fetch(?:_bounded)?\[(plateau_scan:[\w:#-]+)\]:/.exec(e.message)?.[1] ?? e.name;
}

/**
 * The rows the compound test reads: the active cloud library, and the approved community exercises' names (the app's
 * exercise box holds both). Read ONCE per run; `null` on a failed read.
 */
export async function loadActiveLibrary(db: Db): Promise<LibraryRow[] | null> {
  try {
    const [library, community] = await Promise.all([
      fetchAllPages<LibraryRow>(
        () => db.from("exercise_library").select("id, name, name_aliases, exercise_types").eq("is_active", true),
        { orderBy: "id", label: "plateau_scan:library" },
      ),
      fetchAllPages<{ id: string; name?: string | null }>(
        () => db.from("user_custom_exercises").select("id, name").eq("approved_for_library", true),
        { orderBy: "id", label: "plateau_scan:community" },
      ),
    ]);
    return [...library, ...community.map((r) => ({ id: r.id, name: r.name, community: true }))];
  } catch (e) {
    console.error(`[plateau_scan] library read failed: ${readLabelOf(e)}`);
    return null;
  }
}

/** The scan's dates: today-63 through today + `DAY_MAP_FUTURE_DAYS` (the day map's own reach). */
export function plateauScanDates(today: string): string[] {
  const out: string[] = [];
  const last = istDatePlus(today, DAY_MAP_FUTURE_DAYS);
  for (let d = istDatePlus(today, -PLATEAU_WINDOW_DAYS); d <= last; d = istDatePlus(d, 1)) out.push(d);
  return out;
}

/** Reads one user's rows and runs the scan. `library` = `loadActiveLibrary` (`null` = unavailable). */
export async function loadPlateauScan(
  db: Db,
  userId: string,
  today: string,
  library: LibraryRow[] | null,
  opts: { maxPages?: number } = {},
): Promise<PlateauScanResult> {
  // An empty library cannot be a correct answer (every lift would read "not compound"): unavailable, so the caller's
  // warn line fires (B-pass 4d-ii seat A F5).
  if (library === null || !library.some((r) => r.community !== true)) return { status: "unavailable", reason: "library" };
  const maxPages = opts.maxPages ?? 10;
  const dates = plateauScanDates(today);
  try {
    const summaries = await fetchWleWindow<SummaryRow>(
      (ids, withCount) =>
        db.from("workout_log_exercises")
          .select(SUMMARY_COLUMNS, withCount ? { count: "exact" } : undefined)
          .eq("user_id", userId)
          .in("workout_log_id", ids)
          .is("deleted_at", null),
      dates,
      { maxPages, label: "plateau_scan:wle" },
    );
    if (summaries.truncated) return { status: "unavailable", reason: "summaries_truncated" };

    const ids = await windowLogIds(dates);
    const setParts = await Promise.all(
      chunkIds(ids).map((chunk, i) =>
        fetchPagesBounded<CloudSetRow>(
          (withCount) =>
            db.from("workout_log_sets")
              .select(SET_COLUMNS, withCount ? { count: "exact" } : undefined)
              .eq("user_id", userId)
              .in("workout_log_id", chunk),
          { orderBy: [{ column: "id" }], maxPages, label: `plateau_scan:sets#${i}` },
        )
      ),
    );
    if (setParts.some((p) => p.truncated)) return { status: "unavailable", reason: "sets_truncated" };

    const readiness = await fetchPagesBounded<ReadinessRow>(
      (withCount) =>
        db.from("readiness_daily")
          .select("date, sleep, soreness, energy", withCount ? { count: "exact" } : undefined)
          .eq("user_id", userId)
          .gte("date", istDatePlus(today, -READINESS_WINDOW_DAYS)),
      { orderBy: [{ column: "date" }], maxPages: 2, label: "plateau_scan:readiness" },
    );
    if (readiness.truncated) return { status: "unavailable", reason: "readiness_truncated" };

    const dayMap = await buildDayMap(new Date(`${today}T12:00:00+05:30`));
    const logs = restoredExerciseLogs(summaries.rows, setParts.flatMap((p) => p.rows), dayMap, today);
    return plateauScanOf({ logs, library, readiness: readiness.rows, today });
  } catch (e) {
    console.error(`[plateau_scan] read failed: ${readLabelOf(e)}`);
    return { status: "unavailable", reason: "read_failed" };
  }
}
