// OI-538 Landing 4c: the rank completion port against the shared fixture (the Dart side,
// test/contracts/server_completion_parity_test.dart, checks the app against the SAME expectations), plus the loader's
// per-chunk failure direction.
import { assert, assertEquals } from "https://deno.land/std@0.168.0/testing/asserts.ts";
import { completionRateOverWindow, loadBounds, loadCompletionRates } from "./schedule_completion.ts";
import type { ScheduleDayRow } from "./schedule_rows.ts";

const fixture = JSON.parse(
  await Deno.readTextFile(new URL("./testdata/completion_fixture.json", import.meta.url)),
);

function rowsOf(raw: Record<string, Record<string, string>>): Map<string, ScheduleDayRow> {
  const m = new Map<string, ScheduleDayRow>();
  for (const [d, r] of Object.entries(raw)) {
    m.set(d, {
      type: r.type ?? null,
      status: r.status ?? null,
      completed_at: null,
      reason: r.reason ?? null,
      workout_name: null,
      template_id: null,
    });
  }
  return m;
}

const rate = ([c, s]: [number, number]) => (s === 0 ? 0 : c / s);

for (const c of fixture.cases) {
  Deno.test(`completion fixture: ${c.name}`, () => {
    const rows = rowsOf(c.rows);
    const keys = [...rows.keys()].sort();
    const bounds = keys.length ? { first: keys[0], last: keys[keys.length - 1] } : null;
    assertEquals(completionRateOverWindow(rows, bounds, fixture.today, fixture.window_weeks, true), rate(c.lapse_on));
    assertEquals(completionRateOverWindow(rows, bounds, fixture.today, fixture.window_weeks, false), rate(c.lapse_off));
  });
}

Deno.test("completion: no rows, no bounds, a zero window", () => {
  assertEquals(completionRateOverWindow(undefined, null, "2026-12-02", 4, true), 0);
  const rows = rowsOf({ "2026-12-01": { type: "workout", status: "completed" } });
  assertEquals(completionRateOverWindow(rows, null, "2026-12-02", 0, true), 0);
  // A zero or negative window is 0 even with a completed row on today (the app returns 0.0; B-pass seat A F4).
  const today = rowsOf({ "2026-12-02": { type: "workout", status: "completed" } });
  assertEquals(completionRateOverWindow(today, null, "2026-12-02", 0, true), 0);
  assertEquals(completionRateOverWindow(today, null, "2026-12-02", -1, true), 0);
  assertEquals(completionRateOverWindow(today, null, "2026-12-02", 1, true), 1);
  assertEquals(completionRateOverWindow(rows, null, "2026-12-02", 4, true), 1);
});

Deno.test("completion: the window is 4 weeks back through today (29 dates)", () => {
  const rows = rowsOf({
    "2026-11-03": { type: "workout", status: "planned" }, // one day before the window: not read
    "2026-11-04": { type: "workout", status: "completed" }, // the first window date
  });
  assertEquals(completionRateOverWindow(rows, null, "2026-12-02", 4, false), 1);
});

// deno-lint-ignore no-explicit-any
function fakeDb(opts: { failRowsFor?: string; failBoundsFor?: string; boundsShape?: unknown; skipped?: Record<string, [number, boolean]> }): any {
  // The bounds read chains `.limit(n)` (the unbounded-read gate); the answer is a thenable with it.
  const chain = (p: Promise<unknown>) => Object.assign(p, { limit: () => p });
  return {
    rpc(name: string, args: Record<string, unknown>) {
      return chain(answer(name, args));
    },
  };
  function answer(name: string, args: Record<string, unknown>): Promise<unknown> {
    {
      const ids = args.p_user_ids as string[];
      if (name === "schedule_day_rows") {
        if (opts.failRowsFor && ids.includes(opts.failRowsFor)) return Promise.resolve({ data: null, error: { code: "X" } });
        const data = (args.p_offset as number) > 0 ? [] : ids.map((u) => ({
          user_id: u,
          day: "2026-12-01",
          type: "workout",
          status: "completed",
          completed_at: null,
          reason: null,
          workout_name: null,
        }));
        return Promise.resolve({ data, error: null });
      }
      if (name === "schedule_day_bounds") {
        if (opts.failBoundsFor && ids.includes(opts.failBoundsFor)) return Promise.resolve({ data: null, error: { code: "X" } });
        if (opts.boundsShape !== undefined) return Promise.resolve({ data: opts.boundsShape, error: null });
        return Promise.resolve({
          data: ids.map((u) => ({
            user_id: u,
            first_day: "2026-11-20",
            last_day: "2026-12-01",
            skipped_weeks: opts.skipped?.[u]?.[0] ?? 0,
            manifest_skipped: opts.skipped?.[u]?.[1] ?? false,
          })),
          error: null,
        });
      }
      throw new Error(`unexpected rpc ${name}`);
    }
  }
}

