// OI-538 Landing 4c: morning-alert's handler through its deps seam: the strict body, the dry run in both modes, the
// facts reaching the stored text. The table fake and the request helpers are copied from weekly-recalc/index_test.ts.
// deno-lint-ignore-file no-explicit-any
import { assert, assertEquals, assertStringIncludes } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { handler, type MorningAlertDeps } from "./index.ts";
import type { ScheduleDayRow } from "../_shared/schedule_rows.ts";

const TEST_CRON_SECRET = "test-cron-secret-12345678901234567890";

interface FakeQuery {
  table: string;
  select: string;
  filters: Array<[string, string, unknown]>;
}
interface FakeWrite {
  table: string;
  op: "insert" | "upsert" | "update";
  payload: any;
  filters: Array<[string, string, unknown]>;
}

function makeFake(tables: Record<string, any[]>, rpcRows: any[] = [], failWhen: (q: FakeQuery) => boolean = () => false) {
  const queries: FakeQuery[] = [];
  const writes: FakeWrite[] = [];
  const tablesClient = {
    from(table: string) {
      const q: FakeQuery = { table, select: "", filters: [] };
      let wantCount = false;
      let head = false;
      let write: FakeWrite | null = null;
      let rangeFrom = 0;
      let rangeTo = Number.MAX_SAFE_INTEGER;
      let limitN: number | null = null;
      const orders: Array<[string, boolean]> = [];
      const b: any = {};
      b.select = (c?: string, o?: { count?: string; head?: boolean }) => {
        q.select = c ?? "";
        wantCount = o?.count === "exact";
        head = o?.head === true;
        return b;
      };
      for (const op of ["eq", "neq", "in", "is", "gte", "lte", "not"]) {
        b[op] = (col: string, ...rest: unknown[]) => {
          q.filters.push([op, col, op === "not" ? rest : rest[0]]);
          return b;
        };
      }
      for (const op of ["insert", "upsert", "update"] as const) {
        b[op] = (payload: unknown) => {
          write = { table, op, payload, filters: q.filters };
          writes.push(write);
          return b;
        };
      }
      b.order = (c: string, o?: { ascending?: boolean }) => {
        orders.push([c, o?.ascending ?? true]);
        return b;
      };
      b.range = (f: number, t: number) => {
        rangeFrom = f;
        rangeTo = t;
        return b;
      };
      b.limit = (n: number) => {
        limitN = n;
        return b;
      };
      const run = () => {
        if (failWhen(q)) return { data: null, error: { message: "injected failure" }, count: null };
        if (write) return { data: null, error: null };
        let rows = (tables[table] ?? []).filter((r) =>
          q.filters.every(([op, col, val]) => {
            const v = r[col];
            switch (op) {
              case "eq": return v === val;
              case "neq": return v !== val;
              case "in": return (val as unknown[]).includes(v);
              case "is": return val === null ? v === null || v === undefined : v === val;
              case "gte": return v !== null && v !== undefined && String(v) >= String(val);
              case "lte": return v !== null && v !== undefined && String(v) <= String(val);
              case "not": {
                const [nop, nval] = val as [string, string];
                if (nop !== "in") return true;
                const set = String(nval).replace(/^\(|\)$/g, "").split(",");
                return !set.includes(String(v));
              }
              default: return true;
            }
          })
        );
        for (const [c, asc] of [...orders].reverse()) {
          rows = [...rows].sort((a, z) => (a[c] < z[c] ? -1 : a[c] > z[c] ? 1 : 0) * (asc ? 1 : -1));
        }
        const total = rows.length;
        let end = Math.min(rangeTo + 1, rangeFrom + 1000);
        if (limitN !== null) end = Math.min(end, rangeFrom + limitN);
        return { data: head ? null : rows.slice(rangeFrom, end), error: null, count: wantCount ? total : null };
      };
      b.maybeSingle = () => {
        const r: any = run();
        return Promise.resolve({ data: r.data?.[0] ?? null, error: r.error });
      };
      b.single = b.maybeSingle;
      b.then = (resolve: (r: unknown) => void, reject?: (e: unknown) => void) => {
        queries.push(q);
        return Promise.resolve(run()).then(resolve, reject);
      };
      return b;
    },
  };
  const client: any = {
    ...tablesClient,
    rpc(name: string, args: Record<string, unknown>) {
      queries.push({ table: `rpc:${name}`, select: "", filters: [["rpc", name, args]] });
      const p = Promise.resolve({ data: name === "morning_alert_pick_quarter" && (args.p_offset as number) === 0 ? rpcRows : [], error: null });
      return Object.assign(p, { limit: () => p, range: () => p });
    },
  };
  return { sb: client, queries, writes };
}

