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

// A date that can never be the real one (B-pass seat C F4: on 2026-12-02 a handler that read the real clock passed).
// 02:00 IST on 2031-03-10 (job 5).
const NOW = new Date("2031-03-09T20:30:00Z");
const TODAY = "2031-03-10";
const YDAY = "2031-03-09";

const dayRow = (over: Partial<ScheduleDayRow>): ScheduleDayRow => ({
  type: "workout", status: "planned", completed_at: null, reason: null, workout_name: "Push Day", template_id: null, ...over,
});

function baseTables() {
  return {
    users: [{ id: "u1", full_name: "Rahul Kumar", last_active_at: "2031-03-09T10:00:00Z" }],
    subscriptions: [] as any[],
    coach_memory: [] as any[],
    user_daily_snapshots: [{ id: 1, user_id: "u1", snapshot_date: YDAY, snapshot_json: {
      current_streak_days: 30, today_workout_name: "Stale Leg Day", yesterday_calories: 2000, daily_calorie_target: 2000,
    } }],
    user_progress: [{ id: 1, user_id: "u1", current_streak_days: 5, last_workout_date: YDAY }],
    user_profile: [{ id: 1, user_id: "u1", target_history: null as unknown, primary_goal: null }],
    nutrition_logs: [] as any[],
    user_preferences: [] as any[],
    telegram_connections: [] as any[],
  };
}

interface Seen { pushes: string[]; ends: Array<{ status: string; opts: any }>; created: number }

interface DepOpts {
  scheduleFailed?: boolean;
  vetoFailed?: boolean;
  /** 0-based facts calls (one per page) whose schedule read fails. */
  scheduleFailedCalls?: number[];
  /** 0-based facts calls whose veto read fails for every asked user. */
  vetoFailAllCalls?: number[];
}

function depsFor(
  fake: ReturnType<typeof makeFake>,
  seen: Seen,
  days: Record<string, ScheduleDayRow> = {},
  o: DepOpts = {},
): MorningAlertDeps {
  let schedCall = 0, vetoCall = 0;
  return {
    createClient: (() => { seen.created++; return fake.sb; }) as any,
    loadScheduleRequests: (async () => ({
      days: new Map([["u1", new Map(Object.entries(days))]]),
      failed: (o.scheduleFailed ?? false) || (o.scheduleFailedCalls ?? []).includes(schedCall++),
    })) as any,
    loadDayVetoes: (async (_sb: unknown, asks: Array<{ userId: string }>) => ({
      statuses: new Map(),
      deletedTemplates: new Map(),
      failedUsers: new Set(
        (o.vetoFailAllCalls ?? []).includes(vetoCall++) ? asks.map((a) => a.userId) : o.vetoFailed ? ["u1"] : [],
      ),
    })) as any,
    sendPushNotification: (async (p: { userId: string }) => { seen.pushes.push(p.userId); return true; }) as any,
    logCronEnd: (async (_id: unknown, status: string, opts: any) => { seen.ends.push({ status, opts }); }) as any,
    now: () => NOW,
  };
}

