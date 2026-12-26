// OI-538 Landing 4a B-pass seat C F6: the Saturday callout's gates, behaviourally (an inverted deep-streak gate and a
// Friday check both survived the source pins). The clock and the deep-streak read go through the options seam.
// deno-lint-ignore-file no-explicit-any
import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { checkFirstInStreakSaturday, SATURDAY_IN_STREAK_TEXT } from "./saturday.ts";

/** 2026-12-05 is a Saturday; 10:00 IST = 04:30 UTC. */
const SAT_10_IST = Date.parse("2026-12-05T04:30:00Z");
const FRI_10_IST = Date.parse("2026-12-04T04:30:00Z");
/** 2026-12-05 00:10 IST is Friday 18:40 UTC: Saturday in IST, Friday in UTC. */
const SAT_0010_IST = Date.parse("2026-12-04T18:40:00Z");

function countDb(count: number | null) {
  const calls: Array<Record<string, unknown>> = [];
  const db = {
    from(table: string) {
      const q: Record<string, unknown> = { table };
      const b: any = {
        select: (_c: string, o: unknown) => {
          q.select = o;
          return b;
        },
        eq: (c: string, v: unknown) => {
          q[`eq:${c}`] = v;
          return b;
        },
        gte: (c: string, v: unknown) => {
          q[`gte:${c}`] = v;
          return b;
        },
        lt: (c: string, v: unknown) => {
          q[`lt:${c}`] = v;
          calls.push(q);
          return Promise.resolve({ count, error: null });
        },
      };
      return b;
    },
  };
  return { db, calls };
}

const deep = (v: boolean) => {
  const seen: Array<[string, number]> = [];
  const fn = (async (_sb: unknown, userId: string, now?: Date) => {
    seen.push([userId, now?.getTime() ?? -1]);
    return v;
  }) as any;
  return { fn, seen };
};

Deno.test("Saturday in IST + deep streak + a workout today -> the callout with its gate's copy", async () => {
  const { db, calls } = countDb(1);
  const d = deep(true);
  const m = await checkFirstInStreakSaturday(db, "u1", { nowMs: SAT_10_IST, readDeep: d.fn });
  assertEquals(m, { type: "saturday_in_streak", text: SATURDAY_IN_STREAK_TEXT });
  assertEquals(d.seen, [["u1", SAT_10_IST]]);
  assertEquals(calls.length, 1);
  assertEquals(calls[0]["eq:user_id"], "u1");
  assertEquals(calls[0]["gte:logged_at"], "2026-12-05T00:00:00+05:30");
  assertEquals(calls[0]["lt:logged_at"], "2026-12-06T00:00:00+05:30");
});

Deno.test("no deep streak -> nothing, and today's log is never read", async () => {
  const { db, calls } = countDb(1);
  assertEquals(await checkFirstInStreakSaturday(db, "u1", { nowMs: SAT_10_IST, readDeep: deep(false).fn }), null);
  assertEquals(calls.length, 0);
});

Deno.test("not Saturday in IST -> nothing, the gate is never read", async () => {
  const { db } = countDb(1);
  const d = deep(true);
  assertEquals(await checkFirstInStreakSaturday(db, "u1", { nowMs: FRI_10_IST, readDeep: d.fn }), null);
  assertEquals(d.seen.length, 0);
});

Deno.test("Saturday in IST while still Friday in UTC counts as Saturday", async () => {
  const { db, calls } = countDb(2);
  const m = await checkFirstInStreakSaturday(db, "u1", { nowMs: SAT_0010_IST, readDeep: deep(true).fn });
  assertEquals(m?.type, "saturday_in_streak");
  assertEquals(calls[0]["gte:logged_at"], "2026-12-05T00:00:00+05:30");
  assertEquals(calls[0]["lt:logged_at"], "2026-12-06T00:00:00+05:30"); // B-pass delta D5: the whole IST day
});

Deno.test("no workout logged today -> nothing", async () => {
  for (const c of [0, null]) {
    const { db } = countDb(c);
    assertEquals(await checkFirstInStreakSaturday(db, "u1", { nowMs: SAT_10_IST, readDeep: deep(true).fn }), null);
  }
});
