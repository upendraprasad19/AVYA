// OI-538 Landing 4e-ii-a2-i: the weekly report's weight line by the app's rule (weight_block.ts).
import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { fakeSb } from "../_shared/tools/__tests__/fake_sb.ts";
import { readWeekWeights, weeklyWeightLine } from "./weight_block.ts";

const FROM = "2026-11-24";
const TO = "2026-11-30";
const row = (id: number, date: string, weight_kg: unknown, user_id = "u1") => ({ id, user_id, date, weight_kg });

async function lineFor(rows: unknown[], opts: Parameters<typeof fakeSb>[1] = {}) {
  // deno-lint-ignore no-explicit-any
  const { sb } = fakeSb({ weight_logs: rows as any[] }, opts);
  return weeklyWeightLine({ ...(await readWeekWeights(sb, "u1", FROM, TO)), from: FROM, to: TO });
}

Deno.test("an earlier weigh-in: the change since it, naming its day", async () => {
  assertEquals(
    await lineFor([row(1, "2026-10-01", 82), row(2, "2026-11-20", 80), row(3, "2026-11-25", 79.6), row(4, "2026-11-29", 79.2)]),
    "Weight change since the last weigh-in before these 7 days (2026-11-20): −0.8 kg",
  );
});

Deno.test("no earlier weigh-in, two in the window: first to last, within the 7 days", async () => {
  assertEquals(
    await lineFor([row(1, "2026-11-25", 80), row(2, "2026-11-29", 80.25)]),
    "Weight change over the last 7 days: +0.3 kg (within the 7 days)",
  );
});

Deno.test("one weigh-in and none earlier: its value, nothing to compare", async () => {
  assertEquals(
    await lineFor([row(1, "2026-11-27", 79.45)]),
    "Weight change over the last 7 days: one weigh-in (79.5 kg), none earlier to compare",
  );
});

Deno.test("no weigh-in in the window (an earlier one alone states nothing)", async () => {
  assertEquals(
    await lineFor([row(1, "2026-11-01", 80)]),
    "Weight change over the last 7 days: no weigh-in in the last 7 days",
  );
});

Deno.test("the anchor read failing alone is unavailable, never a change within the week", async () => {
  assertEquals(
    await lineFor([row(1, "2026-11-25", 80), row(2, "2026-11-29", 79)], {
      failIf: (c) => c.table === "weight_logs" && c.filters.some(([op]) => op === "lt"),
    }),
    "Weight change over the last 7 days: unavailable (the weigh-in read failed)",
  );
});

Deno.test("the window read failing alone is unavailable, never no weigh-in", async () => {
  assertEquals(
    await lineFor([row(1, "2026-11-25", 80)], {
      failIf: (c) => c.table === "weight_logs" && c.filters.some(([op]) => op === "gte"),
    }),
    "Weight change over the last 7 days: unavailable (the weigh-in read failed)",
  );
});

Deno.test("a read that throws is unavailable", async () => {
  // fakeSb never throws; this client's builder rejects.
  // deno-lint-ignore no-explicit-any
  const b: any = {};
  for (const m of ["from", "select", "eq", "gte", "lte", "lt", "gt", "order", "limit"]) b[m] = () => b;
  b.then = (_r: unknown, reject: (e: unknown) => void) => Promise.reject(new Error("socket")).then(undefined, reject);
  const w = await readWeekWeights(b, "u1", FROM, TO);
  assertEquals(w.windowFailed && w.anchorFailed, true);
  assertEquals(
    weeklyWeightLine({ ...w, from: FROM, to: TO }),
    "Weight change over the last 7 days: unavailable (the weigh-in read failed)",
  );
});

Deno.test("a read answering no error and no list is unavailable, never an empty week (B-pass A-F1)", async () => {
  // deno-lint-ignore no-explicit-any
  const b: any = {};
  for (const m of ["from", "select", "eq", "gte", "lte", "lt", "gt", "order", "limit"]) b[m] = () => b;
  b.then = (resolve: (v: unknown) => void) => resolve({ data: null, error: null });
  const w = await readWeekWeights(b, "u1", FROM, TO);
  assertEquals(w.windowFailed && w.anchorFailed, true);
  assertEquals(
    weeklyWeightLine({ ...w, from: FROM, to: TO }),
    "Weight change over the last 7 days: unavailable (the weigh-in read failed)",
  );
});

Deno.test("a non-positive earlier row is never the anchor", async () => {
  assertEquals(
    await lineFor([row(1, "2026-11-10", 81), row(2, "2026-11-20", 0), row(3, "2026-11-28", 80)]),
    "Weight change since the last weigh-in before these 7 days (2026-11-10): −1.0 kg",
  );
});

Deno.test("another user's rows are never read", async () => {
  assertEquals(
    await lineFor([row(1, "2026-11-20", 95, "u2"), row(2, "2026-11-26", 90, "u2"), row(3, "2026-11-28", 80)]),
    "Weight change over the last 7 days: one weigh-in (80.0 kg), none earlier to compare",
  );
});
