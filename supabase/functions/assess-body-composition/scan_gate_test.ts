import { assertEquals, assertRejects } from "https://deno.land/std@0.224.0/assert/mod.ts";
import {
  MAX_IMAGE_CHARS,
  nextIstMidnight,
  refusalBeforeScan,
  refusalFor,
  type Reservation,
  runReserved,
  type ScanDb,
  type Work,
} from "./scan_gate.ts";

function fakeDb(outcome: string, finish: { data: unknown; error: unknown } = { data: true, error: null }) {
  const calls: [string, unknown][] = [];
  const db: ScanDb = {
    rpc: (fn, args) => {
      if (fn === "body_fat_scan_reserve") {
        calls.push(["reserve", args.p_pro]);
        return Promise.resolve({ data: [{ outcome, token: outcome === "ok" ? "t1" : null }], error: null });
      }
      calls.push(["finish", args.p_result]);
      return Promise.resolve(finish);
    },
  };
  return { db, calls };
}
const good = () => Promise.resolve<Work<string>>({ result: { bf_low: 15 } });

Deno.test("a good answer is kept, once", async () => {
  const { db, calls } = fakeDb("ok");
  assertEquals(await runReserved(db, "u", false, good), { result: { bf_low: 15 } });
  assertEquals(calls, [["reserve", false], ["finish", { bf_low: 15 }]]);
});

Deno.test("a failed answer gives the reservation back", async () => {
  const { db, calls } = fakeDb("ok");
  assertEquals(await runReserved(db, "u", false, () => Promise.resolve({ failed: "bad photo" })), {
    failed: "bad photo",
  });
  assertEquals(calls.at(-1), ["finish", null]);
});

Deno.test("a throw gives the reservation back and is rethrown", async () => {
  const { db, calls } = fakeDb("ok");
  await assertRejects(() => runReserved(db, "u", true, () => Promise.reject(new Error("boom"))), Error, "boom");
  assertEquals(calls.at(-1), ["finish", null]);
});

Deno.test("a result that could not be kept is not a success", async () => {
  for (const finish of [{ data: false, error: null }, { data: null, error: { message: "x" } }]) {
    const { db } = fakeDb("ok", finish);
    assertEquals(await runReserved(db, "u", false, good), { lost: true });
  }
});

Deno.test("a refusal runs no AI call", async () => {
  for (const outcome of ["free_used", "rate_limited", "in_progress", "too_many"] as const) {
    const { db, calls } = fakeDb(outcome);
    let ran = false;
    const out = await runReserved(db, "u", false, () => {
      ran = true;
      return good();
    });
    assertEquals(ran, false);
    assertEquals(calls.length, 1);
    assertEquals(out && "refused" in out && out.refused.outcome, outcome);
  }
});

Deno.test("a reservation that cannot be read is null", async () => {
  const db: ScanDb = { rpc: () => Promise.resolve({ data: null, error: { message: "down" } }) };
  assertEquals(await runReserved(db, "u", false, good), null);
});

Deno.test("a finish the database refuses gives the reservation back", async () => {
  const { db, calls } = fakeDb("ok", { data: null, error: { message: "bad json" } });
  await runReserved(db, "u", false, good);
  assertEquals(calls.map((c) => c[1]), [false, { bf_low: 15 }, null]);
});

Deno.test("before the scan: who is refused, and why", () => {
  const code = (pro: boolean, useFree: unknown, age: number | null, image: unknown = "aa") => {
    const r = refusalBeforeScan(pro, useFree, age, image);
    return r === null ? null : [r.status, r.body.code];
  };
  assertEquals(code(false, undefined, 30), [403, "pro_required"]);
  assertEquals(code(false, "true", 30), [403, "pro_required"]);
  assertEquals(code(false, true, 17), [403, "not_available"]);
  assertEquals(code(false, true, null), [403, "not_available"]);
  assertEquals(code(false, true, 18), null);
  assertEquals(code(true, undefined, null), null);
  assertEquals(code(true, undefined, null, ""), [400, undefined]);
  assertEquals(code(true, undefined, null, "a".repeat(MAX_IMAGE_CHARS)), null);
  assertEquals(code(true, undefined, null, "a".repeat(MAX_IMAGE_CHARS + 1)), [413, "unsuitable_image"]);
  assertEquals(refusalBeforeScan(false, true, null, "a")!.body.error, "Add your date of birth in Edit Profile to use the photo estimate.");
});

Deno.test("a reservation refused: the code, the stored result, the next date", () => {
  const r = (outcome: Reservation["outcome"]): Reservation => ({
    outcome,
    token: null,
    result: { bf_low: 9 },
    counted_at: "2026-12-01T00:00:00.000Z",
  });
  const used = refusalFor(false, r("free_used"));
  assertEquals([used.status, used.body.code, used.body.result], [403, "free_used", { bf_low: 9 }]);
  const limited = refusalFor(true, r("rate_limited"), new Date("2026-12-01T20:00:00.000Z"));
  assertEquals([limited.status, limited.body.code, limited.body.result], [429, "rate_limited", { bf_low: 9 }]);
  assertEquals(limited.body.next_allowed_at, "2026-12-02T18:30:00.000Z");
  assertEquals(limited.body.error, "That is all 3 estimates for today. Try again tomorrow.");
  assertEquals(refusalFor(false, r("in_progress")).body.code, "in_progress");
  assertEquals(refusalFor(false, r("too_many")).body.error, "Too many tries. Try again later, or type your body fat.");
  assertEquals(refusalFor(true, r("too_many")).body.error, "Too many tries. Try again tomorrow, or type your body fat.");
});

Deno.test("the daily limit starts again at IST midnight", () => {
  assertEquals(nextIstMidnight(new Date("2026-12-01T18:29:59.000Z")), "2026-12-01T18:30:00.000Z");
  assertEquals(nextIstMidnight(new Date("2026-12-01T18:30:00.000Z")), "2026-12-02T18:30:00.000Z");
});
