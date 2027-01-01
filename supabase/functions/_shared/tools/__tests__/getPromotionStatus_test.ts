// deno-lint-ignore-file no-explicit-any
// getPromotionStatus (OI-538 Landing 4b-ii-b): the whole ladder with each rung's gates and the user's own values (the
// app's rules), the next rank's name, and no time estimate. Distinct log days are shown as themselves only (OI-492).
import { assert, assertEquals, assertRejects } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { completionReadWeeks, getPromotionStatusTool, withDeadline } from "../progress/getPromotionStatus.ts";
import { GATES } from "../../rank_engine.ts";
import { addDaysToKey } from "../../schedule_rows.ts";
import { fakeSb, type FakeRpc } from "./fake_sb.ts";
import { scheduleRpc } from "./schedule_rpc_fake.ts";
import type { ToolContext } from "../types.ts";

// A fixed clock: 2031-06-14 10:00 IST.
const NOW = new Date("2031-06-14T04:30:00Z");
const TODAY = "2031-06-14";
const ago = (n: number) => addDaysToKey(TODAY, -n);

function ctx(
  tables: Record<string, any[]>,
  opts: { pageCap?: number; failTables?: string[]; hangTables?: string[]; rpc?: FakeRpc } = {},
  extra: Partial<ToolContext> = {},
) {
  const fake = fakeSb(tables, { rpc: scheduleRpc([]), ...opts });
  const c = { userId: "u1", isPro: false, sb: fake.sb, requestId: "t", now: NOW, ...extra } as ToolContext;
  return { c, fake };
}

const run = (c: ToolContext) => getPromotionStatusTool.handler!(c, {}) as Promise<any>;

function base(over: {
  profile?: any | null;
  progress?: any;
  logs?: any[];
  createdAt?: string;
} = {}): Record<string, any[]> {
  const profile = over.profile === null
    ? []
    : [{ user_id: "u1", current_rank_code: "SD2", onboarding_completed_at: "2031-06-01T00:00:00+00:00", ...over.profile }];
  return {
    user_profile: profile,
    users: [{ id: "u1", created_at: over.createdAt ?? "2031-01-01T00:00:00Z" }],
    user_progress: [{
      user_id: "u1",
      current_streak_days: 0,
      last_workout_date: null,
      deployments_complete: 0,
      total_workouts_done: 0,
      ...over.progress,
    }],
    workout_logs: over.logs ?? [],
  };
}

const rung = (out: any, code: string) => out.ladder.find((r: any) => r.code === code);
const gateOf = (r: any, g: string) => r.gates.find((x: any) => x.gate === g);
const hasKeyDeep = (v: unknown, keys: string[]): boolean =>
  v !== null && typeof v === "object" &&
  Object.entries(v as Record<string, unknown>).some(([k, x]) => keys.includes(k) || hasKeyDeep(x, keys));

const TIME_KEYS = ["eta", "eta_at_actual_cadence", "eta_at_plan_cadence", "eta_at_scenario_cadence", "approx_date",
  "days", "days_until_eligible", "binding_constraint", "remaining", "cadence", "actual_4w", "plan_target"];

Deno.test("a new user: SD2, next SD1, no time field and no cadence anywhere", async () => {
  const { c } = ctx(base());
  const out = await run(c);
  assertEquals(out.current_rank_code, "SD2");
  assertEquals(out.next_rank, { code: "SD1", display: "Seaman 1st Class", address: "Sailor" });
  assertEquals(hasKeyDeep(out, TIME_KEYS), false);
  assertEquals(out.weeks_since_signup, 1); // 13 days since the stamp
  assertEquals(out.stamp_readable, true);
  assertEquals(out.streak_confirmed, true); // stored 0 with no last workout: a confirmed 0, no read
  assertEquals(out.streak_days, 0);
  assertEquals(out.profile_missing, undefined);
});

Deno.test("the next rung's gates are all met: null; a rung beyond carries real met values", async () => {
  const { c } = ctx(base({ profile: { current_rank_code: "SD1" } }));
  const out = await run(c);
  assertEquals(out.next_rank.code, "LS");
  for (const g of rung(out, "LS").gates) assertEquals(g.met, null, g.gate);
  assertEquals(gateOf(rung(out, "LS"), "weeks").current, 1);
  assertEquals(gateOf(rung(out, "LS"), "weeks").required, 4);
  assertEquals(gateOf(rung(out, "PO"), "weeks").met, false);
  assertEquals(gateOf(rung(out, "PO"), "deployments").met, false);
  assertEquals(gateOf(rung(out, "PO"), "streak"), { gate: "streak", current: 0, required: 30, met: false });
});

