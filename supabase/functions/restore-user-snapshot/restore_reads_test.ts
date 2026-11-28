// Behavioural tests for restore-user-snapshot/restore_reads.ts (OI-348 B10, diagnose a0d5f7).
//
// Parity is checked against a GOLDEN, not against the new code itself:
// testdata/restore_bundle.golden.json was recorded ONCE by running the e28cdab8 serial assembly
// (the body of that commit's index.ts, verbatim, in a throwaway harness) against the same fake DB
// (fake_restore_db.ts). The new assembly must produce the same bundle, byte for byte, at limit 1
// and limit 3, and issue the same request chains (an order-independent multiset per table; the
// `gt("expires_at", now)` argument is a placeholder). The golden proves only what the fake can see:
// no embeds resolved, no RLS.
//
// Run: deno test --no-check --allow-all --node-modules-dir=none supabase/functions/restore-user-snapshot/

import {
  assert,
  assertEquals,
  assertRejects,
  assertStringIncludes,
} from "https://deno.land/std@0.224.0/assert/mod.ts";
import { canonicalCalls, makeFakeDb, ME, OTHER, restoreDataset, type Row } from "./fake_restore_db.ts";
import {
  createPageBudget,
  EXTRA_PAGED_READS,
  PAGED_READ_NAMES,
  readPaged,
  TOTAL_PAGE_BUDGET,
  WEEK_ROWS_TABLE,
} from "./paged_reads.ts";
import {
  assembleTables,
  DEFAULT_READ_CONCURRENCY,
  DERIVED_PLAN_READ,
  deriveWorkoutPlan,
  MAX_FLAGS_BODY_CHARS,
  parseReadConcurrency,
  parseRestoreFlags,
  READS,
  readFlagsBody,
  runLimited,
  timingLogLine,
  WEEK_ROW_READS,
} from "./restore_reads.ts";

const golden = JSON.parse(
  await Deno.readTextFile(new URL("./testdata/restore_bundle.golden.json", import.meta.url)),
) as { tables: Record<string, unknown>; calls: Record<string, string[]> };

const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms));

// Latencies that make reads finish OUT of input order (later tables faster).
function skewedLatency(): Record<string, number> {
  const tables = [
    "user_profile", "users", "user_progress", "user_preferences", "workout_templates",
    ...PAGED_READ_NAMES, "streaks", "user_saved_meals", "ai_coach_interactions", "coach_memory",
    "notifications_inbox", "saved_diet_plans", "rank_promotions", "referral_codes",
    "referral_redemptions",
  ];
  return Object.fromEntries(tables.map((t, i) => [t, ((tables.length - i) * 7) % 23]));
}

async function assemble(limit: number, o: { latency?: Record<string, number>; failTable?: string } = {}) {
  const db = makeFakeDb(restoreDataset(), o);
  const lines: string[] = [];
  const out = await assembleTables(db, ME, createPageBudget(), limit, {
    authMs: 12.4,
    requestId: "req1",
    log: (l) => lines.push(l),
  });
  return { ...out, db, lines };
}

// ── parity with the e28cdab8 serial code ─────────────────────────────────────────────────────

for (const limit of [1, 3]) {
  Deno.test(`limit=${limit}: the bundle equals the golden recorded from the serial code, byte for byte`, async () => {
    const { tables } = await assemble(limit, { latency: skewedLatency() });
    assertEquals(JSON.stringify(tables), JSON.stringify(golden.tables));
  });

  Deno.test(`limit=${limit}: every request chain equals the golden's (per table, order-independent)`, async () => {
    const { db } = await assemble(limit, { latency: skewedLatency() });
    assertEquals(canonicalCalls(db.calls), golden.calls);
  });
}

// OI-530 Landing B appended two week-row reads at the END; without the request flag they are not in the bundle.
const BUNDLE_READS = READS.filter(([n]) => !WEEK_ROW_READS.has(n));

Deno.test("READS: 31 unique names; the first 29 (the flag-off bundle) in the golden's key order, the week-row reads last", () => {
  const names = READS.map(([n]) => n);
  assertEquals(names.length, 31);
  assertEquals(new Set(names).size, 31);
  assertEquals(names.slice(0, 29), Object.keys(golden.tables));
  assertEquals(names.slice(29), [WEEK_ROWS_TABLE, "user_workout_plan"]);
  assertEquals([...WEEK_ROW_READS].sort(), [WEEK_ROWS_TABLE, "user_workout_plan"].sort());
});

