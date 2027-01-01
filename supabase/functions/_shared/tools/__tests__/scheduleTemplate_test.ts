import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { scheduleTemplateTool } from "../plan/scheduleTemplate.ts";
import type { ToolContext } from "../types.ts";

// Landing 2b: each date names its own template (`assignments`). The old shape
// (`templateId` + `dates`, one id fanned out over a hidden group) is refused.

function ctx(): ToolContext {
  return { userId: "u1", isPro: false, sb: null as any, requestId: "test" };
}

const pair = (templateId: string, date: string) => ({ templateId, date });

Deno.test("scheduleTemplate — schema accepts one assignment", () => {
  const result = scheduleTemplateTool.schema.safeParse({
    assignments: [pair("tmpl_a", "2026-04-21")],
  });
  assertEquals(result.success, true);
});

Deno.test("scheduleTemplate — schema accepts 14 assignments naming different templates", () => {
  const assignments = Array.from(
    { length: 14 },
    (_, i) => pair(`tmpl_${i}`, `2026-04-${String(10 + i).padStart(2, "0")}`),
  );
  const result = scheduleTemplateTool.schema.safeParse({ assignments });
  assertEquals(result.success, true);
});

Deno.test("scheduleTemplate — schema accepts one template on several dates", () => {
  const result = scheduleTemplateTool.schema.safeParse({
    assignments: [pair("tmpl_a", "2026-04-21"), pair("tmpl_a", "2026-04-23")],
  });
  assertEquals(result.success, true);
});

Deno.test("scheduleTemplate — schema rejects an empty list", () => {
  const result = scheduleTemplateTool.schema.safeParse({ assignments: [] });
  assertEquals(result.success, false);
});

Deno.test("scheduleTemplate — schema rejects 15 assignments", () => {
  const assignments = Array.from(
    { length: 15 },
    (_, i) => pair("tmpl_a", `2026-04-${String(10 + i).padStart(2, "0")}`),
  );
  const result = scheduleTemplateTool.schema.safeParse({ assignments });
  assertEquals(result.success, false);
});

Deno.test("scheduleTemplate — schema rejects a malformed or partial date", () => {
  for (const date of ["20-04-2026", "2026-04", "April 22"]) {
    const result = scheduleTemplateTool.schema.safeParse({
      assignments: [pair("tmpl_a", "2026-04-21"), pair("tmpl_b", date)],
    });
    assertEquals(result.success, false, date);
  }
});

Deno.test("scheduleTemplate — schema rejects a date listed twice, and says which", () => {
  const result = scheduleTemplateTool.schema.safeParse({
    assignments: [
      pair("tmpl_a", "2026-04-21"),
      pair("tmpl_b", "2026-04-22"),
      pair("tmpl_c", "2026-04-21"),
    ],
  });
  assertEquals(result.success, false);
  if (!result.success) {
    assertEquals(result.error.issues.length, 1);
    assertEquals(result.error.issues[0].path, ["assignments", 2, "date"]);
    assertEquals(
      result.error.issues[0].message,
      "date 2026-04-21 is listed twice; a date takes one template",
    );
  }
});

Deno.test("scheduleTemplate — schema rejects an empty templateId", () => {
  const result = scheduleTemplateTool.schema.safeParse({
    assignments: [pair("", "2026-04-21")],
  });
  assertEquals(result.success, false);
});

Deno.test("scheduleTemplate — the old shape (templateId + dates) is refused", () => {
  const result = scheduleTemplateTool.schema.safeParse({
    templateId: "tmpl_a",
    dates: ["2026-04-21"],
  });
  assertEquals(result.success, false);
});

