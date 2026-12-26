// OI-604 (rule 25): the name of a new custom exercise or template is the app's rule. Fixture shared
// with test/contracts/custom_name_parity_test.dart, which runs the same cases through the app's own
// `customNameError` (lib/core/services/custom_exercise_rules.dart).
//
// Run: ~/.deno/bin/deno test --node-modules-dir=none --allow-read --allow-env \
//      supabase/functions/_shared/custom_name_rules_test.ts
import { assert, assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { CUSTOM_NAME_MAX, CUSTOM_NAME_MAX_UNITS, customNameError, shownLength } from "./custom_name_rules.ts";
import { createCustomExerciseTool } from "./tools/workout/createCustomExercise.ts";
import { createCustomTemplateTool } from "./tools/plan/createCustomTemplate.ts";

interface Case { id: string; raw: string; ok: boolean; reason?: "empty" | "long" }
const fixture = JSON.parse(
  await Deno.readTextFile(new URL("./testdata/custom_name_fixture.json", import.meta.url)),
) as {
  max: number;
  max_units: number;
  messages: Record<string, Record<string, string>>;
  shown: { text: string; shown: number }[];
  cases: Case[];
};

const WHATS = ["Exercise", "Template"] as const;

Deno.test("custom name: the port's numbers are the fixture's", () => {
  assertEquals(CUSTOM_NAME_MAX, fixture.max);
  assertEquals(CUSTOM_NAME_MAX_UNITS, fixture.max_units);
  assert(fixture.cases.length >= 28);
});

Deno.test("custom name: characters are counted as a person sees them (OI-756)", () => {
  assert(fixture.shown.length >= 11);
  for (const c of fixture.shown) assertEquals(shownLength(c.text), c.shown, c.text);
});

Deno.test("custom name: every fixture case through the port, both wordings", () => {
  for (const what of WHATS) {
    for (const c of fixture.cases) {
      const want = c.ok ? null : fixture.messages[what][c.reason!];
      assertEquals(customNameError(c.raw, what), want, `${what} ${c.id}`);
    }
  }
});

const exerciseArgs = (name: string) => ({
  name,
  category: "pull",
  equipment: "bodyweight",
  loggingType: "weight_reps",
});
const templateArgs = (name: string) => ({
  name,
  days: [{ dayName: "Push Day", exercises: [{ exerciseId: "Bench Press", exerciseName: "Bench Press", sets: 3, reps: "8-12" }] }],
});

Deno.test("custom name: both tools' schemas refuse exactly the fixture's refusals, with the rule's message", () => {
  for (const c of fixture.cases) {
    const ex = createCustomExerciseTool.schema.safeParse(exerciseArgs(c.raw));
    const tp = createCustomTemplateTool.schema.safeParse(templateArgs(c.raw));
    for (const [what, r] of [["Exercise", ex], ["Template", tp]] as const) {
      const nameIssues = r.success ? [] : r.error.issues.filter((i) => i.path.join(".") === "name");
      if (c.ok) {
        assert(r.success, `${what} ${c.id}: the whole call is accepted`);
        assertEquals(nameIssues.length, 0, `${what} ${c.id}`);
      } else {
        assertEquals(nameIssues.map((i) => i.message), [fixture.messages[what][c.reason!]], `${what} ${c.id}`);
      }
    }
  }
});

Deno.test("custom name: neither tool file carries its own length bound on the name", async () => {
  for (const f of ["./tools/workout/createCustomExercise.ts", "./tools/plan/createCustomTemplate.ts"]) {
    const src = await Deno.readTextFile(new URL(f, import.meta.url));
    const nameField = src.slice(src.indexOf("  name: z.string()"), src.indexOf(".describe(", src.indexOf("  name: z.string()")));
    assert(nameField.includes("customNameError("), f);
    assert(!/\.(min|max|length)\(/.test(nameField), f);
  }
});

Deno.test("createCustomTemplate: a day name is trimmed the way Dart trims (U+0085)", () => {
  const nel = String.fromCharCode(0x85);
  const day = (dayName: string) => ({ dayName, exercises: [{ exerciseId: "Bench Press", exerciseName: "Bench Press", sets: 3, reps: "8-12" }] });
  const dayIssues = (r: ReturnType<typeof createCustomTemplateTool.schema.safeParse>) =>
    r.success ? [] : r.error.issues.map((i) => i.message);
  // Controls: the fixture days are valid, and two different names pass.
  assert(createCustomTemplateTool.schema.safeParse({ name: "Split", days: [day("Push"), day("Pull")] }).success);
  // Dart's trim() strips U+0085, so the app reads both as "Push": the same name twice.
  const twice = createCustomTemplateTool.schema.safeParse({ name: "Split", days: [day("Push"), day(`Push${nel}`)] });
  assertEquals(dayIssues(twice), ['day name "Push" is used twice; give each day its own name']);
  // A day name that is only U+0085 is blank to the app: it is saved as "Day 2", which here repeats day 1.
  const blank = createCustomTemplateTool.schema.safeParse({ name: "Split", days: [day("Day 2"), day(nel)] });
  assertEquals(dayIssues(blank), ['day name "Day 2" is used twice; give each day its own name']);
});
