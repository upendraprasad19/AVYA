// OI-538 Landing 4d-ii (diagnose 7b3e9d): the server's plateau scan (`plateau_scan.ts`) against the hand-written
// expectations of `testdata/plateau_scan_fixture.json`. The Dart test `test/contracts/server_plateau_scan_parity_test.dart`
// runs the APP (its restore over the same rows, then `PlateauScan` and the coach insight) against the same expectations,
// so the two cannot drift apart without one of them going red.

import { assert, assertEquals } from "https://deno.land/std@0.168.0/testing/asserts.ts";
import { buildDayMap, MISSING_DATE_BUCKET_ID_PROMISE } from "./exercise_day.ts";
import { workoutLogIdForDate } from "./uuid_v5.ts";
import {
  daysBetween,
  fatiguePresent,
  isCompoundByExactName,
  isFlat,
  type LibraryRow,
  loadActiveLibrary,
  loadPlateauScan,
  readLabelOf,
  plateauNoticeText,
  plateauScanDates,
  plateauScanOf,
  readinessAxis,
  restoredExerciseLogs,
  restoreReadOrder,
  selectLiveSummaries,
  sessionMaxE1rm,
  type SummaryRow,
} from "./plateau_scan.ts";
import type { CloudSetRow } from "./set_rows.ts";

// deno-lint-ignore no-explicit-any
type Json = any;

const fixture: Json = JSON.parse(
  await Deno.readTextFile(new URL("./testdata/plateau_scan_fixture.json", import.meta.url)),
);
const today: string = fixture.today;

/** 'wl:<date>' -> the v5 id of that date; 'wl:' -> the missing-date bucket. */
async function mapLogId(v: unknown): Promise<unknown> {
  if (typeof v !== "string" || !v.startsWith("wl:")) return v;
  const date = v.slice(3);
  return date === "" ? await MISSING_DATE_BUCKET_ID_PROMISE : await workoutLogIdForDate(date);
}

async function cloudRows<T extends Record<string, unknown>>(rows: T[]): Promise<T[]> {
  return await Promise.all(rows.map(async (r) => ({ ...r, workout_log_id: await mapLogId(r.workout_log_id) })));
}

/**
 * What `loadActiveLibrary` returns: the active rows (`.eq("is_active", true)`), then the approved community rows as
 * `{id, name, community: true}`.
 */
const activeLibrary: LibraryRow[] = [
  ...(fixture.library as Json[]).filter((r) => r.is_active === true),
  ...((fixture.community ?? []) as Json[]).map((r) => ({ id: r.id, name: r.name, community: true })),
];

function round4(n: number): number {
  return Math.round(n * 10000) / 10000;
}

for (const c of fixture.cases as Json[]) {
  Deno.test(`fixture case ${c.name}`, async () => {
    const dayMap = await buildDayMap(new Date(`${today}T12:00:00+05:30`));
    const logs = restoredExerciseLogs(
      await cloudRows<SummaryRow & Record<string, unknown>>(c.summaries),
      await cloudRows<CloudSetRow & Record<string, unknown>>(c.sets),
      dayMap,
      today,
    );
    const res = plateauScanOf({ logs, library: activeLibrary, readiness: c.readiness, today });
    assertEquals(res.fatigue, c.expect.fatigue, "fatigue");

    const got = new Map(res.lifts.map((l) => [l.name, l]));
    assertEquals([...got.keys()].sort(), (c.expect.lifts as Json[]).map((l) => l.name).sort(), "lift names");
    for (const want of c.expect.lifts as Json[]) {
      const l = got.get(want.name)!;
      assertEquals(
        { ...l, bestE1rm: round4(l.bestE1rm) },
        { ...want, bestE1rm: round4(want.bestE1rm) },
        `lift ${want.name}`,
      );
    }
    assertEquals(res.flat.map((f) => f.name), c.expect.flat, "flat list in the insight's order");
    for (const [name, text] of Object.entries(c.expect.notices as Record<string, string>)) {
      const lift = res.flat.find((f) => f.name === name);
      assert(lift, `notice lift ${name} not flat`);
      assertEquals(plateauNoticeText(lift), text);
    }
  });
}

