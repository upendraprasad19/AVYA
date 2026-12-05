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