Deno.test("an achieved rung: every gate met: null, current: null (unmetGates not consulted)", async () => {
  const { c } = ctx(base({ profile: { current_rank_code: "LS" } }));
  const out = await run(c);
  assertEquals(rung(out, "SD1").achieved, true);
  for (const g of rung(out, "SD1").gates) {
    assertEquals(g.met, null);
    assertEquals(g.current, null);
  }
});

Deno.test("a confirmed streak: streak_days the stored value, the gate judged beyond the next rung", async () => {
  const rows = [{ user_id: "u1", day: ago(1), type: "workout", status: "completed" }];
  const { c } = ctx(base({
    profile: { current_rank_code: "SD2" },
    progress: { current_streak_days: 20, last_workout_date: ago(1) },
  }), { rpc: scheduleRpc(rows) });
  const out = await run(c);
  assertEquals([out.streak_confirmed, out.streak_days, out.streak_stored], [true, 20, undefined]);
  assertEquals(gateOf(rung(out, "LS"), "streak"), { gate: "streak", current: 20, required: 14, met: true });
  assertEquals(gateOf(rung(out, "PO"), "streak").met, false);
});

Deno.test("a stale streak: streak_days null, streak_stored beside it, the streak gate met: null", async () => {
  const rows = [
    { user_id: "u1", day: ago(3), type: "workout", status: "completed" },
    { user_id: "u1", day: ago(2), type: "workout", status: "skipped" },
  ];
  const { c } = ctx(base({ progress: { current_streak_days: 20, last_workout_date: ago(3) } }), {
    rpc: scheduleRpc(rows),
  });
  const out = await run(c);
  assertEquals([out.streak_confirmed, out.streak_days, out.streak_stored], [false, null, 20]);
  assertEquals(gateOf(rung(out, "LS"), "streak"), { gate: "streak", current: null, required: 14, met: null });
});

Deno.test("stored 20 with a last workout 80 days ago: confirmed false, no rpc call", async () => {
  const { c, fake } = ctx(base({ progress: { current_streak_days: 20, last_workout_date: ago(80) } }));
  const out = await run(c);
  assertEquals(out.streak_confirmed, false);
  assertEquals(fake.rpcCalls.filter((x) => x.name === "schedule_day_rows" && (x.args.p_user_ids as string[]).length === 1 && x.args.p_from === ago(80)).length, 0);
});

Deno.test("schedule and veto reads that never resolve: streak_confirmed null inside the budget", async () => {
  const hang: FakeRpc = (name, args, nth) =>
    name === "schedule_day_rows" && (args.p_from as string) >= ago(5) ? "hang" : scheduleRpc([])(name, args, nth);
  const { c } = ctx(base({ progress: { current_streak_days: 9, last_workout_date: ago(1) } }), { rpc: hang }, {
    softDeadlineMs: { freshness: 200, completion: 200 },
  });
  const t0 = Date.now();
  const out = await run(c);
  assert(Date.now() - t0 < 2000);
  assertEquals(out.streak_confirmed, null);
  assertEquals(out.streak_days, null);
});

Deno.test("a veto read that never resolves: streak_confirmed null", async () => {
  const rows = [{ user_id: "u1", day: ago(1), type: "workout", status: "planned" }];
  const { c } = ctx(base({ progress: { current_streak_days: 9, last_workout_date: ago(1) } }), {
    rpc: scheduleRpc(rows),
    hangTables: ["scheduled_workouts"],
  }, { softDeadlineMs: { freshness: 200 } });
  const out = await run(c);
  assertEquals(out.streak_confirmed, null);
});

Deno.test("freshness: an rpc error is retried once after 300 ms; the retry's answer decides", async () => {
  const rows = [{ user_id: "u1", day: ago(1), type: "workout", status: "completed" }];
  let freshnessCalls = 0;
  const flaky = scheduleRpc(rows, (n, a) =>
    n === "schedule_day_rows" && a.p_from === ago(1) && freshnessCalls++ === 0
      ? { data: null, error: { code: "X" } }
      : undefined);
  const { c } = ctx(base({ progress: { current_streak_days: 9, last_workout_date: ago(1) } }), { rpc: flaky }, {
    softDeadlineMs: { freshness: 2000 },
  });
  const t0 = Date.now();
  const out = await run(c);
  assertEquals(out.streak_confirmed, true);
  assert(Date.now() - t0 >= 250, "the retry waited about 300 ms");
  assert(Date.now() - t0 < 1500, "not the 2,000 ms default");
});

