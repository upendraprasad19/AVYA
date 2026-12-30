import { assertEquals, assertRejects } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { runReserved, type ScanDb, type Work } from "./scan_gate.ts";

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
  assertEquals(await runReserved(db, "u", false, null, good), { result: { bf_low: 15 } });
  assertEquals(calls, [["reserve", false], ["finish", { bf_low: 15 }]]);
});

Deno.test("a failed answer gives the reservation back", async () => {
  const { db, calls } = fakeDb("ok");
  assertEquals(await runReserved(db, "u", false, null, () => Promise.resolve({ failed: "bad photo" })), {
    failed: "bad photo",
  });
  assertEquals(calls.at(-1), ["finish", null]);
});

Deno.test("a throw gives the reservation back and is rethrown", async () => {
  const { db, calls } = fakeDb("ok");
  await assertRejects(() => runReserved(db, "u", true, null, () => Promise.reject(new Error("boom"))), Error, "boom");
  assertEquals(calls.at(-1), ["finish", null]);
});

Deno.test("a result that could not be kept is not a success", async () => {
  for (const finish of [{ data: false, error: null }, { data: null, error: { message: "x" } }]) {
    const { db } = fakeDb("ok", finish);
    assertEquals(await runReserved(db, "u", false, null, good), { lost: true });
  }
});

Deno.test("a refusal runs no AI call", async () => {
  for (const outcome of ["free_used", "rate_limited", "in_progress", "too_many"] as const) {
    const { db, calls } = fakeDb(outcome);
    let ran = false;
    const out = await runReserved(db, "u", false, null, () => {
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
  assertEquals(await runReserved(db, "u", false, null, good), null);
});