Deno.test("canary: the evaluated set is buildE1rmByDate's sessions >= 3 and span >= 28", async () => {
  // Derived independently of plateauScanOf's own flag: every lift with >= 3 distinct dates spanning >= 28 days.
  const c = (fixture.cases as Json[])[0];
  const dayMap = await buildDayMap(new Date(`${today}T12:00:00+05:30`));
  const logs = restoredExerciseLogs(await cloudRows(c.summaries), await cloudRows(c.sets), dayMap, today);
  const res = plateauScanOf({ logs, library: activeLibrary, readiness: [], today });
  const derived = new Set<string>();
  const byName = new Map<string, Set<string>>();
  for (const l of logs) {
    if (l.date < "2026-09-30" || sessionMaxE1rm(l) === null) continue;
    (byName.get(l.exercise_name) ?? byName.set(l.exercise_name, new Set()).get(l.exercise_name)!).add(l.date);
  }
  for (const [name, dates] of byName) {
    const s = [...dates].sort();
    if (s.length >= 3 && daysBetween(s[0], s[s.length - 1]) >= 28) derived.add(name);
  }
  assertEquals(new Set(res.lifts.filter((l) => l.evaluated).map((l) => l.name)), derived);
  assert(derived.size >= 20, `the canary saw only ${derived.size} evaluated lifts`);
});

Deno.test("isFlat: 5.0 % is flat, 5.01 % is not, empty and all-zero are not", () => {
  assert(isFlat([100, 95, 100]));
  assert(!isFlat([100, 94.99, 100]));
  assert(!isFlat([]));
  assert(!isFlat([0, 0, 0]));
});

Deno.test("sessionMaxE1rm: best Epley over the sets, else the top-level weight with the summary's reps", () => {
  assertEquals(sessionMaxE1rm({ exercise_name: "x", date: today, sets: [{ set_number: 1, weight_kg: 60, reps: 10 }] }), 80);
  // a high-rep set beats the heaviest
  assertEquals(
    sessionMaxE1rm({
      exercise_name: "x",
      date: today,
      sets: [{ set_number: 1, weight_kg: 100, reps: 1 }, { set_number: 2, weight_kg: 90, reps: 10 }],
    }),
    120,
  );
  assertEquals(
    sessionMaxE1rm({ exercise_name: "x", date: today, weight_kg: 50, reps_completed: 24, sets: [{ set_number: 1, weight_kg: 0, reps: 8 }] }),
    90,
  );
  assertEquals(sessionMaxE1rm({ exercise_name: "x", date: today, weight_kg: 0, reps_completed: 10 }), null);
  assertEquals(sessionMaxE1rm({ exercise_name: "x", date: today, weight_kg: 40 }), 40);
});

Deno.test("library: exact name before an alias, only the ACTIVE rows, an element match of compound", () => {
  const lib: LibraryRow[] = [
    { id: "b", name: "Alias Holder", name_aliases: ["Press X"], exercise_types: ["compound"] },
    { id: "a", name: " press x ", name_aliases: null, exercise_types: ["isolation"] },
    { id: "c", name: "Second", name_aliases: null, exercise_types: ["calisthenics", "COMPOUND"] },
    { id: "d", name: "Text", name_aliases: null, exercise_types: "compound" },
    { id: "e", name: "Substring", name_aliases: null, exercise_types: ["compound-ish"] },
  ];
  assert(!isCompoundByExactName("Press X", lib), "the exact name wins over the alias");
  assert(isCompoundByExactName("alias holder", lib));
  assert(isCompoundByExactName("Second", lib), "case-insensitive, not the first element");
  assert(isCompoundByExactName("Text", lib), "a text value compares whole");
  assert(!isCompoundByExactName("Substring", lib), "an element match, never a substring");
  assert(!isCompoundByExactName("", lib));
});

Deno.test("readiness: axes as ReadinessCheckin.fromMap coerces them", () => {
  assertEquals(readinessAxis(2.7), 2);
  assertEquals(readinessAxis("2"), 2);
  assertEquals(readinessAxis(" 2 "), 2);
  assertEquals(readinessAxis(null), 1);
  assertEquals(readinessAxis("abc"), 1);
  assertEquals(readinessAxis(-3), 0);
  assertEquals(readinessAxis(9), 2);
  assertEquals(readinessAxis("0x2"), 2);
  // 3 check-ins, 2 flagged: fatigued; 2 of 4: not; a check-in on today-15 is outside the window.
  const r = (date: string, s: unknown) => ({ date, sleep: s, soreness: 0, energy: 0 });
  assert(fatiguePresent([r("2026-12-01", 2), r("2026-11-30", 2), r("2026-11-29", 0)], today));
  assert(!fatiguePresent([r("2026-12-01", 2), r("2026-11-30", 2), r("2026-11-29", 0), r("2026-11-28", 0)], today));
  assert(!fatiguePresent([r("2026-11-17", 2), r("2026-12-01", 2), r("2026-11-30", 2)], today));
  assert(fatiguePresent([r("2026-11-18", 2), r("2026-12-01", 2), r("2026-11-30", 2)], today));
});

