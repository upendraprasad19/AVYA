import { assertEquals } from "https://deno.land/std@0.224.0/testing/asserts.ts";
import { buildWindowClosingMessage } from "./message.ts";

Deno.test("buildWindowClosingMessage: with a name and workout name", () => {
  assertEquals(
    buildWindowClosingMessage("Rahul", "Push Day"),
    "Rahul — haven't seen Push Day logged yet. Still happening? Even 20 mins counts.",
  );
});

Deno.test("buildWindowClosingMessage: null name omits greeting", () => {
  assertEquals(
    buildWindowClosingMessage(null, "your workout"),
    "haven't seen your workout logged yet. Still happening? Even 20 mins counts.",
  );
});

Deno.test("workout-window-closing no longer calls Gemini", async () => {
  const src = await Deno.readTextFile(new URL("./index.ts", import.meta.url));
  if (src.includes("geminiChat(")) {
    throw new Error("expected geminiChat( to be gone from workout-window-closing/index.ts");
  }
});

// OI-538 Landing 4a: deleted_template_filter.ts and its five tests are gone. The 9 pm push reads today's day from the
// app's week rows (`schedule_day_rows`), where a deleted template's day no longer exists, so there is no template
// read to filter.

// ════════════════════════════════════════════════════════════════════════════
// Coach workout parity 2 (OI-492): the 9 pm partial-day line, behavioural.
// ════════════════════════════════════════════════════════════════════════════
// deno-lint-ignore-file no-explicit-any
import { assert } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.39.3";
import { sendPushNotification } from "../_shared/send_notification.ts";
import { istDateStr, istMondayDateStr } from "../_shared/ist_date.ts";
import { workoutLogIdForDate } from "../_shared/uuid_v5.ts";
import { loadPartialDays } from "../_shared/partial_day_loader.ts";
import type { PartialDayInfo } from "../_shared/partial_day_count.ts";
import { handler, listUsersWithWeek, mondayOfKey, realDeps, WWC_EMPTY_READ_FAILS_AT } from "./index.ts";
import { addDaysToKey, loadScheduleDays, type ScheduleDayRow, type ScheduleDays } from "../_shared/schedule_rows.ts";
import { selectWindowClosingMessage, windowClosingScreen } from "./message.ts";

// ── handler-local test kit (coach workout parity 2) ─────────────────────────
// A table-backed fake client with write RECORDING, per-table failure injection
// and count support; a `globalThis.fetch` stub that records URLs; a CRON_SECRET
// request builder. Env timing: static imports are hoisted, so Deno.env.set
// only works for CALL-time reads (CRON_SECRET, DISABLE_*). We do NOT set
// SUPABASE_URL or the service key (process-wide; another file's dummy URL could
// make telemetry send a real HTTPS insert), and we stub fetch instead.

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

