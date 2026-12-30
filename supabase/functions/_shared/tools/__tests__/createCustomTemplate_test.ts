import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { createCustomTemplateTool } from "../plan/createCustomTemplate.ts";
import type { ToolContext } from "../types.ts";

function ctx(): ToolContext {
  return { userId: "u1", isPro: false, sb: null as any, requestId: "test" };
}

const validExercise = {
  exerciseId: "bench_press",
  exerciseName: "Bench Press",
  sets: 4,
  reps: "8-12",
};

const validDay = {
  dayName: "Push Day",
  exercises: [validExercise],
};

Deno.test("createCustomTemplate — schema accepts minimal valid args", () => {
  const result = createCustomTemplateTool.schema.safeParse({
    name: "My Template",
    days: [validDay],
  });
  assertEquals(result.success, true);
});

Deno.test("createCustomTemplate — schema accepts full args (description + assignedDays)", () => {
  const result = createCustomTemplateTool.schema.safeParse({
    name: "Hypertrophy Split",
    description: "4-day split focused on muscle growth",
    days: [
      validDay,
      { dayName: "Pull Day", exercises: [validExercise] },
    ],
    assignedDays: [1, 4],
  });
  assertEquals(result.success, true);
});

Deno.test("createCustomTemplate — schema accepts optional restSeconds and durationSeconds on exercises", () => {
  const result = createCustomTemplateTool.schema.safeParse({
    name: "Mixed Template",
    days: [{
      dayName: "Day 1",
      exercises: [{
        exerciseId: "plank",
        exerciseName: "Plank",
        sets: 3,
        reps: "30s",
        restSeconds: 60,
        durationSeconds: 30,
      }],
    }],
  });
  assertEquals(result.success, true);
});

Deno.test("createCustomTemplate — schema rejects a blank name and accepts 1 and 2 characters (OI-604, the app's rule)", () => {
  assertEquals(createCustomTemplateTool.schema.safeParse({ name: "A", days: [validDay] }).success, true);
  assertEquals(createCustomTemplateTool.schema.safeParse({ name: "AB", days: [validDay] }).success, true);
  assertEquals(createCustomTemplateTool.schema.safeParse({ name: "", days: [validDay] }).success, false);
  const result = createCustomTemplateTool.schema.safeParse({
    name: "   ",
    days: [validDay],
  });
  assertEquals(result.success, false);
});

Deno.test("createCustomTemplate — schema rejects name > 60 chars", () => {
  const result = createCustomTemplateTool.schema.safeParse({
    name: "x".repeat(61),
    days: [validDay],
  });
  assertEquals(result.success, false);
});

Deno.test("createCustomTemplate — schema rejects empty days array", () => {
  const result = createCustomTemplateTool.schema.safeParse({
    name: "Template",
    days: [],
  });
  assertEquals(result.success, false);
});

Deno.test("createCustomTemplate — schema rejects > 7 days", () => {
  const days = Array.from({ length: 8 }, () => validDay);
  const result = createCustomTemplateTool.schema.safeParse({
    name: "Template",
    days,
  });
  assertEquals(result.success, false);
});

Deno.test("createCustomTemplate — schema rejects empty exercises in a day", () => {
  const result = createCustomTemplateTool.schema.safeParse({
    name: "Template",
    days: [{ dayName: "Push Day", exercises: [] }],
  });
  assertEquals(result.success, false);
});

Deno.test("createCustomTemplate — schema rejects > 15 exercises in a day", () => {
  const exercises = Array.from({ length: 16 }, () => validExercise);
  const result = createCustomTemplateTool.schema.safeParse({
    name: "Template",
    days: [{ dayName: "Push Day", exercises }],
  });
  assertEquals(result.success, false);
});

Deno.test("createCustomTemplate — schema rejects sets < 1", () => {
  const result = createCustomTemplateTool.schema.safeParse({
    name: "Template",
    days: [{
      dayName: "Push Day",
      exercises: [{ ...validExercise, sets: 0 }],
    }],
  });
  assertEquals(result.success, false);
});

Deno.test("createCustomTemplate — schema rejects sets > 10", () => {
  const result = createCustomTemplateTool.schema.safeParse({
    name: "Template",
    days: [{
      dayName: "Push Day",
      exercises: [{ ...validExercise, sets: 11 }],
    }],
  });
  assertEquals(result.success, false);
});

Deno.test("createCustomTemplate — schema rejects assignedDays out of range", () => {
  const result = createCustomTemplateTool.schema.safeParse({
    name: "Template",
    days: [validDay],
    assignedDays: [0, 8],
  });
  assertEquals(result.success, false);
});

Deno.test("createCustomTemplate — intentBuilder counts days and exercises", async () => {
  const intent = await createCustomTemplateTool.intentBuilder!({
    name: "Hypertrophy Split",
    days: [
      { dayName: "Push", exercises: [validExercise, validExercise] },
      { dayName: "Pull", exercises: [validExercise] },
      { dayName: "Legs", exercises: [validExercise, validExercise, validExercise] },
    ],
  }, ctx());
  assertEquals(intent.type, "create_custom_template");
  assertEquals(intent.payload.name, "Hypertrophy Split");
  assertEquals(intent.payload.description, null);
  assertEquals(intent.payload.assigned_days, []);
  assertEquals(intent.confirmationClass, "destructive");
  assertEquals(
    intent.previewSummary,
    "Create 3 templates: Hypertrophy Split (one per day, 6 exercises total)",
  );
});