Deno.test("scheduleTemplate — intentBuilder payload names a template per date", async () => {
  const intent = await scheduleTemplateTool.intentBuilder!({
    assignments: [
      pair("tmpl_push", "2026-04-21"),
      pair("tmpl_pull", "2026-04-23"),
      pair("tmpl_legs", "2026-04-25"),
    ],
  }, ctx());
  assertEquals(intent.type, "schedule_template");
  assertEquals(intent.payload, {
    assignments: [
      { template_id: "tmpl_push", date: "2026-04-21" },
      { template_id: "tmpl_pull", date: "2026-04-23" },
      { template_id: "tmpl_legs", date: "2026-04-25" },
    ],
  });
  assertEquals(intent.confirmationClass, "destructive");
  assertEquals(intent.previewSummary, "Schedule template across 3 dates");
});

Deno.test("scheduleTemplate — intentBuilder uses singular 'date' for one date", async () => {
  const intent = await scheduleTemplateTool.intentBuilder!({
    assignments: [pair("tmpl_a", "2026-04-21")],
  }, ctx());
  assertEquals(intent.previewSummary, "Schedule template across 1 date");
});

// B-pass seat C finding 1: the summary counts DATES, also when one template
// goes on several of them.
Deno.test("scheduleTemplate — intentBuilder counts dates, not templates", async () => {
  const intent = await scheduleTemplateTool.intentBuilder!({
    assignments: [pair("tmpl_a", "2026-04-21"), pair("tmpl_a", "2026-04-23")],
  }, ctx());
  assertEquals(intent.previewSummary, "Schedule template across 2 dates");
});

// B-pass seat C finding 2: a date is a real calendar day with nothing after it
// (the same rule as swapWorkoutDays, ../iso_date.ts).
Deno.test("scheduleTemplate — schema rejects trailing text and impossible days", () => {
  for (const bad of ["2026-04-21T10:00", "2026-04-21junk", "2026-02-31", "2026-13-01", "2026-00-10"]) {
    const result = scheduleTemplateTool.schema.safeParse({
      assignments: [pair("tmpl_a", bad)],
    });
    assertEquals(result.success, false, `${bad} must be refused`);
  }
  const leap = scheduleTemplateTool.schema.safeParse({
    assignments: [pair("tmpl_a", "2028-02-29")],
  });
  assertEquals(leap.success, true);
});

Deno.test("scheduleTemplate — metadata", () => {
  assertEquals(scheduleTemplateTool.tier, "pro");
  assertEquals(scheduleTemplateTool.kind, "write");
  assertEquals(scheduleTemplateTool.family, "plan");
  assertEquals(scheduleTemplateTool.confirmationClass, "destructive");
});

Deno.test("scheduleTemplate — the description keeps the sentence the write-claim rule rewrites, and no fan-out promise", () => {
  // write_claim_prompt.ts replaces this exact sentence (TEMPLATE_OLD_EXAMPLE).
  assertEquals(
    scheduleTemplateTool.description.includes(
      "'Saved! Want me to schedule it for Mon/Wed/Fri?'",
    ),
    true,
  );
  assertEquals(/group/i.test(scheduleTemplateTool.description), false);
  assertEquals(/fan/i.test(scheduleTemplateTool.description), false);
});

// B-pass seat C findings 3 and 6: the text states the rule (each date names
// its own template; a new template's id comes from saved_templates on a later
// turn), and no wording that resolves one id into several days.
Deno.test("scheduleTemplate — the tool text says each date names its own template", () => {
  const field = (scheduleTemplateTool.schema as any).shape.assignments.description as string;
  const all = [scheduleTemplateTool.description, field].join(" ");
  assertEquals(scheduleTemplateTool.description.includes("Each date names its own template"), true);
  assertEquals(field.includes("give each date the id of the day that belongs on it"), true);
  assertEquals(
    scheduleTemplateTool.description.includes("read its id from `snapshot.saved_templates[]` on a later turn, never guess it"),
    true,
  );
  // Delta seat finding 4: why the id is not there yet.
  assertEquals(
    scheduleTemplateTool.description.includes("has no id until the user APPLIES that card"),
    true,
  );
  for (const banned of [/any one id/i, /whole split/i, /every day of the split/i, /split's id/i]) {
    assertEquals(banned.test(all), false, `tool text must not say ${banned}`);
  }
});