function makeFake(
  tables: Record<string, any[]>,
  failWhen: (q: FakeQuery) => boolean = () => false,
) {
  const queries: FakeQuery[] = [];
  const writes: FakeWrite[] = [];
  const client = {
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
                if (nop === "is") return !(nval === null ? v === null || v === undefined : v === nval);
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
  return { sb: client, queries, writes };
}

/** Stubs globalThis.fetch (resolves an EMPTY 201) and records every URL. */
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

/** Nothing but the telemetry table path may go out; never a push. */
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

async function withEnv<T>(name: string, value: string | undefined, fn: () => Promise<T>): Promise<T> {
  const prev = Deno.env.get(name);
  if (value === undefined) Deno.env.delete(name);
  else Deno.env.set(name, value);
  try {
    return await fn();
  } finally {
    if (prev === undefined) Deno.env.delete(name);
    else Deno.env.set(name, prev);
  }
}

const authedPost = () =>
  new Request("https://example.test/fn", {
    method: "POST",
    headers: { Authorization: `Bearer ${TEST_CRON_SECRET}` },
  });

/** Silences and captures console.log/warn/error for a block. */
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
// ── end handler-local test kit ──────────────────────────────────────────────

const TODAY = istDateStr();
const pdInfo = (over: Partial<PartialDayInfo> = {}): PartialDayInfo => ({
  planned: 3,
  logged: 2,
  left: 1,
  workoutName: "Push Day",
  ...over,
});

// ── pure message selection (exact strings of plan 4.2) ──────────────────────

Deno.test("selectWindowClosingMessage: singular, with a name and the PLAN-ROW name", () => {
  assertEquals(
    selectWindowClosingMessage(pdInfo({ left: 1 }), "Rahul", "Template Name"),
    "Rahul — 1 exercise left in Push Day. Finish up and tap Complete.",
  );
});

Deno.test("selectWindowClosingMessage: plural", () => {
  assertEquals(
    selectWindowClosingMessage(pdInfo({ left: 2 }), "Rahul", "Template Name"),
    "Rahul — 2 exercises left in Push Day. Finish up and tap Complete.",
  );
});

Deno.test("selectWindowClosingMessage: without a name the line starts with the count", () => {
  assertEquals(
    selectWindowClosingMessage(pdInfo({ left: 1, workoutName: "your workout" }), null, "T"),
    "1 exercise left in your workout. Finish up and tap Complete.",
  );
});

Deno.test("selectWindowClosingMessage: null and left == 0 return buildWindowClosingMessage bytes with the TEMPLATE name (M20)", () => {
  const today = buildWindowClosingMessage("Rahul", "Template Name");
  assertEquals(selectWindowClosingMessage(null, "Rahul", "Template Name"), today);
  assertEquals(selectWindowClosingMessage(pdInfo({ left: 0 }), "Rahul", "Template Name"), today);
});

Deno.test("windowClosingScreen: partial -> /train, otherwise /ai_coach (M46)", () => {
  assertEquals(windowClosingScreen(pdInfo()), "/train");
  assertEquals(windowClosingScreen(null), "/ai_coach");
  assertEquals(windowClosingScreen(pdInfo({ left: 0 })), "/ai_coach");
});

// ── S0: the deps seam, default path ─────────────────────────────────────────

Deno.test("S0: realDeps() members are the imported originals (M51)", () => {
  const d = realDeps();
  assert(d.createClient === createClient);
  assert(d.sendPushNotification === sendPushNotification);
  assert(d.loadPartialDays === loadPartialDays);
  assert(d.loadScheduleDays === loadScheduleDays);
  assert(d.listUsersWithWeek === listUsersWithWeek);
});

Deno.test("S0 default path: OPTIONS -> 200, POST without a bearer -> 401, no request goes out", async () => {
  await withFetchStub(async (urls) => {
    const opt = await handler(new Request("https://example.test/fn", { method: "OPTIONS" }));
    assertEquals(opt.status, 200);
    const { out } = await quiet(() =>
      handler(new Request("https://example.test/fn", { method: "POST" }))
    );
    assertEquals(out.status, 401);
    assertNoStrayRequests(urls);
  });
});

// ── end-to-end handler(req, fakeDeps) ───────────────────────────────────────

// OI-538 Landing 4a: today's day comes from the injected week-row reads (`listUsersWithWeek` + `loadScheduleDays`),
// not from `scheduled_workouts` / `workout_templates`; the name is the row's own `workout_name` ("Leg Day" here,
// "Template Push" from the template table before).
const tables = () => ({
  workout_logs: [] as any[],
  users: [{ id: "u1", full_name: "Asha Rao" }, { id: "u2", full_name: "Ben Lee" }],
  user_preferences: [] as any[],
  user_daily_snapshots: [] as any[],
  coach_memory: [] as any[],
  user_progress: [] as any[],
  user_schedule_weeks: [] as any[],
  user_workout_plan: [] as any[],
  workout_log_exercises: [] as any[],
});

const dayRow = (status: string, type = "workout", workout_name: string | null = "Leg Day"): ScheduleDayRow => ({
  type,
  status,
  completed_at: null,
  reason: null,
  workout_name,
  template_id: null,
});

interface WeekFakes {
  listed?: { userIds: string[]; failed: boolean };
  rows?: Record<string, ScheduleDayRow>;
  schedule?: (ids: string[], from: string, to: string) => Promise<ScheduleDays>;
}

function mkDeps(
  fake: ReturnType<typeof makeFake>,
  load?: (...a: any[]) => Promise<Map<string, PartialDayInfo>>,
  week: WeekFakes = {},
) {
  const sent: any[] = [];
  const cronEnds: Array<{ status: string; errorSummary: string | null }> = [];
  const loaderCalls: string[][] = [];
  const listCalls: string[] = [];
  const scheduleCalls: Array<{ ids: string[]; from: string; to: string }> = [];
  const rows = week.rows ?? { u1: dayRow("planned"), u2: dayRow("planned") };
  const deps = {
    createClient: (() => fake.sb) as any,
    loadPartialDays: (async (sb: any, ids: string[], today: string) => {
      loaderCalls.push(ids);
      return load ? await load(sb, ids, today) : new Map<string, PartialDayInfo>();
    }) as any,
    listUsersWithWeek: (async (_sb: any, monday: string) => {
      listCalls.push(monday);
      return week.listed ?? { userIds: Object.keys(rows), failed: false };
    }) as any,
    loadScheduleDays: (async (_sb: any, ids: string[], from: string, to: string) => {
      scheduleCalls.push({ ids: [...ids].sort(), from, to });
      if (week.schedule) return await week.schedule(ids, from, to);
      const days = new Map<string, Map<string, ScheduleDayRow>>();
      for (const id of ids) if (rows[id]) days.set(id, new Map([[TODAY, rows[id]]]));
      return { days, failed: false };
    }) as any,
    sendPushNotification: (async (p: any) => {
      sent.push(p);
      return true;
    }) as any,
    todayIST: () => TODAY,
    // The 21:00 run without the claims of AS7; `mkTimed` below has them.
    timingOn: () => false,
    logCronEnd: (async (_id: unknown, status: string, opts?: Record<string, unknown>) => {
      cronEnds.push({ status, errorSummary: (opts?.errorSummary as string | undefined) ?? null });
    }) as any,
  };
  return { deps, sent, cronEnds, loaderCalls, listCalls, scheduleCalls };
}

async function run(deps: any, reqBody?: string) {
  return await withFetchStub((urls) =>
    withCronSecret(async () => {
      const req = reqBody === undefined ? authedPost() : new Request("https://example.test/fn", {
        method: "POST",
        headers: { Authorization: `Bearer ${TEST_CRON_SECRET}` },
        body: reqBody,
      });
      const { out } = await quiet(() => handler(req, deps));
      const body = await out.json();
      assertNoStrayRequests(urls);
      return { status: out.status, body };
    })
  );
}

const byUser = (sent: any[], id: string) => sent.find((p) => p.userId === id);

Deno.test("handler: the partial user gets the partial line + /train, the null user keeps today's line + /ai_coach (M46, M19, M22)", async () => {
  const fake = makeFake(tables());
  const { deps, sent, loaderCalls } = mkDeps(fake, async () => new Map([["u1", pdInfo({ left: 1 })]]));
  const { status, body } = await run(deps);
  assertEquals(status, 200);
  assertEquals(loaderCalls, [["u1", "u2"]]);
  assertEquals(sent.length, 2);
  const a = byUser(sent, "u1");
  assertEquals(a.title, "Workout window closing");
  assertEquals(a.message, "Asha — 1 exercise left in Push Day. Finish up and tap Complete.");
  assertEquals(a.screen, "/train");
  const b = byUser(sent, "u2");
  assertEquals(b.title, "Workout window closing");
  assertEquals(b.message, buildWindowClosingMessage("Ben", "Leg Day"));
  assertEquals(b.screen, "/ai_coach");
  assertEquals(body.partial_sent, 1);
  assertEquals(body.partial_fallback, 1);
  assertEquals(body.notifications_sent, 2);
});

// OI-538 Landing 4a: only a day the app's strip draws as `planned` is nudged. Before 4a the filter was the
// `scheduled_workouts` status `not in (completed, skipped, rest)`, so a moved / dropped / leftover `paused` row was
// nudged; now none of them is (Home draws them as nothing).
Deno.test("handler: only a strip-planned day is nudged; moved / dropped / paused / pending / skipped / rest / completed / logged / unlisted are not", async () => {
  const t = tables();
  const names = ["u1", "u2", "u3", "u4", "u5", "u6", "u7", "u8", "u9", "u10", "u11"];
  t.users = names.map((id) => ({ id, full_name: `Name ${id}` }));
  const rows: Record<string, ScheduleDayRow> = {
    u1: dayRow("planned"),
    u2: dayRow("moved"),
    u3: dayRow("dropped"),
    u4: dayRow("paused"),
    u5: dayRow("pending"),
    u6: dayRow("skipped"),
    u7: dayRow("rest", "rest"),
    u8: dayRow("completed"),
    u9: dayRow("planned", "logged"),
    u10: dayRow("rest"),
    u11: dayRow("planned", "custom_template"),
  };
  const fake = makeFake(t);
  const { deps, sent } = mkDeps(fake, undefined, {
    rows,
    listed: { userIds: [...names, "u12"], failed: false }, // u12: listed, no row today
  });
  const { status, body } = await run(deps);
  assertEquals(status, 200);
  assertEquals(sent.map((p) => p.userId).sort(), ["u1", "u11"]);
  assertEquals(body.today_planned, 2);
  assertEquals(body.rows_read, 11);
});

Deno.test("handler: only users whose plan lists this Monday are read; today is the only day read", async () => {
  const fake = makeFake(tables());
  const { deps, listCalls, scheduleCalls } = mkDeps(fake, undefined, {
    listed: { userIds: ["u1"], failed: false },
  });
  const { body } = await run(deps);
  // An oracle independent of the handler's own helper (4a B-pass seat C F5).
  assertEquals(listCalls, [istMondayDateStr(new Date(`${TODAY}T12:00:00+05:30`))]);
  assertEquals(scheduleCalls, [{ ids: ["u1"], from: TODAY, to: TODAY }]);
  assertEquals(body.notifications_sent, 1);
});

Deno.test("handler: the name is today's row's own; a blank or placeholder name says 'your workout'", async () => {
  const fake = makeFake(tables());
  const { deps, sent } = mkDeps(fake, undefined, {
    rows: { u1: dayRow("planned", "workout", "  "), u2: dayRow("planned", "workout", null) },
  });
  await run(deps);
  assertEquals(byUser(sent, "u1").message, buildWindowClosingMessage("Asha", "your workout"));
  assertEquals(byUser(sent, "u2").message, buildWindowClosingMessage("Ben", "your workout"));
});

for (const [name, week] of [
  ["the plan-row read fails", { listed: { userIds: [], failed: true } }],
  ["the schedule read fails", { schedule: async () => ({ days: new Map(), failed: true }) }],
  // A reader that fails after some rows: whatever it holds is not trusted.
  ["the schedule read fails holding rows", {
    schedule: async () => ({ days: new Map([["u1", new Map([[TODAY, dayRow("planned")]])]]), failed: true }),
  }],
] as const) {
  Deno.test(`handler: ${name} -> nobody is nudged and the response says schedule_read_failed`, async () => {
    const fake = makeFake(tables());
    const { deps, sent, cronEnds } = mkDeps(fake, undefined, week as WeekFakes);
    const { status, body } = await run(deps);
    assertEquals(status, 200);
    assertEquals(sent.length, 0);
    assertEquals(body.schedule_read_failed, true);
    // 4a B-pass seat C F2: the early return's cron-log row carries the marker; hermes fold H-5: a failed whole read
    // ends the row `failed`, so `alert_cron_failures` (migration 139) pages.
    assertEquals(cronEnds, [{ status: "failed", errorSummary: "schedule_read_failed" }]);
  });
}

Deno.test("handler: fewer than 10 listed users and zero rows -> schedule_rows_empty, a success row", async () => {
  const fake = makeFake(tables());
  const { deps, sent, cronEnds } = mkDeps(fake, undefined, {
    listed: { userIds: ["u1", "u2"], failed: false },
    schedule: async () => ({ days: new Map(), failed: false }),
  });
  const { body } = await run(deps);
  assertEquals(sent.length, 0);
  assertEquals(body.schedule_rows_empty, true);
  assertEquals(cronEnds, [{ status: "success", errorSummary: "schedule_rows_empty" }]);
});

Deno.test("handler: nobody listed -> no schedule read, no alarm", async () => {
  const fake = makeFake(tables());
  const { deps, scheduleCalls, cronEnds } = mkDeps(fake, undefined, { listed: { userIds: [], failed: false } });
  const { body } = await run(deps);
  assertEquals(scheduleCalls.length, 0);
  assertEquals(body.schedule_rows_empty, undefined);
  assertEquals(cronEnds, [{ status: "success", errorSummary: null }]);
});

Deno.test("handler: dry_run sends nothing, writes nothing, and counts who would be nudged", async () => {
  const fake = makeFake(tables());
  const { deps, sent, cronEnds } = mkDeps(fake);
  const { body } = await run(deps, JSON.stringify({ dry_run: true }));
  assertEquals(sent.length, 0);
  assertEquals(fake.writes.length, 0);
  assertEquals(body.dry_run, true);
  assertEquals(body.would_send, 2);
  assertEquals(body.today_planned, 2);
  assertEquals(cronEnds, [{ status: "success", errorSummary: "dry_run" }]);
});

Deno.test("handler: dry_run on the no-planned-day return still marks the cron-log row and the response", async () => {
  const fake = makeFake(tables());
  const { deps, sent, cronEnds } = mkDeps(fake, undefined, { rows: { u1: dayRow("rest") } });
  const { body } = await run(deps, JSON.stringify({ dry_run: true }));
  assertEquals(sent.length, 0);
  assertEquals(body.users_checked, 0);
  assertEquals(body.dry_run, true);
  assertEquals(cronEnds, [{ status: "success", errorSummary: "dry_run" }]);
});

Deno.test("handler: an empty body, {} and dry_run false are real runs", async () => {
  for (const b of ["", "{}", JSON.stringify({ dry_run: false })]) {
    const fake = makeFake(tables());
    const { deps, sent } = mkDeps(fake);
    const { status, body } = await run(deps, b);
    assertEquals(status, 200, b);
    assertEquals(sent.length, 2, b);
    assertEquals(body.dry_run, undefined, b);
  }
});

// Hermes fold H-4: any other body is refused AFTER the cron row opens: 400, nothing read, nothing sent, row `failed`.
Deno.test("H-4: a mistyped or malformed body -> 400 bad_request, nothing read or sent, a failed cron row", async () => {
  for (const [b, keys] of [
    ["nope", "<unparseable>"],
    [JSON.stringify({ dry_run: "yes" }), "dry_run"],
    [JSON.stringify({ dryrun: true }), "dryrun"],
    ["[1]", "<none>"],
    ["null", "<none>"],
  ] as const) {
    const fake = makeFake(tables());
    const { deps, sent, cronEnds, listCalls } = mkDeps(fake);
    const { status, body } = await run(deps, b);
    assertEquals(status, 400, b);
    assertEquals(body.error, "bad_request", b);
    assertEquals(sent.length, 0, b);
    assertEquals(listCalls.length, 0, b);
    assertEquals(fake.queries.length, 0, b);
    assertEquals(cronEnds, [{ status: "failed", errorSummary: `bad_request_body keys=${keys}` }], b);
  }
});

Deno.test("mondayOfKey: the IST Monday of a date key", () => {
  assertEquals(mondayOfKey("2026-12-01"), "2026-11-30"); // Tuesday
  assertEquals(mondayOfKey("2026-11-30"), "2026-11-30"); // Monday
  assertEquals(mondayOfKey("2026-12-06"), "2026-11-30"); // Sunday
  assertEquals(mondayOfKey(TODAY), istMondayDateStr(new Date(`${TODAY}T12:00:00+05:30`)));
});

/** A minimal PostgREST stand-in for the plan-row read: `contains` + `order` + `range`, 1000-row pages. */
function planRowsFake(rows: Array<{ user_id: string; weeks: string[] }>, fail = false) {
  const seen: Array<{ contains: unknown; from: number; to: number }> = [];
  const sb = {
    from(table: string) {
      assertEquals(table, "user_workout_plan");
      let contains: unknown = null;
      let from = 0;
      let to = 999;
      const b: any = {
        select: () => b,
        contains: (col: string, v: unknown) => {
          assertEquals(col, "weeks");
          // jsonb containment takes JSON text; an array would reach PostgREST as an array literal (see the wire test).
          assertEquals(typeof v, "string");
          contains = JSON.parse(v as string);
          return b;
        },
        order: () => b,
        range: (f: number, t: number) => {
          from = f;
          to = t;
          return b;
        },
        then: (res: (r: unknown) => void) => {
          seen.push({ contains, from, to });
          if (fail) return Promise.resolve({ data: null, error: { message: "x" } }).then(res);
          const hit = rows.filter((r) => (contains as string[]).every((w) => r.weeks.includes(w)))
            .sort((a, z) => (a.user_id < z.user_id ? -1 : 1));
          return Promise.resolve({ data: hit.slice(from, Math.min(to + 1, from + 1000)), error: null }).then(res);
        },
      };
      return b;
    },
  };
  return { sb, seen };
}

Deno.test("listUsersWithWeek: pages past 1000 rows, filters on the Monday, fails as failed", async () => {
  const rows = Array.from({ length: 1500 }, (_, i) => ({
    user_id: `u${String(i).padStart(5, "0")}`,
    weeks: i % 3 === 0 ? ["2026-11-23"] : ["2026-11-23", "2026-11-30"],
  }));
  const { sb, seen } = planRowsFake(rows);
  const out = await quiet(() => listUsersWithWeek(sb, "2026-11-30"));
  assertEquals(out.out.failed, false);
  assertEquals(out.out.userIds.length, 1000);
  assertEquals(seen.every((q) => JSON.stringify(q.contains) === JSON.stringify(["2026-11-30"])), true);
  const all = Array.from({ length: 1500 }, (_, i) => ({ user_id: `v${String(i).padStart(5, "0")}`, weeks: ["2026-11-30"] }));
  const big = await quiet(() => listUsersWithWeek(planRowsFake(all).sb, "2026-11-30"));
  assertEquals(big.out.userIds.length, 1500);
  const bad = await quiet(() => listUsersWithWeek(planRowsFake(rows, true).sb, "2026-11-30"));
  assertEquals(bad.out, { userIds: [], failed: true });
});

// 4a B-pass seat C finding 1: the real supabase-js builder must put a jsonb containment PostgREST can cast on the wire
// (`weeks=cs.["2026-11-30"]`); an array argument becomes `cs.{2026-11-30}`, which Postgres rejects for jsonb.
Deno.test("listUsersWithWeek: the wire filter is jsonb containment of the Monday as JSON text", async () => {
  const urls: string[] = [];
  const sb = createClient("http://127.0.0.1:9", "test-key", {
    global: {
      fetch: (input: string | URL | Request) => {
        urls.push(typeof input === "string" ? input : input instanceof URL ? input.href : input.url);
        return Promise.resolve(
          new Response("[]", { status: 200, headers: { "content-type": "application/json", "content-range": "*/0" } }),
        );
      },
    },
  });
  const out = await quiet(() => listUsersWithWeek(sb, "2026-11-30"));
  assertEquals(out.out, { userIds: [], failed: false });
  assert(urls.length >= 1);
  for (const u of urls) {
    const q = new URL(u).searchParams;
    assertEquals(q.get("weeks"), 'cs.["2026-11-30"]');
    assert(new URL(u).pathname.endsWith("/user_workout_plan"));
  }
});

Deno.test("handler: a loader that returns an empty map (a failed read) still sends today's lines", async () => {
  const fake = makeFake(tables());
  const { deps, sent } = mkDeps(fake, async () => new Map());
  const { body } = await run(deps);
  assertEquals(sent.length, 2);
  for (const p of sent) assertEquals(p.screen, "/ai_coach");
  assertEquals(body.partial_sent, 0);
  assertEquals(body.partial_fallback, 2);
});

Deno.test("handler: a loadPartialDays that THROWS still sends today's lines and /ai_coach for every at-risk user (M49)", async () => {
  const fake = makeFake(tables());
  const { deps, sent } = mkDeps(fake, async () => {
    throw new Error("loader blew up");
  });
  const { status } = await run(deps);
  assertEquals(status, 200);
  assertEquals(sent.length, 2);
  assertEquals(byUser(sent, "u1").message, buildWindowClosingMessage("Asha", "Leg Day"));
  for (const p of sent) assertEquals(p.screen, "/ai_coach");
});

// ── over the REAL loader (B3-F6, B4-F8) ─────────────────────────────────────
// OI-530 Landing C: the loader reads today's row from this IST week's `user_schedule_weeks` row only (the
// user_progress.plan_json read is gone), so the seed is a week row; `today_row` is the alias the loader selects.

async function realLoaderTables() {
  const t = tables();
  const todayId = await workoutLogIdForDate(TODAY);
  t.user_schedule_weeks = [{
    id: 1,
    user_id: "u1",
    week_start: istMondayDateStr(new Date(`${TODAY}T12:00:00+05:30`)),
    today_row: {
      workout_name: "Push Day",
      type: "strength",
      status: "planned",
      exercises: [{ exercise_name: "Bench Press" }, { exercise_name: "Row" }, { exercise_name: "Fly" }],
    },
  }];
  // The plan row's manifest lists this week (a week row counts only when listed, B-pass seat B finding 1).
  t.user_workout_plan = [{ id: 1, user_id: "u1", weeks: [istMondayDateStr(new Date(`${TODAY}T12:00:00+05:30`))] }];
  t.workout_log_exercises = [{
    id: 1,
    user_id: "u1",
    workout_log_id: todayId,
    exercise_id: "Bench Press",
    exercise_name: "Bench Press",
    deleted_at: null,
  }];
  return t;
}

Deno.test("handler over the REAL loader, kill switch ON: today's bytes (message AND /ai_coach screen), no loader reads (B3-F6, M27)", async () => {
  const fake = makeFake(await realLoaderTables());
  const { sent } = await withEnv("DISABLE_PARTIAL_DAY_REMINDER", "true", async () => {
    const { deps, sent } = mkDeps(fake);
    deps.loadPartialDays = realDeps().loadPartialDays;
    await run(deps);
    return { sent };
  });
  const a = byUser(sent, "u1");
  assertEquals(a.message, buildWindowClosingMessage("Asha", "Leg Day"));
  assertEquals(a.screen, "/ai_coach");
  assertEquals(a.title, "Workout window closing");
  assertEquals(
    fake.queries.filter((q) =>
      q.table === "user_schedule_weeks" || q.table === "user_workout_plan" || q.table === "user_progress" ||
      q.table === "workout_log_exercises"
    ).length,
    0,
    "the kill switch must not read",
  );
});

Deno.test("handler over the REAL loader, kill switch UNSET (mirror): the partial-day line and /train (B4-F8)", async () => {
  const fake = makeFake(await realLoaderTables());
  const { sent } = await withEnv("DISABLE_PARTIAL_DAY_REMINDER", undefined, async () => {
    const { deps, sent } = mkDeps(fake);
    deps.loadPartialDays = realDeps().loadPartialDays;
    await run(deps);
    return { sent };
  });
  const a = byUser(sent, "u1");
  assertEquals(a.message, "Asha — 2 exercises left in Push Day. Finish up and tap Complete.");
  assertEquals(a.screen, "/train");
  // u2 has no week row -> today's line.
  assertEquals(byUser(sent, "u2").screen, "/ai_coach");
});

// 4a B-pass seat C F4: the gates that stop an unwanted push, behaviourally (each was a surviving mutant).
Deno.test("handler gates: workout_reminders off skips that user; another key off does not", async () => {
  const t = tables();
  t.user_preferences = [
    { user_id: "u1", notification_preferences: { workout_reminders: { enabled: false } } },
    { user_id: "u2", notification_preferences: { streak_alerts: { enabled: false } } },
  ];
  const { deps, sent } = mkDeps(makeFake(t));
  await run(deps);
  assertEquals(sent.map((p: any) => p.userId ?? p.user_id).sort(), ["u2"]);
});

Deno.test("handler gates: a degraded preference read sends nobody", async () => {
  const fake = makeFake(tables(), (q) => q.table === "user_preferences");
  const { deps, sent } = mkDeps(fake);
  await quiet(() => run(deps));
  assertEquals(sent.length, 0);
});

Deno.test("handler gates: a workout_window push already sent today (IST) is not repeated; another type is", async () => {
  const t = tables();
  const now = new Date().toISOString();
  t.coach_memory = [
    { user_id: "u1", last_proactive_type: "workout_window", updated_at: now },
    { user_id: "u2", last_proactive_type: "streak_protection", updated_at: now },
  ];
  const { deps, sent } = mkDeps(makeFake(t));
  await run(deps);
  assertEquals(sent.map((p: any) => p.userId ?? p.user_id).sort(), ["u2"]);
});

Deno.test("handler on a Sunday reads its own week's Monday and that Sunday's row", async () => {
  const sunday = "2026-12-06";
  const { deps, sent, listCalls, scheduleCalls } = mkDeps(makeFake(tables()), undefined, {
    schedule: async (ids) => ({
      days: new Map(ids.map((id) => [id, new Map([[sunday, dayRow("planned")]])])),
      failed: false,
    }),
  });
  (deps as any).todayIST = () => sunday;
  await run(deps);
  assertEquals(listCalls, ["2026-11-30"]);
  assertEquals(scheduleCalls.map((c: any) => [c.from, c.to]), [[sunday, sunday]]);
  assertEquals(sent.length, 2);
});

// B-pass delta D4: the "everyone planned has logged" return carries the schedule flags, in a real run and a dry run.
Deno.test("handler: every planned user has logged -> nobody is nudged, the response carries the schedule flags", async () => {
  for (const dry of [false, true]) {
    const t = tables();
    t.workout_logs = [{ id: "l1", user_id: "u1", date: TODAY }, { id: "l2", user_id: "u2", date: TODAY }];
    const fake = makeFake(t);
    const { deps, sent, cronEnds } = mkDeps(fake);
    const { status, body } = await run(deps, dry ? JSON.stringify({ dry_run: true }) : undefined);
    assertEquals(status, 200);
    assertEquals(sent.length, 0);
    assertEquals(body.message, "All scheduled users have logged today");
    assertEquals(body.users_checked, 2);
    assertEquals(body.rows_read, 2);
    assertEquals(body.today_planned, 2);
    assertEquals(body.dry_run, dry ? true : undefined);
    assertEquals(cronEnds, [{ status: "success", errorSummary: dry ? "dry_run" : null }]);
  }
});

// B-pass delta D3: a throw inside the run is a sanitised 500 and a `failed` cron-log row.
Deno.test("handler: a throw inside the run -> 500 with a request_id, no detail, and a failed cron-log row", async () => {
  const fake = makeFake(tables());
  const { deps, sent, cronEnds } = mkDeps(fake);
  deps.listUsersWithWeek = (async () => {
    throw new Error("boom-wwc");
  }) as any;
  const { status, body } = await run(deps);
  assertEquals(status, 500);
  assertEquals(body.error, "Internal server error");
  assertEquals(typeof body.request_id, "string");
  assertEquals(JSON.stringify(body).includes("boom-wwc"), false);
  assertEquals(sent.length, 0);
  assertEquals(cronEnds, [{ status: "failed", errorSummary: "Error: boom-wwc" }]);
});

// ════════════════════════════════════════════════════════════════════════════
// Hermes folds H-2 / H-5: the week row lags a day edit until the next plan push.
// ════════════════════════════════════════════════════════════════════════════

const TMPL = "0f1e2d3c-4b5a-6978-8a9b-0c1d2e3f4a5b";

for (const [status, nudged] of [["skipped", false], ["completed", false], ["moved", false], ["planned", true], [null, true]] as const) {
  Deno.test(`H-2b: today's scheduled_workouts status ${status} -> ${nudged ? "nudged" : "vetoed"}`, async () => {
    const fake = makeFake({
      ...tables(),
      scheduled_workouts: [{ id: 1, user_id: "u1", scheduled_date: TODAY, status }],
    });
    const { deps, sent } = mkDeps(fake);
    const { body } = await run(deps);
    assertEquals(byUser(sent, "u1") !== undefined, nudged);
    assert(byUser(sent, "u2") !== undefined, "no row for u2: a missing row never vetoes");
    assertEquals(body.today_planned, nudged ? 2 : 1);
  });
}

Deno.test("H-2b: another day's scheduled_workouts row does not veto today", async () => {
  const fake = makeFake({
    ...tables(),
    scheduled_workouts: [{ id: 1, user_id: "u1", scheduled_date: addDaysToKey(TODAY, -1), status: "skipped" }],
  });
  const { deps, sent } = mkDeps(fake);
  await run(deps);
  assertEquals(sent.length, 2);
});

for (const [name, templateId, deletedAt, nudged] of [
  ["a deleted template", `tmpl_${TMPL}`, "2026-11-29T10:00:00Z", false],
  ["a live template", `tmpl_${TMPL}`, null, true],
  ["a legacy non-uuid key", "tmpl_1700000000000", "2026-11-29T10:00:00Z", true],
] as const) {
  Deno.test(`H-2a: today names ${name} -> ${nudged ? "nudged" : "not nudged"}`, async () => {
    const fake = makeFake({ ...tables(), workout_templates: [{ id: TMPL, user_id: "u1", deleted_at: deletedAt }] });
    const { deps, sent } = mkDeps(fake, undefined, {
      rows: { u1: { ...dayRow("planned", "custom_template", "My Push"), template_id: templateId }, u2: dayRow("planned") },
    });
    await run(deps);
    assertEquals(byUser(sent, "u1") !== undefined, nudged);
    assert(byUser(sent, "u2") !== undefined);
  });
}

Deno.test("H-5: the veto read failing for every user -> nobody nudged, a failed cron row", async () => {
  const fake = makeFake(tables(), (q) => q.table === "scheduled_workouts");
  const { deps, sent, cronEnds } = mkDeps(fake);
  const { status, body } = await run(deps);
  assertEquals(status, 200);
  assertEquals(sent.length, 0);
  assertEquals(body.veto_read_failed, 2);
  assertEquals(cronEnds, [{ status: "failed", errorSummary: "veto_read_failed users=2" }]);
});

Deno.test("H-5: 10 or more listed users and zero rows -> a failed row; 9 -> success; a dry run stays success", async () => {
  for (const [n, body, status] of [
    [10, undefined, "failed"],
    [9, undefined, "success"],
    [10, JSON.stringify({ dry_run: true }), "success"],
  ] as const) {
    const fake = makeFake(tables());
    const ids = Array.from({ length: n }, (_, i) => `w${i}`);
    const { deps, sent, cronEnds } = mkDeps(fake, undefined, {
      listed: { userIds: ids, failed: false },
      schedule: async () => ({ days: new Map(), failed: false }),
    });
    const { body: out } = await run(deps, body);
    assertEquals(sent.length, 0);
    assertEquals(out.schedule_rows_empty, true);
    assertEquals(cronEnds.map((c) => c.status), [status], `${n} ${body}`);
  }
  assertEquals(WWC_EMPTY_READ_FAILS_AT, 10);
});

Deno.test("seat C F3: a degraded preference read nudges nobody and ends the row failed; a dry run stays success", async () => {
  const { deps, sent, cronEnds } = mkDeps(makeFake(tables(), (q) => q.table === "user_preferences"));
  const { body } = await run(deps);
  assertEquals(sent.length, 0);
  assertEquals(body.errors, 2);
  assertEquals(cronEnds, [{ status: "failed", errorSummary: "prefs_read_failed" }]);
  const dry = mkDeps(makeFake(tables(), (q) => q.table === "user_preferences"));
  await run(dry.deps, JSON.stringify({ dry_run: true }));
  assertEquals(dry.cronEnds, [{ status: "success", errorSummary: "dry_run; prefs_read_failed" }]);
});

// ════════════════════════════════════════════════════════════════════════════
// AS7 (OI-708): the reminder at the usual training time. The time rule itself is SQL and proven by
// test/sql/workout_reminder_sends_local.sh; here the database functions are a recording fake.
// ════════════════════════════════════════════════════════════════════════════
import { clock12, earlyReminder } from "./message.ts";
import {
  claimReminder,
  dueUsers,
  releaseReminder,
  workoutReminderTimingOn,
} from "./reminder_timing.ts";
import { sendPushNotificationDetailed } from "../_shared/send_notification.ts";
import { PARTIAL_DAY_FALLBACK_NAME } from "../_shared/partial_day_count.ts";

type Rpc = (name: string, args: Record<string, any>) => { data: unknown; error: unknown } | Promise<never>;

/** The handler with the switch set, the database functions faked, and every step recorded in `order`. */
function mkTimed(opts: {
  on?: boolean;
  due?: Array<{ user_id: string; usual_minute: number }>;
  claim?: (args: Record<string, any>) => unknown;
  release?: () => { data: unknown; error: unknown };
  result?: "sent" | "refused" | "unknown";
  tables?: Record<string, any[]>;
  failWhen?: (q: FakeQuery) => boolean;
  load?: (...a: any[]) => Promise<Map<string, PartialDayInfo>>;
  week?: WeekFakes;
  rpc?: Rpc;
}) {
  const fake = makeFake({ ...tables(), ...(opts.tables ?? {}) }, opts.failWhen);
  const base = mkDeps(fake, opts.load, opts.week);
  const calls: Array<{ name: string; args: Record<string, any> }> = [];
  const order: string[] = [];
  const due = opts.due ?? [{ user_id: "u1", usual_minute: 1140 }, { user_id: "u2", usual_minute: 1155 }];
  const rpc: Rpc = opts.rpc ?? ((name, args) => {
    if (name === "workout_reminder_due") return { data: due.slice(args.p_offset, args.p_offset + args.p_limit), error: null };
    if (name === "workout_reminder_claim") return { data: opts.claim ? opts.claim(args) : "ok", error: null };
    if (name === "workout_reminder_release") return opts.release ? opts.release() : { data: true, error: null };
    throw new Error(`unexpected rpc ${name}`);
  });
  const sb = {
    ...fake.sb,
    rpc: async (name: string, args: Record<string, any>) => {
      calls.push({ name, args });
      order.push(`${name.replace("workout_reminder_", "")}:${args.p_user ?? args.p_offset}`);
      return await rpc(name, args);
    },
  };
  const detailed: any[] = [];
  const deps = {
    ...base.deps,
    createClient: (() => sb) as any,
    sendDetailed: (async (p: any) => {
      detailed.push(p);
      order.push(`push:${p.userId}`);
      return opts.result ?? "sent";
    }) as any,
    // Absent = the real switch, read from the environment.
    timingOn: opts.on === undefined ? undefined : () => opts.on!,
  };
  const named = (n: string) => calls.filter((c) => c.name === `workout_reminder_${n}`);
  return { ...base, deps, fake, calls, order, detailed, named };
}
const EARLY = '{"mode": "early"}';
const EARLY_DRY = '{"mode": "early", "dry_run": true}';
const slotWrites = (t: ReturnType<typeof mkTimed>) => t.fake.writes.filter((w) => w.table === "coach_memory");

Deno.test("AS7: on, unless the kill switch is exactly lowercase true", () => {
  for (const v of ["", "false", "TRUE", "1", " true"]) assertEquals(workoutReminderTimingOn(v), true, `"${v}"`);
  assertEquals(workoutReminderTimingOn("true"), false);
});

Deno.test("AS7: the kill switch is read from DISABLE_WORKOUT_REMINDER_TIMING", async () => {
  await withEnv("DISABLE_WORKOUT_REMINDER_TIMING", "true", async () => assertEquals(workoutReminderTimingOn(), false));
  await withEnv("DISABLE_WORKOUT_REMINDER_TIMING", undefined, async () => assertEquals(workoutReminderTimingOn(), true));
});

/** One run with the REAL switch, thrown. */
const runKilled = (deps: any, reqBody?: string) =>
  withEnv("DISABLE_WORKOUT_REMINDER_TIMING", "true", () => run(deps, reqBody));

Deno.test("AS7 with the real switch and nothing set: both runs claim, and use the sender that tells a refusal", async () => {
  await withEnv("DISABLE_WORKOUT_REMINDER_TIMING", undefined, async () => {
    for (const reqBody of [EARLY, "{}"]) {
      const t = mkTimed({});
      await run(t.deps, reqBody);
      assertEquals(t.named("claim").map((c) => c.args.p_kind), Array(2).fill(reqBody === EARLY ? "early" : "evening"));
      assertEquals([t.detailed.length, t.sent.length], [2, 0]);
    }
  });
});

Deno.test("AS7 killed (the real switch): the 21:00 run calls no reminder function and sends with today's sender and words", async () => {
  for (const reqBody of [undefined, "{}", '{"mode": "evening"}']) {
    const t = mkTimed({});
    const { body } = await runKilled(t.deps, reqBody);
    assertEquals(t.calls, []);
    assertEquals(t.detailed, []);
    assertEquals(t.sent.map((p) => p.title), ["Workout window closing", "Workout window closing"]);
    assertEquals(slotWrites(t).length, 2);
    assertEquals(Object.keys(body).filter((k) => k === "mode" || k.startsWith("claim") || k === "released"), []);
    assertEquals(t.cronEnds, [{ status: "success", errorSummary: null }]);
  }
});

Deno.test("AS7 killed: a push that fails at 21:00 is an error as before: no release, no new field, a successful row", async () => {
  for (const push of [async () => false, async () => { throw new Error("network"); }]) {
    const t = mkTimed({});
    t.deps.sendPushNotification = push as any;
    const { body } = await runKilled(t.deps);
    assertEquals([t.calls, body.errors, body.notifications_sent], [[], 2, 0]);
    assertEquals(Object.keys(body).filter((k) => k.startsWith("release")), []);
    assertEquals(t.cronEnds, [{ status: "success", errorSummary: null }]);
  }
});

Deno.test("AS7 killed: an early run answers disabled, reads nothing and sends nothing", async () => {
  const t = mkTimed({});
  const { status, body } = await runKilled(t.deps, EARLY);
  assertEquals([status, body], [200, { status: "disabled" }]);
  assertEquals([t.calls, t.fake.queries, t.listCalls, t.scheduleCalls, t.sent, t.detailed], [[], [], [], [], [], []]);
  assertEquals(t.cronEnds, [{ status: "success", errorSummary: "mode=early; disabled" }]);
});

Deno.test("AS7 killed: an early DRY run looks, writes nothing and sends nothing", async () => {
  const t = mkTimed({ claim: (a) => a.p_user === "u1" ? "ok" : "not_open" });
  const { body } = await runKilled(t.deps, EARLY_DRY);
  assertEquals([body.would_send, body.claim_not_open, body.notifications_sent, body.mode], [1, 1, 0, "early"]);
  assertEquals(t.named("claim").map((c) => c.args.p_dry), [true, true]);
  assertEquals([t.named("release"), t.detailed, t.sent, t.fake.writes], [[], [], [], []]);
  assertEquals(t.cronEnds, [{ status: "success", errorSummary: "mode=early; dry_run" }]);
});

Deno.test("AS7 early: due users only, claimed one by one right before their push, with the early words and /train", async () => {
  const t = mkTimed({ on: true, week: { rows: { u1: dayRow("planned"), u2: dayRow("planned"), u3: dayRow("planned") } } });
  const { body } = await run(t.deps, EARLY);
  assertEquals(t.listCalls, []);
  assertEquals(t.scheduleCalls.map((c) => c.ids), [["u1", "u2"]]);
  assertEquals(t.order, ["due:0", "due:2", "claim:u1", "push:u1", "claim:u2", "push:u2"]);
  assertEquals(t.detailed, [
    { userId: "u1", title: "Leg Day at 7:00 PM", message: "Don't overthink it, Asha. Just show up.", screen: "/train" },
    { userId: "u2", title: "Leg Day at 7:15 PM", message: "Don't overthink it, Ben. Just show up.", screen: "/train" },
  ]);
  assertEquals(t.sent, []);
  assertEquals([body.notifications_sent, body.released], [2, 0]);
  assertEquals(t.named("claim")[0].args, { p_user: "u1", p_day: TODAY, p_kind: "early", p_morning_on: true, p_dry: false });
  assertEquals(t.cronEnds, [{ status: "success", errorSummary: "mode=early" }]);
});

Deno.test("AS7 early: rest, moved and logged days, a reminder switched off and a user without a week are not claimed", async () => {
  const ids = ["u1", "u2", "u3", "u4", "u5"];
  const t = mkTimed({
    on: true,
    due: ids.map((user_id) => ({ user_id, usual_minute: 1140 })),
    week: { rows: { u1: dayRow("planned", "rest"), u2: dayRow("moved"), u3: dayRow("planned"), u4: dayRow("planned") } },
    tables: {
      workout_logs: [{ id: "l1", user_id: "u3", date: TODAY }],
      user_preferences: [{ user_id: "u4", notification_preferences: { workout_reminders: { enabled: false } } }],
    },
  });
  const { body } = await run(t.deps, EARLY);
  assertEquals([t.named("claim"), t.detailed, body.pref_skipped], [[], [], 1]);
  assertEquals(t.cronEnds[0].status, "success");
});

Deno.test("AS7: the claim gets the MORNING message preference, in both runs", async () => {
  for (const reqBody of [EARLY, "{}"]) {
    const t = mkTimed({
      on: true,
      due: ["u1", "u2", "u3"].map((user_id) => ({ user_id, usual_minute: 1140 })),
      week: { rows: { u1: dayRow("planned"), u2: dayRow("planned"), u3: dayRow("planned") } },
      tables: {
        user_preferences: [
          { user_id: "u1", notification_preferences: { morning_checkin: { enabled: false }, workout_reminders: { enabled: true } } },
          { user_id: "u2", notification_preferences: { morning_checkin: { enabled: true } } },
        ],
      },
    });
    await run(t.deps, reqBody);
    assertEquals(t.named("claim").map((c) => [c.args.p_user, c.args.p_morning_on, c.args.p_kind]), [
      ["u1", false, reqBody === EARLY ? "early" : "evening"],
      ["u2", true, reqBody === EARLY ? "early" : "evening"],
      ["u3", true, reqBody === EARLY ? "early" : "evening"],
    ]);
  }
});

Deno.test("AS7: not_open, taken, an error and an unknown answer send nothing, in both runs", async () => {
  const answers: Record<string, unknown> = { u1: "not_open", u2: "taken", u3: null, u4: "yes", u5: "ok" };
  const ids = Object.keys(answers);
  for (const reqBody of [EARLY, "{}"]) {
    const t = mkTimed({
      on: true,
      due: ids.map((user_id) => ({ user_id, usual_minute: 1140 })),
      week: { rows: Object.fromEntries(ids.map((id) => [id, dayRow("planned")])) },
      claim: (a) => answers[a.p_user],
    });
    const { body } = await run(t.deps, reqBody);
    assertEquals(t.detailed.map((p) => p.userId), ["u5"]);
    assertEquals([body.claim_not_open, body.claim_taken, body.claim_errors, body.errors], [1, 1, 2, 2]);
    assertEquals(t.cronEnds[0].status, "success");
  }
});

Deno.test("AS7: a claim that fails or throws for everybody ends the row failed; a dry run stays success", async () => {
  const failing: Rpc[] = [
    (n, a) => n === "workout_reminder_due"
      ? { data: a.p_offset === 0 ? [{ user_id: "u1", usual_minute: 1140 }] : [], error: null }
      : { data: null, error: { code: "42501" } },
    (n, a) => n === "workout_reminder_due"
      ? { data: a.p_offset === 0 ? [{ user_id: "u1", usual_minute: 1140 }] : [], error: null }
      : Promise.reject(new Error("network")),
  ];
  for (const rpc of failing) {
    const t = mkTimed({ on: true, rpc });
    await run(t.deps, EARLY);
    assertEquals(t.detailed, []);
    assertEquals(t.cronEnds, [{ status: "failed", errorSummary: "mode=early; claims_failed" }]);
    const dry = mkTimed({ on: true, rpc });
    await run(dry.deps, EARLY_DRY);
    assertEquals(dry.cronEnds[0].status, "success");
  }
});

Deno.test("AS7 21:00 run, on: today's words through the claim; a user already reminded early gets nothing", async () => {
  const t = mkTimed({ on: true, claim: (a) => a.p_user === "u1" ? "taken" : "ok" });
  const { body } = await run(t.deps);
  assertEquals(t.detailed, [{
    userId: "u2",
    title: "Workout window closing",
    message: "Ben — haven't seen Leg Day logged yet. Still happening? Even 20 mins counts.",
    screen: "/ai_coach",
  }]);
  assertEquals([t.sent, body.claim_taken, body.mode], [[], 1, "evening"]);
  assertEquals(slotWrites(t).map((w) => w.payload.user_id ?? w.payload[0]?.user_id), ["u2"]);
  assertEquals(t.cronEnds, [{ status: "success", errorSummary: null }]);
});

Deno.test("AS7: a refused push gives the day back, an unknown answer does not, in both runs", async () => {
  for (const reqBody of [EARLY, "{}"]) {
    const refused = mkTimed({ on: true, result: "refused" });
    const r = await run(refused.deps, reqBody);
    const kind = reqBody === EARLY ? "early" : "evening";
    assertEquals(refused.named("release").map((c) => c.args), [
      { p_user: "u1", p_day: TODAY, p_kind: kind },
      { p_user: "u2", p_day: TODAY, p_kind: kind },
    ]);
    assertEquals([r.body.released, r.body.errors, r.body.notifications_sent], [2, 2, 0]);
    const unknown = mkTimed({ on: true, result: "unknown" });
    const u = await run(unknown.deps, reqBody);
    assertEquals([unknown.named("release"), u.body.released, u.body.errors], [[], 0, 2]);
    assertEquals([slotWrites(refused), slotWrites(unknown)], [[], []]);
    // Every push refused is a failed run (a revoked push key); an unknown answer is not.
    assertEquals(refused.cronEnds, [{ status: "failed", errorSummary: reqBody === EARLY ? "mode=early; pushes_refused" : "pushes_refused" }]);
    assertEquals(unknown.cronEnds[0].status, "success");
  }
});

Deno.test("AS7: a release that fails is not counted and stops nobody", async () => {
  for (const release of [() => ({ data: false, error: null }), () => ({ data: null, error: { code: "57014" } })]) {
    const t = mkTimed({ on: true, result: "refused", release });
    const { body } = await run(t.deps, EARLY);
    assertEquals([t.detailed.length, body.released, body.release_failed, body.errors], [2, 0, 2, 2]);
  }
});

Deno.test("AS7: one refused push among delivered ones is not a failed run", async () => {
  const t = mkTimed({ on: true });
  t.deps.sendDetailed = (async (p: any) => p.userId === "u1" ? "refused" : "sent") as any;
  const { body } = await run(t.deps, EARLY);
  assertEquals([body.notifications_sent, body.released, body.release_failed], [1, 1, 0]);
  assertEquals(t.cronEnds, [{ status: "success", errorSummary: "mode=early" }]);
});

Deno.test("AS7: a database call that never got through is named in the log, without its message", async () => {
  const sb = { rpc: async () => ({ data: null, error: { code: "", message: "secret host" } }) };
  const who = { userId: "u1", day: TODAY, mode: "early" as const };
  const { errors } = await quiet(async () => {
    await dueUsers(sb);
    await claimReminder(sb, { ...who, morningOn: true, dryRun: false });
    await releaseReminder(sb, who);
  });
  assertEquals(errors.map((e) => e.replace("[workout-reminder] ", "")), [
    "due read failed: no_code", "claim failed: no_code", "release failed: no_code",
  ]);
});

Deno.test("AS7 early: the shared one-slot dedup is neither read nor written; the 21:00 run still obeys it", async () => {
  const coach_memory = [{ user_id: "u1", last_proactive_type: "workout_window", updated_at: new Date().toISOString() }];
  const early = mkTimed({ on: true, tables: { coach_memory } });
  await run(early.deps, EARLY);
  assertEquals(early.detailed.map((p) => p.userId), ["u1", "u2"]);
  assertEquals(slotWrites(early), []);
  const evening = mkTimed({ on: true, tables: { coach_memory } });
  const { body } = await run(evening.deps);
  assertEquals([evening.detailed.map((p) => p.userId), body.dedup_skipped], [["u2"], 1]);
  assertEquals(evening.named("claim").map((c) => c.args.p_user), ["u2"]);
});

Deno.test("AS7 early: a partial day gets the partial line under the same name in the title", async () => {
  const t = mkTimed({ on: true, load: async () => new Map([["u1", pdInfo({ left: 2, workoutName: "Push Day" })]]) });
  const { body } = await run(t.deps, EARLY);
  assertEquals(t.detailed[0], {
    userId: "u1",
    title: "Push Day at 7:00 PM",
    message: "Asha — 2 exercises left in Push Day. Finish up and tap Complete.",
    screen: "/train",
  });
  assertEquals(body.partial_sent, 1);
});

Deno.test("AS7 early: every failed whole read sends nobody and ends the row failed, by its name", async () => {
  const cases: Array<[string, Parameters<typeof mkTimed>[0], string]> = [
    ["due", { rpc: () => ({ data: null, error: { code: "57014" } }) }, "mode=early; due_read_failed"],
    ["due, second page", {
      rpc: (_n, a) => a.p_offset === 0
        ? { data: [{ user_id: "u1", usual_minute: 1140 }], error: null }
        : { data: null, error: { code: "57014" } },
    }, "mode=early; due_read_failed"],
    ["schedule", { week: { schedule: async () => ({ days: new Map(), failed: true }) } }, "mode=early; schedule_read_failed"],
    ["preferences", { failWhen: (q) => q.table === "user_preferences" }, "mode=early; prefs_read_failed"],
  ];
  for (const [name, opts, summary] of cases) {
    const t = mkTimed({ on: true, ...opts });
    await run(t.deps, EARLY);
    assertEquals([name, t.detailed, t.named("claim"), t.cronEnds], [name, [], [], [{ status: "failed", errorSummary: summary }]]);
  }
});

Deno.test("AS7 early: nobody due, and due users without a week, are quiet successes (never schedule_rows_empty)", async () => {
  const none = mkTimed({ on: true, due: [] });
  await run(none.deps, EARLY);
  const many = Array.from({ length: 12 }, (_, i) => ({ user_id: `n${i}`, usual_minute: 1140 }));
  const noWeek = mkTimed({ on: true, due: many, week: { rows: {} } });
  await run(noWeek.deps, EARLY);
  for (const t of [none, noWeek]) {
    assertEquals([t.detailed, t.cronEnds], [[], [{ status: "success", errorSummary: "mode=early" }]]);
  }
});

Deno.test("AS7 dueUsers: pages by the rows received until an empty page, whatever the server's page size", async () => {
  const all = Array.from({ length: 1201 }, (_, i) => ({ user_id: `u${i}`, usual_minute: i }));
  const asked: number[] = [];
  const out = await dueUsers({
    rpc: async (_n: string, a: any) => {
      asked.push(a.p_offset);
      return { data: all.slice(a.p_offset, a.p_offset + Math.min(a.p_limit, 500)), error: null };
    },
  });
  assertEquals([out.failed, out.usualMinute.size, out.usualMinute.get("u1200")], [false, 1201, 1200]);
  assertEquals(asked, [0, 500, 1000, 1201]);
});

Deno.test("AS7: an unknown mode is still refused with a 400 and a failed row", async () => {
  const t = mkTimed({ on: true });
  const { status } = await run(t.deps, '{"mode": "late"}');
  assertEquals([status, t.calls, t.cronEnds[0].status], [400, [], "failed"]);
});

Deno.test("AS7 words: the clock, and a missing name or workout name", () => {
  assertEquals([0, 30, 420, 449, 720, 725, 780, 1140, 1439].map(clock12), [
    "12:00 AM", "12:30 AM", "7:00 AM", "7:29 AM", "12:00 PM", "12:05 PM", "1:00 PM", "7:00 PM", "11:59 PM",
  ]);
  assertEquals(earlyReminder(null, null, PARTIAL_DAY_FALLBACK_NAME, 1140), {
    title: "Workout at 7:00 PM",
    message: "Don't overthink it. Just show up.",
  });
  assertEquals(earlyReminder(pdInfo({ left: 1, workoutName: "Other" }), "Asha", "Legs", 1140), {
    title: "Other at 7:00 PM",
    message: "Asha — 1 exercise left in Other. Finish up and tap Complete.",
  });
  assertEquals(earlyReminder(pdInfo({ left: 0, workoutName: "Other" }), "Asha", "Legs", 1140), {
    title: "Legs at 7:00 PM",
    message: "Don't overthink it, Asha. Just show up.",
  });
});

Deno.test("AS7 words: a blank or placeholder name reads Workout, a long one is cut at 40 characters", async () => {
  for (const [stored, title] of [[null, "Workout"], ["workout", "Workout"], ["x".repeat(60), "x".repeat(40)]] as const) {
    const t = mkTimed({ on: true, due: [{ user_id: "u1", usual_minute: 1140 }], week: { rows: { u1: dayRow("planned", "workout", stored) } } });
    await run(t.deps, EARLY);
    assertEquals(t.detailed[0].title, `${title} at 7:00 PM`);
  }
});

Deno.test("AS7: without a seam the real detailed sender is used", async () => {
  // No OneSignal credentials here: the real sender refuses before any request goes out.
  const t = mkTimed({ on: true });
  delete (t.deps as any).sendDetailed;
  const { body } = await run(t.deps, EARLY);
  assertEquals([body.released, body.errors], [2, 2]);
  assertEquals(await quiet(() => sendPushNotificationDetailed({ userId: "u", title: "t", message: "m" })).then((r) => r.out), "refused");
});

Deno.test("3e: whoever was asked at 20:00 what got in the way is not nudged at 21:00", async () => {
  const row = (user_id: string, missed_on: string, told_at: string | null) => ({ user_id, week_start: mondayOfKey(TODAY), missed_on, told_at });
  const asked = [row("u1", TODAY, "2026-01-01T14:30:00Z")];
  const nudged = async (missed_workout_questions: any[], fail = false) => {
    const t = mkDeps(makeFake({ ...tables(), missed_workout_questions }, (q) => fail && q.table === "missed_workout_questions"));
    await run(t.deps, "{}");
    return t.sent.map((p) => p.userId).sort();
  };
  assertEquals(await nudged(asked), ["u2"]);
  assertEquals(await nudged([row("u1", TODAY, null)]), ["u1", "u2"], "the card asked, no message");
  assertEquals(await nudged([row("u1", "2020-01-06", "2020-01-07T01:30:00Z")]), ["u1", "u2"], "about another day");
  assertEquals(await nudged(asked, true), ["u1", "u2"], "a second message rather than none");
});

Deno.test("first month 5: whoever had the Sunday recap at 20:00 is not nudged at 21:00", async () => {
  const nudged = async (rows: any[], fail = false) => {
    const t = mkDeps(makeFake({ ...tables(), workout_reminder_sends: rows }, (q: any) => fail && q.table === "workout_reminder_sends"));
    await run(t.deps, "{}");
    return t.sent.map((p) => p.userId).sort();
  };
  const row = (user_id: string, sent_day: string, kind = "recap") => ({ user_id, sent_day, kind });
  assertEquals(await nudged([row("u1", TODAY)]), ["u2"]);
  assertEquals(await nudged([row("u1", "2020-01-05"), row("u2", TODAY, "morning")]), ["u1", "u2"], "another Sunday, another message");
  assertEquals(await nudged([row("u1", TODAY)], true), ["u1", "u2"], "a second message rather than none");
});
