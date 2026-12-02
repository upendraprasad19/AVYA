// OI-538 Landing 4c: the on-target port against the shared fixture (the Dart side,
// test/contracts/server_on_target_parity_test.dart, checks the app against the SAME expectations).
import { assert, assertEquals } from "https://deno.land/std@0.168.0/testing/asserts.ts";
import {
  addDays,
  completeDayAverages,
  dayStatusOf,
  isDayKey,
  judgeDays,
  historyAsOf,
  mealEntriesOfCloudRows,
  normLoggedAt,
  nutritionWindow,
  nutritionDays,
  onTargetShare,
  parseTargetHistory,
  targetFor,
} from "./on_target.ts";

const fixture = JSON.parse(
  await Deno.readTextFile(new URL("./testdata/on_target_fixture.json", import.meta.url)),
);

const close = (a: number, b: number) => Math.abs(a - b) < 1e-9;

for (const s of fixture.scenarios) {
  Deno.test(`on_target fixture: ${s.name}`, () => {
    const today: string = fixture.today;
    const days = nutritionDays(mealEntriesOfCloudRows(s.rows), s.from, today);
    // The history the app holds after a restore (historyAsOf = mergedHistories with an empty local list).
    const judged = judgeDays(days, historyAsOf(parseTargetHistory(s.target_history), today), today);
    assertEquals(judged[0].day.date, s.from);
    assertEquals(judged[judged.length - 1].day.date, today);
    for (const j of judged) {
      const want = s.expect.days[j.day.date] ?? { status: "notLogged" };
      assertEquals(j.status, want.status, j.day.date);
      if (want.calories !== undefined) assert(close(j.day.calories, want.calories), `${j.day.date} calories`);
      if (want.protein !== undefined) assert(close(j.day.protein, want.protein), `${j.day.date} protein`);
      for (const k of ["carbs", "fat", "fiber"] as const) {
        if (want[k] !== undefined) assert(close(j.day[k], want[k]), `${j.day.date} ${k}`);
      }
      if (want.assumed !== undefined) {
        assertEquals(j.target === null ? null : j.target.assumed, want.assumed, `${j.day.date} assumed`);
      }
      if (want.target_calories !== undefined) assertEquals(j.target?.calories, want.target_calories);
    }
    assertEquals(onTargetShare(judged), s.expect.share);
    const avg = completeDayAverages(judged);
    assertEquals(avg.days, s.expect.complete_days);
    assert(avg.calories !== null && close(avg.calories, s.expect.avg_calories), "avg calories");
    for (const k of ["protein", "carbs", "fat", "fiber"] as const) {
      const w = s.expect[`avg_${k}`];
      if (w !== undefined) assert(avg[k] !== null && close(avg[k]!, w), `avg ${k}`);
    }
  });
}

Deno.test("on_target: no complete day gives null averages and a null share (never 0)", () => {
  const judged = judgeDays(nutritionDays([], "2026-11-01", "2026-11-03"), [], "2026-11-03");
  assertEquals(judged.length, 3);
  assertEquals(onTargetShare(judged), null);
  assertEquals(completeDayAverages(judged).calories, null);
});

Deno.test("on_target: day keys and calendar steps", () => {
  assert(isDayKey("2028-02-29"));
  assert(!isDayKey("2026-02-29"));
  assert(!isDayKey("2026-13-01"));
  assert(!isDayKey("2026-11-25T10:00"));
  assert(!isDayKey("2026-1-25"));
  assertEquals(addDays("2026-12-31", 1), "2027-01-01");
  assertEquals(addDays("2028-03-01", -1), "2028-02-29");
  assertEquals(nutritionDays([], "2026-12-02", "2026-12-01"), []);
});

Deno.test("on_target: the target in force; a zero calorie target judges nothing", () => {
  const t = parseTargetHistory([
    { from: "2026-11-10", calories: 2000, protein: 100, carbs: 1, fat: 1 },
    { from: "2026-11-01", calories: 1500.5, protein: -2.5, carbs: 1, fat: 1 },
  ]);
  assertEquals(t.map((e) => e.from), ["2026-11-01", "2026-11-10"]);
  assertEquals(t[0].calories, 1501); // Dart round: half away from zero
  assertEquals(t[0].protein, -3);
  assertEquals(targetFor("2026-10-01", t)?.assumed, true);
  assertEquals(targetFor("2026-11-09", t)?.entry.calories, 1501);
  assertEquals(targetFor("2026-11-10", t)?.entry.calories, 2000);
  assertEquals(targetFor("2026-11-10", []), null);
  const zero = parseTargetHistory([{ from: "2026-11-01", calories: 0, protein: 0, carbs: 0, fat: 0 }]);
  assertEquals(judgeDays(nutritionDays([], "2026-11-02", "2026-11-02"), zero, "2026-11-03")[0].target, null);
});