Deno.test("restore read order and the live selection, at microsecond precision", () => {
  const a: SummaryRow = { id: "a", workout_log_id: "w", exercise_id: "x", set_number: 2, completed_at: "2026-11-12T10:00:00.000001+05:30" };
  const b: SummaryRow = { id: "b", workout_log_id: "w", exercise_id: "x", set_number: 2, completed_at: "2026-11-12T10:00:00.000002+05:30" };
  assertEquals(restoreReadOrder([a, b]).map((r) => r.id), ["b", "a"]);
  assertEquals(selectLiveSummaries([a, b]).map((r) => r.id), ["b"]);
  // a null completed_at sorts last
  const n: SummaryRow = { id: "n", workout_log_id: "w", exercise_id: "y", completed_at: null };
  assertEquals(restoreReadOrder([n, a]).map((r) => r.id), ["a", "n"]);
  // a tombstone never wins, whatever its count
  const t: SummaryRow = { ...a, id: "t", set_number: 9, deleted_at: "2026-11-12T12:00:00Z" };
  assertEquals(selectLiveSummaries([t, a]).map((r) => r.id), ["a"]);
});

Deno.test("notice text: the app's rounding to the half kg and whole weeks", () => {
  const f = (best: number, span: number) =>
    plateauNoticeText({ name: "Lift", sessions: 3, spanDays: span, bestE1rm: best, lastDate: today });
  assertEquals(f(80, 35), "Lift: no real progress over your last 5 weeks (est. 1RM ~80 kg). Time to adjust!");
  assertEquals(f(26.66, 34), "Lift: no real progress over your last 4 weeks (est. 1RM ~26.5 kg). Time to adjust!");
  assertEquals(f(100.25, 28), "Lift: no real progress over your last 4 weeks (est. 1RM ~100.5 kg). Time to adjust!");
});

Deno.test("plateauScanDates: today-63 through today+400 (464 dates)", () => {
  const dates = plateauScanDates(today);
  assertEquals(dates[0], "2026-09-30");
  assertEquals(dates.at(-1), "2028-01-06");
  assertEquals(dates.length, 64 + 400);
});

// ---------------------------------------------------------------------------------------------------------------
// The reads, over a small in-memory PostgREST stand-in (select / eq / in / is / gte / order / range / count).

type Row = Record<string, unknown>;

function fakeDb(tables: Record<string, Row[]>, opts: { failTable?: string; calls?: string[] } = {}) {
  return {
    from(table: string) {
      const filters: Array<(r: Row) => boolean> = [];
      const orders: Array<{ column: string; ascending: boolean }> = [];
      let withCount = false;
      const b = {
        select(_cols: string, o?: { count?: string }) {
          withCount = o?.count === "exact";
          return b;
        },
        eq(c: string, v: unknown) {
          filters.push((r) => r[c] === v);
          return b;
        },
        in(c: string, vs: unknown[]) {
          filters.push((r) => vs.includes(r[c]));
          return b;
        },
        is(c: string, v: unknown) {
          filters.push((r) => (r[c] ?? null) === v);
          return b;
        },
        gte(c: string, v: string) {
          filters.push((r) => typeof r[c] === "string" && (r[c] as string) >= v);
          return b;
        },
        order(column: string, o: { ascending: boolean }) {
          orders.push({ column, ascending: o.ascending });
          return b;
        },
        range(from: number, to: number) {
          opts.calls?.push(table);
          if (opts.failTable === table) return Promise.resolve({ data: null, error: { code: "XX000" }, count: null });
          const rows = (tables[table] ?? []).filter((r) => filters.every((f) => f(r)));
          rows.sort((x, y) => {
            for (const o of orders) {
              const a = String(x[o.column]), c = String(y[o.column]);
              if (a !== c) return (a < c ? -1 : 1) * (o.ascending ? 1 : -1);
            }
            return 0;
          });
          return Promise.resolve({ data: rows.slice(from, to + 1), error: null, count: withCount ? rows.length : null });
        },
      };
      return b;
    },
  };
}

async function caseTables(c: Json): Promise<Record<string, Row[]>> {
  return {
    workout_log_exercises: await cloudRows(c.summaries),
    workout_log_sets: await cloudRows(c.sets),
    readiness_daily: c.readiness.map((r: Row) => ({ ...r })),
    exercise_library: (fixture.library as Row[]).map((r) => ({ ...r })),
    user_custom_exercises: [
      ...((fixture.community ?? []) as Row[]).map((r) => ({ ...r })),
      // an unapproved custom exercise is never read
      { id: "0bbbbbbb-0000-4000-8000-000000000002", name: "Bench Press", approved_for_library: false },
    ],
  };
}

