// AS6b-3: the 7 days before in the weekly report (plan docs/plans/athlete-state-as6b3-week-before.md).
import { assert, assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { type Adherence, type CloudDay, workoutAdherence } from "../_shared/adherence.ts";
import { istDatesEnding } from "../_shared/exercise_day.ts";
import type { ScheduleDayRow } from "../_shared/schedule_rows.ts";
import { isWeekBeforeOn, proteinBeforeText, sessionsBeforeText, WEEK_BEFORE_ON, weekReads } from "./week_before.ts";
import { weeklyNutritionBlock } from "./nutrition_block.ts";

/** 24 December 2026, 09:30 IST. The report's window is 18 to 24, the 7 days before are 11 to 17. */
const NOW = new Date("2026-12-24T04:00:00Z");
const D = istDatesEnding(14, NOW);
const TODAY = D[13];

const plan = (status: string, over: Partial<ScheduleDayRow> = {}): ScheduleDayRow => ({
  type: "workout", status, completed_at: null, reason: null, workout_name: "Push", template_id: null, ...over,
});
const NO_CLOUD = new Map<string, CloudDay>();
const rowsOf = (o: Record<number, ScheduleDayRow>) =>
  new Map(Object.entries(o).map(([i, r]) => [D[Number(i)], r]));

function text(rows: Map<string, ScheduleDayRow>, anchor: string | null = null, cloud = NO_CLOUD): string {
  const thisWeek = workoutAdherence(rows, anchor, D[7], TODAY, cloud);
  return sessionsBeforeText({ rows, cloud }, thisWeek, anchor, NOW);
}

Deno.test("the switch: dark by default, on, and on with the kill switch; what the reads ask for", () => {
  const none = () => undefined;
  assertEquals(WEEK_BEFORE_ON, false);
  assertEquals(isWeekBeforeOn(none), false);
  assertEquals(isWeekBeforeOn(none, true), true);
  assertEquals(isWeekBeforeOn((n) => n === "DISABLE_WEEKLY_REPORT_COMPARISON" ? "true" : undefined, true), false);
  assertEquals(isWeekBeforeOn(() => "1", true), true);
  assertEquals(weekReads(NOW, false), { from: "2026-12-18", days: 7 });
  assertEquals(weekReads(NOW, true), { from: "2026-12-11", days: 14 });
  // 00:10 IST of a new year is still 31 December in UTC.
  const newYear = new Date("2026-12-31T18:40:00Z");
  assertEquals(weekReads(newYear, false).from, "2026-12-26");
  assertEquals(weekReads(newYear, true).from, "2026-12-19");
});

Deno.test("3 of 4 before, 3 of 3 now: the earlier window's own numbers", () => {
  const rows = rowsOf({
    0: plan("completed"), 2: plan("completed"), 4: plan("planned"), 6: plan("completed"),
    8: plan("completed"), 10: plan("completed"), 12: plan("completed"),
  });
  assertEquals(text(rows), " (the 7 days before: 3 of 4)");
});

Deno.test("a session missed on the LAST day of the earlier window counts", () => {
  const rows = rowsOf({ 5: plan("completed"), 6: plan("planned"), 8: plan("completed") });
  assertEquals(text(rows), " (the 7 days before: 1 of 2)");
});

Deno.test("today, open or done, moves only this window", () => {
  const before = { 1: plan("completed"), 3: plan("planned"), 9: plan("completed") };
  assertEquals(text(rowsOf({ ...before, 13: plan("planned") })), " (the 7 days before: 1 of 2)");
  assertEquals(text(rowsOf({ ...before, 13: plan("completed") })), " (the 7 days before: 1 of 2)");
});

Deno.test("nothing is said after a break, without a planned session now, or when a count is unavailable", () => {
  assertEquals(text(rowsOf({ 1: plan("planned"), 3: plan("planned"), 9: plan("completed") })), "");
  assertEquals(text(rowsOf({ 1: plan("completed"), 9: plan("rest") })), "");
  const rows = rowsOf({ 1: plan("completed"), 9: plan("completed") });
  assert(text(rows) !== "");
  const week = workoutAdherence(rows, null, D[7], TODAY, NO_CLOUD);
  assertEquals(sessionsBeforeText(null, week, null, NOW), "");
  assertEquals(sessionsBeforeText({ rows, cloud: NO_CLOUD }, null, null, NOW), "");
});

Deno.test("the user's first day on the first of the 14 dates: said; one day later: half a window, nothing", () => {
  const rows = rowsOf({ 0: plan("completed"), 2: plan("completed"), 9: plan("completed") });
  assertEquals(text(rows, D[0]), " (the 7 days before: 2 of 2)");
  assertEquals(text(rows, D[1]), "");
  assertEquals(text(rows, "2026-01-01"), " (the 7 days before: 2 of 2)");
});

Deno.test("the cloud's word for a day counts in the earlier window too", () => {
  const rows = rowsOf({ 1: plan("completed"), 3: plan("planned"), 5: plan("planned"), 9: plan("completed") });
  const cloud = new Map<string, CloudDay>([
    [D[3], { statuses: ["completed"], completedAts: [null] }],
    [D[5], { statuses: ["moved"], completedAts: [null] }],
  ]);
  assertEquals(text(rows, null, cloud), " (the 7 days before: 2 of 2)");
});

/** The seven earlier days one by one, each as a past day: what the subtraction must equal. */
function dayByDay(rows: Map<string, ScheduleDayRow>, cloud: Map<string, CloudDay>): Adherence {
  let planned = 0, completed = 0;
  for (const d of D.slice(0, 7)) {
    // `to` one day later and that day empty, so that `d` is judged as a day that is over.
    const next = istDatesEnding(1, new Date(Date.parse(`${d}T06:00:00Z`) + 86400000))[0];
    const only = new Map([[d, rows.get(d)]].filter(([, r]) => r) as Array<[string, ScheduleDayRow]>);
    const onlyCloud = new Map([[d, cloud.get(d)]].filter(([, c]) => c) as Array<[string, CloudDay]>);
    const a = workoutAdherence(only, null, d, next, onlyCloud);
    planned += a.planned;
    completed += a.completed;
  }
  return { planned, completed };
}

Deno.test("over 400 seeded fortnights the subtraction equals the seven days counted one by one", () => {
  let seed = 7;
  // mulberry32: integer arithmetic only, so no product runs past 2^53.
  const next = (n: number) => {
    seed = (seed + 0x6D2B79F5) | 0;
    let t = Math.imul(seed ^ (seed >>> 15), 1 | seed);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) % n;
  };
  const statuses = ["completed", "planned", "completed", "moved", "dropped", "rest", "planned"];
  let said = 0;
  for (let i = 0; i < 400; i++) {
    const rows = new Map<string, ScheduleDayRow>();
    const cloud = new Map<string, CloudDay>();
    for (const d of D) {
      if (next(4) === 0) continue;
      const early = next(9) === 0;
      rows.set(d, plan(statuses[next(statuses.length)], {
        type: next(8) === 0 ? "logged" : next(9) === 0 ? "rest" : "workout",
        completed_at: early ? "2026-11-30T05:00:00Z" : null,
        reason: next(15) === 0 ? "pre_onboarding" : null,
      }));
      if (next(5) === 0) cloud.set(d, { statuses: [statuses[next(statuses.length)]], completedAts: [null] });
    }
    const thisWeek = workoutAdherence(rows, null, D[7], TODAY, cloud);
    const want = dayByDay(rows, cloud);
    const got = sessionsBeforeText({ rows, cloud }, thisWeek, null, NOW);
    assertEquals(
      got,
      thisWeek.planned > 0 && want.completed > 0 ? ` (the 7 days before: ${want.completed} of ${want.planned})` : "",
      `fortnight ${i}`,
    );
    if (got !== "") said++;
  }
  assert(said > 200, `only ${said} of 400 fortnights had something to say`);
});