Deno.test("READS kinds: every paged name is a paged read, and only those", () => {
  const paged = READS.filter(([, k]) => k === "paged").map(([n]) => n);
  assertEquals(paged.sort(), [...PAGED_READ_NAMES, "ai_coach_interactions", WEEK_ROWS_TABLE].sort());
  assert(!PAGED_READ_NAMES.includes(WEEK_ROWS_TABLE), "kept out of the rowCountLogLine set (byte-identical log line)");
  assertEquals(Object.keys(EXTRA_PAGED_READS), [WEEK_ROWS_TABLE]);
});

Deno.test("readPaged(user_schedule_weeks): the caller's rows only, every page scoped, ordered by week_start, budget charged", async () => {
  const data = restoreDataset();
  for (const [uid, n] of [[ME, 1500], [OTHER, 3]] as const) {
    for (let i = 0; i < n; i++) {
      (data.user_schedule_weeks ??= []).push({
        user_id: uid, week_start: `w${String(i).padStart(5, "0")}`, days: {}, updated_at: "2026-11-01T00:00:00Z",
      });
    }
  }
  const db = makeFakeDb(data);
  const budget = createPageBudget();
  const rows = (await readPaged(db, ME, WEEK_ROWS_TABLE, budget)) as Row[];
  assertEquals(rows.length, 1500, "two pages, nothing lost at the seam");
  assert(rows.every((r) => r.user_id === ME));
  assertEquals(rows.map((r) => r.week_start), [...rows.map((r) => r.week_start as string)].sort());
  assertEquals(TOTAL_PAGE_BUDGET - budget.remaining, 3, "two full or partial pages plus the confirming empty page");
});

// ── runLimited ─────────────────────────────────────────────────────────────────────────────

Deno.test("runLimited never has more than `limit` in flight, and returns INPUT order", async () => {
  for (const limit of [1, 2, 3, 8]) {
    let inFlight = 0;
    let max = 0;
    const thunks = Array.from({ length: 12 }, (_, i) => async () => {
      inFlight++;
      max = Math.max(max, inFlight);
      await sleep((12 - i) % 5);
      inFlight--;
      return i;
    });
    const out = await runLimited(thunks, limit);
    assertEquals(out, Array.from({ length: 12 }, (_, i) => i));
    assert(max <= limit, `limit ${limit}: ${max} in flight`);
    if (limit > 1) assert(max > 1, `limit ${limit}: never ran in parallel`);
  }
});

Deno.test("runLimited: a thunk is not called before its slot is free (lazy)", async () => {
  const called: number[] = [];
  const gates: (() => void)[] = [];
  const thunks = Array.from({ length: 6 }, (_, i) => () => {
    called.push(i);
    return new Promise<number>((r) => gates.push(() => r(i)));
  });
  const p = runLimited(thunks, 2);
  await sleep(1);
  assertEquals(called, [0, 1]);
  gates[0]();
  await sleep(1);
  assertEquals(called, [0, 1, 2]);
  while (gates.length < 6 || called.length < 6) {
    gates.forEach((g) => g());
    await sleep(1);
  }
  gates.forEach((g) => g());
  assertEquals(await p, [0, 1, 2, 3, 4, 5]);
});

Deno.test("runLimited: the first error rejects only after the in-flight reads settle, and starts nothing new", async () => {
  const called: number[] = [];
  let slowDone = false;
  const thunks = [
    () => { called.push(0); return sleep(1).then(() => { throw new Error("first"); }); },
    () => { called.push(1); return sleep(30).then(() => { slowDone = true; return 1; }); },
    () => { called.push(2); return Promise.reject(new Error("second")); },
    () => { called.push(3); return Promise.resolve(3); },
  ];
  await assertRejects(() => runLimited(thunks, 2), Error, "first");
  assert(slowDone, "rejected before the in-flight read settled");
  assertEquals(called, [0, 1], "a read started after the first failure");
});

Deno.test("runLimited: a thunk that throws synchronously is a rejection; empty input resolves []", async () => {
  await assertRejects(() => runLimited([() => { throw new Error("sync"); }], 3), Error, "sync");
  assertEquals(await runLimited([], 3), []);
});