Deno.test("loadCompletionRates: a failed bounds chunk is retried per user; only the user whose own call fails is failed", async () => {
  const ids = Array.from({ length: 150 }, (_, i) => `u${String(i).padStart(3, "0")}`);
  const r = await loadCompletionRates(fakeDb({ failBoundsFor: "u120" }), ids, "2026-12-02", 4, true);
  // hermes 4c HA F1: one account must not fail the other 99 of its chunk.
  assertEquals([...r.failedUsers], ["u120"]);
  assertEquals(r.rates.size, 149);
  assert(r.rates.has("u100") && r.rates.has("u149"));
  // 11-20 .. 11-30 blank (11 misses) + 12-01 completed.
  assertEquals(r.rates.get("u000"), 1 / 12);
  assertEquals(r.rates.get("u121"), 1 / 12);
  assert(!r.rates.has("u120"));

  const rowsFail = await loadCompletionRates(fakeDb({ failRowsFor: "u005" }), ids, "2026-12-02", 4, true);
  assertEquals(rowsFail.failedUsers.size, 100);
  assertEquals(rowsFail.rates.size, 50);
});

Deno.test("loadCompletionRates: with the lapse gap off the bounds are not used, but still read (the skip report)", async () => {
  const r = await loadCompletionRates(fakeDb({}), ["u1"], "2026-12-02", 4, false);
  assertEquals(r.failedUsers.size, 0);
  assertEquals(r.rates.get("u1"), 1); // 11-20 .. 11-30 blank days are NOT misses with the policy off
  const failed = await loadCompletionRates(fakeDb({ failBoundsFor: "u1" }), ["u1"], "2026-12-02", 4, false);
  assertEquals([...failed.failedUsers], ["u1"]);
  assertEquals(failed.rates.size, 0);
});

Deno.test("loadCompletionRates: a user whose week row or manifest was skipped for size is failed, never counted", async () => {
  for (const lapseGap of [true, false]) {
    const r = await loadCompletionRates(
      fakeDb({ skipped: { u2: [1, false], u3: [0, true] } }),
      ["u1", "u2", "u3"],
      "2026-12-02",
      4,
      lapseGap,
    );
    assertEquals([...r.failedUsers].sort(), ["u2", "u3"], `lapseGap ${lapseGap}`);
    assertEquals([...r.rates.keys()], ["u1"], `lapseGap ${lapseGap}`);
  }
});

Deno.test("loadBounds: null bounds (no day counts) and the skip report are read", async () => {
  const m = await loadBounds(
    fakeDb({
      boundsShape: [
        { user_id: "u1", first_day: null, last_day: null, skipped_weeks: 0, manifest_skipped: false },
        { user_id: "u2", first_day: "2026-11-20", last_day: "2026-12-01", skipped_weeks: 2, manifest_skipped: false },
        { user_id: "u3", first_day: null, last_day: null, skipped_weeks: 0, manifest_skipped: true },
      ],
    }),
    ["u1", "u2", "u3"],
  );
  assertEquals(m?.get("u1"), { bounds: null, skipped: false });
  assertEquals(m?.get("u2"), { bounds: { first: "2026-11-20", last: "2026-12-01" }, skipped: true });
  assertEquals(m?.get("u3"), { bounds: null, skipped: true });
});

