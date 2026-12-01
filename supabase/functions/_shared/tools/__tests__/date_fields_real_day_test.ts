// OI-538 Landing 3d-i: every coach tool date field accepts only a REAL calendar
// day (the one rule in ../iso_date.ts, already used by scheduleTemplate and
// swapWorkoutDays). Before, nine fields checked the shape only, so "2026-02-30"
// passed the schema and the client dropped or mis-read it. Diagnose b4d2e6.
import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { REAL_DATE_MESSAGE } from "../iso_date.ts";
import { invalidArgsDetails } from "../../tool-loop.ts";
import { toolToFunctionDeclaration } from "../zodToGemini.ts";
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
const FIELDS: { tool: AnyTool; field: string; base: Record<string, unknown>; optional: boolean }[] = [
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
  { tool: rescheduleWeekTool, field: "weekStart", base: { daysAvailable: [1, 3, 5] }, optional: true },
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
    for (const bad of ["2026-02-30", "2026-13-01", "2026-04-31"]) {
      assertEquals(
        details(f.tool, { ...f.base, [f.field]: bad }),
        [{ path: f.field, message: REAL_DATE_MESSAGE }],
        bad,
      );
    }
  });

  Deno.test(`${label}: a malformed string gets the shape message, then the real-date one`, () => {
    assertEquals(details(f.tool, { ...f.base, [f.field]: "30-02-2026" }), [
      { path: f.field, message: shapeMessage(f.field) },
      { path: f.field, message: REAL_DATE_MESSAGE },
    ]);
  });

  Deno.test(`${label}: a real day is accepted, a leap day included`, () => {
    assertEquals(details(f.tool, { ...f.base, [f.field]: "2026-11-30" }), null);
    assertEquals(details(f.tool, { ...f.base, [f.field]: "2028-02-29" }), null);
  });

  if (f.optional) {
    Deno.test(`${label}: left out is still accepted (the refine runs before .optional())`, () => {
      const args = { ...f.base };
      delete args[f.field];
      assertEquals(details(f.tool, args), null);
    });
  }
}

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
    // deno-lint-ignore no-explicit-any
    assertEquals(JSON.stringify(toolToFunctionDeclaration(t as any)), JSON.stringify(golden[t.name]), t.name);
  }
});