// ── the assembly ───────────────────────────────────────────────────────────────────────────

Deno.test("assembleTables keeps the fake DB's in-flight requests at or under the limit", async () => {
  for (const limit of [1, 3]) {
    const { db } = await assemble(limit, { latency: skewedLatency() });
    assert(db.stats.maxInFlight <= limit, `limit ${limit}: ${db.stats.maxInFlight}`);
  }
  const { db } = await assemble(3, { latency: skewedLatency() });
  assert(db.stats.maxInFlight > 1, "limit 3 never overlapped two requests");
});

Deno.test("assembleTables builds no request before its slot: at most `limit` builders exist early", async () => {
  const db = makeFakeDb(restoreDataset(), { latency: Object.fromEntries(
    Object.keys(golden.calls).map((t) => [t, 40]),
  ) });
  const p = assembleTables(db, ME, createPageBudget(), 2, { authMs: 0, requestId: "r", log: () => {} });
  await sleep(5);
  assert(db.stats.fromCalls <= 2, `${db.stats.fromCalls} builders created with 2 slots`);
  await p;
});

Deno.test("one failed read rejects the whole assembly (index.ts maps it to the 500)", async () => {
  for (const failTable of ["users", "weight_logs", "referral_redemptions"]) {
    const db = makeFakeDb(restoreDataset(), { failTable });
    const lines: string[] = [];
    const e = await assertRejects(() =>
      assembleTables(db, ME, createPageBudget(), 3, { authMs: 1, requestId: "r", log: (l) => lines.push(l) })
    );
    assertStringIncludes(String(e), failTable === "weight_logs" ? "failed" : `query_failed:${failTable}`);
    assertEquals(lines.length, 1, "the timing line is written even on a failure");
    assertStringIncludes(lines[0], "ok=false");
  }
});

Deno.test("the page budget still binds under concurrency: 13 tables over budget throw 'page budget exhausted'", async () => {
  // 13 tables x 10 pages (9,500 rows each at 1,000 a page, then the empty page) = 130 > 120.
  const data: Record<string, Row[]> = restoreDataset();
  for (const t of PAGED_READ_NAMES) {
    data[t] = Array.from({ length: 9500 }, (_, i) => ({
      user_id: ME, id: `${t}-${String(i).padStart(6, "0")}`, created_at: "2026-11-10T00:00:00Z",
      completed_at: "2026-11-10T00:00:00Z", date: "2026-11-10", scheduled_date: "2026-11-10",
    }));
  }
  for (const limit of [1, 3, 8]) {
    const db = makeFakeDb(data);
    const budget = createPageBudget();
    await assertRejects(
      () => assembleTables(db, ME, budget, limit, { authMs: 0, requestId: "r", log: () => {} }),
      Error,
      "page budget exhausted",
    );
    const pageRequests = db.calls.filter((c) => PAGED_READ_NAMES.includes(c.table)).length;
    assert(pageRequests <= TOTAL_PAGE_BUDGET, `${pageRequests} page requests at limit ${limit}`);
  }
});

Deno.test("under budget: 13 tables of 3,000 rows each pass at limit 3 (no starvation)", async () => {
  const data: Record<string, Row[]> = restoreDataset();
  for (const t of PAGED_READ_NAMES) {
    data[t] = Array.from({ length: 3000 }, (_, i) => ({
      user_id: ME, id: `${t}-${String(i).padStart(6, "0")}`, created_at: "2026-11-10T00:00:00Z",
      completed_at: "2026-11-10T00:00:00Z", date: "2026-11-10", scheduled_date: "2026-11-10",
    }));
  }
  const { tables } = await assembleTables(makeFakeDb(data), ME, createPageBudget(), 3, {
    authMs: 0, requestId: "r", log: () => {},
  });
  for (const t of PAGED_READ_NAMES) assertEquals((tables[t] as unknown[]).length, 3000, t);
});

// ── the timing line ────────────────────────────────────────────────────────────────────────

Deno.test("the timing line: names and numbers only, in READS order, finished reads only", async () => {
  const { lines } = await assemble(3);
  assertEquals(lines.length, 1);
  const line = lines[0];
  assert(line.startsWith("restore_timings request_id=req1 auth_ms=12 reads_ms="), line);
  assertStringIncludes(line, " limit=3 ok=true ");
  const names = [...line.matchAll(/ ([a-z_]+)_ms=\d+/g)].map((m) => m[1]).filter((n) => n !== "auth" && n !== "reads");
  assertEquals(names, BUNDLE_READS.map(([n]) => n));
  assert(!line.includes(ME), "the line must not carry the user id");
  assert(!line.includes("P-a"), "the line must not carry a row value");
});

