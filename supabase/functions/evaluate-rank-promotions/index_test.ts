// evaluate-rank-promotions: the nightly rank job counts DISTINCT completed days
// (coach workout parity 2, OI-492). Behavioural, through the exported
// handler(req, fakeDeps); importing index.ts starts no server (serve() sits
// under import.meta.main).
// deno-lint-ignore-file no-explicit-any
import { assert, assertEquals, assertStringIncludes } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.39.3";
import { handler, realDeps } from "./index.ts";
import { addDaysToKey } from "../_shared/schedule_rows.ts";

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
  rpcFail: (name: string, args: Record<string, unknown>) => boolean = () => false,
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
  // OI-538 4b-i: the week-row reads. `tables.__week_rows` holds {user_id, day, type, status, completed_at}; bounds are
  // the first / last listed day per user. `failRpc(name, args)` injects an error.
  const rpcCalls: Array<{ name: string; args: Record<string, unknown> }> = [];
  (client as any).rpc = (name: string, args: Record<string, unknown>) => {
    rpcCalls.push({ name, args });
    const ids = args.p_user_ids as string[];
    const rows = (tables.__week_rows ?? []).filter((r) => ids.includes(r.user_id));
    let p: Promise<unknown>;
    if (rpcFail(name, args)) {
      p = Promise.resolve({ data: null, error: { code: "X" } });
    } else if (name === "schedule_day_rows") {
      const data = (args.p_offset as number) > 0 ? [] : rows
        .filter((r) => r.day >= (args.p_from as string) && r.day <= (args.p_to as string))
        .map((r) => ({ reason: null, workout_name: null, template_id: null, completed_at: null, ...r }));
      p = Promise.resolve({ data, error: null });
    } else if (name === "schedule_day_bounds") {
      const data = ids.filter((u) => rows.some((r) => r.user_id === u)).map((u) => {
        const days = rows.filter((r) => r.user_id === u).map((r) => r.day).sort();
        return { user_id: u, first_day: days[0], last_day: days.at(-1), skipped_weeks: 0, manifest_skipped: false };
      });
      p = Promise.resolve({ data, error: null });
    } else {
      throw new Error(`unexpected rpc ${name}`);
    }
    return Object.assign(p, { limit: () => p });
  };
  return { sb: client, queries, writes, rpcCalls };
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

// ── S0: the deps seam, default path ─────────────────────────────────────────

