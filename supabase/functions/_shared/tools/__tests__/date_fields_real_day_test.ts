// OI-538 Landing 3d-i: every coach tool date field accepts only a REAL calendar
// day (the one rule in ../iso_date.ts, already used by scheduleTemplate and
// swapWorkoutDays). Before, nine fields checked the shape only, so "2026-02-30"
// passed the schema and the client dropped or mis-read it. Diagnose b4d2e6.
import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { isRealCalendarDate, MONDAY_MESSAGE, REAL_DATE_MESSAGE } from "../iso_date.ts";
import { invalidArgsDetails } from "../../tool-loop.ts";
import { toolToFunctionDeclaration } from "../zodToGemini.ts";
import { applyParityDeclarations } from "../../parity_declarations.ts";
import { withoutDefaultFieldDescription } from "./default_description_golden.ts";
import { getPRTimelineTool } from "../progress/getPRTimeline.ts";
import { getNutritionHistoryTool } from "../nutrition/getNutritionHistory.ts";
import { shortenWorkoutTool } from "../workout/shortenWorkout.ts";
import { rescheduleWeekTool } from "../workout/rescheduleWeek.ts";
import { generateHotelWorkoutTool } from "../workout/generateHotelWorkout.ts";
import { switchGoalTool } from "../plan/switchGoal.ts";
import { regeneratePlanBlockTool } from "../plan/regeneratePlanBlock.ts";

// deno-lint-ignore no-explicit-any
type AnyTool = { name: string; schema: any };

// Each date field with the smallest valid args of its tool. `optional` = the
// field may be left out.
// `realDays`: two real days the field accepts (a week start must be a Monday).
const FIELDS: {
  tool: AnyTool;
  field: string;
  base: Record<string, unknown>;
  optional: boolean;
  realDays?: [string, string];
}[] = [
  { tool: getPRTimelineTool, field: "from", base: { exerciseId: "Squat" }, optional: true },
  { tool: getPRTimelineTool, field: "to", base: { exerciseId: "Squat" }, optional: true },
  {
    tool: getNutritionHistoryTool,
    field: "date_from",
    base: { date_from: "2026-11-01", date_to: "2026-11-02" },
    optional: false,
  },
  {
    tool: getNutritionHistoryTool,
    field: "date_to",
    base: { date_from: "2026-11-01", date_to: "2026-11-02" },
    optional: false,
  },
  { tool: shortenWorkoutTool, field: "date", base: { minutes: 30 }, optional: true },
  {
    tool: rescheduleWeekTool,
    field: "weekStart",
    base: { daysAvailable: [1, 3, 5] },
    optional: true,
    realDays: ["2026-11-30", "2028-02-28"], // both Mondays
  },
  { tool: generateHotelWorkoutTool, field: "startDate", base: { days: 2 }, optional: true },
  { tool: switchGoalTool, field: "startDate", base: { newGoal: "lose_fat" }, optional: true },
  { tool: regeneratePlanBlockTool, field: "startDate", base: { weeks: 4 }, optional: true },
];

// The shape message each field gives (getNutritionHistory keeps its own).
function shapeMessage(field: string): string {
  return field === "date_from" || field === "date_to"
    ? `${field} must be YYYY-MM-DD`
    : "must be YYYY-MM-DD";
}

function details(tool: AnyTool, args: Record<string, unknown>) {
  const r = tool.schema.safeParse(args);
  return r.success ? null : invalidArgsDetails(r.error.issues);
}

for (const f of FIELDS) {
  const label = `${f.tool.name}.${f.field}`;

  Deno.test(`${label}: an impossible day is refused with the real-date message`, () => {
    // B-pass seat A: a non-leap Feb 29 in both directions of the leap rule.
    for (const bad of ["2026-02-30", "2026-13-01", "2026-04-31", "2026-02-29", "2027-02-29"]) {
      assertEquals(
        details(f.tool, { ...f.base, [f.field]: bad }),
        [{ path: f.field, message: REAL_DATE_MESSAGE }],
        bad,
      );
    }
  });

  Deno.test(`${label}: a malformed string gets the shape message, then the real-date one`, () => {
    // B-pass seat A: trailing text pins the regex's anchors (a real day
    // followed by a time or a space is not a date).
    for (const bad of ["30-02-2026", "2026-02-03T10:00", "2026-02-03 ", " 2026-02-03"]) {
      assertEquals(details(f.tool, { ...f.base, [f.field]: bad }), [
        { path: f.field, message: shapeMessage(f.field) },
        { path: f.field, message: REAL_DATE_MESSAGE },
      ], JSON.stringify(bad));
    }
  });

  Deno.test(`${label}: a real day is accepted, a leap day included`, () => {
    const [a, b] = f.realDays ?? ["2026-11-30", "2028-02-29"];
    assertEquals(details(f.tool, { ...f.base, [f.field]: a }), null);
    assertEquals(details(f.tool, { ...f.base, [f.field]: b }), null);
  });

  if (f.optional) {
    Deno.test(`${label}: left out is still accepted (the refine runs before .optional())`, () => {
      const args = { ...f.base };
      delete args[f.field];
      assertEquals(details(f.tool, args), null);
    });
  }
}