Deno.test("timingLogLine omits a read that did not finish", () => {
  const line = timingLogLine({
    requestId: "x", authMs: 1, readsMs: 2, limit: 1, ok: false, timings: { users: 5 },
  });
  assertEquals(line, "restore_timings request_id=x auth_ms=1 reads_ms=2 limit=1 ok=false users_ms=5");
});

// ── RESTORE_READ_CONCURRENCY ───────────────────────────────────────────────────────────────

Deno.test("parseReadConcurrency: the clamp table", () => {
  const table: [string | undefined | null, number][] = [
    [undefined, 3], [null, 3], ["", 3], ["  ", 3],
    ["abc", 1], ["3abc", 1], ["2.5", 1], ["Infinity", 1], ["NaN", 1],
    ["1e1", 8], ["0x10", 8], ["99", 8],
    ["0", 1], ["-1", 1],
    ["1", 1], ["2", 2], [" 4 ", 4], ["8", 8],
  ];
  for (const [raw, want] of table) assertEquals(parseReadConcurrency(raw), want, String(raw));
  assertEquals(DEFAULT_READ_CONCURRENCY, 3);
});

// ── OI-530 Landing A: the plan bundle is read once (docs/plans/oi530-landing-a-one-plan-read.md) ──
// Every test above runs the DEFAULT `singlePlanRead: false` (the pre-Landing-A code, which index.ts
// still runs when RESTORE_SINGLE_PLAN_READ_OFF is "true"): those goldens ARE the rollback mode.

async function assembleSingle(limit: number, latency?: Record<string, number>) {
  const db = makeFakeDb(restoreDataset(), { latency });
  const lines: string[] = [];
  const out = await assembleTables(db, ME, createPageBudget(), limit, {
    authMs: 12.4,
    requestId: "req1",
    log: (l) => lines.push(l),
    singlePlanRead: true,
  });
  return { ...out, db, lines };
}

// What the live PostgREST answers for the skipped read, from the golden's user_progress row (the
// fake ignores projections, so the golden's own `workout_plan` slot carries the whole row).
function expectedSingleTables(): Record<string, unknown> {
  const t = structuredClone(golden.tables) as Record<string, unknown>;
  const row = (t.user_progress as Record<string, unknown>[])[0];
  const planJson = row.plan_json;
  delete row.plan_json;
  t.workout_plan = [{ plan_json: planJson }];
  return t;
}

for (const limit of [1, 3]) {
  Deno.test(`Landing A limit=${limit}: the bundle is the golden with exactly two changes, in the golden's key order`, async () => {
    const { tables } = await assembleSingle(limit, skewedLatency());
    assertEquals(JSON.stringify(tables), JSON.stringify(expectedSingleTables()));
    assertEquals(Object.keys(tables), Object.keys(golden.tables));
  });

  Deno.test(`Landing A limit=${limit}: the requests are the golden's minus the one select("plan_json") chain`, async () => {
    const { db } = await assembleSingle(limit, skewedLatency());
    const expected = structuredClone(golden.calls);
    const planChain = expected.user_progress.findIndex((c) => c.includes('["select","plan_json"]'));
    assert(planChain >= 0, "the golden must carry the plan_json chain this landing removes");
    expected.user_progress.splice(planChain, 1);
    assertEquals(canonicalCalls(db.calls), expected);
  });
}

Deno.test("Landing A: the freezes projection still carries its own row, untouched by the strip", async () => {
  const { tables } = await assembleSingle(3);
  assertEquals(JSON.stringify(tables.freezes), JSON.stringify(golden.tables.freezes));
});

Deno.test("Landing A: the timing line has no workout_plan_ms (no request was made)", async () => {
  const { lines } = await assembleSingle(3);
  const names = [...lines[0].matchAll(/ ([a-z_]+)_ms=\d+/g)].map((m) => m[1]).filter((n) => n !== "auth" && n !== "reads");
  assertEquals(names, BUNDLE_READS.map(([n]) => n).filter((n) => n !== DERIVED_PLAN_READ));
});

