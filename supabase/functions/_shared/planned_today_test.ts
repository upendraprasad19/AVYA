import { assertEquals } from "https://deno.land/std@0.208.0/assert/mod.ts";
import { loadPlannedToday } from "./planned_today.ts";
import type { ScheduleDayRow } from "./schedule_rows.ts";

const TODAY = "2031-03-12";
const row = (over: Partial<ScheduleDayRow>): ScheduleDayRow => ({
  type: "workout", status: "planned", completed_at: null, reason: null, workout_name: "Push", template_id: null, ...over,
});

Deno.test("first month 3b: a sick day is nobody's workout today, with the streak protected or not", async () => {
  const days = new Map(Object.entries({
    planned: row({}),
    joined: row({ reason: "pre_onboarding" }),
    sick: row({ reason: "sick" }),
    sickRest: row({ reason: "sick", type: "rest", status: "rest" }),
  }).map(([u, r]) => [u, new Map([[TODAY, r]])]));
  let asked: string[] = [];
  const out = await loadPlannedToday({}, [...days.keys()], TODAY, {
    // deno-lint-ignore no-explicit-any
    loadScheduleDays: (() => Promise.resolve({ days, failed: false })) as any,
    // deno-lint-ignore no-explicit-any
    loadDayVetoes: ((_sb: unknown, asks: { userId: string }[]) => {
      asked = asks.map((a) => a.userId);
      return Promise.resolve({ statuses: new Map(), deletedTemplates: new Map(), failedUsers: new Set() });
      // deno-lint-ignore no-explicit-any
    }) as any,
  }, "test");
  assertEquals([...out.rows.keys()], ["planned", "joined"]);
  assertEquals(asked, ["planned", "joined"]);
});