let seq = 0;
const meal = (day: number, calories: number, protein: number) => ({
  id: `r${++seq}`, date: D[day], rev: 1, meal_type: "lunch",
  entries: [{ id: `e${seq}`, t: { calories, protein, carbs: 100, fat: 40, fiber: 5 } }],
});
const T2000 = [{ from: "2026-01-01", calories: 2000, protein: 150, carbs: 200, fat: 60 }];
const food = (rows: unknown[] | null, over = {}) =>
  ({ nutritionRows: rows, targetHistory: T2000, profileFailed: false, ...over });
const NOW3 = [meal(7, 2000, 120), meal(8, 2000, 120), meal(9, 2000, 120)];

Deno.test("protein: the average over the earlier complete days, a partial one left out", () => {
  const rows = [meal(0, 2000, 92), meal(3, 2000, 100), meal(6, 2000, 101), meal(5, 300, 10), ...NOW3];
  assertEquals(proteinBeforeText(food(rows), NOW), " (the 7 days before: 98g over 3 complete days)"); // 97.67
});

Deno.test("protein: 3 complete days in both windows, or nothing", () => {
  const before = [meal(0, 2000, 92), meal(3, 2000, 100), meal(6, 2000, 101)];
  assertEquals(proteinBeforeText(food([...before.slice(1), ...NOW3]), NOW), "");
  assertEquals(proteinBeforeText(food([...before, ...NOW3.slice(1)]), NOW), "");
  // Today is never a complete day.
  assertEquals(proteinBeforeText(food([...before, ...NOW3.slice(1), meal(13, 2000, 150)]), NOW), "");
  assertEquals(proteinBeforeText(food(null), NOW), "");
  assertEquals(proteinBeforeText(food([...before, ...NOW3], { profileFailed: true }), NOW), "");
  // No target set: a day is still complete, so the average stands.
  assertEquals(
    proteinBeforeText(food([...before, ...NOW3], { targetHistory: null }), NOW),
    " (the 7 days before: 98g over 3 complete days)",
  );
});