Deno.test("completion never resolving: the rest answers inside 4,000 ms with completion_unavailable", async () => {
  const hang: FakeRpc = (name, args, nth) => name === "schedule_day_bounds" ? "hang" : scheduleRpc([])(name, args, nth);
  const { c } = ctx(base({ profile: { current_rank_code: "CPO" } }), { rpc: hang }, {
    softDeadlineMs: { completion: 200 },
  });
  const t0 = Date.now();
  const out = await run(c);
  assert(Date.now() - t0 < 4000);
  assertEquals(rung(out, "SubLt").completion_unavailable, true);
  assertEquals(gateOf(rung(out, "SubLt"), "completion"), {
    gate: "completion", current: null, required: 0.8, met: null, window_weeks: 26,
  });
});

Deno.test("completion with bounds and no rows gets a number; the read spans the widest window", async () => {
  const bounds: FakeRpc = (name, args, nth) =>
    name === "schedule_day_bounds"
      ? { data: [{ user_id: "u1", first_day: ago(400), last_day: ago(400), skipped_weeks: 0, manifest_skipped: false }], error: null }
      : scheduleRpc([])(name, args, nth);
  const { c, fake } = ctx(base({ profile: { current_rank_code: "CPO" } }), { rpc: bounds });
  const out = await run(c);
  assertEquals(typeof gateOf(rung(out, "SubLt"), "completion").current, "number");
  const froms = fake.rpcCalls.filter((x) => x.name === "schedule_day_rows").map((x) => String(x.args.p_from)).sort();
  assertEquals(froms[0], addDaysToKey(TODAY, -completionReadWeeks() * 7));
});

Deno.test("DISABLE_LAPSE_GAP_POLICY=true gives the cron's rate (no blank days counted)", async () => {
  const rows = [
    { user_id: "u1", day: ago(20), type: "workout", status: "completed" },
    { user_id: "u1", day: ago(10), type: "workout", status: "completed" },
  ];
  const rpc = scheduleRpc(rows);
  const on = await run(ctx(base({ profile: { current_rank_code: "CPO" } }), { rpc }).c);
  Deno.env.set("DISABLE_LAPSE_GAP_POLICY", "true");
  try {
    const off = await run(ctx(base({ profile: { current_rank_code: "CPO" } }), { rpc }).c);
    assertEquals(gateOf(rung(off, "SubLt"), "completion").current, 1);
    assert(gateOf(rung(on, "SubLt"), "completion").current < 1);
  } finally {
    Deno.env.delete("DISABLE_LAPSE_GAP_POLICY");
  }
});

Deno.test("completionReadWeeks is the widest gate window, read from the table", () => {
  assertEquals(completionReadWeeks(), 104);
  const clone = structuredClone(GATES);
  clone.Capt.completionRateWindowWeeks = 130;
  assertEquals(completionReadWeeks(clone), 130);
});

Deno.test("weeks: from the stamp; from created_at when the stamp is absent or zoneless (stamp_readable false)", async () => {
  const fromStamp = await run(ctx(base({ profile: { onboarding_completed_at: "2031-05-03T00:00:00Z" } })).c);
  assertEquals([fromStamp.weeks_since_signup, fromStamp.stamp_readable], [6, true]);
  const absent = await run(ctx(base({ profile: { onboarding_completed_at: null }, createdAt: "2031-04-05T00:00:00Z" })).c);
  assertEquals([absent.weeks_since_signup, absent.stamp_readable], [10, false]);
  const zoneless = await run(ctx(base({
    profile: { onboarding_completed_at: "2031-05-03T00:00:00" },
    createdAt: "2031-04-05T00:00:00Z",
  })).c);
  assertEquals([zoneless.weeks_since_signup, zoneless.stamp_readable], [10, false]);
});