Deno.test("deriveWorkoutPlan: the live shapes of select(plan_json).limit(1), and no input mutated", () => {
  const cases: [unknown, unknown, unknown][] = [
    // [user_progress in, workout_plan out, user_progress out]
    [[], [], []],
    [undefined, [], undefined],
    [[{ user_id: "u", plan_json: null }], [{ plan_json: null }], [{ user_id: "u" }]],
    [[{ user_id: "u" }], [{ plan_json: null }], [{ user_id: "u" }]],
    [[{ user_id: "u", plan_json: { a: 1 }, x: 2 }], [{ plan_json: { a: 1 } }], [{ user_id: "u", x: 2 }]],
  ];
  for (const [up, wp, upOut] of cases) {
    const input: Record<string, unknown> = { a: 1, user_progress: up, workout_plan: null, z: 2 };
    const before = JSON.stringify(input);
    const out = deriveWorkoutPlan(input);
    assertEquals(JSON.stringify(input), before, "input must not be mutated");
    assertEquals(out.workout_plan, wp);
    assertEquals(out.user_progress, upOut);
    assertEquals(Object.keys(out), ["a", "user_progress", "workout_plan", "z"]);
  }
});

// ── OI-530 Landing B: the request flag week_rows (docs/plans/oi530-per-day-schedule-sync.md 5.6) ──

function weekRowsDataset(): Record<string, Row[]> {
  const data = restoreDataset();
  for (const [uid, tag] of [[ME, "a"], [OTHER, "b"]] as const) {
    for (const ws of ["2026-11-23", "2026-11-09", "2026-11-16"]) {
      (data.user_schedule_weeks ??= []).push({
        user_id: uid, week_start: ws, days: { [`schedule_${ws}`]: { tag } }, updated_at: `${ws}T10:00:00Z`,
      });
    }
    (data.user_workout_plan ??= []).push({
      user_id: uid, plan: { phase: 2, tag }, plan_start_date: "2026-11-09", plan_end_date: "2026-12-06",
      weeks: ["2026-11-09", "2026-11-16", "2026-11-23"], updated_at: "2026-11-23T10:00:00Z",
    });
  }
  return data;
}

async function assembleWeeks(limit: number, o: { singlePlanRead?: boolean; weekRows?: boolean } = {}) {
  const db = makeFakeDb(weekRowsDataset(), { latency: skewedLatency() });
  const lines: string[] = [];
  const out = await assembleTables(db, ME, createPageBudget(), limit, {
    authMs: 12.4,
    requestId: "req1",
    log: (l) => lines.push(l),
    singlePlanRead: o.singlePlanRead,
    weekRows: o.weekRows,
  });
  return { ...out, db, lines };
}

for (const limit of [1, 3]) {
  Deno.test(`week_rows OFF limit=${limit}: rows in the week tables change nothing (Landing A's bundle, no request to them)`, async () => {
    const { tables, db } = await assembleWeeks(limit, { singlePlanRead: true });
    assertEquals(JSON.stringify(tables), JSON.stringify(expectedSingleTables()));
    assert(!db.calls.some((c) => WEEK_ROW_READS.has(c.table)), "a week table was read with the flag off");
  });

  Deno.test(`week_rows ON limit=${limit}: both week reads appended last, scoped to the caller, workout_plan = [] with no request`, async () => {
    const { tables, db, lines } = await assembleWeeks(limit, { singlePlanRead: true, weekRows: true });
    assertEquals(Object.keys(tables), [...Object.keys(golden.tables), WEEK_ROWS_TABLE, "user_workout_plan"]);
    assertEquals(tables.workout_plan, []);
    const weeks = tables[WEEK_ROWS_TABLE] as Row[];
    assertEquals(weeks.map((r) => r.week_start), ["2026-11-09", "2026-11-16", "2026-11-23"], "ordered by week_start");
    assert(weeks.every((r) => (r.days as Record<string, { tag: string }>)[`schedule_${r.week_start}`].tag === "a"),
      "only the caller's rows");
    const plan = tables.user_workout_plan as Row[];
    assertEquals(plan.length, 1);
    assertEquals((plan[0].plan as { tag: string }).tag, "a");
    // Every earlier slot is Landing A's, except workout_plan.
    const expected = expectedSingleTables();
    for (const k of Object.keys(golden.tables)) {
      if (k === DERIVED_PLAN_READ) continue;
      assertEquals(JSON.stringify(tables[k]), JSON.stringify(expected[k]), k);
    }
    const chains = canonicalCalls(db.calls);
    assertEquals(chains.user_workout_plan, [JSON.stringify([
      ["select", "plan, plan_start_date, plan_end_date, weeks, updated_at"], ["eq", "user_id", ME], ["limit", 1],
    ])]);
    assert(chains[WEEK_ROWS_TABLE].every((c) => c.includes(`["eq","user_id","${ME}"]`)), "every page scoped");
    assert(chains[WEEK_ROWS_TABLE].every((c) => c.includes('["select","week_start, days, updated_at"]')));
    assert(!chains.user_progress.some((c) => c.includes('["select","plan_json"]')), "no bundle read");
    assertStringIncludes(lines[0], ` ${WEEK_ROWS_TABLE}_ms=`);
    assertStringIncludes(lines[0], " user_workout_plan_ms=");
  });
}