Deno.test("on_target: dayStatusOf boundaries", () => {
  const t = { calories: 2000, protein: 100, carbs: 0, fat: 0, assumed: false };
  const d = (calories: number, protein = 100) => ({
    date: "2026-11-01",
    logged: true,
    calories,
    protein,
    carbs: 0,
    fat: 0,
    fiber: 0,
  });
  assertEquals(dayStatusOf(d(2200), t, "2026-11-02"), "onTarget");
  assertEquals(dayStatusOf(d(2201), t, "2026-11-02"), "over");
  assertEquals(dayStatusOf(d(1800), t, "2026-11-02"), "onTarget");
  assertEquals(dayStatusOf(d(1799), t, "2026-11-02"), "under");
  assertEquals(dayStatusOf(d(2000, 89.9), t, "2026-11-02"), "lowProtein");
  assertEquals(dayStatusOf(d(499), t, "2026-11-02"), "partial");
  assertEquals(dayStatusOf(d(2000), t, "2026-11-01"), "inProgress");
  assertEquals(dayStatusOf({ ...d(0), logged: false }, t, "2026-11-02"), "notLogged");
  assertEquals(dayStatusOf(d(299), null, "2026-11-02"), "partial");
  assertEquals(dayStatusOf(d(300), null, "2026-11-02"), "logged");
});

Deno.test("on_target (the port's STATED tie rule, not parity): an exact logged_at tie keeps the larger totals text", () => {
  const row = (id: string, meal_type: string, protein: number) => ({
    id, date: "2026-11-25", rev: 1, meal_type,
    entries: [{ id: "same", la: "2026-11-25T05:00:00.000Z", t: { calories: 1000, protein, carbs: 0, fat: 0, fiber: 0 } }],
  });
  for (const rows of [[row("a", "lunch", 60), row("b", "dinner", 70)], [row("b", "dinner", 70), row("a", "lunch", 60)]]) {
    const e = mealEntriesOfCloudRows(rows);
    assertEquals(e.length, 1);
    assertEquals(e[0].protein, 70); // "1000|70|..." > "1000|60|...", in either order
  }
});

Deno.test("historyAsOf (hermes 4c HB F4): the app's restore drops entries after today and keeps the newest 400", () => {
  const e = (from: string) => ({ from, calories: 2000, protein: 150, carbs: 200, fat: 60 });
  assertEquals(historyAsOf([e("2026-12-01"), e("2026-12-03")], "2026-12-02").map((x) => x.from), ["2026-12-01"]);
  assertEquals(historyAsOf([e("2026-12-02")], "2026-12-02").length, 1); // today itself is kept
  const many = Array.from({ length: 405 }, (_, i) => e(addDays("2025-01-01", i)));
  const kept = historyAsOf(many, "2026-12-31");
  assertEquals(kept.length, 400);
  assertEquals(kept[0].from, addDays("2025-01-01", 5));
});

Deno.test("nutritionWindow judges against the history as of today: a future-only history judges nothing", () => {
  const rows = [{ id: "r", date: "2026-11-30", rev: 1, meal_type: "lunch", entries: [{ id: "e", t: { calories: 2000, protein: 150 } }] }];
  const future = [{ from: "2026-12-05", calories: 2000, protein: 150, carbs: 200, fat: 60 }];
  const w = nutritionWindow(rows, future, false, "2026-11-30", "2026-11-30", "2026-12-02");
  assertEquals(w.judged!.map((j) => j.status), ["logged"]);
  assertEquals(w.compliance, null);
});

Deno.test("normLoggedAt mirrors nslotNormLoggedAt (nutrition_slot_merge.dart): pad, cut, offset ignored, short = empty", () => {
  assertEquals(normLoggedAt("2026-11-25T05:00:00.5Z"), "2026-11-25T05:00:00.500");
  assertEquals(normLoggedAt("2026-11-25T05:00:00.25Z"), "2026-11-25T05:00:00.250");
  assertEquals(normLoggedAt("2026-11-25T05:00:00.123456Z"), "2026-11-25T05:00:00.123");
  assertEquals(normLoggedAt("2026-11-25T05:00:00Z"), "2026-11-25T05:00:00.000");
  assertEquals(normLoggedAt("2026-11-25T05:00:00+05:30"), "2026-11-25T05:00:00.000");
  assertEquals(normLoggedAt("2026-11-25T05:00"), "");
  assertEquals(normLoggedAt(17), "");
});

Deno.test("round 2 R2B: historyAsOf filters BEFORE the cap, and nutritionWindow passes TODAY, not the window's end", () => {
  const e = (from: string) => ({ from, calories: 2000, protein: 150, carbs: 200, fat: 60 });
  // 402 entries up to today plus 3 after it: the app keeps the newest 400 of the 402 (filter, then cap).
  const past = Array.from({ length: 402 }, (_, i) => e(addDays("2025-01-01", i)));
  const all = [...past, e("2099-01-01"), e("2099-01-02"), e("2099-01-03")];
  const kept = historyAsOf(all, "2026-12-31");
  assertEquals(kept.length, 400);
  assertEquals(kept[399].from, past[401].from);

  // A past window ending before the first target, which starts before today: the app judges against that first
  // target with `assumed` (the history as of TODAY keeps it).
  const rows = [{ id: "r", date: "2026-11-01", rev: 1, meal_type: "lunch", entries: [{ id: "x", t: { calories: 2000, protein: 150 } }] }];
  const w = nutritionWindow(rows, [e("2026-11-20")], false, "2026-11-01", "2026-11-01", "2026-12-02");
  assertEquals(w.judged!.map((j) => [j.status, j.target?.assumed]), [["onTarget", true]]);
});
