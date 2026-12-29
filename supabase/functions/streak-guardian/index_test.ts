import { assertEquals } from "https://deno.land/std@0.224.0/testing/asserts.ts";
import { pickStreakMessage } from "./message.ts";

Deno.test("pickStreakMessage: day 7 milestone", () => {
  const r = pickStreakMessage({ streakDays: 7, weight: null, targetWeight: null });
  assertEquals(r.title, "1 week strong!");
  assertEquals(r.message, "You've hit 7 days straight — that's the hardest week done. Don't stop now!");
});

Deno.test("pickStreakMessage: day 14 milestone", () => {
  const r = pickStreakMessage({ streakDays: 14, weight: null, targetWeight: null });
  assertEquals(r.title, "2 weeks! You're building a habit.");
  // OI-607: the sentence about other people is gone; only the user's own fact is stated.
  assertEquals(r.message, "14 days of consistency. Keep going!");
});

Deno.test("pickStreakMessage: day 30 milestone", () => {
  const r = pickStreakMessage({ streakDays: 30, weight: null, targetWeight: null });
  assertEquals(r.title, "30-day warrior!");
  assertEquals(r.message, "A full month of training. Log today to keep it alive!");
});

Deno.test("pickStreakMessage: day 50 milestone", () => {
  const r = pickStreakMessage({ streakDays: 50, weight: null, targetWeight: null });
  assertEquals(r.title, "50 days. Legendary.");
});

Deno.test("pickStreakMessage: day 100 milestone", () => {
  const r = pickStreakMessage({ streakDays: 100, weight: null, targetWeight: null });
  assertEquals(r.title, "100-DAY STREAK!");
});

Deno.test("pickStreakMessage: every-10-day milestone (e.g. 60) uses the templated title/message", () => {
  const r = pickStreakMessage({ streakDays: 60, weight: null, targetWeight: null });
  assertEquals(r.title, "60-day milestone!");
  assertEquals(r.message, "60 days of showing up. That's elite. Don't let today be the one you miss.");
});

Deno.test("pickStreakMessage: near goal weight (within 2kg) takes priority over the standard nudge", () => {
  const r = pickStreakMessage({ streakDays: 12, weight: 70, targetWeight: 71 });
  assertEquals(r.title, "Almost at your goal weight!");
});

Deno.test("pickStreakMessage: standard nudge rotates through 4 variants by streakDays % 4, title fixed", () => {
  const seen = new Set<string>();
  for (const days of [12, 13, 22, 23]) {
    const r = pickStreakMessage({ streakDays: days, weight: null, targetWeight: null });
    assertEquals(r.title, "Don't break your streak!");
    seen.add(r.message);
  }
  assertEquals(seen.size, 4);
});

Deno.test("streak-guardian no longer calls Gemini", async () => {
  const src = await Deno.readTextFile(new URL("./index.ts", import.meta.url));
  if (src.includes("geminiChat(")) {
    throw new Error("expected geminiChat( to be gone from streak-guardian/index.ts");
  }
});