Deno.test("loadBounds: a malformed answer is a failure, never empty bounds", async () => {
  assertEquals(await loadBounds(fakeDb({ boundsShape: "abc" }), ["u1"]), null);
  assertEquals(await loadBounds(fakeDb({ boundsShape: { length: 1 } }), ["u1"]), null);
  const row = { user_id: "u1", first_day: "2026-11-20", last_day: "2026-12-01", skipped_weeks: 0, manifest_skipped: false };
  assertEquals((await loadBounds(fakeDb({ boundsShape: [row] }), ["u1"]))?.size, 1);
  for (const bad of [
    { ...row, first_day: null }, // one bound without the other
    { ...row, last_day: "x" },
    { ...row, skipped_weeks: undefined }, // the skip report is required
    { ...row, skipped_weeks: -1 },
    { ...row, skipped_weeks: 1.5 },
    { ...row, manifest_skipped: "false" },
    { ...row, user_id: 7 },
  ]) {
    assertEquals(await loadBounds(fakeDb({ boundsShape: [bad] }), ["u1"]), null, JSON.stringify(bad));
  }
  assertEquals(await loadBounds(fakeDb({ boundsShape: [null] }), ["u1"]), null);
  const ok = await loadBounds(fakeDb({ boundsShape: [] }), ["u1"]);
  assertEquals(ok?.size, 0);
  // deno-lint-ignore no-explicit-any
  const throwing: any = { rpc: () => ({ limit: () => Promise.reject(new Error("net")) }) };
  assertEquals(await loadBounds(throwing, ["u1"]), null);
  // deno-lint-ignore no-explicit-any
  const throwsAtOnce: any = { rpc: () => { throw new Error("sync"); } };
  assertEquals(await loadBounds(throwsAtOnce, ["u1"]), null);
  // More rows than users asked for is malformed.
  const two = { first_day: null, last_day: null, skipped_weeks: 0, manifest_skipped: false };
  assertEquals(await loadBounds(fakeDb({ boundsShape: [{ ...two, user_id: "u1" }, { ...two, user_id: "u2" }] }), ["u1"]), null);
  // A user not asked for, or one user twice, is malformed (B-pass seat A F7): a later row could hide a skip.
  assertEquals(await loadBounds(fakeDb({ boundsShape: [{ ...two, user_id: "u9" }] }), ["u1"]), null);
  assertEquals(
    await loadBounds(fakeDb({ boundsShape: [{ ...two, user_id: "u1", skipped_weeks: 1 }, { ...two, user_id: "u1" }] }), [
      "u1",
      "u2",
    ]),
    null,
  );
});

Deno.test("loadCompletionRates (hermes 4c HA F2): at most 4 chunks in flight, every chunk read", async () => {
  let inFlight = 0, peak = 0, calls = 0;
  const base = fakeDb({});
  // deno-lint-ignore no-explicit-any
  const slow: any = {
    rpc(name: string, args: Record<string, unknown>) {
      const p = (async () => {
        if (name === "schedule_day_rows" && (args.p_offset as number) === 0) {
          calls++;
          inFlight++;
          peak = Math.max(peak, inFlight);
          await new Promise((res) => setTimeout(res, 5));
          inFlight--;
        }
        return await base.rpc(name, args);
      })();
      return Object.assign(p, { limit: () => p });
    },
  };
  const ids = Array.from({ length: 1000 }, (_, i) => `u${String(i).padStart(4, "0")}`);
  const r = await loadCompletionRates(slow, ids, "2026-12-02", 4, true);
  assertEquals(r.rates.size, 1000);
  assertEquals(calls, 10);
  assertEquals(peak, 4);
});

Deno.test("loadCompletionRates (round 2 R2A F7): a failure that is not one user's stops isolating after 3 in a row", async () => {
  let boundsCalls = 0;
  const base = fakeDb({});
  // deno-lint-ignore no-explicit-any
  const noBounds: any = {
    rpc(name: string, args: Record<string, unknown>) {
      if (name === "schedule_day_bounds") {
        boundsCalls++;
        const p = Promise.resolve({ data: null, error: { code: "42883" } }); // the function is missing
        return Object.assign(p, { limit: () => p });
      }
      return base.rpc(name, args);
    },
  };
  const ids = Array.from({ length: 100 }, (_, i) => `u${String(i).padStart(3, "0")}`);
  const r = await loadCompletionRates(noBounds, ids, "2026-12-02", 4, true);
  assertEquals(boundsCalls, 1 + 3); // the chunk call, then three single-user calls
  assertEquals(r.failedUsers.size, 100);
  assertEquals(r.rates.size, 0);

  // A success resets the count: u001 alone fails, then the rest are read.
  const one = await loadCompletionRates(fakeDb({ failBoundsFor: "u001" }), ids, "2026-12-02", 4, true);
  assertEquals([...one.failedUsers], ["u001"]);
  assertEquals(one.rates.size, 99);

  // Three failing users that are not in a row are each failed alone; everyone else is read.
  const bad = new Set(["u001", "u003", "u005", "u007"]);
  // deno-lint-ignore no-explicit-any
  const spread: any = {
    rpc(name: string, args: Record<string, unknown>) {
      if (name === "schedule_day_bounds" && (args.p_user_ids as string[]).some((u) => bad.has(u))) {
        const p = Promise.resolve({ data: null, error: { code: "X" } });
        return Object.assign(p, { limit: () => p });
      }
      return base.rpc(name, args);
    },
  };
  const sp = await loadCompletionRates(spread, ids, "2026-12-02", 4, true);
  assertEquals([...sp.failedUsers].sort(), [...bad].sort());
  assertEquals(sp.rates.size, 96);
});