// B-pass (seats A and C of 3d-i): a week start that is a real day but not a
// Monday would make the app read a week that spans two weeks.
Deno.test("rescheduleWeek.weekStart: a real day that is not a Monday is refused", () => {
  for (const notMonday of ["2026-12-01", "2026-12-06", "2028-02-29"]) {
    assertEquals(details(rescheduleWeekTool, { daysAvailable: [1], weekStart: notMonday }), [
      { path: "weekStart", message: MONDAY_MESSAGE },
    ], notMonday);
  }
  assertEquals(details(rescheduleWeekTool, { daysAvailable: [1], weekStart: "2026-04-20" }), null);
  // Delta seat: the words the model reads, not only the constant's identity.
  assertEquals(MONDAY_MESSAGE, "must be a Monday (the app's weeks start on Monday)");
});

Deno.test("isRealCalendarDate refuses trailing text and a non-leap Feb 29", () => {
  for (const v of ["2026-02-03x", "2026-02-03T10:00", "x2026-02-03", "2026-02-29", "2100-02-29"]) {
    assertEquals(isRealCalendarDate(v), false, v);
  }
  for (const v of ["2026-02-03", "2028-02-29", "2000-02-29"]) assertEquals(isRealCalendarDate(v), true, v);
});

// B-pass seat B: the path join and the cap, on hand-built issues (the old
// inline output: dotted path, numbers stringified, "" for an object-level
// issue, the first three in order).
Deno.test("invalidArgsDetails: dotted paths, an empty path, the first three issues", () => {
  assertEquals(
    invalidArgsDetails([
      { path: ["days", 0, "exercises"], message: "m1" },
      { path: [], message: "m2" },
      { path: ["a"], message: "m3" },
      { path: ["b"], message: "m4" },
      { path: ["c"], message: "m5" },
    ]),
    [
      { path: "days.0.exercises", message: "m1" },
      { path: "", message: "m2" },
      { path: "a", message: "m3" },
    ],
  );
});

Deno.test("both range fields bad: four issues, the model is told the first three in order", () => {
  const both = { exerciseId: "Squat", from: "x", to: "y" };
  const r = getPRTimelineTool.schema.safeParse(both);
  assertEquals(r.success ? 0 : r.error.issues.length, 4);
  assertEquals(details(getPRTimelineTool, both), [
    { path: "from", message: "must be YYYY-MM-DD" },
    { path: "from", message: REAL_DATE_MESSAGE },
    { path: "to", message: "must be YYYY-MM-DD" },
  ]);
  assertEquals(details(getPRTimelineTool, { exerciseId: "Squat", from: "x", to: "2026-02-30" }), [
    { path: "from", message: "must be YYYY-MM-DD" },
    { path: "from", message: REAL_DATE_MESSAGE },
    { path: "to", message: REAL_DATE_MESSAGE },
  ]);
});

Deno.test("the declared Gemini schema of the seven tools is byte-identical to main's", async () => {
  const golden = JSON.parse(
    await Deno.readTextFile(new URL("../../testdata/tool_declarations_pre_3d_i.json", import.meta.url)),
  );
  const tools: AnyTool[] = [
    getPRTimelineTool,
    getNutritionHistoryTool,
    shortenWorkoutTool,
    rescheduleWeekTool,
    generateHotelWorkoutTool,
    switchGoalTool,
    regeneratePlanBlockTool,
  ];
  assertEquals(Object.keys(golden).sort(), tools.map((t) => t.name).sort());
  for (const t of tools) {
    // OI-538 Landing 3d-iii: getNutritionHistory's description names the
    // today_nutrition keys now; with the parity texts OFF every one of the
    // seven is still byte-identical to the 3d-i golden.
    // deno-lint-ignore no-explicit-any
    const decl = toolToFunctionDeclaration(t as any);
    // Landing 4c: getNutritionHistory.aggregation's text now reaches the declaration (default_description_golden.ts).
    const off = withoutDefaultFieldDescription(
      applyParityDeclarations([decl], false),
      t.name === "getNutritionHistory" ? 1 : 0,
    )[0];
    assertEquals(JSON.stringify(off), JSON.stringify(golden[t.name]), t.name);
    // ON: the same structure; only description strings may differ.
    assertEquals(JSON.stringify(decl, stripDescriptions), JSON.stringify(golden[t.name], stripDescriptions), t.name);
  }
});

function stripDescriptions(key: string, value: unknown): unknown {
  return key === "description" ? undefined : value;
}