Deno.test("createCustomTemplate — one day reads as one template", async () => {
  const intent = await createCustomTemplateTool.intentBuilder!({
    name: "Single",
    days: [validDay],
  }, ctx());
  assertEquals(intent.previewSummary, "Create template: Single (1 exercise)");
});

// B-pass seat C finding 4: each day is its own template, and a name is taken
// once, so a repeated day name is refused before the card (any case, any
// surrounding spaces) and the model is told which day.
Deno.test("createCustomTemplate — schema refuses a day name used twice, and says which", () => {
  const result = createCustomTemplateTool.schema.safeParse({
    name: "PPL",
    days: [
      { dayName: "Push", exercises: [validExercise] },
      { dayName: "Pull", exercises: [validExercise] },
      { dayName: " push ", exercises: [validExercise] },
    ],
  });
  assertEquals(result.success, false);
  if (!result.success) {
    const issue = result.error.issues[0];
    assertEquals(issue.path, ["days", 2, "dayName"]);
    assertEquals(issue.message, 'day name "push" is used twice; give each day its own name');
  }
});

// Delta seat finding 1: the same key the app uses (exerciseDuplicateKey over
// the saved name, a blank day saved as "Day N"), so the server refuses exactly
// what the app's create would refuse at APPLY.
function dayNameIssue(names: string[]) {
  const r = createCustomTemplateTool.schema.safeParse({
    name: "PPL",
    days: names.map((dayName) => ({ dayName, exercises: [validExercise] })),
  });
  return r.success ? null : r.error.issues[0];
}

Deno.test("createCustomTemplate — an inner double space is the same day name", () => {
  const issue = dayNameIssue(["Push Day", "Push  Day"]);
  assertEquals(issue?.path, ["days", 1, "dayName"]);
  assertEquals(issue?.message, 'day name "Push  Day" is used twice; give each day its own name');
});

Deno.test("createCustomTemplate — a curly apostrophe is the same day name", () => {
  assertEquals(dayNameIssue(["Child's Day", "Child\u2019s Day"])?.path, ["days", 1, "dayName"]);
});

Deno.test("createCustomTemplate — a blank day is Day N, and collides with a literal Day N", () => {
  const issue = dayNameIssue([" ", "Day 1"]);
  assertEquals(issue?.path, ["days", 1, "dayName"]);
  assertEquals(issue?.message, 'day name "Day 1" is used twice; give each day its own name');
});

Deno.test("createCustomTemplate — two blank days are Day 1 and Day 2, accepted", () => {
  assertEquals(dayNameIssue([" ", "  "]), null);
});

Deno.test("createCustomTemplate — schema accepts different day names", () => {
  const result = createCustomTemplateTool.schema.safeParse({
    name: "PPL",
    days: [
      { dayName: "Push", exercises: [validExercise] },
      { dayName: "Pull", exercises: [validExercise] },
    ],
  });
  assertEquals(result.success, true);
});

// B-pass seat C finding 3: the tool text states the app's rule (one template
// per day, nothing on the calendar), not just the absence of two words.
Deno.test("createCustomTemplate — the tool text says each day is its own template and nothing is scheduled", () => {
  const days = (createCustomTemplateTool.schema as any).shape.days.description as string;
  const all = [createCustomTemplateTool.description, days].join(" ");
  assertEquals(createCustomTemplateTool.description.includes("one per day of a split"), true);
  assertEquals(createCustomTemplateTool.description.includes("nothing is put on the calendar"), true);
  assertEquals(days.includes("saved as its own template"), true);
  assertEquals(days.includes("naming each day's own template for its date"), true);
  for (const banned of [/every day lands/i, /whole split/i, /any one id/i, /split's id/i, /group/i]) {
    assertEquals(banned.test(all), false, `tool text must not say ${banned}`);
  }
});

Deno.test("createCustomTemplate — intentBuilder passes through assignedDays + description", async () => {
  const intent = await createCustomTemplateTool.intentBuilder!({
    name: "Template",
    description: "Focus on hypertrophy",
    days: [validDay],
    assignedDays: [1, 4],
  }, ctx());
  assertEquals(intent.payload.description, "Focus on hypertrophy");
  assertEquals(intent.payload.assigned_days, [1, 4]);
});

Deno.test("createCustomTemplate — metadata", () => {
  assertEquals(createCustomTemplateTool.tier, "pro");
  assertEquals(createCustomTemplateTool.kind, "write");
  assertEquals(createCustomTemplateTool.family, "plan");
  assertEquals(createCustomTemplateTool.confirmationClass, "destructive");
});

Deno.test("createCustomTemplate: the model is told to name it by what it trains (web check O9)", () => {
  // deno-lint-ignore no-explicit-any
  const name = (createCustomTemplateTool.schema as any).shape.name.description as string;
  assertEquals(name.includes("by what it trains"), true);
  assertEquals(name.includes("never the user's name, a date or 'Custom'; if the user gives a name, use theirs"), true);
});
