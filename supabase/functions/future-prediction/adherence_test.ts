// OI-538 Landing 4b-i: future-prediction's 4-week adherence reads the app's week rows with the app's completion rule
// (blank days between the first and the last row count as missed), and tells "no history" and "read failed" from a
// real rate (both -> null, the caller's flat fallback).
import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { adherenceOverFourWeeks } from "./adherence.ts";

type Row = { day: string; type?: string; status: string | null };

// deno-lint-ignore no-explicit-any
function fakeDb(rows: Row[], opts: { failRows?: boolean; failBounds?: boolean } = {}): any {
  const calls: string[] = [];
  const chain = (p: Promise<unknown>) => Object.assign(p, { limit: () => p });
  return {
    calls,
    rpc(name: string, args: Record<string, unknown>) {
      calls.push(name);
      if (name === "schedule_day_rows") {
        if (opts.failRows) return chain(Promise.resolve({ data: null, error: { code: "X" } }));
        const from = args.p_from as string;
        const to = args.p_to as string;
        const data = (args.p_offset as number) > 0 ? [] : rows
          .filter((r) => r.day >= from && r.day <= to)
          .map((r) => ({
            user_id: "u1",
            day: r.day,
            type: r.type ?? "workout",
            status: r.status,
            completed_at: null,
            reason: null,
            workout_name: null,
            template_id: null,
          }));
        return chain(Promise.resolve({ data, error: null }));
      }
      if (name === "schedule_day_bounds") {
        if (opts.failBounds) return chain(Promise.resolve({ data: null, error: { code: "X" } }));
        const days = rows.map((r) => r.day).sort();
        const data = days.length === 0
          ? []
          : [{ user_id: "u1", first_day: days[0], last_day: days.at(-1), skipped_weeks: 0, manifest_skipped: false }];
        return chain(Promise.resolve({ data, error: null }));
      }
      throw new Error(`unexpected rpc ${name}`);
    },
  };
}

const today = "2031-06-15";
const opts = { todayIST: today, retryDelayMs: 0 };

Deno.test("adherence: completed / scheduled over the week rows, a blank day between rows is a miss", async () => {
  const rows: Row[] = [
    { day: "2031-06-10", status: "completed" },
    // 06-11 blank: missed (between the first and the last row, before today)
    { day: "2031-06-12", status: "completed" },
    { day: "2031-06-13", status: "planned" },
    { day: "2031-06-14", status: "rest", type: "rest" },
  ];
  // scheduled: 06-10, 06-11 (blank), 06-12, 06-13 = 4; completed 2.
  assertEquals(await adherenceOverFourWeeks(fakeDb(rows), "u1", opts), 0.5);
});

Deno.test("adherence: the kill switch DISABLE_LAPSE_GAP_POLICY leaves the blank day out", async () => {
  const rows: Row[] = [
    { day: "2031-06-10", status: "completed" },
    { day: "2031-06-12", status: "completed" },
  ];
  Deno.env.set("DISABLE_LAPSE_GAP_POLICY", "true");
  try {
    assertEquals(await adherenceOverFourWeeks(fakeDb(rows), "u1", opts), 1);
  } finally {
    Deno.env.delete("DISABLE_LAPSE_GAP_POLICY");
  }
  assertEquals(await adherenceOverFourWeeks(fakeDb(rows), "u1", opts), 2 / 3);
});

Deno.test("adherence: no rows, or only rest rows, is no history (null), not 0 %", async () => {
  assertEquals(await adherenceOverFourWeeks(fakeDb([]), "u1", opts), null);
  assertEquals(
    await adherenceOverFourWeeks(fakeDb([{ day: "2031-06-14", status: "rest", type: "rest" }]), "u1", opts),
    null,
  );
});

Deno.test("adherence: an all-moved window is history with rate 0 (as before)", async () => {
  const rows: Row[] = [{ day: "2031-06-12", status: "moved" }, { day: "2031-06-13", status: "dropped" }];
  assertEquals(await adherenceOverFourWeeks(fakeDb(rows), "u1", opts), 0);
});

Deno.test("adherence: a failed rows read or bounds read is null (the fallback), never 0", async () => {
  const rows: Row[] = [{ day: "2031-06-12", status: "completed" }];
  assertEquals(await adherenceOverFourWeeks(fakeDb(rows, { failRows: true }), "u1", opts), null);
  assertEquals(await adherenceOverFourWeeks(fakeDb(rows, { failBounds: true }), "u1", opts), null);
});