Deno.test("gap 14 passes, 15 blocks, at 18:30 UTC (IST days)", async () => {
  const late = new Date("2031-06-13T18:30:00Z"); // 2031-06-14 00:00 IST
  const at = (last: string) =>
    run(ctx(base({ profile: { current_rank_code: "CPO" }, progress: { last_workout_date: last } }), {}, { now: late }).c);
  const ok = await at("2031-05-31");
  assertEquals(ok.days_since_last_workout, 14);
  assertEquals(gateOf(rung(ok, "MCPO"), "gap").met, null); // MCPO is the next rung
  const ok2 = await run(ctx(base({ profile: { current_rank_code: "LS" }, progress: { last_workout_date: "2031-05-31" } }), {}, { now: late }).c);
  assertEquals(gateOf(rung(ok2, "MCPO"), "gap").met, true);
  const bad = await run(ctx(base({ profile: { current_rank_code: "LS" }, progress: { last_workout_date: "2031-05-30" } }), {}, { now: late }).c);
  assertEquals(bad.days_since_last_workout, 15);
  assertEquals(gateOf(rung(bad, "MCPO"), "gap").met, false);
});

Deno.test("deployments and total workouts come from the progress columns", async () => {
  const out = await run(ctx(base({
    profile: { current_rank_code: "SD2" },
    progress: { deployments_complete: 2, total_workouts_done: 41.7 },
  })).c);
  assertEquals([out.deployments_complete, out.total_workouts], [2, 41]);
  assertEquals(gateOf(rung(out, "PO"), "deployments"), { gate: "deployments", current: 2, required: 2, met: true });
});

Deno.test("Capt: no completion read, next_rank null", async () => {
  const { c, fake } = ctx(base({ profile: { current_rank_code: "Capt" } }));
  const out = await run(c);
  assertEquals(out.next_rank, null);
  assertEquals(fake.rpcCalls.filter((x) => x.name === "schedule_day_bounds").length, 0);
});

Deno.test("an unknown rank code reads as SD2", async () => {
  const out = await run(ctx(base({ profile: { current_rank_code: "XX" } })).c);
  assertEquals(out.current_rank_code, "SD2");
});

Deno.test("no profile row: profile_missing, next_rank null, nothing achieved, every met null, no completion read", async () => {
  const { c, fake } = ctx(base({ profile: null }));
  const out = await run(c);
  assertEquals(out.profile_missing, true);
  assertEquals(out.next_rank, null);
  for (const r of out.ladder) {
    assertEquals(r.achieved, false);
    for (const g of r.gates) assertEquals(g.met, null);
  }
  assertEquals(gateOf(rung(out, "PO"), "weeks").current, out.weeks_since_signup);
  assertEquals(fake.rpcCalls.filter((x) => x.name === "schedule_day_bounds").length, 0);
});

Deno.test("a profile-read error: no completion read started, the error rethrown", async () => {
  const { c, fake } = ctx(base(), { failTables: ["user_profile"] });
  await assertRejects(() => run(c));
  assertEquals(fake.rpcCalls.filter((x) => x.name === "schedule_day_bounds").length, 0);
});

Deno.test("a progress-read error: no freshness read started, the error rethrown", async () => {
  const { c, fake } = ctx(base({ profile: { current_rank_code: "Capt" } }), { failTables: ["user_progress"] });
  await assertRejects(() => run(c));
  assertEquals(fake.rpcCalls.length, 0);
});

Deno.test("a users-read error is rethrown", async () => {
  await assertRejects(() => run(ctx(base(), { failTables: ["users"] }).c));
});

// ── distinct_workout_days (OI-492: DISTINCT completed days) ─────────────────

const logRows = (dates: Array<string | null>, user = "u1") =>
  dates.map((date, i) => ({ id: i + 1, user_id: user, date }));

Deno.test("distinct_workout_days counts DISTINCT days (a double-row date counts once) (M34)", async () => {
  const out = await run(ctx(base({ logs: logRows([ago(1), ago(1), ago(2), ago(3), ago(3), ago(4)]) })).c);
  assertEquals(out.distinct_workout_days, 4);
});

Deno.test("distinct_workout_days is all-time: a row older than a year still counts (M54)", async () => {
  const out = await run(ctx(base({ logs: logRows([ago(1), ago(2), ago(400), ago(500)]) })).c);
  assertEquals(out.distinct_workout_days, 4);
});

Deno.test("a NULL-date row is not counted", async () => {
  const out = await run(ctx(base({ logs: logRows([ago(1), ago(2), null]) })).c);
  assertEquals(out.distinct_workout_days, 2);
});

