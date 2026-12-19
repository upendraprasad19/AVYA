// deno test --no-check --allow-all --node-modules-dir=none supabase/functions/consume-day-swap/
import { assert, assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import {
  FREE_DAY_SWAP_LIMIT,
  mapQuotaResult,
  PRO_DAY_SWAP_LIMIT,
  validateWeekStart,
  windowStartIso,
} from "./logic.ts";
import {
  buildReadReply,
  currentWeekWindowIso,
  isReadRequest,
  mapReadRows,
  readAllowance,
  replyWithTier,
} from "./read_mode.ts";

const NOW = new Date("2026-12-08T12:06:18Z"); // Tue 8 Dec 2026, 17:36 IST
const USER = "d7a67a37-0000-4000-8000-000000000001";

Deno.test("isReadRequest — exactly mode 'read'", () => {
  assert(isReadRequest({ mode: "read" }));
  assert(isReadRequest({ mode: "read", week_start: "2026-12-07" }));
  for (const b of [{}, { mode: "READ" }, { mode: "consume" }, { mode: true }, { mode: ["read"] }, null, undefined, "read", ["read"], 7]) {
    assert(!isReadRequest(b), `not a read: ${JSON.stringify(b)}`);
  }
});

Deno.test("a read request carries no week_start: a function without the mode answers it 400 and spends nothing", () => {
  // The rollout-safety property the request shape was chosen for.
  assertEquals(validateWeekStart(({ mode: "read" } as { week_start?: unknown }).week_start, NOW), {
    ok: false,
    error: "missing_week_start",
  });
});

Deno.test("currentWeekWindowIso — the IST Monday 00:00 as a UTC instant", () => {
  // IST Sunday 23:59 (6 Dec 2026) still belongs to the week of Mon 30 Nov.
  assertEquals(currentWeekWindowIso(new Date("2026-12-06T18:29:00Z")), "2026-11-29T18:30:00.000Z");
  // IST Monday 00:00 (7 Dec) opens the next week.
  assertEquals(currentWeekWindowIso(new Date("2026-12-06T18:30:00Z")), "2026-12-06T18:30:00.000Z");
  assertEquals(currentWeekWindowIso(NOW), "2026-12-06T18:30:00.000Z");
  // The same instant the consume path stores for that Monday.
  assertEquals(Date.parse(currentWeekWindowIso(NOW)), Date.parse(windowStartIso("2026-12-07")));
  assert(!currentWeekWindowIso(NOW).includes("+"), "no '+' may reach a PostgREST filter");
});

Deno.test("mapReadRows — the ledger's instant becomes its IST Monday", () => {
  // The founder's row of 2026-12-08, as PostgREST prints a timestamptz.
  assertEquals(mapReadRows([{ window_start: "2026-12-06T18:30:00+00:00", used: 2 }]), { "2026-12-07": 2 });
  assertEquals(
    mapReadRows([
      { window_start: "2026-12-06T18:30:00+00:00", used: 2 },
      { window_start: "2026-12-14T00:00:00+05:30", used: 1 },
    ]),
    { "2026-12-07": 2, "2026-12-14": 1 },
  );
});

Deno.test("mapReadRows — used is RAW, never capped", () => {
  assertEquals(mapReadRows([{ window_start: "2026-12-06T18:30:00+00:00", used: 3 }]), { "2026-12-07": 3 });
  assertEquals(mapReadRows([{ window_start: "2026-12-06T18:30:00+00:00", used: 9 }]), { "2026-12-07": 9 });
  assertEquals(mapReadRows([{ window_start: "2026-12-06T18:30:00+00:00", used: 0 }]), { "2026-12-07": 0 });
});

Deno.test("mapReadRows — rows it cannot trust are dropped", () => {
  for (const bad of [
    { window_start: "2026-12-07T18:30:00+00:00", used: 1 }, // an IST Tuesday
    { window_start: "2026-12-06T18:31:00+00:00", used: 1 }, // a Monday, not 00:00
    { window_start: "1970-01-01T00:00:00+00:00", used: 1 }, // the lifetime 'epoch' window
    { window_start: "not a date", used: 1 },
    { window_start: 5, used: 1 },
    { window_start: "2026-12-06T18:30:00+00:00", used: -1 },
    { window_start: "2026-12-06T18:30:00+00:00", used: 1.5 },
    { window_start: "2026-12-06T18:30:00+00:00", used: "2" },
    { window_start: "2026-12-06T18:30:00+00:00" },
    null,
    "row",
  ]) {
    assertEquals(mapReadRows([bad]), {}, JSON.stringify(bad));
  }
  assertEquals(mapReadRows([]), {});
  assertEquals(mapReadRows(null), {});
  assertEquals(mapReadRows({ window_start: "x" }), {});
});

Deno.test("buildReadReply — the tier, its limit, and the weeks", () => {
  const rows = [{ window_start: "2026-12-06T18:30:00+00:00", used: 2 }];
  assertEquals(buildReadReply(rows, true), { limit: PRO_DAY_SWAP_LIMIT, pro: true, weeks: { "2026-12-07": 2 } });
  assertEquals(buildReadReply(rows, false), { limit: FREE_DAY_SWAP_LIMIT, pro: false, weeks: { "2026-12-07": 2 } });
  assertEquals(buildReadReply([], false), { limit: 1, pro: false, weeks: {} });
});

Deno.test("replyWithTier — a consume reply says which tier its limit belongs to", () => {
  assertEquals(replyWithTier(mapQuotaResult(2, PRO_DAY_SWAP_LIMIT)), { allowed: true, used: 2, limit: 3, pro: true });
  assertEquals(replyWithTier(mapQuotaResult(1, FREE_DAY_SWAP_LIMIT)), { allowed: true, used: 1, limit: 1, pro: false });
  assertEquals(replyWithTier(mapQuotaResult(-1, FREE_DAY_SWAP_LIMIT)), { allowed: false, used: 1, limit: 1, pro: false });
  assertEquals(replyWithTier(mapQuotaResult(-1, PRO_DAY_SWAP_LIMIT)), { allowed: false, used: 3, limit: 3, pro: true });
});

// ── readAllowance over a recording fake of the query builder ──────────────

type Call = [string, ...unknown[]];

function fakeDb(opts: {
  rows?: unknown;
  error?: { message: string } | null;
  proRows?: unknown[];
  proError?: { message: string } | null;
}) {
  const calls: Record<string, Call[]> = {};
  const writes: string[] = [];
  const db = {
    from(table: string) {
      const log: Call[] = (calls[table] ??= []);
      const result = table === "usage_counters"
        ? { data: opts.rows ?? [], error: opts.error ?? null }
        : { data: opts.proRows ?? [], error: opts.proError ?? null };
      const b: Record<string, unknown> = {};
      for (const m of ["select", "eq", "gte", "gt", "order", "limit"]) {
        b[m] = (...args: unknown[]) => {
          log.push([m, ...args]);
          return b;
        };
      }
      for (const m of ["insert", "update", "upsert", "delete"]) {
        b[m] = () => {
          writes.push(`${table}.${m}`);
          return b;
        };
      }
      b.then = (res: (v: unknown) => unknown) => Promise.resolve(result).then(res);
      return b;
    },
    rpc(name: string) {
      writes.push(`rpc:${name}`);
      return Promise.resolve({ data: null, error: null });
    },
  };
  return { db, calls, writes };
}

Deno.test("readAllowance — the founder's case: 2 used this week, PRO", async () => {
  const f = fakeDb({
    rows: [{ window_start: "2026-12-06T18:30:00+00:00", used: 2 }],
    proRows: [{ user_id: USER }],
  });
  const out = await readAllowance(f.db, USER, NOW);
  assertEquals(out, { ok: true, reply: { limit: 3, pro: true, weeks: { "2026-12-07": 2 } } });
});

Deno.test("readAllowance — scoped to the caller and the one quota key, from this IST week, bounded", async () => {
  const f = fakeDb({});
  await readAllowance(f.db, USER, NOW);
  const q = f.calls["usage_counters"];
  assertEquals(q[0], ["select", "window_start, used"]);
  assert(q.some((c) => c[0] === "eq" && c[1] === "user_id" && c[2] === USER), "the caller's rows only");
  assert(q.some((c) => c[0] === "eq" && c[1] === "quota_key" && c[2] === "day_swap"), "this quota key only");
  assert(q.some((c) => c[0] === "gte" && c[1] === "window_start" && c[2] === "2026-12-06T18:30:00.000Z"));
  assert(q.some((c) => c[0] === "limit" && c[1] === 20));
  assertEquals(q.filter((c) => c[0] === "eq").length, 2);
});

Deno.test("readAllowance — spends nothing and writes nothing", async () => {
  const f = fakeDb({ rows: [{ window_start: "2026-12-06T18:30:00+00:00", used: 1 }] });
  await readAllowance(f.db, USER, NOW);
  await readAllowance(f.db, USER, NOW);
  assertEquals(f.writes, [], "no quota rpc, no insert/update/upsert/delete");
});

Deno.test("readAllowance — a free caller, and a caller with no row", async () => {
  const f = fakeDb({ rows: [] });
  assertEquals(await readAllowance(f.db, USER, NOW), { ok: true, reply: { limit: 1, pro: false, weeks: {} } });
});

Deno.test("readAllowance — a ledger read error is a failure, never an empty week", async () => {
  const f = fakeDb({ error: { message: "boom" } });
  assertEquals(await readAllowance(f.db, USER, NOW), { ok: false, message: "boom" });
  assertEquals(f.calls["subscriptions"], undefined, "no tier read after a failed ledger read");
});

Deno.test("readAllowance — a failed tier read answers the free tier and the RAW count", async () => {
  // isProUser is false on error (its documented fail-safe). The count is not
  // capped at that tier's number: the app applies a limit only for the tier
  // it belongs to, so a PRO app ignores this free limit and keeps used = 2.
  const f = fakeDb({
    rows: [{ window_start: "2026-12-06T18:30:00+00:00", used: 2 }],
    proError: { message: "subscriptions down" },
  });
  assertEquals(await readAllowance(f.db, USER, NOW), {
    ok: true,
    reply: { limit: 1, pro: false, weeks: { "2026-12-07": 2 } },
  });
});