Deno.test("loadPlateauScan: the reads give the fixture's answer (the tombstone and the date-64 row are not read)", async () => {
  const c = (fixture.cases as Json[])[0];
  const res = await loadPlateauScan(fakeDb(await caseTables(c)), fixture.user_id, today, activeLibrary);
  assertEquals(res.status, "ok");
  if (res.status !== "ok") return;
  assertEquals(res.flat.map((f) => f.name), c.expect.flat);
  assertEquals(res.lifts.length, c.expect.lifts.length);
  // another user's rows are never read
  const other = await loadPlateauScan(fakeDb(await caseTables(c)), "00000000-0000-0000-0000-000000000000", today, activeLibrary);
  assertEquals(other.status === "ok" ? other.lifts.length : -1, 0);
});

for (const c of fixture.cases as Json[]) {
  // Every case through the READS (the window ids, the readiness date filter), not only the pure scan.
  Deno.test(`loadPlateauScan over case ${c.name}`, async () => {
    const res = await loadPlateauScan(fakeDb(await caseTables(c)), fixture.user_id, today, activeLibrary);
    assertEquals(res.status, "ok");
    if (res.status !== "ok") return;
    assertEquals(res.fatigue, c.expect.fatigue, "fatigue");
    assertEquals(res.flat.map((f) => f.name), c.expect.flat);
    assertEquals(res.lifts.map((l) => l.name).sort(), (c.expect.lifts as Json[]).map((l) => l.name).sort());
  });
}

Deno.test("loadPlateauScan: a failed read of any table, or no library, is unavailable (never a partial scan)", async () => {
  const c = (fixture.cases as Json[])[1];
  for (const t of ["workout_log_exercises", "workout_log_sets", "readiness_daily"]) {
    const res = await loadPlateauScan(fakeDb(await caseTables(c), { failTable: t }), fixture.user_id, today, activeLibrary);
    assertEquals(res.status, "unavailable", t);
  }
  assertEquals((await loadPlateauScan(fakeDb(await caseTables(c)), fixture.user_id, today, null)).status, "unavailable");
});

Deno.test("loadPlateauScan: a read cut by its page budget is unavailable", async () => {
  const c = (fixture.cases as Json[])[0];
  const tables = await caseTables(c);
  // 1001 set rows under one day's id: one page of 1000 at maxPages 1 is a cut read.
  const wl = await workoutLogIdForDate("2026-11-27");
  tables.workout_log_sets = Array.from({ length: 1001 }, (_, i) => ({
    id: `s${String(i).padStart(5, "0")}`, user_id: fixture.user_id, workout_log_id: wl, exercise_id: "Bench",
    set_number: i + 1, weight_kg: 10, reps: 1,
  }));
  const res = await loadPlateauScan(fakeDb(tables), fixture.user_id, today, activeLibrary, { maxPages: 1 });
  assertEquals(res, { status: "unavailable", reason: "sets_truncated" });
});

Deno.test("loadPlateauScan: a summary read cut by its page budget is unavailable (B-pass 4d-ii seat A F1)", async () => {
  const c = (fixture.cases as Json[])[0];
  const tables = await caseTables(c);
  const wl = await workoutLogIdForDate("2026-11-27");
  tables.workout_log_exercises = Array.from({ length: 1001 }, (_, i) => ({
    id: `w${String(i).padStart(5, "0")}`, user_id: fixture.user_id, workout_log_id: wl, exercise_id: "Bench",
    exercise_name: "Bench Press", logging_type: "weight_reps", set_number: 1, reps: 5, weight_kg: 50, is_pr: false,
    completed_at: "2026-11-27T10:00:00+05:30", created_at: "2026-11-27T10:00:00+05:30", deleted_at: null,
  }));
  const res = await loadPlateauScan(fakeDb(tables), fixture.user_id, today, activeLibrary, { maxPages: 1 });
  assertEquals(res, { status: "unavailable", reason: "summaries_truncated" });
});