async function withFetchStub<T>(fn: (urls: string[]) => Promise<T>): Promise<T> {
  const orig = globalThis.fetch;
  const urls: string[] = [];
  globalThis.fetch = ((input: unknown) => {
    urls.push(typeof input === "string" ? input : input instanceof Request ? input.url : String(input));
    return Promise.resolve(new Response("[]", { status: 201 }));
  }) as typeof fetch;
  try {
    return await fn(urls);
  } finally {
    globalThis.fetch = orig;
  }
}

function assertNoStrayRequests(urls: string[]) {
  for (const u of urls) {
    if (!u.includes("/rest/v1/cron_call_log")) throw new Error(`unexpected outbound request: ${u}`);
    if (u.toLowerCase().includes("onesignal")) throw new Error(`push sent: ${u}`);
  }
}

async function withCronSecret<T>(fn: () => Promise<T>): Promise<T> {
  const prev = Deno.env.get("CRON_SECRET");
  Deno.env.set("CRON_SECRET", TEST_CRON_SECRET);
  try {
    return await fn();
  } finally {
    if (prev === undefined) Deno.env.delete("CRON_SECRET");
    else Deno.env.set("CRON_SECRET", prev);
  }
}

async function quiet<T>(fn: () => Promise<T>): Promise<{ out: T; logs: string[]; errors: string[] }> {
  const logs: string[] = [];
  const errors: string[] = [];
  const o = { log: console.log, warn: console.warn, error: console.error };
  console.log = (...a: unknown[]) => void logs.push(a.join(" "));
  console.warn = () => {};
  console.error = (...a: unknown[]) => void errors.push(a.join(" "));
  try {
    return { out: await fn(), logs, errors };
  } finally {
    console.log = o.log;
    console.warn = o.warn;
    console.error = o.error;
  }
}

// ── the run under test ──────────────────────────────────────────────────────────────────────────────────────────

const NOW = new Date("2026-12-01T20:30:00Z"); // 02:00 IST on 2026-12-02 (job 5)
const TODAY = "2026-12-02";
const YDAY = "2026-12-01";

const dayRow = (over: Partial<ScheduleDayRow>): ScheduleDayRow => ({
  type: "workout", status: "planned", completed_at: null, reason: null, workout_name: "Push Day", template_id: null, ...over,
});

function baseTables() {
  return {
    users: [{ id: "u1", full_name: "Rahul Kumar", last_active_at: "2026-12-01T10:00:00Z" }],
    subscriptions: [] as any[],
    coach_memory: [] as any[],
    user_daily_snapshots: [{ id: 1, user_id: "u1", snapshot_date: YDAY, snapshot_json: {
      current_streak_days: 30, today_workout_name: "Stale Leg Day", yesterday_calories: 2000, daily_calorie_target: 2000,
    } }],
    user_progress: [{ id: 1, user_id: "u1", current_streak_days: 5, last_workout_date: YDAY }],
    user_profile: [{ id: 1, user_id: "u1", target_history: null, primary_goal: null }],
    nutrition_logs: [] as any[],
    user_preferences: [] as any[],
    telegram_connections: [] as any[],
  };
}

interface Seen { pushes: string[]; ends: Array<{ status: string; opts: any }>; created: number }

function depsFor(fake: ReturnType<typeof makeFake>, seen: Seen, days: Record<string, ScheduleDayRow> = {}): MorningAlertDeps {
  return {
    createClient: (() => { seen.created++; return fake.sb; }) as any,
    loadScheduleRequests: (async () => ({ days: new Map([["u1", new Map(Object.entries(days))]]), failed: false })) as any,
    loadDayVetoes: (async () => ({ statuses: new Map(), deletedTemplates: new Map(), failedUsers: new Set() })) as any,
    sendPushNotification: (async (p: { userId: string }) => { seen.pushes.push(p.userId); return true; }) as any,
    logCronEnd: (async (_id: unknown, status: string, opts: any) => { seen.ends.push({ status, opts }); }) as any,
    now: () => NOW,
  };
}