Deno.test("week_rows ON with the Landing A rollback (singlePlanRead off): still no bundle read, workout_plan = []", async () => {
  const { tables, db } = await assembleWeeks(3, { singlePlanRead: false, weekRows: true });
  assertEquals(tables.workout_plan, []);
  assert(!canonicalCalls(db.calls).user_progress.some((c) => c.includes('["select","plan_json"]')));
  assertEquals((tables[WEEK_ROWS_TABLE] as Row[]).length, 3);
});

Deno.test("week_rows ON: a failed week read rejects the whole assembly (fail-closed, the client falls back)", async () => {
  for (const failTable of [WEEK_ROWS_TABLE, "user_workout_plan"]) {
    const db = makeFakeDb(weekRowsDataset(), { failTable });
    await assertRejects(() =>
      assembleTables(db, ME, createPageBudget(), 3, { authMs: 0, requestId: "r", log: () => {}, weekRows: true })
    );
  }
});

Deno.test("parseRestoreFlags: only a boolean week_rows === true in a small JSON object turns the flag on", () => {
  const on = [`{"week_rows":true}`, ` {"week_rows": true, "x": 1} `];
  const off: (string | null | undefined)[] = [
    undefined, null, "", "true", "[]", "null", `{"week_rows":"true"}`, `{"week_rows":1}`, `{"week_rows":false}`,
    `{"weekRows":true}`, "{not json", `[{"week_rows":true}]`,
    `{"week_rows":true,"pad":"${"x".repeat(MAX_FLAGS_BODY_CHARS)}"}`,
  ];
  for (const raw of on) assertEquals(parseRestoreFlags(raw), { weekRows: true }, raw);
  for (const raw of off) assertEquals(parseRestoreFlags(raw), { weekRows: false }, String(raw).slice(0, 40));
});

Deno.test("readFlagsBody (build review P2-4): a declared length over the cap is never read; no header reads; errors are empty", async () => {
  const flag = JSON.stringify({ week_rows: true });
  const post = (body: BodyInit | null, headers: Record<string, string> = {}) =>
    new Request("http://x/", { method: "POST", body, headers });
  assertEquals(await readFlagsBody(post(flag, { "content-length": String(flag.length) })), flag);
  // Over the cap by its header: not read (the stream stays unread).
  const big = post(flag, { "content-length": String(MAX_FLAGS_BODY_CHARS + 1) });
  assertEquals(await readFlagsBody(big), "");
  assertEquals(big.bodyUsed, false, "an over-cap body must not be read");
  for (const bad of ["abc", "-1e9x", "Infinity"]) {
    const r = post(flag, { "content-length": bad });
    assertEquals(await readFlagsBody(r), "", bad);
  }
  assertEquals(await readFlagsBody(post(null)), "");
  // No length header (a stream): read, then parseRestoreFlags applies the cap itself.
  const stream = new ReadableStream({ start(c) { c.enqueue(new TextEncoder().encode(flag)); c.close(); } });
  assertEquals(parseRestoreFlags(await readFlagsBody(post(stream))), { weekRows: true });
  // A body that errors while read is "no flags", never a throw.
  const broken = new ReadableStream({ start(c) { c.error(new Error("reset")); } });
  assertEquals(await readFlagsBody(post(broken)), "");
});