Deno.test("loadPlateauScan: a readiness read over its two pages is unavailable (B-pass 4d-ii seat A F1)", async () => {
  const c = (fixture.cases as Json[])[0];
  const tables = await caseTables(c);
  tables.readiness_daily = Array.from({ length: 2001 }, () => ({
    user_id: fixture.user_id, date: today, sleep: 3, soreness: 3, energy: 3,
  }));
  const res = await loadPlateauScan(fakeDb(tables), fixture.user_id, today, activeLibrary);
  assertEquals(res, { status: "unavailable", reason: "readiness_truncated" });
});

Deno.test("loadPlateauScan: a library with no cloud row (empty, or only community names) is unavailable", async () => {
  const c = (fixture.cases as Json[])[0];
  for (const lib of [[], [{ id: "0aaa", name: "Bench Press", community: true }]] as LibraryRow[][]) {
    const res = await loadPlateauScan(fakeDb(await caseTables(c)), fixture.user_id, today, lib);
    assertEquals(res, { status: "unavailable", reason: "library" });
  }
});

Deno.test("loadActiveLibrary: the active cloud rows, then the approved community names; null on any failed read", async () => {
  const c = (fixture.cases as Json[])[0];
  const lib = await loadActiveLibrary(fakeDb(await caseTables(c)));
  assertEquals(lib, activeLibrary, "inactive rows and unapproved custom exercises are not read");
  assert((fixture.library as Json[]).some((r) => r.is_active === false), "the fixture holds an inactive row");
  for (const t of ["exercise_library", "user_custom_exercises"]) {
    assertEquals(await loadActiveLibrary(fakeDb(await caseTables(c), { failTable: t })), null, t);
  }
});

Deno.test("a real failed read logs its label from the real paged-fetch error, never the error text", async () => {
  const c = (fixture.cases as Json[])[1];
  const logged: string[] = [];
  const orig = console.error;
  console.error = (...a: unknown[]) => logged.push(a.map(String).join(" "));
  try {
    const db = fakeDb(await caseTables(c), { failTable: "exercise_library" });
    assertEquals(await loadActiveLibrary(db), null);
    for (const [t, label] of [["workout_log_exercises", "plateau_scan:wle#0"], ["workout_log_sets", "plateau_scan:sets#0"],
      ["readiness_daily", "plateau_scan:readiness"]]) {
      await loadPlateauScan(fakeDb(await caseTables(c), { failTable: t }), fixture.user_id, today, activeLibrary);
      assert(logged.at(-1)!.endsWith(`read failed: ${label}`), logged.at(-1));
    }
  } finally {
    console.error = orig;
  }
  assertEquals(logged[0], "[plateau_scan] library read failed: plateau_scan:library");
  for (const l of logged) assert(!/XX000|page \d|rows \d/.test(l), `the error text reached the log: ${l}`);
});

Deno.test("isCompoundByExactName: a name an approved community row carries is never compound (B-pass 4d-ii seat A F2)", () => {
  // Cloud library ids are the seed's v5 UUIDs, so a community UUID can sort AFTER the library row: the id-ordered
  // lookup alone would then pick the compound library row. The rule must answer false on its own.
  const lib: LibraryRow[] = [
    { id: "0e1b0000-0000-5000-8000-000000000001", name: "Shadow Press", exercise_types: ["compound"] },
    { id: "0e1b0000-0000-5000-8000-000000000002", name: "Other Press", exercise_types: ["compound"], name_aliases: ["Alias Press"] },
  ];
  assertEquals(isCompoundByExactName("Shadow Press", lib), true);
  const withCommunity = [...lib, { id: "f0000000-0000-4000-8000-000000000001", name: "  shadow PRESS ", community: true }];
  assertEquals(isCompoundByExactName("Shadow Press", withCommunity), false, "trimmed, any case");
  assertEquals(isCompoundByExactName("Other Press", withCommunity), true, "another name keeps its answer");
  // a name that is a library ALIAS and a community name is not compound either
  const aliasCommunity = [...lib, { id: "f0000000-0000-4000-8000-000000000002", name: "Alias Press", community: true }];
  assertEquals(isCompoundByExactName("Alias Press", lib), true);
  assertEquals(isCompoundByExactName("Alias Press", aliasCommunity), false);
});

Deno.test("readLabelOf: the read's label from a paged-fetch error, never its message", () => {
  assertEquals(readLabelOf(new Error("paged_fetch[plateau_scan:library]: page 0 (rows 0-999) failed: secret row")), "plateau_scan:library");
  assertEquals(readLabelOf(new Error("paged_fetch_bounded[plateau_scan:sets#2]: failed: x")), "plateau_scan:sets#2");
  assertEquals(readLabelOf(new TypeError("row data [x]")), "TypeError");
  assertEquals(readLabelOf("string"), "error");
});