Deno.test("S0: realDeps().createClient is the imported original (M51)", () => {
  assert(realDeps().createClient === createClient);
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

// ── behavioural: distinct total, per-user failure isolation ────────────────

// OI-538 4b-i: every gate test runs on a 2031 clock (the deps seam), so a calendar day never rots the data.
const TODAY = "2031-06-15";
const NOW = new Date("2031-06-15T12:00:00Z");

/** One completed week row per user on the day before TODAY: the stored streak is current (4a `streakIsCurrent`). */
function tables(workoutLogs: any[]) {
  const ids = ["A", "B", "C"];
  return {
    users: ids.map((id) => ({ id, created_at: "2031-05-01T00:00:00+00:00" })),
    // a live 8-day streak + 3 weeks of service = SD1 (streak >= 7, weeks >= 1)
    user_progress: ids.map((id, i) => ({
      id: i + 1,
      user_id: id,
      current_streak_days: 8,
      deployments_complete: 0,
      last_workout_date: "2031-06-14" as string | null,
    })),
    rank_promotions: [] as any[],
    user_profile: ids.map((id, i) => ({
      id: i + 1,
      user_id: id,
      current_rank_code: null,
      onboarding_completed_at: "2031-05-20T10:00:00+00:00" as string | null,
    })),
    workout_logs: workoutLogs,
    ai_coach_interactions: [] as any[],
    scheduled_workouts: [] as any[],
    __week_rows: ids.map((id) => ({ user_id: id, day: "2031-06-14", type: "workout", status: "completed" })) as any[],
  };
}

async function run(fake: ReturnType<typeof makeFake>, body?: unknown, clock?: { today: string; now: Date }) {
  const ends: Array<{ status: string; opts: any }> = [];
  return await withFetchStub((urls) =>
    withCronSecret(async () => {
      const req = body === undefined
        ? authedPost()
        : new Request("https://example.test/fn", {
          method: "POST",
          headers: { Authorization: `Bearer ${TEST_CRON_SECRET}` },
          body: JSON.stringify(body),
        });
      const { out, errors, logs } = await quiet(() =>
        handler(req, {
          createClient: (() => fake.sb) as any,
          todayIST: () => clock?.today ?? TODAY,
          now: () => clock?.now ?? NOW,
          retryDelayMs: 0,
          logCronEnd: (async (_id: unknown, status: string, opts: any) => {
            ends.push({ status, opts });
          }) as any,
        })
      );
      const json = await out.json();
      assertNoStrayRequests(urls);
      return { status: out.status, body: json, errors, logs, ends };
    })
  );
}

const promotionUpserts = (fake: ReturnType<typeof makeFake>) =>
  fake.writes.filter((w) => w.table === "rank_promotions" && w.op === "upsert");
const upsertUser = (w: any) => w.payload[0].user_id;

// OI-605 (rule 25): the promotion row and the ceremony state the STORED workout count (`user_progress.
// total_workouts_done`, the number the app shows), never a recount of `workout_logs` dates. These replace the
// tests of the removed per-user read (M24 distinct total, the NULL-date row, M35 one user's read throwing, M56a a
// truncated read): with no per-user read there is no per-user read failure left to isolate.
const withStoredTotal = (t: ReturnType<typeof tables>, user: string, stored: unknown) => {
  // deno-lint-ignore no-explicit-any
  (t.user_progress.find((p) => p.user_id === user) as any).total_workouts_done = stored;
  return t;
};

Deno.test("OI-605: trigger_metadata.total_workouts is the stored count, whatever the log dates say", async () => {
  // user A: 5 log rows on 3 distinct dates, but the stored count (what the app shows) is 7.
  const t = withStoredTotal(tables([
    { id: 1, user_id: "A", date: "2026-10-01" },
    { id: 2, user_id: "A", date: "2026-10-01" },
    { id: 3, user_id: "A", date: "2026-10-02" },
    { id: 4, user_id: "A", date: "2026-10-02" },
    { id: 5, user_id: "A", date: "2026-10-03" },
  ]), "A", 7);
  const fake = makeFake(t);
  const { status } = await run(fake);
  assertEquals(status, 200);
  const a = promotionUpserts(fake).find((w) => upsertUser(w) === "A")!;
  assert(a, "A is promoted");
  for (const row of a.payload) assertEquals(row.trigger_metadata.total_workouts, 7);
  // the ceremony text states the same number
  const said = ceremonies(fake, "A");
  assertEquals(said.length, 1);
  assert(JSON.stringify(said[0].payload).includes("7 sessions"), JSON.stringify(said[0].payload));
});

Deno.test("OI-605: a user with no stored count states 0 (as the app shows), and a fraction is truncated", async () => {
  const t = withStoredTotal(tables([{ id: 1, user_id: "A", date: "2026-10-01" }]), "B", 12.9);
  const fake = makeFake(t);
  await run(fake);
  const of = (u: string) => promotionUpserts(fake).find((w) => upsertUser(w) === u)!.payload[0].trigger_metadata.total_workouts;
  assertEquals(of("A"), 0);
  assertEquals(of("B"), 12);
});

Deno.test("OI-605: the job never reads workout_logs; a workout_logs failure cannot skip a user", async () => {
  const fake = makeFake(
    tables([{ id: 1, user_id: "A", date: "2026-10-01" }]),
    (q) => q.table === "workout_logs",
  );
  const { status, body, errors } = await run(fake);
  assertEquals(status, 200);
  assertEquals(body.status, "success");
  assertEquals(promotionUpserts(fake).map(upsertUser).sort(), ["A", "B", "C"]);
  assertEquals(fake.queries.filter((q) => q.table === "workout_logs").length, 0);
  // B-pass F1: the fake ignores column lists, so nothing above fails when the batch select drops the column (every
  // row and ceremony would then state 0). Every user_progress read must ask for it.
  const progressReads = fake.queries.filter((q) => q.table === "user_progress");
  assert(progressReads.length > 0, "the job reads user_progress");
  for (const q of progressReads) {
    assert(q.select.split(",").map((c) => c.trim()).includes("total_workouts_done"), `select: ${q.select}`);
  }
  assertEquals(errors.filter((e) => e.includes("totalWorkouts")).length, 0);
  const src = await Deno.readTextFile(new URL("./index.ts", import.meta.url));
  assertEquals(src.includes("countDistinctDates"), false);
  assertEquals(src.includes('.from("workout_logs")'), false);
});

Deno.test("rank job: no head-count of workout_logs rows remains (presence-only: guards the retired API shape)", async () => {
  const src = await Deno.readTextFile(new URL("./index.ts", import.meta.url));
  assertEquals(src.includes("head: true"), false);
});

// ── 8b1f3d: the floor rung is history, never a ceremony ─────────────────────

const ceremonies = (fake: ReturnType<typeof makeFake>, user: string) =>
  fake.writes.filter((w) =>
    w.table === "ai_coach_interactions" && w.op === "insert" &&
    w.payload.user_id === user && w.payload.channel === "promotion_ceremony"
  );

Deno.test("8b1f3d: a new user qualifying only the floor gets the SD2 row and NO ceremony", async () => {
  const t = tables([]);
  // streak 0 fails SD1's streak gate, so the winner is the floor rung.
  for (const p of t.user_progress) p.current_streak_days = 0;
  const fake = makeFake(t);
  const { status } = await run(fake);
  assertEquals(status, 200);
  const a = promotionUpserts(fake).find((w) => upsertUser(w) === "A")!;
  assert(a, "A gets its floor row (history)");
  assertEquals(a.payload.map((r: any) => r.rank_code), ["SD2"]);
  assertEquals(ceremonies(fake, "A").length, 0);
});

Deno.test("8b1f3d mirror: a new user qualifying SD1 gets SD2 + SD1 rows and ONE ceremony, SD2 -> SD1", async () => {
  const fake = makeFake(tables([]));
  await run(fake);
  const a = promotionUpserts(fake).find((w) => upsertUser(w) === "A")!;
  assertEquals(a.payload.map((r: any) => r.rank_code), ["SD2", "SD1"]);
  const c = ceremonies(fake, "A");
  assertEquals(c.length, 1);
  // From the floor (address "Recruit") to SD1: the fallback previous rank is
  // the floor rung, not a hard-coded or wrong code.
  assert(
    c[0].payload.ai_response.startsWith("Recruit, "),
    c[0].payload.ai_response,
  );
  assertStringIncludes(c[0].payload.ai_response, "Promotion: Seaman 1st Class.");
});

Deno.test("8b1f3d mirror: a user already holding SD2 who qualifies SD1 gets one ceremony", async () => {
  const t = tables([]);
  t.rank_promotions = [{ user_id: "A", rank_code: "SD2" }];
  const fake = makeFake(t);
  await run(fake);
  const a = promotionUpserts(fake).find((w) => upsertUser(w) === "A")!;
  assertEquals(a.payload.map((r: any) => r.rank_code), ["SD1"]);
  assertEquals(ceremonies(fake, "A").length, 1);
});

// ── OI-538 Landing 4b-i: the gates read what the app reads ────────────────

const codesFor = (fake: ReturnType<typeof makeFake>, user: string) =>
  (promotionUpserts(fake).find((w) => upsertUser(w) === user)?.payload ?? []).map((r: any) => r.rank_code);

/** One user "A" with a profile, progress and week rows; the rest of `tables()` emptied. */
function oneUser(over: {
  streak?: number;
  last?: string | null;
  deployments?: number;
  stamp?: string | null;
  createdAt?: string;
  weekRows?: any[];
  scheduled?: any[];
  existing?: string[];
}) {
  const t = tables([]);
  t.users = [{ id: "A", created_at: over.createdAt ?? "2031-05-01T00:00:00+00:00" }];
  t.user_progress = [{
    id: 1,
    user_id: "A",
    current_streak_days: over.streak ?? 8,
    deployments_complete: over.deployments ?? 0,
    last_workout_date: over.last === undefined ? "2031-06-14" : over.last,
  }];
  t.user_profile = [{
    id: 1,
    user_id: "A",
    current_rank_code: null,
    onboarding_completed_at: over.stamp === undefined ? "2031-05-20T10:00:00+00:00" : over.stamp,
  }];
  t.__week_rows = over.weekRows ?? [{ user_id: "A", day: "2031-06-14", type: "workout", status: "completed" }];
  t.scheduled_workouts = over.scheduled ?? [];
  t.rank_promotions = (over.existing ?? []).map((c) => ({ user_id: "A", rank_code: c }));
  return t;
}

Deno.test("R8: an idle user with a cached 30 and a missed planned day is NOT promoted (the walk broke the chain)", async () => {
  const fake = makeFake(oneUser({
    streak: 30,
    deployments: 2,
    stamp: "2031-03-01T00:00:00Z", // 15 weeks: PO's 12 met if the streak counted
    last: "2031-06-10",
    weekRows: [
      { user_id: "A", day: "2031-06-10", type: "workout", status: "completed" },
      { user_id: "A", day: "2031-06-12", type: "workout", status: "planned" }, // missed
    ],
  }));
  const { body } = await run(fake);
  assertEquals(codesFor(fake, "A"), ["SD2"]);
  assertEquals(body.streak_fresh, 0);
});

Deno.test("R8 mirror: the same user whose days after the last workout are rest days IS promoted to PO", async () => {
  const fake = makeFake(oneUser({
    streak: 30,
    deployments: 2,
    stamp: "2031-03-01T00:00:00Z",
    last: "2031-06-10",
    weekRows: [
      { user_id: "A", day: "2031-06-10", type: "workout", status: "completed" },
      { user_id: "A", day: "2031-06-11", type: "rest", status: "planned" },
      { user_id: "A", day: "2031-06-12", type: "rest", status: "planned" },
      { user_id: "A", day: "2031-06-13", type: "rest", status: "planned" },
      { user_id: "A", day: "2031-06-14", type: "rest", status: "planned" },
    ],
  }));
  await run(fake);
  assertEquals(codesFor(fake, "A"), ["SD2", "SD1", "LS", "PO"]);
});

Deno.test("R5-S1: a last day the week row still reads planned is completed when the cloud row says so", async () => {
  const lagging = { weekRows: [{ user_id: "A", day: "2031-06-14", type: "workout", status: "planned" }] };
  const withCloud = makeFake(oneUser({
    ...lagging,
    scheduled: [{ id: 1, user_id: "A", scheduled_date: "2031-06-14", status: "completed" }],
  }));
  await run(withCloud);
  assertEquals(codesFor(withCloud, "A"), ["SD2", "SD1"]);
  // the veto read asked only the last day
  const veto = withCloud.queries.find((q) => q.table === "scheduled_workouts")!;
  assertEquals(veto.filters.find((f) => f[1] === "scheduled_date")![2], ["2031-06-14"]);

  const noCloud = makeFake(oneUser(lagging));
  await run(noCloud);
  assertEquals(codesFor(noCloud, "A"), ["SD2"]);
});

Deno.test("R6-S1: a last day the week row reads completed asks no cloud status", async () => {
  const fake = makeFake(oneUser({}));
  await run(fake);
  assertEquals(fake.queries.filter((q) => q.table === "scheduled_workouts").length, 0);
});

Deno.test("a failed veto read fails the streak gate closed; every asked user failed = the cron row ends failed", async () => {
  const fake = makeFake(
    oneUser({ weekRows: [{ user_id: "A", day: "2031-06-14", type: "workout", status: "planned" }] }),
    (q) => q.table === "scheduled_workouts",
  );
  const { body, ends } = await run(fake);
  assertEquals(codesFor(fake, "A"), ["SD2"]);
  assertEquals(body.veto_read_failed, 1);
  assertEquals(ends.at(-1)!.status, "failed");
  assertStringIncludes(ends.at(-1)!.opts.errorSummary, "veto_read_failed users=1");
});

Deno.test("a failed schedule read gives nobody a streak and ends the cron row failed; a dry run stays success", async () => {
  const fail = (name: string) => name === "schedule_day_rows";
  const fake = makeFake(tables([]), () => false, fail);
  const { body, ends } = await run(fake);
  assertEquals(promotionUpserts(fake).map((w) => w.payload.map((r: any) => r.rank_code)), [["SD2"], ["SD2"], ["SD2"]]);
  assertEquals(body.schedule_read_failed, true);
  assertEquals(ends.at(-1)!.status, "failed");

  const dry = makeFake(tables([]), () => false, fail);
  const d = await run(dry, { dry_run: true });
  assertEquals(d.ends.at(-1)!.status, "success");
});

Deno.test("dry_run: the same data promotes without it and writes nothing with it", async () => {
  const live = makeFake(tables([]));
  await run(live);
  assert(promotionUpserts(live).length === 3);

  const dry = makeFake(tables([]));
  const { status, body, ends } = await run(dry, { dry_run: true });
  assertEquals(status, 200);
  assertEquals(dry.writes.filter((w) => ["rank_promotions", "ai_coach_interactions", "user_profile"].includes(w.table)), []);
  assertEquals(body.dry_run, true);
  // The floor rung SD2 is history, never announced, so it is not a would-be promotion (B-pass seat A F5).
  assertEquals(body.would_promote_users, 3);
  assertEquals(body.would_promote_by_rank, { SD1: 3 });
  assertStringIncludes(ends.at(-1)!.opts.errorSummary, "dry_run");
});

Deno.test("a body other than {} / {dry_run} is refused with 400 and a failed row", async () => {
  const fake = makeFake(tables([]));
  const { status, ends } = await run(fake, { dry_run: "yes" });
  assertEquals(status, 400);
  assertEquals(ends.at(-1)!.status, "failed");
  assertEquals(fake.writes, []);
});

Deno.test("decision 2: weeks from the onboarding stamp, not created_at", async () => {
  // created_at 6 weeks back, stamp 6 days back: 0 weeks of service, SD1 needs 1.
  const fake = makeFake(oneUser({ stamp: "2031-06-09T12:00:00Z", createdAt: "2031-05-01T00:00:00+00:00" }));
  await run(fake);
  assertEquals(codesFor(fake, "A"), ["SD2"]);
  // 7 days back: 1 week, SD1.
  const seven = makeFake(oneUser({ stamp: "2031-06-08T12:00:00Z" }));
  await run(seven);
  assertEquals(codesFor(seven, "A"), ["SD2", "SD1"]);
});

Deno.test("decision 2: a stamp present but unreadable is not eligible; an absent stamp falls back to created_at", async () => {
  const bad = makeFake(oneUser({ stamp: "not-a-date" }));
  const { body } = await run(bad);
  assertEquals(codesFor(bad, "A"), ["SD2"]);
  assertEquals(body.weeks_unreadable, 1);
  const absent = makeFake(oneUser({ stamp: null }));
  await run(absent);
  assertEquals(codesFor(absent, "A"), ["SD2", "SD1"]);
});

/** A user at CPO's gates whose next rung is MCPO: 52+ weeks, 3 deployments, streak 50 kept fresh by rest days, and
 *  12 weeks of completed rows before `last` (rate 1). */
function mcpoCandidate(last: string, today: string) {
  const rows: any[] = [];
  for (let d = addDaysToKey(today, -90); d < today; d = addDaysToKey(d, 1)) {
    rows.push({ user_id: "A", day: d, type: d <= last ? "workout" : "rest", status: d <= last ? "completed" : "planned" });
  }
  return oneUser({
    streak: 50,
    deployments: 3,
    stamp: "2030-01-01T00:00:00Z",
    last,
    weekRows: rows,
    existing: ["SD2", "SD1", "LS", "PO", "CPO"],
  });
}

Deno.test("ruling (e): the gap is whole IST days; at 18:45 UTC a 15-IST-day gap blocks MCPO (a UTC floor said 14)", async () => {
  const clock = { today: "2031-06-16", now: new Date("2031-06-15T18:45:00Z") }; // 00:15 IST on 06-16
  const blocked = makeFake(mcpoCandidate("2031-06-01", clock.today));
  await run(blocked, undefined, clock);
  assertEquals(codesFor(blocked, "A"), []);
  // the walk stopped at the gap: no completion read was needed
  assertEquals(blocked.rpcCalls.filter((c) => c.name === "schedule_day_bounds").length, 0);

  const passes = makeFake(mcpoCandidate("2031-06-02", clock.today));
  await run(passes, undefined, clock);
  assertEquals(codesFor(passes, "A"), ["MCPO"]);
  // exactly one completion read (MCPO's 12-week window); SubLt stops at its weeks gate before reading
  const bounds = passes.rpcCalls.filter((c) => c.name === "schedule_day_bounds");
  assertEquals(bounds.length, 1);
});

Deno.test("a failed completion read fails the gate closed (-1); every asked user failed = failed row", async () => {
  const clock = { today: "2031-06-16", now: new Date("2031-06-15T18:45:00Z") };
  const fake = makeFake(mcpoCandidate("2031-06-02", clock.today), () => false, (name) => name === "schedule_day_bounds");
  const { body, ends } = await run(fake, undefined, clock);
  assertEquals(codesFor(fake, "A"), []);
  assertEquals(body.completion_read_failed, 1);
  assertEquals(ends.at(-1)!.status, "failed");
  assertStringIncludes(ends.at(-1)!.opts.errorSummary, "completion_read_failed=1");
});

Deno.test("R6-S2: a user stopped at a streak rung makes no completion read and no schedule read reaching back past 56 days", async () => {
  const fake = makeFake(tables([]));
  await run(fake);
  assertEquals(fake.rpcCalls.filter((c) => c.name === "schedule_day_bounds").length, 0);
  const floor = "2031-04-20"; // TODAY - 56
  for (const c of fake.rpcCalls.filter((c) => c.name === "schedule_day_rows")) {
    assert((c.args.p_from as string) >= floor, String(c.args.p_from));
  }
});

Deno.test("dry_run: a new user who earns only the floor rung is not a would-be promotion", async () => {
  const fake = makeFake(oneUser({ stamp: "2031-06-14T10:00:00Z" })); // 0 weeks: SD2 only
  const { body } = await run(fake, { dry_run: true });
  assertEquals(body.would_promote_users, 0);
  assertEquals(body.would_promote_by_rank, {});
  const live = makeFake(oneUser({ stamp: "2031-06-14T10:00:00Z" }));
  await run(live);
  assertEquals(codesFor(live, "A"), ["SD2"]);
});

Deno.test("a last workout day past the 56-day clamp is not asked and never widens a chunk's read (B-pass seat A F3)", async () => {
  const t = oneUser({ last: "2031-04-19" }); // TODAY - 57
  t.users.push({ id: "B", created_at: "2031-05-01T00:00:00+00:00" });
  t.user_progress.push({ id: 2, user_id: "B", current_streak_days: 8, deployments_complete: 0, last_workout_date: "2031-06-14" });
  t.user_profile.push({ id: 2, user_id: "B", current_rank_code: null, onboarding_completed_at: "2031-05-20T10:00:00+00:00" });
  t.__week_rows.push({ user_id: "B", day: "2031-06-14", type: "workout", status: "completed" });
  const fake = makeFake(t);
  const { body } = await run(fake);
  const reads = fake.rpcCalls.filter((c) => c.name === "schedule_day_rows");
  assert(reads.length > 0);
  for (const c of reads) {
    assertEquals(c.args.p_from, "2031-06-14", JSON.stringify(c.args));
    assert(!(c.args.p_user_ids as string[]).includes("A"), JSON.stringify(c.args));
  }
  assertEquals(body.streak_read, 1);
  assertEquals(codesFor(fake, "A"), ["SD2"]);
  assertEquals(codesFor(fake, "B"), ["SD2", "SD1"]);
});

Deno.test("a streak below the smallest gate (7) is not read at all", async () => {
  const fake = makeFake(oneUser({ streak: 6 }));
  await run(fake);
  assertEquals(fake.rpcCalls.length, 0);
  assertEquals(codesFor(fake, "A"), ["SD2"]);
});

Deno.test("freshStreaks: a NaN or undefined streak is never asked (B-pass 4b-ii-b seat A F3)", async () => {
  const { freshStreaks } = await import("./index.ts");
  const fake = makeFake({});
  const today = "2031-06-14";
  const r = await freshStreaks(fake.sb, [
    { userId: "a", streak: NaN, lastWorkoutDate: today },
    { userId: "b", streak: undefined as unknown as number, lastWorkoutDate: today },
  ], today, 1);
  assertEquals(r.asked, 0);
  assertEquals(fake.rpcCalls.length, 0);
});