Deno.test("a truncated all-time read gives distinct_workout_days null, never an under-count (M56b)", async () => {
  // 25 rows, a server cap of 1 per page: 20 pages read, 5 never seen.
  const rows = logRows(Array.from({ length: 25 }, (_, i) => ago(i + 400)));
  const out = await run(ctx(base({ logs: rows }), { pageCap: 1 }).c);
  assertEquals(out.distinct_workout_days, null);
  assertEquals(out.current_rank_code, "SD2"); // the tool still answers
});

Deno.test("a failed log read gives distinct_workout_days null and the tool still answers", async () => {
  const out = await run(ctx(base(), { failTables: ["workout_logs"] }).c);
  assertEquals(out.distinct_workout_days, null);
});

Deno.test("another user's rows never count", async () => {
  const out = await run(ctx(base({ logs: [...logRows([ago(1)]), { id: 50, user_id: "someone-else", date: ago(2) }] })).c);
  assertEquals(out.distinct_workout_days, 1);
});

Deno.test("no tool timer is left pending after a normal call", async () => {
  // Deno's sanitizer fails this test if a timer (a deadline) outlives the call.
  const rows = [{ user_id: "u1", day: ago(1), type: "workout", status: "completed" }];
  await run(ctx(base({ profile: { current_rank_code: "CPO" }, progress: { current_streak_days: 9, last_workout_date: ago(1) } }), {
    rpc: scheduleRpc(rows),
  }).c);
});

Deno.test("withDeadline clears its own timer whichever side wins (no timer outlives a call)", async () => {
  const origSet = globalThis.setTimeout;
  const origClear = globalThis.clearTimeout;
  const pending = new Set<unknown>();
  // deno-lint-ignore no-explicit-any
  (globalThis as any).setTimeout = (fn: () => void, ms?: number) => {
    const id = origSet(fn, ms);
    pending.add(id);
    return id;
  };
  // deno-lint-ignore no-explicit-any
  (globalThis as any).clearTimeout = (id: any) => {
    pending.delete(id);
    origClear(id);
  };
  try {
    assertEquals(await withDeadline(Promise.resolve("value"), 10_000, "late"), "value");
    assertEquals(await withDeadline(new Promise(() => {}), 1, "late"), "late");
    assertEquals(pending.size, 0);
  } finally {
    globalThis.setTimeout = origSet;
    globalThis.clearTimeout = origClear;
  }
});

Deno.test("a log read that never resolves: distinct_workout_days null, the ladder answers inside the budget (B-pass A F1)", async () => {
  const { c } = ctx(base({ profile: { current_rank_code: "SD1" } }), { hangTables: ["workout_logs"] }, {
    softDeadlineMs: { logs: 200, completion: 200, freshness: 200 },
  });
  // Seat C F2: race the call so a missing deadline fails an assertion quickly instead of hanging the run.
  let guard: ReturnType<typeof setTimeout> | undefined;
  const hung = new Promise<"hung">((r) => {
    guard = setTimeout(() => r("hung"), 2000);
  });
  const t0 = Date.now();
  // deno-lint-ignore no-explicit-any
  let out: any;
  try {
    out = await Promise.race([run(c), hung]);
  } finally {
    clearTimeout(guard);
  }
  assert(out !== "hung", "the tool did not answer within 2,000 ms: the log read has no deadline");
  assert(Date.now() - t0 < 2000);
  assertEquals(out.distinct_workout_days, null);
  assertEquals(out.next_rank.code, "LS");
});

// B-pass A F2. The handler maps a REJECTED completion branch to "unavailable" (not null, which judges the gate
// open). With today's loaders that rejection is not reachable: loadCompletionInputs catches a throwing rpc and
// fails the user, so this test pins the observable outcome (a throwing bounds rpc reads unavailable) and the
// mapping itself is defensive; the mutant that maps a rejection to null survives as equivalent (diagnose 4b2b9e).
Deno.test("a completion read whose bounds rpc throws is unavailable, never judged open (B-pass A F2)", async () => {
  const throwing: FakeRpc = (name, args, nth) => {
    if (name === "schedule_day_bounds") throw new Error("boom");
    return scheduleRpc([])(name, args, nth);
  };
  const out = await run(ctx(base({ profile: { current_rank_code: "CPO" } }), { rpc: throwing }).c);
  assertEquals(rung(out, "SubLt").completion_unavailable, true);
  assertEquals(gateOf(rung(out, "SubLt"), "completion").met, null);
});