// ════════════════════════════════════════════════════════════════════════════
// Coach workout parity 2 (OI-492): the 8 pm partial-day line, behavioural.
// ════════════════════════════════════════════════════════════════════════════
// deno-lint-ignore-file no-explicit-any
import { assert } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.39.3";
import { sendPushNotification } from "../_shared/send_notification.ts";
import { loadPartialDays } from "../_shared/partial_day_loader.ts";
import type { PartialDayInfo } from "../_shared/partial_day_count.ts";
import { handler, realDeps } from "./index.ts";
import {
  addDaysToKey,
  loadScheduleRequests,
  type ScheduleDayRow,
  type ScheduleDays,
  type ScheduleRequest,
} from "../_shared/schedule_rows.ts";
import { istDateStr } from "../_shared/ist_date.ts";
import { selectStreakMessage } from "./message.ts";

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
  // A filter the fake does NOT apply (the row comes back anyway), to prove a guard after the read holds alone.
  ignoreFilter: (table: string, op: string, col: string) => boolean = () => false,
) {
  const queries: FakeQuery[] = [];
  const writes: FakeWrite[] = [];
  const client = {
    // First month 3e: nobody is due for the question here (its own tests: missed_evening_test.ts).
    rpc: () => Promise.resolve({ data: [], error: null }),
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
            if (ignoreFilter(table, op, col)) return true;
            const v = r[col];
            switch (op) {
              case "eq": return v === val;
              case "neq": return v !== val;
              case "in": return (val as unknown[]).includes(v);
              case "is": return val === null ? v === null || v === undefined : v === val;
              // Numbers compare as numbers (OI-598: as text "12" >= "7" is false, which silently dropped candidates
              // once the days gate became 7); dates and other text compare as text, as PostgREST does for them.
              case "gte": return v !== null && v !== undefined && (typeof v === "number" && typeof val === "number" ? v >= val : String(v) >= String(val));
              case "lte": return v !== null && v !== undefined && (typeof v === "number" && typeof val === "number" ? v <= val : String(v) <= String(val));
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

const pdInfo = (over: Partial<PartialDayInfo> = {}): PartialDayInfo => ({
  planned: 3,
  logged: 2,
  left: 1,
  workoutName: "Push Day",
  ...over,
});

// One input per message family of pickStreakMessage (11 families).
const FAMILIES: Array<{ name: string; input: { streakDays: number; weight: number | null; targetWeight: number | null } }> = [
  { name: "day 7", input: { streakDays: 7, weight: null, targetWeight: null } },
  { name: "day 14", input: { streakDays: 14, weight: null, targetWeight: null } },
  { name: "day 30", input: { streakDays: 30, weight: null, targetWeight: null } },
  { name: "day 50", input: { streakDays: 50, weight: null, targetWeight: null } },
  { name: "day 100", input: { streakDays: 100, weight: null, targetWeight: null } },
  { name: "every-10 milestone", input: { streakDays: 60, weight: null, targetWeight: null } },
  { name: "near goal weight", input: { streakDays: 12, weight: 70, targetWeight: 71 } },
  { name: "standard 0", input: { streakDays: 12, weight: null, targetWeight: null } },
  { name: "standard 1", input: { streakDays: 13, weight: null, targetWeight: null } },
  { name: "standard 2", input: { streakDays: 22, weight: null, targetWeight: null } },
  { name: "standard 3", input: { streakDays: 23, weight: null, targetWeight: null } },
];

Deno.test("selectStreakMessage: exact string of plan 4.3 for left 1 and 2+", () => {
  const input = { streakDays: 9, weight: null, targetWeight: null };
  assertEquals(
    selectStreakMessage({ ...input, partialDay: pdInfo({ left: 1 }) }).message,
    "1 exercise left in Push Day. Finish and tap Complete to keep your 9-day streak.",
  );
  assertEquals(
    selectStreakMessage({ ...input, partialDay: pdInfo({ left: 2, workoutName: "Leg Day" }) }).message,
    "2 exercises left in Leg Day. Finish and tap Complete to keep your 9-day streak.",
  );
});

Deno.test("selectStreakMessage: the title equals pickStreakMessage's for ALL 11 families; the partial line is the same shape for each (M22)", () => {
  assertEquals(FAMILIES.length, 11);
  for (const f of FAMILIES) {
    const picked = pickStreakMessage(f.input);
    const sel = selectStreakMessage({ ...f.input, partialDay: pdInfo({ left: 2 }) });
    assertEquals(sel.title, picked.title, f.name);
    assertEquals(
      sel.message,
      `2 exercises left in Push Day. Finish and tap Complete to keep your ${f.input.streakDays}-day streak.`,
      f.name,
    );
  }
});

Deno.test("selectStreakMessage: partialDay null / undefined / left == 0 return today's bytes for all 11 families", () => {
  for (const f of FAMILIES) {
    const picked = pickStreakMessage(f.input);
    assertEquals(selectStreakMessage({ ...f.input, partialDay: null }), picked, f.name);
    assertEquals(selectStreakMessage({ ...f.input }), picked, f.name);
    assertEquals(selectStreakMessage({ ...f.input, partialDay: pdInfo({ left: 0 }) }), picked, f.name);
  }
});

// ── S0: the deps seam, default path ─────────────────────────────────────────

Deno.test("S0: realDeps() members are the imported originals (M51)", () => {
  const d = realDeps();
  assert(d.createClient === createClient);
  assert(d.sendPushNotification === sendPushNotification);
  assert(d.loadPartialDays === loadPartialDays);
  assert(d.loadScheduleRequests === loadScheduleRequests);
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

// OI-538 Landing 4a: the handler reads the app's schedule. TODAY is computed as the handler computes it; every user
// trained yesterday (`last_workout_date`) and has today planned, so the pre-4a cases keep their meaning.
const TODAY = istDateStr();
const YESTERDAY = addDaysToKey(TODAY, -1);

const tables = () => ({
  user_progress: [
    { id: 1, user_id: "u1", current_streak_weeks: 2, current_streak_days: 9, last_workout_date: YESTERDAY },
    { id: 2, user_id: "u2", current_streak_weeks: 2, current_streak_days: 12, last_workout_date: YESTERDAY },
    { id: 3, user_id: "u3", current_streak_weeks: 3, current_streak_days: 20, last_workout_date: YESTERDAY },
  ],
  workout_logs: [] as any[],
  user_preferences: [
    // u3 switched streak alerts off
    { id: 1, user_id: "u3", notification_preferences: { streak_alerts: { enabled: false } } },
  ],
  user_daily_snapshots: [] as any[],
  coach_memory: [] as any[],
});

const row = (status: string, type = "workout"): ScheduleDayRow => ({
  type,
  status,
  completed_at: null,
  reason: null,
  workout_name: "Push Day",
  template_id: null,
});

/** Every user: yesterday completed, today planned; `over` replaces a user's days. */
function scheduleOf(
  over: Record<string, Record<string, ScheduleDayRow>> = {},
  users = ["u1", "u2", "u3"],
): Map<string, Map<string, ScheduleDayRow>> {
  const days = new Map<string, Map<string, ScheduleDayRow>>();
  for (const u of users) {
    days.set(u, new Map(Object.entries(over[u] ?? { [YESTERDAY]: row("completed"), [TODAY]: row("planned") })));
  }
  return days;
}

type ScheduleFake = (ids: string[], from: string, to: string) => Promise<ScheduleDays>;

function mkDeps(
  fake: ReturnType<typeof makeFake>,
  load?: (...a: any[]) => Promise<Map<string, PartialDayInfo>>,
  schedule?: ScheduleFake,
) {
  const sent: any[] = [];
  const cronEnds: Array<{ status: string; errorSummary: string | null }> = [];
  const loaderCalls: string[][] = [];
  const scheduleCalls: Array<{ ids: string[]; from: string; to: string }> = [];
  const deps = {
    createClient: (() => fake.sb) as any,
    loadPartialDays: (async (sb: any, ids: string[], today: string) => {
      loaderCalls.push(ids);
      return load ? await load(sb, ids, today) : new Map<string, PartialDayInfo>();
    }) as any,
    loadScheduleRequests: (async (_sb: any, reqs: ScheduleRequest[]) => {
      for (const r of reqs) scheduleCalls.push({ ids: [...r.userIds].sort(), from: r.fromIST, to: r.toIST });
      const ids = reqs.flatMap((r) => r.userIds);
      const from = reqs.map((r) => r.fromIST).sort()[0];
      return schedule ? await schedule(ids, from, reqs[0].toIST) : { days: scheduleOf(), failed: false };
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
  return { deps, sent, cronEnds, loaderCalls, scheduleCalls };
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

Deno.test("handler: the loader's partial user gets the partial line with the family title; the null user keeps today's message (M22 second form)", async () => {
  const fake = makeFake(tables());
  const { deps, sent } = mkDeps(fake, async () => new Map([["u1", pdInfo({ left: 1 })]]));
  const { status } = await run(deps);
  assertEquals(status, 200);
  const a = byUser(sent, "u1");
  assertEquals(a.title, pickStreakMessage({ streakDays: 9, weight: null, targetWeight: null }).title);
  assertEquals(a.message, "1 exercise left in Push Day. Finish and tap Complete to keep your 9-day streak.");
  assertEquals(a.screen, "/train");
  const b = byUser(sent, "u2");
  assertEquals(
    b.message,
    pickStreakMessage({ streakDays: 12, weight: null, targetWeight: null }).message,
  );
  assertEquals(byUser(sent, "u3"), undefined, "u3 switched streak alerts off");
});

Deno.test("handler: the loader receives ONLY users that pass the preference gate", async () => {
  const fake = makeFake(tables());
  const { deps, loaderCalls } = mkDeps(fake);
  await run(deps);
  assertEquals(loaderCalls.length, 1);
  assertEquals([...loaderCalls[0]].sort(), ["u1", "u2"]);
});

Deno.test("handler: prefsDegraded -> the loader is called with [] and nothing is sent; a failed row (seat C F3), dry run success", async () => {
  const fake = makeFake(tables(), (q) => q.table === "user_preferences");
  const { deps, loaderCalls, sent, cronEnds } = mkDeps(fake);
  await run(deps);
  assertEquals(loaderCalls, [[]]);
  assertEquals(sent.length, 0);
  assertEquals(cronEnds, [{ status: "failed", errorSummary: "prefs_read_failed" }]);
  const dry = mkDeps(makeFake(tables(), (q) => q.table === "user_preferences"));
  await run(dry.deps, JSON.stringify({ dry_run: true }));
  assertEquals(dry.cronEnds, [{ status: "success", errorSummary: "dry_run; prefs_read_failed" }]);
});

Deno.test("handler: a loadPartialDays that THROWS still sends today's family message for every eligible user (M49)", async () => {
  const fake = makeFake(tables());
  const { deps, sent } = mkDeps(fake, async () => {
    throw new Error("loader blew up");
  });
  const { status } = await run(deps);
  assertEquals(status, 200);
  assertEquals(sent.length, 2);
  assertEquals(
    byUser(sent, "u1").message,
    pickStreakMessage({ streakDays: 9, weight: null, targetWeight: null }).message,
  );
});

// ════════════════════════════════════════════════════════════════════════════
// OI-538 Landing 4a: the push follows the week strip and the streak walk.
// ════════════════════════════════════════════════════════════════════════════

const only = (days: Record<string, ScheduleDayRow>) => async () => ({
  days: scheduleOf({ u1: days, u2: days, u3: days }),
  failed: false,
});

Deno.test("4a: planned today and a fresh streak -> sent; the read spans [earliest last_workout_date .. today]", async () => {
  const fake = makeFake(tables());
  const { deps, sent, scheduleCalls } = mkDeps(fake);
  const { body } = await run(deps);
  assertEquals(sent.map((p) => p.userId).sort(), ["u1", "u2"]);
  assertEquals(scheduleCalls, [{ ids: ["u1", "u2", "u3"], from: YESTERDAY, to: TODAY }]);
  assertEquals(body.today_planned, 3);
  assertEquals(body.fresh, 3);
  assertEquals(body.rows_read, 6);
  assertEquals(body.notifications_sent, 2);
});

for (const [name, today] of [
  ["a rest row", row("rest", "rest")],
  ["a moved row", row("moved")],
  ["a dropped row", row("dropped")],
  ["a rest hybrid", row("rest")],
  ["a logged row", row("planned", "logged")],
  ["a completed row (another device)", row("completed")],
  ["a pending row", row("pending")],
  ["a sick day that keeps its workout (3b)", { ...row("planned"), reason: "sick" }],
  ["a protected sick day (3b)", { ...row("rest", "rest"), reason: "sick" }],
  ["no row", undefined],
] as const) {
  Deno.test(`4a: today is ${name} -> nobody is sent`, async () => {
    const fake = makeFake(tables());
    const days: Record<string, ScheduleDayRow> = { [YESTERDAY]: row("completed") };
    if (today) days[TODAY] = today;
    const { deps, sent } = mkDeps(fake, undefined, only(days));
    const { body } = await run(deps);
    assertEquals(sent.length, 0);
    assertEquals(body.today_planned, 0);
  });
}

for (const [name, between] of [
  ["a blank day", undefined],
  ["a logged day", row("planned", "logged")],
  ["a completed day", row("completed")],
  ["a missed day", row("planned")],
] as const) {
  Deno.test(`4a: planned today but ${name} since the last workout -> not fresh, nobody is sent`, async () => {
    const two = addDaysToKey(TODAY, -2);
    const fake = makeFake({
      ...tables(),
      user_progress: tables().user_progress.map((u) => ({ ...u, last_workout_date: two })),
    });
    const days: Record<string, ScheduleDayRow> = { [two]: row("completed"), [TODAY]: row("planned") };
    if (between) days[YESTERDAY] = between;
    const { deps, sent, scheduleCalls } = mkDeps(fake, undefined, only(days));
    const { body } = await run(deps);
    assertEquals(sent.length, 0);
    assertEquals(body.today_planned, 3);
    assertEquals(body.fresh, 0);
    assertEquals(scheduleCalls[0].from, two);
  });
}

Deno.test("4a: a rest day between keeps the streak fresh -> sent", async () => {
  const two = addDaysToKey(TODAY, -2);
  const fake = makeFake({
    ...tables(),
    user_progress: tables().user_progress.map((u) => ({ ...u, last_workout_date: two })),
  });
  const days = { [two]: row("completed"), [YESTERDAY]: row("rest", "rest"), [TODAY]: row("planned") };
  const { deps, sent } = mkDeps(fake, undefined, only(days));
  await run(deps);
  assertEquals(sent.map((p) => p.userId).sort(), ["u1", "u2"]);
});

Deno.test("4a: null, malformed, future and >56-day last_workout_date -> not read, not sent", async () => {
  const fake = makeFake({
    ...tables(),
    user_progress: [
      { id: 1, user_id: "u1", current_streak_weeks: 2, current_streak_days: 9, last_workout_date: null },
      { id: 2, user_id: "u2", current_streak_weeks: 2, current_streak_days: 9, last_workout_date: "June" },
      { id: 4, user_id: "u4", current_streak_weeks: 2, current_streak_days: 9, last_workout_date: addDaysToKey(TODAY, 1) },
      { id: 5, user_id: "u5", current_streak_weeks: 2, current_streak_days: 9, last_workout_date: addDaysToKey(TODAY, -57) },
      { id: 6, user_id: "u6", current_streak_weeks: 2, current_streak_days: 9, last_workout_date: YESTERDAY },
    ],
  });
  const { deps, sent, scheduleCalls } = mkDeps(fake, undefined, async () => ({
    days: scheduleOf({}, ["u1", "u2", "u4", "u5", "u6"]),
    failed: false,
  }));
  await run(deps);
  assertEquals(scheduleCalls, [{ ids: ["u6"], from: YESTERDAY, to: TODAY }]);
  assertEquals(sent.map((p) => p.userId), ["u6"]);
});

Deno.test("OI-598: a 7-day streak is warned whatever its finished weeks; a 6-day streak is not", async () => {
  const fake = makeFake({
    ...tables(),
    user_progress: [
      // 7 live days and 0 counted weeks: the new user the old 2-weeks gate left out (founder 2026-12-16).
      { id: 1, user_id: "u1", current_streak_weeks: 0, current_streak_days: 7, last_workout_date: YESTERDAY },
      // 6 live days: below the app's rule, however many weeks were counted before.
      { id: 2, user_id: "u2", current_streak_weeks: 5, current_streak_days: 6, last_workout_date: YESTERDAY },
    ],
  });
  const { deps, sent, scheduleCalls } = mkDeps(fake, undefined, async () => ({
    days: scheduleOf({}, ["u1", "u2"]),
    failed: false,
  }));
  await run(deps);
  assertEquals(scheduleCalls.map((c) => c.ids), [["u1"]]);
  assertEquals(sent.map((p) => p.userId), ["u1"]);
});

Deno.test("OI-598: the after-read streakRiskEligible filter alone keeps a 6-day streak out when the read returns it", async () => {
  // The database `.gte` is the first guard; this fake ignores it, so the 6-day row comes back and only the
  // port's filter after the paged read can stop the push (B-pass: each guard alone hid the other's mutant).
  const fake = makeFake(
    {
      ...tables(),
      user_progress: [
        { id: 1, user_id: "u1", current_streak_weeks: 0, current_streak_days: 7, last_workout_date: YESTERDAY },
        { id: 2, user_id: "u2", current_streak_weeks: 5, current_streak_days: 6, last_workout_date: YESTERDAY },
      ],
    },
    undefined,
    (table, op, col) => table === "user_progress" && op === "gte" && col === "current_streak_days",
  );
  const { deps, sent, scheduleCalls } = mkDeps(fake, undefined, async () => ({
    days: scheduleOf({}, ["u1", "u2"]),
    failed: false,
  }));
  await run(deps);
  assertEquals(scheduleCalls.map((c) => c.ids), [["u1"]]);
  assertEquals(sent.map((p) => p.userId), ["u1"]);
});

Deno.test("4a: the read reaches back 56 days at most", async () => {
  const fake = makeFake({
    ...tables(),
    user_progress: [
      { id: 1, user_id: "u1", current_streak_weeks: 2, current_streak_days: 9, last_workout_date: addDaysToKey(TODAY, -56) },
    ],
  });
  const { deps, scheduleCalls } = mkDeps(fake, undefined, async () => ({ days: new Map(), failed: false }));
  await run(deps);
  assertEquals(scheduleCalls, [{ ids: ["u1"], from: addDaysToKey(TODAY, -56), to: TODAY }]);
});

Deno.test("4a: a failed schedule read sends nobody and says so, whatever rows it holds", async () => {
  const fake = makeFake(tables());
  const { deps, sent, loaderCalls } = mkDeps(fake, undefined, async () => ({ days: scheduleOf(), failed: true }));
  const { status, body } = await run(deps);
  assertEquals(status, 200);
  assertEquals(sent.length, 0);
  assertEquals(body.schedule_read_failed, true);
  assertEquals(loaderCalls, [[]]);
});

Deno.test("4a: candidates read and zero rows -> schedule_rows_empty, nobody sent", async () => {
  const fake = makeFake(tables());
  const { deps, sent } = mkDeps(fake, undefined, async () => ({ days: new Map(), failed: false }));
  const { body } = await run(deps);
  assertEquals(sent.length, 0);
  assertEquals(body.schedule_rows_empty, true);
  assertEquals(body.rows_read, 0);
});

Deno.test("4a: dry_run sends nothing and writes no dedup row, and returns the counters", async () => {
  const fake = makeFake(tables());
  const { deps, sent } = mkDeps(fake);
  const { body } = await run(deps, JSON.stringify({ dry_run: true }));
  assertEquals(sent.length, 0);
  assertEquals(fake.writes.length, 0);
  assertEquals(body.dry_run, true);
  assertEquals(body.would_send, 2);
  assertEquals(body.fresh, 3);
});

for (const body of ["", "{}", "  ", JSON.stringify({ dry_run: false })]) {
  Deno.test(`4a: body ${JSON.stringify(body)} is a real run`, async () => {
    const fake = makeFake(tables());
    const { deps, sent } = mkDeps(fake);
    const { status, body: out } = await run(deps, body);
    assertEquals(status, 200);
    assertEquals(sent.length, 2);
    assertEquals(out.dry_run, undefined);
  });
}

// Hermes fold H-4: any other body is refused AFTER the cron row opens: 400, nothing read, nothing sent, row `failed`.
for (const [body, keys] of [
  ["not json", "<unparseable>"],
  [JSON.stringify({ dry_run: "true" }), "dry_run"],
  [JSON.stringify({ dry_run: 1 }), "dry_run"],
  [JSON.stringify({ dry_run: null }), "dry_run"],
  ["null", "<none>"],
  ["[]", "<none>"],
  ['"dry_run"', "<none>"],
  [JSON.stringify({ dryrun: true }), "dryrun"],
  [JSON.stringify({ dry_run: true, x: 1 }), "dry_run,x"],
] as const) {
  Deno.test(`H-4: body ${body} -> 400 bad_request, nothing read or sent, a failed cron row`, async () => {
    const fake = makeFake(tables());
    const { deps, sent, cronEnds, scheduleCalls } = mkDeps(fake);
    const { status, body: out } = await run(deps, body);
    assertEquals(status, 400);
    assertEquals(out.error, "bad_request");
    assertEquals(typeof out.request_id, "string");
    assertEquals(sent.length, 0);
    assertEquals(fake.queries.length, 0);
    assertEquals(scheduleCalls.length, 0);
    assertEquals(cronEnds, [{ status: "failed", errorSummary: `bad_request_body keys=${keys}` }]);
  });
}

// 4a B-pass seat C F2: the cron-log row each return path writes, observed through the `logCronEnd` seam (it replaced
// a source pin that a dropped marker on an early return passed).
Deno.test("4a: the cron log carries the run's markers on every return path", async () => {
  const cases: Array<[string, Record<string, any[]>, any, string | undefined, string | null, string]> = [
    // H-5: a failed whole read ends the row `failed` (it pages); a dry run stays `success`.
    ["failed read", tables(), async () => ({ days: scheduleOf(), failed: true }), undefined, "schedule_read_failed", "failed"],
    ["zero rows", tables(), async () => ({ days: new Map(), failed: false }), undefined, "schedule_rows_empty", "success"],
    ["dry run", tables(), undefined, JSON.stringify({ dry_run: true }), "dry_run", "success"],
    ["dry run, failed read", tables(), async () => ({ days: new Map(), failed: true }), JSON.stringify({ dry_run: true }),
      "dry_run; schedule_read_failed", "success"],
    ["a real run", tables(), undefined, undefined, null, "success"],
    ["no streak users, dry run", { ...tables(), user_progress: [] }, undefined, JSON.stringify({ dry_run: true }), "dry_run",
      "success"],
    ["everyone logged today, dry run", {
      ...tables(),
      workout_logs: [{ id: 1, user_id: "u1", date: TODAY }, { id: 2, user_id: "u2", date: TODAY }, {
        id: 3,
        user_id: "u3",
        date: TODAY,
      }],
    }, undefined, JSON.stringify({ dry_run: true }), "dry_run", "success"],
    ["no streak users, real run", { ...tables(), user_progress: [] }, undefined, undefined, null, "success"],
  ];
  for (const [name, t, sched, reqBody, summary, status] of cases) {
    const { deps, cronEnds } = mkDeps(makeFake(t), undefined, sched);
    const { body } = await quiet(() => run(deps, reqBody)).then((r) => r.out);
    assertEquals(cronEnds, [{ status, errorSummary: summary }], name);
    assertEquals(body.dry_run, reqBody === undefined ? undefined : true, `${name}: the response says dry_run`);
  }
});

// 4a B-pass seat C F3: no user readable -> nothing read and no zero-rows alarm (the alarm needs readable candidates).
Deno.test("4a: every at-risk user unreadable -> no read, no schedule_rows_empty", async () => {
  const fake = makeFake({
    ...tables(),
    user_progress: [
      { id: 1, user_id: "u1", current_streak_weeks: 2, current_streak_days: 9, last_workout_date: null },
      { id: 2, user_id: "u2", current_streak_weeks: 2, current_streak_days: 9, last_workout_date: addDaysToKey(TODAY, -60) },
    ],
  });
  const { deps, sent, scheduleCalls, cronEnds } = mkDeps(fake);
  const { body } = await run(deps);
  assertEquals(scheduleCalls.length, 0);
  assertEquals(sent.length, 0);
  assertEquals(body.schedule_rows_empty, undefined);
  assertEquals(cronEnds, [{ status: "success", errorSummary: null }]);
});

// 4a B-pass seat C F4: same-day dedup of the streak push.
Deno.test("4a: a streak_protection push already sent today (IST) is not repeated; another type is", async () => {
  const now = new Date().toISOString();
  const fake = makeFake({
    ...tables(),
    coach_memory: [
      { id: 1, user_id: "u1", last_proactive_type: "streak_protection", updated_at: now },
      { id: 2, user_id: "u2", last_proactive_type: "workout_window", updated_at: now },
    ],
  });
  const { deps, sent } = mkDeps(fake);
  await run(deps);
  assertEquals(sent.map((p) => p.userId), ["u2"]);
});

// B-pass delta D3: a throw inside the run is a sanitised 500 and a `failed` cron-log row.
Deno.test("4a: a throw inside the run -> 500 with a request_id, no detail, and a failed cron-log row", async () => {
  const fake = makeFake(tables());
  const { deps, sent, cronEnds } = mkDeps(fake, undefined, async () => {
    throw new Error("boom-sg");
  });
  const { status, body } = await run(deps);
  assertEquals(status, 500);
  assertEquals(body.error, "Internal server error");
  assertEquals(typeof body.request_id, "string");
  assertEquals(JSON.stringify(body).includes("boom-sg"), false);
  assertEquals(sent.length, 0);
  assertEquals(cronEnds, [{ status: "failed", errorSummary: "Error: boom-sg" }]);
});

// ════════════════════════════════════════════════════════════════════════════
// Hermes folds H-1 / H-2 / H-5 / H-6: the week row lags a day edit until the next plan push.
// ════════════════════════════════════════════════════════════════════════════

const TMPL = "0f1e2d3c-4b5a-6978-8a9b-0c1d2e3f4a5b";
const sw = (id: number, user_id: string, scheduled_date: string, status: string | null) => ({
  id,
  user_id,
  scheduled_date,
  status,
});

Deno.test("H-1: yesterday still `planned` in the week row + the user's own scheduled_workouts row `completed` -> sent", async () => {
  const fake = makeFake({
    ...tables(),
    scheduled_workouts: [sw(1, "u1", YESTERDAY, "completed"), sw(2, "u2", YESTERDAY, "skipped")],
  });
  const lag = { [YESTERDAY]: row("planned"), [TODAY]: row("planned") };
  const { deps, sent } = mkDeps(fake, undefined, only(lag));
  const { body } = await run(deps);
  assertEquals(sent.map((p) => p.userId), ["u1"], "u2's cloud row reads skipped: not overridden");
  assertEquals(body.fresh, 1);
});

Deno.test("H-1: no scheduled_workouts row for the last day -> the lagging week row is not fresh", async () => {
  const fake = makeFake(tables());
  const { deps, sent } = mkDeps(fake, undefined, only({ [YESTERDAY]: row("planned"), [TODAY]: row("planned") }));
  await run(deps);
  assertEquals(sent.length, 0);
});

Deno.test("H-1: the PAIR is matched: u1's completed row on u2's last date does not make u1 (or u2) fresh", async () => {
  const D2 = addDaysToKey(TODAY, -2);
  const t = tables();
  t.user_progress[1] = { ...t.user_progress[1], last_workout_date: D2 };
  const fake = makeFake({ ...t, scheduled_workouts: [sw(1, "u1", D2, "completed")] });
  const days = { [D2]: row("planned"), [YESTERDAY]: row("rest", "rest"), [TODAY]: row("planned") };
  const lag1 = { [YESTERDAY]: row("planned"), [TODAY]: row("planned") };
  const { deps, sent } = mkDeps(fake, undefined, async () => ({ days: scheduleOf({ u1: lag1, u2: days, u3: days }), failed: false }));
  await run(deps);
  assertEquals(sent.length, 0);
});

for (const [status, sends] of [["skipped", false], ["completed", false], ["rest", false], ["planned", true], [null, true]] as const) {
  Deno.test(`H-2b: today's scheduled_workouts status ${status} -> ${sends ? "sent" : "vetoed"}`, async () => {
    const fake = makeFake({ ...tables(), scheduled_workouts: [sw(1, "u1", TODAY, status)] });
    const { deps, sent } = mkDeps(fake);
    await run(deps);
    assertEquals(byUser(sent, "u1") !== undefined, sends);
    assert(byUser(sent, "u2") !== undefined, "u2 has no row: a missing row never vetoes");
  });
}

Deno.test("H-2b: a completed-early today (the strip draws it planned) is vetoed by the cloud `completed`: quieter, stated", async () => {
  const early = { ...row("completed"), completed_at: `${YESTERDAY}T07:00:00` };
  const fake = makeFake({ ...tables(), scheduled_workouts: [sw(1, "u1", TODAY, "completed")] });
  const { deps, sent } = mkDeps(fake, undefined, async () => ({
    days: scheduleOf({ u1: { [YESTERDAY]: row("completed"), [TODAY]: early } }),
    failed: false,
  }));
  const { body } = await run(deps);
  assertEquals(byUser(sent, "u1"), undefined);
  assertEquals(body.today_planned, 2);
});

for (const [name, templateId, deleted, sends] of [
  ["a deleted template", `tmpl_${TMPL}`, true, false],
  ["a live template", `tmpl_${TMPL}`, false, true],
  ["a legacy non-uuid key", "tmpl_1700000000000", true, true],
  ["another user's deleted template", `tmpl_${TMPL}`, "u2", true],
] as const) {
  Deno.test(`H-2a: today names ${name} -> ${sends ? "sent" : "not sent"}`, async () => {
    const owner = deleted === "u2" ? "u2" : "u1";
    const fake = makeFake({
      ...tables(),
      workout_templates: [{ id: TMPL, user_id: owner, deleted_at: deleted ? "2026-11-29T10:00:00Z" : null }],
    });
    const today = { ...row("planned", "custom_template"), template_id: templateId };
    const { deps, sent } = mkDeps(fake, undefined, async () => ({
      days: scheduleOf({ u1: { [YESTERDAY]: row("completed"), [TODAY]: today } }),
      failed: false,
    }));
    await run(deps);
    assertEquals(byUser(sent, "u1") !== undefined, sends);
  });
}

Deno.test("H-5: the veto read failing for every user -> nobody sent, a failed cron row, the count in the response", async () => {
  const fake = makeFake(tables(), (q) => q.table === "scheduled_workouts");
  const { deps, sent, cronEnds } = mkDeps(fake);
  const { status, body } = await run(deps);
  assertEquals(status, 200);
  assertEquals(sent.length, 0);
  assertEquals(body.veto_read_failed, 3);
  assertEquals(cronEnds, [{ status: "failed", errorSummary: "veto_read_failed users=3" }]);
});

Deno.test("H-5: the deleted-template read failing fails those users too (read only when a day names a template)", async () => {
  const fake = makeFake(tables(), (q) => q.table === "workout_templates");
  const tday = { ...row("planned", "custom_template"), template_id: `tmpl_${TMPL}` };
  const { deps, sent, cronEnds } = mkDeps(fake, undefined, only({ [YESTERDAY]: row("completed"), [TODAY]: tday }));
  await run(deps);
  assertEquals(sent.length, 0);
  assertEquals(cronEnds[0].status, "failed");
  // No day names a template: no template read, so its failure cannot touch the run.
  const plain = mkDeps(makeFake(tables(), (q) => q.table === "workout_templates"));
  await run(plain.deps);
  assertEquals(plain.sent.length, 2);
});

Deno.test("H-5 / H-6: one failed 100-user chunk skips only its users and the run stays `success`; chunks follow last_workout_date", async () => {
  const n = 150;
  const ids = Array.from({ length: n }, (_, i) => `v${String(i).padStart(3, "0")}`);
  // Lasts run from 30 days back (v149) to yesterday (v000): sorted ascending, v149..v050 form chunk 1, v049..v000 chunk 2.
  const lastOf = (i: number) => addDaysToKey(TODAY, -1 - Math.floor(i / 5));
  const t = {
    ...tables(),
    user_progress: ids.map((u, i) => ({ id: i + 1, user_id: u, current_streak_weeks: 2, current_streak_days: 9, last_workout_date: lastOf(i) })),
    user_preferences: [] as any[],
  };
  const failing = new Set(ids.slice(0, 50)); // the later chunk
  const fake = makeFake(t, (q) =>
    q.table === "scheduled_workouts" &&
    q.filters.some(([op, col, val]) => op === "in" && col === "user_id" && (val as string[]).some((u) => failing.has(u)))
  );
  const days = new Map<string, Map<string, ScheduleDayRow>>();
  ids.forEach((u, i) => {
    const m = new Map<string, ScheduleDayRow>([[lastOf(i), row("completed")], [TODAY, row("planned")]]);
    for (let d = addDaysToKey(lastOf(i), 1); d < TODAY; d = addDaysToKey(d, 1)) m.set(d, row("rest", "rest"));
    days.set(u, m);
  });
  const { deps, sent, cronEnds, scheduleCalls } = mkDeps(fake, undefined, async () => ({ days, failed: false }));
  const { body } = await run(deps);
  assertEquals(scheduleCalls.length, 2);
  assertEquals(scheduleCalls[0].from, lastOf(149));
  assertEquals(scheduleCalls[0].ids.length, 100);
  assertEquals(scheduleCalls[1].from, lastOf(49), "the second chunk reads from its own earliest date");
  assertEquals(new Set(scheduleCalls[1].ids), new Set(ids.slice(0, 50)));
  assertEquals(sent.length, 100);
  assertEquals(sent.some((p) => failing.has(p.userId)), false);
  assertEquals(body.veto_read_failed, 50);
  assertEquals(cronEnds, [{ status: "success", errorSummary: "veto_read_failed users=50" }]);
});

// OI-638 unit 2: the near-goal family is never picked for a user whose target already counts as reached by the
// app's one rule (`_shared/target_reached.ts`).
const NEAR_TITLE = "Almost at your goal weight!";
const STD_TITLE = "Don't break your streak!";
const nearInput = (weight: number, targetWeight: number, goal?: unknown) => ({
  streakDays: 12, weight, targetWeight, ...(goal === undefined ? {} : { goal }),
});

Deno.test("pickStreakMessage near goal: a Cut past or within 0.5 kg of its target is the standard family; short of it, near goal", () => {
  for (const [w, near] of [[77, false], [76.1, false], [78, false], [78.5, false], [78.6, true], [79, true]] as const) {
    assertEquals(pickStreakMessage(nearInput(w, 78, "lose_fat")).title, near ? NEAR_TITLE : STD_TITLE, `Cut at ${w}`);
  }
});

Deno.test("pickStreakMessage near goal: a Build mirrored", () => {
  for (const [w, near] of [[76, false], [75, false], [74.5, false], [74.4, true], [74, true]] as const) {
    assertEquals(pickStreakMessage(nearInput(w, 75, "build_muscle")).title, near ? NEAR_TITLE : STD_TITLE, `Build at ${w}`);
  }
});

Deno.test("pickStreakMessage near goal: no goal, Maintain or a legacy key: standard only within 0.5 kg on either side", () => {
  for (const goal of [undefined, "", "general_fitness", "strength", null, 7]) {
    for (const [w, near] of [[78.4, false], [77.6, false], [78.5, false], [77.5, false], [78.6, true], [77.4, true], [79, true]] as const) {
      assertEquals(pickStreakMessage(nearInput(w, 78, goal)).title, near ? NEAR_TITLE : STD_TITLE, `goal ${String(goal)} at ${w}`);
    }
  }
});

Deno.test("selectStreakMessage: a reached user on a partial day keeps the standard title with the partial line", () => {
  const sel = selectStreakMessage({ ...nearInput(77, 78, "lose_fat"), partialDay: pdInfo({ left: 2 }) });
  assertEquals(sel.title, STD_TITLE);
});

Deno.test("handler: the goal of the user's snapshot row reaches the message (a Cut past its target: standard; 1 kg short: near goal)", async () => {
  const titleFor = async (weight: number, snapshotJson?: Record<string, unknown>) => {
    const t = tables();
    t.user_daily_snapshots.push({
      id: 1, user_id: "u2", snapshot_date: YESTERDAY,
      snapshot_json: snapshotJson ?? { current_weight_kg: weight, target_weight_kg: 78, profile: { primary_goal: "lose_fat" } },
    });
    const { deps, sent } = mkDeps(makeFake(t));
    await run(deps);
    return byUser(sent, "u2").title as string;
  };
  assertEquals(await titleFor(77), STD_TITLE);
  assertEquals(await titleFor(79), NEAR_TITLE);
  // The goal only at the top level is no goal: 1 kg away on the no-direction arm, near goal.
  assertEquals(await titleFor(77, { current_weight_kg: 77, target_weight_kg: 78, primary_goal: "lose_fat" }), NEAR_TITLE);
  // A snapshot with no goal at all stays no goal: 0.9 kg ABOVE the target is near on the no-direction arm, and would
  // be reached (standard) if the handler defaulted the goal to a Build; 0.9 kg BELOW it likewise for a Cut default.
  assertEquals(await titleFor(78.9, { current_weight_kg: 78.9, target_weight_kg: 78 }), NEAR_TITLE);
  assertEquals(await titleFor(77.1, { current_weight_kg: 77.1, target_weight_kg: 78 }), NEAR_TITLE);
  assertEquals(await titleFor(78.9, { current_weight_kg: 78.9, target_weight_kg: 78, profile: {} }), NEAR_TITLE);
});