Deno.test("both go by the clock they are given, not by the day the report runs", () => {
  const then = new Date("2026-03-04T04:00:00Z"); // a day that is over
  const d = istDatesEnding(14, then);
  const rows = new Map([[d[1], plan("completed")], [d[9], plan("completed")]]);
  const week = workoutAdherence(rows, null, d[7], d[13], NO_CLOUD);
  assertEquals(sessionsBeforeText({ rows, cloud: NO_CLOUD }, week, null, then), " (the 7 days before: 1 of 1)");
  const days = [0, 3, 6, 7, 8, 9].map((i) => ({ ...meal(i, 2000, 100), date: d[i] }));
  assertEquals(proteinBeforeText(food(days), then), " (the 7 days before: 100g over 3 complete days)");
});

Deno.test("a fault leaves the addition out: it never costs the report", () => {
  const broken = { get rows(): never { throw new TypeError("x"); }, cloud: NO_CLOUD };
  const week = { completed: 1, planned: 1 } as Adherence;
  assertEquals(sessionsBeforeText(broken, week, null, NOW), "");
  const food = { get nutritionRows(): never { throw new TypeError("x"); }, targetHistory: null, profileFailed: false };
  assertEquals(proteinBeforeText(food, NOW), "");
});

Deno.test("the report's own week: the same with 14 days read as with 7, but for the one addition", () => {
  const before = [meal(0, 2000, 92), meal(3, 2500, 100), meal(6, 2000, 101)];
  const seven = weeklyNutritionBlock(food(NOW3), D.slice(7), TODAY);
  assertEquals(weeklyNutritionBlock(food([...before, ...NOW3]), D.slice(7), TODAY), seven);
  const line = "- Average daily protein over complete days: 120g (today's target: 150g)";
  assert(seven.weekSection.includes(`${line}\n`));
  const add = proteinBeforeText(food([...before, ...NOW3]), NOW);
  const fourteen = weeklyNutritionBlock(food([...before, ...NOW3]), D.slice(7), TODAY, add);
  assertEquals(fourteen, { ...seven, weekSection: seven.weekSection.replace(line, line + add) });
  assert(fourteen.weekSection.includes(`${line} (the 7 days before: 98g over 3 complete days)\n`));
});

Deno.test("index.ts: both reads ask for the same dates, both additions, the rule only with one of them (source)", async () => {
  const src = await Deno.readTextFile(new URL("./index.ts", import.meta.url));
  const code = src.replace(/\/\*[\s\S]*?\*\//g, " ").replace(/^\s*\/\/.*$/gm, "");
  const has = (s: string) => assertEquals(code.split(s).length - 1, 1, s);
  has("const weekBeforeOn = isWeekBeforeOn();");
  has("const reads = weekReads(now, weekBeforeOn);");
  has("readAdherenceInputs(supabase, targetUserId, reads.from, todayStr, reads.days, {");
  const nutrition = code.slice(code.indexOf('.from("nutrition_logs")'));
  assert(nutrition.slice(0, nutrition.indexOf(";")).includes('.gte("date", reads.from)'));
  has('const proteinBefore = weekBeforeOn ? proteinBeforeText(nutritionReads, now) : "";');
  has("weeklyNutritionBlock(nutritionReads, weekDates, todayStr, proteinBefore)");
  has('const sessionsBefore = weekBeforeOn ? sessionsBeforeText(adherenceInputs, adherence, anchor, now) : "";');
  // After the fold's catch: a fault in it cannot make this window's number "unavailable".
  assert(code.indexOf("adherence fold failed") < code.indexOf("const sessionsBefore ="));
  has("- Planned sessions completed: ${weekAdherenceText(adherence)}${sessionsBefore}\n");
  has(
    'const weekBeforeRule = sessionsBefore === "" && proteinBefore === "" ? "" : `\n- "The 7 days before" are the 7 days ' +
      'BEFORE the 7 days this report covers. Call them that; "last week" in this report is the report\'s own 7 days. Give ' +
      "the number in the brackets beside the report's own and do not judge the difference; neither it nor a session missed " +
      "in those days is a risk factor. Volume and top lift have no number for the 7 days before.`;",
  );
  has("say \"no data\" — do not invent.${weekBeforeRule}\n");
});