async function run(body: string | null, fake: ReturnType<typeof makeFake>, days?: Record<string, ScheduleDayRow>) {
  const seen: Seen = { pushes: [], ends: [], created: 0 };
  const res = await withFetchStub((urls) =>
    withCronSecret(async () => {
      const req = new Request("https://example.test/fn", {
        method: "POST",
        headers: { Authorization: `Bearer ${TEST_CRON_SECRET}`, "Content-Type": "application/json" },
        ...(body === null ? {} : { body }),
      });
      const { out } = await quiet(() => handler(req, depsFor(fake, seen, days)));
      assertNoStrayRequests(urls);
      return { status: out.status, body: await out.json() };
    })
  );
  const stored = fake.writes.filter((w) => w.table === "user_daily_snapshots" && w.op === "upsert");
  return { ...res, seen, stored };
}

Deno.test("generate: the stored text names TODAY's strip-planned workout and the fresh streak, never the snapshot's", async () => {
  const fake = makeFake(baseTables());
  const r = await run('{"mode": "generate"}', fake, { [YDAY]: dayRow({ status: "completed" }), [TODAY]: dayRow({}) });
  assertEquals(r.status, 200);
  assertEquals(r.stored.length, 1);
  const text = r.stored[0].payload.snapshot_json.morning_alert as string;
  assertStringIncludes(text, "Push Day is scheduled today.");
  assertStringIncludes(text, "5-day streak going strong!");
  assertEquals(text.includes("Stale Leg Day"), false);
  assertEquals(text.includes("30 DAYS"), false);
  assertEquals(r.stored[0].payload.snapshot_date, TODAY);
  assertEquals(r.seen.ends.at(-1)!.status, "success");
});

Deno.test("generate dry run: nothing stored, the count says what would be, the row says dry_run", async () => {
  const fake = makeFake(baseTables());
  const r = await run('{"mode": "generate", "dry_run": true}', fake, { [TODAY]: dayRow({}) });
  assertEquals(r.status, 200);
  assertEquals(r.stored.length, 0);
  assertEquals(r.body.dry_run, true);
  assertEquals(r.body.would_write, 1);
  assertStringIncludes(r.seen.ends.at(-1)!.opts.errorSummary, "dry_run");
});

Deno.test("deliver: a real run sends; a dry run sends nothing and marks nothing", async () => {
  const rows = [{ user_id: "u1", snapshot_json: { morning_alert: "Good morning Rahul!" } }];
  const real = makeFake(baseTables(), rows);
  const r1 = await run('{"mode":"deliver"}', real);
  assertEquals(r1.status, 200);
  assertEquals(r1.seen.pushes, ["u1"]);

  const dry = makeFake(baseTables(), rows);
  const r2 = await run('{"mode":"deliver","dry_run":true}', dry);
  assertEquals(r2.seen.pushes, []);
  assertEquals(r2.body.would_send, 1);
  assertEquals(dry.writes.filter((w) => w.table === "coach_memory").length, 0);
  assertEquals(r2.seen.ends.at(-1)!.opts.errorSummary, "dry_run");
});

Deno.test("body: anything but the job bodies, {} or a boolean dry_run is refused (400, failed row, no client)", async () => {
  for (const b of ['{"mode": "Deliver"}', '{"dryrun": true}', '{"mode": "deliver", "dry_run": "true"}', "not json", "[]"]) {
    const fake = makeFake(baseTables());
    const r = await run(b, fake);
    assertEquals(r.status, 400, b);
    assertEquals(r.seen.created, 0, b);
    assertEquals(r.seen.ends.at(-1)!.status, "failed", b);
    assertEquals(r.stored.length, 0, b);
  }
});

Deno.test("body: an empty body is a real generate run (as before)", async () => {
  const fake = makeFake(baseTables());
  const r = await run(null, fake, { [TODAY]: dayRow({}) });
  assertEquals(r.status, 200);
  assertEquals(r.body.mode, "generate");
  assert(r.stored.length === 1);
});
