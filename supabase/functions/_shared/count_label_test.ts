import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { countLabel } from "./count_label.ts";
import { createCustomTemplateTool } from "./tools/plan/createCustomTemplate.ts";
import { regeneratePlanBlockTool } from "./tools/plan/regeneratePlanBlock.ts";
import { switchGoalTool } from "./tools/plan/switchGoal.ts";
import { logSetPreview } from "./tools/workout/logSet.ts";
import type { ToolDefinition } from "./tools/types.ts";
import { modifyWorkoutForInjuryTool } from "./tools/workout/modifyWorkoutForInjury.ts";

Deno.test("countLabel: one is one, everything else is many", () => {
  assertEquals([0, 1, 2, "1", "8-12"].map((n) => countLabel(n, "rep")), ["0 reps", "1 rep", "2 reps", "1 rep", "8-12 reps"]);
});

// deno-lint-ignore no-explicit-any
const preview = async (tool: ToolDefinition<any>, args: any): Promise<string> =>
  (await tool.intentBuilder!(args, {} as never)).previewSummary;

Deno.test("the coach's cards: one set, one rep, one day, one week, one exercise", async () => {
  const texts = [
    logSetPreview({ exerciseId: "Squat", weightKg: 80, reps: 10, sets: 1 }),
    logSetPreview({ exerciseId: "Carry", weightKg: 40, reps: 1, sets: 1, durationSeconds: 90 }),
    await preview(modifyWorkoutForInjuryTool, { bodyPart: "knee", severity: "mild", daysAhead: 1 }),
    await preview(regeneratePlanBlockTool, { weeks: 1, daysPerWeek: 1 }),
    await preview(switchGoalTool, { newGoal: "cut", weeks: 1 }),
    await preview(createCustomTemplateTool, {
      name: "Split",
      days: [{ dayName: "A", exercises: [{ exerciseName: "Squat", sets: 3, reps: 5 }] }, { dayName: "B", exercises: [] }],
    }),
  ];
  for (const t of texts) if (/\b1 (sets|reps|days|weeks|exercises)\b/.test(t)) throw new Error(t);
  assertEquals(texts[0], "Log: Squat 80kg × 10 × 1 set");
  assertEquals(texts[1], "Log: Carry 40kg · 1 rep · 90 s × 1 set");
  assertEquals(texts[2], "Modify next 1 day for mild knee injury");
});