async function run(body: string | null, fake: ReturnType<typeof makeFake>, days?: Record<string, ScheduleDayRow>, o: DepOpts = {}) {
  const seen: Seen = { pushes: [], ends: [], created: 0 };
  const res = await withFetchStub((urls) =>
    withCronSecret(async () => {
      const req = new Request("https://example.test/fn", {
        method: "POST",
        headers: { Authorization: `Bearer ${TEST_CRON_SECRET}`, "Content-Type": "application/json" },
        ...(body === null ? {} : { body }),
      });
      const { out } = await quiet(() => handler(req, depsFor(fake, seen, days, o)));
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

// ── B-pass seat C folds ─────────────────────────────────────────────────────────────────────────────────────────

const T2000 = [{ from: "2025-01-01", calories: 2000, protein: 150, carbs: 200, fat: 60, strategy: "balanced", at_ms: 1 }];

Deno.test("generate: yesterday is the IST day before the handler's own clock, judged by the app's rule", async () => {
  const tables = baseTables();
  tables.user_profile = [{ id: 1, user_id: "u1", target_history: T2000, primary_goal: null }];
  tables.nutrition_logs = [{
    id: "n1", user_id: "u1", date: YDAY, rev: 1, meal_type: "lunch", entries: null,
    total_calories: 2000, total_protein: 150, total_carbs: 200, total_fat: 60, total_fiber: 5,
  }];
  const fake = makeFake(tables);
  const r = await run('{"mode": "generate"}', fake, { [TODAY]: dayRow({}) });
  assertEquals(r.status, 200);
  assertStringIncludes(r.stored[0].payload.snapshot_json.morning_alert as string, "Yesterday you were on target.");
  const nq = fake.queries.find((q) => q.table === "nutrition_logs")!;
  assertEquals(nq.filters.find(([op, col]) => op === "eq" && col === "date")?.[2], YDAY);
});

Deno.test("deliver: the quarter asked for is the handler's own clock floored to 15 minutes in IST", async () => {
  const fake = makeFake(baseTables(), []);
  await run('{"mode":"deliver"}', fake);
  const q = fake.queries.find((x) => x.table === "rpc:morning_alert_pick_quarter")!;
  assertEquals((q.filters[0][2] as any).p_quarter, "02:00:00");
  assertEquals((q.filters[0][2] as any).p_today, TODAY);
});

Deno.test("generate: failed schedule and nutrition reads say less, and the cron row and the response say so", async () => {
  const tables = baseTables();
  tables.user_profile = [{ id: 1, user_id: "u1", target_history: T2000, primary_goal: null }];
  const fake = makeFake(tables, [], (q) => q.table === "nutrition_logs");
  const r = await run('{"mode": "generate"}', fake, { [YDAY]: dayRow({ status: "completed" }), [TODAY]: dayRow({}) }, {
    scheduleFailed: true,
  });
  assertEquals(r.status, 200);
  const text = r.stored[0].payload.snapshot_json.morning_alert as string;
  assertEquals(text.includes("Push Day"), false);
  assertEquals(text.includes("streak"), false);
  assertEquals(text.includes("on target"), false);
  assertEquals(r.body.schedule_read_failed, 1);
  assertEquals(r.body.nutrition_read_failed, 1);
  const end = r.seen.ends.at(-1)!;
  // A whole read that failed pages (H-5 as in 4a; hermes 4c delta F6); the response is unchanged.
  assertEquals(end.status, "failed");
  assertEquals(r.body.status, "success");
  assertStringIncludes(end.opts.errorSummary, "schedule_read_failed pages=1");
  assertStringIncludes(end.opts.errorSummary, "nutrition_read_failed pages=1");
});

Deno.test("generate (hermes 4c HC F3): a failed progress read and a failed veto read are named and page; a dry run stays success", async () => {
  const tables = baseTables();
  const prog = await run('{"mode": "generate"}', makeFake(tables, [], (q) => q.table === "user_progress"), { [TODAY]: dayRow({}) });
  const pe = prog.seen.ends.at(-1)!;
  assertStringIncludes(pe.opts.errorSummary, "progress_read_failed pages=1");
  assertEquals(pe.status, "failed");
  assertEquals((prog.stored[0].payload.snapshot_json.morning_alert as string).includes("streak"), false);

  const veto = await run('{"mode": "generate"}', makeFake(baseTables()), { [TODAY]: dayRow({}) }, { vetoFailed: true });
  const ve = veto.seen.ends.at(-1)!;
  assertStringIncludes(ve.opts.errorSummary, "veto_read_failed users=1");
  assertEquals(ve.status, "failed");
  assertEquals((veto.stored[0].payload.snapshot_json.morning_alert as string).includes("Push Day"), false);

  const dry = await run('{"mode": "generate", "dry_run": true}', makeFake(baseTables()), { [TODAY]: dayRow({}) }, { vetoFailed: true });
  assertEquals(dry.seen.ends.at(-1)!.status, "success");
  assertStringIncludes(dry.seen.ends.at(-1)!.opts.errorSummary, "veto_read_failed users=1");
});

// ── round 2 R2A F4 / F5: the whole-read rule is per page ────────────────────────────────────────────────────────
function manyUsers(n: number) {
  const t = baseTables();
  for (let i = 0; i < n - 1; i++) t.users.push({ id: `x${String(i).padStart(3, "0")}`, full_name: "Test User", last_active_at: "2031-03-09T10:00:00Z" });
  return t;
}

Deno.test("generate (round 2): one of two pages losing a read stays success; every page losing one (mixed) pages; no users stays success", async () => {
  const partial = await run('{"mode": "generate"}', makeFake(manyUsers(201)), { [TODAY]: dayRow({}) }, { scheduleFailedCalls: [0] });
  assertEquals(partial.seen.ends.at(-1)!.status, "success");
  assertStringIncludes(partial.seen.ends.at(-1)!.opts.errorSummary, "schedule_read_failed pages=1");

  const mixed = await run('{"mode": "generate"}', makeFake(manyUsers(201)), { [TODAY]: dayRow({}) }, {
    scheduleFailedCalls: [0],
    vetoFailAllCalls: [0], // the veto read of the SECOND page (the first page's schedule failed, so it asked no vetoes)
  });
  assertEquals(mixed.seen.ends.at(-1)!.status, "failed");

  const t = baseTables();
  t.users = [];
  const none = await run('{"mode": "generate"}', makeFake(t));
  assertEquals(none.seen.ends.at(-1)!.status, "success");
});

Deno.test("pageLostAWholeRead: any whole read, or the veto read for each of the page's users", async () => {
  const { pageLostAWholeRead } = await import("./index.ts");
  const ok = { progressFailed: false, scheduleFailed: false, nutritionFailed: false, vetoFailedUsers: 0 };
  assertEquals(pageLostAWholeRead(ok, 3), false);
  assertEquals(pageLostAWholeRead({ ...ok, progressFailed: true }, 3), true);
  assertEquals(pageLostAWholeRead({ ...ok, scheduleFailed: true }, 3), true);
  assertEquals(pageLostAWholeRead({ ...ok, nutritionFailed: true }, 3), true);
  assertEquals(pageLostAWholeRead({ ...ok, vetoFailedUsers: 2 }, 3), false);
  assertEquals(pageLostAWholeRead({ ...ok, vetoFailedUsers: 3 }, 3), true);
  assertEquals(pageLostAWholeRead(ok, 0), false);
});

// OI-538 4e-i-b2a-ii wiring: the handler hands generateFreeAlert its yesterdayIST, so a PR the
// app's rule dated inside the 7-day window ending yesterday is named and an older one is not.
function tablesWithPr(setDate: string) {
  const t = baseTables();
  (t.user_daily_snapshots[0].snapshot_json as Record<string, unknown>).pr_timeline_summary = {
    total_prs: 1,
    recent_prs: [{ exercise: "Bench Press", set_date: setDate, text: "82.5 kg" }],
  };
  return t;
}

Deno.test("generate: a PR the app dated inside the window ending yesterday is named; one dated before it is not", async () => {
  const inside = await run('{"mode": "generate"}', makeFake(tablesWithPr(YDAY)), { [TODAY]: dayRow({}) });
  assertEquals(inside.stored.length, 1);
  assertStringIncludes(inside.stored[0].payload.snapshot_json.morning_alert as string, "new PR on Bench Press (82.5 kg)");

  const outside = await run('{"mode": "generate"}', makeFake(tablesWithPr("2031-02-20")), { [TODAY]: dayRow({}) });
  assertEquals(outside.stored.length, 1);
  assertEquals((outside.stored[0].payload.snapshot_json.morning_alert as string).includes("new PR"), false);

  // The window's upper edge: a PR dated after yesterday (today) is not named either.
  const after = await run('{"mode": "generate"}', makeFake(tablesWithPr(TODAY)), { [TODAY]: dayRow({}) });
  assertEquals(after.stored.length, 1);
  assertEquals((after.stored[0].payload.snapshot_json.morning_alert as string).includes("new PR"), false);
});
